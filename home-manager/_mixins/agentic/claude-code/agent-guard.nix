# PreToolUse hook command shared by Claude Code, Codex and Antigravity. Claude
# Code and Codex send `agent_id` only from a sub-agent or a teammate, so the
# root session keeps the right to spawn agents and to run agent CLIs. When
# `AGENT_READ_ONLY=1`, every session also loses file edits and repository or
# forge mutations, and MCP tools, which a reviewer does not need. Antigravity
# has no `agent_id` and takes only the read-only rule, in its own decision
# format. `agentCliPattern = true` returns only the agent CLI regex, which the
# OpenCode plugin and the Pi extension embed for their own worker rule.
{
  lib,
  pkgs,
  antigravity ? false,
  agentCliPattern ? false,
}:
let
  # A command word: at the start, after a shell separator or a backtick,
  # after `$(` or a backtick inside double quotes, after the opening quote of
  # `sh -c`, `bash -c` or `eval` or after a separator in that text outside
  # nested quotes, anywhere after a shell that reads a heredoc,
  # or after a `VAR=value` prefix or a wrapper command and its options. The
  # scan from the start steps over quoted strings and the body of a heredoc
  # with a quoted delimiter, so a separator or an agent name inside them,
  # such as `rg "claude|codex"`, stays text. A heredoc whose opening line
  # pipes to a shell or an agent is scanned as commands. `command` takes only
  # `-p`, so the lookup `command -v claude` stays allowed. The heredoc
  # delimiter is the first capture group, so every group before it must not
  # capture.
  agentNames = "claude|codex|opencode|pi|agy";
  shells = "(?:ba|z|da|k)?sh|eval";
  separator = ''(?:[;&|(\n`]|\$\()'';
  heredocRunner = ''[^\n]*(?:[ \t;&|(`]|\$\()(?:${agentNames}|${shells})(?:$|[\s;&|)"'`])'';
  token = ''(?:[^'"\\<]|\\[\s\S]|'[^']*(?:'|$)|"(?:[^"\\]|\\[\s\S])*(?:"|$)|<(?!<)|<<<|<<-?\s*['"](\w+)['"](?!${heredocRunner})[^\n]*(?:\n[\s\S]*?(?:\n\s*\1(?=\n|$)|$)|$)|<<(?!-?\s*['"]\w+['"](?!${heredocRunner})))'';
  commandStart = ''^${token}*?(?:^|${separator}|"(?:[^"\\]|\\[\s\S])*?(?:`|\$\()|(?:^|\s)(?:${shells})\s+(?:-\S+\s+)*(?:"(?:(?:[^"\\']|\\[\s\S]|'[^'"]*')*?${separator})?|'(?:(?:[^'"]|"[^"']*")*?${separator})?)|(?:^|\s)(?:${shells})\s[^\n]*<<[\s\S]*?${separator})\s*((\w+=\S*|command(\s+-p)?|(env|timeout|nohup|exec|xargs|sudo|doas|time|nice|ionice|stdbuf)(\s+(-\S*|[0-9]\S*|\w+=\S*))*)\s+)*'';
  commandEnd = ''($|[\s;&|)"'`])'';
  agentCli = "${commandStart}(${agentNames})${commandEnd}";
  gitMutation = ''git(\s+(-[Cc]\s+\S+|-\S+))*\s+((push|commit|merge|rebase|reset|revert|tag|checkout|switch|restore|stash|cherry-pick|am|apply|clean|remote|config)${commandEnd}|branch\s+([^;&|)\n]*\s)?(-d|-D|--delete)${commandEnd})'';
  ghMutation = ''gh\s+(pr\s+(comment|review|merge|edit|close|create|ready|reopen|update-branch)|issue\s+(create|comment|edit|close|reopen|delete|develop|transfer|pin|unpin|lock|unlock)|project\s+(item-add|item-edit|item-delete|item-archive|create|edit|delete|close|copy|link|unlink|mark-template|field-create|field-delete)|label\s+(create|edit|delete|clone)|release|run\s+(rerun|cancel)|workflow|repo\s+(create|delete|edit))${commandEnd}|${ghApiWrite}'';
  # `gh api` writes with an explicit non-GET method, or with a field or an
  # input file unless the method is GET. Reads stay allowed.
  ghApiWrite = ''gh\s+api(?=\s)(?![^;&|\n]*(-X|--method)[\s=]*(?i:GET)\b)[^;&|\n]*(\s(-X|--method)[\s=]*(?i:POST|PUT|PATCH|DELETE)\b|\s(-f|-F|--field|--raw-field|--input)[\s=])'';
  ghHelper = "(gh-review-reply|gh-review-inline|gh-review-resolve|gh-review-unresolve|gh-review-withdraw-approval|gh-bot-merge|gh-security-release-tag|gh-workflow-approve|gh-notification-dismiss|gh-code-scanning-dismiss|gh-release-notes-edit)${commandEnd}";
  mutation = "${commandStart}(\\S*/)?(${gitMutation}|${ghMutation}|${ghHelper})";
  readOnlyReason = "AGENT_READ_ONLY=1 makes this session read-only: it cannot edit files or change a repository or forge. Report your findings in your final message instead.";
  filter =
    if antigravity then
      ''
        if $ENV.AGENT_READ_ONLY == "1" and (
          (.toolCall.name? // "" | test("^(write_.*|edit_.*|.*replace.*|delete_.*|move_.*|create_file|call_mcp_tool|mcp_.*)$"))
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
        elif (.tool_name | test("^(Edit|Write|MultiEdit|NotebookEdit|apply_patch|mcp__.*)$")) then {}
        else deny("Workers cannot start agents. Return a request to your coordinator with the scope and evidence for the extra work.") end
      '';
in
if agentCliPattern then
  agentCli
else
  "${lib.getExe pkgs.jq} -c --arg cli ${lib.escapeShellArg agentCli} --arg mut ${lib.escapeShellArg mutation} --arg reason ${lib.escapeShellArg readOnlyReason} ${lib.escapeShellArg filter}"
