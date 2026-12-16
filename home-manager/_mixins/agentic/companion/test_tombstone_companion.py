# Run by checks.<system>.tombstone-companion.
# Guards the rules that close a contributor's issue or pull request in public: an item closes only
# when its author has gone quiet for the full period after a visible ask, never while Martin acts
# next or after he accepts it, and a draft closes only after its own longer period.
import sys
import unittest
from datetime import UTC, datetime, timedelta
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from tombstone_companion import verdict

NOW = datetime(2026, 6, 1, tzinfo=UTC)
AUTHOR = "contributor"


def at(days):
    return NOW - timedelta(days=days)


def comment(login, days):
    return {"event": "commented", "actor": {"login": login}, "created_at": at(days).strftime("%Y-%m-%dT%H:%M:%SZ")}


def push(days):
    return {"event": "committed", "committer": {"date": at(days).strftime("%Y-%m-%dT%H:%M:%SZ")}}


class Tombstone(unittest.TestCase):
    def test_waiting_item_closes_only_after_a_quiet_ask(self):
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
        self.assertIsNotNone(closed)
        self.assertIn("open a new issue", closed[0])
        stays_open = [
            {"timeline": [comment("flexiondotorg", 40), comment(AUTHOR, 35)]},
            {"timeline": [comment(AUTHOR, 50), comment("flexiondotorg", 29)]},
            {"waiting_at": at(29)},
            {"waiting_at": None},
            {"stage": "decide"},
            {"stage": "ready"},
            {"timeline": [comment(AUTHOR, 50), comment("drive-by", 40)]},
            {"is_pr": True, "timeline": [push(40)], "blocked": []},
        ]
        for change in stays_open:
            with self.subTest(change=change):
                self.assertIsNone(verdict(**{**issue, **change}))
        blocked = verdict(**{**issue, "is_pr": True, "timeline": [push(45)], "blocked": ["resolve the merge conflicts"]})
        self.assertIsNotNone(blocked)
        self.assertIn("resolve the merge conflicts", blocked[0])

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
        self.assertIsNotNone(verdict(**draft))
        for change in ({"timeline": [push(59)]}, {"timeline": [push(70), comment(AUTHOR, 10)]}, {"stage": "ready"}, {"created": at(59), "timeline": []}):
            with self.subTest(change=change):
                self.assertIsNone(verdict(**{**draft, **change}))


if __name__ == "__main__":
    unittest.main()
