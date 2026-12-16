"""Close community issues and pull requests whose authors went quiet.

Each weekly run closes two kinds of item. A non-draft item in the `waiting` stage
closes when it has waited QUIET for its author and GitHub shows why: the last word
from Martin or a sith agent, or a blocker from blockers(). A draft pull request closes
after DRAFT_QUIET with no author activity, whatever its stage. An item in `ready` never
closes. The companion posts one comment that says why and how to start again, then
closes the item, and never reopens one. It closes at most CLOSE_CAP items per run.
verdict() holds every rule and makes no network call, so the unit tests cover it with
plain data.
"""

import sys
from datetime import UTC, datetime, timedelta

from common import github, run_with_health, send
from contribution_companion import TRUSTED, blockers, join
from linear_companion import (
    LINEAR_ISSUE,
    linear_issues,
    open_items,
    parse_time,
    setup,
    token,
    waiting_since,
)

NAME = "tombstone-companion"
QUIET = timedelta(days=30)
DRAFT_QUIET = timedelta(days=60)
CLOSE_CAP = 5
ANSWER = "answer the question above"


# Policy. Every function in this section is pure.


def last_words(timeline, author):
    """Return when the author last acted, and when a trusted account last commented or reviewed.

    A push counts as the author acting, because a commit event names no account.
    """
    author_at = trusted_at = None
    for event in timeline:
        kind = event.get("event")
        if kind == "committed":
            login, at = author, (event.get("committer") or {}).get("date")
        elif kind == "reviewed":
            login, at = (event.get("user") or {}).get("login"), event.get("submitted_at")
        else:
            login, at = (event.get("actor") or {}).get("login"), event.get("created_at")
        if not at:
            continue
        at = parse_time(at)
        if login == author:
            author_at = max(author_at or at, at)
        elif login in TRUSTED and kind in ("commented", "reviewed"):
            trusted_at = max(trusted_at or at, at)
    return author_at, trusted_at


def verdict(is_pr, draft, stage, waiting_at, created, timeline, author, blocked, now):
    """Return (comment, Telegram reason) when the item closes, or None when it stays open.

    `blocked` holds the blockers() phrases for a non-draft pull request.
    """
    if stage == "ready":
        return None
    author_at, trusted_at = last_words(timeline, author)
    if draft:
        if now - max(created, author_at or created) < DRAFT_QUIET:
            return None
        comment = (
            f"Closing this draft because it has had no activity for {DRAFT_QUIET.days} days. "
            "If you want to continue, please open a new pull request against the latest branch."
        )
        return comment, f"draft idle for {DRAFT_QUIET.days} days"
    if stage != "waiting" or waiting_at is None:
        return None
    asks = list(blocked)
    if trusted_at and (author_at is None or trusted_at > author_at):
        asks.append(ANSWER)
    if not asks:
        return None
    quiet = max(t for t in (waiting_at, trusted_at, author_at) if t)
    if now - quiet < QUIET:
        return None
    target = "pull request against the latest branch" if is_pr else "issue"
    comment = (
        f"Closing this because it has waited {QUIET.days} days for you to {join(asks)}. "
        f"If you want to pursue it, please open a new {target}."
    )
    return comment, f"waited {QUIET.days} days to {join(asks)}"


# GitHub and Linear I/O.


def close_if_quiet(gh, lt, item, found, cfg, now):
    """Close the item when verdict() says so, and return True when it closed."""
    url = item["html_url"]
    owner, repo, _, number = url.split("/")[3:7]
    base = f"/repos/{owner}/{repo}"
    is_pr = "pull_request" in item
    draft = bool(item.get("draft"))
    stage = None
    if found:
        names = {v: k for k, v in cfg["stages"].items()}
        stage = next((names[label["id"]] for label in found["issue"]["labels"]["nodes"] if label["id"] in names), None)
    # Skip the reads for an item that no rule can close.
    if stage == "ready" or (not draft and stage != "waiting"):
        return False
    waiting_at = waiting_since(lt, found["issue"]["id"], cfg["stages"]["waiting"]) if stage == "waiting" else None
    blocked = []
    if is_pr and not draft:
        pr = gh.get(f"{base}/pulls/{number}")
        runs = gh.pages(f"{base}/actions/runs?head_sha={pr['head']['sha']}", key="workflow_runs")
        blocked = blockers(pr, runs, gh.pages(f"{base}/pulls/{number}/reviews"))
    timeline = gh.pages(f"{base}/issues/{number}/timeline")
    author = item["user"]["login"]
    result = verdict(is_pr, draft, stage, waiting_at, parse_time(item["created_at"]), timeline, author, blocked, now)
    if result is None:
        return False
    comment, reason = result
    gh.request("POST", f"{base}/issues/{number}/comments", {"body": comment})
    # GitHub accepts a state reason only for an issue.
    gh.request("PATCH", f"{base}/issues/{number}", {"state": "closed"} if is_pr else {"state": "closed", "state_reason": "not_planned"})
    print(f"{url} closed {reason}", flush=True)
    link = LINEAR_ISSUE + found["issue"]["identifier"] if found else url
    send(f"🪦 {link} - {item['title']}: closed, {reason}")
    return True


def run():
    gh = github(NAME)
    lt = token()
    cfg = setup(lt)
    issues = linear_issues(lt)
    now = datetime.now(UTC)
    closed, failed = 0, []
    for item in sorted(open_items(gh), key=lambda i: i["created_at"]):
        if closed == CLOSE_CAP:
            break
        found = issues.get(item["html_url"].lower())
        # The Linear companion reports a transferred item once, and GitHub only redirects it.
        if found and (found["metadata"] or {}).get("transferred"):
            continue
        try:
            closed += close_if_quiet(gh, lt, item, found, cfg, now)
        except Exception as error:  # noqa: BLE001 - one item never stops the run.
            print(f"{item['html_url']} error {type(error).__name__}: {error}", flush=True)
            failed.append(item["html_url"])
    if failed:
        raise RuntimeError(f"{len(failed)} items failed: " + ", ".join(failed))


def main():
    return run_with_health(NAME, run)


if __name__ == "__main__":
    sys.exit(main())
