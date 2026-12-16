"""Assess community issues and pull requests in the `new` or `updated` stage.

Each run asks the local model about at most ASSESS_CAP items, oldest first. It
rewrites the three opening lines of the Linear description (Next, Recommend and
Answer) and moves the issue to `decide` or `waiting` in one update. A missing or
malformed model answer writes nothing. The companion never reviews code, never
sets `ready`, and posts no comments. request(), validate() and describe() make no
network call, so the unit tests cover them with plain data.
"""

import json
import sys
from datetime import UTC, datetime, timedelta

from common import Notified, github, infer, run_with_health, send
from linear_companion import (
    ISSUE_UPDATE,
    linear,
    linear_issues,
    parse_time,
    setup,
    token,
)

NAME = "contribution-companion"
ASSESS_CAP = 2
EFFORT = "low"
LINE_LIMIT = 300
DETAIL_LIMIT = 4000
KEYS = {"next", "action", "recommend", "answer", "detail"}
STAGES = {"martin": "decide", "author": "waiting"}

INSTRUCTIONS = """You triage one community issue or pull request for Martin, the maintainer.
Nobody posts comments for you, so only the existing comments ask the author anything.
Set "next" to "author" only when a comment already holds a question or change request to the author that the author has not answered.
Otherwise set "next" to "martin", also when the author must still be asked something.
Set "action" to what the person in "next" does, in their own terms, in one short sentence.
When Martin must ask the author something, "action" and "recommend" say what Martin asks.
Set "recommend" to your recommendation to Martin, in one short sentence.
For a pull request, judge its scope, its completeness and the contributor's sentiment, not the code, and start "recommend" with "review pending".
Set "answer" to one full sentence that tells Martin how to answer by changing the stage label, for example "Set ready to accept, set waiting to ask the author, or cancel the issue."
When the author acts next, "answer" still says what Martin can do, for example "Nothing until the author replies, or set ready to accept now, or cancel the issue."
Set "detail" to the reasons behind the assessment, in short Markdown paragraphs or bullets.
Each of action, recommend and answer is one line. No line in detail starts with "+++" or ">>>"."""

SCHEMA = {
    "type": "object",
    "additionalProperties": False,
    "required": ["next", "action", "recommend", "answer", "detail"],
    "properties": {
        "next": {"type": "string", "enum": ["martin", "author"]},
        "action": {"type": "string"},
        "recommend": {"type": "string"},
        "answer": {"type": "string"},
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
    return INSTRUCTIONS, json.dumps({key: facts[key] for key in keys}, ensure_ascii=False)


def validate(result, is_pr):
    """Return the cleaned model result, or None when it breaks any rule."""
    if not isinstance(result, dict) or set(result) != KEYS or not all(isinstance(v, str) for v in result.values()):
        return None
    clean = {key: value.strip() for key, value in result.items()}
    if clean["next"] not in STAGES:
        return None
    for key in ("action", "recommend", "answer"):
        if not 1 <= len(clean[key]) <= LINE_LIMIT or clean[key].splitlines() != [clean[key]]:
            return None
    if not 1 <= len(clean["detail"]) <= DETAIL_LIMIT or any(line.strip().startswith(("+++", ">>>")) for line in clean["detail"].splitlines()):
        return None
    if is_pr and not clean["recommend"].lower().startswith("review pending"):
        return None
    return clean


def describe(old, result, login, url, head):
    """Return the new description: the assessment block, then any other text from `old`.

    A description that starts with an earlier assessment loses that block only, up to
    its closing fence. Linear may return the `+++` fence that the API writes as `>>>`,
    so either form ends the block. Any other description moves below the new block.
    """
    who = "Martin" if result["next"] == "martin" else login
    lines = [
        f"Next: {who} - {result['action']}",
        f"Recommend: {result['recommend']}",
        f"Answer: {result['answer']}",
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


def fresh(item):
    """Return True when the GitHub item changed within the last day, as in the Linear companion."""
    return parse_time(item["updated_at"]) >= datetime.now(UTC) - timedelta(days=1)


def read_item(gh, url):
    """Return the GitHub item, the model facts, and the live head of a pull request."""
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
    head = None
    if item.get("pull_request"):
        pr = gh.get(f"{base}/pulls/{number}")
        head = pr["head"]["sha"]
        facts["files"] = [f["filename"] for f in gh.pages(f"{base}/pulls/{number}/files")]
        facts["additions"], facts["deletions"] = pr["additions"], pr["deletions"]
    return item, facts, head


def assess(gh, lt, url, found, stage, cfg, notified, asked):
    node = found["issue"]
    key = node["identifier"]
    item, facts, head = read_item(gh, url)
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
    asked.append(url)
    result = validate(infer(*request(facts), SCHEMA, effort=EFFORT), is_pr)
    if result is None:
        print(f"{url} skip no valid assessment", flush=True)
        failure = f"{node['id']}:{item['updated_at']}:{head}"
        notified.once(failure, f"🤷🏻 {link} - {item['title']} ({key}): no valid assessment, Linear unchanged")
        return
    # The author or another host can act during the model call, so both sides are read again.
    again, _, head_again = read_item(gh, url)
    if again["updated_at"] != item["updated_at"] or head_again != head or again["state"] != "open":
        print(f"{url} skip changed during assessment", flush=True)
        return
    issue = linear(lt, ISSUE_QUERY, {"id": node["id"]})["issue"]
    label_ids = {label["id"] for label in issue["labels"]["nodes"]}
    if issue["state"]["type"] in ("completed", "canceled") or cfg["stages"][stage] not in label_ids:
        print(f"{url} skip Linear changed during assessment", flush=True)
        return
    target = STAGES[result["next"]]
    data = {
        "description": describe(issue["description"], result, facts["author"], link, head),
        "removedLabelIds": [cfg["stages"][stage]],
        "addedLabelIds": [cfg["stages"][target]],
    }
    linear(lt, ISSUE_UPDATE, {"id": node["id"], "input": data})
    print(f"{url} {stage} to {target}", flush=True)
    if fresh(again):
        line = f"{link} - {again['title']} ({key})"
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
