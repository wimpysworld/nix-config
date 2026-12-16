# Run by checks.<system>.tombstone-companion.
# Guards the rules that close a contributor's issue or pull request in public: an issue closes only
# when its author has gone quiet for the full period after a visible ask, a pull request closes only
# after a final notice that nothing followed, nothing closes while Martin acts next or after he
# accepts it, and a draft closes only after its own longer period.
import sys
import unittest
from datetime import UTC, datetime, timedelta
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from tombstone_companion import NOTICE, verdict

NOW = datetime(2026, 6, 1, tzinfo=UTC)
AUTHOR = "contributor"


def at(days):
    return NOW - timedelta(days=days)


def comment(login, days):
    return {"event": "commented", "actor": {"login": login}, "created_at": at(days).strftime("%Y-%m-%dT%H:%M:%SZ")}


def notice(days):
    return {**comment("sith-zannah", days), "body": f"@{AUTHOR}, final notice.\n\n{NOTICE}"}


def push(days):
    return {"event": "committed", "committer": {"date": at(days).strftime("%Y-%m-%dT%H:%M:%SZ")}}


class Tombstone(unittest.TestCase):
    def test_waiting_issue_closes_only_after_a_quiet_ask(self):
        issue = {
            "is_pr": False,
            "draft": False,
            "stage": "waiting",
            "waiting_at": at(40),
            "created": at(90),
            "timeline": [comment(AUTHOR, 50), comment("flexiondotorg", 40)],
            "author": AUTHOR,
            "blocked": [],
            "now": NOW,
        }
        closed = verdict(**issue)
        self.assertEqual(closed[0], "close")
        self.assertIn("open a new issue", closed[1])
        stays_open = [
            {"timeline": [comment("flexiondotorg", 40), comment(AUTHOR, 35)]},
            {"timeline": [comment(AUTHOR, 50), comment("flexiondotorg", 29)]},
            {"waiting_at": at(29)},
            {"waiting_at": None},
            {"stage": "decide"},
            {"stage": "merge"},
            {"timeline": [comment(AUTHOR, 50), comment("drive-by", 40)]},
        ]
        for change in stays_open:
            with self.subTest(change=change):
                self.assertIsNone(verdict(**{**issue, **change}))

    def test_pull_request_closes_only_after_an_unanswered_notice(self):
        pr = {
            "is_pr": True,
            "draft": False,
            "stage": "waiting",
            "waiting_at": at(20),
            "created": at(90),
            "timeline": [push(60)],
            "author": AUTHOR,
            "blocked": ["resolve the merge conflicts"],
            "now": NOW,
        }
        warned = verdict(**pr)
        self.assertEqual(warned[0], "notice")
        self.assertIn("resolve the merge conflicts", warned[1])
        self.assertIn(NOTICE, warned[1])
        closed = verdict(**{**pr, "timeline": [push(60), notice(15)]})
        self.assertEqual(closed[0], "close")
        silent = [
            {"waiting_at": at(10)},
            {"blocked": []},
            {"stage": "decide"},
            {"timeline": [push(60), notice(10)]},
        ]
        for change in silent:
            with self.subTest(change=change):
                self.assertIsNone(verdict(**{**pr, **change}))
        # A notice followed by author activity, or from before `waiting`, leads to a fresh notice.
        renotice = [
            {"timeline": [push(60), notice(20), comment(AUTHOR, 15)]},
            {"timeline": [push(60), notice(30)]},
        ]
        for change in renotice:
            with self.subTest(change=change):
                self.assertEqual(verdict(**{**pr, **change})[0], "notice")

    def test_draft_closes_after_its_own_period(self):
        draft = {
            "is_pr": True,
            "draft": True,
            "stage": "decide",
            "waiting_at": None,
            "created": at(90),
            "timeline": [push(61)],
            "author": AUTHOR,
            "blocked": [],
            "now": NOW,
        }
        self.assertEqual(verdict(**draft)[0], "close")
        for change in ({"timeline": [push(59)]}, {"timeline": [push(70), comment(AUTHOR, 10)]}, {"stage": "merge"}, {"created": at(59), "timeline": []}):
            with self.subTest(change=change):
                self.assertIsNone(verdict(**{**draft, **change}))


if __name__ == "__main__":
    unittest.main()
