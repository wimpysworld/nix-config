"""Release merged security fixes without waiting for a person.

When a security fix has merged into a Haberdasher source since its latest
release, and a cooldown has passed, the companion opens a
`Security release X.Y.Z` issue. It then runs the project's own
`just release X.Y.Z` on the default branch head once CI there is green. When
the recipe commits a version bump, the companion opens that commit as a
pull request for the merge companion. When the recipe only tags, the companion
pushes the tag and closes the issue. A project without a `release` recipe holds.

The functions in the policy section make no network call, so the unit tests
cover them with plain values.
"""

import base64
import re
import sys
import tempfile
import urllib.parse
from datetime import datetime, timedelta, timezone

from common import (
    COMPANION_ACCOUNTS,
    Notified,
    checkout,
    git,
    github,
    identity,
    release_recipe,
    run_with_health,
    send,
)

NAME = "release-companion"
HABERDASHER = "/repos/wimpysworld/Haberdasher/contents/haberdasher.yaml"
# The old companion waited this long after a security merge, so that related fixes land in one release.
COOLDOWN = timedelta(hours=2)
# The unit stops a run after 25 minutes and a recipe can take 10, so a later
# start could be killed between pushing a bump branch and opening its pull request.
RECIPE_START_LIMIT = timedelta(minutes=13)

TAG = re.compile(r"v?([0-9]+)\.([0-9]+)\.([0-9]+)")
BREAKING = re.compile(r"^[a-z]+(?:\([^)]+\))?!:", re.IGNORECASE)
BREAKING_FOOTER = re.compile(r"^BREAKING[ -]CHANGE:", re.MULTILINE)
ISSUE_TITLE = re.compile(r"Security release ([0-9]+\.[0-9]+\.[0-9]+)")
FEATURE = re.compile(r"^feat(?:\([^)]+\))?:", re.IGNORECASE)
SECURITY = re.compile(r"\bsecurity\b|\bcve-\d{4}-\d+\b|\bghsa-[a-z0-9-]+\b", re.IGNORECASE)

STATUS_QUERY = """
query($owner: String!, $repo: String!) {
  repository(owner: $owner, name: $repo) {
    isArchived
    defaultBranchRef { name target { oid ... on Commit { statusCheckRollup { state } } } }
    latestRelease { tagName isDraft isPrerelease tagCommit { oid } }
  }
}
"""


# Policy. Every function in this section is pure.


def semver(text):
    match = TAG.fullmatch(text or "")
    return None if match is None else tuple(int(part) for part in match.groups())


def is_security_pr(pr):
    labels = [label["name"].lower() for label in pr.get("labels") or []]
    return (
        pr["head"]["ref"].lower().startswith("security/")
        or any("security" in label or "cve-" in label or "ghsa-" in label for label in labels)
        or SECURITY.search(pr.get("title") or "") is not None
    )


def security_version(latest_tag, messages):
    """Return (version, None) for the security release, or (None, reason) when it must hold."""
    major, minor, patch = semver(latest_tag)
    lines = [message.splitlines()[0].strip() if message else "" for message in messages]
    if any(BREAKING_FOOTER.search(message or "") for message in messages) or any(
        BREAKING.match(line) or "breaking change" in line.lower() or "breaking-change" in line.lower() for line in lines
    ):
        return None, f"a breaking change is unreleased since {latest_tag}"
    if any(FEATURE.match(line) for line in lines):
        return f"{major}.{minor + 1}.0", None
    return f"{major}.{minor}.{patch + 1}", None


def release_step(bump_prs, other_bumps, ci_state, bumped):
    """Return (action, detail) for the release from the default branch head.

    bump_prs are the release/<version> pull requests, each with `merged` and
    `open`. other_bumps are the branches of open companion bump pull requests
    for any other version. bumped is None before the recipe has run, then
    whether the recipe committed a version bump.
    """
    if other_bumps:
        return "hold", f"close {', '.join(sorted(other_bumps))} first"
    if any(pr["open"] for pr in bump_prs):
        return "wait", "version bump pull request open"
    if ci_state != "SUCCESS":
        return "wait", f"default branch checks are {ci_state}"
    if bumped is None:
        return "run-recipe", None
    if bumped and any(pr["merged"] for pr in bump_prs):
        return "hold", "just release still bumps the version after its bump merged"
    if bumped and bump_prs:
        return "hold", "version bump pull request closed without a merge"
    if bumped:
        return "open-bump", None
    return "tag", None


def haberdasher_sources(text):
    sources, inside = [], False
    for line in text.splitlines():
        if line.rstrip() == "sources:":
            inside = True
            continue
        match = re.fullmatch(r"\s+-\s+([A-Za-z0-9._-]+/[A-Za-z0-9._-]+)\s*", line)
        if inside and match:
            sources.append(match.group(1))
        elif inside and line.strip():
            inside = False
    return sources


# GitHub and Git I/O.


def own_issue(gh, repo):
    """Return the companion's open security release issue, or None."""
    for issue in gh.pages(f"/repos/{repo}/issues?labels=release&state=open"):
        login = (issue.get("user") or {}).get("login")
        if "pull_request" not in issue and login in COMPANION_ACCOUNTS and ISSUE_TITLE.fullmatch(issue["title"]):
            return issue
    return None


def due_security_release(gh, repo, status, now):
    """Return (version, None, fixes) for a due security release, or (None, reason, fixes) when there is none.

    Dependabot security updates carry no security label, title, or branch, so a
    runtime Dependabot alert fixed since the release tag counts as a fix. A
    development dependency changes nothing that users install.
    """
    latest = status["latestRelease"]["tagName"]
    # An open security pull request waits, so that its fix joins this release.
    if any(is_security_pr(pr) for pr in gh.pages(f"/repos/{repo}/pulls?state=open")):
        return None, None, []
    head = status["defaultBranchRef"]["target"]["oid"]
    compare = gh.get(f"/repos/{repo}/compare/{latest}...{head}")
    commits = compare.get("commits") or []
    if compare.get("total_commits") != len(commits):
        return None, f"too many commits since {latest} to classify", []
    # A fix is unreleased when its merge commit is unreleased. The publish time
    # of the release would miss a fix that merged between the tag and the publish.
    unreleased = {c["sha"] for c in commits}
    since = compare["base_commit"]["commit"]["committer"]["date"]
    merged, page = [], 1
    while True:
        batch = gh.get(f"/repos/{repo}/pulls?state=closed&sort=updated&direction=desc&per_page=100&page={page}")
        merged += [pr for pr in batch if is_security_pr(pr) and pr.get("merge_commit_sha") in unreleased]
        # A pull request merged after the tag commit was also updated after it.
        if len(batch) < 100 or batch[-1]["updated_at"] < since:
            break
        page += 1
    merged = [pr for pr in merged if pr.get("merged_at")]
    alerts = [
        alert
        for alert in gh.get(f"/repos/{repo}/dependabot/alerts?state=fixed&scope=runtime&sort=updated&direction=desc&per_page=100")
        if (alert.get("fixed_at") or "") > since
    ]
    times = [pr["merged_at"] for pr in merged] + [alert["fixed_at"] for alert in alerts]
    if not times:
        return None, None, []
    if now - max(datetime.fromisoformat(time.replace("Z", "+00:00")) for time in times) < COOLDOWN:
        return None, None, []
    fixes = [f"- {pr['html_url']} {pr['title']}" for pr in merged] + [
        f"- {alert['security_advisory']['ghsa_id']} in {alert['dependency']['package']['name']}" for alert in alerts
    ]
    version, reason = security_version(latest, [c["commit"]["message"] for c in commits])
    return version, reason, fixes


def ref_exists(gh, repo, ref):
    status, _ = gh.request("GET", f"/repos/{repo}/git/ref/{urllib.parse.quote(ref)}", accept=(200, 404))
    return status == 200


def tag_exists(gh, repo, version):
    # Projects tag with and without a `v`.
    return any(ref_exists(gh, repo, f"tags/{tag}") for tag in (f"v{version}", version))


def close_issue(gh, repo, issue, text):
    gh.request("POST", f"/repos/{repo}/issues/{issue['number']}/comments", {"body": text})
    gh.request("PATCH", f"/repos/{repo}/issues/{issue['number']}", {"state": "closed", "state_reason": "completed"})


def open_bump(gh, repo, base, work, version, issue):
    """Push the recipe's bump commit as release/<version> and open its pull request; return a hold reason or None."""
    branch = f"release/{version}"
    if ref_exists(gh, repo, f"heads/{branch}"):
        return f"{branch} exists without an open pull request"
    git(work, "push", "--quiet", f"https://github.com/{repo}.git", f"HEAD:refs/heads/{branch}", token=gh.token)
    title = git(work, "log", "-1", "--format=%s")
    body = f"The version bump that `just release {version}` commits, for the security release.\n\nRefs #{issue['number']}"
    pr = gh.request("POST", f"/repos/{repo}/pulls", {"title": title, "head": branch, "base": base, "body": body})[1]
    send(f"🤲🏻 {pr['html_url']} - {title}")
    return None


def push_tag(gh, repo, work, version, head, issue):
    """Push the tag that the recipe made at the head; return a hold reason or None."""
    tags = [tag for tag in git(work, "tag", "--points-at", head).split() if tag in (f"v{version}", version)]
    if len(tags) != 1:
        return f"just release {version} made no {version} tag"
    tag = tags[0]
    git(work, "push", "--quiet", f"https://github.com/{repo}.git", f"refs/tags/{tag}:refs/tags/{tag}", token=gh.token)
    send(f"🏷️ https://github.com/{repo}/tree/{tag} - {repo} {tag}")
    close_issue(gh, repo, issue, f"Tagged {tag} at {head}.")
    return None


def handle(gh, repo, notified, now, author):
    owner, name = repo.split("/")
    status = gh.graphql(STATUS_QUERY, {"owner": owner, "repo": name})["repository"]
    if status["isArchived"] or status["defaultBranchRef"] is None:
        return "skip", "archived or empty"
    latest = status["latestRelease"] or {}
    if semver(latest.get("tagName")) is None or latest.get("isDraft") or latest.get("isPrerelease"):
        return "skip", "no stable latest release"
    head = status["defaultBranchRef"]["target"]["oid"]
    base = status["defaultBranchRef"]["name"]

    issue = own_issue(gh, repo)
    if issue:
        # Keep the version of the open issue, so a later feat commit never opens a second bump.
        version = ISSUE_TITLE.fullmatch(issue["title"]).group(1)
        if tag_exists(gh, repo, version):
            close_issue(gh, repo, issue, f"{version} is tagged.")
            return "done", f"{version} tagged"
        if semver(version) <= semver(latest["tagName"]):
            close_issue(gh, repo, issue, f"{latest['tagName']} is already released.")
            return "done", f"{latest['tagName']} released"
    elif head != (latest.get("tagCommit") or {}).get("oid"):
        version, reason, fixes = due_security_release(gh, repo, status, now)
        if reason:
            key = f"{repo}:{latest['tagName']}:{reason}"
            notified.once(key, f"⚠️ https://github.com/{repo} - security release held: {reason}")
            return "hold", reason
        if version is None:
            return "skip", "no security release due"
        if tag_exists(gh, repo, version):
            return "skip", f"{version} is tagged"
        body = (
            f"Security fixes merged since {latest['tagName']}:\n\n" + "\n".join(fixes) + "\n\n"
            f"The release companion runs `just release {version}` once CI on the default branch is green, "
            "opens any version bump that it commits as a pull request, and pushes the tag once the bump has merged."
        )
        issue = gh.request(
            "POST", f"/repos/{repo}/issues", {"title": f"Security release {version}", "body": body, "labels": ["release"]}
        )[1]
        send(f"🛡️ {issue['html_url']} - Security release {version}")
    else:
        return "skip", "default branch head is released"

    bump_prs = [
        {"open": pr["state"] == "open", "merged": bool(pr.get("merged_at"))}
        for pr in gh.pages(f"/repos/{repo}/pulls?state=all&head={owner}:release/{version}")
    ]
    other_bumps = [
        pr["head"]["ref"]
        for pr in gh.pages(f"/repos/{repo}/pulls?state=open")
        if pr["head"]["ref"].startswith("release/")
        and pr["head"]["ref"] != f"release/{version}"
        and pr["user"]["login"] in COMPANION_ACCOUNTS
    ]
    ci_state = ((status["defaultBranchRef"]["target"].get("statusCheckRollup") or {}).get("state")) or "NONE"
    action, detail = release_step(bump_prs, other_bumps, ci_state, None)
    if action == "run-recipe" and datetime.now(timezone.utc) - now > RECIPE_START_LIMIT:
        action, detail = "wait", "no run time left for just release"
    if action == "run-recipe":
        with tempfile.TemporaryDirectory(prefix=f"{NAME}-") as work:
            checkout(gh.token, repo, base, head, work)
            if not release_recipe(work, version, author):
                action, detail = "hold", "no `just release` recipe"
            else:
                action, detail = release_step(bump_prs, other_bumps, ci_state, git(work, "rev-parse", "HEAD") != head)
            reason = None
            if action == "open-bump":
                reason = open_bump(gh, repo, base, work, version, issue)
            elif action == "tag":
                reason = push_tag(gh, repo, work, version, head, issue)
            if reason:
                action, detail = "hold", reason
    if action == "hold":
        notified.once(f"{issue['html_url']}:{detail}", f"⚠️ {issue['html_url']} - {detail}")
    return action, f"{version} {detail or ''}".rstrip()


def run():
    gh = github(NAME)
    author = identity(gh)
    notified = Notified(NAME)
    now = datetime.now(timezone.utc)
    haberdasher = base64.b64decode(gh.get(HABERDASHER)["content"]).decode("utf-8")
    sources = haberdasher_sources(haberdasher)
    # A format change must alert, not silently stop every security release.
    if not sources:
        raise ValueError("haberdasher.yaml lists no sources")
    failed = []
    for repo in sorted(sources, key=str.lower):
        try:
            action, detail = handle(gh, repo, notified, now, author)
            print(f"{repo} {action} {detail}", flush=True)
        except Exception as error:  # noqa: BLE001 - one repository never stops the run.
            print(f"{repo} error {type(error).__name__}: {error}", flush=True)
            failed.append(f"{repo}: {type(error).__name__}: {error}")
    # A repository that fails every run never releases its fixes, so the health alert reports it.
    if failed:
        raise RuntimeError(f"{len(failed)} of {len(sources)} sources failed, first {failed[0]}")


def main():
    return run_with_health(NAME, run)


if __name__ == "__main__":
    sys.exit(main())
