# PreToolUse hook command shared by Claude Code and Codex. Both clients send
# `agent_id` only from a sub-agent or a teammate, so the root session keeps the
# right to spawn agents and to run agent CLIs.
{ lib, pkgs }:
let
  # An agent CLI as a command word: at the start, after a shell separator, or
  # after env, timeout, nohup or exec and their options.
  agentCli = ''(^|[;&|(\n]|\$\()\s*((env|timeout|nohup|exec)(\s+(-\S*|[0-9]\S*|\w+=\S*))*\s+)*(claude|codex|opencode|pi|agy)($|[\s;&|)])'';
  filter = ''
    if (.agent_id // "") == "" then {}
    elif .tool_name == "Bash" and ((.tool_input.command? // "") | test($cli) | not) then {}
    else {hookSpecificOutput: {
      hookEventName: "PreToolUse",
      permissionDecision: "deny",
      permissionDecisionReason: "Workers cannot start agents. Return a request to your coordinator with the scope and evidence for the extra work."
    }} end
  '';
in
"${lib.getExe pkgs.jq} -c --arg cli ${lib.escapeShellArg agentCli} ${lib.escapeShellArg filter}"
