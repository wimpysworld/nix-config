"""Cut releases without Linear.

Two things ask for a release. An open issue labelled `release`, with a
`release-version: X.Y.Z` line from the operator, asks for that version. A
security pull request merged since the latest release asks for the next patch,
or the next minor when a feat commit is unreleased, once a cooldown has passed;
the companion then opens the `release` issue itself. Either way it opens a
version bump pull request when package.json lags, waits for the merge companion
to merge it, tags the default branch head, and closes the issue.

The functions in the policy section make no network call, so the unit tests
cover them with plain values.
"""

import base64
import json
import re
import sys
import urllib.parse
from datetime import datetime, timedelta, timezone

from common import COMPANION_ACCOUNTS, OWNERS, Notified, github, run_with_health, send

NAME = "release-companion"
OPERATOR = "flexiondotorg"
HABERDASHER = "/repos/wimpysworld/Haberdasher/contents/haberdasher.yaml"
# The old companion waited this long after a security merge, so that related fixes land in one release.
COOLDOWN = timedelta(hours=2)
PACKAGE_FILES = ("package.json", "package-lock.json")

TAG = re.compile(r"(v?)([0-9]+)\.([0-9]+)\.([0-9]+)")
VERSION_LINE = re.compile(r"^[ \t]*release-version:[ \t]*(.*?)[ \t\r]*$", re.MULTILINE)
BREAKING = re.compile(r"^[a-z]+(?:\([^)]+\))?!:", re.IGNORECASE)
BREAKING_FOOTER = re.compile(r"^BREAKING[ -]CHANGE:", re.MULTILINE)
RELEASE_TITLE = re.compile(r"Release (v?[0-9]+\.[0-9]+\.[0-9]+)")
FEATURE = re.compile(r"^feat(?:\([^)]+\))?:", re.IGNORECASE)
SECURITY = re.compile(r"\bsecurity\b|\bcve-\d{4}-\d+\b|\bghsa-[a-z0-9-]+\b", re.IGNORECASE)

STATUS_QUERY = """
query($owner: String!, $repo: String!) {
  repository(owner: $owner, name: $repo) {
    isArchived
    defaultBranchRef { name target { oid ... on Commit { statusCheckRollup { state } } } }
    latestRelease { tagName publishedAt isDraft isPrerelease tagCommit { oid } }
  }
}
"""


# Policy. Every function in this section is pure.


def semver(text):
    match = TAG.fullmatch(text or "")
    return None if match is None else tuple(int(part) for part in match.groups()[1:])


def operator_version(texts, latest_tag):
    """Return the tag from the newest `release-version:` line in `texts`, or None without one.

    Accept only the next patch, minor, or major of `latest_tag`, with or without
    a `v`, and give it the prefix of `latest_tag`. Raise ValueError for any other
    value, so the release holds instead of guessing.
    """
    prefix = TAG.fullmatch(latest_tag).group(1)
    major, minor, patch = semver(latest_tag)
    allowed = {(major, minor, patch + 1), (major, minor + 1, 0), (major + 1, 0, 0)}
    for text in reversed(texts):
        values = VERSION_LINE.findall(text or "")
        if values:
            value = values[-1]
            if semver(value.removeprefix("v")) not in allowed or value.removeprefix("v").startswith("v"):
                raise ValueError(f"release-version: {value} is not the next patch, minor, or major of {latest_tag}")
            return prefix + value.removeprefix("v")
    return None


def is_security_pr(pr):
    labels = [label["name"].lower() for label in pr.get("labels") or []]
    return (
        pr["head"]["ref"].lower().startswith("security/")
        or any("security" in label or "cve-" in label or "ghsa-" in label for label in labels)
        or SECURITY.search(pr.get("title") or "") is not None
    )


def security_version(latest_tag, messages):
    """Return (tag, None) for the security release, or (None, reason) when it must hold."""
    major, minor, patch = semver(latest_tag)
    prefix = TAG.fullmatch(latest_tag).group(1)
    lines = [message.splitlines()[0].strip() if message else "" for message in messages]
    if any(BREAKING_FOOTER.search(message or "") for message in messages) or any(
        BREAKING.match(line) or "breaking change" in line.lower() or "breaking-change" in line.lower() for line in lines
    ):
        return None, f"a breaking change is unreleased since {latest_tag}"
    if any(FEATURE.match(line) for line in lines):
        return f"{prefix}{major}.{minor + 1}.0", None
    return f"{prefix}{major}.{minor}.{patch + 1}", None


def release_step(version, package_version, bump_prs, other_bumps, ci_state):
    """Return (action, detail) for a release of `version` from the default branch head.

    package_version is the package.json version at the head, or None when the
    repository has no package.json. bump_prs are the release/<version> pull
    requests, each with `merged` and `open`. other_bumps are the branches of
    open companion bump pull requests for any other version.
    """
    if package_version is not None and package_version != version:
        if semver(package_version) is None or semver(package_version) > semver(version):
            return "hold", f"package.json carries {package_version}, which a bump to {version} would not follow"
        if other_bumps:
            return "hold", f"close {', '.join(sorted(other_bumps))} first"
        if any(pr["open"] for pr in bump_prs):
            return "wait", "version bump pull request open"
        if any(pr["merged"] for pr in bump_prs):
            return "wait", "version bump merged, default branch head not read yet"
        if bump_prs:
            return "hold", "version bump pull request closed without a merge"
        return "open-bump", None
    if ci_state != "SUCCESS":
        return "wait", f"default branch checks are {ci_state}"
    return "tag", None


def bump_manifest(text, version, lock):
    """Return `text` with the package version set to `version`, as `npm version` sets it.

    Only the version strings change, so the file keeps its formatting. Raise
    ValueError when the result would differ from the expected JSON in any other way.
    """
    expected = json.loads(text)
    old = expected.get("version")
    if not isinstance(old, str):
        raise ValueError("no version field")
    expected["version"] = version
    root = (expected.get("packages") or {}).get("") if lock else None
    if isinstance(root, dict) and "version" in root:
        root["version"] = version
    pattern = re.compile(r'("version"\s*:\s*")' + re.escape(old) + '"')
    new = text
    for _ in range(2):
        new = pattern.sub(lambda match: match.group(1) + version + '"', new, count=1)
        if json.loads(new) == expected:
            return new
    raise ValueError("version fields do not match the expected layout")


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


# GitHub I/O.


def file_text(gh, repo, path, ref):
    """Return the text of `path` at `ref`, or None when it does not exist."""
    status, meta = gh.request("GET", f"/repos/{repo}/contents/{path}?ref={ref}", accept=(200, 404))
    if status == 404 or not isinstance(meta, dict):
        return None
    # The contents API leaves `content` empty above 1 MB, and a lock file can be larger.
    content = meta.get("content") if meta.get("encoding") == "base64" else None
    if not content:
        content = gh.get(f"/repos/{repo}/git/blobs/{meta['sha']}")["content"]
    return base64.b64decode(content).decode("utf-8")


def release_issues(gh):
    """Return the open `release` issues of each repository, newest first, keyed by lower-case owner/repo."""
    users = " ".join(f"user:{owner}" for owner in OWNERS)
    query = urllib.parse.quote(f"is:issue is:open label:release {users}")
    issues = {}
    for item in gh.pages(f"/search/issues?q={query}", key="items"):
        repo = "/".join(item["repository_url"].rsplit("/", 2)[-2:])
        if repo.split("/")[0].lower() in OWNERS:
            issues.setdefault(repo.lower(), []).append({**item, "repo": repo})
    return {key: sorted(found, key=lambda item: -item["number"]) for key, found in issues.items()}


def operator_texts(gh, repo, issue):
    texts = [issue.get("body") or ""] if (issue.get("user") or {}).get("login") == OPERATOR else []
    comments = gh.pages(f"/repos/{repo}/issues/{issue['number']}/comments")
    return texts + [c.get("body") or "" for c in comments if (c.get("user") or {}).get("login") == OPERATOR]


def due_security_release(gh, repo, status, now):
    """Return (tag, None, prs) for a due security release, or (None, reason, prs) when there is none."""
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
    if not merged:
        return None, None, []
    newest = max(datetime.fromisoformat(pr["merged_at"].replace("Z", "+00:00")) for pr in merged)
    if now - newest < COOLDOWN:
        return None, None, []
    tag, reason = security_version(latest, [c["commit"]["message"] for c in commits])
    return tag, reason, merged


def tag_exists(gh, repo, tag):
    status, _ = gh.request("GET", f"/repos/{repo}/git/ref/tags/{urllib.parse.quote(tag)}", accept=(200, 404))
    return status == 200


def close_issue(gh, repo, issue, text):
    if issue is None:
        return
    gh.request("POST", f"/repos/{repo}/issues/{issue['number']}/comments", {"body": text})
    gh.request("PATCH", f"/repos/{repo}/issues/{issue['number']}", {"state": "closed", "state_reason": "completed"})


def open_bump(gh, repo, status, version, issue, notified):
    head = status["defaultBranchRef"]["target"]["oid"]
    base = status["defaultBranchRef"]["name"]
    branch = f"release/{version}"
    title = f"chore(release): bump version to {version}"
    tree = []
    for path in PACKAGE_FILES:
        text = file_text(gh, repo, path, head)
        if text is not None:
            tree.append(
                {
                    "path": path,
                    "mode": "100644",
                    "type": "blob",
                    "content": bump_manifest(text, version, path != "package.json"),
                }
            )
    base_tree = gh.get(f"/repos/{repo}/git/commits/{head}")["tree"]["sha"]
    new_tree = gh.request("POST", f"/repos/{repo}/git/trees", {"base_tree": base_tree, "tree": tree})[1]["sha"]
    commit = gh.request("POST", f"/repos/{repo}/git/commits", {"message": title, "tree": new_tree, "parents": [head]})[
        1
    ]["sha"]
    status_code, _ = gh.request(
        "POST", f"/repos/{repo}/git/refs", {"ref": f"refs/heads/{branch}", "sha": commit}, accept=(201, 422)
    )
    if status_code == 422:
        notified.once(
            f"{repo}:{branch}:exists", f"⚠️ https://github.com/{repo} - {branch} exists without a pull request"
        )
        return
    body = f"Bumps the package version for the {version} release." + (f"\n\nRefs #{issue['number']}" if issue else "")
    pr = gh.request("POST", f"/repos/{repo}/pulls", {"title": title, "head": branch, "base": base, "body": body})[1]
    send(f"🤲🏻 {pr['html_url']} - {title}")


def create_tag(gh, repo, tag, head, issue):
    obj = gh.request("POST", f"/repos/{repo}/git/tags", {"tag": tag, "message": tag, "object": head, "type": "commit"})[
        1
    ]
    gh.request("POST", f"/repos/{repo}/git/refs", {"ref": f"refs/tags/{tag}", "sha": obj["sha"]})
    send(f"🏷️ https://github.com/{repo}/tree/{tag} - {repo} {tag}")
    close_issue(gh, repo, issue, f"Tagged {tag} at {head}.")


def handle(gh, repo, issues, notified, now, sources):
    owner, name = repo.split("/")
    status = gh.graphql(STATUS_QUERY, {"owner": owner, "repo": name})["repository"]
    latest = status["latestRelease"] or {}
    if status["isArchived"] or status["defaultBranchRef"] is None:
        return "skip", "archived or empty"
    # Other repositories use the `release` label too, so only an issue with an
    # operator version line asks for a release.
    issue, texts = None, []
    for candidate in issues:
        candidate_texts = operator_texts(gh, repo, candidate)
        if any(VERSION_LINE.search(text) for text in candidate_texts):
            issue, texts = candidate, candidate_texts
            break
    where = issue["html_url"] if issue else f"https://github.com/{repo}"
    if semver(latest.get("tagName")) is None or latest.get("isDraft") or latest.get("isPrerelease"):
        if issue:
            notified.once(f"{where}:no-release", f"⚠️ {where} - no stable release to version from")
        return "hold", "no stable latest release"
    head = status["defaultBranchRef"]["target"]["oid"]

    tag = None
    prefix = TAG.fullmatch(latest["tagName"]).group(1)
    own = next(
        (
            i
            for i in issues
            if (i.get("user") or {}).get("login") in COMPANION_ACCOUNTS and RELEASE_TITLE.fullmatch(i["title"])
        ),
        None,
    )
    if issue:
        # A requested tag that exists is done, even once its release becomes the latest.
        requested = [value for text in texts for value in VERSION_LINE.findall(text)][-1]
        if TAG.fullmatch(requested) and tag_exists(gh, repo, prefix + requested.removeprefix("v")):
            close_issue(gh, repo, issue, f"{prefix + requested.removeprefix('v')} exists.")
            return "done", f"{requested} exists"
        try:
            tag = operator_version(texts, latest["tagName"])
        except ValueError as error:
            notified.once(f"{where}:{error}", f"⚠️ {where} - {error}")
            return "hold", str(error)
    elif own:
        # Keep the version of the companion's open issue, so a later feat commit never opens a second bump.
        issue, where, tag = own, own["html_url"], RELEASE_TITLE.fullmatch(own["title"]).group(1)
        if not tag_exists(gh, repo, tag) and semver(tag) <= semver(latest["tagName"]):
            close_issue(gh, repo, issue, f"{latest['tagName']} is already released.")
            return "done", f"{latest['tagName']} released"
    elif repo.lower() in sources and head != (latest.get("tagCommit") or {}).get("oid"):
        tag, reason, prs = due_security_release(gh, repo, status, now)
        if reason:
            notified.once(
                f"{repo}:{latest['tagName']}:{reason}", f"⚠️ https://github.com/{repo} - security release held: {reason}"
            )
            return "hold", reason
        if tag and tag_exists(gh, repo, tag):
            return "skip", f"{tag} exists"
        if tag:
            fixes = "\n".join(f"- {pr['html_url']} {pr['title']}" for pr in prs)
            body = (
                f"Security fixes merged since {latest['tagName']}:\n\n{fixes}\n\n"
                f"The release companion tags {tag} once the version bump, if any, has merged and CI is green. "
                f"To release another version, comment `release-version: X.Y.Z`."
            )
            issue = gh.request(
                "POST", f"/repos/{repo}/issues", {"title": f"Release {tag}", "body": body, "labels": ["release"]}
            )[1]
            send(f"🛡️ {issue['html_url']} - Release {tag}")
        if issue:
            where = issue["html_url"]
    if tag is None:
        return "skip", "no release requested or due"
    if tag_exists(gh, repo, tag):
        close_issue(gh, repo, issue, f"{tag} already exists.")
        return "done", f"{tag} exists"

    version = tag.removeprefix("v")
    package = file_text(gh, repo, "package.json", head)
    package_version = None if package is None else json.loads(package).get("version")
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
    action, detail = release_step(version, package_version, bump_prs, other_bumps, ci_state)
    if action == "open-bump":
        try:
            open_bump(gh, repo, status, version, issue, notified)
        except ValueError as error:
            action, detail = "hold", f"cannot bump the package version: {error}"
    if action == "hold":
        notified.once(f"{where}:{detail}", f"⚠️ {where} - {detail}")
    elif action == "tag":
        create_tag(gh, repo, tag, head, issue)
    return action, f"{tag} {detail or ''}".rstrip()


def run():
    gh = github(NAME)
    notified = Notified(NAME)
    now = datetime.now(timezone.utc)
    haberdasher = base64.b64decode(gh.get(HABERDASHER)["content"]).decode("utf-8")
    sources = {repo.lower(): repo for repo in haberdasher_sources(haberdasher)}
    issues = release_issues(gh)
    for key in sorted(set(sources) | set(issues)):
        repo = issues[key][0]["repo"] if key in issues else sources[key]
        try:
            action, detail = handle(gh, repo, issues.get(key, []), notified, now, sources)
            print(f"{repo} {action} {detail}", flush=True)
        except Exception as error:  # noqa: BLE001 - one repository never stops the run.
            print(f"{repo} error {type(error).__name__}: {error}", flush=True)


def main():
    return run_with_health(NAME, run)


if __name__ == "__main__":
    sys.exit(main())
