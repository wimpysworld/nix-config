# Run by checks.<system>.review-companion.
# Guards the inbox rules: clear what is finished, keep open review requests and trusted
# mentions, report only mentions from untrusted accounts, react to them on the right
# endpoint, and accept only Martin's invitations to his own repositories.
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
        def comment(login, body=f"Thanks @{VIEWER}", url="https://api.github.com/repos/o/r/issues/comments/9"):
            return {"html_url": "comment", "url": url, "user": {"login": login}, "body": body}

        self.assertEqual(
            untrusted_mention(thread(), comment("someone"), VIEWER),
            ("comment", "someone", "https://api.github.com/repos/o/r/issues/comments/9/reactions"),
        )
        # A pull request description takes the reaction through its issue.
        pr = comment("someone", url="https://api.github.com/repos/o/r/pulls/7")
        self.assertEqual(untrusted_mention(thread(), pr, VIEWER)[2], "https://api.github.com/repos/o/r/issues/7/reactions")
        self.assertIsNone(untrusted_mention(thread(), comment("flexiondotorg"), VIEWER))
        self.assertIsNone(untrusted_mention(thread(), comment("sith-zannah"), VIEWER))
        # A latest comment without the mention leaves the author of the mention unknown, so it stays.
        self.assertIsNone(untrusted_mention(thread(), comment("someone", "LGTM"), VIEWER))
        self.assertIsNone(untrusted_mention(thread(), None, VIEWER))
        self.assertIsNone(untrusted_mention(thread(reason="comment"), comment("someone"), VIEWER))

    def test_accepts_only_martins_invitations_to_his_own_repositories(self):
        def invitation(inviter, owner, expired=False):
            return {"inviter": {"login": inviter}, "repository": {"owner": {"login": owner}}, "expired": expired}

        self.assertTrue(accept_invitation(invitation("flexiondotorg", "Oval-Tutu")))
        self.assertFalse(accept_invitation(invitation("flexiondotorg", "someone-else")))
        self.assertFalse(accept_invitation(invitation("someone-else", "wimpysworld")))
        self.assertFalse(accept_invitation(invitation("flexiondotorg", "wimpysworld", expired=True)))


if __name__ == "__main__":
    unittest.main()
