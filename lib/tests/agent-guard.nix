# Decision matrix for the shared PreToolUse agent guard. It catches the two
# ways a pattern change breaks the guard: a mutation that slips past
# AGENT_READ_ONLY=1, and an ordinary worker call that the worker rule denies.
# The OpenCode plugin and the Pi extension embed the same agent CLI pattern,
# so one case per client checks that a worker cannot start an agent CLI and
# that the root session still can.
# Run by `checks.<system>.agent-guard`, which `just check` and CI build.
{ lib, pkgs }:
let
  guard = import ../../home-manager/_mixins/agentic/claude-code/agent-guard.nix {
    inherit lib pkgs;
  };
  antigravityGuard = import ../../home-manager/_mixins/agentic/claude-code/agent-guard.nix {
    inherit lib pkgs;
    antigravity = true;
  };
  embed =
    path:
    pkgs.writeText "agent-guard.ts" (
      builtins.replaceStrings
        [ "@agentCli@" ]
        [
          (builtins.toJSON (
            import ../../home-manager/_mixins/agentic/claude-code/agent-guard.nix {
              inherit lib pkgs;
              agentCliPattern = true;
            }
          ))
        ]
        (builtins.readFile path)
    );
  opencodePlugin = embed ../../home-manager/_mixins/agentic/opencode/plugins/agent-guard.ts;
  piExtension = embed ../../home-manager/_mixins/agentic/pi/extensions/agent-guard/index.ts;
  clientCases = pkgs.writeText "agent-guard-clients.ts" ''
    import opencode from "${opencodePlugin}";
    import pi from "${piExtension}";
    const command = "claude -p hi";
    async function openCodeDenies(parentID?: string) {
      let hook: any;
      await opencode.setup({
        tool: { hook: async (_: string, callback: any) => { hook = callback; } },
        session: { get: async () => ({ id: "s", parentID }) },
      });
      try { await hook({ tool: "shell", sessionID: "s", input: { command } }); return false; } catch { return true; }
    }
    function piDenies(tools: string[]) {
      let hook: any;
      pi({ on: (_: string, callback: any) => { hook = callback; }, getAllTools: () => tools.map((name) => ({ name })) });
      return hook({ toolName: "bash", input: { command } })?.block === true;
    }
    const results: Record<string, [boolean, boolean]> = {
      "OpenCode worker": [await openCodeDenies("root"), true],
      "OpenCode root": [await openCodeDenies(), false],
      "Pi worker": [piDenies(["bash"]), true],
      "Pi root": [piDenies(["bash", "Agent"]), false],
    };
    let failed = false;
    for (const [name, [denied, expected]] of Object.entries(results)) {
      if (denied !== expected) { console.log(`FAIL: ''${name} runs ''${command}, denied=''${denied}`); failed = true; }
    }
    process.exit(failed ? 1 : 0);
  '';
  bash = command: {
    tool_name = "Bash";
    tool_input = { inherit command; };
  };
  worker = input: input // { agent_id = "worker"; };
  # Each case: the expected decision, whether AGENT_READ_ONLY is set, and the
  # hook input.
  cases = [
    [
      "deny"
      true
      (bash ''bash -c "git push"'')
    ]
    [
      "deny"
      true
      (bash ''eval "git commit -m x"'')
    ]
    [
      "deny"
      true
      (bash "echo `git push`")
    ]
    [
      "deny"
      true
      (bash "git push origin main")
    ]
    [
      "deny"
      true
      (bash "cd repo && gh pr update-branch 3")
    ]
    [
      "deny"
      true
      (bash "gh-review-resolve thread")
    ]
    [
      "deny"
      true
      (bash "gh project item-add 1")
    ]
    [
      "deny"
      true
      (bash "command git push origin main")
    ]
    [
      "deny"
      true
      (bash "sudo -E git push")
    ]
    [
      "deny"
      true
      (bash "printf x | xargs git push")
    ]
    [
      "deny"
      true
      (bash "GIT_DIR=.git git push")
    ]
    [
      "deny"
      true
      (bash "gh api -X POST repos/a/b/issues")
    ]
    [
      "deny"
      true
      (bash "gh api repos/a/b/issues -f title=x")
    ]
    [
      "allow"
      true
      (bash "gh api -X GET search/issues -f q=x")
    ]
    [
      "allow"
      true
      (bash "gh api repos/a/b/pulls")
    ]
    [
      "deny"
      true
      { tool_name = "Edit"; }
    ]
    [
      "deny"
      true
      { tool_name = "mcp__linear__save_issue"; }
    ]
    [
      "allow"
      true
      (bash "git diff HEAD~1")
    ]
    [
      "allow"
      true
      (bash ''rg "git push" docs/'')
    ]
    [
      "allow"
      true
      (bash "gh pr view 3")
    ]
    [
      "allow"
      false
      (worker (bash ''rg "claude code" home-manager/''))
    ]
    [
      "allow"
      false
      (worker (bash "grep 'pi ' README.md"))
    ]
    [
      "allow"
      false
      (worker (bash "grep -E 'agy-fenced|agy ' f"))
    ]
    [
      "allow"
      false
      (worker (bash "cat > f <<'EOF'\nclaude -p hi\nEOF"))
    ]
    [
      "deny"
      false
      (worker (bash "bash <<'EOF'\nclaude -p hi\nEOF"))
    ]
    [
      "deny"
      false
      (worker (bash "cat <<'EOF' | bash\nclaude -p hi\nEOF"))
    ]
    [
      "deny"
      false
      (worker (bash "echo \"$(claude -p hi)\""))
    ]
    [
      "allow"
      false
      (worker (bash "git push origin main"))
    ]
    [
      "allow"
      false
      (worker { tool_name = "mcp__nixos__nix"; })
    ]
    [
      "allow"
      false
      (worker { tool_name = "Edit"; })
    ]
    [
      "deny"
      false
      (worker (bash "claude -p hi"))
    ]
    [
      "deny"
      false
      (worker (bash ''bash -c "codex exec hi"''))
    ]
    [
      "deny"
      false
      (worker (bash ''bash -c "echo 'quoted; value'; claude -p hi"''))
    ]
    [
      "deny"
      false
      (worker (bash ''eval "echo 'a; b'; claude -p hi"''))
    ]
    [
      "deny"
      false
      (worker (bash "cd x && agy -p hi"))
    ]
    [
      "deny"
      false
      (worker (bash "command claude -p hi"))
    ]
    [
      "allow"
      false
      (worker (bash "command -v claude"))
    ]
    [
      "deny"
      false
      (worker { tool_name = "Agent"; })
    ]
    [
      "allow"
      false
      { tool_name = "Agent"; }
    ]
  ];
  antigravityCases = [
    [
      "deny"
      true
      { toolCall.name = "write_to_file"; }
    ]
    [
      "deny"
      true
      { toolCall.name = "replace_file_content"; }
    ]
    [
      "deny"
      true
      { toolCall.name = "call_mcp_tool"; }
    ]
    [
      "deny"
      true
      {
        toolCall = {
          name = "run_command";
          args.CommandLine = "git push";
        };
      }
    ]
    [
      "allow"
      true
      { toolCall.name = "read_file"; }
    ]
    [
      "allow"
      false
      { toolCall.name = "write_to_file"; }
    ]
  ];
  check =
    command: case:
    let
      expected = builtins.elemAt case 0;
      readOnly = builtins.elemAt case 1;
      input = builtins.toJSON (builtins.elemAt case 2);
    in
    ''
      got=$(printf '%s' ${lib.escapeShellArg input} \
        | AGENT_READ_ONLY=${if readOnly then "1" else "0"} bash -c ${lib.escapeShellArg command})
      if grep -q '"deny"' <<<"$got"; then got=deny; else got=allow; fi
      if [[ $got != ${expected} ]]; then
        echo "FAIL: expected ${expected}, got $got, AGENT_READ_ONLY=${if readOnly then "1" else "0"}: "${lib.escapeShellArg input}
        failed=1
      fi
    '';
in
pkgs.runCommand "agent-guard" { nativeBuildInputs = [ pkgs.gnugrep ]; } ''
  failed=0
  ${lib.concatMapStrings (check guard) cases}
  ${lib.concatMapStrings (check antigravityGuard) antigravityCases}
  HOME="$TMPDIR" ${lib.getExe pkgs.bun} ${clientCases} || failed=1
  [[ $failed == 0 ]]
  touch "$out"
''
