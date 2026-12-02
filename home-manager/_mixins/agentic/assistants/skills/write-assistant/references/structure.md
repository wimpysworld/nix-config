# Native agent format per client

These examples show native formats. In this repository, put metadata and routing defaults in `header.toml`, not `prompt.md`. The composer generates the native frontmatter.

## Delivery per client

| Client | Required native keys | Composer adds to the body | Enforce limits with |
| --- | --- | --- | --- |
| Claude Code | `name`, `description` | House style | `[claude] tools`, `disallowedTools` |
| Codex | `name`, `description`, `developer_instructions` | House style | `[codex] features.<name> = false`. Sandbox and approval come from the parent |
| OpenCode 2 | `description`, `mode: subagent` | Nothing. The house style arrives through the instructions file | `[opencode.permission]` |
| Pi | `description` | Worker contract, safety rules, house style | Global `maxSubagentDepth = 1` in `../pi/shared.nix` |
| Antigravity | `name`, `description`, `tools` | Worker contract, safety rules, house style | `[antigravity] tools` |
| Moltis | `name`, and `deny_tools` with the same list for every agent | Worker contract, safety rules, MCPorter instructions, house style | Prose only. A caller's `deny_tools` argument replaces the list |

This table restates composer behaviour in `compose.nix`, `metadata.nix`, and `default.nix`. Check those files when the composer changes.

## Claude Code sub-agent

```markdown
---
name: example-reviewer
description: Reviews TypeScript diffs for type safety. Use for a review of union types or exhaustive switches. Returns a findings table.
model: sonnet
---

# Example Reviewer

## Role

You review TypeScript diffs for type safety and own the type-level fixes.

## Output Format

| File | Line | Issue | Recommendation |
| ---- | ---- | ----- | -------------- |

## Constraints

- Propose type-level changes only, because another agent owns runtime refactors.
- Skip style nits, because the linter reports them.
```

## Codex custom agent (role file)

```toml
name = "example-reviewer"
description = "Reviews TypeScript diffs for type safety. Use for a review of union types or exhaustive switches. Returns a findings table."
developer_instructions = """
You review TypeScript diffs for type safety. Report exhaustiveness gaps and propose type-level fixes.
Return a Markdown table with the columns File, Line, Issue and Recommendation.
"""
```

The parent model reads `description` in the `spawn_agent` tool text, so state when to delegate and what the role returns. A role file can set `model`, `model_reasoning_effort`, `model_verbosity`, and `features.<name> = false`. It cannot override `sandbox_mode`, `approval_policy`, `model_provider`, or `mcp_servers`. An instruction not to edit creates no read-only sandbox. In this repository, put `model` and `model_reasoning_effort` in `[routing.codex]` and other keys in `[codex]`. The composer appends the house style to `developer_instructions`.

## OpenCode 2 agent

```markdown
---
description: Reviews TypeScript diffs for type safety. Use for union-type and exhaustive-switch review.
mode: subagent
permissions:
  - { action: edit, resource: "*", effect: deny }
---
```

Set `mode: subagent` for a delegated worker, because the default is `primary`. A non-empty body replaces the provider base prompt. Project instructions and skills are still added. Use version 2 keys only, because a file that mixes version 1 and version 2 keys loses its version 1 half. In this repository, the composer converts `[opencode] mode` and `[opencode.permission]` to version 2 keys, so do not also write `permissions` by hand for the same action.

## Pi agent (`@tintinweb/pi-subagents`)

The body replaces the Pi base prompt (`prompt_mode = "replace"`). The composer sets the extension, skill, and isolation defaults, and appends the worker contract, the shared safety rules, and the house style. Put model and thinking defaults in `[routing.pi.<inference-provider>]`. The provider router supplies them at launch. The composer installs the agent at `.pi/agent/agents/<name>.md`.

## Antigravity agent

Markdown with YAML frontmatter. The body is the system prompt. Required: `name`, `description`. The planner reads `description` to decide delegation. The composer sets `mainAgent: false`, `subagent: true`, and the seven documented tools (`read_file`, `write_file`, `edit_file`, `run_command`, `manage_task`, `search_web`, `send_message`). Override `tools` in `[antigravity]` only with documented names, because an unknown name can hang the subagent. No field sets the thinking level. Do not use a built-in agent name.

## Moltis preset

The composer installs each agent as the spawn preset `~/.moltis/agents/<name>.md`. The worker prompt is "You are {name}." and a fixed sentence, then `Task:`, `Context:`, and last the body. A Moltis worker gets no `AGENTS.md`, no `TOOLS.md`, no project context, and no skills catalogue. Name each required skill exactly in the body, because the worker can load a skill only by its name.

Models for the Moltis lanes are set only on the TOML presets in `home-manager/_mixins/agentic/moltis/default.nix`. A TOML preset with the same name as a Markdown agent wins, which is why the reserved names in `SKILL.md` exist.

## Moltis main agent files

These files are prompts for the main Moltis agent, not for a worker. Edit the sources in `home-manager/_mixins/agentic/moltis/`, never the installed copies.

- `IDENTITY_<HOST>.md` holds frontmatter only: `name`, `emoji`, and `theme`, one line each. Moltis splits each line at the first colon, with no YAML parsing, and renders "Your name is {name} {emoji}. Your theme: {theme}."
- `SOUL` comes from the keys `SOUL_<HOST>` and `SOUL_ALL` in `secrets/moltis.yaml`. Edit it with `sops secrets/moltis.yaml`. Moltis injects it whole under `## Soul`, with no size limit, and only in private contexts.
- `HEARTBEAT.md` has three Nix placeholders: `@AGENT_NAME@`, `@SCHEDULE_DAY_NAME@`, and `@SCHEDULE_DOW@`. The internal heartbeat timer is off. The model reads the file with its file tool when the GitHub companion tells it to.
