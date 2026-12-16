"""Approve pull requests that pass the merge gate, and clear the account's notification inbox.

decide() in merge_companion.py is the one gate for both companions, and it
approves a community pull request only at the head that Martin set to `merge`
in Linear. This companion acts only on its approve and verify-bump steps, and leaves every
other step to the merge companion, which merges once the head is approved.
"""

import re
import sys

from common import API, OWNERS, github, identity, run_with_health, send
from merge_companion import AUTHORS, approved_on_head, bump_matches, candidates, community_merge, decide, gather

NAME = "review-companion"
INBOX_TYPES = ("PullRequest", "Issue")
# The accounts whose mentions an agent may act on: the same accounts whose
# pull requests merge. Bots are left out, because cubic quotes pull request
# text and Dependabot carries upstream release notes, which anyone can write.
TRUSTED = AUTHORS
# Only Martin's invitations to his own repositories are accepted, so no one
# else can add the agents to a repository, and neither can he to a third-party one.
INVITER = "flexiondotorg"
# The thread reasons that ask the account to do something. Others on an open item are done.
ASKED = ("assign", "mention", "review_requested")


def inbox_done(thread, subject, viewer):
    """Return why a notification thread is done, or None to leave it in the inbox.

    subject is the REST pull request or issue, or None when it no longer
    exists. Mentions, assignments, and unanswered review requests on open
    items stay for a person.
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
    if thread["reason"] not in ASKED:
        return f"nothing asked ({thread['reason']})"
    return None


def accept_invitation(invitation):
    """Return whether to accept a repository invitation."""
    owner = ((invitation.get("repository") or {}).get("owner") or {}).get("login") or ""
    return (
        not invitation.get("expired")
        and (invitation.get("inviter") or {}).get("login") == INVITER
        and owner.lower() in OWNERS
    )


def answer_invitations(gh):
    """Accept or decline every open repository invitation, so each one reports once."""
    for invitation in gh.pages("/user/repository_invitations"):
        repo = invitation["repository"]
        inviter = (invitation.get("inviter") or {}).get("login") or "unknown"
        accept = accept_invitation(invitation)
        try:
            gh.request("PATCH" if accept else "DELETE", f"/user/repository_invitations/{invitation['id']}", accept=(204,))
        except Exception as error:  # noqa: BLE001 - one invitation never stops the run.
            print(f"{repo['html_url']} invitation error {type(error).__name__}: {error}", flush=True)
            continue
        if accept:
            send(f"🫶🏻 {repo['html_url']} - invitation accepted")
        else:
            send(f"🖕🏻 {repo['html_url']} - invitation from {inviter} declined")


def untrusted_mention(thread, comment, viewer):
    """Return (url, login, reactions) for a mention by an untrusted account, or None.

    comment is the thread's latest comment, which is the pull request or issue
    itself when it has no comments, or None. When it does not hold the mention,
    the author of the mention is unknown, so the thread stays for a person.
    reactions is the API URL for reactions to the comment. A pull request takes
    reactions through its issue.
    """
    if thread["reason"] != "mention" or not comment:
        return None
    if not re.search(rf"@{re.escape(viewer)}(?![\w-])", comment.get("body") or "", re.IGNORECASE):
        return None
    login = (comment.get("user") or {}).get("login") or ""
    if login.lower() in TRUSTED:
        return None
    return comment["html_url"], login, re.sub(r"/pulls/(\d+)$", r"/issues/\1", comment["url"]) + "/reactions"


def fetch(gh, url):
    """Return the GitHub API resource at a notification URL, or None when it is gone."""
    # The token goes only to the GitHub API.
    if not url.startswith(f"{API}/repos/"):
        raise ValueError(f"not a GitHub API URL: {url}")
    status, body = gh.request("GET", url, accept=(200, 404, 410))
    return body if status == 200 else None


def mark_done(gh, thread, reason):
    gh.request("DELETE", f"/notifications/threads/{thread['id']}", accept=(204,))
    print(f"notification {thread['id']} done: {reason}", flush=True)


def review(gh, viewer, author, owner, repo, number, merging):
    pr, runs, base = gather(gh, viewer, owner, repo, number, merging)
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
    failed = []
    # Read the whole inbox first, because marking a thread done shifts the later pages.
    for thread in gh.pages("/notifications?all=true&is_done=false", size=50):
        try:
            subject = None
            if thread["subject"]["type"] in INBOX_TYPES:
                subject = fetch(gh, thread["subject"].get("url") or "")
            reason = inbox_done(thread, subject, viewer)
            if reason:
                mark_done(gh, thread, reason)
                continue
            if thread["reason"] != "mention":
                continue
            latest = thread["subject"].get("latest_comment_url")
            mention = untrusted_mention(thread, fetch(gh, latest) if latest else None, viewer)
            if not mention:
                continue
            url, login, reactions = mention
            line = f"👋🏻 {url} - mentioned by {login}"
            # 👀 shows the contributor that the mention was read. GitHub keeps one reaction per account.
            try:
                if not reactions.startswith(f"{API}/repos/"):
                    raise ValueError(f"not a GitHub API URL: {reactions}")
                gh.request("POST", reactions, {"content": "eyes"}, accept=(200, 201))
                line += ", 👀 added"
            except Exception as error:  # noqa: BLE001 - a failed reaction never stops the line.
                print(f"{url} reaction error {type(error).__name__}: {error}", flush=True)
                failed.append(url)
            # An untrusted mention is reported once and ignored. A new mention brings the thread back.
            if send(line):
                mark_done(gh, thread, f"untrusted mention by {login}")
        except Exception as error:  # noqa: BLE001 - one thread never stops the run.
            print(f"notification {thread.get('id')} error {type(error).__name__}: {error}", flush=True)
    # A failed reaction reaches the health alert.
    if failed:
        raise RuntimeError(f"{len(failed)} reactions failed: " + ", ".join(failed))


def run():
    gh = github(NAME)
    viewer = gh.get("/user")["login"]
    author = identity(gh)
    merging, failure = community_merge()
    for owner, repo, number, url in candidates(gh, merging):
        try:
            review(gh, viewer, author, owner, repo, number, merging)
        except Exception as error:  # noqa: BLE001 - one pull request never stops the run.
            print(f"{url} error {type(error).__name__}: {error}", flush=True)
    # Answer invitations first, so that the inbox clean-up clears their notifications.
    # The clean-up runs even when invitations fail, and the failure still reports.
    try:
        answer_invitations(gh)
    finally:
        clear_inbox(gh, viewer)
    if failure:
        raise RuntimeError(f"Linear unavailable, no community pull requests: {type(failure).__name__}: {failure}")


def main():
    return run_with_health(NAME, run)


if __name__ == "__main__":
    sys.exit(main())
