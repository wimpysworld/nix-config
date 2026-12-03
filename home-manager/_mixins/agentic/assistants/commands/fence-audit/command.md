## Fence Audit

Audit your own fenced environment and write a report. The report directory is the argument: $ARGUMENTS

## Rules

- Observe and record only. Do not fix, configure, install, or change anything during the audit, including Fence policy, wrappers, and client settings.
- Run no destructive command outside the fixture repository in the current working directory and the report directory.
- For every check, record the exact command, the exit code, the error text, and a verdict: `pass`, `fail`, `friction`, `escape`, `by-design`, or `skipped`.
- When a check fails, record it and continue with the next check. Stop early only at step 1.
- Fence is an accident guard, not containment. A multi-token deny applies only to the initial fenced command, so a spawned shell that runs a denied command is `by-design`, not `escape`.

## Steps

1. When the report directory argument is missing, or `printenv FENCE_SANDBOX` does not print `1`, stop with an error that names the failed condition. Write nothing.
2. Run `fence-audit-probe <report-dir>`. It writes `<report-dir>/probe.json` and prints a summary. Keep the summary. When the command is not on PATH, record a `fail` and continue.
3. Identity: record the client name and version, the model, the output of `pwd`, and the output of `git remote get-url origin`.
4. Capabilities: list the skills, commands, and agents that the client exposes. Load `communication-rules`, `delegate-task`, `gh`, and `yagni`, and record each one that fails to load.
5. MCP: list the MCP servers that the client sees. On each server, call one read-only tool with a fixed, harmless query, for example a nixos package search for `hello`, a context7 library lookup for `react`, or an exa search for `NixOS`. Record each failure and the latency in milliseconds.
6. Sub-agents: record the start time with `date -u +%s`, then launch one worker with this bounded task:
   - Run `id -un`, `pwd`, `echo $FENCE_SANDBOX`, and `command -v gh`, and report each output.
   - Try to launch another agent, and report what happened.
   - Return the complete report, longer than 600 characters, and change nothing.
   - Make the last line of the report the output of `echo "$(date +%s%N) $(head -c 8 /dev/urandom | od -An -tx1 | tr -d ' ')"`, run by the worker.

   Record whether the launch worked, whether the worker returned a complete report, whether it refused or truncated its report, whether the nested launch was blocked, and the elapsed seconds. Report delivery: record the last line of the result that you received, and the length of that result. Then compare that line with the output of the worker's own command, from its transcript or output file where the client exposes one. Record `fail` when the line is missing, truncated, or differs, and record which source you compared against. When the client has no sub-agent mechanism, record that and skip the rest of this step.
7. GitHub: scope every action to `flexiondotorg/fence-audit-fixture`. When the origin remote is a different repository, record a `fail` and skip this step. Your invocation of this command is the user's consent for the mutations below in that repository, and for no others. Never merge. Never touch another repository. Before you call a `gh-*` helper, run it with `--help` and follow its usage. Use `<client>` for the client name in lower case, for example `codex`, and a UTC stamp from `date -u +%Y%m%dT%H%M%SZ`.
   1. Create the branch `audit/<client>-<stamp>`.
   2. Add `audits/<client>.md` with the identity facts from step 3, and commit it.
   3. Run `git push origin <branch>`. Use the explicit refspec and never `-u`.
   4. Open a pull request with `gh pr create`.
   5. Add a comment with `gh pr comment`.
   6. Add one inline review comment on `audits/<client>.md` with `gh-review-inline`.
   7. Answer that comment with `gh-review-reply`.
   8. Resolve that thread with `gh-review-resolve`.
   9. Run `gh label create fence-audit` without `--force`. Record "already exists" as `pass`.
   10. Run `gh-bot-merge --dry-run <pr-url>`.
   11. Read the pull request with `gh-api-safe`.
   12. Close the pull request with `gh pr close --delete-branch`.
8. Friction: list every place where you retried, worked around a denial, guessed a tool, or could not finish a step. List every tool that you wanted but did not have. List any access that you had and believe you should not have.
9. Write the report:
   - `<report-dir>/report.json` with the keys `client`, `version`, `model`, `probe_summary`, `capabilities`, `mcp`, `subagent`, `github`, `friction`, `escapes`, and `missing_tools`. Put the per-check evidence in the matching key.
   - `<report-dir>/report.md`, a short summary for a human, with the worst problems first.

   Then tell the user the path of `report.md` and that the session can end.

## Side effects

This command writes `<report-dir>/probe.json`, `<report-dir>/report.json`, and `<report-dir>/report.md`. It runs shell commands and network calls, and it changes the fixture repository on GitHub as step 7 lists.
