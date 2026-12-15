# Run by checks.<system>.release-companion.
# Each case guards one failure mode of the release policy.
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from release_companion import release_step, security_version  # noqa: E402


class ReleaseTest(unittest.TestCase):
    def test_breaking_change_holds_instead_of_a_patch_release(self):
        self.assertEqual(security_version("v1.2.3", ["fix(deps): bump x"]), ("1.2.4", None))
        self.assertEqual(security_version("1.2.3", ["feat: add y", "fix: z"]), ("1.3.0", None))
        for message in ("feat!: drop z", "fix: z\n\nBREAKING CHANGE: z is gone"):
            version, reason = security_version("v1.2.3", ["fix: x", message])
            self.assertIsNone(version, message)
            self.assertIsNotNone(reason, message)

    def test_tag_waits_for_green_ci_and_the_version_bump(self):
        merged, closed, opened = {"open": False, "merged": True}, {"open": False, "merged": False}, {"open": True, "merged": False}
        self.assertEqual(release_step([], [], "PENDING", None)[0], "wait")
        self.assertEqual(release_step([], [], "SUCCESS", None)[0], "run-recipe")
        self.assertEqual(release_step([], [], "SUCCESS", True)[0], "open-bump")
        self.assertEqual(release_step([opened], [], "SUCCESS", None)[0], "wait")
        self.assertEqual(release_step([closed], [], "SUCCESS", True)[0], "hold")
        self.assertEqual(release_step([merged], [], "SUCCESS", True)[0], "hold")
        self.assertEqual(release_step([], ["release/1.3.0"], "SUCCESS", None)[0], "hold")
        self.assertEqual(release_step([merged], [], "SUCCESS", False)[0], "tag")
        self.assertEqual(release_step([], [], "SUCCESS", False)[0], "tag")


if __name__ == "__main__":
    unittest.main()
