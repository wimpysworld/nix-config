{
  catppuccinPalette,
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  inherit (config.noughty) host user;
  inherit (pkgs.stdenv.hostPlatform) system;
  enabledOnRevan = host.name == "revan" && user.name == "martin";
  fencedEnabled = !host.is.server || enabledOnRevan;
  reaMcpEnabled = config.agentic.rea.enable;
  reaCommand = lib.getExe config.agentic.rea.package;
  # The output style Claude Code is pinned to. The `house-style` value is the
  # one that carries the Communication Rules in the system prompt, so both the
  # `settings.outputStyle` value and the tripwire's carriage flag read this
  # single binding.
  claudeOutputStyle = "house-style";
  # claude-code package selection (Linux llm-agents vs unstable) lives in
  # overlays/default.nix.
  claudePackage = pkgs.claude-code;
  claudeThemePackage = pkgs.claude-themes-catppuccin;
  herdrIntegrations = pkgs.herdr-integrations;
  claudeHerdrScript = "${herdrIntegrations}/home/.claude/hooks/herdr-agent-state.sh";
  claudeDeployedHerdrScript = "${config.home.homeDirectory}/.claude/hooks/herdr-agent-state.sh";
  # Claude Code runs a command hook through `/bin/sh -c` with the session PATH.
  # Inside fence that PATH has no `bash`, and no `mktemp` or `cat` either, so a
  # bare `bash '<script>'` command fails with "bash: command not found" and the
  # herdr POSIX script would exit early even if it did start. This wrapper puts
  # the tools the script needs on PATH and runs it by absolute path. The script
  # is skipped when it is not deployed yet, so a first activation cannot report
  # a hook error.
  claudeHerdrHookPackage = pkgs.writeShellApplication {
    name = "claude-herdr-agent-state";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.python3
    ];
    text = ''
      script=${lib.escapeShellArg claudeDeployedHerdrScript}
      [[ -x "$script" ]] || exit 0
      exec "$script" "$@"
    '';
  };
  fencePackage = import ../fence/package.nix { inherit inputs pkgs; };
  fenceAgentShare = import ../fence/agent-share.nix { inherit config pkgs; };
  fenceGit = import ../fence/git.nix { inherit config pkgs; };
  fenceWaylandBridge = import ../fence/wayland-bridge.nix { inherit pkgs; };
  fenceMemoryCap = import ../fence/memory-cap.nix { inherit lib pkgs; };
  fenceChromium =
    if !(host.is.linux && fencedEnabled) then
      {
        runtimeInputs = [ ];
        setupShell = "";
      }
    else
      import ../fence/chromium.nix { inherit pkgs; };
  fenceLogging = import ../fence/logging.nix { inherit pkgs; };
  ccColor = colorName: "hex:${builtins.substring 1 (-1) (catppuccinPalette.getColor colorName)}";

  # ACP adapter that lets Zed drive Claude Code over the Agent Client
  # Protocol. The binary is `claude-agent-acp`, sourced from the same
  # llm-agents flake input so the version is pinned alongside claude-code.
  claudeAgentAcpPackage = inputs.llm-agents.packages.${system}.claude-agent-acp;
  ccstatuslinePackage = inputs.llm-agents.packages.${system}.ccstatusline;
  # Print remaining subscription quota for a rate-limit bucket ("five_hour" or
  # "seven_day"). Prefers Claude Code's native status-line JSON on stdin (no
  # network calls during active sessions), caches readings locally, and falls
  # back to `/api/oauth/usage` only before the first turn when the cache is
  # missing, stale, or expired.
  usageRemainingPackage = pkgs.writeTextFile {
    name = "ccstatusline-usage-remaining";
    destination = "/bin/ccstatusline-usage-remaining";
    executable = true;
    text = ''
      #!${lib.getExe pkgs.nodejs}
      const fs = require("fs");
      const https = require("https");
      const os = require("os");
      const path = require("path");

      const bucketName = process.argv[2];
      if (!["five_hour", "seven_day"].includes(bucketName)) {
        process.exit(0);
      }

      const cacheMaxAgeMs = 180 * 1000;
      const home = process.env.HOME || os.homedir();
      const configDir = process.env.CLAUDE_CONFIG_DIR || path.join(home, ".claude");
      const cacheDir = process.env.XDG_CACHE_HOME
        ? path.join(process.env.XDG_CACHE_HOME, "ccstatusline")
        : path.join(home, ".cache", "ccstatusline");
      const cacheFile = path.join(cacheDir, "rate-limits.json");
      const legacyCacheFile = path.join(cacheDir, "usage-api.json");

      function readJson(file) {
        try {
          return JSON.parse(fs.readFileSync(file, "utf8"));
        } catch {
          return null;
        }
      }

      function readStdinJson() {
        try {
          return JSON.parse(fs.readFileSync(0, "utf8"));
        } catch {
          return null;
        }
      }

      function parseResetMs(value) {
        if (typeof value === "number" && Number.isFinite(value)) {
          return value > 1e12 ? value : value * 1000;
        }
        if (typeof value === "string" && value.length > 0) {
          const parsed = Date.parse(value);
          return Number.isFinite(parsed) ? parsed : null;
        }
        return null;
      }

      function normaliseBucket(bucket) {
        if (bucket === null) {
          return { used_percentage: 0, resets_at_ms: null };
        }
        if (!bucket || typeof bucket !== "object") {
          return null;
        }
        const used = typeof bucket.used_percentage === "number"
          ? bucket.used_percentage
          : bucket.utilization;
        if (typeof used !== "number" || !Number.isFinite(used)) {
          return null;
        }
        const resetsAtMs = bucket.resets_at_ms !== undefined
          ? parseResetMs(bucket.resets_at_ms)
          : parseResetMs(bucket.resets_at);
        return { used_percentage: used, resets_at_ms: resetsAtMs };
      }

      function isActiveBucket(bucket) {
        if (!bucket) {
          return false;
        }
        return bucket.resets_at_ms === null || bucket.resets_at_ms > Date.now();
      }

      function writeCache(source) {
        try {
          const existing = readJson(cacheFile) || {};
          const merged = { ...existing };
          for (const key of ["five_hour", "seven_day"]) {
            if (Object.prototype.hasOwnProperty.call(source, key)) {
              const bucket = normaliseBucket(source[key]);
              if (bucket && isActiveBucket(bucket)) {
                merged[key] = bucket;
              }
            }
          }
          fs.mkdirSync(cacheDir, { recursive: true });
          const tmp = cacheFile + "." + process.pid + ".tmp";
          fs.writeFileSync(tmp, JSON.stringify(merged));
          fs.renameSync(tmp, cacheFile);
        } catch {
          // Best-effort cache update; never fail status-line rendering.
        }
      }

      function printRemaining(rawBucket) {
        const bucket = normaliseBucket(rawBucket);
        if (!isActiveBucket(bucket)) {
          return false;
        }
        const remaining = Math.max(0, Math.min(100, 100 - bucket.used_percentage));
        process.stdout.write(Math.round(remaining).toString() + "%\n");
        return true;
      }

      function tryFreshCache() {
        try {
          const stat = fs.statSync(cacheFile);
          if (Date.now() - stat.mtimeMs > cacheMaxAgeMs) {
            return false;
          }
          const cached = readJson(cacheFile);
          return Boolean(cached && printRemaining(cached[bucketName]));
        } catch {
          return false;
        }
      }

      function tryStaleCache() {
        const cached = readJson(cacheFile) || readJson(legacyCacheFile);
        return Boolean(cached && printRemaining(cached[bucketName]));
      }

      function readToken() {
        const credentials = readJson(path.join(configDir, ".credentials.json"));
        return credentials && credentials.claudeAiOauth && credentials.claudeAiOauth.accessToken;
      }

      function fetchUsage(token) {
        const request = https.request({
          hostname: "api.anthropic.com",
          path: "/api/oauth/usage",
          method: "GET",
          timeout: 5000,
          headers: {
            Authorization: "Bearer " + token,
            "anthropic-beta": "oauth-2025-04-20",
          },
        }, (response) => {
          let body = "";
          response.setEncoding("utf8");
          response.on("data", (chunk) => {
            body += chunk;
          });
          response.on("end", () => {
            if (response.statusCode !== 200 || body.length === 0) {
              tryStaleCache();
              return;
            }
            try {
              const payload = JSON.parse(body);
              writeCache(payload);
              if (!Object.prototype.hasOwnProperty.call(payload, bucketName) || !printRemaining(payload[bucketName])) {
                tryStaleCache();
              }
            } catch {
              tryStaleCache();
            }
          });
        });

        request.on("error", tryStaleCache);
        request.on("timeout", () => {
          request.destroy();
          tryStaleCache();
        });
        request.end();
      }

      const data = readStdinJson();
      const liveLimits = data && data.rate_limits && typeof data.rate_limits === "object"
        ? data.rate_limits
        : null;

      if (liveLimits) {
        writeCache(liveLimits);
        if (printRemaining(liveLimits[bucketName])) {
          process.exit(0);
        }
      }

      if (!tryFreshCache()) {
        const token = readToken();
        if (typeof token === "string" && token.length > 0) {
          fetchUsage(token);
        } else {
          tryStaleCache();
        }
      }
    '';
  };
  contextUsedPackage = pkgs.writeTextFile {
    name = "ccstatusline-context-used";
    destination = "/bin/ccstatusline-context-used";
    executable = true;
    text = ''
      #!${lib.getExe pkgs.nodejs}
      const fs = require("fs");

      function toNumber(value) {
        if (typeof value === "number" && Number.isFinite(value)) {
          return value;
        }
        if (typeof value === "string" && value.trim().length > 0) {
          const parsed = Number(value);
          return Number.isFinite(parsed) ? parsed : null;
        }
        return null;
      }

      function usageTokens(usage) {
        const direct = toNumber(usage);
        if (direct !== null) {
          return direct;
        }
        if (!usage || typeof usage !== "object") {
          return null;
        }
        return [
          usage.input_tokens,
          usage.output_tokens,
          usage.cache_creation_input_tokens,
          usage.cache_read_input_tokens,
        ].reduce((total, value) => total + (toNumber(value) || 0), 0);
      }

      function contextUsedPercentage(data) {
        const contextWindow = data && data.context_window;
        if (!contextWindow || typeof contextWindow !== "object") {
          return 0;
        }

        const explicitUsed = toNumber(contextWindow.used_percentage);
        if (explicitUsed !== null) {
          return explicitUsed;
        }

        const windowSize = toNumber(contextWindow.context_window_size);
        if (!windowSize || windowSize <= 0) {
          return 0;
        }

        const currentUsage = usageTokens(contextWindow.current_usage);
        if (currentUsage !== null) {
          return currentUsage / windowSize * 100;
        }

        const totalInput = toNumber(contextWindow.total_input_tokens) || 0;
        const totalOutput = toNumber(contextWindow.total_output_tokens) || 0;
        return (totalInput + totalOutput) / windowSize * 100;
      }

      try {
        const data = JSON.parse(fs.readFileSync(0, "utf8"));
        const used = Math.max(0, Math.min(100, contextUsedPercentage(data)));
        process.stdout.write(Math.round(used).toString() + "%\n");
      } catch {
        process.stdout.write("0%\n");
      }
    '';
  };
  # Print the fast-mode state from the status-line JSON on stdin as
  # "Fast on", "Fast cooldown", or "Fast off", matching the Codex status
  # line. The payload's `fast_mode` field carries the state (on/cooldown/off,
  # with the exact shape undocumented, so string, boolean, and object forms
  # are all accepted).
  fastModeIndicatorPackage = pkgs.writeTextFile {
    name = "ccstatusline-fast-mode";
    destination = "/bin/ccstatusline-fast-mode";
    executable = true;
    text = ''
      #!${lib.getExe pkgs.nodejs}
      const fs = require("fs");

      function fastModeState(value) {
        if (value === true) return "on";
        if (typeof value === "string") return value;
        if (value && typeof value === "object") {
          if (typeof value.state === "string") return value.state;
          if (value.enabled === true) return "on";
        }
        return "off";
      }

      try {
        const data = JSON.parse(fs.readFileSync(0, "utf8"));
        const state = fastModeState(data.fast_mode);
        const label = state === "on" || state === "cooldown" ? state : "off";
        process.stdout.write("Fast " + label + "\n");
      } catch {
        process.stdout.write("Fast off\n");
      }
    '';
  };
  sharedMcpConfigPath = "${config.xdg.configHome}/mcp/mcp.json";
  renderedMcpConfigPath = "${config.xdg.configHome}/sops-nix/secrets/rendered/mcp-config.json";
  claudeEnvironment = {
    CLAUDE_CODE_HIDE_CWD = "1";
    # Stop Claude Code fetching claude.ai MCP connectors. Paired with
    # `disableClaudeAiConnectors = true` in settings.json so both terminal and
    # Zed ACP launches apply the opt-out.
    ENABLE_CLAUDEAI_MCP_SERVERS = "false";
    CLAUDE_CODE_MAX_SUBAGENT_SPAWN_DEPTH = "1";
    CLAUDE_CODE_MAX_CONCURRENT_SUBAGENTS = "12";
    # Disable first-party telemetry, analytics, and error reporting. The
    # umbrella flag covers most non-essential traffic; the individual flags
    # are set too so opt-out stays robust across versions.
    CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC = "1";
    DISABLE_TELEMETRY = "1";
    DISABLE_ERROR_REPORTING = "1";
    DISABLE_FEEDBACK_COMMAND = "1";
    CLAUDE_CODE_DISABLE_FEEDBACK_SURVEY = "1";
    # `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC` skips the fast-mode
    # availability check, which blocks `/fast` when no check is cached. Allow
    # per-session `/fast` opt-in (`fastModePerSessionOptIn = true`) to proceed.
    CLAUDE_CODE_SKIP_FAST_MODE_NETWORK_ERRORS = "1";
    # Stop auto-installing the official plugin marketplace on first run.
    # The CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC umbrella does not cover
    # this, so it is set on its own.
    CLAUDE_CODE_DISABLE_OFFICIAL_MARKETPLACE_AUTOINSTALL = "1";
    # Never run the self-updater or auto-update plugins. Claude Code is
    # installed through Nix, so both background and manual updates stay off,
    # and `FORCE_AUTOUPDATE_PLUGINS = "0"` overrides the upstream Nix wrapper's
    # default of `1`.
    DISABLE_AUTOUPDATER = "1";
    DISABLE_UPDATES = "1";
    FORCE_AUTOUPDATE_PLUGINS = "0";
    # Disable the advisor tool, which emits real-time code suggestions
    # during edits. The suggestions are noise for this workflow.
    CLAUDE_CODE_DISABLE_ADVISOR_TOOL = "1";
    # Disable Claude Code's built-in auto memory, where Claude writes its
    # own cross-session notes to ~/.claude/projects/<project>/memory/. A
    # centralised memory system replaces it. The settings key
    # `autoMemoryEnabled = false` is set too so the opt-out holds across
    # versions.
    CLAUDE_CODE_DISABLE_AUTO_MEMORY = "1";
    # Keep the real terminal cursor visible instead of Claude Code's own
    # virtual cursor. Accessibility mode moves the hardware cursor normally,
    # which lets wezterm's cursor trail and smear effect (PR 7737) animate it.
    # Without this, Claude Code hides the real cursor and wezterm has nothing
    # to trail. See https://github.com/wezterm/wezterm/pull/7737#issuecomment-4250126257
    CLAUDE_CODE_ACCESSIBILITY = "1";
  };
  claudeEnvironmentExports = lib.concatLines (
    lib.mapAttrsToList (name: value: "export ${name}=${lib.escapeShellArg value}") claudeEnvironment
  );
  claudeEnvironmentArgs = lib.concatStringsSep " " (
    lib.mapAttrsToList (name: value: lib.escapeShellArg "${name}=${value}") claudeEnvironment
  );
  # Replacement for Claude Code's built-in `@` file picker. Pipes `fd` into
  # `fzf --filter` so queries get real fuzzy scoring and untracked files,
  # gitignored files, and symlinked trees all participate. Wired into
  # `settings.fileSuggestion` below.
  fileSuggestionCommand = pkgs.callPackage ./file-suggestion { };
  communicationRules = config.agentic.communicationRules or { enable = false; };
  # The shared command adapter runs `scanner.py claude-code <event>`.
  # Detection and bounded advisory feedback stay in the core.
  claudeCodeTripwireAdapter = communicationRules.mkCommandHookAdapter {
    agent = "claude-code";
  };
  claudeCodeTripwireHook = event: claudeCodeTripwireAdapter.mkHook event;
  # In-process teammates apply disallowedTools but run at spawn depth zero, so
  # the depth variable does not bind them. The hook denies Agent calls and agent
  # CLIs from every sub-agent and teammate without blocking the root. Under
  # `AGENT_READ_ONLY=1` it also denies edits and repository or forge mutations.
  claudeLeafHooks = {
    PreToolUse = lib.mkAfter [
      {
        matcher = "^(Agent|Task|Bash|Edit|Write|MultiEdit|NotebookEdit|mcp__.*)$";
        hooks = [
          {
            type = "command";
            command = import ./agent-guard.nix { inherit lib pkgs; };
            timeout = 10;
          }
        ];
      }
    ];
  };
  claudeHerdrHooks = {
    SessionStart = lib.mkAfter [
      {
        matcher = "*";
        hooks = [
          {
            type = "command";
            command = "${lib.getExe claudeHerdrHookPackage} session";
            timeout = 10;
          }
        ];
      }
    ];
  };
  # Herdr Model Display shows the model and effort in the Herdr Agents
  # sidebar. These are the events that its `setup-claude` action registers.
  # The hook skips subagents and does nothing outside a Herdr pane.
  claudeHerdrDispModelHooks =
    lib.genAttrs
      [
        "SessionStart"
        "UserPromptSubmit"
        "PostModelSwitch"
        "SessionEnd"
      ]
      (_event: [
        {
          hooks = [
            {
              type = "command";
              command = "${pkgs.herdr-disp-model.passthru.hookCommand} claude-hook";
              timeout = 5;
            }
          ];
        }
      ]);
  claudeCodeTripwireHooks = {
    SessionStart = lib.mkAfter [
      {
        hooks = [ (claudeCodeTripwireHook "SessionStart") ];
      }
    ];
    # A normal prompt starts the notice budget and receives pending advice.
    UserPromptSubmit = lib.mkAfter [
      {
        hooks = [ (claudeCodeTripwireHook "UserPromptSubmit") ];
      }
    ];
    PreToolUse = lib.mkAfter [
      {
        matcher = "Edit|MultiEdit|Write|Bash|mcp__.*__(comment|create|edit|post|publish|reply|review|send|submit|update|write).*";
        hooks = [ (claudeCodeTripwireHook "PreToolUse") ];
      }
    ];
    Stop = lib.mkAfter [
      {
        hooks = [ (claudeCodeTripwireHook "Stop") ];
      }
    ];
  };

  inherit (config.claude-code) lspServers;

  # Wrap Claude Code with LSP plugin support when language modules contribute
  # LSP server configurations. Passes --plugin-dir pointing to the generated
  # .lsp.json location, which enables the LSP tool automatically. When no LSP
  # servers are configured, the unwrapped package is used unchanged.
  claudePackageWithLsp =
    if lspServers != { } then
      pkgs.symlinkJoin {
        name = "claude-code-with-lsp";
        paths = [ claudePackage ];
        nativeBuildInputs = [ pkgs.makeWrapper ];
        postBuild = ''
          wrapProgram $out/bin/claude \
            --add-flags "--plugin-dir ${config.home.homeDirectory}/.claude/plugins/nix-lsp"
        '';
      }
    else
      claudePackage;

  # Clear inherited credentials after Fence loads the project environment,
  # so both launch paths use the saved Claude login on personal and work hosts.
  claudePackageWithCredentials = pkgs.writeShellApplication {
    name = "claude";
    text = ''
      unset ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN CLAUDE_CODE_OAUTH_TOKEN
      exec ${lib.escapeShellArg (lib.getExe' claudePackageWithLsp "claude")} "$@"
    '';
  };

  # Launch defaults shared by the plain and fenced `claude` wrappers. Builds a
  # `claude_defaults` bash array holding Opus 5.6, high effort, and, when
  # a prior session exists for the current directory, a resume of the newest
  # transcript. The defaults are dropped for subcommands (e.g. `claude mcp
  # list`) and headless `-p` runs, where resume flags would break the command or
  # resume an unrelated conversation. Resume is also withheld when the caller
  # already names a session, so the flags never clash. Session presence is
  # detected by looking at `*.jsonl` transcripts under
  # `$CLAUDE_CONFIG_DIR/projects/<encoded-cwd>` (default `$HOME/.claude`), where
  # the cwd is encoded by replacing each non-alphanumeric character with a
  # hyphen. Plain `claude` never writes Claude Code's project trust state; when
  # `AGENT_CLAUDE_BYPASS=1` is set (`claude-fenced`), the helper exports
  # `CLAUDE_CODE_SANDBOXED=1` and records project trust in `~/.claude.json` for
  # the canonical working directory, worktree root, and main repository root.
  # The array sits before the user's own arguments, so a passed
  # `--model`/`--effort` wins on last-flag precedence.
  claudeLaunchDefaults = ''
    seed_claude_project_trust() {
      local claude_state_file pwd_phys git_top git_common_dir repo_root candidate tmp
      local -a candidates=()
      local -a jq_args=()

      if [[ -n "''${CLAUDE_CONFIG_DIR:-}" ]]; then
        claude_state_file="$CLAUDE_CONFIG_DIR/.claude.json"
      else
        claude_state_file="$HOME/.claude.json"
      fi

      pwd_phys="$(pwd -P)"
      candidates+=("$pwd_phys")

      if git_top="$(${lib.getExe pkgs.git} rev-parse --path-format=absolute --show-toplevel 2>/dev/null)" && [[ -n "$git_top" ]]; then
        git_top="$(${lib.getExe' pkgs.coreutils "realpath"} "$git_top" 2>/dev/null || true)"
        if [[ -n "$git_top" && "$git_top" != "$pwd_phys" ]]; then
          candidates+=("$git_top")
        fi
      fi

      if git_common_dir="$(${lib.getExe pkgs.git} rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" && [[ -n "$git_common_dir" ]]; then
        repo_root="$(${lib.getExe' pkgs.coreutils "realpath"} "$(${lib.getExe' pkgs.coreutils "dirname"} "$git_common_dir")" 2>/dev/null || true)"
        if [[ -n "$repo_root" && "$repo_root" != "$pwd_phys" && "$repo_root" != "''${git_top:-}" ]]; then
          candidates+=("$repo_root")
        fi
      fi

      for candidate in "''${candidates[@]}"; do
        jq_args+=("$candidate")
      done

      if [[ -f "$claude_state_file" ]] && ${lib.getExe pkgs.jq} -e '
        . as $root | all($ARGS.positional[]; . as $p | $root.projects[$p].hasTrustDialogAccepted == true)
      ' "$claude_state_file" --args "''${jq_args[@]}" >/dev/null 2>&1; then
        return 0
      fi

      ${lib.getExe' pkgs.coreutils "mkdir"} -p "$(${lib.getExe' pkgs.coreutils "dirname"} "$claude_state_file")" 2>/dev/null || return 0
      if [[ ! -f "$claude_state_file" ]]; then
        ${lib.getExe' pkgs.coreutils "install"} -m 600 /dev/null "$claude_state_file" 2>/dev/null || return 0
        printf '{}\n' > "$claude_state_file"
      fi

      if ${lib.getExe pkgs.jq} -e . "$claude_state_file" >/dev/null 2>&1; then
        # A read-only state directory, as inside Fence, skips seeding.
        tmp="$(${lib.getExe' pkgs.coreutils "mktemp"} "$claude_state_file.XXXXXX" 2>/dev/null)" || return 0
        if ${lib.getExe pkgs.jq} '
          reduce $ARGS.positional[] as $p (.; .projects[$p].hasTrustDialogAccepted = true)
        ' "$claude_state_file" --args "''${jq_args[@]}" > "$tmp"; then
          ${lib.getExe' pkgs.coreutils "mv"} "$tmp" "$claude_state_file"
        else
          ${lib.getExe' pkgs.coreutils "rm"} -f "$tmp"
        fi
      fi
    }

    if [ "''${AGENT_CLAUDE_BYPASS:-0}" = "1" ]; then
      export CLAUDE_CODE_SANDBOXED=1
      seed_claude_project_trust
    fi

    encode_claude_project_path() {
      printf '%s' "$1" | ${lib.getExe pkgs.gnused} 's/[^a-zA-Z0-9]/-/g'
    }

    newest_claude_session_id() {
      local project_path project_dir newest_file newest_time file file_time basename session_id

      project_path="$1"
      project_dir="$claude_config_dir/projects/$(encode_claude_project_path "$project_path")"
      [[ -d "$project_dir" ]] || return 1

      newest_file=""
      newest_time=""
      while IFS= read -r -d "" file; do
        file_time="$(${lib.getExe' pkgs.coreutils "stat"} -c %Y "$file" 2> /dev/null || true)"
        if [[ -n "$file_time" && ( -z "$newest_time" || "$file_time" -gt "$newest_time" ) ]]; then
          newest_time="$file_time"
          newest_file="$file"
        fi
      done < <(${lib.getExe' pkgs.findutils "find"} "$project_dir" -maxdepth 1 -type f -name '*.jsonl' -print0)

      [[ -n "$newest_file" ]] || return 1
      basename="''${newest_file##*/}"
      session_id="''${basename%.jsonl}"
      [[ "$session_id" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]] || return 1
      printf '%s\n' "$session_id"
    }

    # fence-audit passes this local prefix through Fence. Consume it before
    # Claude Code sees the arguments, so it only suppresses the automatic resume.
    claude_resume=1
    if [[ "''${1:-}" == --fresh-session ]]; then
      claude_resume=0
      shift
    fi

    claude_defaults=(--model claude-opus-5-6 --effort high)
    case "''${1:-}" in
      -h | --help | -v | --version | -p | --print | agents | attach | auth | auto-mode | doctor | gateway | import | install | kill | logs | mcp | plugin | plugins | purge | respawn | rm | setup-token | stop | ultrareview | update | upgrade)
        claude_defaults=()
        ;;
      *)
        resume_session="$claude_resume"
        skip_defaults=0
        for arg in "$@"; do
          case "$arg" in
            -p | --print | --bare | --safe-mode)
              skip_defaults=1
              resume_session=0
              break
              ;;
            -c | --continue | -r | --resume | --resume=* | --session-id | --session-id=* | --from-pr | --from-pr=* | --cloud | --cloud=* | --teleport | --teleport=* | --bg | --background | -w | --worktree | --worktree=*)
              resume_session=0
              ;;
          esac
        done
        if [[ "$skip_defaults" == 1 ]]; then
          claude_defaults=()
        elif [[ "$resume_session" == 1 ]]; then
          claude_config_dir="''${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
          claude_resume_session=""
          if ! claude_resume_session="$(newest_claude_session_id "$PWD")"; then
            claude_resume_session=""
          fi
          if [[ -n "$claude_resume_session" ]]; then
            claude_defaults+=(--resume "$claude_resume_session")
          fi
        fi
        ;;
    esac

    claude_plugin_args=(--plugin-dir ${claudeThemePackage})
  '';

  # Home Manager's native `mcpServers` wrapper emits `--mcp-config <path>`
  # before user arguments. Claude Code treats that option as variadic
  # (`<configs...>`), so commands like `claude mcp list` are swallowed as
  # extra config paths. Own the wrapper here with `--mcp-config=<path>`,
  # which keeps argument parsing intact and reads the sops-rendered file.
  claudePackageWithMcp =
    (pkgs.writeShellApplication {
      name = "claude";
      runtimeInputs = [
        pkgs.coreutils
        pkgs.findutils
        pkgs.git
        pkgs.gnused
        pkgs.jq
      ];
      text = ''
        mcp_configs=(
          ${lib.escapeShellArg sharedMcpConfigPath}
          ${lib.escapeShellArg renderedMcpConfigPath}
        )
        claude=${lib.escapeShellArg (lib.getExe' claudePackageWithCredentials "claude")}

        ${claudeEnvironmentExports}

        ${claudeLaunchDefaults}

        claude_permission_args=()
        if [[ "''${FENCE_SANDBOX:-0}" == 1 && "''${AGENT_CLAUDE_BYPASS:-0}" == 1 ]]; then
          claude_permission_args=(--dangerously-skip-permissions)
        fi

        for mcp_config in "''${mcp_configs[@]}"; do
          if [[ -f "$mcp_config" ]]; then
            exec "$claude" "''${claude_plugin_args[@]}" "--mcp-config=$mcp_config" "''${claude_permission_args[@]}" "''${claude_defaults[@]}" "$@"
          fi
        done

        exec "$claude" "''${claude_plugin_args[@]}" "''${claude_permission_args[@]}" "''${claude_defaults[@]}" "$@"
      '';
    }).overrideAttrs
      {
        inherit (claudePackageWithLsp) meta;
      };

  claudeFencedPackage = pkgs.writeShellApplication {
    name = "claude-fenced";
    runtimeInputs = [
      fencePackage
      pkgs.coreutils
      pkgs.findutils
      pkgs.git
      pkgs.gnused
      pkgs.jq
      pkgs.ncurses
    ]
    ++ fenceAgentShare.runtimeInputs
    ++ fenceWaylandBridge.runtimeInputs
    ++ fenceChromium.runtimeInputs
    ++ fenceLogging.runtimeInputs;
    text = ''
      export AGENT_CLAUDE_BYPASS=1
      claude_rea_mcp="''${AGENT_CLAUDE_REA_MCP:-0}"
      unset AGENT_CLAUDE_REA_MCP

      mcp_configs=(
        ${lib.escapeShellArg sharedMcpConfigPath}
        ${lib.escapeShellArg renderedMcpConfigPath}
      )
      mcp_config=""
      tmp_mcp_config=""

      for candidate in "''${mcp_configs[@]}"; do
        if [[ -f "$candidate" ]]; then
          mcp_config="$candidate"
          break
        fi
      done

      if [[ "''${FENCE_SANDBOX:-0}" == 1 ]]; then
        export HERDR_AGENT=claude
        export AGENT_ISOLATION=Fenced

        width="$(tput cols 2>/dev/null || true)"
        case "$width" in
          "" | *[!0-9]*) ;;
          *) export CCSTATUSLINE_WIDTH="$width" ;;
        esac

        ${lib.optionalString reaMcpEnabled ''
          if [[ "$claude_rea_mcp" == 1 ]]; then
            tmp_mcp_config="$(mktemp "''${TMPDIR:-/tmp}/claude-mcp-config.XXXXXX.json")"
            chmod 600 "$tmp_mcp_config"
            # shellcheck disable=SC2329 # Invoked indirectly by the EXIT trap below.
            cleanup_nested_claude_mcp_config() {
              if [[ -n "$tmp_mcp_config" ]]; then
                rm -f -- "$tmp_mcp_config"
              fi
            }
            trap cleanup_nested_claude_mcp_config EXIT

            if [[ -n "$mcp_config" ]]; then
              jq --arg cmd ${lib.escapeShellArg reaCommand} \
                '.mcpServers = ((.mcpServers // {}) + { rea: { type: "stdio", command: $cmd, args: ["--mcp"] } })' \
                "$mcp_config" > "$tmp_mcp_config"
            else
              jq -n --arg cmd ${lib.escapeShellArg reaCommand} \
                '{ mcpServers: { rea: { type: "stdio", command: $cmd, args: ["--mcp"] } } }' \
                > "$tmp_mcp_config"
            fi

            ${claudeEnvironmentExports}
            ${claudeLaunchDefaults}

            claude_status=0
            ${lib.getExe' claudePackageWithCredentials "claude"} "''${claude_plugin_args[@]}" "--mcp-config=$tmp_mcp_config" --dangerously-skip-permissions "''${claude_defaults[@]}" "$@" || claude_status=$?
            exit "$claude_status"
          fi
        ''}

        exec ${lib.getExe' claudePackageWithMcp "claude"} "$@"
      fi

      ${fenceAgentShare.captureShell}
      ${fenceMemoryCap.captureShell}
      ${fenceWaylandBridge.setupShell}
      ${fenceAgentShare.setupShell}
      ${fenceGit.setupShell}
      ${fenceChromium.setupShell}

      fence_log_agent="claude"
      ${fenceLogging.setupShell}

      # herdr identifies a pane's agent from the foreground process group
      # environ. Export the hint host-side so fence and the whole wrapper chain
      # inherit it; an inline post-`--` token would land only inside the sandbox
      # PID namespace, which herdr does not read.
      export HERDR_AGENT=claude

      # shellcheck disable=SC2329 # Invoked indirectly by add_fence_exit_cleanup_hook.
      cleanup_claude_mcp_config() {
        if [[ -n "$tmp_mcp_config" ]]; then
          rm -f -- "$tmp_mcp_config"
        fi
      }

      if [[ -n "$mcp_config" || "$claude_rea_mcp" == 1 ]]; then
        tmp_dir="''${XDG_RUNTIME_DIR:-/tmp}"
        tmp_mcp_config="$(mktemp "$tmp_dir/claude-mcp-config.XXXXXX.json")"
        chmod 600 "$tmp_mcp_config"
        ${
          if reaMcpEnabled then
            ''
              if [[ "$claude_rea_mcp" == 1 ]]; then
                if [[ -n "$mcp_config" ]]; then
                  jq --arg cmd ${lib.escapeShellArg reaCommand} \
                    '.mcpServers = ((.mcpServers // {}) + { rea: { type: "stdio", command: $cmd, args: ["--mcp"] } })' \
                    "$mcp_config" > "$tmp_mcp_config"
                else
                  jq -n --arg cmd ${lib.escapeShellArg reaCommand} \
                    '{ mcpServers: { rea: { type: "stdio", command: $cmd, args: ["--mcp"] } } }' \
                    > "$tmp_mcp_config"
                fi
              else
                cp "$mcp_config" "$tmp_mcp_config"
              fi
            ''
          else
            ''
              if [[ -n "$mcp_config" ]]; then
                cp "$mcp_config" "$tmp_mcp_config"
              else
                rm -f -- "$tmp_mcp_config"
                tmp_mcp_config=""
              fi
            ''
        }
        if [[ -n "$tmp_mcp_config" ]]; then
          fence_args+=(--expose-host-path "$tmp_mcp_config")
          add_fence_exit_cleanup_hook cleanup_claude_mcp_config
        fi
      fi

      ${claudeLaunchDefaults}

      ${fenceMemoryCap.setupShell}

      width="$(tput cols 2>/dev/null || true)"
      # Only Fence enters the empty directory. Herdr opens new panes in the
      # directory of this shell, so this shell stays in the project.
      (
        cd -- "$fence_empty_cwd"
        case "$width" in
          "" | *[!0-9]*)
            if [[ -n "$tmp_mcp_config" ]]; then
              "''${fence_launch[@]}" fence "''${fence_args[@]}" -- "''${fence_env[@]}" "''${fence_direnv[@]}" "CLAUDE_CODE_SANDBOXED=1" "AGENT_CLAUDE_BYPASS=1" "AGENT_ISOLATION=Fenced" ${claudeEnvironmentArgs} ${lib.getExe' claudePackageWithCredentials "claude"} "''${claude_plugin_args[@]}" "--mcp-config=$tmp_mcp_config" --dangerously-skip-permissions "''${claude_defaults[@]}" "$@"
            else
              "''${fence_launch[@]}" fence "''${fence_args[@]}" -- "''${fence_env[@]}" "''${fence_direnv[@]}" "CLAUDE_CODE_SANDBOXED=1" "AGENT_CLAUDE_BYPASS=1" "AGENT_ISOLATION=Fenced" ${claudeEnvironmentArgs} ${lib.getExe' claudePackageWithCredentials "claude"} "''${claude_plugin_args[@]}" --dangerously-skip-permissions "''${claude_defaults[@]}" "$@"
            fi
            ;;
          *)
            if [[ -n "$tmp_mcp_config" ]]; then
              "''${fence_launch[@]}" fence "''${fence_args[@]}" -- "''${fence_env[@]}" "''${fence_direnv[@]}" "CCSTATUSLINE_WIDTH=$width" "CLAUDE_CODE_SANDBOXED=1" "AGENT_CLAUDE_BYPASS=1" "AGENT_ISOLATION=Fenced" ${claudeEnvironmentArgs} ${lib.getExe' claudePackageWithCredentials "claude"} "''${claude_plugin_args[@]}" "--mcp-config=$tmp_mcp_config" --dangerously-skip-permissions "''${claude_defaults[@]}" "$@"
            else
              "''${fence_launch[@]}" fence "''${fence_args[@]}" -- "''${fence_env[@]}" "''${fence_direnv[@]}" "CCSTATUSLINE_WIDTH=$width" "CLAUDE_CODE_SANDBOXED=1" "AGENT_CLAUDE_BYPASS=1" "AGENT_ISOLATION=Fenced" ${claudeEnvironmentArgs} ${lib.getExe' claudePackageWithCredentials "claude"} "''${claude_plugin_args[@]}" --dangerously-skip-permissions "''${claude_defaults[@]}" "$@"
            fi
            ;;
        esac
      )
    '';
  };
  claudeFencedReaPackage = pkgs.writeShellApplication {
    name = "claude-fenced-rea";
    text = ''
      export AGENT_CLAUDE_REA_MCP=1
      exec ${lib.getExe claudeFencedPackage} "$@"
    '';
  };
in
{
  options.claude-code.lspServers = lib.mkOption {
    type = lib.types.attrsOf (lib.types.attrsOf lib.types.anything);
    default = { };
    description = "LSP server configurations contributed by language modules, merged into .lsp.json";
  };

  config = lib.mkIf (host.is.workstation || enabledOnRevan) {
    # Without this match, workers can launch agents and nothing reports it.
    assertions = [
      {
        assertion =
          let
            guard = import ./agent-guard.nix { inherit lib pkgs; };
            guarded = lib.filter (
              group: lib.any (hook: hook.command == guard) group.hooks
            ) config.programs.claude-code.settings.hooks.PreToolUse;
          in
          lib.all (tool: lib.any (group: builtins.match group.matcher tool != null) guarded) [
            "Agent"
            "Task"
          ];
        message = "The Claude Code PreToolUse agent guard must match every tool that launches an agent.";
      }
    ];

    # Report whether Claude Code carries the house style in its system prompt.
    # The pinned output style below is the carriage, so the flag is derived from
    # it: point it at any other style and the Communication Rules tripwire falls
    # back to injecting the full rules on a fresh session.
    agentic.houseStyle.inSystemPrompt."claude-code" =
      config.programs.claude-code.enable && claudeOutputStyle == "house-style";

    home = {
      file = lib.mkMerge [
        (lib.mkIf (lspServers != { }) {
          ".claude/plugins/nix-lsp/.lsp.json".text = builtins.toJSON lspServers;
        })
        {
          ".claude/hooks/herdr-agent-state.sh".source = claudeHerdrScript;
        }
      ];
      packages = [
        ccstatuslinePackage
        claudeAgentAcpPackage
        usageRemainingPackage
        contextUsedPackage
        fastModeIndicatorPackage
      ]
      ++ lib.optional fencedEnabled claudeFencedPackage
      ++ lib.optional (fencedEnabled && reaMcpEnabled) claudeFencedReaPackage;
      # Skip Claude Code's bundled ripgrep in favour of the system binary on
      # PATH. The bundled `rg` crashes on 16 KB-page kernels (Apple Silicon,
      # some Linux configs), silently emptying the file picker. Using the Nix
      # ripgrep is harmless on every other host and avoids the failure mode
      # entirely. See CLAUDE-FUZZY-FINDER-IS-DOGSHIT.md and upstream #11307.
      sessionVariables = {
        USE_BUILTIN_RIPGREP = "0";
      };
    };

    # Disable Claude Code's LSP plugin install prompt. All required LSP servers
    # are provided by Nix, so the recommendation to install them is noise. The
    # kill switch is the undocumented `lspRecommendationDisabled` key (verified
    # from the decompiled source); it must live in the mutable runtime file
    # `~/.claude.json`, not in settings.json (which would reject it on schema
    # validation). Claude Code rewrites `~/.claude.json` at runtime (OAuth,
    # caches, per-project state), so the key is merged in idempotently rather
    # than declared as a read-only symlink.
    home.activation.claudeCodeDisableLspPrompt = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      claude_config=${lib.escapeShellArg "${config.home.homeDirectory}/.claude.json"}
      jq=${lib.getExe pkgs.jq}

      # Start from an empty object when the file does not exist yet.
      if [[ ! -f "$claude_config" ]]; then
        ${pkgs.coreutils}/bin/install -m 600 /dev/null "$claude_config"
        echo '{}' > "$claude_config"
      fi

      # Skip silently if the file is unreadable as JSON (corrupt or empty).
      # This step shares one script with every other activation step, so it
      # must not exit.
      if "$jq" -e . "$claude_config" >/dev/null 2>&1; then
        tmp="$(${pkgs.coreutils}/bin/mktemp "$claude_config.XXXXXX")"
        if "$jq" '.lspRecommendationDisabled = true' "$claude_config" > "$tmp"; then
          ${pkgs.coreutils}/bin/mv "$tmp" "$claude_config"
        else
          ${pkgs.coreutils}/bin/rm -f "$tmp"
        fi
      fi
    '';

    # Disable the diff panel Claude Code 2.1.260 added. In fullscreen rendering
    # the panel auto-opens beside the conversation at 144 columns or wider (110
    # once the user has opened it manually) and the open state persists across
    # sessions. The kill switch is the persisted `diffSidebarOpen` key: when it
    # is false the auto-open gate returns false before any width, fullscreen,
    # or git-repository check. The key lives in the mutable runtime file
    # `~/.claude.json`, not in settings.json (which rejects unknown keys), so
    # it is merged in idempotently like `lspRecommendationDisabled` above.
    home.activation.claudeCodeDisableDiffPanel = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      claude_config=${lib.escapeShellArg "${config.home.homeDirectory}/.claude.json"}
      jq=${lib.getExe pkgs.jq}

      # Start from an empty object when the file does not exist yet.
      if [[ ! -f "$claude_config" ]]; then
        ${pkgs.coreutils}/bin/install -m 600 /dev/null "$claude_config"
        echo '{}' > "$claude_config"
      fi

      # Skip silently if the file is unreadable as JSON (corrupt or empty).
      # This step shares one script with every other activation step, so it
      # must not exit.
      if "$jq" -e . "$claude_config" >/dev/null 2>&1; then
        tmp="$(${pkgs.coreutils}/bin/mktemp "$claude_config.XXXXXX")"
        if "$jq" '.diffSidebarOpen = false' "$claude_config" > "$tmp"; then
          ${pkgs.coreutils}/bin/mv "$tmp" "$claude_config"
        else
          ${pkgs.coreutils}/bin/rm -f "$tmp"
        fi
      fi
    '';

    # Pre-seed project trust for all personal development roots and repair any
    # existing `.projects` entries under the workspace trees that `IS_DEMO=1`
    # left stuck at `hasTrustDialogAccepted: false`.
    home.activation.claudeCodeSeedProjectTrust = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      claude_config=${lib.escapeShellArg "${config.home.homeDirectory}/.claude.json"}
      jq=${lib.getExe pkgs.jq}

      # Start from an empty object when the file does not exist yet.
      if [[ ! -f "$claude_config" ]]; then
        ${pkgs.coreutils}/bin/install -m 600 /dev/null "$claude_config"
        echo '{}' > "$claude_config"
      fi

      # Skip silently if the file is unreadable as JSON (corrupt or empty).
      # This step shares one script with every other activation step, so it
      # must not exit.
      ${import ../work-repositories.nix { inherit config pkgs; }}
      if "$jq" -e . "$claude_config" >/dev/null 2>&1; then
        tmp="$(${pkgs.coreutils}/bin/mktemp "$claude_config.XXXXXX")"
        if "$jq" \
          --argjson workRepositories "$work_repositories" \
          --argjson roots ${
            lib.escapeShellArg (
              builtins.toJSON [
                "${config.home.homeDirectory}/Chainguard"
                "${config.home.homeDirectory}/Chainguard/_worktrees"
                "${config.home.homeDirectory}/Development"
                "${config.home.homeDirectory}/Development/_worktrees"
                "${config.home.homeDirectory}/Volatile"
                "${config.home.homeDirectory}/Zero"
                "${config.home.homeDirectory}/Zero/nix-config"
              ]
            )
          } \
          --argjson prefixes ${
            lib.escapeShellArg (
              builtins.toJSON [
                "${config.home.homeDirectory}/Chainguard"
                "${config.home.homeDirectory}/Development"
                "${config.home.homeDirectory}/Volatile"
                "${config.home.homeDirectory}/Zero"
              ]
            )
          } \
          '
            .projects = ((.projects // {}) | with_entries(
              .key as $k
              | if any($prefixes[]; . as $pfx | ($k == $pfx) or ($k | startswith($pfx + "/"))) then
                  .value.hasTrustDialogAccepted = true
                else
                  .
                end
            ))
            | reduce ($roots + $workRepositories)[] as $r (.; .projects[$r].hasTrustDialogAccepted = true)
          ' "$claude_config" > "$tmp"; then
          ${pkgs.coreutils}/bin/mv "$tmp" "$claude_config"
        else
          ${pkgs.coreutils}/bin/rm -f "$tmp"
        fi
      fi
    '';

    # Declarative configuration for ccstatusline.
    # Settings are written to ~/.config/ccstatusline/settings.json, which is the
    # default path the tool reads on startup. The status line command is injected
    # into Claude Code's settings.json by the claude-code Home Manager module.
    #
    # The file must match ccstatusline's current schema version exactly. When
    # the version is older, ccstatusline migrates the settings and writes the
    # result back to the file. The file is a read-only Nix store symlink, so the
    # write fails and ccstatusline falls back to its defaults with an
    # "invalid config" badge. Bump the version and the migrated fields together
    # whenever the pinned ccstatusline changes its schema.
    xdg.configFile."ccstatusline/settings.json".text = builtins.toJSON {
      version = 4;
      # Plain values required: builtins.toJSON serialises lib.mkDefault wrappers
      # verbatim as attribute sets, which fails ccstatusline's Zod schema validation.
      flexMode = "full";
      compactThreshold = 60;
      colorLevel = 2;
      defaultPadding = "";
      defaultSeparator = " ${builtins.fromJSON "\"\\u00B7\""} ";
      inheritSeparatorColors = false;
      globalBold = false;
      powerline = {
        enabled = false;
        separators = [ "\uE0B0" ];
        separatorInvertBackground = [ false ];
        startCaps = [ ];
        endCaps = [ ];
        autoAlign = false;
      };
      lines = [
        (
          [
            # Single-line layout mirroring the Codex status line ordering as
            # closely as ccstatusline permits. Claude has no native equivalents
            # for Codex run-state, fast-mode, or permissions segments.
            # Model and thinking effort joined by a space, matching the Codex
            # status line's model-with-reasoning segment. The merge fields join
            # each item to the next without the " · " separator, and the
            # single-space custom-text supplies the gap.
            {
              id = "1";
              type = "model";
              color = ccColor "yellow";
              rawValue = true;
              merge = "no-padding";
            }
            {
              id = "15";
              type = "custom-text";
              color = ccColor "yellow";
              customText = " ";
              merge = "no-padding";
            }
            {
              id = "2";
              type = "thinking-effort";
              color = ccColor "yellow";
              rawValue = true;
            }
            # Fast-mode state after the thinking effort, mirroring the Codex
            # status line's fast-mode position and Pi's service-tier segment.
            {
              id = "14";
              type = "custom-command";
              color = ccColor "mauve";
              commandPath = lib.getExe' fastModeIndicatorPackage "ccstatusline-fast-mode";
              timeout = 1000;
            }
            # Show the git repository root's name, matching the Codex
            # `project-name` item and Pi's `cwd-basename` widget. The cwd
            # widget cannot render a bare basename (its segments mode always
            # prefixes "…/"), so the git root widget carries the segment, and
            # `hide = "no-git"` omits it outside a repository as Codex does.
            # Schema v4 replaced the per-flag `hideNoGit` key with this list.
            {
              id = "3";
              type = "git-root-dir";
              color = ccColor "green";
              rawValue = true;
              metadata = {
                hide = "no-git";
              };
            }
          ]
          ++ [
            {
              id = "4";
              type = "custom-text";
              color = ccColor "red";
              customText = "5h ";
              merge = "no-padding";
            }
            {
              id = "5";
              type = "custom-command";
              color = ccColor "red";
              commandPath = "${lib.getExe usageRemainingPackage} five_hour";
              timeout = 1000;
            }
            {
              id = "6";
              type = "custom-text";
              color = ccColor "red";
              customText = "weekly ";
              merge = "no-padding";
            }
            {
              id = "7";
              type = "custom-command";
              color = ccColor "red";
              commandPath = "${lib.getExe usageRemainingPackage} seven_day";
              timeout = 1000;
            }
          ]
          ++ [
            {
              id = "8";
              type = "context-window";
              color = ccColor "peach";
              rawValue = true;
              merge = "no-padding";
            }
            {
              id = "9";
              type = "custom-text";
              color = ccColor "peach";
              customText = " window";
            }
            {
              id = "10";
              type = "custom-text";
              color = ccColor "peach";
              customText = "Context ";
              merge = "no-padding";
            }
            {
              id = "11";
              type = "custom-command";
              color = ccColor "peach";
              commandPath = lib.getExe contextUsedPackage;
              timeout = 1000;
              merge = "no-padding";
            }
            {
              id = "12";
              type = "custom-text";
              color = ccColor "peach";
              customText = " used";
            }
            {
              id = "13";
              type = "custom-command";
              color = ccColor "mauve";
              commandPath = "${lib.getExe pkgs.bash} -c 'printf \"%s\\n\" \"\${AGENT_ISOLATION:-Unfenced}\"'";
              timeout = 1000;
            }
          ]
        )
      ];
    };

    programs = {
      claude-code = {
        enable = true;
        package = claudePackageWithMcp;
        settings = lib.mkMerge [
          {
            fastMode = false;
            fastModePerSessionOptIn = true;
            switchModelsOnFlag = false;

            # MCP servers are selected by the shared MCP mixin. Project
            # MCP servers remain opt-in instead of being silently trusted, and
            # claude.ai connectors stay off in both terminal and Zed ACP runs.
            enableAllProjectMcpServers = false;
            disableClaudeAiConnectors = true;

            # Approve named servers from a project `.mcp.json` without
            # trusting every project server. `nixos` is the mcp-nixos
            # reference server that this repository's own `.mcp.json`
            # declares, and AGENTS.md makes it the primary source for NixOS,
            # Home Manager, and nix-darwin option lookups. Note the approval
            # matches by name, so any project declaring a server called
            # `nixos` is approved too.
            enabledMcpjsonServers = [ "nixos" ];

            theme = "custom:catppuccin:catppuccin-mocha";
            tui = "fullscreen";

            # Route all web search and fetch through the Exa MCP server. Deny the
            # built-in WebSearch and WebFetch tools by bare name, which removes them
            # from the model's tool list entirely (no wasted turn). MCP tools match
            # by their `mcp__*` prefix, so the Exa tools stay available. Note this
            # also stops Claude reading a pasted URL with WebFetch; it uses Exa fetch
            # instead.
            permissions = {
              deny = [
                "WebSearch"
                "WebFetch"
              ];
            };

            # Never surface the in-product feedback survey.
            feedbackSurveyRate = 0;

            # Disable the rotating tips shown on the spinner line.
            spinnerTipsEnabled = false;

            # Disable the "while you were away" recap shown after returning to a
            # session. It restates context already on screen.
            awaySummaryEnabled = false;

            # Disable idle compaction, which runs a lossy summary at ~54 minutes
            # idle whenever context exceeds 200K tokens and replaces the terminal
            # history immediately. On a 1M context window that fires well before
            # compaction is needed.
            idleCompaction = false;

            # Disable Claude Code's bundled skills and workflows and stop
            # syncing plugins or skills from the claude.ai account. This
            # repository provides its own skills, commands, and plugins through
            # Nix, so external sets stay off to cut noise. Note this also
            # removes bundled slash commands such as /review and /simplify.
            disableBundledSkills = true;
            syncClaudeAiPlugins = false;
            syncClaudeAiSkills = false;

            # Pin the house-style output style. It carries the Communication
            # Rules in the system prompt beside Claude Code's own prompt.
            # keep-coding-instructions keeps the built-in coding section on the
            # full system prompt. The shorter prompt that newer models use has
            # no such section, so there the field has no effect. Pinning the
            # value also stops a stray project or plugin style being picked up
            # and taking over. The tripwire's carriage flag above reads the
            # same binding, so the two cannot drift.
            outputStyle = claudeOutputStyle;

            # Disable Claude Code's built-in auto memory. The user runs a
            # centralised memory system instead. The `CLAUDE_CODE_DISABLE_AUTO_MEMORY`
            # environment variable is set too so the opt-out holds across
            # versions.
            autoMemoryEnabled = false;

            # Fully disable desktop and terminal notifications. The
            # `notifications_disabled` channel silences every notification path;
            # the default `auto` would emit desktop notifications in iTerm2,
            # Ghostty, and Kitty.
            preferredNotifChannel = "notifications_disabled";

            # Keep Claude Code out of Git commit and pull request attribution.
            attribution = {
              commit = "";
              pr = "";
            };

            # Render the status bar with ccstatusline from Claude Code's
            # status-line JSON payload.
            statusLine = {
              type = "command";
              command = lib.getExe ccstatuslinePackage;
              padding = 0;
            };

            # Replace the built-in `@` file picker with `fd | fzf --filter`.
            # The built-in matcher is a bespoke subsequence scorer capped at 15
            # results and gated on `git ls-files`, so untracked or word-fragment
            # queries fail. Claude Code invokes this command per keystroke with
            # JSON `{"query": "..."}` on stdin. See ./file-suggestion for the
            # script body and CLAUDE-FUZZY-FINDER-IS-DOGSHIT.md for context.
            fileSuggestion = {
              type = "command";
              command = lib.getExe fileSuggestionCommand;
            };
          }
          (lib.mkIf communicationRules.enable {
            hooks = claudeCodeTripwireHooks;
          })
          {
            hooks = claudeHerdrHooks;
          }
          {
            hooks = claudeHerdrDispModelHooks;
          }
          {
            hooks = claudeLeafHooks;
          }
          (lib.optionalAttrs host.is.linux {
            skipDangerousModePermissionPrompt = true;
          })
        ];
      };
    };
  };
}
