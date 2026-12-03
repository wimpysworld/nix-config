#!/usr/bin/env python3
"""Offline launcher contracts. Gate: just test-codex-launchers."""

import json
import os
import re
import shlex
import subprocess
import sys
import tempfile
import textwrap
import unittest
from pathlib import Path

MODULE = Path(__file__).with_name("default.nix")
DEFAULT_ARGS = ["-c", 'service_tier="default"']
# The REA MCP block is optional Nix text. The fixtures model a host without REA.
REA_BLOCK = re.compile(r"\$\{lib\.optionalString reaMcpEnabled ''\n.*?\n\s*''\}", re.S)


def launcher_shell(home):
    """Extract the real shell body and replace only its Nix path interpolations."""
    source = MODULE.read_text()
    package = source.split("  codexLauncherPackage = pkgs.writeShellApplication {", 1)[
        1
    ]
    shell = package.split("    text = ''\n", 1)[1].split("\n    '';", 1)[0]
    shell = REA_BLOCK.sub("", shell)
    paths = {
        "lib.escapeShellArg codexDir": shlex.quote(str(home / ".codex")),
        "codexStableBin": str(home / ".local/share/codex/bin/codex"),
        "codexLegacyStableBin": str(home / ".codex/bin/codex"),
        "codexXdgStableBin": str(home / ".config/codex/bin/codex"),
    }
    for name, value in paths.items():
        shell = shell.replace("${" + name + "}", value)
    if "${" in shell.replace("''${", ""):
        raise AssertionError("Unresolved Nix interpolation in launcher fixture")
    return "set -euo pipefail\n" + textwrap.dedent(shell.replace("''${", "${"))


class ServiceTierTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="codex-tier-")
        self.addCleanup(self.temporary.cleanup)
        self.home = Path(self.temporary.name) / "home with spaces"
        self.config = self.home / ".codex/config.toml"
        self.config.parent.mkdir(parents=True)
        self.config.write_text('service_tier = "fast"\n')
        self.binary = self.home / ".local/share/codex/bin/codex"
        self.binary.parent.mkdir(parents=True)
        self.binary.write_text(
            f"#!{sys.executable}\n"
            "import json, os, pathlib, sys\n"
            "config = pathlib.Path(os.environ['CODEX_HOME']) / 'config.toml'\n"
            "print(json.dumps({'args': sys.argv[1:], 'config': config.read_text()}))\n"
        )
        self.binary.chmod(0o755)
        self.launcher = self.home / "launcher.sh"
        self.launcher.write_text(launcher_shell(self.home))

    def launch(self, args, bypass=False):
        result = subprocess.run(
            ["bash", str(self.launcher), *args],
            env={
                "PATH": os.defpath,
                "HOME": str(self.home),
                "CODEX_HOME": str(self.home / "unused"),
                "AGENT_CODEX_BYPASS": "1" if bypass else "0",
            },
            cwd=self.home,
            capture_output=True,
            text=True,
            check=True,
            timeout=5,
        )
        captured = json.loads(result.stdout)
        self.assertEqual(captured["config"], 'service_tier = "fast"\n')
        self.assertEqual(self.config.read_text(), captured["config"])
        return captured["args"]

    def test_declarative_default(self):
        settings = MODULE.read_text().split("  codexSettings = {", 1)[1]
        self.assertIn('    service_tier = "default";', settings)

    def test_automatic_resume_for_bare_prompt_and_flags(self):
        for args in ([], [""], ["a prompt with spaces"], ["--model", "example"]):
            with self.subTest(args=args):
                self.assertEqual(
                    self.launch(args), DEFAULT_ARGS + ["resume", "--last"] + args
                )

    def test_fresh_prefix_preserves_arguments_and_fence_bypass(self):
        for args in (
            [],
            [""],
            ["a prompt with spaces"],
            ["--model", "example", ""],
            ["--", "--fresh-session"],
            ["resume", "session-id", "a prompt"],
            ["resume", "--last"],
            ["fork", "session-id"],
            ["fork", "--last"],
            ["exec", "a request"],
            ["--help"],
            ["--version"],
        ):
            for bypass in (False, True):
                with self.subTest(args=args, bypass=bypass):
                    expected = (
                        DEFAULT_ARGS
                        + (
                            [
                                "--dangerously-bypass-approvals-and-sandbox",
                                "-c",
                                f'projects={{"{self.home.resolve()}"={{trust_level="trusted"}}}}',
                            ]
                            if bypass
                            else []
                        )
                        + args
                    )
                    self.assertEqual(
                        self.launch(["--fresh-session", *args], bypass=bypass), expected
                    )

    def test_fenced_entry_forwards_fresh_mode_through_both_paths(self):
        package = MODULE.read_text().split(
            "  codexFencedPackage = pkgs.writeShellApplication {", 1
        )[1]
        shell = package.split("    text = ''\n", 1)[1].split("\n    '';", 1)[0]
        shell = REA_BLOCK.sub("", shell)
        for helper in (
            "fenceAgentShare.captureShell",
            "fenceMemoryCap.captureShell",
            "fenceWaylandBridge.setupShell",
            "fenceAgentShare.setupShell",
            "fenceGit.setupShell",
            "fenceChromium.setupShell",
            "fenceLogging.setupShell",
        ):
            shell = shell.replace("${" + helper + "}", ":")
        shell = shell.replace("${fenceMemoryCap.setupShell}", "fence_launch=()")
        shell = shell.replace(
            '${lib.getExe\' codexLauncherPackage "codex"}',
            "bash " + shlex.quote(str(self.launcher)),
        )
        if "${" in shell.replace("''${", ""):
            self.fail("Unresolved Nix interpolation in fenced fixture")
        fixture = self.home / "fenced.sh"
        empty_cwd = self.home / ".local/state/fence/empty-cwd"
        empty_cwd.mkdir(parents=True)
        fixture.write_text(
            "set -euo pipefail\n"
            "fence_args=(--fixture)\n"
            "fence_env=(FENCE_SANDBOX=1)\n"
            f"fence_empty_cwd={shlex.quote(str(empty_cwd))}\n"
            "fence_direnv=(env)\n"
            "fence() {\n"
            "  [[ ${AGENT_CODEX_BYPASS:-0} == 0 && $HERDR_AGENT == codex ]]\n"
            f"  [[ $PWD == {shlex.quote(str(empty_cwd))} ]]\n"
            "  [[ $1 == --fixture && $2 == -- ]]\n"
            "  printf 'fence\\n' >&2\n"
            "  shift 2\n"
            f"  cd -- {shlex.quote(str(self.home))}\n"
            '  env "$@"\n'
            "}\n"
            + textwrap.dedent(shell.replace("''${", "${"))
        )
        for sandbox in ("0", "1"):
            for args in (
                [], [""], ["--model", "example"], ["resume", "id"], ["fork", "id"]
            ):
                with self.subTest(sandbox=sandbox, args=args):
                    result = subprocess.run(
                        ["bash", str(fixture), "--fresh-session", *args],
                        env={"PATH": os.defpath, "FENCE_SANDBOX": sandbox},
                        cwd=self.home,
                        capture_output=True,
                        text=True,
                        check=True,
                        timeout=5,
                    )
                    self.assertEqual(result.stderr, "fence\n" if sandbox == "0" else "")
                    self.assertEqual(
                        json.loads(result.stdout)["args"],
                        DEFAULT_ARGS
                        + [
                            "--dangerously-bypass-approvals-and-sandbox",
                            "-c",
                            f'projects={{"{self.home.resolve()}"={{trust_level="trusted"}}}}',
                        ]
                        + args,
                    )

    def test_fresh_mode_does_not_affect_the_next_launch(self):
        self.launch(["--fresh-session"])
        self.assertEqual(self.launch([]), DEFAULT_ARGS + ["resume", "--last"])

    def test_fresh_prefix_is_not_consumed_from_prompt_arguments(self):
        for args in (["--", "--fresh-session"], ["", "--fresh-session"]):
            with self.subTest(args=args):
                self.assertEqual(
                    self.launch(args), DEFAULT_ARGS + ["resume", "--last"] + args
                )

    def test_explicit_subcommands_and_help(self):
        for args in (
            ["resume", "--last"],
            ["resume", "session-id"],
            ["exec", "a fresh request"],
            ["fork", "--last"],
            ["--help"],
            ["--version"],
        ):
            with self.subTest(args=args):
                self.assertEqual(self.launch(args), DEFAULT_ARGS + args)

    def test_later_fast_override_stays_after_default(self):
        for flag in ("-c", "--config"):
            for prefix in ([], ["resume", "--last"], ["exec"]):
                args = prefix + [flag, 'service_tier="fast"', "a prompt with spaces"]
                expected = (
                    DEFAULT_ARGS + ([] if prefix else ["resume", "--last"]) + args
                )
                with self.subTest(flag=flag, prefix=prefix):
                    self.assertEqual(self.launch(args), expected)

    def test_fence_bypass_stays_before_resume(self):
        self.assertEqual(
            self.launch(["hello"], bypass=True),
            DEFAULT_ARGS
            + [
                "--dangerously-bypass-approvals-and-sandbox",
                "-c",
                f'projects={{"{self.home.resolve()}"={{trust_level="trusted"}}}}',
                "resume",
                "--last",
                "hello",
            ],
        )

    def test_new_process_after_fast_starts_with_default(self):
        self.launch(["-c", 'service_tier="fast"'])
        self.assertEqual(self.launch([]), DEFAULT_ARGS + ["resume", "--last"])
        self.assertEqual(
            self.launch(["resume", "--last"]), DEFAULT_ARGS + ["resume", "--last"]
        )

    def test_stable_binary_fallbacks(self):
        for relative in (".codex/bin/codex", ".config/codex/bin/codex"):
            target = self.home / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            self.binary.rename(target)
            self.binary = target
            with self.subTest(relative=relative):
                self.assertEqual(self.launch([]), DEFAULT_ARGS + ["resume", "--last"])


if __name__ == "__main__":
    unittest.main()
