"""Approve pull requests that pass the merge gate, and clear the account's notification inbox.

decide() in merge_companion.py is the one gate for both companions. This
companion acts only on its approve and verify-bump steps, and leaves every
other step to the merge companion, which merges once the head is approved.
"""

import sys

from common import API, github, identity, run_with_health, send
from merge_companion import approved_on_head, bump_matches, candidates, decide, gather

NAME = "review-companion"
INBOX_TYPES = ("PullRequest", "Issue")


def inbox_done(thread, subject, viewer):
    """Return why a notification thread is done, or None to leave it in the inbox.

    subject is the REST pull request or issue, or None when it no longer
    exists. Mentions and review requests on open items stay for a person.
    """
    if thread["subject"]["type"] not in INBOX_TYPES:
        return "not a pull request or issue"
    if subject is None:
        return "gone"
    if subject["state"] != "open":
        return "closed"
    requested = {user["login"] for user in subject.get("requested_reviewers") or []}
    # A team request may include the account, so it stays while any team request is open.
    if thread["reason"] == "review_requested" and viewer not in requested and not subject.get("requested_teams"):
        return "review request answered"
    return None


def review(gh, viewer, author, owner, repo, number):
    pr, runs, base = gather(gh, viewer, owner, repo, number)
    # An approved head needs nothing more, and skipping it avoids running a release recipe again.
    if approved_on_head(pr):
        print(f"{pr['url']} approved", flush=True)
        return
    action, detail = decide(pr, runs, base, viewer)
    if action == "verify-bump":
        pr["bumpMatches"] = bump_matches(gh, pr, author)
        action, detail = decide(pr, runs, base, viewer)
    if action == "approve":
        gh.request(
            "POST", f"/repos/{owner}/{repo}/pulls/{number}/reviews", {"event": "APPROVE", "commit_id": pr["headRefOid"]}
        )
        send(f"👍🏻 {pr['url']} - {pr['title']}")
    print(f"{pr['url']} {action} {detail or ''}".rstrip(), flush=True)


def clear_inbox(gh, viewer):
    # Read the whole inbox first, because marking a thread done shifts the later pages.
    for thread in gh.pages("/notifications?all=true&is_done=false", size=50):
        try:
            subject = None
            url = thread["subject"].get("url") or ""
            if thread["subject"]["type"] in INBOX_TYPES:
                # The token goes only to the GitHub API.
                if not url.startswith(f"{API}/repos/"):
                    continue
                status, body = gh.request("GET", url, accept=(200, 404, 410))
                subject = body if status == 200 else None
            reason = inbox_done(thread, subject, viewer)
            if reason:
                gh.request("DELETE", f"/notifications/threads/{thread['id']}", accept=(204,))
                print(f"notification {thread['id']} done: {reason}", flush=True)
        except Exception as error:  # noqa: BLE001 - one thread never stops the run.
            print(f"notification {thread.get('id')} error {type(error).__name__}: {error}", flush=True)


def run():
    gh = github(NAME)
    viewer = gh.get("/user")["login"]
    author = identity(gh)
    for owner, repo, number, url in candidates(gh):
        try:
            review(gh, viewer, author, owner, repo, number)
        except Exception as error:  # noqa: BLE001 - one pull request never stops the run.
            print(f"{url} error {type(error).__name__}: {error}", flush=True)
    clear_inbox(gh, viewer)


def main():
    return run_with_health(NAME, run)


if __name__ == "__main__":
    sys.exit(main())
