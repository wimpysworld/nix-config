"""Assess community issues and pull requests in the `assess` stage.

Each run asks the local model about at most ASSESS_CAP items, oldest first. It
rewrites the three opening lines of the Linear description (Next, Recommend and
Answer) and moves the issue to `decide` or `waiting` in one update. A missing or
malformed model answer writes nothing. The companion never reviews code and never
sets `merge` or `implement`. A pull request waits for CI. A pull request
with a blocker from blockers() goes to `waiting`, because only its author can clear
it. Otherwise gate() decides whether the companion approves runs that GitHub holds.

For an item in `ask` or `decline`, the companion drafts a reply from Martin's Linear
comments, posts the draft in Linear and moves the item to `approve`. A reply from Martin
in the draft thread gets a new draft. Martin's yes emoji on the latest draft publishes it on
GitHub once, then moves `ask` to `waiting` or closes a `decline`. Only an approved
draft reaches GitHub.

request(), validate(), blockers(), gate(), describe(), guidance(), drafts(),
approved() and validate_draft() make no network call, so the unit tests cover them
with plain data.
"""

import base64
import json
import re
import sys
from datetime import UTC, datetime, timedelta

from common import (
    COMPANION_ACCOUNTS,
    HttpError,
    Notified,
    github,
    infer,
    run_with_health,
    send,
)
from linear_companion import (
    HISTORY_QUERY,
    ISSUE_UPDATE,
    LINEAR_ISSUE,
    STAGE_STATUS,
    linear,
    linear_issues,
    parse_time,
    setup,
    token,
)
from merge_companion import is_held

NAME = "contribution-companion"
ASSESS_CAP = 2
MIN_ACCOUNT_AGE = timedelta(days=30)
EFFORT = "low"
LINE_LIMIT = 300
DETAIL_LIMIT = 4000
KEYS = {"next", "action", "recommend", "detail"}
STAGES = {"martin": "decide", "author": "waiting"}
TRUSTED = ("flexiondotorg", *COMPANION_ACCOUNTS)
FAILED = ("failure", "timed_out", "startup_failure")

INSTRUCTIONS = """You triage one community issue or pull request for Martin, the maintainer.
Nobody posts comments for you, so only the existing comments ask the author anything.
Set "next" to "author" only when a comment already holds a question or change request to the author that the author has not answered.
Otherwise set "next" to "martin", also when the author must still be asked something.
Set "action" to what the person in "next" does, in their own terms, in one short sentence.
When Martin must ask the author something, "action" and "recommend" say what Martin asks.
Set "recommend" to your recommendation to Martin, in one short sentence.
For a pull request, judge its scope, its completeness and the contributor's sentiment, not the code, and start "recommend" with "review pending".
A failing check in "checks" is a reason for the author to act, unless its "base" is not "success" or a comment explains it.
Set "detail" to the reasons behind the assessment, in short Markdown paragraphs or bullets.
Each of action and recommend is one line. No line in detail starts with "+++" or ">>>"."""

SCHEMA = {
    "type": "object",
    "additionalProperties": False,
    "required": ["next", "action", "recommend", "detail"],
    "properties": {
        "next": {"type": "string", "enum": ["martin", "author"]},
        "action": {"type": "string"},
        "recommend": {"type": "string"},
        "detail": {"type": "string"},
    },
}

ISSUE_QUERY = """
query($id: String!) { issue(id: $id) { description state { type } labels(first: 20) { nodes { id } } } }
"""

# Martin's Linear user. Only his comments are guidance, and only his yes emoji approves a draft.
MARTIN = "cd8ed12c-7b1c-4085-983b-608b238ef858"
# Linear's names for the reactions that mean yes: 👍 👌 🆗 ✅ ✔️ ☑️ 💯 🚀. Linear shows its
# Helpful button in place of 👍 on a comment from an app user, so 👍 alone cannot approve.
YES = ("+1", "ok_hand", "ok", "white_check_mark", "heavy_check_mark", "ballot_box_with_check", "100", "rocket")
# A yes name, with an optional skin tone suffix such as `_tone2` or `::skin-tone-3`, and nothing
# else, so `ok_woman` is not 🆗.
YES_PATTERN = re.compile(rf"(?:{'|'.join(map(re.escape, YES))})(?:[_:]+(?:skin-)?tone-?\d)?")
# The Linear app user of each host. Only these users write drafts.
COMPANION_USERS = (
    "455a6c5c-81fa-4306-b61b-a14f08fb4f10",  # Zannah
    "d2ff5097-29bb-4225-b104-7c7cbd4b02cb",  # Skrye
    "3444802f-3bd4-43f1-bd22-5e19d957eb0e",  # Traya
)
COMMANDS = ("ask", "decline")
# A host's reply in Linear that links the published comment. Every other host comment is a draft.
POSTED = "Posted: "
# GitHub hides an HTML comment, so the published marker stays out of sight and no host keeps state.
PUBLISHED_MARKER = "<!-- companion-published:{} -->"
REPLY_LIMIT = 1000
# A scheme is optional, so a protocol-relative link is compared by host like any other.
LINK = re.compile(r"(?:(?:[a-z][a-z0-9+.-]*:)?//|www\.)[^\s<>()\[\]]*[^\s<>()\[\].,;:!?]", re.IGNORECASE)
MENTION = re.compile(r"(?<!\w)@[\w-]+(?:/[\w-]+)?")
REFERENCE = re.compile(r"(?:[\w.-]+/[\w.-]+)?#\d+")
# The reply is prose, so Markdown links, HTML, protocol-relative URLs and mailto links are invalid.
MARKUP = ("<", "](", "]:", "//", "mailto:")

DRAFT_INSTRUCTIONS = """You draft one GitHub comment that Martin, the maintainer, posts on a community issue or pull request.
Write the reply that Martin's guidance below describes, addressed to the author.
For the command "ask", the reply asks the author for what the guidance names.
For the command "decline", the reply tells the author why Martin closes the item.
Set "reply" to 1 to 3 sentences of prose, with no greeting and no sign-off.
Never tag the author with @, and add no link or @ mention that the guidance does not hold.
When "previous_draft" is set, Martin did not approve it, and his latest guidance says what to change."""

DRAFT_SCHEMA = {
    "type": "object",
    "additionalProperties": False,
    "required": ["reply"],
    "properties": {"reply": {"type": "string"}},
}

COMMENTS_QUERY = """
query($id: String!) {
  issue(id: $id) {
    comments(first: 250) { nodes { id body createdAt editedAt parent { id } user { id } reactions { emoji user { id } } } }
  }
}
"""

COMMENT_CREATE = """
mutation($input: CommentCreateInput!) { commentCreate(input: $input) { success comment { id } } }
"""


# Policy. Every function in this section is pure.


def request(facts):
    """Return (instructions, data) for infer(). Contributor text goes only in data."""
    keys = ("kind", "repository", "author", "title", "body", "comments")
    if facts["kind"] == "pull request":
        keys += ("files", "additions", "deletions")
    if "checks" in facts:
        keys += ("checks",)
    return INSTRUCTIONS, json.dumps({key: facts[key] for key in keys}, ensure_ascii=False)


def validate(result, is_pr):
    """Return the cleaned model result, or None when it breaks any rule."""
    if not isinstance(result, dict) or set(result) != KEYS or not all(isinstance(v, str) for v in result.values()):
        return None
    clean = {key: value.strip() for key, value in result.items()}
    if clean["next"] not in STAGES:
        return None
    for key in ("action", "recommend"):
        if not 1 <= len(clean[key]) <= LINE_LIMIT or clean[key].splitlines() != [clean[key]]:
            return None
    if not 1 <= len(clean["detail"]) <= DETAIL_LIMIT or any(line.strip().startswith(("+++", ">>>")) for line in clean["detail"].splitlines()):
        return None
    if is_pr and not clean["recommend"].lower().startswith("review pending"):
        return None
    return clean


def blockers(pr, runs, reviews, base):
    """Return what the author must do before the pull request can merge, as verb phrases.

    `runs` are the workflow runs at the head, and `reviews` are the pull request reviews.
    `base` maps a workflow ID to its latest completed conclusion on the base branch. A
    failing check counts only when the same workflow passed there, because a failure that
    the base branch shares is Martin's to fix. A held run is not a failure, because it
    waits for Martin. A trusted reviewer's change request counts until that reviewer
    approves or dismisses it.
    """
    found = []
    if pr["draft"]:
        found.append("mark the draft ready for review")
    if pr["head"]["repo"] is None:
        found.append("replace the deleted head fork")
    # GitHub computes mergeability in the background, so "unknown" waits for a later run.
    if pr.get("mergeable_state") == "dirty":
        found.append("resolve the merge conflicts")
    if any(r.get("conclusion") in FAILED and base.get(r.get("workflow_id")) == "success" for r in runs if not is_held(r)):
        found.append("fix the failing checks")
    latest = {}
    for review in reviews:
        login = (review.get("user") or {}).get("login")
        if login in TRUSTED and review["state"] in ("APPROVED", "CHANGES_REQUESTED", "DISMISSED"):
            latest[login] = review["state"]
    if "CHANGES_REQUESTED" in latest.values():
        found.append("address the requested changes")
    return found


def join(phrases):
    """Return the phrases as one English list: "a", "a and b", or "a, b and c"."""
    return phrases[0] if len(phrases) == 1 else ", ".join(phrases[:-1]) + " and " + phrases[-1]


def gate(held, head, draft, files, workflows, created, now):
    """Return None when the held runs may be approved, or the reason when they may not.

    `workflows` holds the text of each workflow file on the base branch, or None when
    any of them could not be read. `created` is the author's account creation time.
    """
    if any(r.get("event") != "pull_request" or r.get("head_sha") != head for r in held):
        return "a held run is not a pull_request run on the head"
    if draft:
        return "the pull request is a draft"
    if any(path.startswith(".github/") for path in files):
        return "it changes files under .github/"
    if workflows is None:
        return "the base workflow files could not be read"
    if any("self-hosted" in text.lower() for text in workflows):
        return "a base workflow uses self-hosted runners"
    if parse_time(created) > now - MIN_ACCOUNT_AGE:
        return "the author's GitHub account is under 30 days old"
    return None


def describe(old, result, login, url, head, held=False):
    """Return the new description: the assessment block, then any other text from `old`.

    A description that starts with an earlier assessment loses that block only, up to
    its closing fence. Linear may return the `+++` fence that the API writes as `>>>`,
    so either form ends the block. Any other description moves below the new block.
    """
    accept = "merge" if "/pull/" in url else "implement"
    if held:
        who, answer = "Martin", "approve the runs on GitHub, then set assess, or cancel the issue."
    elif result["next"] == "martin":
        who, answer = "Martin", f"set {accept} to accept, or cancel the issue."
    else:
        who, answer = login, f"nothing until {login} acts, or set {accept} to accept now, or cancel the issue."
    lines = [
        f"Next: {who} - {result['action']}",
        f"Recommend: {result['recommend']}",
        f"Answer: {answer}",
        "",
        url,
        "",
        "+++ Assessment",
    ]
    if head:
        lines.append(f"Assessed head: {head}")
    lines += [result["detail"], "+++"]
    rest = (old or "").strip()
    if rest.startswith("Next:"):
        old_lines = rest.splitlines()
        start = next((i for i, line in enumerate(old_lines) if line.strip() in ("+++ Assessment", ">>> Assessment")), None)
        end = None if start is None else next((i for i in range(start + 1, len(old_lines)) if old_lines[i].strip() in ("+++", ">>>")), None)
        if end is not None:
            rest = "\n".join(old_lines[end + 1 :]).strip()
    return "\n".join(lines) + (f"\n\n{rest}" if rest else "")


def guidance(comments, since, thread=None):
    """Return Martin's Linear comments after `since` in `thread`, oldest first.

    With no `thread`, only top-level comments count. A `since` of None sets no lower bound.
    """
    found = [
        c
        for c in comments
        if (c.get("user") or {}).get("id") == MARTIN
        and (c.get("parent") or {}).get("id") == thread
        and (since is None or parse_time(c["createdAt"]) > since)
    ]
    return sorted(found, key=lambda c: parse_time(c["createdAt"]))


def drafts(comments, since):
    """Return the draft comments after `since`, oldest first.

    A draft is any comment from a host's Linear app except its `Posted:` reply. Linear shows an
    HTML comment as text, so a draft carries no marker. An edited draft still counts, so it
    stays the latest and `approved()` rejects it.
    """
    found = [
        c
        for c in comments
        if (c.get("user") or {}).get("id") in COMPANION_USERS
        and not (c.get("body") or "").startswith(POSTED)
        and (since is None or parse_time(c["createdAt"]) > since)
    ]
    return sorted(found, key=lambda c: parse_time(c["createdAt"]))


def approved(found):
    """Return the latest draft when Martin's user reacted to it with a yes emoji in any skin tone, or None.

    `found` holds the drafts, oldest first, so a yes emoji on an older draft never counts. An
    edited latest draft is never approved, so Martin approves only the text that he saw.
    """
    if not found or found[-1].get("editedAt"):
        return None
    for reaction in found[-1].get("reactions") or []:
        emoji = reaction.get("emoji") or ""
        if (reaction.get("user") or {}).get("id") == MARTIN and YES_PATTERN.fullmatch(emoji):
            return found[-1]
    return None


def validate_draft(result, guidance_text):
    """Return the cleaned reply, or None when it breaks any rule.

    Every link, @ mention, issue reference and markup token in the reply must appear in
    Martin's guidance. A reply with an HTML comment could fake a marker, so it is invalid too.
    """
    if not isinstance(result, dict) or set(result) != {"reply"} or not isinstance(result["reply"], str):
        return None
    reply = result["reply"].strip()
    if not 1 <= len(reply) <= REPLY_LIMIT or "<!--" in reply:
        return None
    if any(token in reply.lower() and token not in guidance_text.lower() for token in MARKUP):
        return None
    for pattern in (LINK, MENTION, REFERENCE):
        if not set(pattern.findall(reply)) <= set(pattern.findall(guidance_text)):
            return None
    return reply


# Linear and GitHub I/O.


def read_item(gh, url):
    """Return the GitHub item, the model facts, the live head and the REST pull request."""
    owner, repo, _, number = url.split("/")[3:7]
    base = f"/repos/{owner}/{repo}"
    item = gh.get(f"{base}/issues/{number}")
    comments = gh.pages(f"{base}/issues/{number}/comments")
    facts = {
        "kind": "pull request" if item.get("pull_request") else "issue",
        "repository": f"{owner}/{repo}",
        "author": item["user"]["login"],
        "title": item["title"],
        "body": item.get("body") or "",
        "comments": [{"author": (c.get("user") or {}).get("login"), "body": c.get("body") or ""} for c in comments],
    }
    head = pr = None
    if item.get("pull_request"):
        pr = gh.get(f"{base}/pulls/{number}")
        head = pr["head"]["sha"]
        facts["files"] = [f["filename"] for f in gh.pages(f"{base}/pulls/{number}/files")]
        facts["additions"], facts["deletions"] = pr["additions"], pr["deletions"]
    return item, facts, head, pr


def base_workflows(gh, base, ref):
    """Return the text of every workflow file on `ref`, or None when any read fails."""
    try:
        entries = gh.get(f"{base}/contents/.github/workflows?ref={ref}")
        texts = [base64.b64decode(gh.get(e["url"])["content"]).decode("utf-8") for e in entries if e["type"] == "file"]
    except (HttpError, KeyError, ValueError):
        return None
    # The contents API returns empty content for a file over 1 MB.
    return None if any(not text for text in texts) else texts


def base_conclusions(gh, base, ref, runs):
    """Return the latest completed push run conclusion on `ref` for each workflow that failed at the head.

    A workflow with no such run maps to None, so its failure never blames the author.
    """
    found = {}
    for run in runs:
        if run.get("conclusion") in FAILED and not is_held(run) and run["workflow_id"] not in found:
            path = f"{base}/actions/workflows/{run['workflow_id']}/runs?branch={ref}&event=push&status=completed&per_page=1"
            latest = gh.get(path)["workflow_runs"]
            found[run["workflow_id"]] = latest[0]["conclusion"] if latest else None
    return found


def run_states(gh, base, head):
    """Return the workflow runs at `head` and the set of their IDs, statuses and conclusions."""
    runs = gh.pages(f"{base}/actions/runs?head_sha={head}", key="workflow_runs")
    return runs, {(r["id"], r.get("status"), r.get("conclusion")) for r in runs}


def assess(gh, lt, url, found, stage, cfg, notified, asked):
    node = found["issue"]
    key = node["identifier"]
    item, facts, head, pr = read_item(gh, url)
    link = item["html_url"]
    if item["state"] != "open":
        print(f"{url} skip closed", flush=True)
        return
    stored = (found["metadata"] or {}).get("head")
    if head and head != stored:
        # The Linear companion records the head first, so it never sees this assessment as stale.
        print(f"{url} skip head not recorded", flush=True)
        return
    is_pr = head is not None
    reason = None
    blocked = []
    if is_pr:
        base = "/repos/" + "/".join(url.split("/")[3:5])
        runs, states = run_states(gh, base, head)
        held = [r for r in runs if is_held(r)]
        if any(r.get("status") != "completed" for r in runs if not is_held(r)):
            print(f"{url} skip CI running", flush=True)
            return
        conclusions = base_conclusions(gh, base, pr["base"]["ref"], runs)
        blocked = blockers(pr, runs, gh.pages(f"{base}/pulls/{pr['number']}/reviews"), conclusions)
        if held and not blocked:
            workflows = base_workflows(gh, base, pr["base"]["ref"])
            created = gh.get(f"/users/{facts['author']}")["created_at"]
            reason = gate(held, head, pr["draft"], facts["files"], workflows, created, datetime.now(UTC))
            if reason is None:
                asked.append(url)
                for run in held:
                    gh.request("POST", f"{base}/actions/runs/{run['id']}/approve")
                print(f"{url} CI approved", flush=True)
                send(f"🤞🏻 {link} - {item['title']} ({key}): CI approved")
                return
        elif not held:
            facts["checks"] = [
                {"workflow": r.get("name"), "conclusion": r.get("conclusion")}
                | ({"base": conclusions.get(r["workflow_id"])} if r.get("workflow_id") in conclusions else {})
                for r in runs
            ]
    asked.append(url)
    result = validate(infer(*request(facts), SCHEMA, effort=EFFORT), is_pr)
    if result is None:
        print(f"{url} skip no valid assessment", flush=True)
        failure = f"{node['id']}:{item['updated_at']}:{head}"
        notified.once(failure, f"🤷🏻 {LINEAR_ISSUE}{key} - {item['title']}: no valid assessment, Linear unchanged")
        return
    # The author or another host can act during the model call, so both sides are read again.
    again, _, head_again, _ = read_item(gh, url)
    changed = again["updated_at"] != item["updated_at"] or head_again != head or again["state"] != "open"
    if changed or (is_pr and run_states(gh, base, head)[1] != states):
        print(f"{url} skip changed during assessment", flush=True)
        return
    issue = linear(lt, ISSUE_QUERY, {"id": node["id"]})["issue"]
    label_ids = {label["id"] for label in issue["labels"]["nodes"]}
    if issue["state"]["type"] in ("completed", "canceled") or cfg["stages"][stage] not in label_ids:
        print(f"{url} skip Linear changed during assessment", flush=True)
        return
    if blocked:
        result = {**result, "next": "author", "action": join(blocked)}
    elif reason:
        result = {**result, "next": "martin", "action": f"decide whether to run CI, held because {reason}"}
    target = STAGES[result["next"]]
    data = {
        "description": describe(issue["description"], result, facts["author"], link, head, held=bool(reason)),
        "removedLabelIds": [cfg["stages"][stage]],
        "addedLabelIds": [cfg["stages"][target]],
        "stateId": cfg["states"][STAGE_STATUS[target]],
    }
    linear(lt, ISSUE_UPDATE, {"id": node["id"], "input": data})
    # A valid assessment ends the failure, so the item no longer goes last.
    notified.forget(f"{node['id']}:")
    print(f"{url} {stage} to {target}", flush=True)
    line = f"{LINEAR_ISSUE}{key} - {again['title']}"
    send(f"💭 {line}: decide" if target == "decide" else f"⏳ {line}: waiting for {facts['author']}")


def command_since(lt, issue_id, cfg):
    """Return when the item entered the stage before its latest `ask` or `decline`, that command, and when it was set.

    Guidance counts only after the first time, because Martin writes it before he sets the
    command. Drafts count only after the command was set, so a new command ignores the drafts
    of an earlier one. Issue creation records no label, so an item that went from `assess`
    straight to a command has no lower bound. The command and its time are None when the
    history holds no command.
    """
    commands = {cfg["stages"][name]: name for name in COMMANDS if name in cfg["stages"]}
    stages = set(cfg["stages"].values())
    entries, after = [], None
    while True:
        page = linear(lt, HISTORY_QUERY, {"id": issue_id, "after": after})["issue"]["history"]
        entries += page["nodes"]
        if not page["pageInfo"]["hasNextPage"]:
            break
        after = page["pageInfo"]["endCursor"]
    command = commanded = None
    for entry in sorted(entries, key=lambda e: parse_time(e["createdAt"]), reverse=True):
        added = set(entry["addedLabelIds"] or [])
        if command and added & stages:
            return parse_time(entry["createdAt"]), command, commanded
        if not command:
            command = next((commands[i] for i in added if i in commands), None)
            commanded = command and parse_time(entry["createdAt"])
    return None, command, commanded


def unchanged(lt, node, stage, cfg):
    """Return True when the Linear issue is open and still in `stage`."""
    issue = linear(lt, ISSUE_QUERY, {"id": node["id"]})["issue"]
    label_ids = {label["id"] for label in issue["labels"]["nodes"]}
    return issue["state"]["type"] not in ("completed", "canceled") and cfg["stages"][stage] in label_ids


def move(lt, node, stage, target, cfg):
    data = {
        "removedLabelIds": [cfg["stages"][stage]],
        "addedLabelIds": [cfg["stages"][target]],
        "stateId": cfg["states"][STAGE_STATUS[target]],
    }
    linear(lt, ISSUE_UPDATE, {"id": node["id"], "input": data})


def draft(lt, url, node, title, facts, stage, command, notes, thread, previous, cfg, notified, asked):
    """Ask the model for a reply from Martin's `notes`, and post it as a Linear draft in `thread`."""
    text = "\n\n".join(note["body"] for note in notes)
    # Martin's guidance is trusted, so it goes in the instructions. Contributor text stays data.
    instructions = f'{DRAFT_INSTRUCTIONS}\n\nThe command is "{command}". Martin\'s guidance:\n\n{text}'
    data = facts | {"previous_draft": previous}
    asked.append(url)
    reply = validate_draft(infer(instructions, json.dumps(data, ensure_ascii=False), DRAFT_SCHEMA, effort=EFFORT), text)
    if reply is None:
        print(f"{url} skip no valid draft", flush=True)
        notified.once(f"{node['id']}:draft:{notes[-1]['id']}", f"🤷🏻 {title}: no valid draft, Linear unchanged")
        return
    if not unchanged(lt, node, stage, cfg):
        print(f"{url} skip Linear changed during draft", flush=True)
        return
    linear(lt, COMMENT_CREATE, {"input": {"issueId": node["id"], "parentId": thread, "body": reply}})
    if stage != "approve":
        move(lt, node, stage, "approve", cfg)
    notified.forget(f"{node['id']}:")
    print(f"{url} {stage} drafted", flush=True)
    send(f"✍🏻 {title}: {command} draft waiting for approval")


def publish(gh, lt, node, item, title, latest, command, thread, notes, cfg, notified):
    """Post the approved draft on GitHub once, link it in Linear, then finish the command.

    The text is checked again against Martin's current guidance in `notes`, so a draft
    that breaks a rule never reaches GitHub.
    """
    url = item["html_url"]
    owner, repo, _, number = url.split("/")[3:7]
    base = f"/repos/{owner}/{repo}"
    if not unchanged(lt, node, "approve", cfg):
        print(f"{url} skip Linear changed", flush=True)
        return
    text = validate_draft({"reply": latest["body"]}, "\n\n".join(n["body"] for n in notes))
    if text is None:
        print(f"{url} skip invalid draft", flush=True)
        notified.once(f"{node['id']}:publish:{latest['id']}", f"🤷🏻 {title}: approved draft is invalid, nothing posted")
        return
    marker = PUBLISHED_MARKER.format(latest["id"])
    # A rerun after a failure part way finds the marker, so GitHub gets the comment once. The
    # comments are read just before the post, so a host that posted earlier in this run is seen.
    posted = next(
        (
            c
            for c in gh.pages(f"{base}/issues/{number}/comments")
            if (c.get("user") or {}).get("login") in COMPANION_ACCOUNTS and marker in (c.get("body") or "")
        ),
        None,
    )
    if posted is None:
        posted = gh.request("POST", f"{base}/issues/{number}/comments", {"body": f"{text}\n\n{marker}"})[1]
    linear(lt, COMMENT_CREATE, {"input": {"issueId": node["id"], "parentId": thread, "body": f"{POSTED}{posted['html_url']}"}})
    if command == "ask":
        move(lt, node, "approve", "waiting", cfg)
        done = f"asked {item['user']['login']}"
    else:
        # GitHub accepts a state reason only for an issue. The Linear companion then cancels the Linear issue.
        is_pr = bool(item.get("pull_request"))
        gh.request("PATCH", f"{base}/issues/{number}", {"state": "closed"} if is_pr else {"state": "closed", "state_reason": "not_planned"})
        done = "declined"
    print(f"{url} {command} published", flush=True)
    send(f"💬 {posted['html_url']} - {item['title']} ({node['identifier']}): {done}")


def follow(gh, lt, url, found, stage, cfg, notified, asked):
    """Draft, redraft or publish the reply for an item in `ask`, `decline` or `approve`."""
    node = found["issue"]
    since, command, commanded = command_since(lt, node["id"], cfg)
    comments = linear(lt, COMMENTS_QUERY, {"id": node["id"]})["issue"]["comments"]["nodes"]
    latest = thread = None
    if stage in COMMANDS:
        command = stage
        # A run that posted the draft but failed to move the item finishes the move, so no second draft follows.
        if drafts(comments, commanded):
            if unchanged(lt, node, stage, cfg):
                move(lt, node, stage, "approve", cfg)
                print(f"{url} {stage} to approve, draft exists", flush=True)
            return
        notes = guidance(comments, since)
    else:
        found_drafts = drafts(comments, commanded)
        notes = []
        # With no draft or no command, `latest` stays None and the item returns to `decide` below.
        if found_drafts and command:
            latest = found_drafts[-1]
            thread = (latest.get("parent") or latest)["id"]
        # Martin's yes emoji wins over a later reply, because it is the explicit signal. Without it,
        # only his reply in the thread after the latest draft asks for a new draft.
        if latest and not approved(found_drafts):
            if not guidance(comments, parse_time(latest["createdAt"]), thread) or len(asked) == ASSESS_CAP:
                print(f"{url} skip waiting for approval", flush=True)
                return
            notes = sorted(guidance(comments, since) + guidance(comments, since, thread), key=lambda n: parse_time(n["createdAt"]))
    item, facts, _, _ = read_item(gh, url)
    if item["state"] != "open":
        print(f"{url} skip closed", flush=True)
        return
    title = f"{LINEAR_ISSUE}{node['identifier']} - {item['title']}"
    if latest and not notes:
        current = guidance(comments, since) + guidance(comments, since, thread)
        publish(gh, lt, node, item, title, latest, command, thread, current, cfg, notified)
        return
    if not notes:
        if unchanged(lt, node, stage, cfg):
            move(lt, node, stage, "decide", cfg)
            if stage == "approve":
                print(f"{url} approve to decide, no draft", flush=True)
                send(f"✋🏻 {title}: approve has no draft, set ask or decline first")
            else:
                print(f"{url} {stage} to decide, no guidance", flush=True)
                send(f"✋🏻 {title}: {command} needs guidance, add a comment first")
        return
    previous = latest and latest["body"].strip()
    draft(lt, url, node, title, facts, stage, command, notes, thread or notes[-1]["id"], previous, cfg, notified, asked)


def order(entry, failures):
    """Return the sort key for one picked (url, found, stage) entry.

    An approval goes first, so no model call delays it and another host cannot post it too.
    A command goes before an assessment, because Martin waits for its draft. An item that
    already failed goes last in its group, so one item that always fails never blocks the queue.
    """
    node = entry[1]["issue"]
    failed = any(k.startswith(f"{node['id']}:") for k in failures)
    return entry[2] != "approve", entry[2] == "assess", failed, int(node["identifier"].split("-")[-1])


def run():
    gh = github(NAME)
    lt = token()
    cfg = setup(lt)
    notified = Notified(NAME)
    stage_names = {cfg["stages"][name]: name for name in ("assess", *COMMANDS, "approve") if name in cfg["stages"]}
    picked = {}
    for url, found in linear_issues(lt).items():
        node = found["issue"]
        stages = [stage_names[label["id"]] for label in node["labels"]["nodes"] if label["id"] in stage_names]
        if stages and node["state"]["type"] not in ("completed", "canceled"):
            picked.setdefault(node["id"], (url, found, stages[0]))

    # Only an item that reached the model counts towards the cap, as in create_oldest().
    failed, asked = [], []
    # An approval needs no model, so a full cap skips the other items instead of ending the run.
    for url, found, stage in sorted(picked.values(), key=lambda entry: order(entry, notified.keys)):
        if len(asked) == ASSESS_CAP and stage != "approve":
            continue
        try:
            if stage == "assess":
                assess(gh, lt, url, found, stage, cfg, notified, asked)
            else:
                follow(gh, lt, url, found, stage, cfg, notified, asked)
        except Exception as error:  # noqa: BLE001 - one item never stops the run.
            print(f"{url} error {type(error).__name__}: {error}", flush=True)
            failed.append(url)
    if failed:
        raise RuntimeError(f"{len(failed)} items failed: " + ", ".join(failed))


def main():
    return run_with_health(NAME, run)


if __name__ == "__main__":
    sys.exit(main())
