"""Track community issues and pull requests in Linear.

Each run compares every open community item with the Community Contributions
issues in Linear. It creates Linear issues for at most CREATE_CAP untracked
items, oldest first, moves an item to `assess` when its author answers, its head
moves, or it reopens, returns a command that does not fit the item's type to `decide`,
and closes the Linear issue when the GitHub item closes. decide() holds every transition
and makes no network call, so the unit tests cover it with plain dictionaries. The
companion never posts a comment and never sets any other stage.
"""

import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime

from common import API, COMPANION_ACCOUNTS, OPENER, OWNERS, HttpError, github, read_secret, run_with_health, send

NAME = "linear-companion"
LINEAR_API = "https://api.linear.app/graphql"
# Linear opens an issue from its key alone, so Telegram lines omit the title slug.
LINEAR_ISSUE = "https://linear.app/wimpress/issue/"
TEAM_ID = "a8d7fe59-e5da-43ca-b837-6ccd9fcf6a29"
PROJECT_ID = "4274360a-4bcd-4b21-91ea-2e894b02e7c9"
# Search results name apps by their bot login.
SKIP_AUTHORS = ("flexiondotorg", *COMPANION_ACCOUNTS, "dependabot[bot]", "github-actions[bot]")
# The reviewers whose change request blocks a pull request.
TRUSTED = ("flexiondotorg", *COMPANION_ACCOUNTS)
CREATE_CAP = 2
# Martin's commands that fit one item type, mapped to whether that type is a pull request.
COMMAND_TYPES = {"merge": True, "implement": False}
# The status that each stage shows, so Todo holds only the items that wait for Martin.
STAGE_STATUS = {
    "assess": "Backlog",
    "decide": "Todo",
    "waiting": "In Progress",
    "implement": "In Progress",
    "merge": "In Review",
    "ask": "In Progress",
    "decline": "In Progress",
    "approve": "Todo",
}

SETUP_QUERY = """
query($team: String!, $labels: IssueLabelFilter) {
  team(id: $team) { states { nodes { id name } } }
  issueLabels(first: 250, filter: $labels) { nodes { id name parent { id name } } }
}
"""

# Archived issues are left out by default. The small page sizes keep the query complexity under Linear's limit.
PROJECT_ISSUES_QUERY = """
query($project: String!, $team: ID, $after: String) {
  project(id: $project) {
    issues(first: 250, after: $after, filter: { team: { id: { eq: $team } } }) {
      nodes { id identifier state { type name } completedAt canceledAt labels(first: 20) { nodes { id } } attachments(first: 10) { nodes { id url metadata } } }
      pageInfo { hasNextPage endCursor }
    }
  }
}
"""

ATTACHMENTS_QUERY = """
query($url: String!) {
  attachmentsForURL(url: $url, first: 10) { nodes { issue { identifier archivedAt team { id } } } }
}
"""

HISTORY_QUERY = """
query($id: String!, $after: String) {
  issue(id: $id) {
    history(first: 250, after: $after) { nodes { createdAt addedLabelIds } pageInfo { hasNextPage endCursor } }
  }
}
"""

ISSUE_CREATE = """
mutation($input: IssueCreateInput!) { issueCreate(input: $input) { success issue { id identifier } } }
"""

ISSUE_UPDATE = """
mutation($id: String!, $input: IssueUpdateInput!) { issueUpdate(id: $id, input: $input) { success } }
"""

ISSUE_DELETE = """
mutation($id: String!) { issueDelete(id: $id) { success } }
"""

ATTACHMENT_CREATE = """
mutation($input: AttachmentCreateInput!) { attachmentCreate(input: $input) { success } }
"""

ATTACHMENT_DELETE = """
mutation($id: String!) { attachmentDelete(id: $id) { success } }
"""

LABEL_CREATE = """
mutation($input: IssueLabelCreateInput!) { issueLabelCreate(input: $input) { success issueLabel { id } } }
"""


# Policy. Every function in this section is pure.


def changes_requested(reviews):
    """Return True when a trusted reviewer's latest decision on the pull request is a change request."""
    latest = {}
    for review in reviews:
        login = (review.get("user") or {}).get("login")
        if login in TRUSTED and review["state"] in ("APPROVED", "CHANGES_REQUESTED", "DISMISSED"):
            latest[login] = review["state"]
    return "CHANGES_REQUESTED" in latest.values()


def decide(item, issue):
    """Return (action, stage, status) for one GitHub item and its Linear issue, or None.

    item: state, merged, state_reason, is_pr, head, author_comment_at, reopened_at.
    issue: stage, state_type, status, head, waiting_at, closed_at; None when no Linear issue exists.
    status is the Linear status name. An open issue with a stage always ends in its STAGE_STATUS.
    """
    is_open = item["state"] == "open"
    if issue is None:
        return ("create", "assess", None) if is_open else None
    if not is_open:
        if issue["stage"] or issue["state_type"] not in ("completed", "canceled"):
            done = item["merged"] if item["is_pr"] else item["state_reason"] == "completed"
            return "close", None, "Done" if done else "Canceled"
        return None
    if issue["state_type"] in ("completed", "canceled"):
        # Martin can close a Linear issue while its item stays open, so only a later reopening counts.
        if item["reopened_at"] and issue["closed_at"] and item["reopened_at"] > issue["closed_at"]:
            return "reopen", "assess", STAGE_STATUS["assess"]
        return None
    if issue["stage"] in COMMAND_TYPES and COMMAND_TYPES[issue["stage"]] != item["is_pr"]:
        return "to-decide", "decide", STAGE_STATUS["decide"]
    replied = (
        issue["stage"] == "waiting"
        and issue["waiting_at"]
        and item["author_comment_at"]
        and item["author_comment_at"] > issue["waiting_at"]
    )
    pushed = item["is_pr"] and issue["head"] and item["head"] != issue["head"]
    # A change request after the assessment makes it stale, so the author's turn shows in Linear.
    requested = item["is_pr"] and item.get("changes_requested") and issue["stage"] in ("decide", "merge")
    if replied or requested or (pushed and issue["stage"] in ("waiting", "decide", "merge")):
        return "to-assess", "assess", STAGE_STATUS["assess"]
    # The stage is the source of truth, so a status changed by hand goes back.
    if issue["stage"] in STAGE_STATUS and issue["status"] != STAGE_STATUS[issue["stage"]]:
        return "status", None, STAGE_STATUS[issue["stage"]]
    return None


def telegram_line(action, status, item, facts, issue, key):
    """Return the Telegram line for one decide() result, or None when the transition stays silent.

    A closure of an issue that Linear already shows as closed only removes its stage.
    """
    url = LINEAR_ISSUE + key
    if action == "close" and issue["state_type"] in ("completed", "canceled"):
        return None
    if item.get("deleted"):
        return f"🏴‍☠️ {url}: deleted"
    line = f"{url} - {item['title']}"
    if action == "create":
        return f"✨ {line}"
    if action == "reopen":
        return f"🪵 {line}: reopened"
    if action == "close" and status == "Done":
        return f"🏁 {line}: " + ("merged" if facts["is_pr"] else "completed")
    if action == "close":
        return f"🚩 {line}: " + ("closed unmerged" if facts["is_pr"] else "closed")
    if action == "to-decide":
        return f"✋🏻 {line}: {issue['stage']} is only for " + ("issues" if facts["is_pr"] else "pull requests")
    if issue["waiting_at"] and facts["author_comment_at"] and facts["author_comment_at"] > issue["waiting_at"]:
        return f"🧑🏻‍⚖️ {line}: author replied"
    if facts.get("changes_requested") and facts["head"] == issue["head"]:
        return f"🧑🏻‍⚖️ {line}: changes requested, was {issue['stage']}"
    return f"🧑🏻‍⚖️ {line}: new commits, was {issue['stage']}"


def plan(open_items, issues, repos, stages):
    """Return (tracked, gone, creates, missing) for one run.

    open_items: open GitHub items from the search. issues: the Linear issues keyed by
    lower-case GitHub URL. repos: the Repository label names. stages: the Stage label IDs.
    tracked pairs each open item with its Linear issue. gone lists the URLs of Linear issues
    that are open or carry a Stage label and whose item is not open. creates holds every
    untracked item, oldest first, and missing names the repositories that keep an item
    waiting for a label.
    """
    tracked, untracked, missing = [], [], set()
    for item in open_items:
        url = item["html_url"].lower()
        if url in issues:
            tracked.append((item, issues[url]))
        elif item.get("draft"):
            continue  # A draft gets its Linear issue once it is ready for review.
        elif url.split("/")[4] in repos:
            untracked.append(item)
        else:
            missing.add(url.split("/")[4])
    open_urls = {item["html_url"].lower() for item in open_items}
    gone = [
        url
        for url, found in issues.items()
        if url not in open_urls
        and (
            found["issue"]["state"]["type"] not in ("completed", "canceled")
            or any(label["id"] in stages for label in found["issue"]["labels"]["nodes"])
        )
    ]
    creates = sorted(untracked, key=lambda item: item["created_at"])
    return tracked, gone, creates, missing


def create_oldest(creates, create):
    """Call create() on each item, oldest first, until CREATE_CAP calls return True."""
    made = 0
    for item in creates:
        if made == CREATE_CAP:
            return
        made += create(item)


# Linear and GitHub I/O.


def linear(token, query, variables, scheme="Bearer "):
    """Run one GraphQL request. A personal API key, such as the label key, goes without a scheme."""
    request = urllib.request.Request(
        LINEAR_API,
        data=json.dumps({"query": query, "variables": variables}).encode("utf-8"),
        headers={"Content-Type": "application/json", "Authorization": f"{scheme}{token}"},
        method="POST",
    )
    try:
        with OPENER.open(request, timeout=30) as response:
            data = json.loads(response.read())
    except urllib.error.HTTPError as error:
        raise HttpError(error.code, "Linear GraphQL") from None
    if data.get("errors"):
        raise RuntimeError("Linear errors: " + "; ".join(e.get("message", "") for e in data["errors"]))
    for name, result in data["data"].items():
        if isinstance(result, dict) and result.get("success") is False:
            raise RuntimeError(f"Linear {name} returned success false")
    return data["data"]


def token():
    import linear_token  # Moltis's token cache, on PYTHONPATH only in the service.

    return linear_token.access_token(
        os.environ["COMPANION_LINEAR_CLIENT_ID_FILE"],
        os.environ["COMPANION_LINEAR_CLIENT_SECRET_FILE"],
        os.environ["COMPANION_LINEAR_TOKEN_CACHE"],
    )


def setup(lt):
    """Return the team's statuses and the Repository and Stage labels, each keyed by name."""
    labels = {"parent": {"name": {"in": ["Repository", "Stage"]}}, "or": [{"team": {"id": {"eq": TEAM_ID}}}, {"team": {"null": True}}]}
    data = linear(lt, SETUP_QUERY, {"team": TEAM_ID, "labels": labels})
    groups, group_ids = {"Repository": {}, "Stage": {}}, {}
    for label in data["issueLabels"]["nodes"]:
        groups[label["parent"]["name"]][label["name"].lower()] = label["id"]
        group_ids[label["parent"]["name"]] = label["parent"]["id"]
    return {
        "repo_group": group_ids.get("Repository"),
        "states": {s["name"]: s["id"] for s in data["team"]["states"]["nodes"]},
        "repos": groups["Repository"],
        "stages": groups["Stage"],
    }


def open_items(gh):
    """Return every open community issue and pull request."""
    items = []
    for owner in OWNERS:
        query = urllib.parse.quote(f"user:{owner} is:open archived:false")
        items += [i for i in gh.pages(f"/search/issues?q={query}", key="items") if i["user"]["login"] not in SKIP_AUTHORS]
    return items


def linear_issues(lt):
    """Return the team's Community Contributions issues keyed by lower-case GitHub URL.

    Each value holds the issue and its attachment metadata. An issue with no GitHub
    attachment is left out.
    """
    issues, after = {}, None
    while True:
        variables = {"project": PROJECT_ID, "team": TEAM_ID, "after": after}
        page = linear(lt, PROJECT_ISSUES_QUERY, variables)["project"]["issues"]
        for node in page["nodes"]:
            for attachment in node["attachments"]["nodes"]:
                url = attachment["url"].lower()
                if url.startswith("https://github.com/") and url.split("/")[5:6] in (["issues"], ["pull"]):
                    issues.setdefault(url, {"issue": node, "metadata": attachment["metadata"], "attachment": attachment["id"]})
        if not page["pageInfo"]["hasNextPage"]:
            return issues
        after = page["pageInfo"]["endCursor"]


def merge_heads():
    """Return the stored head of each open community pull request in `merge`.

    The keys are lower-case (owner, repo, number). The contribution companion
    assesses only the stored head, so it is the head that Martin accepted.
    """
    lt = token()
    merge = setup(lt)["stages"]["merge"]
    heads = {}
    for url, found in linear_issues(lt).items():
        node = found["issue"]
        head = (found["metadata"] or {}).get("head")
        owner, repo, kind, number = url.split("/")[3:7]
        if kind != "pull" or not head or node["state"]["type"] in ("completed", "canceled"):
            continue
        if any(label["id"] == merge for label in node["labels"]["nodes"]):
            heads[(owner, repo, int(number))] = head
    return heads


def parse_time(text):
    return datetime.fromisoformat(text.replace("Z", "+00:00"))


def gather(gh, lt, item, url, cfg, found):
    """Return the decide() inputs, plus the Linear issue ID and current Stage label IDs."""
    owner, repo = url.split("/")[3:5]
    number = item["number"]
    pr = item.get("pull_request")
    facts = {
        "state": item["state"],
        "merged": bool(pr and pr.get("merged_at")),
        "state_reason": item.get("state_reason"),
        "is_pr": pr is not None,
        "head": None,
        "author_comment_at": None,
        "reopened_at": None,
    }
    if pr and item["state"] == "open":
        facts["head"] = gh.get(f"/repos/{owner}/{repo}/pulls/{number}")["head"]["sha"]
    if found is None:
        return facts, None, None, []
    node = found["issue"]
    stage_ids = {v: k for k, v in cfg["stages"].items()}
    current = [label["id"] for label in node["labels"]["nodes"] if label["id"] in stage_ids]
    issue = {
        "stage": stage_ids[current[0]] if current else None,
        "state_type": node["state"]["type"],
        "status": node["state"]["name"],
        "head": (found["metadata"] or {}).get("head"),
        "waiting_at": None,
        "closed_at": None,
    }
    if issue["state_type"] in ("completed", "canceled") and item["state"] == "open":
        closed = node["completedAt"] if issue["state_type"] == "completed" else node["canceledAt"]
        issue["closed_at"] = closed and parse_time(closed)
        events = gh.pages(f"/repos/{owner}/{repo}/issues/{number}/events")
        times = [parse_time(e["created_at"]) for e in events if e["event"] == "reopened"]
        facts["reopened_at"] = max(times, default=None)
    if issue["stage"] == "waiting" and item["state"] == "open":
        issue["waiting_at"] = waiting_since(lt, node["id"], cfg["stages"]["waiting"])
        if issue["waiting_at"]:
            since = urllib.parse.quote(issue["waiting_at"].strftime("%Y-%m-%dT%H:%M:%SZ"))
            comments = gh.pages(f"/repos/{owner}/{repo}/issues/{number}/comments?since={since}")
            times = [
                parse_time(c["created_at"])
                for c in comments
                if (c.get("user") or {}).get("login") == item["user"]["login"]
                and parse_time(c["created_at"]) > issue["waiting_at"]
            ]
            facts["author_comment_at"] = max(times, default=None)
    if pr and item["state"] == "open" and issue["stage"] in ("decide", "merge"):
        facts["changes_requested"] = changes_requested(gh.pages(f"/repos/{owner}/{repo}/pulls/{number}/reviews"))
    return facts, issue, node["id"], current


def waiting_since(lt, issue_id, waiting_id):
    """Return when the issue last gained the `waiting` label, or None."""
    # History comes newest first, so stop at the first page that adds the label.
    after = None
    while True:
        page = linear(lt, HISTORY_QUERY, {"id": issue_id, "after": after})["issue"]["history"]
        added = [parse_time(h["createdAt"]) for h in page["nodes"] if waiting_id in (h["addedLabelIds"] or [])]
        if added or not page["pageInfo"]["hasNextPage"]:
            return max(added, default=None)
        after = page["pageInfo"]["endCursor"]


def attach(lt, issue_id, url, facts):
    owner, repo, _, number = url.split("/")[3:7]
    data = {"issueId": issue_id, "url": url, "title": f"{owner}/{repo}#{number}"}
    if facts["head"]:
        data["metadata"] = {"head": facts["head"]}
    linear(lt, ATTACHMENT_CREATE, {"input": data})


def handle(gh, lt, item, cfg, found):
    # The migrated attachments carry the lower-case URL, so lookups and new attachments use it too.
    url = item["html_url"].lower()
    facts, issue, issue_id, current = gather(gh, lt, item, url, cfg, found)
    decision = decide(facts, issue)
    action, stage, status = decision or (None, None, None)
    if action == "create":
        data = {
            "teamId": TEAM_ID,
            "projectId": PROJECT_ID,
            "title": item["title"],
            "labelIds": [cfg["repos"][url.split("/")[4]], cfg["stages"]["assess"]],
            "stateId": cfg["states"][STAGE_STATUS["assess"]],
        }
        created = linear(lt, ISSUE_CREATE, {"input": data})["issueCreate"]["issue"]
        try:
            attach(lt, created["id"], url, facts)
        except Exception:
            # Without its attachment the next run cannot find this issue and would create another.
            linear(lt, ISSUE_DELETE, {"id": created["id"]})
            raise
        print(f"{url} create {created['identifier']}", flush=True)
        if text := telegram_line(action, status, item, facts, issue, created["identifier"]):
            send(text)
        return
    if action in ("to-assess", "to-decide", "reopen", "close"):
        data = {"removedLabelIds": current} if current else {}
        if stage:
            data["addedLabelIds"] = [cfg["stages"][stage]]
        if status:
            data["stateId"] = cfg["states"][status]
        linear(lt, ISSUE_UPDATE, {"id": issue_id, "input": data})
        if text := telegram_line(action, status, item, facts, issue, found["issue"]["identifier"]):
            send(text)
    if action == "status":
        # The status only mirrors the stage, so the correction sends no line.
        linear(lt, ISSUE_UPDATE, {"id": issue_id, "input": {"stateId": cfg["states"][status]}})
    # Linear updates an attachment with the same URL, so the stored head follows the pull request.
    if issue is not None and facts["head"] and facts["head"] != issue["head"]:
        attach(lt, issue_id, url, facts)
    print(f"{url} {action or 'none'} {status or stage or ''}".rstrip(), flush=True)


def repo_label(cfg, name):
    """Return the ID of the repository's Repository label, and create the label when it is missing.

    name is the repository name as GitHub writes it. Only this call uses the label key,
    which can create labels and nothing else, so the app token keeps every other write.
    """
    if name.lower() not in cfg["repos"]:
        if not cfg["repo_group"]:
            raise RuntimeError("no Repository label group")
        data = {"name": name, "teamId": TEAM_ID, "parentId": cfg["repo_group"]}
        result = linear(read_secret("COMPANION_LINEAR_LABEL_KEY_FILE"), LABEL_CREATE, {"input": data}, scheme="")
        cfg["repos"][name.lower()] = result["issueLabelCreate"]["issueLabel"]["id"]
        send(f"🏷️ Repository label created: {name}")
    return cfg["repos"][name.lower()]


def add_labels(items, issues, cfg):
    """Create the Repository label of every repository that keeps an untracked item waiting."""
    names = {item["html_url"].split("/")[4].lower(): item["html_url"].split("/")[4] for item in items}
    for repo in sorted(plan(items, issues, cfg["repos"], set())[3]):
        try:
            repo_label(cfg, names[repo])
        except Exception as error:  # noqa: BLE001 - the item waits, and the run fails with the label name.
            print(f"{repo} error {type(error).__name__}: {error}", flush=True)


def follow_transfer(gh, lt, url, found, cfg, moved_to):
    """Point the Linear issue of a transferred GitHub issue at its new URL, or close it.

    moved_to is the API URL from GitHub's 301 answer. Only issues move between
    repositories, so the item is always an issue.
    """
    for _ in range(3):
        # The token only ever goes to the GitHub API host.
        if not moved_to.startswith(API + "/repositories/"):
            raise RuntimeError(f"unexpected transfer target {moved_to}")
        status, item = gh.request("GET", moved_to, accept=(200, 301))
        if status == 200:
            break
        moved_to = item["url"]
    else:
        raise RuntimeError("more than three transfers")
    node = found["issue"]
    new_url = item["html_url"].lower()
    owner, repo, _, number = new_url.split("/")[3:7]
    where = f"{owner}/{repo}#{number}"
    line = f"🚚 {LINEAR_ISSUE}{node['identifier']} - {item['title']}: moved to {where}"
    stage_ids = set(cfg["stages"].values())
    labels = [label["id"] for label in node["labels"]["nodes"]]
    nodes = linear(lt, ATTACHMENTS_QUERY, {"url": new_url})["attachmentsForURL"]["nodes"]
    others = [
        a["issue"]["identifier"]
        for a in nodes
        if a["issue"] and not a["issue"]["archivedAt"] and a["issue"]["team"]["id"] == TEAM_ID and a["issue"]["identifier"] != node["identifier"]
    ]
    if others or owner not in OWNERS:
        # Another Linear issue already tracks the new URL, or the issue left Martin's projects.
        data = {"stateId": cfg["states"]["Canceled"], "removedLabelIds": [i for i in labels if i in stage_ids]}
        linear(lt, ISSUE_UPDATE, {"id": node["id"], "input": data})
        send(f"{line}, " + (f"tracked by {LINEAR_ISSUE}{others[0]}" if others else "closed"))
        return f"closed, moved to {where}"
    label = repo_label(cfg, item["html_url"].split("/")[4])
    # The new attachment comes first, so a failure part way never leaves the issue without one.
    metadata = {k: v for k, v in (found["metadata"] or {}).items() if k != "transferred"}
    data = {"issueId": node["id"], "url": new_url, "title": where}
    if metadata:
        data["metadata"] = metadata
    linear(lt, ATTACHMENT_CREATE, {"input": data})
    repo_ids = set(cfg["repos"].values())
    data = {"removedLabelIds": [i for i in labels if i in repo_ids and i != label], "addedLabelIds": [label]}
    linear(lt, ISSUE_UPDATE, {"id": node["id"], "input": data})
    linear(lt, ATTACHMENT_DELETE, {"id": found["attachment"]})
    send(line)
    return f"moved to {where}"


def repo_visible(gh, owner, repo):
    """Return True when the account can still read the repository."""
    try:
        gh.get(f"/repos/{owner}/{repo}")
    except Exception:  # noqa: BLE001 - any failure means the item must not close.
        return False
    return True


def run():
    gh = github(NAME)
    lt = token()
    cfg = setup(lt)
    issues = linear_issues(lt)
    items = open_items(gh)
    add_labels(items, issues, cfg)
    tracked, gone, creates, missing = plan(items, issues, cfg["repos"], set(cfg["stages"].values()))
    failed = []
    for url in gone:
        owner, repo, _, number = url.split("/")[3:7]
        try:
            # GitHub answers 301 with the new API URL for an issue transferred to another repository.
            status, item = gh.request("GET", f"/repos/{owner}/{repo}/issues/{number}", accept=(200, 301))
            if status == 301:
                print(f"{url} {follow_transfer(gh, lt, url, issues[url], cfg, item['url'])}", flush=True)
                continue
        except Exception as error:  # noqa: BLE001 - one item never stops the run.
            # A deleted item closes as Canceled.
            # GitHub also answers 404 when the account loses access, so the repository must still answer.
            if isinstance(error, HttpError) and error.status in (404, 410) and repo_visible(gh, owner, repo):
                tracked.append(({"html_url": url, "number": int(number), "state": "closed", "deleted": True}, issues[url]))
            else:
                print(f"{url} error {type(error).__name__}: {error}", flush=True)
                failed.append(url)
            continue
        # An open item outside the search, such as one from a skipped author, stays as it is.
        if item["state"] != "open":
            tracked.append((item, issues[url]))
    for repo in sorted(missing):
        print(f"{repo} skip no repository label", flush=True)
    for item, found in tracked:
        try:
            handle(gh, lt, item, cfg, found)
        except Exception as error:  # noqa: BLE001 - one item never stops the run.
            print(f"{item['html_url']} error {type(error).__name__}: {error}", flush=True)
            failed.append(item["html_url"])

    def create(item):
        url = item["html_url"].lower()
        try:
            # An issue moved out of Community Contributions keeps its attachment, so it still counts as tracked.
            nodes = linear(lt, ATTACHMENTS_QUERY, {"url": url})["attachmentsForURL"]["nodes"]
            moved = [a["issue"] for a in nodes if a["issue"] and not a["issue"]["archivedAt"] and a["issue"]["team"]["id"] == TEAM_ID]
            if moved:
                print(f"{url} skip tracked by {moved[0]['identifier']}", flush=True)
                return False
            handle(gh, lt, item, cfg, None)
            return True
        except Exception as error:  # noqa: BLE001 - one item never stops the run.
            print(f"{item['html_url']} error {type(error).__name__}: {error}", flush=True)
            failed.append(item["html_url"])
            return False

    create_oldest(creates, create)
    problems = []
    if missing:
        problems.append("no Repository label for " + ", ".join(sorted(missing)))
    if failed:
        problems.append(f"{len(failed)} items failed: " + ", ".join(failed))
    if problems:
        raise RuntimeError("; ".join(problems))


def main():
    return run_with_health(NAME, run)


if __name__ == "__main__":
    sys.exit(main())
