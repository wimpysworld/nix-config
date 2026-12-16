"""Close community issues and pull requests whose authors went quiet.

Each weekly run handles three kinds of item. An issue in the `waiting` stage closes
after ISSUE_QUIET with no author activity, when Martin or a sith agent had the last
word. A non-draft pull request in `waiting` with a blocker from blockers(), or with
that unanswered last word, gets a final notice after NOTICE_QUIET with no author
activity, and closes NOTICE_QUIET after the notice. A draft pull request closes after
DRAFT_QUIET with no author activity, in any stage except `ready`. An item in `ready`
never closes, and the companion never acts on an item from FRIENDS. Each closure posts one comment that says why and how to start again, and the
companion never reopens an item. It takes at most ACTION_CAP actions per run.
verdict() holds every rule and makes no network call, so the unit tests cover it with
plain data.
"""

import sys
from datetime import UTC, datetime, timedelta

from common import FRIENDS, github, run_with_health, send
from contribution_companion import TRUSTED, base_conclusions, blockers, join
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
ISSUE_QUIET = timedelta(days=30)
NOTICE_QUIET = timedelta(days=14)
DRAFT_QUIET = timedelta(days=60)
ACTION_CAP = 5
ANSWER = "answer the question above"
# Marks the final notice, so any host finds it on GitHub and no host keeps state.
NOTICE = "<!-- tombstone-notice -->"
NEW_PR = "If you want to pursue it, please open a new pull request against the latest branch."


# Policy. Every function in this section is pure.


def later(*times):
    return max((t for t in times if t), default=None)


def last_words(timeline, author):
    """Return when the author last acted, when a trusted account last commented or reviewed, and when the last notice went out.

    A push counts as the author acting, because a commit event names no account. A
    notice is not a trusted word, so it never asks the author a question.
    """
    author_at = trusted_at = notice_at = None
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
            author_at = later(author_at, at)
        elif login in TRUSTED and kind == "commented" and NOTICE in (event.get("body") or ""):
            notice_at = later(notice_at, at)
        elif login in TRUSTED and kind in ("commented", "reviewed"):
            trusted_at = later(trusted_at, at)
    return author_at, trusted_at, notice_at


def verdict(is_pr, draft, stage, waiting_at, created, timeline, author, blocked, now):
    """Return ("close" or "notice", comment, Telegram reason), or None when nothing happens.

    `blocked` holds the blockers() phrases for a non-draft pull request.
    """
    if stage == "ready":
        return None
    author_at, trusted_at, notice_at = last_words(timeline, author)
    if draft:
        if now - later(created, author_at) < DRAFT_QUIET:
            return None
        comment = (
            f"Closing this draft because it has had no activity for {DRAFT_QUIET.days} days. "
            "If you want to continue, please open a new pull request against the latest branch."
        )
        return "close", comment, f"draft idle for {DRAFT_QUIET.days} days"
    if stage != "waiting" or waiting_at is None:
        return None
    asks = list(blocked) if is_pr else []
    if trusted_at and (author_at is None or trusted_at > author_at):
        asks.append(ANSWER)
    if not asks:
        return None
    quiet = later(waiting_at, trusted_at, author_at)
    if not is_pr:
        if now - quiet < ISSUE_QUIET:
            return None
        comment = (
            f"Closing this because it has waited {ISSUE_QUIET.days} days for you to {join(asks)}. "
            "If you want to pursue it, please open a new issue."
        )
        return "close", comment, f"waited {ISSUE_QUIET.days} days to {join(asks)}"
    # A notice counts only when nothing happened after it.
    if notice_at and notice_at > quiet:
        if now - notice_at < NOTICE_QUIET:
            return None
        comment = f"Closing this because nothing changed in the {NOTICE_QUIET.days} days after the notice above. {NEW_PR}"
        return "close", comment, f"no change {NOTICE_QUIET.days} days after the notice to {join(asks)}"
    if now - quiet < NOTICE_QUIET:
        return None
    due = now + NOTICE_QUIET
    comment = (
        f"@{author}, this pull request has waited {NOTICE_QUIET.days} days for you to {join(asks)}. "
        f"If nothing changes, it will be closed after {due.day} {due:%B %Y}.\n\n{NOTICE}"
    )
    return "notice", comment, f"notice to {join(asks)}"


# GitHub and Linear I/O.


def act(gh, lt, item, found, cfg, now):
    """Post a notice or close the item when verdict() says so, and return True when it did."""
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
        conclusions = base_conclusions(gh, base, pr["base"]["ref"], runs)
        blocked = blockers(pr, runs, gh.pages(f"{base}/pulls/{number}/reviews"), conclusions)
    timeline = gh.pages(f"{base}/issues/{number}/timeline")
    author = item["user"]["login"]
    result = verdict(is_pr, draft, stage, waiting_at, parse_time(item["created_at"]), timeline, author, blocked, now)
    if result is None:
        return False
    action, comment, reason = result
    link = LINEAR_ISSUE + found["issue"]["identifier"] if found else url
    gh.request("POST", f"{base}/issues/{number}/comments", {"body": comment})
    if action == "notice":
        print(f"{url} notice {reason}", flush=True)
        send(f"⏰ {link} - {item['title']}: {reason}")
        return True
    # GitHub accepts a state reason only for an issue.
    gh.request("PATCH", f"{base}/issues/{number}", {"state": "closed"} if is_pr else {"state": "closed", "state_reason": "not_planned"})
    print(f"{url} closed {reason}", flush=True)
    send(f"🪦 {link} - {item['title']}: closed, {reason}")
    return True


def run():
    gh = github(NAME)
    lt = token()
    cfg = setup(lt)
    issues = linear_issues(lt)
    now = datetime.now(UTC)
    acted, failed = 0, []
    for item in sorted(open_items(gh), key=lambda i: i["created_at"]):
        if acted == ACTION_CAP:
            break
        # GitHub logins ignore case, and the API can return either.
        if item["user"]["login"].lower() in FRIENDS:
            continue
        found = issues.get(item["html_url"].lower())
        # The Linear companion reports a transferred item once, and GitHub only redirects it.
        if found and (found["metadata"] or {}).get("transferred"):
            continue
        try:
            acted += act(gh, lt, item, found, cfg, now)
        except Exception as error:  # noqa: BLE001 - one item never stops the run.
            print(f"{item['html_url']} error {type(error).__name__}: {error}", flush=True)
            failed.append(item["html_url"])
    if failed:
        raise RuntimeError(f"{len(failed)} items failed: " + ", ".join(failed))


def main():
    return run_with_health(NAME, run)


if __name__ == "__main__":
    sys.exit(main())
