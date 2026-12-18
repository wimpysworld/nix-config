# Run by checks.<system>.merge-companion.
# Each case guards one failure mode of the merge gate in decide(), and
# MergeTest guards the branch deletion after a merge.
# GatherTest guards reading every page of checks on the head.
# ModelTest guards the local model route, infer() in common.py.
import http.server
import json
import os
import socket
import sys
import threading
import time
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))

from common import health_transition, infer  # noqa: E402
from merge_companion import decide, gather, merge  # noqa: E402

HEAD = "a" * 40

VIEWER = "sith-skrye"


def pr(rollup):
    return {
        "owner": "wimpysworld",
        "repo": "tailor",
        "number": 1,
        "url": "https://github.com/wimpysworld/tailor/pull/1",
        "title": "Bump x",
        "state": "OPEN",
        "isArchived": False,
        "isDraft": False,
        "isCrossRepository": False,
        "headRepositoryOwner": "wimpysworld",
        "author": "app/dependabot",
        "mergeable": "MERGEABLE",
        "mergeStateStatus": "CLEAN",
        "reviewDecision": None,
        "unresolvedThreads": 0,
        "threadsTruncated": False,
        "headRefName": "dependabot/github_actions/x-1",
        "headRefOid": HEAD,
        "commitOid": HEAD,
        "labels": ["dependencies"],
        "changedFiles": 1,
        "files": [".github/workflows/ci.yml"],
        "latestReviews": [],
        "statusCheckRollup": rollup,
        "rollupTruncated": False,
        "rebaseRequested": False,
        "extraCommits": 0,
        "foreignAuthor": "",
        "bumpMatches": None,
        "mergeHead": None,
    }


def check(name, conclusion, workflow="CI"):
    return {
        "__typename": "CheckRun",
        "name": name,
        "status": "COMPLETED",
        "conclusion": conclusion,
        "checkSuite": {"workflowRun": {"workflow": {"name": workflow}}},
    }


def run(status="completed", conclusion="success", attempt=1):
    return {
        "id": 7,
        "event": "pull_request",
        "head_sha": HEAD,
        "status": status,
        "conclusion": conclusion,
        "run_attempt": attempt,
    }


class DecideTest(unittest.TestCase):
    def test_green_checks_ask_for_approval_then_merge_only_on_an_approved_head(self):
        green = pr([check("build", "SUCCESS")])
        self.assertEqual(decide(green, [run()], [], VIEWER), ("approve", None))
        # The author's own approval, or one for an older commit, does not count.
        for login, commit in (("app/dependabot", HEAD), ("sith-zannah", "b" * 40)):
            green["latestReviews"] = [{"author": login, "state": "APPROVED", "commit": commit}]
            self.assertEqual(decide(green, [run()], [], VIEWER)[0], "approve", login)
        green["latestReviews"] = [{"author": "sith-zannah", "state": "APPROVED", "commit": HEAD}]
        self.assertEqual(decide(green, [run()], [], VIEWER), ("merge", None))

    def test_held_or_running_pull_request_run_waits(self):
        for status, conclusion in (("action_required", "action_required"), ("in_progress", None)):
            action, _ = decide(pr([check("build", "SUCCESS")]), [run(status, conclusion)], [], VIEWER)
            self.assertEqual(action, "wait", status)

    def test_red_check_reruns_only_on_first_attempt(self):
        red = pr([check("build", "FAILURE")])
        self.assertEqual(decide(red, [run(conclusion="failure", attempt=1)], [], VIEWER)[0], "rerun")
        self.assertNotEqual(decide(red, [run(conclusion="failure", attempt=2)], [], VIEWER)[0], "rerun")

    def test_red_check_that_also_fails_on_base_passes_the_gate(self):
        red = pr([check("build", "FAILURE")])
        base = [check("build", "FAILURE")]
        action, _ = decide(red, [run(conclusion="failure", attempt=2)], base, VIEWER)
        self.assertEqual(action, "approve")

    def test_red_check_that_passes_or_is_absent_on_base_skips(self):
        red = pr([check("build", "FAILURE")])
        for base in ([check("build", "SUCCESS")], [check("build", "FAILURE", workflow="Nightly")], []):
            action, _ = decide(red, [run(conclusion="failure", attempt=2)], base, VIEWER)
            self.assertEqual(action, "skip-notice")

    def test_open_review_feedback_blocks_a_green_merge(self):
        for field, value in (("unresolvedThreads", 1), ("threadsTruncated", True), ("reviewDecision", "CHANGES_REQUESTED")):
            green = pr([check("build", "SUCCESS")])
            green[field] = value
            action, _ = decide(green, [run()], [], VIEWER)
            self.assertEqual(action, "skip-notice", field)

    def test_behind_branch_updates_when_dependabot_cannot_rebase(self):
        behind = pr([check("build", "SUCCESS")])
        behind["mergeStateStatus"] = "BEHIND"
        self.assertEqual(decide(behind, [run()], [], VIEWER)[0], "rebase")
        behind["rebaseRequested"] = True
        self.assertEqual(decide(behind, [run()], [], VIEWER)[0], "update-branch")
        behind.update(author="app/github-actions", headRefName="update_flake_lock_action", rebaseRequested=False)
        self.assertEqual(decide(behind, [run()], [], VIEWER)[0], "update-branch")

    def test_dependabot_request_never_repeats_or_discards_a_foreign_commit(self):
        rows = (
            ({"mergeStateStatus": "BEHIND"}, "rebase"),
            ({"mergeStateStatus": "BEHIND", "rebaseRequested": True}, "update-branch"),
            ({"mergeStateStatus": "BEHIND", "extraCommits": 1}, "update-branch"),
            ({"mergeable": "CONFLICTING"}, "rebase"),
            ({"mergeable": "CONFLICTING", "extraCommits": 1}, "recreate"),
            ({"mergeable": "CONFLICTING", "extraCommits": 2, "foreignAuthor": "someone"}, "hold"),
            ({"mergeable": "CONFLICTING", "extraCommits": 1, "rebaseRequested": True}, "hold"),
        )
        for changes, action in rows:
            dependabot = pr([check("build", "SUCCESS")])
            dependabot.update(changes)
            self.assertEqual(decide(dependabot, [run()], [], VIEWER)[0], action, changes)


    def test_release_class_merges_only_a_regenerated_bump(self):
        def bump(**changes):
            release = pr([check("build", "SUCCESS")])
            release.update(author="sith-zannah", headRefName="release/1.2.4", labels=[], files=["package.json"])
            release.update(changes)
            return decide(release, [run()], [], VIEWER)[0]

        self.assertEqual(bump(), "verify-bump")
        self.assertEqual(bump(bumpMatches=False), "skip-notice")
        self.assertEqual(bump(bumpMatches=True), "approve")
        self.assertEqual(bump(author="someone-else", bumpMatches=True), "hold")
        # Any other branch from a companion account takes the author route and waits for a review.
        self.assertEqual(bump(headRefName="release/next", bumpMatches=True), "wait")


    def test_author_class_merges_only_after_a_review_of_the_head(self):
        def mine(**changes):
            own = pr([check("build", "SUCCESS")])
            own.update(author="flexiondotorg", headRefName="feat/x", labels=[])
            own["latestReviews"] = [{"author": "cubic-dev-ai", "state": "COMMENTED", "commit": HEAD}]
            own.update(changes)
            return decide(own, [run()], [check("build", "FAILURE")], VIEWER)

        self.assertEqual(mine(), ("approve", None))
        # Cubic's approval is its review, not the companion approval, so a companion still approves.
        self.assertEqual(mine(latestReviews=[{"author": "cubic-dev-ai", "state": "APPROVED", "commit": HEAD}]), ("approve", None))
        self.assertEqual(mine(latestReviews=[{"author": "cubic-dev-ai", "state": "COMMENTED", "commit": "b" * 40}])[0], "wait")
        failing = mine(statusCheckRollup=[check("build", "FAILURE")])
        self.assertEqual(failing[0], "skip-notice")
        self.assertEqual(mine(author=VIEWER)[0], "wait")
        approved = [{"author": "cubic-dev-ai", "state": "COMMENTED", "commit": HEAD}, {"author": "sith-zannah", "state": "APPROVED", "commit": HEAD}]
        self.assertEqual(mine(author=VIEWER, latestReviews=approved)[0], "merge")
        self.assertEqual(mine(author="someone-else")[0], "hold")

    def community(self, **changes):
        fork = pr([check("build", "SUCCESS")])
        fork.update(
            author="contributor",
            isCrossRepository=True,
            headRepositoryOwner="contributor",
            headRefName="main",
            labels=[],
            mergeHead=HEAD,
        )
        fork.update(changes)
        return decide(fork, [run()], [check("build", "FAILURE")], VIEWER)

    def test_community_pull_request_merges_only_at_the_ready_head(self):
        approved = [{"author": "sith-zannah", "state": "APPROVED", "commit": HEAD}]
        self.assertEqual(self.community(), ("approve", None))
        self.assertEqual(self.community(latestReviews=approved), ("merge", None))
        # Approvals never stand in for Martin's `merge`, and a later commit needs a new assessment.
        for head in (None, "b" * 40):
            with self.subTest(head=head):
                self.assertEqual(self.community(mergeHead=head, latestReviews=approved)[0], "hold")
        # A check that also fails on the base still blocks a community pull request.
        self.assertEqual(self.community(statusCheckRollup=[check("build", "FAILURE")])[0], "skip-notice")

    def test_community_branch_is_never_updated(self):
        for field, value in (("mergeStateStatus", "BEHIND"), ("mergeable", "CONFLICTING")):
            with self.subTest(field=field):
                self.assertEqual(self.community(**{field: value})[0], "skip-notice")


class GatherTest(unittest.TestCase):
    def test_checks_past_the_first_page_are_judged(self):
        first = pr([check(f"os-{i}", "SUCCESS") for i in range(100)])
        first.update(rollupTruncated=True, rollupCursor="c1", baseOid="")
        contexts = {"pageInfo": {"hasNextPage": False, "endCursor": "c2"}, "nodes": [check("os-100", "FAILURE")]}
        gh = mock.Mock()
        gh.graphql.return_value = {"repository": {"object": {"statusCheckRollup": {"contexts": contexts}}}}
        gh.pages.return_value = []
        with mock.patch("merge_companion.fetch_pr", return_value=first):
            got, runs, base = gather(gh, VIEWER, "wimpysworld", "tailor", 1, {})
        self.assertEqual(gh.graphql.call_args.args[1]["after"], "c1")
        self.assertEqual(decide(got, runs, base, VIEWER)[0], "skip-notice")


class MergeTest(unittest.TestCase):
    def test_fork_merge_never_deletes_a_base_branch(self):
        # A fork's head branch named main shares its name with the base branch.
        calls = []

        class Hub:
            def request(self, method, path, body=None, accept=()):
                calls.append(method)
                return 200, None

        fork = pr([])
        fork.update(isCrossRepository=True, headRefName="main", deleteBranchOnMerge=False)
        with mock.patch("merge_companion.send"):
            self.assertEqual(merge(Hub(), fork, None), "merged")
        self.assertEqual(calls, ["PUT"])


class HealthTest(unittest.TestCase):
    def test_failure_streak_alerts_once_and_recovers_once(self):
        error = RuntimeError("boom")
        first, failing = health_transition(False, error, "companion", "host")
        self.assertIsNotNone(first)
        second, failing = health_transition(failing, error, "companion", "host")
        self.assertIsNone(second)
        recovered, failing = health_transition(failing, None, "companion", "host")
        self.assertIsNotNone(recovered)
        self.assertEqual(health_transition(failing, None, "companion", "host"), (None, False))


class ModelTest(unittest.TestCase):
    def serve(self, *parts, pause=0.0):
        """Return the address of a loopback server that streams `parts` as content events, `pause` seconds apart."""

        class Handler(http.server.BaseHTTPRequestHandler):
            def do_POST(self):
                self.rfile.read(int(self.headers["Content-Length"]))
                self.send_response(200)
                self.send_header("Content-Type", "text/event-stream")
                self.end_headers()
                for index, part in enumerate(parts):
                    if index:
                        time.sleep(pause)
                    event = json.dumps({"choices": [{"delta": {"content": part}}]})
                    self.wfile.write(f"data: {event}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")

            def log_message(self, *args):
                pass

        server = http.server.HTTPServer(("127.0.0.1", 0), Handler)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        return f"127.0.0.1:{server.server_port}"

    def infer(self, endpoints):
        env = {"COMPANION_MODEL_ENDPOINTS": ",".join(endpoints), "COMPANION_MODEL_PREAMBLE_FILE": os.devnull}
        with mock.patch.dict(os.environ, env):
            return infer("Answer.", "Hello", {"type": "object"})

    def test_refused_primary_falls_through_to_secondary(self):
        with socket.socket() as closed:
            closed.bind(("127.0.0.1", 0))
            refused = f"127.0.0.1:{closed.getsockname()[1]}"
        self.assertEqual(self.infer([refused, self.serve('{"ok": true}')]), {"ok": True})

    def test_invalid_output_returns_none(self):
        self.assertIsNone(self.infer([self.serve("not json")]))

    def test_paused_stream_outlasts_idle_timeout(self):
        # Each gap outlasts the first-event timeout, and the whole stream outlasts the idle timeout.
        endpoint = self.serve('{"ok"', ": ", "true}", pause=0.3)
        with mock.patch("common.FIRST_EVENT_TIMEOUT", 0.2), mock.patch("common.IDLE_TIMEOUT", 0.5):
            self.assertEqual(self.infer([endpoint]), {"ok": True})


if __name__ == "__main__":
    unittest.main()
