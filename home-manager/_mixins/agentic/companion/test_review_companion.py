# Run by checks.<system>.review-companion.
# Guards the inbox rule: clear what is finished, and never clear an open mention or review request.
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from review_companion import inbox_done  # noqa: E402

VIEWER = "sith-skrye"


def thread(kind="PullRequest", reason="mention"):
    return {"id": "1", "reason": reason, "subject": {"type": kind}}


class InboxTest(unittest.TestCase):
    def test_clears_finished_threads_and_keeps_open_requests(self):
        open_pr = {"state": "open", "requested_reviewers": [{"login": VIEWER}]}
        self.assertIsNone(inbox_done(thread(), open_pr, VIEWER))
        self.assertIsNone(inbox_done(thread(reason="review_requested"), open_pr, VIEWER))
        team_pr = {"state": "open", "requested_teams": [{"slug": "reviewers"}]}
        self.assertIsNone(inbox_done(thread(reason="review_requested"), team_pr, VIEWER))
        self.assertIsNotNone(inbox_done(thread(reason="review_requested"), {"state": "open"}, VIEWER))
        self.assertIsNotNone(inbox_done(thread(), {"state": "closed"}, VIEWER))
        self.assertIsNotNone(inbox_done(thread(), None, VIEWER))
        self.assertIsNotNone(inbox_done(thread(kind="CheckSuite"), None, VIEWER))


if __name__ == "__main__":
    unittest.main()
