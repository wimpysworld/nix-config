# Frontmatter portability

Use the smallest set that works. Add fields only when a target needs them.

## Always portable

| Field         | Spec  | Notes                                          |
| ------------- | ----- | ---------------------------------------------- |
| `name`        | ≤64   | Must match parent directory. Lowercase+hyphens |
| `description` | ≤1024 | Third person capability, then "Use when". See `SKILL.md` Description craft |

## Open spec, optional

| Field           | Notes                                      |
| --------------- | ------------------------------------------ |
| `license`       | SPDX identifier                            |
| `compatibility` | ≤500 chars, free text                      |
| `metadata`      | String keys and string values only. `version: 1.0` is a float and is not valid |
| `allowed-tools` | Experimental; controlled environments only |

## Claude Code fields

`name`, `description`, `when_to_use`, `argument-hint`, `arguments`, `disable-model-invocation`, `user-invocable`, `allowed-tools`, `disallowed-tools`, `model`, `effort`, `context`, `agent`, `background`, `hooks`, `paths`, `shell`, `metadata`, `license`, `compatibility`.

Claude Code ignores a misspelt field without an error. claude.ai and the Skills API reject any field outside the specification. The Codex validator rejects unknown keys, although the Codex parser ignores them. `disable-model-invocation` also works on Antigravity, OpenCode, and Pi, and it stops Claude Code from preloading the skill into a sub-agent.

In this repository, put Claude Code fields under `[claude]`. `[common]` projects only the six specification fields.

## Repository routing limits

Ordinary skills remain model-neutral. The composer rejects non-empty skill routing for Claude Code, Codex, and Pi. OpenCode skill routing remains rejected. Native Claude Code model and effort fields above do not permit repository skill routes.

Use an agent-backed command for a workflow that needs agent defaults. Put those defaults in the agent's header, not the command or skill. Explicit launch-time child overrides remain supported. Skill invocation and reads never change the caller's model.

## Codex companion

Codex reads `<skill>/agents/openai.yaml`. In this repository, author its fields in `header.toml`, and the composer writes the file:

- `[codex.interface]`: `display_name`, `short_description` (25 to 64 characters), `icon_small`, `icon_large`, `brand_color`, `default_prompt`.
- `[codex.policy]`: `allow_implicit_invocation`, a boolean, default true. A skill with `allow_implicit_invocation = false` is absent from the catalogue and uses no budget.
- `[codex.dependencies]`: `tools`, with `type: "mcp"` only.

The composer fails when a physical `agents/openai.yaml` also exists, or when `allow_implicit_invocation` is not a boolean. Codex also reads `metadata.short-description` from the frontmatter. Command-derived skills take their policy from the composer, so keep command policy separate from ordinary skills and portable `SKILL.md` frontmatter.

The policy controls implicit selection, not explicit file reads within an authorised workflow. A `$child` reference inside a loaded skill does not recursively load the child. Read dependent instructions through the available catalogue or configured skill roots before applying them.

## OpenCode specifics

- The file path sets the skill identifier. The frontmatter `name` is only a display label.
- A skill without a description is not advertised.
- `disable-model-invocation: true` or `metadata.opencode/autoinvoke: false` hides a skill from the model list. The skill still loads by identifier.
- OpenCode does not enforce name rules, and Pi does not check that the name matches the directory. The composer is the only name guard.

## Antigravity specifics

- Locations: `.agents/skills/` in the workspace and `~/.gemini/config/skills/` globally. Antigravity rereads skills before each turn.
- Projected keys: `name`, `description`, `license`, `compatibility`, and `disable-model-invocation`, read only from `[common]` and `[antigravity]`. `metadata` and `allowed-tools` are dropped.
- Always set `name` to the folder name.
- `description` is 1 to 1,024 characters, third person, with at most one sentence that names the right alternative skill.
- A preloaded body is truncated at 24,000 bytes, keeping the top. Each read returns at most 800 lines or 46,080 bytes.

## Pi specifics

- Discovery: `~/.pi/agent/skills/`, `~/.agents/skills/`, `.pi/skills/`, `.agents/skills/`.
- Invocation: `/skill:<name>`.
- Lenient validation: missing description blocks loading; other issues warn.
- Direct `.md` files (without `SKILL.md`) allowed in Pi-only locations.

## Moltis specifics

- Every public skill also deploys as regular files to `~/.moltis/skills/<name>/` on hosts with the `moltis` tag. The frontmatter holds the `[common]` keys only. No `[moltis]` table exists, and the composer rejects one.
- Only the model invokes a skill, with `read_skill(name)`. There is no argument, no user invocation, and no manual-only flag. A placeholder in the body stays literal.
- `read_skill` lists at most eight first-level files in each of `references/`, `templates/`, `assets/`, and `scripts/`. Moltis reads any other file only by its exact path, so name each supporting file in `SKILL.md` by its path relative to the skill directory. A supporting file above 131,072 bytes is refused.
- Bundled Moltis skills are off in this repository, so the catalogue holds only repository skills and the allowlisted commands.

## Catalogue limits

These are default values. Clients shorten or drop descriptions when the catalogue is full, so put the key use case first.

| Client | Per-entry cap | Total budget | On overflow |
| --- | --- | --- | --- |
| Claude Code | 1,536 characters of `description` plus `when_to_use` (`skillListingMaxDescChars`) | 1 per cent of the context window | Drops descriptions, starting with the skills invoked least |
| Codex | 1,024 characters | 2 per cent of the context window, or 8,000 characters when unknown. `skills.max_context_tokens` raises it up to 10,000 tokens | Shortens descriptions without a warning, then omits skills with a warning |
| Antigravity | 1,024 characters | 20,000 tokens, shared with agents, workflows, and MCP tools | Evicts the largest items first to name-only entries |
| Moltis | None | 30,000 bytes for the whole block, including the activation text. No setting changes it | Drops every description at once, then keeps the longest list of names that fits |

This repository sets `skills.max_context_tokens = 10000` in `codex/default.nix`. That is the highest value that Codex accepts, so the Codex limit for this repository is 10,000 tokens on every model. Commands are model-invocable on Claude Code, Codex, and Antigravity, so command descriptions share the same budget.
