"""Assess community issues and pull requests in the `new` or `updated` stage.

Each run asks the local model about at most ASSESS_CAP items, oldest first. It
rewrites the three opening lines of the Linear description (Next, Recommend and
Answer) and moves the issue to `decide` or `waiting` in one update. A missing or
malformed model answer writes nothing. The companion never reviews code, never
sets `ready`, and posts no comments. A pull request waits for CI. A pull request
with a blocker from blockers() goes to `waiting`, because only its author can clear
it. Otherwise gate() decides whether the companion approves runs that GitHub holds.
request(), validate(), blockers(), gate() and describe() make no network call, so
the unit tests cover them with plain data.
"""

import base64
import json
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
    ISSUE_UPDATE,
    LINEAR_ISSUE,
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
    if held:
        who, answer = "Martin", "approve the runs on GitHub, then set updated to re-assess, or cancel the issue."
    elif result["next"] == "martin":
        who, answer = "Martin", "set ready to accept, waiting to ask the author, or cancel the issue."
    else:
        who, answer = login, f"nothing until {login} acts, or set ready to accept now, or cancel the issue."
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
    }
    linear(lt, ISSUE_UPDATE, {"id": node["id"], "input": data})
    # A valid assessment ends the failure, so the item no longer goes last.
    notified.forget(f"{node['id']}:")
    print(f"{url} {stage} to {target}", flush=True)
    line = f"{LINEAR_ISSUE}{key} - {again['title']}"
    send(f"💭 {line}: decide" if target == "decide" else f"⏳ {line}: waiting for {facts['author']}")


def run():
    gh = github(NAME)
    lt = token()
    cfg = setup(lt)
    notified = Notified(NAME)
    stage_names = {cfg["stages"][name]: name for name in ("new", "updated") if name in cfg["stages"]}
    picked = {}
    for url, found in linear_issues(lt).items():
        node = found["issue"]
        stages = [stage_names[label["id"]] for label in node["labels"]["nodes"] if label["id"] in stage_names]
        # The Linear companion reports a transferred item once, and GitHub only redirects it.
        transferred = (found["metadata"] or {}).get("transferred")
        if stages and not transferred and node["state"]["type"] not in ("completed", "canceled"):
            picked.setdefault(node["id"], (url, found, stages[0]))

    # An item that already failed goes last, so one item that always fails never blocks the queue.
    def order(entry):
        node = entry[1]["issue"]
        failed = any(k.startswith(f"{node['id']}:") for k in notified.keys)
        return failed, int(node["identifier"].split("-")[-1])

    # Only an item that reached the model counts towards the cap, as in create_oldest().
    failed, asked = [], []
    for url, found, stage in sorted(picked.values(), key=order):
        if len(asked) == ASSESS_CAP:
            break
        try:
            assess(gh, lt, url, found, stage, cfg, notified, asked)
        except Exception as error:  # noqa: BLE001 - one item never stops the run.
            print(f"{url} error {type(error).__name__}: {error}", flush=True)
            failed.append(url)
    if failed:
        raise RuntimeError(f"{len(failed)} items failed: " + ", ".join(failed))


def main():
    return run_with_health(NAME, run)


if __name__ == "__main__":
    sys.exit(main())
