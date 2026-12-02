# Repo conventions

This repo's command estate composes through `home-manager/_mixins/agentic/assistants/compose.nix`. `SKILL.md` "Repo composition" owns provider tables, routing, caller-context and catalogue rules. This file covers the remaining conventions.

## File set per command

```
commands/<name>/
├── command.toml          shared, provider, composition, and routing metadata
└── command.md            body without frontmatter, or command.sops marker
```

For a secret body, use `command.sops` instead of `command.md`. The marker contains the existing SOPS key, not the body. Keep `command.toml` plaintext. Never put both body files in one directory.

## Worker dispatch wrappers

The composer owns launch instructions and the worker contract. Keep these out of command source bodies. Generated wrappers name the native tool: Claude `Agent`, Pi `Agent` with `subagent_type`, Codex `spawn_agent`, or Antigravity `invoke_subagent`.

The parent supplies a bounded packet with scope, exact arguments, existing authority, stop condition, validation, and output contract. The child receives the worker contract and the workflow body, without a generated launch wrapper. Pi and Antigravity children receive the contract in their agent prompt, not in the task. The child works directly, launches no agents, and returns to the parent. The coordinator handles requests for further specialist work and continues the original task.

## OpenCode `/init` override

`home-manager/_mixins/agentic/opencode/default.nix` reads `commands/create-agents-md/command.md` directly and overrides OpenCode's built-in `/init` command with it. If you rename `create-agents-md` or move its `command.md`, update that file in the same change. Overriding any other OpenCode built-in, such as `/review`, follows the same pattern: one entry in `opencode/default.nix` reading a `command.md` from the assistants tree.

## Codex output

Codex receives every command, including secret bodies, as a command-derived skill. Users invoke `$name`, and the model can also invoke it. The composer owns the Codex invocation policy for commands. Do not set it in `command.toml`, and do not copy it into ordinary skill policies.

Agent-bound specialist commands use `spawn_agent` with the selected agent role, without a command-specific role. Resolve installed instructions through the available catalogue or configured skill roots, not a fixed home path. New Codex-only reference guidance belongs in a native skill.

## Moltis output

Moltis has no user-defined commands. A command reaches Moltis only when its name is in `moltisCommandAllowlist` in `default.nix`. It becomes the skill `~/.moltis/skills/<name>/SKILL.md` with `name` and `description` only. The composer drops `argument-hint`, provider tables, `[compose] agent`, and `[compose.coordinator]`.

- Add a name to the allowlist only when the command sets `caller-context = true`, its body names no tooling that Moltis lacks, and every command or skill that the body names is also delivered to Moltis.
- Secret commands never map, because their bodies stay out of the Nix store.
- When you change the allowlist, update the list in `home-manager/_mixins/agentic/moltis/README.md` in the same change.
- Do not give a command the name of a Moltis built-in slash command. The collision check does not cover them: `new`, `sessions`, `attach`, `fork`, `clear`, `compact`, `title`, `context`, `approvals`, `approve`, `deny`, `agent`, `mode`, `model`, `sandbox`, `sh`, `stop`, `peek`, `update`, `rollback`, `btw`, `fast`, `insights`, `steer`, `queue`, `help`.
