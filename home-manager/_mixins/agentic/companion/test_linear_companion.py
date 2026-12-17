# Run by checks.<system>.linear-companion.
# Guards the stage rules: an author's reply, new commits, a change request, or a reopening move a tracked item
# to assess, never to merge or implement, a command on the wrong item type returns to decide, and a
# closed item leaves its stage. Also guards the create cap:
# a run creates only the two oldest untracked items and never caps closures. Also guards label creation:
# only the label key creates a missing Repository label, and the item is tracked in the same run.
import itertools
import sys
import unittest
from datetime import datetime, timezone
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))

from linear_companion import STAGE_STATUS, TEAM_ID, add_labels, changes_requested, create_oldest, decide, plan  # noqa: E402

EARLIER = datetime(2026, 12, 1, tzinfo=timezone.utc)
LATER = datetime(2026, 12, 2, tzinfo=timezone.utc)


def item(state="open", is_pr=False, merged=False, state_reason=None, head=None, author_comment_at=None, reopened_at=None):
    return {
        "state": state,
        "merged": merged,
        "state_reason": state_reason,
        "is_pr": is_pr,
        "head": head,
        "author_comment_at": author_comment_at,
        "reopened_at": reopened_at,
    }


def issue(stage: str | None = "assess", state_type="backlog", head=None, waiting_at=None, closed_at=None, status=None):
    status = status or STAGE_STATUS.get(stage)
    return {"stage": stage, "state_type": state_type, "status": status, "head": head, "waiting_at": waiting_at, "closed_at": closed_at}


class StageTest(unittest.TestCase):
    def test_contributor_action_moves_to_assess_and_never_to_a_command(self):
        assess = ("to-assess", "assess", "Backlog")
        self.assertEqual(decide(item(author_comment_at=LATER), issue(stage="waiting", waiting_at=EARLIER)), assess)
        self.assertIsNone(decide(item(author_comment_at=EARLIER), issue(stage="waiting", waiting_at=LATER)))
        for stage in ("waiting", "decide", "merge"):
            self.assertEqual(decide(item(is_pr=True, head="b"), issue(stage=stage, head="a")), assess)
        for state_type in ("completed", "canceled"):
            closed = issue(stage=None, state_type=state_type, closed_at=EARLIER)
            self.assertEqual(decide(item(reopened_at=LATER), closed), ("reopen", "assess", "Backlog"))
            # Martin closed the Linear issue after the last reopening, so it stays closed.
            self.assertIsNone(decide(item(reopened_at=EARLIER), issue(stage=None, state_type=state_type, closed_at=LATER)))
        stages = (None, "assess", "waiting", "decide", "merge", "implement")
        times = (None, EARLIER, LATER)
        statuses = (None, "Backlog", "Todo", "In Progress", "In Review")
        for stage, state_type, state, is_pr, reply, head, reopened, status in itertools.product(
            stages, ("backlog", "completed", "canceled"), ("open", "closed"), (False, True), times, (None, "a", "b"), times, statuses
        ):
            linear_issue = issue(stage, state_type, head="a", waiting_at=EARLIER, closed_at=EARLIER, status=status)
            result = decide(item(state, is_pr, head=head, author_comment_at=reply, reopened_at=reopened), linear_issue)
            if result is not None:
                self.assertNotIn(result[1], ("merge", "implement"))
                # The status correction never touches a closed issue or an issue with no stage.
                if result[0] == "status":
                    self.assertTrue(stage and state == "open" and state_type == "backlog")
                # Only a command on the wrong item type goes back to decide.
                wrong_type = (stage, is_pr) in (("merge", False), ("implement", True))
                self.assertEqual(result[1] == "decide", wrong_type and state == "open" and state_type == "backlog")
            if stage and state == "open" and state_type == "backlog":
                # Whatever happens, an open issue ends in the status of its stage, so a status set by hand goes back.
                action, new_stage, new_status = result or (None, None, None)
                self.assertEqual(new_status or linear_issue["status"], STAGE_STATUS[new_stage or stage])

    def test_change_request_after_assessment_moves_to_assess(self):
        # WW-922: a change request left the stale "merge" recommendation in Linear until the author pushed.
        def pr(**changes):
            return {**item(is_pr=True, head="a"), **changes}

        for stage in ("decide", "merge"):
            self.assertEqual(decide(pr(changes_requested=True), issue(stage=stage, head="a")), ("to-assess", "assess", "Backlog"))
            self.assertIsNone(decide(pr(changes_requested=False), issue(stage=stage, head="a")))
        # In `waiting` the author already has the turn, so the change request moves nothing.
        self.assertIsNone(decide(pr(changes_requested=True), issue(stage="waiting", head="a")))
        reviews = [
            {"user": {"login": "flexiondotorg"}, "state": "CHANGES_REQUESTED"},
            {"user": {"login": "someone-else"}, "state": "CHANGES_REQUESTED"},
        ]
        self.assertTrue(changes_requested(reviews))
        # A later approval or dismissal from the same reviewer clears it, and an untrusted request never counts.
        for state in ("APPROVED", "DISMISSED"):
            self.assertFalse(changes_requested([*reviews, {"user": {"login": "flexiondotorg"}, "state": state}]))

    def test_command_on_the_wrong_item_type_returns_to_decide(self):
        back = ("to-decide", "decide", "Todo")
        self.assertEqual(decide(item(is_pr=False), issue(stage="merge")), back)
        self.assertEqual(decide(item(is_pr=True, head="a"), issue(stage="implement", head="a")), back)
        self.assertIsNone(decide(item(is_pr=True, head="a"), issue(stage="merge", head="a")))
        self.assertIsNone(decide(item(is_pr=False), issue(stage="implement")))


class ClosureTest(unittest.TestCase):
    def test_closed_item_leaves_its_stage(self):
        merged = item("closed", is_pr=True, merged=True)
        self.assertEqual(decide(merged, issue(stage="merge")), ("close", None, "Done"))
        completed = item("closed", state_reason="completed")
        self.assertEqual(decide(completed, issue(stage="waiting")), ("close", None, "Done"))
        not_planned = item("closed", state_reason="not_planned")
        self.assertEqual(decide(not_planned, issue(stage="decide")), ("close", None, "Canceled"))


class PlanTest(unittest.TestCase):
    def test_creates_only_the_two_oldest_and_closures_are_not_capped(self):
        def github(number, created_at, repo="quickemu"):
            return {"html_url": f"https://github.com/o/{repo}/issues/{number}", "created_at": created_at}

        def linear(state_type):
            return {"issue": {"state": {"type": state_type}}, "metadata": None}

        new = [github(1, "2026-12-03T00:00:00Z"), github(2, "2026-12-01T00:00:00Z"), github(3, "2026-12-02T00:00:00Z")]
        unlabelled = github(4, "2026-11-01T00:00:00Z", repo="nolabel")
        issues = {f"https://github.com/o/quickemu/issues/{n}": linear("backlog") for n in (10, 11, 12)}
        _, gone, creates, missing = plan([*new, unlabelled], issues, {"quickemu": "id"}, set())
        made = []
        # A failed create must not use up the cap, so the next oldest item is tried.
        create_oldest(creates, lambda item: made.append(item["html_url"][-1]) or item["html_url"][-1] != "2")
        self.assertEqual(made, ["2", "3", "1"])
        self.assertEqual(len(gone), 3)
        self.assertEqual(missing, {"nolabel"})


class LabelTest(unittest.TestCase):
    def test_missing_repository_label_is_created_with_the_label_key_and_the_item_is_tracked(self):
        calls = []

        def linear(token, query, variables, scheme="Bearer "):
            calls.append((token, scheme, variables["input"]))
            return {"issueLabelCreate": {"success": True, "issueLabel": {"id": "label"}}}

        cfg = {"repos": {}, "repo_group": "group"}
        github_item = {"html_url": "https://github.com/o/Nyala/issues/1", "created_at": "2026-12-01T00:00:00Z"}
        with (
            mock.patch("linear_companion.linear", linear),
            mock.patch("linear_companion.read_secret", return_value="key"),
            mock.patch("linear_companion.send"),
        ):
            add_labels([github_item], {}, cfg)
        # Only the label key creates the label, and it goes without the Bearer scheme.
        self.assertEqual(calls, [("key", "", {"name": "Nyala", "teamId": TEAM_ID, "parentId": "group"})])
        _, _, creates, missing = plan([github_item], {}, cfg["repos"], set())
        self.assertEqual((creates, missing), ([github_item], set()))


if __name__ == "__main__":
    unittest.main()
