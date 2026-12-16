# Run by checks.<system>.review-companion.
# Guards the inbox rules: clear what is finished, keep open review requests and trusted
# mentions, report only mentions from untrusted accounts, and accept only Martin's
# invitations to his own repositories.
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from review_companion import accept_invitation, inbox_done, untrusted_mention  # noqa: E402

VIEWER = "sith-skrye"


def thread(kind="PullRequest", reason="mention"):
    return {"id": "1", "reason": reason, "subject": {"type": kind}}


class InboxTest(unittest.TestCase):
    def test_clears_finished_threads_and_keeps_open_requests(self):
        open_pr = {"state": "open", "requested_reviewers": [{"login": VIEWER}]}
        self.assertIsNone(inbox_done(thread(), open_pr, VIEWER))
        self.assertIsNone(inbox_done(thread(reason="review_requested"), open_pr, VIEWER))
        self.assertIsNone(inbox_done(thread(reason="assign"), open_pr, VIEWER))
        self.assertIsNotNone(inbox_done(thread(reason="author"), open_pr, VIEWER))
        team_pr = {"state": "open", "requested_teams": [{"slug": "reviewers"}]}
        self.assertIsNone(inbox_done(thread(reason="review_requested"), team_pr, VIEWER))
        self.assertIsNotNone(inbox_done(thread(reason="review_requested"), {"state": "open"}, VIEWER))
        self.assertIsNotNone(inbox_done(thread(), {"state": "closed"}, VIEWER))
        self.assertIsNotNone(inbox_done(thread(), None, VIEWER))
        self.assertIsNotNone(inbox_done(thread(kind="CheckSuite"), None, VIEWER))

    def test_reports_only_mentions_from_untrusted_accounts(self):
        pr = {"html_url": "pr", "user": {"login": "contributor"}}

        def comment(login, body=f"Thanks @{VIEWER}"):
            return {"html_url": "comment", "user": {"login": login}, "body": body}

        self.assertEqual(untrusted_mention(thread(), pr, comment("someone"), VIEWER), ("comment", "someone"))
        self.assertIsNone(untrusted_mention(thread(), pr, comment("flexiondotorg"), VIEWER))
        self.assertIsNone(untrusted_mention(thread(), pr, comment("sith-zannah"), VIEWER))
        # A latest comment without the mention points back to the subject and its author.
        self.assertEqual(untrusted_mention(thread(), pr, comment("flexiondotorg", "LGTM"), VIEWER), ("pr", "contributor"))
        self.assertIsNone(untrusted_mention(thread(reason="comment"), pr, comment("someone"), VIEWER))

    def test_accepts_only_martins_invitations_to_his_own_repositories(self):
        def invitation(inviter, owner, expired=False):
            return {"inviter": {"login": inviter}, "repository": {"owner": {"login": owner}}, "expired": expired}

        self.assertTrue(accept_invitation(invitation("flexiondotorg", "Oval-Tutu")))
        self.assertFalse(accept_invitation(invitation("flexiondotorg", "someone-else")))
        self.assertFalse(accept_invitation(invitation("someone-else", "wimpysworld")))
        self.assertFalse(accept_invitation(invitation("flexiondotorg", "wimpysworld", expired=True)))


if __name__ == "__main__":
    unittest.main()
