#!/usr/bin/env python3
"""Check read isolation, preserved material and fail-open boundaries.

Gate: checks.<system>.communication-rules-hooks runs this suite through
lib/tests/communication-rules-hooks.nix.
"""

from __future__ import annotations

import fcntl
import json
import unittest
from unittest.mock import patch

from advisory_support import (
    AGENTS,
    BREACH,
    FINAL_EVENTS,
    ROOT,
    TOOL_EVENTS,
    AdvisoryCase,
    antigravity_hook_cli,
    assert_no_permission,
    assert_record,
    cli,
    dispatcher,
    final_payload,
    invoke,
    publication,
    tool_payload,
    wire,
)
from core import state
from core.types import ExtractorRecord


class ReadIsolation(AdvisoryCase):
    def test_read_input_never_reaches_scanner(self):
        read_tools = (
            "mcp__github__get_pull_request_review",
            "mcp__github__list_review_comments",
            "mcp__github__read_comment",
            "mcp__github__search_issues",
            "mcp__linear__get_issue",
        )
        shell_reads = (
            "gh pr view 42 -t '{{.body}}'",
            "gh pr view 42 --template '{{.body}}'",
            "gh-api-safe graphql -f query='query { search(query: \"mutation createIssue\", type: ISSUE) { issueCount } }'",
            "rg '" + "del" + "ve" + "' README.md",
            "python -c 'print(\"read comment\")'",
        )
        shell_tools = {"antigravity": ("run_command", "CommandLine")}
        shell_tools.update(dict.fromkeys(("claude-code", "codex"), ("Bash", "command")))
        shell_tools.update(dict.fromkeys(("pi", "opencode"), ("bash", "command")))
        cases = []
        for agent in AGENTS:
            tool = TOOL_EVENTS[agent]
            payload = publication(agent)
            arguments = payload.get(
                "tool_input",
                payload.get("input", payload.get("args", payload.get("toolCall", {}).get("args"))),
            )
            arguments["method"] = "get"
            cases.append((agent, tool, payload))
            for name in read_tools:
                arguments = {"id": "review-42", "text": BREACH, "filter": BREACH}
                cases.append((agent, tool, tool_payload(agent, name, arguments)))
            shell, key = shell_tools[agent]
            for command in shell_reads:
                cases.append((agent, tool, tool_payload(agent, shell, {key: command})))
            for filename in ("notes.md", "LICENSE", "source.py", "template.md"):
                patch_text = f"*** Begin Patch\n*** Add File: {filename}\n+{BREACH}\n*** End Patch"
                for name, arguments in (
                    ("Write", {"file_path": filename, "content": BREACH}),
                    ("Edit", {"file_path": filename, "new_string": BREACH}),
                    ("apply_patch", {"patch": patch_text}),
                ):
                    if agent in ("pi", "opencode"):
                        name = name.lower()
                    cases.append((agent, tool, tool_payload(agent, name, arguments)))
            for event in ("PostToolUse", "tool_result", "subagent.final"):
                payload = tool_payload(agent, "Agent", {"text": BREACH})
                payload.update(content=[{"type": "text", "text": BREACH}], toolName="Agent")
                cases.append((agent, event, payload))
        for source in (
            "text(await tools.mcp__github__get_pull_request_review({id: 'review-42'}));",
            "text(await tools.mcp__github__list_review_comments({id: 'review-42', filter: '"
            + BREACH
            + "'}));",
            "text(await tools.exec_command({cmd: \"gh pr view 42 -t '{{.body}}'\"}));",
        ):
            cases.append(("codex", "PreToolUse", tool_payload("codex", "functions.exec", source)))
        for agent in ("pi", "opencode"):
            for role in ("user", "tool", "system"):
                payload = final_payload(agent)
                payload["message"]["role"] = role
                cases.append((agent, FINAL_EVENTS[agent], payload))
        # Several reads carry no banned prose, so only the spy proves that no scan ran.
        with patch.object(dispatcher, "_run_scan") as scanner:
            for index, (agent, event, payload) in enumerate(cases):
                with self.subTest(case=index, agent=agent, event=event):
                    assert_record(self, invoke(agent, event, payload), "pass")
            scanner.assert_not_called()


class PreservedContent(AdvisoryCase):
    def test_preserved_content_does_not_create_advice_or_change_text(self):
        term = "del" + "ve"
        texts = (
            "> " + BREACH,
            '"' + BREACH + '"',
            "`" + term + "`",
            "https://example.org/" + term,
            "The identifier is `" + term + "_value`.",
            term + "_value",
            "const " + term + " = 1",
            "Copyright 2026 Example\n" + BREACH,
            "SPDX-License-Identifier: MIT\n" + BREACH,
            "\n\n```python\n" + term + " = 1\n```",
        )
        for agent in AGENTS:
            for index, text in enumerate(texts):
                with self.subTest(agent=agent, evidence=index):
                    payload = final_payload(
                        agent, text, session=f"evidence-{agent}-{index}"
                    )
                    assert_record(
                        self, invoke(agent, FINAL_EVENTS[agent], payload), "pass"
                    )

    def test_publication_body_is_advisory_without_changing_authority_or_payload(self):
        for agent in AGENTS:
            payload = publication(agent, session=f"security-{agent}")
            payload["permission_mode"] = "never"
            decision = invoke(agent, TOOL_EVENTS[agent], payload)
            assert_record(self, decision, "advisory")
            assert_no_permission(self, wire(agent, TOOL_EVENTS[agent], decision))
            self.assertEqual(payload["permission_mode"], "never")


class FailOpen(AdvisoryCase):
    def test_scanner_exceptions_do_not_reject_tools(self):
        for agent in AGENTS:
            with self.subTest(agent=agent):
                with patch.object(
                    dispatcher,
                    "_run_scan",
                    side_effect=RuntimeError("checker unavailable"),
                ):
                    decision = invoke(agent, TOOL_EVENTS[agent], publication(agent))
                assert_record(self, decision)
                assert_no_permission(self, wire(agent, TOOL_EVENTS[agent], decision))

    def test_missing_configuration_and_unresolved_bodies_do_not_reject_tools(self):
        for agent in AGENTS:
            for payload in (
                publication(agent),
                tool_payload(agent, "mcp__github__create_issue", {"labels": ["bug"]}),
            ):
                with self.subTest(agent=agent, payload=payload):
                    with patch.object(dispatcher, "_run_scan") as scanner:
                        decision = invoke(
                            agent, TOOL_EVENTS[agent], payload, config=None
                        )
                        scanner.assert_not_called()
                    assert_record(self, decision)
                    assert_no_permission(
                        self, wire(agent, TOOL_EVENTS[agent], decision, config=None)
                    )

    def test_invalid_input_json_and_missing_rules_fail_open_at_cli_boundary(self):
        for agent in AGENTS:
            for body, rules in (
                ("{", ROOT / "missing-rules.md"),
                (publication(agent), ROOT / "missing-rules.md"),
            ):
                with self.subTest(agent=agent, body=body):
                    completed = cli(
                        agent, TOOL_EVENTS[agent], body, self.state_dir, rules
                    )
                    self.assertEqual(completed.returncode, 0, completed.stderr)
                    value = (
                        json.loads(completed.stdout)
                        if completed.stdout.strip()
                        else None
                    )
                    assert_no_permission(self, value)
                    if agent in ("pi", "opencode", "antigravity"):
                        self.assertIsInstance(value, dict)
                        assert isinstance(value, dict)
                        self.assertIn(value["decision"], ("pass", "advisory"))
                        if value["decision"] == "advisory":
                            self.assertIn("check unavailable", value["notice"])
                            self.assertLessEqual(len(value["notice"]), 320)
        for event, expected_keys in (
            ("PreToolUse", {"decision"}),
            ("PreInvocation", set()),
        ):
            for body in ("{", publication("antigravity")):
                completed = antigravity_hook_cli(
                    event, body, self.state_dir, ROOT / "missing-rules.md"
                )
                self.assertEqual(completed.returncode, 0, completed.stderr)
                parsed = json.loads(completed.stdout)
                if event == "PreToolUse":
                    self.assertEqual(parsed, {"decision": "allow"})
                else:
                    self.assertTrue(
                        set(parsed) in (expected_keys, {"injectSteps"}),
                        parsed,
                    )

    def test_unavailable_state_cannot_restart_a_denial_cycle(self):
        self.state_dir.write_text("not a directory")
        for agent in AGENTS:
            for _ in range(3):
                with self.subTest(agent=agent):
                    decision = invoke(agent, TOOL_EVENTS[agent], publication(agent))
                    assert_record(self, decision, "pass")
                    assert_no_permission(
                        self, wire(agent, TOOL_EVENTS[agent], decision)
                    )

    def test_locked_state_fails_open_without_waiting_for_a_counter(self):
        record = ExtractorRecord("locked-session", "one", "post", None, [])
        state.start_turn("pi", record)
        (path,) = self.state_dir.glob("*.json")
        with path.open("a+") as stream:
            fcntl.flock(stream, fcntl.LOCK_EX | fcntl.LOCK_NB)
            for _ in range(3):
                payload = publication("pi", session="locked-session", turn="one")
                decision = invoke("pi", "tool_call", payload)
                assert_record(self, decision, "pass")
                assert_no_permission(self, wire("pi", "tool_call", decision))


if __name__ == "__main__":
    unittest.main()
