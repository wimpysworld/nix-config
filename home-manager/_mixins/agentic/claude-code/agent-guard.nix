# PreToolUse hook command shared by Claude Code, Codex and Antigravity. Claude
# Code and Codex send `agent_id` only from a sub-agent or a teammate, so the
# root session keeps the right to spawn agents and to run agent CLIs. When
# `AGENT_READ_ONLY=1`, every session also loses file edits and repository or
# forge mutations, and MCP tools, which a reviewer does not need. Antigravity
# has no `agent_id` and takes only the read-only rule, in its own decision
# format.
{
  lib,
  pkgs,
  antigravity ? false,
}:
let
  # A command word: at the start, after a shell separator or an opening
  # quote, or after env, timeout, nohup or exec and their options. The quote
  # catches `bash -c "git push"`.
  commandStart = ''(^|[;&|(\n"'`]|\$\()\s*((env|timeout|nohup|exec)(\s+(-\S*|[0-9]\S*|\w+=\S*))*\s+)*'';
  commandEnd = ''($|[\s;&|)])'';
  agentCli = "${commandStart}(claude|codex|opencode|pi|agy)${commandEnd}";
  gitMutation = ''git(\s+(-[Cc]\s+\S+|-\S+))*\s+((push|commit|merge|rebase|reset|revert|tag|checkout|switch|restore|stash|cherry-pick|am|apply|clean|remote|config)${commandEnd}|branch\s+([^;&|)\n]*\s)?(-d|-D|--delete)${commandEnd})'';
  ghMutation = ''gh\s+(pr\s+(comment|review|merge|edit|close|create|ready|reopen)|issue\s+(create|comment|edit|close|reopen|delete)|release|run\s+(rerun|cancel)|workflow|repo\s+(create|delete|edit))${commandEnd}'';
  ghHelper = "(gh-review-reply|gh-code-scanning-dismiss|gh-release-notes-edit)${commandEnd}";
  mutation = "${commandStart}(\\S*/)?(${gitMutation}|${ghMutation}|${ghHelper})";
  readOnlyReason = "AGENT_READ_ONLY=1 makes this session read-only: it cannot edit files or change a repository or forge. Report your findings in your final message instead.";
  filter =
    if antigravity then
      ''
        if $ENV.AGENT_READ_ONLY == "1" and (
          (.toolCall.name? // "" | test("^(write_file|edit_file|call_mcp_tool|mcp_.*)$"))
          or (.toolCall.args.CommandLine? // .toolCall.args.command? // "" | test($mut))
        ) then {decision: "deny", reason: $reason}
        else {decision: "allow"} end
      ''
    else
      ''
        def deny($why): {hookSpecificOutput: {
          hookEventName: "PreToolUse",
          permissionDecision: "deny",
          permissionDecisionReason: $why
        }};
        if $ENV.AGENT_READ_ONLY == "1" and (
          (.tool_name | test("^(Edit|Write|MultiEdit|NotebookEdit|apply_patch|mcp__.*)$"))
          or (.tool_name == "Bash" and (.tool_input.command? // "" | test($mut)))
        ) then deny($reason)
        elif (.agent_id // "") == "" then {}
        elif .tool_name == "Bash" and ((.tool_input.command? // "") | test($cli) | not) then {}
        elif (.tool_name | test("^(Edit|Write|MultiEdit|NotebookEdit|apply_patch)$")) then {}
        else deny("Workers cannot start agents. Return a request to your coordinator with the scope and evidence for the extra work.") end
      '';
in
"${lib.getExe pkgs.jq} -c --arg cli ${lib.escapeShellArg agentCli} --arg mut ${lib.escapeShellArg mutation} --arg reason ${lib.escapeShellArg readOnlyReason} ${lib.escapeShellArg filter}"
