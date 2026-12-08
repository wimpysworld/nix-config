# MCP Servers

Four unconditional MCP servers provide reference material and Linear access. `cloudflare-api` adds authenticated Cloudflare access for Martin's developer accounts. Six Chainguard servers are emitted only on hosts tagged `cg`. Definitions live once in `servers.nix`. Per-consumer renderers deliver native MCP configuration to enabled Claude Code, OpenCode, Zed, Codex, and Pi Agent clients. Moltis uses a dedicated MCPorter configuration.

The Nix composition is the delivery mechanism, not the strategy. Most servers here are information retrieval tools: documentation search, web reading, and package lookup. The practical reason: a language model with a training cutoff hallucinates library APIs that changed after the cutoff. A model that fetches live documentation does not need to guess.

## Contents

- [Architecture](#architecture)
- [Canonical schema](#canonical-schema)
- [Servers](#servers)
- [Platform delivery](#platform-delivery)
- [Secrets](#secrets)
- [Adding a server](#adding-a-server)

---

## Architecture

`servers.nix` is the single source of truth. It exports:

| Attribute              | Purpose                                                                          |
| ---------------------- | -------------------------------------------------------------------------------- |
| `servers`              | Canonical attrset; one entry per MCP server                                      |
| `claudeServers`        | Renderer for Claude Code's `mcpServers` JSON template                            |
| `codexServers`         | Renderer for Codex's `[mcp_servers.*]` TOML tables                               |
| `opencodeServers`      | Renderer for OpenCode's `mcp.servers` settings block                                     |
| `opencodeToolPermissions` | Renderer for exact OpenCode MCP tool permission denies                        |
| `piServers`            | Renderer for Pi's `pi-mcp-adapter` server overrides with Pi-native `directTools` |
| `zedContextServers`    | Renderer for Zed's `context_servers` setting (stdio + HTTP)                      |
| `zedExtensions`        | Sorted list of Zed extension marketplace ids                                     |
| `zedExtensionDisables` | Stub `context_servers` entries that flip extension-mode servers off              |
| `requiredSecretsForConsumers` | Function returning env var names needed by the selected consumers         |
| `requiredSecrets`      | Full legacy secret set for callers without an enabled-client context             |
| `moltisCapabilities` | Moltis-filtered server definitions for capability descriptions |
| `moltisMcporterServers` | Dedicated MCPorter server definitions for Moltis |

Each renderer is a pure function of the canonical `servers` attrset. Adding or modifying a server means editing one entry; the renderers and `requiredSecretsForConsumers` derivation pick up the change automatically.

---

## Canonical schema

Each entry in `servers` carries the following fields. Only `transport` is mandatory; everything else has sensible defaults or is conditional on transport.

| Field       | Type                  | Required | Notes                                                                                                     |
| ----------- | --------------------- | -------- | --------------------------------------------------------------------------------------------------------- |
| `enabled`   | bool                  | no       | Default `true`. Global on/off; `false` removes the server from every renderer and from consumer secret derivation. |
| `transport` | `"http"` \| `"stdio"` | yes      | Determines which other fields apply.                                                                      |
| `url`       | string                | http     | The MCP endpoint URL.                                                                                     |
| `command`   | string                | stdio    | Executable path, usually a Nix store reference.                                                           |
| `args`      | list of strings       | no       | Stdio only. Defaults to `[]`.                                                                             |
| `auth`      | attrset               | no       | Currently only `{ kind = "bearer"; envVar = "..."; }`. The `envVar` value is a sops secret name.          |
| `oauth`     | attrset               | http     | Pre-registered OAuth client `{ clientId = "..."; callbackPort = <int>; }` for servers without dynamic client registration. Emitted only into Claude Code's config. |
| `startupTimeoutSec` | integer          | no       | Codex startup timeout in seconds.                                                                         |
| `consumers` | attrset               | no       | Per-consumer overrides; see below.                                                                        |

### Per-consumer overrides

| Field                          | Type                                            | Default                              | Notes                                                                                                                                                                                                                                           |
| ------------------------------ | ----------------------------------------------- | ------------------------------------ | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `consumers.claudeCode.enabled` | bool                                            | `true`                               | When `false`, the server is omitted from Claude Code output.                                                                                                                                                                                    |
| `consumers.codex.enabled`      | bool                                            | `true`                               | Mirrors OpenCode. When `false`, the server is **still emitted** with `enabled = false` so `codex mcp list` continues to show it, but Codex skips initialising the server.                                                                       |
| `consumers.codex.defaultToolsApprovalMode` | `"auto"` \| `"prompt"` \| `"approve"` | `"approve"`                         | Controls Codex's default approval policy for the server's tools.                                                                                                                                                                               |
| `consumers.codex.disabledTools` | list of strings                                | `[]`                                 | Removes the named MCP tools from Codex's tool list for this server. Other tools stay available.                                                                                                                                                 |
| `consumers.opencode.enabled`   | bool                                            | `true`                               | When `false`, the server is **still emitted** with `disabled = true` so the OpenCode TUI can toggle it at runtime.                                                                                                                              |
| `consumers.opencode.disabledTools` | list of strings                             | `[]`                                 | Original MCP tool names denied through OpenCode's ordered `permissions` array. The renderer adds OpenCode's `<server>_` prefix.                                                                                                                        |
| `consumers.pi.enabled`         | bool                                            | `true`                               | Mirrors OpenCode. When `false`, the server is **still emitted** with `enabled = false` so Pi's MCP TUI can toggle it at runtime.                                                                                                                |
| `consumers.pi.omit`            | bool                                            | `false`                              | Hard-omits the server from Pi when even a manual toggle would be unsafe or unwanted.                                                                                                                                                            |
| `consumers.pi.directTools`     | bool or list of strings                         | follows `consumers.opencode.enabled` | `true` promotes all tools from that server into Pi's first-class tool list. `false` keeps the server proxy-only through the adapter's `mcp` tool. A list promotes only the named original MCP tools. Disabled Pi servers force this to `false`. |
| `consumers.pi.excludeTools`    | list of strings                                 | `[]`                                 | Original MCP tool names hidden by `pi-mcp-adapter` from direct tools, proxy discovery, and the MCP panel.                                                                                                                                       |
| `consumers.zed.enabled`        | bool                                            | `true`                               | Mirrors OpenCode. When `false`, the server is **still emitted** with `enabled = false` so Zed's agent panel can toggle it at runtime. Works for stdio, HTTP, and extension-mode servers.                                                        |
| `consumers.zed.mode`           | `"context_server"` \| `"extension"`            | `"context_server"`                   | How Zed installs the server. `"extension"` requires `consumers.zed.id` to name the marketplace slug.                                                                                                                                            |
| `consumers.zed.id`             | string                                          | -                                    | Required when `mode = "extension"`.                                                                                                                                                                                                             |

### Global vs per-consumer disable

Two layers control whether a server reaches a consumer:

- **Global `enabled = false`** - removes the server from every renderer's output and from consumer secret derivation. Use this to retire or pause a server entirely.
- **Per-consumer `consumers.<tool>.enabled = false`** - removes the server from one tool's active runtime surface, or marks it disabled in tools with a toggleable MCP UI. Other tools are unaffected.

Worked example. Setting `servers.context7.consumers.opencode.enabled = false;` removes context7 from OpenCode's runtime tool list (the entry stays in OpenCode's settings with `disabled = true` so it can be toggled back on without a Home Manager run); Claude Code, Codex, and Zed continue to see context7 unchanged. `CONTEXT7_API_KEY` stays declared when at least one enabled consumer still needs it.

The same pattern applies to Zed: `servers.context7.consumers.zed.enabled = false;` keeps the `mcp-server-context7` extension installed and adds a `context_servers."mcp-server-context7" = { enabled = false; settings = {}; }` stub. Zed's agent panel shows the server as a disabled toggleable entry; flipping the toggle in the UI re-enables it without a Home Manager run.

---

## Servers

Four unconditional servers, one conditional Cloudflare server, and six conditional Chainguard servers. `On` means enabled by default. `Off` means rendered as disabled where the client supports that state. `Omitted` means the client receives no entry.

| Server       | Transport | Auth   | Claude Code | Codex | OpenCode | Pi      | Zed       | Purpose                                      |
| ------------ | --------- | ------ | ----------- | ----- | -------- | ------- | --------- | -------------------------------------------- |
| `cloudflare-docs` | HTTP  | -      | On          | On    | On       | On      | On        | Public Cloudflare documentation              |
| `cloudflare-api` | stdio | token file | On | On | On | On | On | Conditional authenticated Cloudflare API access |
| `context7`   | HTTP      | bearer | On          | On    | On       | On      | Extension | Live library documentation                   |
| `exa`        | HTTP      | -      | On          | On    | On       | On      | On        | Web search and URL content extraction        |
| `linear`     | HTTP      | bearer | On          | On    | On       | On      | On        | Linear issues, projects, and comments        |
| `cg-*`, `agent-trace-mcp*` | stdio | chainctl | Omitted | On | On | On | On | Conditional Chainguard servers through `cg-mcp-proxy` |

The unconditional servers use remote HTTP. The Chainguard servers are conditional additions: `cg-apk`, `cg-oci`, `cg-versions`, `cg-build-logs`, `agent-trace-mcp`, and `agent-trace-mcp-stage`. Each runs `cg-mcp-proxy --endpoints <file> <name>`, which reads the server URL from a map that sops-nix renders from `secrets/chainguard.yaml`, and gets the token from chainctl. Claude Code omits them because Chainguard repositories define them at project scope.

Workspace Slack access uses the `agent-slack` CLI installed by `home-manager/_mixins/development/slack` rather than an MCP server.

NixOS MCP is project-owned rather than part of this Home Manager registry. Projects that use it provide the package in their development shell and define their own client configuration.

### Active servers

#### cloudflare-docs

Cloudflare's public documentation MCP server uses HTTP at `https://docs.mcp.cloudflare.com/mcp`. It requires no authentication and is enabled by default in Claude Code, Codex, OpenCode, Pi, and Zed. It provides documentation access, not account management.

#### cloudflare-api

`cloudflare-api` is enabled for username `martin` with the `developer` user tag, subject to existing client gates.
Unlike the [Wrangler module](../../development/cloudflare/README.md), this gate includes developer servers, not only workstations.

Clients launch a stdio wrapper that reads the SOPS-managed `CLOUDFLARE_API_TOKEN` file at runtime.
The wrapper stops if the file is unavailable or empty. It sets `API_ACCESS_TOKEN` only for the proxy child.
The proxy runs `pkgs.mcp-proxy --transport streamablehttp https://mcp.cloudflare.com/mcp`.
Secret values stay out of generated client configuration, command arguments, and the Nix store.
No Cloudflare secret is exported globally. R2 credentials are not injected into this server.

The proxy shares its token with managed Wrangler. Revoking or replacing that token affects both clients.
Token permissions do not grant authority for an operation. Obtain explicit authority before account changes or remote tests.
Codex sets `default_tools_approval_mode = "prompt"` for this server.
Authenticated checks remain deferred until the user activates the configuration and authorises those checks.

#### context7

Fetches live documentation from official library sources. Given a library name, Context7 resolves the canonical documentation and retrieves the relevant section: current API signatures, option names, and examples rather than the training snapshot. The [Dexter](../assistants/) agent invokes Context7 for every Nix package and option recommendation.

Library APIs change faster than model training cycles. A model asked how to configure a Vite plugin produces a confident but potentially stale answer. A model with Context7 retrieves the answer from current documentation.

Zed installs context7 via the `mcp-server-context7` extension rather than as a context server.

#### exa

Neural semantic search across the web. Unlike keyword search, Exa finds pages semantically related to the query. Useful for finding GitHub discussions, blog posts, and documentation that do not match exact phrase searches. Exa also fetches page content, so it handles both discovery and URL reading.

The configured Exa MCP URL enables three tools:

| Tool                      | Use                                                                                |
| ------------------------- | ---------------------------------------------------------------------------------- |
| `web_search_exa`          | General web search, code search, and current source discovery                      |
| `web_fetch_exa`           | Clean Markdown extraction from one or more known URLs                              |
| `web_search_advanced_exa` | Search with domains, dates, categories, highlights, summaries, or subpage crawling |

Deprecated Exa tools stay disabled. Use `web_search_exa` instead of the old code-context tool, `web_fetch_exa` instead of the old crawling tool, and `web_search_advanced_exa` instead of the old company, people, LinkedIn, and deep-search tools.

#### linear

Linear's official hosted MCP server. It uses Streamable HTTP at `https://mcp.linear.app/mcp` with `LINEAR_API_KEY` bearer authentication. Manual OAuth login is not required.

Linear's MCP tools can read and mutate issues, projects, and comments. The server is active in Claude Code, Codex, OpenCode, Pi, and Zed on every host with those clients. Codex also sets `default_tools_approval_mode = "prompt"` for Linear so tool calls require review instead of inheriting the unattended default.

Skrye, Zannah, and Traya access Linear through MCPorter rather than native Moltis tools. Linear's URI schemas therefore do not enter Traya's Codex tool registrations. Other clients retain native Linear access and their shared key.

`LINEAR_API_KEY` reads from `secrets/linear.yaml`. Hosts tagged `cg` select the `chainguard` key. Other hosts select `wimpysworld`. The existing fish and bash secret exports expose the selected value to coding-agent clients.

---

## Platform delivery

`mcp/default.nix` consumes the renderer outputs for enabled clients. Zed and OpenCode are wired here directly when their programs are enabled. Claude Code receives the shared `~/.config/mcp/mcp.json` template only when Claude Code is enabled. Codex and Pi import `servers.nix` directly from their own mixins.

Pi Agent is installed by `../pi` with `pi-mcp-adapter` pinned in the Home Manager-owned `~/.pi/agent/settings.json`. Pi's Home Manager-owned `~/.pi/agent/mcp-adapter.json` is self-contained, so default servers do not need the Claude Code `~/.config/mcp/mcp.json` template. The adapter shallow-merges project files by server name, so `piServers` emits full server definitions with Pi-specific `directTools` values rather than partial overrides.

| Platform    | Config path                                                                        | Source                               |
| ----------- | ---------------------------------------------------------------------------------- | ------------------------------------ |
| Claude Code | `~/.config/mcp/mcp.json`                                                           | `claudeServers`                      |
| Pi Agent    | `~/.pi/agent/mcp-adapter.json` settings and server definitions                             | `piServers`                          |
| OpenCode    | `~/.config/opencode/opencode.json` `mcp.servers` and `permissions`                    | `opencodeServers`, `opencodeToolPermissions` |
| Zed         | `~/.config/zed/settings.json` `context_servers` and `extensions`                   | `zedContextServers`, `zedExtensions` |
| Codex       | `~/.config/codex/config.toml` `[mcp_servers.*]`                                    | `codexServers`                       |

### Moltis through MCPorter

All three Moltis agents use the command-line interface (CLI), including spawned agents. Their dedicated configuration contains the five Moltis-enabled servers and `imports = []`. The runtime supplies an absolute `MCPORTER_CONFIG` and explicitly selects the pinned MCPorter binary. Other clients keep the native delivery paths above.

SOPS-managed environment variables and runtime wrappers supply credentials, never command arguments. Discovery and calls disable automatic OAuth login. The shared [TOOLS.md](../moltis/TOOLS.md) defines focused discovery, JSON calls, and spawn briefings without a duplicate tool inventory.

The [Moltis migration and policy notes](../moltis/README.md#mcp-through-mcporter) explain persisted native entries and policy limits. Change the Nix-managed sources, not installed configuration. A timed-out write has an unknown outcome. Verify remote state through an authorised read before a retry, and never replay the write automatically.

### Platform-specific formats

- **Claude Code** - bearer auth becomes `headers.Authorization = "Bearer ${config.sops.placeholder.<envVar>}"`; the placeholder is interpolated at activation time from the decrypted sops file.
- **Pi Agent** - bearer auth becomes `headers.Authorization = "Bearer ${config.sops.placeholder.<envVar>}"`; the placeholder is interpolated at activation time. Pre-registered OAuth becomes `oauth.clientId` plus an exact `oauth.redirectUri`. Per-server `enabled = false` keeps a server visible in Pi's MCP TUI but disabled by default. Global adapter settings keep the proxy tool enabled and default `directTools`, `autoAuth`, and sampling disabled. Per-server `directTools` follows OpenCode's enabled-by-default preference, but disabled Pi servers force `directTools = false`. Per-server `excludeTools` hides named tools from direct tools, proxy discovery, and the MCP panel. Globally disabled servers and `consumers.pi.omit = true` servers are omitted.
- **Codex** - schema strictness rejects unknown fields (`RawMcpServerConfig` uses `deny_unknown_fields`), so `codexServers` only emits accepted keys. Bearer auth becomes `bearer_token_env_var = "<envVar>"`. Pre-registered OAuth becomes `oauth.client_id`. Every entry carries `enabled` and `default_tools_approval_mode`; `disabled_tools` and `startup_timeout_sec` are emitted when configured. Flip `consumers.codex.enabled` to `false` to keep the entry visible to `codex mcp list` while skipping initialisation.
- **OpenCode** - bearer auth becomes `headers.Authorization = "Bearer {env:<envVar>}"`, which the server resolves from its environment. Pre-registered OAuth becomes `oauth.client_id` plus an exact `oauth.redirect_uri`. Stdio `command` is a list of the canonical `command` and `args`. The native V2 renderer writes `mcp.servers` directly, without Home Manager's V1 MCP conversion. `opencodeToolPermissions` appends exact `<server>_<tool>` denies after ordinary permission rules.
- **Zed** - HTTP servers are wrapped as `npx -y mcp-remote <url>` so Zed can launch them as local processes. Bearer auth adds `--header "Authorization: Bearer ${<envVar>}"`; `mcp-remote` resolves the environment reference at process start. Servers tagged `mode = "extension"` install via the marketplace and skip `context_servers` while enabled. Every emitted entry carries an `enabled` field (default `true`); flip `consumers.zed.enabled` to `false` to disable a server without removing it from the config. Extension-mode servers gain a stub `context_servers` entry (`{ enabled = false; settings = {}; }`) under the same name when disabled, which is how Zed's `Extension` settings variant is identified.

---

## Secrets

Enabled clients drive `sops.secrets` and the shell init exports for the HTTP bearer secrets below.
`cloudflare-api` uses a runtime token file instead, as described in its [server section](#cloudflare-api).
The [Cloudflare credential reference](../../development/cloudflare/README.md#credentials) lists the encrypted source and keys.

### `requiredSecretsForConsumers` (derived)

Computed from the `auth.envVar` values needed by the enabled consumers. Today this resolves to `["CONTEXT7_API_KEY", "LINEAR_API_KEY"]` for clients that consume context7 and Linear. Disabled servers do not contribute, so flipping a server's global `enabled` flag automatically adds or removes its secrets from this list.

Per-consumer hard omissions gate inclusion for that consumer. Toggleable disabled entries still count for clients that render them as visible but disabled.

### Workflow shell secrets

`SEMGREP_APP_TOKEN` is exported for Codex and Pi agent workflows. It is not tied to an MCP server.

The union (`allSecrets`) drives both `sops.secrets = lib.genAttrs allSecrets ...` and the fish/bash shell init blocks. A developer server with Codex and Pi receives the MCP secrets those clients need plus `SEMGREP_APP_TOKEN`; workstation clients add their own needs when enabled.

### How secrets reach each platform

- **Claude Code** - `config.sops.placeholder.*` injects the decrypted value directly into the generated JSON at Home Manager activation. No environment variable is read at runtime.
- **Pi Agent** - `config.sops.placeholder.*` injects the decrypted value directly into the generated JSON at Home Manager activation.
- **Codex** - `bearer_token_env_var = "<NAME>"` tells Codex which env var to read at process start.
- **OpenCode** - `{env:<NAME>}` placeholder resolved at process start from the shell environment.
- **Zed** - `mcp-remote` resolves `${<NAME>}` in its bearer header from the process environment.
- **Shell** - fish `shellInit` and bash `initExtra` export each secret by reading its sops-managed path. This makes the env vars available to OpenCode, Codex, and any other tool launched from a shell.

Edit shared secrets with `sops secrets/mcp.yaml` and Linear keys with `sops secrets/linear.yaml`. Re-activate with `just home` after changes.

---

## Adding a server

One entry in `servers.nix` is enough. Renderers and `requiredSecretsForConsumers` pick up the change automatically; `mcp/default.nix` does not need editing for the server itself.

### HTTP server with bearer token

```nix
my-server = {
  transport = "http";
  url = "https://example.com/mcp";
  auth = {
    kind = "bearer";
    envVar = "MY_API_KEY";
  };
  consumers = {
    # Optional. Defaults: claudeCode/codex/opencode enabled, zed.mode = "context_server".
    zed.mode = "context_server";
  };
};
```

### HTTP server with no auth

```nix
my-server = {
  transport = "http";
  url = "https://example.com/mcp";
};
```

### Stdio server

```nix
my-server = {
  transport = "stdio";
  command = "${pkgs.my-mcp-package}/bin/my-mcp";
  args = [ "--flag" "value" ];
  consumers.zed.mode = "context_server";
};
```

### Server installed via Zed extension

```nix
my-server = {
  transport = "http";
  url = "https://example.com/mcp";
  consumers.zed = {
    mode = "extension";
    id = "my-server-extension-id";
  };
};
```

### If the server needs a secret

The renderer reads the secret from `auth.envVar`, but the secret itself still needs to exist in sops:

1. Add the key to `secrets/mcp.yaml` via `sops secrets/mcp.yaml`
2. `requiredSecretsForConsumers` picks it up automatically; no changes to `mcp/default.nix` are needed

If the secret should also be exported to the shell when no MCP server uses it directly, add it to `workflowShellSecrets` in `mcp/default.nix`.

Run `just home` to activate.
