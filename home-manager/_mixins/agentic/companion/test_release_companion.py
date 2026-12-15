# Run by checks.<system>.release-companion.
# Each case guards one failure mode of the release policy.
import json
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from release_companion import bump_manifest, operator_version, release_step  # noqa: E402


class ReleaseTest(unittest.TestCase):
    def test_only_a_next_version_is_accepted(self):
        def version(line):
            return operator_version(["please", f"release-version: {line}"], "v1.2.3")

        self.assertEqual(version("1.2.4"), "v1.2.4")
        self.assertEqual(version("v1.3.0"), "v1.3.0")
        self.assertEqual(version("2.0.0"), "v2.0.0")
        self.assertIsNone(operator_version(["no version here"], "v1.2.3"))
        for bad in ("1.2.3", "1.2.2", "1.2", "1.2.5", "1.2.4-rc1", "vv1.2.4"):
            with self.assertRaises(ValueError, msg=bad):
                version(bad)

    def test_tag_waits_for_the_version_bump(self):
        self.assertEqual(release_step("1.2.4", "1.2.3", [], [], "SUCCESS")[0], "open-bump")
        self.assertEqual(release_step("1.2.4", "1.2.3", [{"open": True, "merged": False}], [], "SUCCESS")[0], "wait")
        self.assertEqual(release_step("1.2.4", "1.2.3", [{"open": False, "merged": False}], [], "SUCCESS")[0], "hold")
        self.assertEqual(release_step("1.2.4", "1.3.0", [], [], "SUCCESS")[0], "hold")
        self.assertEqual(release_step("1.2.4", "1.2.3", [], ["release/1.3.0"], "SUCCESS")[0], "hold")
        self.assertEqual(release_step("1.2.4", "1.2.4", [], [], "PENDING")[0], "wait")
        self.assertEqual(release_step("1.2.4", "1.2.4", [], [], "SUCCESS")[0], "tag")
        self.assertEqual(release_step("1.2.4", None, [], [], "SUCCESS")[0], "tag")

    def test_bump_changes_only_the_package_version(self):
        lock = json.dumps(
            {
                "name": "app",
                "version": "1.2.3",
                "lockfileVersion": 3,
                "packages": {"": {"name": "app", "version": "1.2.3"}, "node_modules/x": {"version": "1.2.3"}},
            },
            indent=2,
        )
        bumped = json.loads(bump_manifest(lock, "1.2.4", lock=True))
        self.assertEqual(bumped["version"], "1.2.4")
        self.assertEqual(bumped["packages"][""]["version"], "1.2.4")
        self.assertEqual(bumped["packages"]["node_modules/x"]["version"], "1.2.3")


if __name__ == "__main__":
    unittest.main()
