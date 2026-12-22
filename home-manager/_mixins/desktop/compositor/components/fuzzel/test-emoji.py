# The fuzzel-emoji build runs these tests through emoji.nix postCheck.
# The child environment is built from scratch and PATH holds only the fakes,
# so a direct run cannot reach the real fuzzel, wtype, or wl-copy.
import importlib.util
import json
import os
import shlex
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

HELPER, ENTRY, CONFIG, MASTER = map(Path, sys.argv[1:5])
sys.argv[1:] = []
BASH = shutil.which("bash")
assert BASH is not None
spec = importlib.util.spec_from_file_location("emoji", HELPER)
assert spec is not None and spec.loader is not None
emoji = importlib.util.module_from_spec(spec)
spec.loader.exec_module(emoji)

FAKE = r"""
import json
import os
from pathlib import Path
import sys

root = Path(os.environ["FAKE_ROOT"])
name = Path(sys.argv[0]).name

def log(event):
    with (root / "events").open("a", encoding="utf-8") as stream:
        stream.write(json.dumps(event) + "\n")

if name == "fuzzel":
    queue = json.loads((root / "queue").read_text())
    choice = queue.pop(0)
    (root / "queue").write_text(json.dumps(queue))
    log({"command": name, "input": sys.stdin.read()})
    sys.stdout.write(choice.get("output", ""))
    status = choice.get("status", 0)
    if status < 0:
        os.kill(os.getpid(), -status)
    sys.exit(status)
log({"command": name, "args": sys.argv[1:]})
"""

WAVE = {
    "id": "1F44B",
    "emoji": "👋",
    "displayName": "waving hand",
    "searchKeywords": ["hello"],
    "group": "People & Body",
    "subgroup": "hand-fingers-open",
    "emojiVersion": "0.6",
    "skinTones": {},
}


class PickerTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        binary = self.root / "bin"
        binary.mkdir()
        for name in ("fuzzel", "wtype", "wl-copy"):
            (binary / name).write_text(f"#!{sys.executable}\n" + FAKE)
        python = shlex.quote(sys.executable)
        (binary / "python3").write_text(f'#!{BASH}\nexec {python} "$@"\n')
        for command in binary.iterdir():
            command.chmod(0o755)
        self.master = self.root / "master.json"
        self.master.write_text(
            json.dumps({"schemaVersion": emoji.SCHEMA_VERSION, "emojis": [WAVE]})
        )
        self.env = {
            "PATH": str(binary),
            "HOME": str(self.root / "home"),
            "XDG_STATE_HOME": str(self.root / "state"),
            "XDG_CACHE_HOME": str(self.root / "cache"),
            "PYTHONUTF8": "1",
            "FAKE_ROOT": str(self.root),
            "FUZZEL_EMOJI_HELPER": str(HELPER.resolve()),
            "FUZZEL_EMOJI_MASTER": str(self.master),
            "FUZZEL_EMOJI_CONFIG": str(CONFIG.resolve()),
        }

    def run_picker(self, choices, expected_status=0):
        (self.root / "queue").write_text(json.dumps(choices))
        (self.root / "events").write_text("")
        result = subprocess.run(
            [BASH, "-euo", "pipefail", str(ENTRY)],
            env=self.env,
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(result.returncode, expected_status, result.stderr)
        self.assertEqual(json.loads((self.root / "queue").read_text()), [])
        events = (self.root / "events").read_text().splitlines()
        return [json.loads(line) for line in events]

    def outputs(self, events):
        return [e for e in events if e["command"] in ("wtype", "wl-copy")]

    def test_cancel_custom_exit_and_invalid_indexes(self):
        for output in ("", "9\n", "custom\n"):
            with self.subTest(output=output):
                events = self.run_picker([{"output": output}], expected_status=1)
                self.assertEqual(self.outputs(events), [])
        for status, expected in ((2, 0), (-15, 1)):
            with self.subTest(status=status):
                events = self.run_picker(
                    [{"output": "0\n", "status": status}], expected_status=expected
                )
                self.assertEqual(self.outputs(events), [])

    def test_real_master_projection_and_browser(self):
        data = json.loads(MASTER.read_text(encoding="utf-8"))
        with patch.dict(os.environ, {"XDG_CACHE_HOME": self.env["XDG_CACHE_HOME"]}):
            rows = emoji.projection(MASTER, "medium")
        self.assertEqual(len(rows), len(data["emojis"]))
        for row, entry in zip(rows, data["emojis"], strict=True):
            self.assertEqual(row[2], entry["skinTones"].get("medium", entry["emoji"]))
            self.assertEqual(row[0], f"{row[2]} {entry['displayName']}")
            self.assertEqual(row[5], entry["id"])
        self.env["FUZZEL_EMOJI_MASTER"] = str(MASTER)
        glyph = data["emojis"][0]["emoji"]
        events = self.run_picker([{"output": "3\n"}])
        self.assertEqual(
            self.outputs(events),
            [
                {"command": "wtype", "args": [glyph]},
                {"command": "wl-copy", "args": [glyph]},
            ],
        )

    def test_bad_master_never_opens_menu_or_outputs(self):
        self.master.write_text('{"schemaVersion": 99, "emojis": []}')
        self.run_picker([], expected_status=1)
        self.assertEqual((self.root / "events").read_text(), "")


if __name__ == "__main__":
    unittest.main()
