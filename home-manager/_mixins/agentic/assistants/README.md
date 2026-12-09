# AI Agents

Nix composes agents, commands, and skills from one source tree for each enabled Claude Code, OpenCode, Codex, Pi Agent, and Google Antigravity CLI client.

Developer servers keep Pi Agent resources. Claude Code, OpenCode, Codex, and Antigravity resources are emitted only when those clients are enabled.

[Moltis delivery](../moltis/README.md) also supports Martin's Linux and Darwin hosts with the `moltis` tag. Traya replaces Malak as a Moltis host. Normal deployment enables the [Matrix server](../../../../nixos/_mixins/server/private-matrix/README.md) on Malak and provisions its private accounts and room automatically. Moltis uses the fixed room ID and its own SOPS-managed password. The shared room and Martin-only direct messages permit conversation, not tools or private owner context.

Moltis also receives Nix-managed tool instructions from [`../moltis/TOOLS.md`](../moltis/TOOLS.md), with public host and provider facts. Both installed copies use the shared ownership helper. See [tool instructions and ownership](../moltis/README.md#tool-instructions-and-ownership) for editing, migration, and normal-chat reload behaviour. This Markdown source changes no agent or skill metadata, so it needs no catalogue update.

The [20 Workspace skills](gws.md) also require a `developer` user and a `cg` host, matching the `gws` package gate.
Their pinned source, local changes, and refresh procedure are documented separately. [Authentication](../../development/gcloud/README.md) uses the existing Google Cloud project.

The four [Cloudflare skills](cloudflare.md) use the same shared composer and existing client gates.
[Wrangler](../../development/cloudflare/README.md) is available on Martin's developer workstations.
The upstream plugin's authenticated Model Context Protocol (MCP) configuration is not imported.
Separate local runtime wrappers for Wrangler and `cloudflare-api` share a SOPS-managed API token.
Use these wrappers, not direct reads of credential values. See [Cloudflare authentication](cloudflare.md) for scope and runtime behaviour.

The Nix composition is the delivery mechanism, not the strategy. Everything below - the prompt hierarchy, agent specialisation, model selection where pinned, context-efficiency constraints, and orchestration patterns - is a general approach to prompt and context engineering. The portable source uses Markdown prompts with provider-specific headers, and Nix emits each client's native file layout. If you use Claude Code or OpenCode directly, you can recreate any part of this by placing files in the right directories.

### File layout

**Claude Code:**

```
~/.claude/
├── rules/instructions.md          # Global instructions (loaded every session)
├── output-styles/house-style.md   # Communication Rules in the system prompt
├── agents/<name>.md               # Agent definitions (selectable with --agent)
├── commands/<name>.md             # Slash commands (invocable with /<name>)
└── skills/<name>/SKILL.md          # Reference knowledge (loaded contextually)
```

**OpenCode:**

```
~/.config/opencode/
├── AGENTS.md                       # Global instructions + house style (loaded every session)
├── agents/<name>.md               # Agent definitions (selectable with --agent)
├── commands/<name>.md             # Slash commands (invocable with /<name>)
└── skills/<name>/SKILL.md          # Reference knowledge (loaded contextually)
```

**Pi Agent:**

```
~/.pi/agent/
├── AGENTS.md                       # Global instructions + house style (loaded every session)
├── agents/<name>.md                # Subagent definitions for pi-subagents
├── prompts/<name>.md               # Prompt templates (invocable with /<name>)
└── skills/<name>/SKILL.md          # Agent Skills (loaded contextually)
```

Pi Agent resources are rendered here and consumed by `../pi`, which owns the Pi package, runtime wrapper, settings, MCP adapter, subagent extension config, and theme files.

**Antigravity:**

```
~/.gemini/
├── AGENTS.md                       # Global instructions + house style (<= 24 KB cap)
└── config/
    ├── agents/<name>.md            # Subagent definitions (mainAgent: false, subagent: true)
    └── skills/<name>/SKILL.md      # Reusable and command-derived skills (invocable with /<name>)
```

Antigravity resources are gated on `config.agentic.antigravity.enable` and deployed through `ownedFiles` as regular files so Go `os.ReadDir` scans always see regular files, with symlink sidecars for skill `extras`. `../antigravity` owns the wrapped `agy` package, settings, and MCP config.

Every command uses `commands/<name>/command.toml` and exactly one `command.md` or `command.sops`. Agent sources stay in `agents/<name>/prompt.md` and `header.toml`. Other metadata stays in `header.toml`. The composer generates native client files through Home Manager. Agent and command names derive from their directories. Skills declare `[common] name`, which must match the directory. Generated skill files contain YAML frontmatter. Pi, Codex, and Antigravity global instructions are plain Markdown, and Codex agents are TOML.

## Contents

- [Authoring and Validation](#authoring-and-validation)
- [Prompt Hierarchy](#prompt-hierarchy)
- [Global Instructions](#global-instructions)
- [Task Lifecycle](#task-lifecycle)
- [Command catalogue](commands/README.md)
- [Agent catalogue](agents/README.md)
- [Skill catalogue](skills/README.md)
- [Agents](#agents)
- [Model Selection](#model-selection)
- [Platform Delivery](#platform-delivery)
- [Provider Routing](#provider-routing)

---

## Authoring and Validation

Edit shared assistant sources under `home-manager/_mixins/agentic/assistants/`, not installed client files. Treat installed resources as generated outputs, even when they are regular files rather than symlinks. Paths below are relative to this directory unless stated otherwise.

| Change | Source |
| --- | --- |
| Specialist agent | `agents/<agent>/prompt.md` and `header.toml` |
| Command | `commands/<name>/command.toml` and exactly one `command.md` or `command.sops` |
| Reusable skill | `skills/<skill>/SKILL.md`, `header.toml`, and supporting files |
| Shared body text | `fragments/<name>.md`, included with a line that holds only `<!-- include: <name> -->` |
| Global instructions | `instructions/global.md` |
| Communication Rules | `styles/house-style/house-style.md` |
| Metadata validation and projection | `metadata.nix` |
| Discovery and shared composition | `compose.nix` |
| Client delivery and Codex command composition | `default.nix` |
| Moltis instructions, tools, guidelines, heartbeat, identity | `../moltis/*.md` |

- Load the matching `write-assistant`, `write-command`, `write-skill`, or `write-agents-md` skill before changing those artefacts. Keep authoring guidance in those skills, not copied into agent prompts.
- Keep all commands under `commands/<name>/`. Codex commands must avoid reusable skill names because both project into the Codex skills namespace.
- Keep generated launch wrappers out of source prompts, and preserve the composer's worker contract when changing dispatch.
- Keep workflow explanations in documentation, not duplicate inventories. When documentation differs from implementation, verify `compose.nix`, `metadata.nix`, and `default.nix` before changing behaviour.
- The parent `../default.nix` imports agentic mixins, and sibling client modules own runtime configuration. `../pi/default.nix` consumes `agentic.assistants.pi` resources and owns Pi packages, settings, wrappers, and extensions.
- For composition changes, verify all five client outputs, metadata validation, namespace collisions, and caller-context and worker dispatch. Follow the root validation commands, and do not treat `just eval` as proof that every generated output passes.
- For deployment changes, run the temporary-home tests documented in [`owned-files/README.md`](owned-files/README.md). Never run the deployer against the real home directory for tests, and never activate configuration merely to validate prompt changes.

---

## Prompt Hierarchy

Instructions stack in four layers. Each layer narrows scope and increases specificity.

```
instructions/global.md          ← environment constraints, tool preferences, skill references
    └── AGENTS.md / CLAUDE.md   ← project-specific context, conventions, commands
            └── agent prompt    ← specialist persona, expertise, tools, constraints
                    └── command prompt  ← single task, model-neutral on Claude Code, Codex, Pi, and Antigravity
```

**`instructions/global.md`** is the role-neutral foundation for every platform. It sets delegation triggers, fresh-context defaults, trust boundaries, reference-tool preferences, GitHub safety, LSP guidance, file rules, skill references, and the relay rules for artefacts and reports. Full specialist routing and output contracts live in the generated `delegate-task` skill. See [`instructions/README.md`](instructions/README.md) for the research that informs the global rules and the generated skill.

Agent prompts inherit the global constraints and add specialisation. Commands select a specialist only through explicit `[compose] agent`, with no directory inheritance. Maintenance ownership is independent of the selected agent and executing caller, and has no metadata field. `[compose] caller-context = true` preserves the caller's role. Unbound commands run in the caller's context. Claude Code, Codex, Pi, and Antigravity commands use the selected agent's routing defaults for child launches. Caller-context execution never changes the caller's model.

---

## Global Instructions

`instructions/global.md` has no persona. It tells the coordinator to delegate large, parallel, specialist, or review work, and to load `delegate-task` for routing and packets. Workers do not load `delegate-task`.

The coordinator must keep at most twelve workers active across all delegation tools and workflows combined, and wait for capacity before another launch.
This aggregate rule is guidance, not a shared scheduler. Workers cannot launch agents.

| Client | Native limit | Scope |
| --- | --- | --- |
| Claude Code | `CLAUDE_CODE_MAX_CONCURRENT_SUBAGENTS = "12"` | Concurrent subagents, with spawn depth one. No total-spawn setting is configured. |
| Codex | `agents.max_concurrent_threads_per_session = 12` | Open child threads per session, not only active workers. `agents.max_depth` does not limit V2 models, so depth one relies on the worker contract and a `PreToolUse` hook that denies `spawn_agent` inside a sub-agent. |
| Pi | `maxConcurrent = 12`, `maxConcurrentForeground = 12` | Separate direct pools, with depth one. Each workflow has a separate twelve-call active limit and the native 1000-call total cap. |
| OpenCode | No supported native worker concurrency setting | Shared aggregate guidance applies. Specialist `subagent` access remains denied. |
| Antigravity | No supported native worker concurrency setting | Shared aggregate guidance applies. Specialists project `mainAgent: false` and `subagent: true`. |

Native CPU capacity can lower Pi workflow concurrency. Claude Code's parallel tool scheduler remains unchanged because it is separate from worker concurrency.

### Agent Tripwire

`styles/house-style/house-style.md` is the canonical Communication Rules source. It carries no frontmatter, so every consumer reads the same body verbatim. Global instructions, agents, commands, and skills refer to the rules by name instead of carrying copied rule text.

Each platform takes the body through its own system-prompt channel:

| Platform    | Carrier                                                              |
| ----------- | -------------------------------------------------------------------- |
| Claude Code | Output style at `~/.claude/output-styles/house-style.md`, selected by `outputStyle = "house-style"` with `keep-coding-instructions: true` |
| Codex       | `developer_instructions` in `config.toml`, injected at the developer role; the built-in coding prompt is kept |
| OpenCode    | Appended to the global instructions in `AGENTS.md`                   |
| Pi Agent    | Appended to the global instructions in `AGENTS.md`                   |
| Antigravity | Appended to the global instructions in `~/.gemini/AGENTS.md` (checked against the 24,000-byte single-file rule cap) |

`skills/communication-rules/SKILL.md` contains the checked-in skill body. `compose.nix` adds native frontmatter and checks that the body matches the house style during evaluation. The skill stays for command-driven reinforcement and for surfaces with no system-prompt access, such as Codex Cloud. The `delegate-task` packet tells every worker to load it.

The `hooks/communication-rules` mixin reads the style body directly and writes it to `~/.config/agent-communication-rules/communication-rules.md` with the shared scanner assets. Do not copy the rules into platform modules. Runtime feedback names the rule and location without repeating the full body on each tool call.

Agent Tripwire gives advisory feedback on newly authored prose. It leaves reads and incoming results outside style checks. Code, commands, identifiers, URLs, quotations, licences, templates, and imported artefacts stay exact. Unknown provenance means no style decision.

Style feedback never denies a tool, changes its inputs or results, blocks stopping, or starts a correction-only turn. Feedback is compact and deduplicated, with at most one notice per turn. Checker, extraction, and state errors fail open. Tool authorisation and security checks remain separate and authoritative.

### Session Priming

In Codex CLI, use `$ready` for the session command below. Claude Code, OpenCode, Pi, and Antigravity use `/ready`.

Every session begins with `/ready We are going to <broad activity description>`. This is a step-back prompt ([Zheng et al., 2023](https://arxiv.org/abs/2310.06117)) - an abstraction-first technique that weights the model's attention toward the relevant domain before specifics arrive. The description stays deliberately vague ("document my MCP configuration", not "write a README for the assistants directory") so the model activates broad domain knowledge rather than narrowing prematurely. Detailed instructions follow in subsequent messages once the model's attention is oriented.

### Context-Efficient Orchestration

Parent context is permanent and finite. Specialist context windows are ephemeral. Protect the parent window by using fresh context for file reads, code search, web research, implementation, audits, and other tool-heavy work. Fork only when the user explicitly requires it or when the parent transcript is essential.

When the coordinator lacks context, it delegates discovery instead of researching first. `delegate-task` owns routing, delegation depth, waiting and teardown, packet fields, the response contract, fresh-context rule, and relay policy. Nix work routes to Donatello with the `nix` skill.

### Response Discipline

The house style owns response discipline, every platform carries it in the system prompt, and the hooks give advisory feedback. The parent relays an artefact verbatim and never summarises it in place. The parent delivers a report as the answer plus the recommendations, and a long report goes to a file under the `review-report-path` convention, returned as the conclusion plus the path. The parent intervenes only for safety.

### Command workflows

The generated [command catalogue](commands/README.md) lists descriptions, associated agents, client entry behaviour, and public or secret sources. The [agent catalogue](agents/README.md) lists agents and model defaults. The [skill catalogue](skills/README.md) lists reusable skills, including conditional sources. A catalogue entry does not prove installation on a host.

After additions, removals, metadata changes, or routing changes, run `just update-assistant-catalogue`, then `just check-assistant-catalogue`. These shared recipes update and check all three catalogues. Edit the source metadata, not generated rows. Never decrypt bodies for catalogue generation.

The `review-code` skill is the single entry point for code review. It takes a target and the optional `as <lens>`, `with <agent>`, and `again` arguments. It supports direct worker mode and coordinator mode. Coordinator mode retains fan-out, delegation of a complete review to one Donatello worker, and selective verification. Only the coordinator runs `with <agent>`, because the worker guard blocks workers from starting agent command-line interfaces. The `again` follow-up review keeps its prior-report and response-delta scope. A complete-review worker allocates one exclusive report run when none is supplied. Review-lane workers reuse their parent's paths.

`make-commit`, `make-pr`, `draft-commit-message`, and `draft-pr-message` run in the caller's context and inherit the caller's model. Only the coordinator can delegate a commit to Garfield for a large staged diff that the session did not author.

`make-pr` returns as soon as it verifies the pull request URL. It never starts `babysit-pr`. On owned, managed, and Chainguard repositories, it prints `/babysit-pr <url>` as the next action. It asks no ownership question, and handles an unknown owner as a community repository. The receiving repository decides, not a fork, email address, or write permission. The shared classification policy lives in [fragments/repository-classification.md](fragments/repository-classification.md), which both `make-pr` and `babysit-pr` include at build time.

Babysitting starts only when the user invokes `babysit-pr`. It preserves clean-tree, author, draft, and work-signing checks. Flake filing requires an existing tracker project. These are prompt instructions, not a runtime guarantee that every model follows the workflow.

Babysitting normally ends at verified merge or exhaustion of one run: 16 shifts or eight hours, whichever comes first. Ready PRs remain `ready-awaiting-merge`. Corrective phases return to the next available shift without renewing the budget. Idle shifts count, and every phase shares the absolute run deadline. Safety failures and missing monitoring capability are blocked outcomes, not success. User stops and closed-unmerged PRs are cancelled outcomes.

Continuous monitoring needs a verified native notification or blocking watch for reviews, approvals, head changes, checks, and merge state. When installed, `gh-pr-watch` provides a bounded native `watch` session through a PTY. A CI watch alone does not provide that coverage. Without a suitable facility, the command checkpoints counters, deadlines, head, and watcher identifiers, and reports that no background monitoring continues. Resumption preserves the existing budget. Prompt delivery does not install the helper, supply a durable scheduler, or guarantee monitoring after interruption.

---

## Task Lifecycle

Four commands and one skill share one noun. The vocabulary is strict:

- **Task** - a durable, tracked work item: a Linear issue, a GitHub issue on a GitHub Project, or a local markdown file. The `task-mechanics` skill resolves which one from the input and maps the shared status, type, priority, estimate, parent, and branch-link roles onto that tracker, so every command below speaks in roles and never names a tracker mechanic.
- **Plan** - ephemeral, and outside any project tree.
- **Phase** - a unit of work inside a plan.

| Step | Capability       | Form    | Purpose                                                                  |
| ---- | ---------------- | ------- | ------------------------------------------------------------------------ |
| 1    | `create-task`    | Command | File the session outcome as a task, or a parent wrapping children        |
| 2    | `research-task`  | Skill   | Research a task and its linked work, and synthesise one cited analysis   |
| 3    | `update-task`    | Command | Fold session decisions into the task so it stays the source of truth     |
| 4    | `review-task`    | Command | Judge whether a task is ready to implement, and what must change first   |
| 5    | `implement-task` | Command | Take the task through to implemented, validated, committed work          |

`create-plan` writes to `${TMPDIR:-/tmp}/agent-plans/<key>/plan.md`, outside any project tree. A plan exists only while one task is implemented. It is never committed and is discarded afterwards. The durable record is the task, not the plan.

The `create-project` command and `draft-project-description` skill write the project the tasks live in, and sit outside the lifecycle. They take a project, not a task, so they carry no step number and no place in the run order.

### Orchestration

`triage-tasks` orchestrates steps 2 and 3 over the Triage queue, so it carries no step number of its own. It is Linear-only, as are the `work-order-*` and `weekly-update` commands, because GitHub Projects has no Triage queue, cycles, documents, or status updates. By default it finds every Linear issue waiting in Triage; given one or more issue keys, it takes those as the queue instead. It reports the batch, then spawns one fresh worker per issue that applies the `research-task` skill and then runs `update-task` in a single context. `update-task` promotes each issue to Backlog, so the queue clears itself and a re-run picks up only what is new or what failed.

`implement-task` orchestrates and never implements. It accepts a single task, or a parent task wrapping children, and takes the run order from the parent's dependency-ordered `Child issues` list. The coordinator alone dispatches this command's work: it launches one fresh planning worker per task, then one fresh implementation worker per phase in dependency order. Every worker returns directly to its parent and never launches another agent.

Validation is inline. Each task's changed files are checked against the task's `Acceptance criteria` before that task is committed.

`implement-task` reuses the checked-out branch, or opens one linked to the task as the `task-mechanics` skill describes: a bare lowercased issue key such as `ful-123` for Linear, or `gh issue develop` for a GitHub Project. It commits once per task with a `Refs:` footer, and stops. It never opens or drafts a pull request; run `make-pr` yourself. Linear auto-closes the issue when a merged pull request's branch name contains its key. GitHub closes the issue through the `Closes #<n>` line that `make-pr` writes.

---

## Agents

Use the [agent catalogue](agents/README.md) for agent descriptions and model defaults. Use the [command catalogue](commands/README.md) for command associations and client entry behaviour.

### Prompt authoring

Rosey applies the four `write-*` skills to agent prompts, skills, commands, and project instructions. The skills own authoring guidance, and `instructions/global.md` owns delegation policy. See [`agents/rosey/README.md`](agents/rosey/README.md) for the research behind this approach.

Prompt engineering rules:

- Imperatives over explanations - "Focus on X" not "You should focus on X"
- Constraints over descriptions - say what to do and not do
- Decision criteria over vague terms - "files changed in last 5 commits" not "recently modified"
- Examples only when essential - subjective style, judgment calls, complex formats

Prompt constraints:

- 500-800 tokens per agent prompt, 1,200 max for prompts with examples
- OpenCode direct startup should stay near the measured floor: about 15K tokens with MCPs disabled
- `/ready` should stay close to direct startup, about 16K today, without eager-loading `delegate-task`
- Delegated sessions around 17K-18K are acceptable today because loading `delegate-task` adds about 2K tokens

The older under-10K target remains useful as compliance evidence, not as the OpenCode startup baseline. The controllable costs discussed so far are repo `AGENTS.md` at about 1.7K tokens, `instructions/global.md` at about 0.6K, and generated `delegate-task` at about +2K. Context7 and Exa MCPs stay enabled in the normal setup; the quoted baseline excludes MCPs to isolate assistant and repo guidance. Reduce `delegate-task` and always-listed skill or agent metadata before chasing a 10K total that the platform floor already exceeds.

Compact, stable system prompts preserve Claude prompt-cache hits; bloated or variable prompt prefixes defeat caching. Rosey's `update-assistant` command removes ineffective patterns while preserving output templates, few-shot examples, decision criteria, explicit constraints, tool-specific guidance, and numeric limits.

---

## Model Selection

Agents without routing defaults inherit the model selected in the coding tool. The [agent catalogue](agents/README.md) lists current defaults from `header.toml`. Defaults do not guarantee the model for every invocation. Client entry behaviour and explicit overrides determine whether a route applies.

Agent `header.toml` files are the sole routing default source for Claude Code, Codex, Pi, and Antigravity. Commands and ordinary skills remain model-neutral. Explicit launch-time child model, thinking, or effort overrides remain supported. Caller-context commands never change the caller's model, whether or not they have an agent binding. The `make-commit` and `make-pr` commands retain the caller's model.

The [OpenCode router](../opencode/README.md#provider-routing) installs whenever OpenCode is enabled. Missing provider routes retain native behaviour. Existing OpenCode command model metadata remains supported. OpenCode's direct slash commands use native agent binding. Do not assume that binding uses the router, which applies only to direct-root native subagent children.

---

## Platform Delivery

`compose.nix` reads `command.toml` for each command and `header.toml` for each agent, skill, or instruction source. It projects metadata into each client's native format.

OpenCode receives native V2 metadata. The projection converts source aliases `prompt`, `disable`, `permission`, and `options` to their native fields. Command `[opencode]` tables cannot set `subtask` or `subagent`. Use `compose.agent` for a fresh subagent or `caller-context` to keep the caller.
Permission maps retain their generated key order, with native permission arrays appended unchanged. Worker `task` denies become `subagent` denies.
Use `routing.opencode.variant` with a model to emit `provider/model#variant`. OpenCode loads an agent's Markdown body as its `system` prompt.
V2 does not run language servers. OpenCode users must run the installed `semgrep` command through the existing `semgrep` skill for security checks.

| Table | Purpose |
| --- | --- |
| `[common]` | Shared description and argument hint. Skills also declare `name`, optional `license`, `compatibility`, and `metadata`. |
| `[claude]`, `[opencode]`, `[codex]`, `[pi]`, `[antigravity]` | Native non-model fields, such as permissions, tools, and context settings. |
| `[compose]` | Repository agent binding through `agent`, or caller-context execution through `caller-context = true`. |
| `[compose.coordinator]` | Optional `before-launch` and `after-return` prose for launch wrappers, not native metadata. |
| `[routing.claude]`, `[routing.codex]` | Agent model and effort defaults. |
| `[routing.antigravity]` | Agent model tier defaults: `inherit`, `flash_lite`, `flash`, or `pro`. |
| `[routing.opencode]` | Existing native agent and command model metadata. |
| `[routing.opencode.providers.<inference-provider>]` | Agent-only exact model routes, with an optional model `variant`, for the local OpenCode plugin. These fields never enter native headers. |
| `[routing.pi.<inference-provider>]` | Agent model and thinking defaults for the exact inference provider. |

Common hints apply to Claude Code, OpenCode, and Pi. Codex and Antigravity command-derived skills omit `argument-hint`. Provider-specific hints preserve differences in presence or value. Missing tables mean no overrides, not disabled output. Omit unset values because TOML has no null.

Non-empty command or skill routing for Claude Code, Codex, Pi, or Antigravity fails evaluation. Ordinary OpenCode skill routing remains rejected. OpenCode command model metadata remains supported. Put shared workflow defaults in the selected agent's `header.toml`.

Keep agent bodies in `prompt.md`. Use `commands/<name>/command.toml` and exactly one `command.md` or `command.sops` for each command. Keep skill bodies in frontmatter-free `SKILL.md`, including nested API skills. The composer rebuilds native frontmatter for each client. Encrypted `SKILL.sops` files remain complete native skills.

Retired provider headers are removed. Retired `description.txt` files remain in the repository but are not consumed. Edit `command.toml` for command metadata and `header.toml` for other live metadata.

Put text that several bodies share in `fragments/<name>.md`, a kebab-case Markdown file with no frontmatter. A `command.md` or `prompt.md` line that holds only `<!-- include: <name> -->` becomes that fragment's text in every client's output, so agents need no run-time read. An unknown fragment name fails evaluation. Encrypted `.sops` bodies do not support includes.

Claude Code agent prompts end with the house style, as Pi and Antigravity prompts do.

Pi composition routes through `compose.composeAgentFromPrompt "pi"` and `compose.composeCommandFromPrompt "pi"`. Antigravity agent composition routes through `compose.composeAgentFromPrompt "antigravity"`, appending the worker contract, shared safety rules, and house style. Every Antigravity agent gets a default `tools` list from `metadata.nix`, and a header `[antigravity] tools` overrides it. The list omits `invoke_subagent`, `define_subagent` and `manage_subagents`, so depth one is a hard limit. The runtime adds MCP tools on its own. A wrong tool name fails executor start-up. The composer shares the launch wrapper across public and encrypted commands. Codex uses a `spawn_agent` wrapper around command-derived skills, and Antigravity uses an `invoke_subagent` wrapper (`TypeName` and `Workspace: "inherit"`).

Generated child tasks carry a shared worker contract. Pi and Antigravity agent prompts already carry it, so their launch wrappers omit it. Workers complete assigned work directly, launch no agents, and return to the parent. They follow nested workflow bodies without executing generated launch wrappers. If more specialist work is necessary, they return a bounded request after completing independent assigned work. The coordinator dispatches that work and continues the original task.

Launch wrappers require a bounded packet with scope, exact arguments, existing authority, stop condition, validation, and output. Claude Code uses the Agent tool wrapper for agent-bound commands. OpenCode native subagent bodies carry the contract. The Codex and Antigravity wrappers grant spawn authority only to the coordinator that invoked the command.

Command-specific coordinator guidance lives in `command.toml`. See [Coordinator guidance](skills/write-command/SKILL.md#coordinator-guidance) for the schema, wrapper placement, bypass rules, and OpenCode limits.

### Caller-context commands

Set `[compose] caller-context = true` to preserve the caller's role by suppressing generated specialist dispatch and persona insertion. The default is `false`, which does not guarantee child execution. This switch takes precedence over agent bindings for plaintext and encrypted commands. It is repository metadata, not native Pi configuration. It grants no coordinator authority and does not make a parent-linked session top-level. Metadata validation rejects the old `root` key.

| Client | Output for `caller-context = true` |
| --- | --- |
| Claude Code | No Agent tool wrapper, or native `agent` and `context` overrides. |
| OpenCode | No `agent` binding and `subagent: false`, so the caller retains its agent and permissions. |
| Pi | Command body without a subagent launch wrapper. |
| Codex | Command body without `spawn_agent`. |
| Antigravity | Command body without `invoke_subagent`. |

Caller-context commands retain the caller's model. Claude Code, Codex, Pi, and Antigravity reject non-empty command routing in all execution modes. Codex and Antigravity launch the selected agent role without a command-specific role. OpenCode provider routes apply only to direct-root native subagent children.

### Codex command policy

Codex CLI invokes generated commands with `$name` or the `/skills` picker. Custom `/name` commands are unsupported. The model can also invoke any generated command, so commands get no `agents/openai.yaml` companion. Antigravity command skills omit `disable-model-invocation`. Ordinary skill companion policy belongs under `[codex.policy]`. Ordinary reusable skills retain their existing policies.

User invocation and workflow composition are separate. A nested `$child` reference does not invoke a command. Load its generated `SKILL.md` from the configured Codex skills root, then pass the arguments, authority, and return contract explicitly. The root follows `home.preferXdgDirectories`: `~/.codex/skills` or `${XDG_CONFIG_HOME}/codex/skills`.

The calling workflow must name the executor: the current agent or a specialist dispatched by the coordinator. Same-context reuse must explicitly bypass the child's launch wrapper. Workers never launch another specialist. See [Codex command skills](../codex/README.md#command-skills) for the invocation examples.

### Pi headers

Agent-bound Pi commands launch a fresh worker. Use `[compose] caller-context = true` for caller-context execution across all clients, in plaintext and encrypted commands.

`[pi]` holds native fields such as `tools`, `max_turns`, `persist_session`, and `run_in_background`.
Tintinweb defaults are `prompt_mode: replace`, `extensions: true`, `skills: true`, and `isolated: false`.
The Pi composer adds the worker contract, shared safety rules, and house style without changing specialist source bodies or other clients.
Agent headers omit `inherit_context`. The launch wrapper and `delegate-task` set it to `false`, so workers start with fresh context. The global `maxSubagentDepth: 1` prevents nested delegation.

OpenCode `permissions` headers are not mapped to Pi. Pi supports an explicit `tools` allowlist for subagents, but OpenCode's allow/deny permission model is not equivalent.

### Provider routing

Pi routes subagents through inference-provider tables in each agent's `header.toml`. See the [agent catalogue](agents/README.md) for the current agent routes.

The inference-provider name must match Pi exactly, including hyphens. The default provider is `openai-codex`. OpenAI Codex routes use `openai-codex`, not `openai`.

`thinking` accepts `off`, `minimal`, `low`, `medium`, `high`, `xhigh`, or `max`. Invalid values fail evaluation. The runtime also checks that the selected model supports the thinking level.

`Agent` receives `model: provider/modelId` and a separate `thinking` field. Workflow children receive `model` and `effort`.
A thinking-only entry reuses the active session model ID. Model and effort pins are independent. An omitted table preserves session inheritance.

Pi's global `defaultThinkingLevel = "medium"` and `defaultModel = "gpt-6.2-sol"`
set the session default for the unnamed global prompt. Agents that omit a
header do not fall back to them per-agent; they inherit whatever model the
session is running.

Pi routes only new named children through `agents.json` and `thinking.json`, using the exact active provider. Without an agent route for that provider, native fallback applies. Explicit launch-time child overrides take precedence over generated defaults. Root `--model` and user model selections do not suppress named agent routes.

Commands, direct skill invocations, and supporting skill reads never change the caller's model or thinking. `routeInvocation` and `provider-router:invoke` remain no-ops for display compatibility. The router no longer supports custom `command` or `directSkill` child fields.

Generated Pi agent headers leave native model and thinking pins unset. Separately installed native agent pins can take precedence over routed `Agent` arguments. See the runtime reference for native priority rules.

Runtime behaviour lives in
[`../pi/extensions/provider-router/README.md`](../pi/extensions/provider-router/README.md).

### Prompt vs skill argument semantics

Pi exposes two surfaces that can take user input, and they handle arguments differently.

**Prompts** (`/<cmd>`) substitute placeholders inside the prompt body. The Pi-native syntax is `$1`, `$2`, `$@`, `$ARGUMENTS`, `${@:N}`, `${@:N:L}`. A prompt template that says "Review the plan at $1" receives the plan path as `$1` at invocation. This is the same syntax bash uses for positional parameters.

**Skills** (`/skill:<name>`) do not substitute. Trailing arguments after the skill invocation become a follow-up `User:` message appended after the skill body. A skill is reference content the model loads for context; trailing args are the user request that follows.

This split keeps the surfaces semantically clean: prompts take inputs, skills provide guidance. `argument-hint` in `[common]` or `[pi]` documents the expected positional arguments for prompt autocomplete; skills carry no equivalent because they do not pattern-match arguments.

| Platform    | Agents                                 | Commands                                  | Global rules                      | Skills                                 |
| ----------- | -------------------------------------- | ----------------------------------------- | --------------------------------- | -------------------------------------- |
| Claude Code | `~/.claude/agents/*.md`                | `~/.claude/commands/*.md`                 | `~/.claude/rules/instructions.md` | `~/.claude/skills/*/SKILL.md`          |
| OpenCode    | `~/.config/opencode/agents/*.md`       | `~/.config/opencode/commands/*.md`        | `~/.config/opencode/AGENTS.md`    | `~/.config/opencode/skills/*/SKILL.md` |
| Codex       | `~/.config/codex/agents/*.toml`        | `~/.config/codex/skills/*/SKILL.md`       | `~/.config/codex/AGENTS.md`       | `~/.config/codex/skills/*/SKILL.md`    |
| Pi Agent    | `~/.pi/agent/agents/*.md`              | `~/.pi/agent/prompts/*.md`                | `~/.pi/agent/AGENTS.md`           | `~/.pi/agent/skills/*/SKILL.md`        |
| Antigravity | `~/.gemini/config/agents/*.md`         | `~/.gemini/config/skills/*/SKILL.md`      | `~/.gemini/AGENTS.md`             | `~/.gemini/config/skills/*/SKILL.md`   |

### Secret prompts

A few command and skill bodies must not enter git or the Nix store. Those directories ship a marker file instead of the plaintext: `command.sops` for a command, `SKILL.sops` for a skill. The marker holds one thing, the name of a top-level key in `secrets/assistant-prompts.yaml` whose value is the body. A secret skill's supporting files follow the same convention under the general rule that any `<name>.sops` marker renders to `<name>`, so `references/cycle-mechanics.md.sops` renders to `references/cycle-mechanics.md`; `SKILL.sops` and `command.sops` are the two fixed, named exceptions to that rule.

`compose.nix` detects the marker and composes the file with a sops placeholder where the body belongs. Claude Code, OpenCode, and Pi use helper-owned links to private sops templates. Antigravity writes regular files from private sops templates so Go `os.ReadDir` scans discover them. Codex receives regular files that combine the generated prefix with the decrypted body. Activation checks the refreshed secret sources before the helper writes client files. Plaintext stays outside the Nix store.

A directory holding both the marker and its plaintext counterpart fails evaluation, so the two can never drift apart.

Command `command.toml` and skill `header.toml` files stay plaintext and are composed normally. Keep them free of whatever the encrypted body protects.

### Activation ownership and cleanup

The shared helper updates generated Codex and Antigravity files and custom links that Home Manager does not own. It records ownership in `${XDG_STATE_HOME:-$HOME/.local/state}/agentic/assistants/manifest.json`.

The private manifest stores file hashes, link targets, helper-created directories, and completed one-off retirements. It stores no file bodies or secret history.

| Destination state | Activation action |
| --- | --- |
| Unchanged owned output remains in the configuration | Replace it with the new output. |
| Unchanged owned output leaves the configuration | Remove that exact file or link. |
| Modified former output leaves the configuration | Preserve it and stop tracking it. |
| Unknown or modified path conflicts with a desired output | Stop before helper writes and report the path. |
| Unrelated manual file, plugin, or backup | Leave it untouched. |

Review each reported conflict before the next activation. Keep local changes outside generated destinations. Do not remove the manifest to bypass a conflict.

Cleanup still runs when a client is disabled. It removes only unchanged recorded outputs and empty directories that the helper created, not whole client trees.

On the first migration, activation reads the previous immutable generation and sops records to establish ownership. It never executes an old activation script. Unverified files remain outside ownership.

If the Home Manager `current-home` link is missing, migration cannot locate the previous generation. A failed activation can also advance the profile to a generation that no longer contains the legacy writers. Neither case proves that existing files are user changes.

Select the previous legacy generation from the retained Home Manager profiles. Set `ASSISTANT_OWNERSHIP_GENERATION` to its absolute path for one activation. This variable overrides the automatic previous-generation reference. It does not change Home Manager's profile or rollback selection. Migration still requires exact file contents or link targets. Existing ownership records take precedence.

For example, if generation 90 is the verified legacy generation, use:

```console
ASSISTANT_OWNERSHIP_GENERATION="$HOME/.local/state/nix/profiles/home-manager-90-link" just switch-home
```

Use a configuration that includes this recovery variable. Do not select an arbitrary generation or remove the ownership manifest. Recovery preserves verified bootstrap records across activation retries.

Activation preserves unmanaged files, including `~/.pi/agent/agents/traya.md`. The Tintinweb migration removes the former one-off retirement request.

Activation captures migration evidence before the final secret refresh. The helper then checks every required source and stages regular-file content before it changes client destinations. A caught apply failure restores the helper's previous files and links. The manifest changes only after successful application.

This transaction does not include public Home Manager links, the sops refresh, or other activation steps. File replacement is atomic per file, not across the whole activation after a machine crash.

Old unverified MCP backups and Nix rollback generations remain outside this cleanup. See [the helper README](owned-files/README.md) for safe tests.

### Skills

Shared skills provide background knowledge and reference material. Most are sourced from `skills/*/SKILL.md`. `compose.nix` generates the `delegate-task` body from the agent registry and reads its `header.toml` for metadata, ignoring any static body. The `communication-rules` body is checked in at `skills/communication-rules/SKILL.md`. An equality guard checks that its body matches the house style during evaluation.

Use the generated [skill catalogue](skills/README.md) for descriptions and source details, including conditional skills. Listing a conditional skill does not install it or bypass its delivery gates. See [Workspace skills](gws.md) for their source and refresh procedure.

### TUI Design import and refresh

The approved source for `skills/tui-design/` is
[`gfargo/tui-design-skill` v1.7.2](https://github.com/gfargo/tui-design-skill/tree/f8eab1afba9f545fbb3969d01ba54e8f6aceac4d/plugins/tui-design/skills/tui-design).
Keep the upstream guidance and all eight references. Copy the root `LICENSE` without changes.
Do not import installers, npm packaging, plugin manifests, or evaluation tools.

Local adaptations cover composer metadata and house-style prose in the description, body, and all eight references.
They also include contents lists, optional `vhs-cli-demos` guidance, and reference paths relative to the skill root.
Keep technical sections, code examples, identifiers, and reference links during prose changes.
Move upstream `name` into `[common]` in `header.toml`, with `license = "MIT"`.
Record prose adaptations in the provenance.
Record `version`, `upstream`, `revision`, `source`, and `local-changes` under `[common.metadata]`.
Move the upstream `agents/openai.yaml` interface fields into `[codex.interface]`. Do not copy that YAML file.
Keep `SKILL.md` body-only. The absent `vhs-cli-demos` skill must not block design work or trigger installation.
Preserve automatic discovery and all client gates, including the Moltis gate. No package or registration change is required.

For each manual refresh:

1. Select a full upstream commit and verify the release tag against that commit.
2. Fetch the skill files and root licence through `gh-api-safe`, with `?ref=<commit>` on each contents request.
3. Compare the fetched files with the local import before replacement. Never execute upstream scripts.
4. Import the body and eight references, then reapply the local prose and metadata adaptations above.
5. Update the provenance fields and check every local file reference from the skill root.
6. Compare the licence byte-for-byte with the pinned source. Check technical sections, code examples, and identifiers against upstream.
7. Run `just update-assistant-catalogue`, then `just check-assistant-catalogue` and `git diff --check`.
8. Check the generated skills for Claude Code, Codex, OpenCode, Pi, Antigravity, and gated Moltis without activation.

Description checks: a Ratatui dashboard request loads this skill. A browser UI request does not.
An architecture diagram request uses `diagram-design` instead.

### Vendored Diagram Design

`skills/diagram-design/` contains the complete upstream skill from
[`cathrynlavery/diagram-design`](https://github.com/cathrynlavery/diagram-design/tree/8d8b2993ee2256ee7dfc0eeb3b5713aba3b60792/skills/diagram-design).
The pinned commit is `8d8b2993ee2256ee7dfc0eeb3b5713aba3b60792`.
The import preserves all upstream assets, references, and four Python scripts at their original relative paths.
Imported CRLF files use LF line endings. Trailing whitespace is removed, with Markdown hard breaks preserved as backslashes.
The local `scripts/resolve_profile.py` adds read-only preference resolution.
`LICENSE` and `THIRD_PARTY_LICENSES.md` are unchanged copies from the upstream repository root.
Paths in the third-party notices refer to the upstream repository layout, not this installation.

Upstream plugin manifests, commands, maintainer scripts, and website screenshots are not part of the skill import.
The composer discovers the skill without registration and generates Claude Code, Codex, OpenCode, Pi, and Antigravity output.
`header.toml` holds the description, licence, upstream version, source path, commit, and local-change summary.
The source `SKILL.md` has no frontmatter.

The assistant module supplies `pkgs.python3` when any supported client is enabled, including Pi on developer servers.
The import helpers and mandatory self-check use only the Python standard library.
The self-check keeps its invoked path so that symlinked scripts can find the adjacent motion template.
The local formatter also formats that script. The other three scripts remain byte-for-byte upstream copies.
Playwright and Chromium remain optional for PNG export. This integration adds neither dependency and runs no installation workflow.
Default templates load Google Fonts over the network. Offline fallback fonts can change layout, and exact brand matching needs rendered verification.

Installed files are read-only. Custom guides use `~/.diagram-design/profiles/<slug>.md`.
The marker contains only `profile: <slug>`. The reserved `default` reads the installed guide directly, without an external snapshot.
Onboarding, save, load, switch, update, and reset never write into the installation.
Marker changes and profile replacement require consent. Diagrams and exports belong in a user-approved output directory.

#### User default and paired profile

For Martin, Home Manager manages these individual read-only files on all hosts that import the assistant module:

- `~/.diagram-design/profiles/catppuccin-blue.md`, a complete paired style guide.
- `~/.diagram-design/preferences`, containing exactly `profile: catppuccin-blue` and one final newline.

The profile directory remains writable for other named profiles. Do not replace the directory or edit managed symlinks.
Change the managed preference in `default.nix`, or copy the profile to a new slug for customisation.
`diagram-profiles/catppuccin-blue.md` is the source template. Home Manager substitutes both flavours from `lib/catppuccin-palette.json`.
The shared `catppuccinPalette` argument contains only Mocha, so the template uses the existing full palette data instead.
The colour roles match the official Catppuccin palette and style guide. Tint opacities are local design choices.

Resolution order is explicit request, project `.diagram-design`, user `preferences`, then the existing setup gate.
Both selectors accept only `profile: <slug>`. An explicit request does not persist without consent.
Invalid selectors produce a warning and permit the next source. Unreadable selectors and missing selected profiles stop generation.
The reserved `default` always selects the installed guide, even when an external `default.md` exists.
Use light by default and dark only on explicit request. The paired modes use Latte and Mocha with blue accents.
No automatic theme detection or persistent mode setting is added. The terminal variant keeps its separate palette and typography.

The skill requires replacements in generated CSS, SVG attributes, arrowheads, cards, and masks, not only CSS variables.
Upstream templates remain unchanged. Run the focused checks without activation:

```sh
python3 -m unittest discover -s home-manager/_mixins/agentic/assistants/tests -p test_diagram_profiles.py
```

#### Refresh

1. Select an upstream commit.
2. Download `https://codeload.github.com/cathrynlavery/diagram-design/tar.gz/<commit>` into a separate temporary directory.
3. Compare `skills/diagram-design/` and the two root licence files with the current import before replacement.
4. Import the complete upstream skill tree mechanically, preserving file bytes and relative paths. Do not run upstream installation scripts.
5. Move upstream frontmatter into `header.toml` and update its provenance fields.
6. Reapply local changes in `SKILL.md`, `references/profiles.md`, `references/onboarding.md`, `references/style-guide.md`, and `references/export.md`.
   Keep `scripts/self_check.py` compatible with symlinked script files through `Path(__file__).absolute()`, not `resolve()`.
7. Preserve slug and marker validation, overwrite consent, external profile storage, the read-only default, and optional browser requirements.
   Preserve `scripts/resolve_profile.py`, user preference precedence, safe writes, explicit modes, and generated colour replacement rules.
   Keep `diagram-profiles/catppuccin-blue.md` and its Home Manager deployment outside the upstream replacement.
   Recheck both flavours against the official palette when palette data changes, then run `test_diagram_profiles.py`.
8. Normalise imported CRLF files to LF and remove trailing whitespace, preserving Markdown hard breaks as backslashes.
   Check every relative reference and compare unchanged files byte-for-byte against the selected archive after this whitespace normalisation.
9. Run the bundled self-check on a safe HTML fixture, the assistant tests, and `just eval` before activation.

Description checks: an architecture diagram request loads this skill. A plain-text diagram request does not. A general UI design request uses another capability.
