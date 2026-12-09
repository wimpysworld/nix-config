# OpenCode V2 module

Home Manager installs OpenCode V2 on non-server hosts by default. Servers need an explicit `programs.opencode.enable` setting.

The [assistants module](../assistants/README.md) supplies shared agents, commands, skills, and global instructions. This module owns the launcher, native settings, terminal settings, and local plugins.

## Package and configuration

The module selects `inputs.llm-agents.packages.${system}.opencode2`. The current pin is `2.3.2`. The public command remains `opencode`, including for editors and Herdr. Nix owns updates, so native automatic updates are disabled.

Server settings use native V2 fields in `opencode.json`. Terminal settings use `cli.json`, with native keybinding names and the built-in Catppuccin themes. The V1 Catppuccin generator is disabled. Linux hosts also receive the matching Herdr terminal plugin.

No local model allowlist filters the catalogue. The default model is `opencode/glm-5.3-flash`, served through the pay-as-you-go OpenCode Zen provider. The configuration gives the built-in OpenCode Go provider no API key.

The Google provider explicitly registers `gemini-4-hydrogen`, `gemini-4-neon`, and `gemini-4-carbon`, so their availability does not depend on catalogue downloads. All three Gemini 4 entries default to medium thinking and expose low, medium, and high variants, text and image input, and text output.

Neon and Hydrogen have a 1,048,576-token context and a 65,536-token output limit. Neon's output limit includes thinking. Its input/output/cache-read prices are 3/15/0.15 USD per million tokens. Implicit caching requires the paid Gemini Developer API. The registration does not enable explicit cache writes. Carbon retains its 32,768-token output limit and promotional prices of 2/10/0.10 USD per million tokens until 30 November 2026.

Hosts with the `cg` tag use only models that are approved for work. Their default model and primary `build` agent use `google/gemini-4-neon#medium`. Shared specialist routes select Neon at high thinking. The built-in `title` and `compaction` agents use `google/gemini-4-hydrogen#medium`. V2 has no `small_model` field, so these auxiliary models use native agent settings. `provider.use` deny policies remove the `opencode` and `opencode-go` providers from these hosts. These policies are the V2 form of `disabled_providers`.

Personal hosts retain the GLM default and native auxiliary model selection. A manual switch to Neon uses its medium default, matching Pi, Moltis main, and work hosts. Shared specialist routes still select Neon at high thinking. V2 has no conditional per-model effort override on its primary agent.

OpenCode 2.3.2 natively resolves `gpt-6.2-astra`, `gpt-6.2-sol`, `gpt-6.1-terra`, and `gpt-6-luna` with Responses transport and zero-cost subscription accounting. Under OpenAI OAuth, Astra, Sol, and Terra use 500,000 input tokens, 128,000 output tokens, and 628,000 context tokens. Luna uses 272,000 input tokens, 128,000 output tokens, and 400,000 context tokens. Automatic compaction uses V2's resolved input limit and default reserve.

Both `chatgpt-browser` and `chatgpt-token-sharing` subscription logins support all four models natively in OpenCode 2.3.2. The configuration sets no `providers.openai` override.

Session sharing and the built-in `webfetch` and `websearch` tools are disabled. Web access uses the shared [MCP servers](../mcp/README.md). Plain launches ask before access to external directories.

## Credentials

The runtime wrapper reads managed credentials at invocation. Missing credential files do not prevent startup.

| Credential | Delivery |
| --- | --- |
| `GEMINI_API_KEY` | Exported under its own name and `GOOGLE_GENERATIVE_AI_API_KEY`. |
| `ANTHROPIC_API_KEY` | Exported on personal physical computers. |
| `OPENCODE_API_KEY` | Exported on hosts without the `cg` tag, for both OpenCode gateways. |

`OPENCODE_API_KEY` is the canonical gateway name. The wrapper does not export the retired `OPENCODE_ZEN_API_KEY` alias.

The fenced wrapper reads credentials before it enters Fence. Credentials pass through the process environment, not command arguments or Home Manager session variables. Secret values stay outside the Nix store.

## Private servers and Fence

The launcher adds `--standalone` to supported server-backed commands. For `auth` and `session`, the flag follows the selected leaf command. ACP starts its own private server.

Interactive root and `mini` launches also receive `--continue`, unless the caller supplies a session or continuation choice. A leading `--fresh-session` also withholds `--continue`. The launcher consumes that flag, so OpenCode never sees it. Management commands do not receive automatic resume flags. Help and version requests pass through unchanged.

Outside Fence, an explicit `--server` selects an external server. That server owns credentials, configuration, and tool execution. The local wrapper cannot enforce its trusted-directory policy on an external server.

`opencode-fenced` runs the client and private server inside Fence. It rejects external server selection and commands without a private-server contract, including `service`, `serve`, `pair`, `mcp`, `plugin`, and `debug`.

Inside Fence, the provider-router plugin changes permission results from `ask` to `allow`. Explicit denies remain denied, including the web-tool and shared MCP denies. The wrapper does not use the unsupported V1 `OPENCODE_PERMISSION` override.

The launcher disables model-catalogue downloads. It disables project configuration outside `~/Chainguard`, `~/Development`, `~/Volatile`, and `~/Zero`. Directory checks use canonical paths, including an explicit root directory and the target of `session import --directory`.

## Agent Tripwire

Home Manager links each plugin directory to a store directory with a regular `index.ts` file. V2 rejects entrypoint symlinks that escape their plugin directory.

The directory plugin `plugins/communication-rules/index.ts` uses V2 session hooks to inject the Communication Rules. Its `execute.before` tool hook checks outgoing prose side effects through the shared Python scanner. Scanner failures block tool execution.

The session hooks never reject, because a rejected V2 session hook fails the model request. A hook error is logged, and the hook injects the base rules reminder instead. A failed final-message check is logged and blocks no later turn.

Final-message checks run after display. A detected violation stays pending in the shared core, and the `context` hook delivers it on the next normal prompt, as in Claude Code, Codex, and Pi. The plugin posts no synthetic message after a final reply, because `session.step.ended` fires while the runner is still active, and the runner delivers a new inbox item as another model step. The checks skip steps that finish with `tool-calls`, `error`, or `unknown`, and steps with no text. A provider error then shows as an error, without a rules notice. These checks do not provide a pre-display hard block for final or subagent prose.

Remove the Agent Tripwire configuration through a reviewed rebuild for operator recovery. Prompts do not provide a Tripwire bypass.

## Worker guard

`plugins/agent-guard/index.ts` applies the worker rule of the shared agent guard. In a session with a `parentID`, which only a `subagent` call creates, its `execute.before` hook rejects a shell command that starts `claude`, `codex`, `opencode`, `pi`, or `agy`, and rejects `automation_create`. The command pattern comes from `claude-code/agent-guard.nix`. Root sessions are unaffected. The native `subagent` tool already refuses in a worker at the default `experimental.subagent_depth` of 1. `checks.<system>.agent-guard` covers the plugin.

## Provider routing

`plugins/provider-router/index.ts` loads the route maps from shared agent headers. Routes remain separate from native agent model pins. Commands and skills cannot declare provider routes.

The V2 prompt hook routes direct children of root sessions. It finds the running `subagent` call that names the child session. OpenCode publishes the child session ID to that call after the hook runs. Until then, the router accepts a running call that matches the child's agent, title, resumed session, and prompt text. When several such calls remain and a route applies, the child runs on the parent model. The containing assistant message supplies the provider, so concurrent siblings remain independent.

Missing routes retain native behaviour. Explicit native per-call model choices also retain native behaviour. The prompt hook never rejects, because a rejected V2 session hook fails the model request. A routing error logs a `Provider Router:` error.

An invalid route runs the child on the parent session's current model. Invalid routes include an unavailable exact model or variant, a provider that policy removes from the model list, an invalid saved route, and an ambiguous or concurrent invocation. The router posts one synthetic `Provider Router` notice in the parent session for each invalid invocation. The notice names the agent, the route, the reason, and the model that ran instead. It enters the parent model context on the next turn. When the parent model is unknown, the child keeps its native model. An unexpected internal error also keeps the native model and posts an `internal error` notice. A failed notice only logs an error. The router never switches to a different routed provider.

V2 plugin storage preserves each selected route across compaction and restart. A new invocation can restore the saved route after the parent changes provider.

Existing children without a V2 saved route retain native behaviour. V1 text-part route metadata does not migrate into this plugin's storage. Keep the child history, parent history, and plugin storage together.

## Editors and terminal settings

Zed continues to use `opencode acp`. V2's HTTP API is incompatible with V1 clients, so HTTP-based editor integrations need separate validation.

V2 accepts LSP configuration but does not run language servers or diagnostics. The existing Semgrep LSP setting does not provide a security check in V2. Use the repository's lint and test commands.

The terminal uses unified diffs, accelerated scrolling, and Common User Access (CUA) navigation.

| Action | Binding |
| --- | --- |
| Navigation | Arrows, Home/End, Ctrl+Home/End |
| Word movement | Ctrl+Left/Right |
| Selection | Shift+Arrows, Shift+Home/End |
| Select to buffer start | Ctrl+A |
| Paste | Ctrl+V, Shift+Insert, Ctrl+Shift+V |
| Undo/redo | Ctrl+Z / Ctrl+Shift+Z |
| Submit | Enter |
| Newline | Shift+Enter, Ctrl+Enter |
| Chat scroll | Page Up/Down, Shift+Page Up/Down |
| History | Ctrl+Up/Down |
| Quit | Ctrl+D |
| Interrupt | Escape |

The `/init` command uses Rosey's `create-agents-md` prompt. Default orchestration uses the global instructions, not a named Traya agent.

## Validation and first launch

The launcher build runs the router, Tripwire, and launcher suites in an isolated HOME and XDG environment. The fixtures do not make inference requests.

The build also starts isolated V2 servers against the generated Home Manager plugin sources. It checks discovery, rejects the old file-link layout, and verifies fenced approval changes without weakening explicit denies. These build-only tests use no credentials or MCP servers.

Run the offline suites from the repository root:

```sh
bun test home-manager/_mixins/agentic/opencode/provider-router/index.test.mjs \
  home-manager/_mixins/agentic/opencode/plugins/communication-rules.test.ts \
  home-manager/_mixins/agentic/opencode/launcher.test.ts
```

Before the first production V2 launch, stop OpenCode writers and make a consistent private backup of configuration, data, and state. Include any `OPENCODE_DB` database, SQLite sidecars, and the V1 Home Manager generation reference. V1 and V2 share default state paths. `--standalone` does not isolate the database.

Rehearse migration only on a separate copy with isolated HOME and XDG paths. V2 migration resets session permissions and revert pointers, and can omit malformed legacy records. It does not provide two-way session history synchronisation.

For rollback, stop V2 writers and restore the V1 generation with the untouched pre-migration state. Preserve V2-only work separately. Activation and production migration require explicit operator approval.
