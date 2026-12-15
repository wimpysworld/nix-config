"""Merge automated update pull requests when CI allows it.

The policy ports the automated classes of gh-bot-merge and the vendorHash
rule of gh-workflow-approve. decide() holds every merge decision and makes no
network call, so the unit tests cover it with plain dictionaries.
"""

import json
import os
import re
import socket
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timedelta, timezone
from pathlib import Path
from zoneinfo import ZoneInfo

API = "https://api.github.com"
TELEGRAM_API = "https://api.telegram.org"
OWNERS = ("wimpysworld", "linuxmatters", "quickemu-project", "noughtylinux", "oval-tutu", "flexiondotorg")
SEARCH_CLASSES = (
    "author:app/dependabot " + " ".join(f"user:{owner}" for owner in OWNERS),
    "author:app/github-actions " + " ".join(f"user:{owner}" for owner in OWNERS),
    "repo:wimpysworld/nix-config label:automated label:dependencies author:flexiondotorg",
)
WINDOW_END_HOUR = 8
# Merges per run. One per repository lets the others update before their
# turn, and the total bounds the damage that a gate defect can do in one run.
MAX_MERGES_PER_RUN = 5
# GitHub refuses reruns 30 days after a run starts; one day of margin avoids the boundary.
RERUN_MAX_AGE = timedelta(days=29)
OK_CONCLUSIONS = ("SUCCESS", "SKIPPED", "NEUTRAL")
VENDOR_HASH_LINE = re.compile(r'\s*vendorHash\s*=\s*"sha256-[A-Za-z0-9+/]{43}=";\s*')

CONTEXTS = """
contexts(first: 100) {
  pageInfo { hasNextPage }
  nodes {
    __typename
    ... on CheckRun { name status conclusion checkSuite { workflowRun { workflow { name } } } }
    ... on StatusContext { context state }
  }
}
"""

BASE_QUERY = (
    """
query($owner: String!, $repo: String!, $oid: GitObjectID!) {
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
query($owner: String!, $repo: String!, $number: Int!) {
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


class HttpError(Exception):
    def __init__(self, status, what):
        super().__init__(f"HTTP {status} for {what}")
        self.status = status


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


def classify(pr, owner, repo):
    if is_dependabot(pr):
        return "dependabot"
    if is_github_actions(pr):
        return "github-actions"
    if is_freshener(pr, owner, repo):
        return "freshener"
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


def decide(pr, runs, base_checks, viewer):
    """Return (action, detail) for one pull request.

    pr carries the normalised GraphQL fields, plus rebaseRequested: whether
    an "@dependabot rebase" comment exists after the head commit. runs are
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
    if pr["isCrossRepository"] or pr["headRepositoryOwner"].lower() != owner.lower():
        return "hold", "fork or cross-repository pull request"
    if not re.fullmatch(r"[0-9a-f]{40}", pr["headRefOid"]):
        return "hold", "no head commit"
    if pr["commitOid"] != pr["headRefOid"]:
        return "wait", "check rollup is not for the head commit"
    if pr_class == "freshener" and pr["changedFiles"] > len(pr["files"]):
        return "hold", "changed file list is incomplete"

    # Ported from gh-bot-merge: a person or review bot has asked for something.
    if pr["unresolvedThreads"] or pr["threadsTruncated"]:
        return "skip-notice", "unresolved review thread"
    if pr["reviewDecision"] == "CHANGES_REQUESTED" or any(r["state"] == "CHANGES_REQUESTED" for r in pr["latestReviews"]):
        return "skip-notice", "changes requested"

    conflicting = pr["mergeable"] == "CONFLICTING"
    if pr_class == "dependabot" and conflicting:
        if not pr["rebaseRequested"]:
            return "rebase", None
        return "hold", "still conflicting after @dependabot rebase"
    if conflicting:
        return "hold", "conflicting"
    # BEHIND means that the base requires up-to-date branches. Dependabot
    # refuses to rebase a branch that another account has pushed to, so a
    # rebase request that has not landed by the next slot falls back to a
    # base merge, which works for every class.
    if pr["mergeStateStatus"] == "BEHIND":
        if pr_class == "dependabot" and not pr["rebaseRequested"]:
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
        return "wait", "more than 100 checks"
    if any(check_pending(c) for c in rollup):
        return "wait", "checks pending"
    if not rollup and (pr_runs or pr_class == "freshener"):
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
        new_failures = failing - failing_names(base_checks)
        if new_failures:
            return "skip-notice", "failing: " + ", ".join(" / ".join(filter(None, key[1:])) for key in sorted(new_failures))

    approved = any(
        r["author"] == viewer and r["state"] == "APPROVED" and r["commit"] == pr["headRefOid"] for r in pr["latestReviews"]
    )
    return "merge", {"approve": not approved and pr["author"] != viewer}


# GitHub and Telegram I/O.


def read_secret(variable):
    return Path(os.environ[variable]).read_text(encoding="utf-8").strip()


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


# A redirect then surfaces as an HTTPError, so the token never follows it.
OPENER = urllib.request.build_opener(NoRedirect)


class GitHub:
    def __init__(self, token):
        self.token = token

    def request(self, method, path, body=None, accept=(200, 201, 204)):
        url = path if path.startswith("https://") else API + path
        data = None if body is None else json.dumps(body).encode("utf-8")
        request = urllib.request.Request(url, data=data, method=method)
        request.add_header("Authorization", f"Bearer {self.token}")
        request.add_header("Accept", "application/vnd.github+json")
        request.add_header("X-GitHub-Api-Version", "2022-11-28")
        request.add_header("User-Agent", "dependabot-companion")
        if data is not None:
            request.add_header("Content-Type", "application/json")
        try:
            with OPENER.open(request, timeout=30) as response:
                status, raw = response.status, response.read()
        except urllib.error.HTTPError as error:
            status, raw = error.code, error.read()
        if status not in accept:
            raise HttpError(status, f"{method} {path.split('?')[0]}")
        return status, json.loads(raw) if raw.strip() else None

    def get(self, path):
        return self.request("GET", path)[1]

    def pages(self, path, key=None):
        items, page = [], 1
        while True:
            separator = "&" if "?" in path else "?"
            data = self.get(f"{path}{separator}per_page=100&page={page}")
            batch = data[key] if key else data
            items.extend(batch)
            if len(batch) < 100:
                return items
            page += 1


def send(text):
    """Send one Telegram line, with one retry, and return whether it arrived.

    A failure never stops a merge.
    """
    for attempt in (1, 2):
        try:
            bot = read_secret("DEPENDABOT_COMPANION_TELEGRAM_BOT_TOKEN_FILE")
            raw_ids = read_secret("DEPENDABOT_COMPANION_TELEGRAM_CHAT_ID_FILE")
            chat_id = next(part for part in re.split(r"[\s,]+", raw_ids) if part)
            body = {"chat_id": chat_id, "text": text, "link_preview_options": {"is_disabled": True}}
            request = urllib.request.Request(
                f"{TELEGRAM_API}/bot{bot}/sendMessage",
                data=json.dumps(body, ensure_ascii=False).encode("utf-8"),
                headers={"Content-Type": "application/json"},
                method="POST",
            )
            with OPENER.open(request, timeout=20):
                return True
        except Exception as error:  # noqa: BLE001 - never stop a merge.
            status = getattr(error, "code", "")
            print(f"telegram: send attempt {attempt} failed: {type(error).__name__} {status}".rstrip(), flush=True)
            if attempt == 1:
                time.sleep(1)
    return False


def fetch_pr(gh, owner, repo, number):
    _, data = gh.request(
        "POST", "/graphql", {"query": PR_QUERY, "variables": {"owner": owner, "repo": repo, "number": number}}
    )
    if data.get("errors"):
        raise RuntimeError("GraphQL errors: " + "; ".join(e.get("message", "") for e in data["errors"]))
    repository = data["data"]["repository"]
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
        "rebaseRequested": False,
    }


def rebase_requested(gh, pr, viewer):
    since = urllib.parse.quote(pr["headCommittedDate"])
    comments = gh.pages(f"/repos/{pr['owner']}/{pr['repo']}/issues/{pr['number']}/comments?since={since}")
    return any(
        (c.get("user") or {}).get("login") == viewer
        and c.get("body", "").strip() == "@dependabot rebase"
        and c.get("created_at", "") >= pr["headCommittedDate"]
        for c in comments
    )


def base_checks(gh, pr):
    _, data = gh.request(
        "POST",
        "/graphql",
        {"query": BASE_QUERY, "variables": {"owner": pr["owner"], "repo": pr["repo"], "oid": pr["baseOid"]}},
    )
    if data.get("errors"):
        raise RuntimeError("GraphQL errors: " + "; ".join(e.get("message", "") for e in data["errors"]))
    commit = data["data"]["repository"]["object"] or {}
    return ((commit.get("statusCheckRollup") or {}).get("contexts") or {}).get("nodes") or []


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


def state_dir():
    base = os.environ.get("XDG_STATE_HOME") or str(Path.home() / ".local/state")
    return Path(base) / "dependabot-companion"


def state_path():
    return state_dir() / "notified.json"


def failing_path():
    # Present while runs fail, so one failure streak sends one alert.
    return state_dir() / "failing"


def load_notified():
    try:
        return set(json.loads(state_path().read_text(encoding="utf-8")))
    except (OSError, ValueError):
        return set()


def save_notified(notified):
    path = state_path()
    path.parent.mkdir(parents=True, exist_ok=True)
    temp = path.with_suffix(".tmp")
    temp.write_text(json.dumps(sorted(notified)), encoding="utf-8")
    temp.replace(path)


def merge(gh, pr, approve):
    path = f"/repos/{pr['owner']}/{pr['repo']}"
    head = pr["headRefOid"]
    line = f"{pr['url']} - {pr['title']}"
    if approve:
        gh.request("POST", f"{path}/pulls/{pr['number']}/reviews", {"event": "APPROVE", "commit_id": head})
        send(f"👍 {line}")
    status, _ = gh.request(
        "PUT",
        f"{path}/pulls/{pr['number']}/merge",
        {"merge_method": "squash", "sha": head},
        accept=(200, 405, 409),
    )
    if status != 200:
        return f"merge refused with HTTP {status}, retry next slot"
    send(f"🏁 {line}")
    # GitHub deletes the branch itself when the repository asks for it.
    if pr["deleteBranchOnMerge"]:
        return "merged"
    ref = urllib.parse.quote(pr["headRefName"], safe="/")
    try:
        # 404 and 422 mean that the branch is already gone.
        gh.request("DELETE", f"{path}/git/refs/heads/{ref}", accept=(204, 404, 422))
    except (HttpError, OSError) as error:
        reason = f"HTTP {error.status}" if isinstance(error, HttpError) else type(error).__name__
        print(f"{pr['url']} branch delete failed: {reason}", flush=True)
    return "merged"


def rerun(gh, path, pr, run_ids):
    """Rerun the failed jobs of each run."""
    done = 0
    try:
        for run_id in run_ids:
            gh.request("POST", f"{path}/actions/runs/{run_id}/rerun-failed-jobs")
            done += 1
    finally:
        if done:
            send(f"🔁 {pr['url']} - {pr['title']}")


def notify_once(pr, notified):
    """Send one ⚠️ line per head commit, so a held pull request reports once."""
    if pr["headRefOid"] not in notified:
        send(f"⚠️ {pr['url']} - {pr['title']}")
        notified.add(pr["headRefOid"])
        save_notified(notified)


def handle(gh, viewer, owner, repo, number, notified, may_merge):
    """Take one step on a pull request and return True when it merged."""
    pr = fetch_pr(gh, owner, repo, number)
    path = f"/repos/{owner}/{repo}"
    if is_dependabot(pr) and (pr["mergeable"] == "CONFLICTING" or pr["mergeStateStatus"] == "BEHIND"):
        pr["rebaseRequested"] = rebase_requested(gh, pr, viewer)
    runs = []
    if re.fullmatch(r"[0-9a-f]{40}", pr["headRefOid"]):
        runs = gh.pages(f"{path}/actions/runs?head_sha={pr['headRefOid']}", key="workflow_runs")
    base = base_checks(gh, pr) if pr["baseOid"] and failing_names(pr["statusCheckRollup"]) else []
    now = datetime.now(timezone.utc)
    for run in runs:
        if now - datetime.fromisoformat(run["created_at"]) > RERUN_MAX_AGE:
            run["run_attempt"] = 2

    action, detail = decide(pr, runs, base, viewer)
    note = ""
    line = f"{pr['url']} - {pr['title']}"
    if action == "rerun":
        rerun(gh, path, pr, detail)
    elif action == "rebase":
        gh.request("POST", f"{path}/issues/{number}/comments", {"body": "@dependabot rebase"})
        send(f"🤞🏻 {line}")
    elif action == "update-branch":
        gh.request("PUT", f"{path}/pulls/{number}/update-branch", {"expected_head_sha": pr["headRefOid"]}, accept=(202,))
        send(f"🤞🏻 {line}")
    elif action == "approve-runs":
        try:
            held = verify_vendor_hash(gh, pr, runs)
        except ValueError as error:
            action, note = "skip-notice", f"vendorHash verification failed: {error}"
            notify_once(pr, notified)
        else:
            for run_id in held:
                gh.request("POST", f"{path}/actions/runs/{run_id}/approve")
            send(f"▶️ {line}")
    elif action == "skip-notice":
        notify_once(pr, notified)
    elif action == "merge" and not may_merge:
        action, detail = "wait", "merge cap reached for this run"
    elif action == "merge":
        note = merge(gh, pr, detail["approve"])
        detail = None
    print(f"{pr['url']} {action} {note or detail or ''}".rstrip(), flush=True)
    return note == "merged"


def health_transition(was_failing, error, name, host):
    """Return the Telegram line for this run's outcome, or None, and whether runs now fail.

    One failure streak sends one alert, and the first success after it sends one
    recovery line. The message carries the exception type and text only, never a
    traceback.
    """
    if error is not None:
        message = None if was_failing else f"🚨 {name} on {host}: {type(error).__name__}: {error}"
        return message, True
    return (f"✅ {name} on {host}: recovered" if was_failing else None), False


def run():
    gh = GitHub(read_secret("DEPENDABOT_COMPANION_GITHUB_TOKEN_FILE"))
    viewer = gh.get("/user")["login"]
    notified = load_notified()
    seen = set()
    merged_repos = set()
    for qualifiers in SEARCH_CLASSES:
        query = urllib.parse.quote(f"is:pr is:open draft:false archived:false {qualifiers}")
        for item in gh.pages(f"/search/issues?q={query}", key="items"):
            owner, repo = item["repository_url"].rsplit("/", 2)[-2:]
            key = (owner.lower(), repo.lower(), item["number"])
            if owner.lower() not in OWNERS or key in seen:
                continue
            seen.add(key)
            may_merge = len(merged_repos) < MAX_MERGES_PER_RUN and key[:2] not in merged_repos
            try:
                if handle(gh, viewer, owner, repo, item["number"], notified, may_merge):
                    merged_repos.add(key[:2])
            except Exception as error:  # noqa: BLE001 - one pull request never stops the run.
                print(f"{item['html_url']} error {type(error).__name__}: {error}", flush=True)


def main():
    # --now skips the window guard for a manual run. The timer never passes it.
    now_requested = sys.argv[1:] == ["--now"]
    if not now_requested and datetime.now(ZoneInfo("Europe/London")).hour >= WINDOW_END_HOUR:
        print("outside the 00:00 to 08:00 Europe/London window", flush=True)
        return 0
    marker = failing_path()
    error = None
    try:
        run()
    except Exception as caught:  # noqa: BLE001 - report the failure, then exit non-zero.
        error = caught
        print(f"run failed: {type(error).__name__}: {error}", flush=True)
    message, failing = health_transition(marker.exists(), error, "dependabot-companion", socket.gethostname())
    # The streak advances only when the line arrived, so a lost alert is sent again next run.
    if message is None or send(message):
        if failing:
            marker.parent.mkdir(parents=True, exist_ok=True)
            marker.touch()
        else:
            marker.unlink(missing_ok=True)
    return 1 if error else 0


if __name__ == "__main__":
    sys.exit(main())
