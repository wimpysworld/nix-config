"""Merge approved pull requests when CI allows it.

The policy ports the automated classes of gh-bot-merge and the vendorHash
rule of gh-workflow-approve, and adds the version bump pull requests that the
release companion opens and the community pull requests that Martin set to the
`merge` stage in Linear. decide() holds every merge decision and makes no
network call, so the unit tests cover it with plain dictionaries. The review
companion shares decide() and approves; this companion merges only a head
that Martin or a companion account other than its author approved.
"""

import re
import sys
import tempfile
import urllib.parse
from datetime import datetime, timedelta, timezone

from common import (
    COMPANION_ACCOUNTS,
    OWNERS,
    HttpError,
    Notified,
    checkout,
    git,
    github,
    identity,
    release_recipe,
    run_with_health,
    send,
)
from linear_companion import merge_heads

NAME = "merge-companion"
# Martin and the sith agents that act for him. Their pull requests merge once
# the code reviewer has reviewed the head and every rule below holds.
AUTHORS = ("flexiondotorg", "sith-skrye", "sith-traya", "sith-zannah")
REVIEWER = "cubic-dev-ai"
USERS = " ".join(f"user:{owner}" for owner in OWNERS)
# The author searches also find the freshener and the release bumps.
SEARCH_CLASSES = (
    f"author:app/dependabot {USERS}",
    f"author:app/github-actions {USERS}",
    *(f"author:{login} {USERS}" for login in AUTHORS),
)
# Merges per run. One per repository lets the others update before their
# turn, and the total bounds the damage that a gate defect can do in one run.
MAX_MERGES_PER_RUN = 5
# quickget changes run about 105 checks, so the rollup is read in pages of 100, up to this many pages.
MAX_CHECK_PAGES = 10
# GitHub refuses reruns 30 days after a run starts; one day of margin avoids the boundary.
RERUN_MAX_AGE = timedelta(days=29)
OK_CONCLUSIONS = ("SUCCESS", "SKIPPED", "NEUTRAL")
VENDOR_HASH_LINE = re.compile(r'\s*vendorHash\s*=\s*"sha256-[A-Za-z0-9+/]{43}=";\s*')

CONTEXTS = """
contexts(first: 100, after: $after) {
  pageInfo { hasNextPage endCursor }
  nodes {
    __typename
    ... on CheckRun { name status conclusion checkSuite { workflowRun { workflow { name } } } }
    ... on StatusContext { context state }
  }
}
"""

BASE_QUERY = (
    """
query($owner: String!, $repo: String!, $oid: GitObjectID!, $after: String) {
  repository(owner: $owner, name: $repo) {
    object(oid: $oid) { ... on Commit { statusCheckRollup { """
    + CONTEXTS
    + """ } } }
  }
}
"""
)

PR_QUERY = (
    """
query($owner: String!, $repo: String!, $number: Int!, $after: String) {
  repository(owner: $owner, name: $repo) {
    isArchived deleteBranchOnMerge
    pullRequest(number: $number) {
      number url title state isDraft isCrossRepository
      headRepositoryOwner { login }
      author { __typename login }
      mergeable mergeStateStatus reviewDecision
      reviewThreads(first: 100) { pageInfo { hasNextPage } nodes { isResolved } }
      headRefName headRefOid baseRefName
      baseRef { target { oid } }
      labels(first: 100) { nodes { name } }
      changedFiles
      files(first: 100) { nodes { path } }
      latestReviews(first: 100) { nodes { author { login } state commit { oid } } }
      commits(last: 1) {
        nodes {
          commit {
            oid committedDate
            statusCheckRollup { """
    + CONTEXTS
    + """ }
          }
        }
      }
    }
  }
}
"""
)


# Policy. Every function in this section is pure.


def is_dependabot(pr):
    return pr["author"] in ("app/dependabot", "dependabot[bot]") and pr["headRefName"].startswith("dependabot/")


def is_github_actions(pr):
    branch = pr["headRefName"]
    return pr["author"] in ("app/github-actions", "github-actions[bot]") and (
        branch in ("update_flake_lock_action", "ci/update-electron-toolchain", "tailor-alter")
        or branch.startswith("freshen/")
        or re.fullmatch(r"ci/nix-hash-[0-9A-Za-z._-]+", branch) is not None
    )


def is_freshener(pr, owner, repo):
    labels = set(pr["labels"])
    files = pr["files"]
    return (
        owner.lower() == "wimpysworld"
        and repo.lower() == "nix-config"
        and pr["author"] == "flexiondotorg"
        and {"automated", "dependencies"} <= labels
        and re.fullmatch(r"[a-z0-9-]+-[0-9A-Za-z._-]+", pr["headRefName"]) is not None
        and len(files) > 0
        and all(
            re.fullmatch(r"pkgs/[A-Za-z0-9._-]+/default\.nix|flake\.nix|flake\.lock", path) is not None
            and path not in ("pkgs/./default.nix", "pkgs/../default.nix")
            for path in files
        )
    )


def is_release_bump(pr):
    return (
        pr["author"] in COMPANION_ACCOUNTS
        and re.fullmatch(r"release/[0-9]+\.[0-9]+\.[0-9]+", pr["headRefName"]) is not None
    )


def classify(pr, owner, repo):
    if is_dependabot(pr):
        return "dependabot"
    if is_github_actions(pr):
        return "github-actions"
    if is_freshener(pr, owner, repo):
        return "freshener"
    if is_release_bump(pr):
        return "release"
    if pr["author"] in AUTHORS:
        return "author"
    # The `merge` stage in Linear, set by Martin or by the contribution companion's verdict gate, is the only sign-off for a community pull request.
    if pr["mergeHead"]:
        return "community"
    return None


def check_key(check):
    # Jobs of different workflows can share a name, and a status context can
    # share a name with a job, so neither may stand in for the other.
    if "context" in check:
        return ("status", check["context"] or "unknown")
    workflow = (((check.get("checkSuite") or {}).get("workflowRun") or {}).get("workflow") or {}).get("name") or ""
    return ("run", workflow, check.get("name") or "unknown")


def check_ok(check):
    if "status" in check or "conclusion" in check:
        return (check.get("status") or "").upper() == "COMPLETED" and (check.get("conclusion") or "").upper() in OK_CONCLUSIONS
    return (check.get("state") or "").upper() == "SUCCESS"


def check_pending(check):
    if "status" in check or "conclusion" in check:
        return (check.get("status") or "").upper() != "COMPLETED"
    return (check.get("state") or "").upper() in ("PENDING", "EXPECTED")


def failing_names(checks):
    return {check_key(c) for c in checks if not check_ok(c) and not check_pending(c)}


def is_held(run):
    return "action_required" in (run.get("status"), run.get("conclusion"))


def approved_on_head(pr):
    """Return whether Martin or a companion account other than the author approved the head commit.

    The code reviewer's approval does not count, so a companion still approves after it.
    """
    return any(
        r["state"] == "APPROVED" and r["commit"] == pr["headRefOid"] and r["author"] in AUTHORS and r["author"] != pr["author"]
        for r in pr["latestReviews"]
    )


def decide(pr, runs, base_checks, viewer):
    """Return (action, detail) for one pull request.

    pr carries the normalised GraphQL fields, plus rebaseRequested: whether
    an account in AUTHORS commented "@dependabot rebase" or "@dependabot
    recreate" after the head commit, extraCommits: how many commits
    Dependabot did not author, and foreignAuthor: the login of the first
    extra commit that is neither our base merge nor a GitHub Actions commit,
    or "". runs are
    the REST workflow runs for the head commit. base_checks are the check
    runs and statuses on the base branch head.
    """
    owner, repo = pr["owner"], pr["repo"]
    pr_class = classify(pr, owner, repo)
    rollup = pr["statusCheckRollup"]

    if pr["isArchived"] or pr["state"] != "OPEN" or pr["isDraft"]:
        return "hold", "archived, closed, or draft"
    if pr_class is None:
        return "hold", "matches no automated class"
    if any(label.lower() == "team:do-not-merge" for label in pr["labels"]):
        return "hold", "carries team:do-not-merge"
    community = pr_class == "community"
    # A community pull request usually comes from a fork. The companions never write to its branch.
    if not community and (pr["isCrossRepository"] or pr["headRepositoryOwner"].lower() != owner.lower()):
        return "hold", "fork or cross-repository pull request"
    if not re.fullmatch(r"[0-9a-f]{40}", pr["headRefOid"]):
        return "hold", "no head commit"
    # A commit after the assessment needs a new one, and the Linear companion moves the item out of `merge`.
    if community and pr["headRefOid"] != pr["mergeHead"]:
        return "hold", "head differs from the assessed head"
    if pr["commitOid"] != pr["headRefOid"]:
        return "wait", "check rollup is not for the head commit"
    if pr_class == "freshener" and pr["changedFiles"] > len(pr["files"]):
        return "hold", "changed file list is incomplete"

    # Ported from gh-bot-merge: a person or review bot has asked for something.
    # An author's pull request is still being worked on, so it waits without a notice.
    asked = "wait" if pr_class == "author" else "skip-notice"
    if pr["unresolvedThreads"] or pr["threadsTruncated"]:
        return asked, "unresolved review thread"
    if pr["reviewDecision"] == "CHANGES_REQUESTED" or any(r["state"] == "CHANGES_REQUESTED" for r in pr["latestReviews"]):
        return asked, "changes requested"

    conflicting = pr["mergeable"] == "CONFLICTING"
    # Dependabot refuses to rebase a branch with commits that it did not
    # author, and recreate discards those commits.
    if pr_class == "dependabot" and conflicting:
        if pr["foreignAuthor"]:
            return "hold", f"edited by {pr['foreignAuthor']}, recreate would discard it"
        if pr["rebaseRequested"]:
            return "hold", "still conflicting after a @dependabot request"
        if pr["extraCommits"]:
            return "recreate", None
        return "rebase", None
    if conflicting:
        return ("skip-notice" if community else "hold"), "conflicting"
    # BEHIND means that the base requires up-to-date branches. A rebase
    # request that has not landed by the next slot, or a branch with extra
    # commits, falls back to a base merge, which works for every class but
    # community, whose author updates the branch.
    if pr["mergeStateStatus"] == "BEHIND":
        if community:
            return "skip-notice", "behind its base"
        if pr_class == "dependabot" and not pr["rebaseRequested"] and not pr["extraCommits"]:
            return "rebase", None
        return "update-branch", None
    if pr["mergeable"] != "MERGEABLE":
        return "wait", f"mergeable={pr['mergeable']}"

    pr_runs = [r for r in runs if r.get("event") == "pull_request" and r.get("head_sha") == pr["headRefOid"]]
    held = sorted({r["id"] for r in pr_runs if is_held(r)})
    if held and pr_class == "dependabot" and pr["headRefName"].startswith("dependabot/go_modules/"):
        return "approve-runs", held
    # Held runs never appear in statusCheckRollup, so wait for every
    # pull_request run on the head to finish.
    unfinished = [r for r in pr_runs if is_held(r) or r.get("status") != "completed"]
    if unfinished:
        return "wait", "pull_request runs held, queued, or in progress"
    if pr["rollupTruncated"]:
        return "wait", f"more than {MAX_CHECK_PAGES * 100} checks"
    if any(check_pending(c) for c in rollup):
        return "wait", "checks pending"
    if not rollup and (pr_runs or pr_class in ("freshener", "release", "author", "community")):
        return "wait", "checks have not registered"

    failing = failing_names(rollup)
    if failing:
        rerun = sorted(
            {
                r["id"]
                for r in pr_runs
                if r.get("conclusion") not in ("success", "skipped", "neutral") and r.get("run_attempt") == 1
            }
        )
        if rerun:
            return "rerun", rerun
        # An author's or community pull request needs every check green, even one that also fails on the base.
        new_failures = failing if pr_class in ("author", "community") else failing - failing_names(base_checks)
        if new_failures:
            return "skip-notice", "failing: " + ", ".join(" / ".join(filter(None, key[1:])) for key in sorted(new_failures))

    # The review and its findings arrive together, so a review of the head means that no finding is still to come.
    if pr_class == "author" and not any(
        r["author"] == REVIEWER and r["commit"] == pr["headRefOid"] for r in pr["latestReviews"]
    ):
        return "wait", f"{REVIEWER} has not reviewed the head"

    approved = approved_on_head(pr)
    # GitHub refuses a self-approval, so another host reviews a companion's own pull request.
    if pr["author"] == viewer and not approved:
        return "wait", "another companion reviews its own pull request"

    # Regenerating a bump runs the project's recipe, so it comes last. Both
    # companions check it, because the Moltis agents can also approve as a
    # companion account.
    if pr_class == "release" and pr["bumpMatches"] is None:
        return "verify-bump", None
    if pr_class == "release" and not pr["bumpMatches"]:
        return "skip-notice", "differs from the bump that just release commits"

    if approved:
        return "merge", None
    return "approve", None


# GitHub and Telegram I/O.


def fetch_pr(gh, owner, repo, number):
    repository = gh.graphql(PR_QUERY, {"owner": owner, "repo": repo, "number": number})["repository"]
    node = repository["pullRequest"]
    author = node.get("author") or {}
    login = author.get("login") or ""
    # Bot logins follow the gh convention (app/<name>) that the policy ports.
    if author.get("__typename") == "Bot":
        login = f"app/{login}"
    commit = (node["commits"]["nodes"] or [{}])[0].get("commit") or {}
    contexts = (commit.get("statusCheckRollup") or {}).get("contexts") or {}
    rollup = contexts.get("nodes") or []
    return {
        "owner": owner,
        "repo": repo,
        "number": node["number"],
        "url": node["url"],
        "title": node["title"],
        "state": node["state"],
        "isArchived": repository["isArchived"],
        "deleteBranchOnMerge": repository["deleteBranchOnMerge"],
        "isDraft": node["isDraft"],
        "isCrossRepository": node["isCrossRepository"],
        "headRepositoryOwner": (node.get("headRepositoryOwner") or {}).get("login") or "",
        "author": login,
        "mergeable": node["mergeable"],
        "mergeStateStatus": node["mergeStateStatus"],
        "reviewDecision": node["reviewDecision"],
        "unresolvedThreads": sum(not t["isResolved"] for t in node["reviewThreads"]["nodes"]),
        "threadsTruncated": node["reviewThreads"]["pageInfo"]["hasNextPage"],
        "headRefName": node["headRefName"] or "",
        "headRefOid": node["headRefOid"] or "",
        "headCommittedDate": commit.get("committedDate") or "",
        "baseRefName": node["baseRefName"],
        "baseOid": ((node.get("baseRef") or {}).get("target") or {}).get("oid") or "",
        "labels": [label["name"] for label in node["labels"]["nodes"]],
        "changedFiles": node["changedFiles"],
        "files": [f["path"] for f in node["files"]["nodes"]] if node.get("files") else [],
        "latestReviews": [
            {
                "author": (r.get("author") or {}).get("login") or "",
                "state": r["state"],
                "commit": (r.get("commit") or {}).get("oid") or "",
            }
            for r in node["latestReviews"]["nodes"]
        ],
        "commitOid": commit.get("oid") or "",
        "statusCheckRollup": rollup,
        "rollupTruncated": bool((contexts.get("pageInfo") or {}).get("hasNextPage")),
        "rollupCursor": (contexts.get("pageInfo") or {}).get("endCursor"),
        "rebaseRequested": False,
        "extraCommits": 0,
        "foreignAuthor": "",
        "bumpMatches": None,
        "mergeHead": None,
    }


def rebase_requested(gh, pr):
    since = urllib.parse.quote(pr["headCommittedDate"])
    comments = gh.pages(f"/repos/{pr['owner']}/{pr['repo']}/issues/{pr['number']}/comments?since={since}")
    return any(
        ((c.get("user") or {}).get("login") or "").lower() in AUTHORS
        and c.get("body", "").strip() in ("@dependabot rebase", "@dependabot recreate")
        and c.get("created_at", "") >= pr["headCommittedDate"]
        for c in comments
    )


def extra_commits(gh, pr):
    """Return how many commits Dependabot did not author, and the login of the first foreign one or ""."""
    commits = gh.pages(f"/repos/{pr['owner']}/{pr['repo']}/pulls/{pr['number']}/commits")
    extra = [c for c in commits if (c.get("author") or {}).get("login") != "dependabot[bot]"]
    for c in extra:
        author = (c.get("author") or {}).get("login") or ""
        committer = (c.get("committer") or {}).get("login") or ""
        ours_merge = len(c.get("parents") or []) > 1 and (author.lower() in AUTHORS or committer.lower() in AUTHORS)
        if not ours_merge and author != "github-actions[bot]":
            return len(extra), author or c["commit"]["author"].get("name") or "unknown"
    return len(extra), ""


def checks_after(gh, owner, repo, oid, after):
    """Return the checks on commit `oid` after the cursor `after`, and whether more remain after MAX_CHECK_PAGES."""
    nodes = []
    for _ in range(MAX_CHECK_PAGES):
        data = gh.graphql(BASE_QUERY, {"owner": owner, "repo": repo, "oid": oid, "after": after})
        contexts = (((data["repository"]["object"] or {}).get("statusCheckRollup")) or {}).get("contexts") or {}
        nodes += contexts.get("nodes") or []
        page = contexts.get("pageInfo") or {}
        if not page.get("hasNextPage"):
            return nodes, False
        after = page.get("endCursor")
    return nodes, True


def base_checks(gh, pr):
    return checks_after(gh, pr["owner"], pr["repo"], pr["baseOid"], None)[0]


def verify_vendor_hash(gh, pr, runs):
    """Port of approve_dependabot_vendor_hash in gh-workflow-approve.

    Return the held run IDs to approve, or raise ValueError with the reason.
    """
    head = pr["headRefOid"]
    path = f"/repos/{pr['owner']}/{pr['repo']}"
    rest = gh.get(f"{path}/pulls/{pr['number']}")
    if rest["state"] != "open" or rest["draft"] is not False:
        raise ValueError("pull request is not open or is a draft")
    head_repo, base_repo = rest["head"].get("repo") or {}, rest["base"]["repo"]
    if not head_repo.get("full_name") or head_repo["full_name"] != base_repo["full_name"]:
        raise ValueError("pull request is cross-repository")
    if head_repo["owner"]["login"] != base_repo["owner"]["login"]:
        raise ValueError("pull request is cross-repository")
    if rest["user"]["login"] not in ("dependabot[bot]", "app/dependabot"):
        raise ValueError("author is not Dependabot")
    if not rest["head"]["ref"].startswith("dependabot/go_modules/"):
        raise ValueError("head branch is not dependabot/go_modules/")
    if rest["head"]["sha"] != head:
        raise ValueError("head moved")

    commits = gh.pages(f"{path}/pulls/{pr['number']}/commits")
    if len(commits) < 2:
        raise ValueError("needs Dependabot commits and one fix commit")
    last = commits[-1]
    if last["sha"] != head:
        raise ValueError("last commit is not the head")
    for c in commits[:-1]:
        if (c.get("author") or {}).get("login") != "dependabot[bot]" or not c["commit"]["verification"]["verified"]:
            raise ValueError("a commit before the head is not a verified Dependabot commit")
    if len(last.get("parents") or []) != 1 or last["parents"][0]["sha"] != commits[-2]["sha"]:
        raise ValueError("head commit parent is not the previous commit")
    if (last.get("author") or {}).get("login") != "github-actions[bot]":
        raise ValueError("head commit author is not github-actions[bot]")

    commit = gh.get(f"{path}/commits/{head}")
    files = commit.get("files") or []
    if commit.get("sha") != head or len(files) != 1:
        raise ValueError("head commit must change exactly one file")
    changed = files[0]
    if changed["filename"] != "nix/package.nix" or changed["status"] != "modified":
        raise ValueError("head commit must modify only nix/package.nix")
    if changed["additions"] != 1 or changed["deletions"] != 1:
        raise ValueError("head commit must add one line and delete one line")
    lines = [line for line in (changed.get("patch") or "").split("\n") if line[:1] in ("+", "-")]
    if len(lines) != 2 or sorted(line[0] for line in lines) != ["+", "-"]:
        raise ValueError("patch must hold one removed and one added line")
    if not all(VENDOR_HASH_LINE.fullmatch(line[1:]) for line in lines):
        raise ValueError("head commit changes a line other than vendorHash")

    held = [r for r in runs if r.get("event") == "pull_request" and is_held(r)]
    for run in held:
        if run.get("head_sha") != head:
            raise ValueError("a held run does not belong to the head commit")
        if (run.get("actor") or {}).get("login") != "github-actions[bot]":
            raise ValueError("a held run was not triggered by github-actions[bot]")
        if not isinstance(run.get("id"), int) or run["id"] < 1:
            raise ValueError("a held run has no valid id")
    return sorted({r["id"] for r in held})


def bump_matches(gh, pr, author):
    """Return whether `just release` at the merge base commits exactly the tree of the pull request head.

    The Moltis agents share the companion accounts, so the author alone never
    proves that a release bump is only a bump.
    """
    head = pr["headRefOid"]
    with tempfile.TemporaryDirectory(prefix=f"{NAME}-") as work:
        checkout(gh.token, f"{pr['owner']}/{pr['repo']}", pr["baseRefName"], pr["baseOid"], work)
        git(work, "fetch", "--quiet", "origin", head, token=gh.token)
        base = git(work, "merge-base", "HEAD", head)
        git(work, "checkout", "--quiet", "-B", pr["baseRefName"], base, token=gh.token)
        # A recipe that fails here, such as one without a dev shell for this platform,
        # raises, so the other hosts decide instead of a misleading hold.
        if not release_recipe(work, pr["headRefName"].removeprefix("release/"), author):
            return False
        made = git(work, "rev-parse", "HEAD")
        return made != base and git(work, "rev-parse", f"{made}^{{tree}}") == git(work, "rev-parse", f"{head}^{{tree}}")


def merge(gh, pr, notified):
    path = f"/repos/{pr['owner']}/{pr['repo']}"
    head = pr["headRefOid"]
    line = f"{pr['url']} - {pr['title']}"
    status, _ = gh.request(
        "PUT",
        f"{path}/pulls/{pr['number']}/merge",
        {"merge_method": "squash", "sha": head},
        accept=(200, 405, 409),
    )
    if status != 200:
        # 405 means that a rule blocks the merge, such as a required check that
        # also fails on the base, so it reports once. 409 means that the head moved.
        if status == 405:
            notified.once(head, f"✋🏻 {line}")
        return f"merge refused with HTTP {status}, retry next slot"
    send(f"🏁 {line}")
    # GitHub deletes the branch itself when the repository asks for it. A fork's
    # branch lives in the fork, and the same name in the base is another branch.
    if pr["deleteBranchOnMerge"] or pr["isCrossRepository"]:
        return "merged"
    ref = urllib.parse.quote(pr["headRefName"], safe="/")
    try:
        # 404 and 422 mean that the branch is already gone.
        gh.request("DELETE", f"{path}/git/refs/heads/{ref}", accept=(204, 404, 422))
    except (HttpError, OSError) as error:
        reason = f"HTTP {error.status}" if isinstance(error, HttpError) else type(error).__name__
        print(f"{pr['url']} branch delete failed: {reason}", flush=True)
    return "merged"


def rerun(gh, path, pr, run_ids, runs):
    """Rerun the failed jobs of each run, and report each run by its own URL."""
    by_id = {r["id"]: r for r in runs}
    for run_id in run_ids:
        gh.request("POST", f"{path}/actions/runs/{run_id}/rerun-failed-jobs")
        run = by_id.get(run_id, {})
        url = run.get("html_url") or f"{pr['url'].split('/pull/')[0]}/actions/runs/{run_id}"
        send(f"🤞🏻 {url} - {run.get('name') or 'workflow'} rerun for {pr['title']}")


def candidates(gh, merging):
    """Yield (owner, repo, number, url) once for each open pull request in the searched classes and in `merge`."""
    seen = set()
    for qualifiers in SEARCH_CLASSES:
        query = urllib.parse.quote(f"is:pr is:open draft:false archived:false {qualifiers}")
        for item in gh.pages(f"/search/issues?q={query}", key="items"):
            owner, repo = item["repository_url"].rsplit("/", 2)[-2:]
            key = (owner.lower(), repo.lower(), item["number"])
            if owner.lower() not in OWNERS or key in seen:
                continue
            seen.add(key)
            yield owner, repo, item["number"], item["html_url"]
    for owner, repo, number in sorted(merging):
        if owner in OWNERS and (owner, repo, number) not in seen:
            yield owner, repo, number, f"https://github.com/{owner}/{repo}/pull/{number}"


def community_merge():
    """Return the assessed head of each community pull request in `merge`, keyed by (owner, repo, number).

    A failure to read Linear returns an empty map and the error, so automated updates still merge.
    """
    try:
        return merge_heads(), None
    except Exception as error:  # noqa: BLE001 - Linear never stops the other classes.
        return {}, error


def gather(gh, viewer, owner, repo, number, merging):
    """Return a pull request, the workflow runs on its head, and the base checks that decide() needs."""
    pr = fetch_pr(gh, owner, repo, number)
    pr["mergeHead"] = merging.get((owner.lower(), repo.lower(), number))
    if pr["rollupTruncated"] and pr["commitOid"]:
        rest, pr["rollupTruncated"] = checks_after(gh, owner, repo, pr["commitOid"], pr["rollupCursor"])
        pr["statusCheckRollup"] = pr["statusCheckRollup"] + rest
    path = f"/repos/{owner}/{repo}"
    if is_dependabot(pr) and (pr["mergeable"] == "CONFLICTING" or pr["mergeStateStatus"] == "BEHIND"):
        pr["rebaseRequested"] = rebase_requested(gh, pr)
        pr["extraCommits"], pr["foreignAuthor"] = extra_commits(gh, pr)
    runs = []
    if re.fullmatch(r"[0-9a-f]{40}", pr["headRefOid"]):
        runs = gh.pages(f"{path}/actions/runs?head_sha={pr['headRefOid']}", key="workflow_runs")
    base = base_checks(gh, pr) if pr["baseOid"] and failing_names(pr["statusCheckRollup"]) else []
    now = datetime.now(timezone.utc)
    for run in runs:
        if now - datetime.fromisoformat(run["created_at"]) > RERUN_MAX_AGE:
            run["run_attempt"] = 2
    return pr, runs, base


def handle(gh, viewer, author, owner, repo, number, notified, may_merge, merging):
    """Take one step on a pull request and return True when it merged."""
    pr, runs, base = gather(gh, viewer, owner, repo, number, merging)
    path = f"/repos/{owner}/{repo}"
    action, detail = decide(pr, runs, base, viewer)
    if action == "verify-bump" and may_merge:
        pr["bumpMatches"] = bump_matches(gh, pr, author)
        action, detail = decide(pr, runs, base, viewer)
    note = ""
    line = f"{pr['url']} - {pr['title']}"
    if action == "rerun":
        rerun(gh, path, pr, detail, runs)
    elif action in ("rebase", "recreate"):
        gh.request("POST", f"{path}/issues/{number}/comments", {"body": f"@dependabot {action}"})
        send(f"🤞🏻 {line}: {action} requested")
    elif action == "update-branch":
        gh.request("PUT", f"{path}/pulls/{number}/update-branch", {"expected_head_sha": pr["headRefOid"]}, accept=(202,))
        send(f"🤞🏻 {line}: branch updated")
    elif action == "approve-runs":
        try:
            held = verify_vendor_hash(gh, pr, runs)
        except ValueError as error:
            action, note = "skip-notice", f"vendorHash verification failed: {error}"
            notified.once(pr["headRefOid"], f"✋🏻 {line}")
        else:
            for run_id in held:
                gh.request("POST", f"{path}/actions/runs/{run_id}/approve")
            send(f"🤞🏻 {line}: held runs approved")
    elif action == "skip-notice":
        notified.once(pr["headRefOid"], f"✋🏻 {line}")
    elif action == "approve":
        action, detail = "wait", "the review companion approves first"
    elif action in ("merge", "verify-bump") and not may_merge:
        action, detail = "wait", "merge cap reached for this run"
    elif action == "merge":
        note = merge(gh, pr, notified)
    print(f"{pr['url']} {action} {note or detail or ''}".rstrip(), flush=True)
    return note == "merged"


def run():
    gh = github(NAME)
    viewer = gh.get("/user")["login"]
    author = identity(gh)
    notified = Notified(NAME)
    merging, failure = community_merge()
    merged_repos = set()
    for owner, repo, number, url in candidates(gh, merging):
        key = (owner.lower(), repo.lower())
        may_merge = len(merged_repos) < MAX_MERGES_PER_RUN and key not in merged_repos
        try:
            if handle(gh, viewer, author, owner, repo, number, notified, may_merge, merging):
                merged_repos.add(key)
        except Exception as error:  # noqa: BLE001 - one pull request never stops the run.
            print(f"{url} error {type(error).__name__}: {error}", flush=True)
    # A Linear failure reaches the health alert once the automated classes are done.
    if failure:
        raise RuntimeError(f"Linear unavailable, no community pull requests: {type(failure).__name__}: {failure}")


def main():
    return run_with_health(NAME, run)


if __name__ == "__main__":
    sys.exit(main())
