# Run by checks.<system>.linear-companion.
# Guards the stage rules: an author's reply returns a waiting item to new, the companion
# never sets ready or decide, and a closed item leaves its stage. Also guards the create cap:
# a run creates only the two oldest untracked items and never caps closures.
import itertools
import sys
import unittest
from datetime import datetime, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from linear_companion import create_oldest, decide, plan  # noqa: E402

EARLIER = datetime(2026, 12, 1, tzinfo=timezone.utc)
LATER = datetime(2026, 12, 2, tzinfo=timezone.utc)


def item(state="open", is_pr=False, merged=False, state_reason=None, head=None, author_comment_at=None):
    return {
        "state": state,
        "merged": merged,
        "state_reason": state_reason,
        "is_pr": is_pr,
        "head": head,
        "author_comment_at": author_comment_at,
    }


def issue(stage: str | None = "new", state_type="backlog", head=None, waiting_at=None):
    return {"stage": stage, "state_type": state_type, "head": head, "waiting_at": waiting_at}


class StageTest(unittest.TestCase):
    def test_author_reply_returns_waiting_to_new_and_never_sets_ready_or_decide(self):
        self.assertEqual(
            decide(item(author_comment_at=LATER), issue(stage="waiting", waiting_at=EARLIER)),
            ("to-new", "new", None),
        )
        self.assertIsNone(decide(item(author_comment_at=EARLIER), issue(stage="waiting", waiting_at=LATER)))
        stages = (None, "new", "waiting", "ready", "decide")
        for stage, state, is_pr, reply, head in itertools.product(
            stages, ("open", "closed"), (False, True), (None, EARLIER, LATER), (None, "a", "b")
        ):
            for linear_issue in (None, issue(stage=stage, head="a", waiting_at=EARLIER)):
                result = decide(item(state, is_pr, head=head, author_comment_at=reply), linear_issue)
                if result is not None:
                    self.assertNotIn(result[1], ("ready", "decide"))


class ClosureTest(unittest.TestCase):
    def test_closed_item_leaves_its_stage(self):
        merged = item("closed", is_pr=True, merged=True)
        self.assertEqual(decide(merged, issue(stage="ready")), ("close", None, "Done"))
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
        create_oldest(creates, lambda item: made.append(item["html_url"][-1]) or True)
        self.assertEqual(made, ["2", "3"])
        self.assertEqual(len(gone), 3)
        self.assertEqual(missing, {"nolabel"})


if __name__ == "__main__":
    unittest.main()
