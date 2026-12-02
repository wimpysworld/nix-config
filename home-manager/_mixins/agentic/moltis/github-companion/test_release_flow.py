# Run by checks.x86_64-linux.moltis-tools.
"""Unit tests for the security release operator override, version bump ordering, Done gate, and Nix hash pull request follow-up."""

from __future__ import annotations

import base64
import json
import subprocess
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import companion
import linear_sync
import release_flow

REPO = "wimpysworld/sidra"
TAG = "1.3.3"
HEAD = "a" * 40
BASE = "b" * 40
PUBLISHED = {"release_published": True, "any_in_progress": False, "any_failed": False}


def nix_hash_pr(
    number: int = 366, *, login: str = "github-actions[bot]", ref: str = f"ci/nix-hash-{TAG}", head_repo: str = REPO, state: str = "open"
) -> dict:
    return {
        "number": number,
        "state": state,
        "merged_at": None,
        "user": {"login": login},
        "head": {"ref": ref, "sha": HEAD, "repo": {"full_name": head_repo}},
        "base": {"sha": BASE, "repo": {"full_name": REPO}},
    }


class FakeGh:
    """Stand-in for the `gh-api-safe` and `gh-bot-merge` subprocess boundary."""

    def __init__(self, pulls: list[dict], merge_exit: int = 0, files: tuple[str, ...] = ("nix/package.nix",), commit_author: str = "github-actions[bot]", total_commits: int = 1):
        self.pulls = pulls
        self.merge_exit = merge_exit
        self.files = files
        self.commit_author = commit_author
        self.total_commits = total_commits
        self.merge_calls: list[list[str]] = []

    def __call__(self, cmd: list[str], **kwargs: object) -> subprocess.CompletedProcess:
        if cmd[0] == "gh-bot-merge":
            self.merge_calls.append(cmd[1:])
            code = 0 if "--dry-run" in cmd else self.merge_exit
            return subprocess.CompletedProcess(cmd, code, stdout="", stderr="" if code == 0 else "pending status checks")
        if cmd[1].startswith(f"repos/{REPO}/pulls?"):
            return subprocess.CompletedProcess(cmd, 0, stdout=json.dumps(self.pulls), stderr="")
        if cmd[1] == f"repos/{REPO}/compare/{BASE}...{HEAD}":
            compare = {
                "total_commits": self.total_commits,
                "commits": [{"author": {"login": self.commit_author}}],
                "files": [{"filename": f} for f in self.files],
            }
            return subprocess.CompletedProcess(cmd, 0, stdout=json.dumps(compare), stderr="")
        raise AssertionError(f"unexpected command: {cmd}")


def advance(fake: FakeGh) -> dict | None:
    return release_flow.advance_nix_hash_pr(companion.GhApiSafeClient(runner=fake), REPO, TAG)


class ReleaseFlowTests(unittest.TestCase):
    def test_done_waits_for_published_release_and_merged_nix_hash_pr(self) -> None:
        self.assertFalse(release_flow.release_done({**PUBLISHED, "release_published": False}, None))
        self.assertFalse(release_flow.release_done({**PUBLISHED, "any_in_progress": True}, None))

        held = FakeGh([nix_hash_pr()], merge_exit=1)
        self.assertFalse(release_flow.release_done(PUBLISHED, advance(held)))
        self.assertEqual(held.merge_calls[-1], ["--match-head-commit", HEAD, f"https://github.com/{REPO}/pull/366"])

        merged = FakeGh([nix_hash_pr()])
        self.assertTrue(release_flow.release_done(PUBLISHED, advance(merged)))
        self.assertTrue(release_flow.release_done(PUBLISHED, advance(FakeGh([]))))

    def test_merges_only_same_repo_github_actions_pr_on_exact_branch(self) -> None:
        for pr in (
            nix_hash_pr(login="sith-skrye"),
            nix_hash_pr(login="github-actions"),
            nix_hash_pr(ref="ci/nix-hash-1.3.2"),
            nix_hash_pr(ref=f"ci/nix-hash-{TAG}-evil"),
            nix_hash_pr(head_repo="attacker/sidra"),
        ):
            fake = FakeGh([pr])
            self.assertIsNone(advance(fake), pr)
            self.assertEqual(fake.merge_calls, [], pr)

    def test_holds_nix_hash_pr_that_changes_more_than_nix_hashes(self) -> None:
        # Catches a CI-free merge of non-Nix files or of commits pushed by another account.
        for fake in (
            FakeGh([nix_hash_pr()], files=("nix/package.nix", ".github/workflows/builder.yml")),
            FakeGh([nix_hash_pr()], commit_author="mallory"),
        ):
            pr = advance(fake)
            self.assertFalse(release_flow.release_done(PUBLISHED, pr))
            self.assertIn("hold", pr)
            self.assertEqual(fake.merge_calls, [])

    def test_holds_nix_hash_pr_with_truncated_compare(self) -> None:
        # Catches a CI-free merge of commits or files that a truncated compare response did not list.
        cases = {
            "more commits than listed": FakeGh([nix_hash_pr()], total_commits=2),
            "300 files": FakeGh([nix_hash_pr()], files=tuple(f"nix/package{i}.nix" for i in range(300))),
        }
        for name, fake in cases.items():
            with self.subTest(name):
                pr = advance(fake)
                self.assertIn("hold", pr)
                self.assertEqual(fake.merge_calls, [])

    def test_closed_unmerged_nix_hash_pr_holds_done(self) -> None:
        # Catches Done with stale Nix hashes after someone closes the pull request.
        fake = FakeGh([nix_hash_pr(state="closed")])
        pr = advance(fake)
        self.assertFalse(release_flow.release_done(PUBLISHED, pr))
        self.assertIn("hold", pr)
        self.assertEqual(fake.merge_calls, [])


def operator_comment(body: str, *, admin: bool = True) -> dict:
    return {"id": body, "body": body, "createdAt": "2026-12-02T10:00:00Z", "user": {"name": "Martin", "admin": admin}}


class FakeBumpGh:
    """Stand-in for `gh-api-safe`, `gh-bot-merge`, and `gh pr edit` around the version bump pull request."""

    def __init__(self, version: str, pulls: list[dict], merge_exit: int = 1):
        self.version = version
        self.pulls = pulls
        self.merge_exit = merge_exit
        self.merge_calls: list[list[str]] = []
        self.reviewers: list[str] = []

    def __call__(self, cmd: list[str], **kwargs: object) -> subprocess.CompletedProcess:
        if cmd[0] == "gh-bot-merge":
            self.merge_calls.append(cmd[1:])
            return subprocess.CompletedProcess(cmd, self.merge_exit, stdout="", stderr="")
        if cmd[:3] == ["gh", "pr", "edit"]:
            self.reviewers.append(cmd[-1])
            return subprocess.CompletedProcess(cmd, 0, stdout="", stderr="")
        if cmd[1] == f"repos/{REPO}/contents/package.json?ref={HEAD}":
            content = base64.b64encode(json.dumps({"version": self.version}).encode()).decode()
            return subprocess.CompletedProcess(cmd, 0, stdout=json.dumps({"content": content}), stderr="")
        if cmd[1].startswith(f"repos/{REPO}/pulls?"):
            return subprocess.CompletedProcess(cmd, 0, stdout=json.dumps(self.pulls), stderr="")
        if cmd[1].startswith(f"repos/{REPO}/pulls/") and "/reviews?" in cmd[1]:
            return subprocess.CompletedProcess(cmd, 0, stdout="[]", stderr="")
        raise AssertionError(f"unexpected command: {cmd}")



def bump_pr(login: str = "sith-zannah", ref: str = "release/1.3.4") -> dict:
    return {"number": 400, "user": {"login": login}, "head": {"ref": ref, "repo": {"full_name": REPO}}, "requested_reviewers": []}


def bump(fake: FakeBumpGh) -> str:
    gh = companion.GhApiSafeClient(runner=fake)
    return release_flow.ensure_version_bump_pr(gh, REPO, "1.3.4", HEAD, author="sith-zannah", reviewer="sith-skrye")["state"]


class ReleaseVersionTests(unittest.TestCase):
    def test_override_needs_verified_operator_and_next_patch_or_minor(self) -> None:
        def override(body: str, latest: str = "1.3.3", *, admin: bool = True) -> str | None:
            verified = linear_sync.extract_verified_operator_comments([operator_comment(body, admin=admin)])
            return release_flow.parse_release_version_override(verified, latest)

        self.assertEqual(override("release-version: 1.3.4"), "1.3.4")
        self.assertEqual(override("Ship it.\nrelease-version: 1.4.0"), "1.4.0")
        self.assertEqual(override("release-version: 1.4.0\r\nShip it."), "1.4.0")
        self.assertEqual(override("release-version: 1.3.4", "v1.3.3"), "v1.3.4")
        self.assertEqual(override("release-version: v1.4.0", "v1.3.3"), "v1.4.0")
        self.assertIsNone(override("release-version: 1.3.4", admin=False))
        self.assertIsNone(override("Ship it."))
        # Catches an invalid override that falls back to tagging the computed version.
        for body in ("release-version: 1.3.5", "release-version: 2.0.0", "release-version: v1.3.4", "release-version: 1.3.3"):
            with self.assertRaises(ValueError, msg=body):
                override(body)

    def test_tag_waits_for_merged_bump_pr(self) -> None:
        missing = FakeBumpGh("1.3.3", [bump_pr(login="mallory"), bump_pr(ref="release/1.3.5")])
        self.assertEqual(bump(missing), "missing")
        self.assertEqual(missing.merge_calls, [])

        held = FakeBumpGh("1.3.3", [bump_pr()])
        self.assertEqual(bump(held), "open")
        self.assertEqual(held.reviewers, ["sith-skrye"])

        self.assertEqual(bump(FakeBumpGh("1.3.3", [bump_pr()], merge_exit=0)), "merged")
        self.assertEqual(bump(FakeBumpGh("1.3.4", [])), "ready")


if __name__ == "__main__":
    unittest.main()
