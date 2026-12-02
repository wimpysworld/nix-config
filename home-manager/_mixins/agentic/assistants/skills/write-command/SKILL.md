
# Write Command

Author and maintain commands for Claude Code, OpenCode, Pi, Codex, Antigravity and Moltis. One artefact, two flows: create from scratch or update in place.

## Decide first

- **Caller context** vs **specialist selection**. Set `[compose] caller-context = true` to preserve the caller's role and suppress generated dispatch and persona insertion. The default is `false`, which does not guarantee child execution. This repository setting is not native Pi. It grants no coordinator authority and does not make a parent-linked session top-level.
- **Long command choice.** When a command is likely to exceed 100 lines, decide before you edit: keep it inline, or use a thin command plus a skill. Recommend a skill only when the guidance has reuse outside this command. As a worker, put the question and your recommendation in your report, and do not edit until the answer arrives. Honour the user's choice.
- **Shim** vs **standalone** vs **standalone-with-format**. A shim is a 3-8 line body that names the flow and loads a skill. A standalone command carries its own one-verb body. Add an inline output format only when it is non-trivial and not reused.
- **Single-purpose output-format commands stay standalone.** Do not refactor a working standalone-with-format command into a shim speculatively. Recommend extraction when a sibling command would share 30% or more of the body, or the guidance has independent reuse.
- **Command** vs **skill**. A command has a fixed name and usually takes an argument. A skill loads when its description matches the task. Claude Code, Codex and Antigravity deliver a command as a skill that the model can also invoke. OpenCode and Pi commands are user-invoked. Moltis receives only the commands in `moltisCommandAllowlist`, as skills that the model loads with `read_skill`. When the workflow needs no fixed name or argument, write a skill. Pair a command with a skill when the guidance is reusable.
- **Shared doctrine extraction.** If a body copies 30% or more from another command, recommend lifting the shared part into a skill and reducing both commands to shims. This advice does not override an explicit choice to keep the command inline.

Length bands:

| Form                           | Target lines | Limit or decision |
| ------------------------------ | ------------ | ----------------- |
| Shim (loads a skill)           | 4-6          | Hard cap: 10      |
| Trivial standalone (no format) | 1-2          | Hard cap: 3       |
| Standalone with output format  | 30-60        | Decide above 100  |

## Generated native frontmatter

The composer generates native frontmatter from `command.toml`. Keep repository Markdown bodies free of frontmatter.

```yaml
---
description: <one-line label shown in completion>
argument-hint: "[optional-arg] <required-arg>"
---
```

Rules:

- `description` 60 characters or fewer. Imperative or noun phrase. No trailing period. Trailing emoji is fine and conventional in this repo. State what the command does for the user, not which skill it loads. Claude Code, Codex, Antigravity and Moltis models also read it to select the command. Every command also uses part of the 10,000-token Codex skill catalogue, so run the catalogue check in the `write-skill` evaluations reference after you add one.
- `argument-hint` 25 characters or fewer. `[arg]` for optional, `<arg>` for required. When the body handles a blank argument, the argument is optional and the hint uses `[...]`.
- Put vendor-specific fields such as `allowed-tools` in native provider tables in `command.toml`. To stop the model from invoking one Claude Code command, set `[claude] disable-model-invocation = true` for that command. See `references/portability.md`.

## Body

Imperative, single-responsibility, no persona. Persona lives in the bound agent prompt. The command must not repeat it.

To share text with other bodies, put it in `fragments/<name>.md` and write `<!-- include: <name> -->` alone on a line. The composer inserts the fragment at build time. `command.sops` bodies do not support includes.

Structure of a shim:

1. Optional `## Title` heading.
2. One imperative sentence naming the flow and the skill to load.
3. One sentence describing argument handling: `\$ARGUMENTS`, and what to do when it is blank. An agent-bound body runs in a worker, so a blank argument means stop and report what is missing, not ask.
4. One sentence saying "Apply `<skill>` end-to-end" listing the headline phases. Close with "Do not duplicate that guidance here."

Structure of a standalone-with-format command:

1. One imperative purpose sentence.
2. Required handling rules (numeric limits, redaction, paths).
3. Output template (sections table, markers, examples).
4. Constraints (skip rules, exclusions).

## Argument substitution

In a shared body, use `\$ARGUMENTS` once and state in words what each part of the text means, in order. Claude Code, OpenCode and Pi substitute `\$ARGUMENTS`. Codex, Antigravity and Moltis substitute no placeholders. Codex and Antigravity receive the user's text as the request. Moltis has no user invocation, so the model loads the body without the user's text. The body must still read correctly with `\$ARGUMENTS` left literal, for example `Argument: \$ARGUMENTS`.

Claude Code also substitutes placeholders in a skill body when the skill loads. This skill writes each placeholder with a backslash for that reason. In a command body, write the placeholder without the backslash. In a skill body that only mentions a placeholder, keep the backslash.

Positional placeholders are not portable. Claude Code counts from `\$0`. OpenCode and Pi count from `\$1`. Codex, Antigravity and Moltis substitute nothing. Pi-only forms (`$@`, `${@:N}`, `${@:N:L}`, `${1:-default}`, `${@:-default}`) stay out of shared bodies.

Claude Code, OpenCode and Pi substitute placeholder tokens anywhere in a body, including inside backticks. To mention a placeholder in prose, describe it in words, for example "the full-argument placeholder".

| Client | Invocation | Fields projected from `command.toml` | Placeholders |
| --- | --- | --- | --- |
| Claude Code | `/name`, or by the model | `description`, `argument-hint`, `[claude]` fields | `\$ARGUMENTS`, `$N` from `\$0`, `arguments` names. With no placeholder, the text is appended as `ARGUMENTS:` |
| OpenCode 2 | `/name` | `description`, `argument-hint`, derived `agent` and `subagent`, `[routing.opencode]` model | `\$ARGUMENTS`, `$N` from `\$1`. The highest placeholder takes the rest of the text. With no placeholder, the text is appended |
| Pi 1.x | `/name` | `description`, `argument-hint` | `\$ARGUMENTS`, `$N` from `\$1`, and the Pi-only forms |
| Codex | `$name`, or by the model | `description` | None |
| Antigravity | `/name`, or by the model | `description` | None |
| Moltis | By the model only, with `read_skill`, for allowlisted commands. A typed `/name` is chat text | `description` | None |

When a command accepts arguments, put a shared `argument-hint` in `[common]`. Claude Code and Pi display it. OpenCode 2 documents no such field.

## Repo composition

Use the role vocabulary in `instructions/global.md`. The selected agent is the specialist that `[compose] agent` names. Do not add ownership metadata.

Store every command in `commands/<name>/` with `command.toml` and exactly one `command.md` or `command.sops`. Keep public bodies free of frontmatter. A secret marker names the existing SOPS key, not the body.

```toml
[common]
description = "Create Skill 🧩"
argument-hint = "[skill-name]"

[compose]
agent = "rosey"
```

Use `[common]` for the description and the shared hint. Preserve existing provider-specific omissions under `[claude]`, `[opencode]`, or `[pi]`. Missing provider tables mean no overrides, not disabled output. TOML has no null, so omit fields to inherit defaults.

Keep native non-model fields in provider tables. Commands stay model-neutral: Claude Code, Codex and Pi reject non-empty command routing. Their routing defaults live only in the selected agent's `header.toml`, and child launches use them. Explicit launch-time child model, thinking, or effort overrides remain supported. OpenCode command model metadata remains supported under `[routing.opencode]`. Caller-context execution never changes the caller's model.

Set `[compose] agent` explicitly for an agent binding. No directory supplies an inherited agent. Omit `agent` for an unbound command. Shared `caller-context = true` keeps the caller's context and persona. It suppresses Claude Agent tool wrappers, OpenCode agent binding, Pi launches, Codex spawn wrappers and Antigravity subagent wrappers. OpenCode also receives `subagent: false`. Do not set `subtask` or `subagent` in source.

Without `caller-context`, agent-bound commands launch the selected agent as a child: Claude Code through the Agent tool, Codex through `spawn_agent`, Pi and Antigravity through their agent tools, and OpenCode through the subagent binding. No provider key changes this dispatch.

### Coordinator guidance

Put command-specific packet preparation and continuation instructions in `command.toml`, not in the worker body:

```toml
[compose.coordinator]
before-launch = """
Add the user's exact paths and existing authority to the worker packet.
"""
after-return = """
Ask for consent before the next workflow.
"""
```

Only `before-launch` and `after-return` are valid keys. Both accept strings, including multiline strings. Omitted keys or an omitted table add no guidance. Empty strings are valid. Unknown keys and other value types fail validation.

The composer reads these fields from the command source, regardless of the selected agent. Claude Code, Pi, and Codex launch wrappers place both instructions before `## Task`, outside the worker body and native metadata. `after-return` describes what the coordinator does after the worker returns. These fields are prose, not executable hooks or role grants.

For a command that plans, implements, validates, or reviews code, name the `yagni` skill in the body, not only in `before-launch` or `after-return`, because caller-context execution bypasses those fields and drops the selected agent. Set no coverage targets or per-feature test steps, and do not restate the skill.

Caller-context execution bypasses both fields. Direct workflow body reuse is unchanged. OpenCode native binding cannot run coordinator preparation or continuation steps. Keep required explicit-context checks and watch handover instructions in its shared worker body. Do not add a simulated wrapper.

### Discovery

Names derive from directories. The composer discovers commands only under `commands/<name>/`. Retired provider headers are removed. Retired `description.txt` files are not inputs. Keep them until the user authorises removal.

### Nested workflows

A body that runs another workflow names it, and states the arguments, the authority and the return point. Do not write launch wrappers into bodies. Write `$name` for Codex examples and `/name` elsewhere.

## Side-effect declaration

If the body writes files, runs Bash, or hits the network, say so and list paths or commands. On Claude Code, pair with `allowed-tools: Bash(<cmd>:*)`. Never use `allowed-tools: "*"` or unfiltered `Bash`. Hooks at `UserPromptExpansion` can inject context or block expansion. Declare any expected hook interaction.

## Anti-patterns

- Persona in the command body. Persona lives in the agent prompt.
- Repeating doctrine the bound skill already owns.
- Positional placeholders in a shared body. Use `\$ARGUMENTS` and describe the order in words.
- Placeholder tokens written as prose in a body.
- An "ask the user" step in an agent-bound body.
- `allowed-tools` left as `"*"` or bare `Bash`.
- Long bodies that re-derive routing or response contract owned by `delegate-task`.
- Time-sensitive text (dates, model IDs) in the body. Put routing defaults in the selected agent's header instead.
- Embedding generated content, such as agent registry snippets, into a command prefix. The volatile data breaks the prompt cache. Put it in a skill that loads on demand.
- Targeting Codex `/prompts:`. Codex has deprecated custom prompts.

## Update flow

1. Read `command.toml` and the public `command.md`, or identify the `command.sops` marker without decrypting it.
2. Identify the form band (shim / standalone / standalone-with-format). Enforce the shim and trivial caps. Apply the long command choice before editing a standalone-with-format command.
3. Distinguish caller role, selected agent, and executor. Check argument substitution against the client table and the `argument-hint` bracket convention. Check persona leakage, stale descriptions, routing defaults, and missing side-effect declarations.
4. Edit narrowly. Preserve `[common] description` and `argument-hint` unless they are wrong. Do not rewrite a working body.
5. If a shim and an existing skill both grew the same doctrine, cut the shim back to the skill body's surface.
6. After an addition, removal, rename, metadata change, or routing change, run `just update-assistant-catalogue`, then `just check-assistant-catalogue`. Edit source metadata, not generated catalogue rows. Never decrypt bodies for catalogue generation.
7. Emit changed files plus a short changelog: `Changed`, `Rationale`.

## Output

When invoked to **create**, produce `command.md` and `command.toml` in fenced blocks ready to save at the correct path.

When invoked to **update**, produce only the changed files plus the changelog. Preserve unchanged sections verbatim.

As a worker, follow the packet's `Output:` field. Return a raw artefact only when the artefact is the deliverable.

## References

- `references/portability.md` - native field matrix, file locations, shell and file injection, and OpenCode `subagent` semantics.
- `references/templates.md` - a filled shim example and pointers to standalone examples.
- `references/repo-conventions.md` - this repo's `compose.nix` composition, worker dispatch, Codex output, Moltis output, and the OpenCode `/init` override pattern.
