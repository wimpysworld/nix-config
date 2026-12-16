"""Track community issues and pull requests in Linear.

Each run creates a Linear issue in Community Contributions for a new community
item, returns an item to `new` when its author answers or its head moves, and
closes the Linear issue when the GitHub item closes. decide() holds every
transition and makes no network call, so the unit tests cover it with plain
dictionaries. The companion never posts a comment and never sets any other stage.
"""

import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timedelta, timezone

from common import COMPANION_ACCOUNTS, OPENER, OWNERS, HttpError, github, run_with_health

NAME = "linear-companion"
LINEAR_API = "https://api.linear.app/graphql"
TEAM_ID = "a8d7fe59-e5da-43ca-b837-6ccd9fcf6a29"
PROJECT_ID = "4274360a-4bcd-4b21-91ea-2e894b02e7c9"
# Search results name apps by their bot login.
SKIP_AUTHORS = ("flexiondotorg", *COMPANION_ACCOUNTS, "dependabot[bot]", "github-actions[bot]")
WINDOW = timedelta(hours=2)

SETUP_QUERY = """
query($team: String!, $labels: IssueLabelFilter) {
  team(id: $team) { states { nodes { id name type position } } }
  issueLabels(first: 250, filter: $labels) { nodes { id name parent { name } } }
}
"""

ATTACHMENTS_QUERY = """
query($url: String!) {
  attachmentsForURL(url: $url, first: 10) {
    nodes {
      metadata
      issue { id archivedAt team { id } state { type } labels { nodes { id } } }
    }
  }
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


# Policy. Every function in this section is pure.


def decide(item, issue):
    """Return (action, stage, status) for one GitHub item and its Linear issue, or None.

    item: state, merged, state_reason, is_pr, head, author_comment_at.
    issue: stage, state_type, head, waiting_at; None when no Linear issue exists.
    """
    is_open = item["state"] == "open"
    if issue is None:
        return ("create", "new", None) if is_open else None
    if not is_open:
        if issue["stage"] or issue["state_type"] not in ("completed", "canceled"):
            done = item["merged"] if item["is_pr"] else item["state_reason"] == "completed"
            return "close", None, "Done" if done else "Canceled"
        return None
    if (
        issue["stage"] == "waiting"
        and issue["waiting_at"]
        and item["author_comment_at"]
        and item["author_comment_at"] > issue["waiting_at"]
    ):
        return "to-new", "new", None
    if item["is_pr"] and issue["head"] and item["head"] != issue["head"] and issue["stage"] != "new":
        return "to-new", "new", None
    return None


# Linear and GitHub I/O.


def linear(token, query, variables):
    request = urllib.request.Request(
        LINEAR_API,
        data=json.dumps({"query": query, "variables": variables}).encode("utf-8"),
        headers={"Content-Type": "application/json", "Authorization": f"Bearer {token}"},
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
    states = sorted(data["team"]["states"]["nodes"], key=lambda s: s["position"])
    groups = {"Repository": {}, "Stage": {}}
    for label in data["issueLabels"]["nodes"]:
        groups[label["parent"]["name"]][label["name"].lower()] = label["id"]
    return {
        "Done": next(s["id"] for s in states if s["name"] == "Done"),
        "Canceled": next(s["id"] for s in states if s["name"] == "Canceled"),
        "backlog": next(s["id"] for s in states if s["type"] == "backlog"),
        "repos": groups["Repository"],
        "stages": groups["Stage"],
    }


def candidates(gh):
    """Yield every community issue and pull request updated within WINDOW, open or closed."""
    since = (datetime.now(timezone.utc) - WINDOW).strftime("%Y-%m-%dT%H:%M:%SZ")
    for owner in OWNERS:
        query = urllib.parse.quote(f"user:{owner} updated:>={since} archived:false")
        for item in gh.pages(f"/search/issues?q={query}", key="items"):
            if item["user"]["login"] not in SKIP_AUTHORS:
                yield item


def parse_time(text):
    return datetime.fromisoformat(text.replace("Z", "+00:00"))


def gather(gh, lt, item, url, cfg):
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
    }
    if pr and item["state"] == "open":
        facts["head"] = gh.get(f"/repos/{owner}/{repo}/pulls/{number}")["head"]["sha"]
    found = next(
        (
            a
            for a in linear(lt, ATTACHMENTS_QUERY, {"url": url})["attachmentsForURL"]["nodes"]
            if a["issue"] and not a["issue"]["archivedAt"] and a["issue"]["team"]["id"] == TEAM_ID
        ),
        None,
    )
    if found is None:
        return facts, None, None, []
    node = found["issue"]
    stage_ids = {v: k for k, v in cfg["stages"].items()}
    current = [label["id"] for label in node["labels"]["nodes"] if label["id"] in stage_ids]
    issue = {
        "stage": stage_ids[current[0]] if current else None,
        "state_type": node["state"]["type"],
        "head": (found["metadata"] or {}).get("head"),
        "waiting_at": None,
    }
    if issue["stage"] == "waiting" and item["state"] == "open":
        waiting_id = cfg["stages"]["waiting"]
        # History comes newest first, so stop at the first page that adds the label.
        added, after = [], None
        while True:
            page = linear(lt, HISTORY_QUERY, {"id": node["id"], "after": after})["issue"]["history"]
            added = [parse_time(h["createdAt"]) for h in page["nodes"] if waiting_id in (h["addedLabelIds"] or [])]
            if added or not page["pageInfo"]["hasNextPage"]:
                break
            after = page["pageInfo"]["endCursor"]
        if added:
            issue["waiting_at"] = max(added)
            since = urllib.parse.quote(issue["waiting_at"].strftime("%Y-%m-%dT%H:%M:%SZ"))
            comments = gh.pages(f"/repos/{owner}/{repo}/issues/{number}/comments?since={since}")
            times = [
                parse_time(c["created_at"])
                for c in comments
                if (c.get("user") or {}).get("login") == item["user"]["login"]
                and parse_time(c["created_at"]) > issue["waiting_at"]
            ]
            facts["author_comment_at"] = max(times, default=None)
    return facts, issue, node["id"], current


def attach(lt, issue_id, url, facts):
    owner, repo, _, number = url.split("/")[3:7]
    data = {"issueId": issue_id, "url": url, "title": f"{owner}/{repo}#{number}"}
    if facts["head"]:
        data["metadata"] = {"head": facts["head"]}
    linear(lt, ATTACHMENT_CREATE, {"input": data})


def handle(gh, lt, item, cfg, missing):
    # The migrated attachments carry the lower-case URL, so lookups and new attachments use it too.
    url = item["html_url"].lower()
    facts, issue, issue_id, current = gather(gh, lt, item, url, cfg)
    decision = decide(facts, issue)
    action, stage, status = decision or (None, None, None)
    if action == "create":
        repo_label = cfg["repos"].get(url.split("/")[4])
        if repo_label is None:
            missing.add(url.split("/")[4])
            print(f"{url} skip no repository label", flush=True)
            return
        data = {
            "teamId": TEAM_ID,
            "projectId": PROJECT_ID,
            "title": item["title"],
            "labelIds": [repo_label, cfg["stages"]["new"]],
            "stateId": cfg["backlog"],
        }
        created = linear(lt, ISSUE_CREATE, {"input": data})["issueCreate"]["issue"]
        try:
            attach(lt, created["id"], url, facts)
        except Exception:
            # Without its attachment the next run cannot find this issue and would create another.
            linear(lt, ISSUE_DELETE, {"id": created["id"]})
            raise
        print(f"{url} create {created['identifier']}", flush=True)
        return
    if action in ("to-new", "close"):
        data = {"removedLabelIds": current} if current else {}
        if stage:
            data["addedLabelIds"] = [cfg["stages"][stage]]
        if action == "close":
            data["stateId"] = cfg[status]
        linear(lt, ISSUE_UPDATE, {"id": issue_id, "input": data})
    # Linear updates an attachment with the same URL, so the stored head follows the pull request.
    if issue is not None and facts["head"] and facts["head"] != issue["head"]:
        attach(lt, issue_id, url, facts)
    print(f"{url} {action or 'none'} {status or stage or ''}".rstrip(), flush=True)


def run():
    gh = github(NAME)
    lt = token()
    cfg = setup(lt)
    missing = set()
    failed = []
    for item in candidates(gh):
        try:
            handle(gh, lt, item, cfg, missing)
        except Exception as error:  # noqa: BLE001 - one item never stops the run.
            print(f"{item['html_url']} error {type(error).__name__}: {error}", flush=True)
            failed.append(item["html_url"])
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
