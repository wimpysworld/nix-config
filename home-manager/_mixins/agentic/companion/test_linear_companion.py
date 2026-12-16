# Run by checks.<system>.linear-companion.
# Guards the stage rules: an author's reply returns a waiting item to new, the companion
# never sets ready or decide, and a closed item leaves its stage.
import itertools
import sys
import unittest
from datetime import datetime, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from linear_companion import decide  # noqa: E402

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


if __name__ == "__main__":
    unittest.main()
