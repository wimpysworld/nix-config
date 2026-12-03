# Codex

[Codex CLI](https://github.com/openai/codex) configured declaratively via Home Manager. The module writes Codex configuration, MCP servers, generated skills, and agent roles from Nix while keeping Codex's runtime state mutable.

The [Fence](../fence)-isolated entry point is `codex-fenced`.

```bash
codex                  # start interactive TUI
codex-fenced           # start Codex under Fence
/skills                # list all skills
$skill-name            # invoke a skill by name in the composer
```

## Runtime Layout

Codex is installed through a small launcher package, not by running the Nix store binary directly. During activation, the real Codex binary is copied to stable user-owned locations:

```text
~/.local/share/codex/bin/codex
~/.codex/bin/codex
${XDG_CONFIG_HOME}/codex/bin/codex
```

The launcher tries those paths in order. This avoids two Linux sandbox failure modes:

- Codex re-execs `std::env::current_exe()` when entering the sandbox. A Nix store path can disappear after a Home Manager generation switch.
- `CODEX_HOME` and `.codex` paths are protected inside the Codex Linux sandbox. The primary stable binary therefore lives outside Codex home at `~/.local/share/codex/bin/codex`.

The source package is deliberately unwrapped by clearing `postFixup`. Wrapping changes the executable path and breaks the sandbox re-exec assumptions.

The source package and stable binary copy are retained so plain `codex` can use
the standard Codex runtime. The fenced entry point uses the same launcher while
Fence provides the managed filesystem, network, and command policy.

## Configuration

Codex reads `~/.codex/config.toml` on this system. Home Manager writes the file as a real mutable file during activation, not as a symlink into the Nix store.

This matters because Codex edits `config.toml` at runtime to persist trust decisions and other state. A symlinked config points into the read-only Nix store, so writes fail and Codex repeatedly asks the same trust questions.

Activation merges the generated baseline into existing runtime config:

- Managed keys from Nix win over runtime values.
- Existing runtime `[projects]` entries are preserved across activations, while declarative `[projects]` entries take precedence.
- Other unknown runtime keys and removed managed keys are scrubbed from runtime config.
- `mcp_servers` is replaced from Nix so removed MCP servers do not linger.
- `tui.resume_cwd = "current"` keeps the current working directory when the launcher runs `resume --last`.
- `features.tui_workspace = false` makes a local file link render as `label (path)`, so a copied transcript keeps the path. With the workspace on, Codex shows only the link label. A path inside the session directory still renders relative to that directory, and no setting changes this. The cost is the loss of the workspace sidebar for side conversations, subagents, and documents.

Both legacy `~/.codex` and XDG Codex homes are seeded because Codex, Home Manager, and older runtime state can disagree about which home exists first.

## Service tier

Fast is off at each `codex` and `codex-fenced` launch, including automatic resume and cold resume after a restart. The baseline sets `service_tier = "default"`. The launcher also passes `-c 'service_tier="default"'` before user arguments, so a saved Fast setting cannot silently enable the next launch.

Use `/fast` to select Fast in the live session, or opt in at launch:

```bash
codex -c 'service_tier="fast"'
codex resume --last -c 'service_tier="fast"'
```

The later CLI override wins. `/fast` still persists its setting in the mutable config file. The launcher overrides that setting at the next start, not the write itself.

Native Codex 0.154.0 treats `default` as an explicit choice that bypasses the model catalogue default and omits the outbound service tier. Cold resume uses the current configuration, not the tier from session history.

**Fast also applies to child agents.** Existing and future native children follow the root tier on each step, including compaction. Role overrides cannot provide per-child opt-in. Keep the root on the default tier when children must not use Fast.

## Agent Tripwire

Codex receives the portable `communication-rules` skill from the assistants module. Root instructions and generated agents load it by name. Hook reminders, block messages, and correction prompts use the complete skill body without frontmatter.

Tripwire hook config is merged into the generated mutable `config.toml`. `SessionStart`, `SubagentStart`, and `UserPromptSubmit` remind without blocking. `PreToolUse` gates outgoing `apply_patch`, writes, edits, Bash prose side effects, and post tools. Where the installed Codex hook surface supports it, `Stop` and `SubagentStop` gate final and surfaced subagent prose through correction instead of showing trigger details.

The merge preserves `CODEX_HOME`, the stable binary activation path, wrappers, sandbox settings, MCP servers, skills, and trust settings. There is no Codex command, flag, environment variable, allow rule, or prompt escape that bypasses Tripwire. Operator recovery is still available through normal config disablement, such as `disableAllHooks`, or by rebuilding without the Agent Tripwire mixin.

## MCP Servers

MCP servers are imported from `../mcp/servers.nix` and translated into Codex's native `config.toml` schema.

Configured servers:

| Server     | Transport | Notes                                                             |
| ---------- | --------- | ----------------------------------------------------------------- |
| `claude`   | stdio     | Claude tools and agents; tool calls require approval              |
| `codex`    | stdio     | Disabled to prevent recursive Codex calls                         |
| `context7` | HTTP      | Uses `CONTEXT7_API_KEY` via `bearer_token_env_var`                 |
| `exa`      | HTTP      | Web search and fetch                                              |
| `linear`   | HTTP      | Uses `LINEAR_API_KEY`; tool calls require approval                 |

## Skills

Skills inject instructions into the active conversation. Type `$` in the composer to open the picker, or type `$skill-name` directly.

Skills come from two generated sets:

- Shared skills from `assistants/skills/*/SKILL.md`, plus generated shared skills
- Commands from `assistants/commands/<name>/`, each with `command.toml` and exactly one `command.md` or `command.sops`

The [command catalogue](../assistants/commands/README.md) lists descriptions, associated agents, client entry behaviour, and source types. The [agent catalogue](../assistants/agents/README.md) lists descriptions and model defaults. The [skill catalogue](../assistants/skills/README.md) lists reusable and conditional sources. A conditional listing does not imply installation or bypass host and client gates.

After additions, removals, metadata changes, or routing changes, run `just update-assistant-catalogue`, then `just check-assistant-catalogue`. These shared recipes update and check all three catalogues. Edit source metadata, not generated rows. Never decrypt bodies for catalogue generation.

Every generated skill is explicitly enabled in `config.toml` with `[[skills.config]]`, so root sessions and spawned agents can use the same declarative skill set.

Skills are written as real files via the shared assistants activation. Codex's scanner does not reliably follow symlinked skill files on Linux.

Activation updates exact owned destinations instead of clearing the skills or agents directory. It preserves manual files, plugins, and modified former outputs. A conflicting unknown or modified destination stops helper writes. See [activation ownership and cleanup](../assistants/README.md#activation-ownership-and-cleanup) for migration and recovery limits.

SKILL.md frontmatter requires `name:` and `description:` fields. Quote any `description:` value that contains a colon followed by a space, or Codex fails to parse the skill.

### Command Skills

Codex CLI uses `$name` or the `/skills` picker for custom commands, which this repository deploys as skills. It does not support custom `/name` commands. CLI custom prompts were removed in 0.117.0, so the historical `/prompts:name` syntax is unavailable.

The model can invoke every generated command, so commands get no `agents/openai.yaml` companion. Ordinary reusable skills retain their existing policies in `agents/openai.yaml`.

Every command uses its bare name, such as `$draft-commit-message`. Agent-bound commands select a specialist through explicit `[compose] agent`, not directory inheritance. They dispatch through `spawn_agent` by default. The coordinator remains in the parent thread. Maintenance ownership is independent of the selected agent and executing caller, with no ownership metadata.

Shared `[compose] caller-context = true` suppresses the launch wrapper. Caller-context execution retains the caller's role and model. Agent routing defaults remain in `header.toml`.

```text
$draft-commit-message
$implement-plan
$research-task
```

Session and workflow commands use the same namespace and invocation form:

```text
$ready
$orientate
$collaborate
$clarify-plan
```

The shared composer asserts at evaluation time that no two sources (reusable skill or command) produce the same skill name. Renaming the offending source is the fix; the throw message names both the duplicate and every source path that produces it.

### Workflow composition

`$name` is user input syntax. A `$child` reference inside a loaded command does not recursively invoke another command.

For nested workflows, load the child's generated `SKILL.md` explicitly from the configured skills root. This root follows `home.preferXdgDirectories`: `~/.codex/skills` or `${XDG_CONFIG_HOME}/codex/skills`. Pass arguments, authority, and the return contract explicitly. State whether the current agent runs the task body or the coordinator dispatches the selected specialist.

Keep agent launch wrappers unless the calling workflow explicitly requires same-context reuse. Workers must not launch another specialist. For example, `make-commit` reuses `draft-commit-message` in the current context and retains ownership of the Git index.

## Agents

Agent role files live in `~/.codex/agents/*.toml`. They define roles available to Codex's `spawn_agent` tool, alongside built-in roles such as `explorer` and `worker`.

Agent files are composed from `prompt.md` and `header.toml`. `[common] description` supplies the description. Native non-model role settings belong under `[codex]`. Model and effort pins belong under `[routing.codex]`, with fields `model` and `model_reasoning_effort`.

The files must be real TOML files, not symlinks. Codex's role discovery skips symlinked role files on Linux.

The unnamed default prompt is written to `AGENTS.md` from `instructions/global.md`. Traya is not exposed as a named Codex role.

Agent roles are not a TUI persona picker. `/agent` shows active live threads. The model chooses these roles only when it calls the sub-agent tools.

## Fenced Mode

Use `codex-fenced` for the Fence-isolated entry point. It sets `NOUGHTY_CODEX_BYPASS=1`, which makes the launcher pass `--dangerously-bypass-approvals-and-sandbox` and trust the canonical current working directory (plus the main Git repository root when launched in a linked worktree or subdirectory) via `-c` overrides:

```console
fence -- NOUGHTY_CODEX_BYPASS=1 codex
```

Fence owns filesystem isolation, network access, and command denials for this
entry point. The Codex bypass flag prevents a second policy layer from
interfering with the shared Fence configuration.

Activation removes stale managed policy keys from both legacy and XDG Codex
configurations. It leaves unverified legacy rule files untouched.

Use `codex-fenced` when the shared Fence policy should be the only isolation and command boundary.

## Project Trust

The `[projects]` block pre-seeds trust for the development roots so Codex does not ask "Do you trust this directory?" on launch.

Codex matches the canonical working directory or main Git repository root (`--git-common-dir` parent) against `[projects]` keys. Parent directory entries are not inherited. `~/Zero/nix-config` therefore needs its own trust entry even though `~/Zero` is already trusted.

Current seeded entries:

```text
~/Chainguard
~/Chainguard/_worktrees
~/Chainguard/mono
~/Chainguard/stereo
~/Chainguard/cg-github
~/Chainguard/infra
~/Development
~/Development/_worktrees
~/Volatile
~/Zero
~/Zero/nix-config
```

When `NOUGHTY_CODEX_BYPASS=1` is set (`codex-fenced`), the launcher also passes `-c 'projects={"<cwd>"={trust_level="trusted"}}'` for `pwd -P`. When the launch is inside a linked worktree or subdirectory, the same inline table also holds `"<repo_root>"={trust_level="trusted"}` for the canonical parent of `git rev-parse --path-format=absolute --git-common-dir`. Codex splits a `-c` key on every dot and keeps quote characters, so a `projects."<path>".trust_level` key never matches and the trust prompt still appears.

Codex can append new trust decisions to `config.toml` at runtime. Activation preserves runtime `[projects]` entries while letting declarative `[projects]` entries take precedence.

## File Layout

```text
codex/
├── README.md
└── default.nix          # config.toml, launcher, fenced wrapper, MCP servers

assistants/
├── agents/<name>/
│   ├── prompt.md
│   └── header.toml
├── commands/
│   ├── README.md          # Generated catalogue
│   └── <name>/
│       ├── command.toml
│       └── command.md     # Or command.sops, never both
├── skills/<name>/
│   └── SKILL.md
├── compose.nix
└── default.nix
```

Source for agents, commands, and skills lives under `assistants/`. The assistants mixin writes Codex-ready real files under `~/.codex/` during activation.

## Verification

After changing this module, run:

```bash
python3 home-manager/_mixins/agentic/codex/service-tier.test.py
nixfmt --check home-manager/_mixins/agentic/codex/default.nix
just eval
```

The offline service-tier tests run the launcher's shell body with a fake CLI and temporary home. They check argument order and preserve a saved Fast setting. They do not test upstream request handling or child inheritance.

Useful runtime checks after activation and a fresh Codex restart:

```bash
nix store ping
test -w ~/.cache/nix/fetcher-locks
fence show config
codex-fenced --version
```
