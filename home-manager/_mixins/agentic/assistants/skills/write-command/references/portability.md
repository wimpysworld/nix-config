# Command portability

Use the smallest portable set. Add fields only when a target needs them. `SKILL.md` owns the client table, the placeholder rules and the caller-context decision.

## Native field matrix

This matrix describes native capabilities, not repository routing policy. `SKILL.md` "Repo composition" owns the routing rules.

| Field | Claude Code | OpenCode 2 | Pi 1.x | Codex | Antigravity |
| --- | --- | --- | --- | --- | --- |
| `description` | optional (fallback: first body line) | optional but recommended | optional (fallback: first non-empty line) | required | required |
| `argument-hint` | yes | not documented | yes | no | no |
| `model` | yes, repository rejects it | yes | no | no | no |
| `allowed-tools` | yes, with `Bash(cmd:*)` filters | no | no | no | no |
| `agent` binding | repository Agent tool wrapper | yes | no | no | no |
| `subagent` (fresh context) | no native field, wrapper-dependent | yes, derived by the composer. `subtask` is a deprecated alias | no native field, wrapper-dependent | no | no |
| `disable-model-invocation` | yes, per command | no | no | no | yes |
| `arguments` (named placeholders) | yes | no | no | no | no |

`allowed-tools` pre-approves the listed tools for the turn. It does not remove other tools.

## File location and invocation

| Platform | Location | Invocation |
| --- | --- | --- |
| Claude Code | `.claude/commands/<name>.md` or `.claude/skills/<name>/SKILL.md` | `/<name>`, or by the model |
| OpenCode | `.opencode/commands/<name>.md` or `~/.config/opencode/commands/<name>.md` | `/<name>` |
| Pi | `~/.pi/agent/prompts/<name>.md` or `.pi/prompts/<name>.md` | `/<name>` (skills through `/skill:<name>`) |
| Codex | `<configured-skills-root>/<name>/SKILL.md` | `$name`, or by the model |
| Antigravity | `<antigravity-config>/skills/<name>/SKILL.md` | `/name`, or by the model |

A file in `.claude/commands/` accepts the same fields as a skill, except `name` and `paths`. Pi loads only direct `.md` children of its prompt directories, and project templates need project trust. Codex injects the full `SKILL.md` body when the command runs. Do not author Antigravity legacy workflows.

## Unmatched placeholders

On Claude Code, an indexed placeholder with no argument stays literal, and a named placeholder expands to an empty string.

## Shell and file injection

| Syntax | Claude Code | OpenCode 2 | Pi | Codex | Antigravity |
| --- | --- | --- | --- | --- | --- |
| `` !`cmd` `` | yes, pre-approve with `allowed-tools: Bash(cmd:*)` | yes, outside the agent's permission flow | no | no | no |
| `@path` | yes | no in stored templates | no (CLI prefix only) | no | no |

## OpenCode `subagent` semantics

This repository does not set `subtask` or `subagent` in source. The composer derives `subagent`.

- No `agent:` bound, or `agent:` bound to a primary agent: the command body runs in the caller's session.
- `agent:` bound to a subagent: the command body runs as a subagent invocation in a fresh context.

`subagent: false` keeps execution in the caller's session even when the bound agent is a subagent. Claude Code and Pi have no native equivalent field. Their command bodies stay in the caller's session unless a wrapper dispatches to an agent. Loading a skill does not itself launch an agent.

## Cursor and Aider

Cursor accepts a Markdown-plus-frontmatter subset with `description` and `@file` references, but no positional argument syntax. Cover it only if the repo decides to publish Cursor commands. Aider's slash commands are built in and not user-extensible at the prompt-file layer, so they are out of scope.
