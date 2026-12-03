{
  catppuccinPalette,
  config,
  inputs,
  lib,
  noughtyLib,
  pkgs,
  ...
}:
let
  inherit (config.noughty) host;
  inherit (pkgs.stdenv.hostPlatform) system;
  aiSopsFile = ../../../../secrets/ai.yaml;
  fencedEnabled = !host.is.server;
  reaMcpEnabled = config.agentic.rea.enable;
  reaCommand = lib.getExe config.agentic.rea.package;
  piMcpConfigPath = "${config.home.homeDirectory}/.pi/agent/mcp-adapter.json";
  # Work hosts carry the "cg" tag and exclude the personal OpenCode key.
  opencodeEnabled = !noughtyLib.hostHasTag "cg";
  # Use Node mode to retain the SDK modules that pi-subagents imports.
  piPackage = (inputs.llm-agents.packages.${system}.pi.override { useBun = false; }).overrideAttrs {
    # Retain the SDK dependency tree for native background sessions.
    dontNpmPrune = true;
  };
  herdrIntegrations = pkgs.herdr-integrations;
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
  piShared = import ./shared.nix;
  piAgentGuardExtension =
    builtins.replaceStrings
      [ "@agentCli@" ]
      [
        (builtins.toJSON (
          import ../claude-code/agent-guard.nix {
            inherit lib pkgs;
            agentCliPattern = true;
          }
        ))
      ]
      (builtins.readFile ./extensions/agent-guard/index.ts);
  # Keep sibling imports valid when Pi resolves extension symlinks.
  piExtensionSources = "${./extensions}";
  inherit (piShared)
    piMcpAdapterSource
    piSubagentsConfig
    piSubagentsSource
    ;
  piLensVersion = "4.5.2";
  # pi-lens imports the compiler API at runtime, but 4.5.2 omits TypeScript
  # from its runtime dependencies. Keep it as a direct Pi npm dependency until the
  # upstream package restores TypeScript to dependencies.
  piLensTypescriptVersion = "7.0.2";
  piFooterVersion = "0.5.1";
  piSubCoreVersion = "1.5.0";
  # pi-cc-header 1.1.1 ships a native read-only config mode for declarative
  # setups (`ccHeader.readOnlyConfig` in Pi's settings.json). It replaces the
  # local writable-state patch that earlier releases needed, so the extension
  # loads straight from the npm package again.
  piCcHeaderVersion = "1.1.1";
  # pi-pretty re-renders built-in tool output (read, bash, ls, find, grep) and
  # replaces find/grep with its bundled FFF frecency search. Do not install
  # pi-fff alongside it: both would claim the same built-in tool names.
  piPrettyVersion = "0.10.2";
  rpivAskUserQuestionVersion = "2.15.0";
  piTasksVersion = "0.9.1";
  piLensSource = "npm:pi-lens@${piLensVersion}";
  piLensTypescriptSource = "npm:typescript@${piLensTypescriptVersion}";
  piFooterSource = "npm:pi-footer@${piFooterVersion}";
  piSubCoreSource = "npm:@marckrenn/pi-sub-core@${piSubCoreVersion}";
  piCcHeaderSource = "npm:pi-cc-header@${piCcHeaderVersion}";
  piPrettySource = "npm:@heyhuynhgiabuu/pi-pretty@${piPrettyVersion}";
  rpivAskUserQuestionSource = "npm:@juicesharp/rpiv-ask-user-question@${rpivAskUserQuestionVersion}";
  piTasksSource = "npm:@tintinweb/pi-tasks@${piTasksVersion}";
  piAssistant = config.agentic.assistants.pi;
  communicationRules = config.agentic.communicationRules;
  mcpServerDefs = import ../mcp/servers.nix { inherit config pkgs; };
  anthropicApiKeyShell = lib.optionalString config.agentic.personalComputer ''
    anthropic_api_key_path="${config.sops.secrets.ANTHROPIC_API_KEY.path}"
    if [ ! -r "$anthropic_api_key_path" ]; then
      echo "pi: Anthropic API key secret is missing or unreadable: $anthropic_api_key_path" >&2
      exit 1
    fi

    ANTHROPIC_API_KEY="$(cat "$anthropic_api_key_path")"
    export ANTHROPIC_API_KEY
  '';
  piThemeName = "catppuccin-${catppuccinPalette.flavor}";
  piCatppuccinTheme =
    let
      getColor = colorName: catppuccinPalette.getColor colorName;
    in
    {
      "$schema" =
        "https://raw.githubusercontent.com/badlogic/pi-mono/main/packages/coding-agent/src/modes/interactive/theme/theme-schema.json";
      name = piThemeName;
      vars = lib.genAttrs [
        "rosewater"
        "flamingo"
        "pink"
        "mauve"
        "red"
        "maroon"
        "peach"
        "yellow"
        "green"
        "teal"
        "sky"
        "sapphire"
        "blue"
        "lavender"
        "text"
        "subtext1"
        "subtext0"
        "overlay2"
        "overlay1"
        "overlay0"
        "surface2"
        "surface1"
        "surface0"
        "base"
        "mantle"
        "crust"
      ] getColor;
      colors = {
        inherit (catppuccinPalette) accent;
        border = "surface2";
        borderAccent = "blue";
        borderMuted = "surface0";
        success = "green";
        error = "red";
        warning = "yellow";
        muted = "subtext0";
        dim = "overlay0";
        text = "text";
        thinkingText = "overlay2";

        selectedBg = "surface0";
        userMessageBg = "mantle";
        userMessageText = "yellow";
        customMessageBg = "surface0";
        customMessageText = "text";
        customMessageLabel = "mauve";
        toolPendingBg = "mantle";
        toolSuccessBg = "#282839";
        toolErrorBg = "#282839";
        toolTitle = "sapphire";
        toolOutput = "subtext1";

        mdHeading = "mauve";
        mdLink = "blue";
        mdLinkUrl = "sapphire";
        mdCode = "teal";
        mdCodeBlock = "text";
        mdCodeBlockBorder = "surface1";
        mdQuote = "subtext0";
        mdQuoteBorder = "surface1";
        mdHr = "surface1";
        mdListBullet = "peach";

        toolDiffAdded = "green";
        toolDiffRemoved = "red";
        toolDiffContext = "overlay1";

        syntaxComment = "overlay1";
        syntaxKeyword = "mauve";
        syntaxFunction = "blue";
        syntaxVariable = "text";
        syntaxString = "green";
        syntaxNumber = "peach";
        syntaxType = "yellow";
        syntaxOperator = "sky";
        syntaxPunctuation = "overlay2";

        thinkingOff = "surface1";
        thinkingMinimal = "overlay0";
        thinkingLow = "sapphire";
        thinkingMedium = "blue";
        thinkingHigh = "mauve";
        thinkingXhigh = "pink";
        bashMode = "peach";
      };
      export = {
        pageBg = "base";
        cardBg = "mantle";
        infoBg = "surface0";
      };
    };

  # Pi's npm package installer uses global npm operations. Nix's default npm
  # global prefix is the read-only store, so give Pi a user-owned prefix while
  # keeping the npm binary itself from Nixpkgs. Keep routine npm advisory
  # chatter quiet while preserving npm errors and exit status.
  piNpmPackage = pkgs.writeShellApplication {
    name = "pi-npm";
    runtimeInputs = [ pkgs.nodejs ];
    text = ''
      export NPM_CONFIG_PREFIX="${config.home.homeDirectory}/.pi/agent/npm-global"
      export NPM_CONFIG_AUDIT=false
      export NPM_CONFIG_FUND=false
      export NPM_CONFIG_LOGLEVEL=error

      exec npm --loglevel=error --no-audit --no-fund "$@"
    '';
  };

  piWrapperPackage = pkgs.writeShellApplication {
    name = "pi";
    runtimeInputs = [
      piPackage
      pkgs.coreutils
      pkgs.jq
    ];
    text = ''
      # Reinforce telemetry-off at runtime; the env var overrides the setting.
      export PI_TELEMETRY=0

      ${anthropicApiKeyShell}

      # pi-sub-core reads Anthropic quota data from the OAuth usage endpoint.
      # Reuse Claude Code's login token when available; API keys cannot query
      # the plan quota windows.
      claude_config_dir="''${CLAUDE_CONFIG_DIR:-${config.home.homeDirectory}/.claude}"
      claude_credentials_path="$claude_config_dir/.credentials.json"
      if [ -z "''${ANTHROPIC_OAUTH_TOKEN:-}" ] && [ -r "$claude_credentials_path" ]; then
        anthropic_oauth_token="$(
          jq --raw-output '
            (.claudeAiOauth.scopes // []) as $scopes
            | .claudeAiOauth.accessToken? as $token
            | if (($scopes | index("user:profile")) and ($token | type == "string") and ($token | length > 0))
              then $token
              else empty
              end
          ' "$claude_credentials_path" 2>/dev/null || true
        )"
        if [ -n "$anthropic_oauth_token" ]; then
          ANTHROPIC_OAUTH_TOKEN="$anthropic_oauth_token"
          export ANTHROPIC_OAUTH_TOKEN
        fi
      fi

      gemini_api_key_path="${config.sops.secrets.GEMINI_API_KEY.path}"
      if [ -r "$gemini_api_key_path" ]; then
        GEMINI_API_KEY="$(cat "$gemini_api_key_path")"
        export GEMINI_API_KEY
        GOOGLE_GENERATIVE_AI_API_KEY="$GEMINI_API_KEY"
        export GOOGLE_GENERATIVE_AI_API_KEY
      fi

      baseten_api_key_path="${config.sops.secrets.BASETEN_API_KEY.path}"
      if [ -r "$baseten_api_key_path" ]; then
        BASETEN_API_KEY="$(cat "$baseten_api_key_path")"
        export BASETEN_API_KEY
      fi

      opencode_api_key_path="${if opencodeEnabled then config.sops.secrets.OPENCODE_API_KEY.path else ""}"
      if [ -n "$opencode_api_key_path" ] && [ -r "$opencode_api_key_path" ]; then
        OPENCODE_API_KEY="$(cat "$opencode_api_key_path")"
        export OPENCODE_API_KEY
      fi

      if [ "''${NOUGHTY_AGENT_LAUNCH_COMMAND:-pi}" = "pi-fenced" ]; then
        export NOUGHTY_AGENT_ISOLATION="Fenced"
      else
        export NOUGHTY_AGENT_ISOLATION="Unfenced"
      fi

      # Resume the most recent session by default. Skipped for management
      # subcommands (install, update, ...), headless `-p` and `--mode` runs
      # (pi-acp starts `pi --mode rpc`), and when the caller already selects
      # a session, so those paths are untouched.
      pi_mcp_config="''${NOUGHTY_PI_MCP_CONFIG:-}"
      unset NOUGHTY_PI_MCP_CONFIG
      pi_mcp_args=()
      pi_resume=(--continue)
      # fence-audit passes this local prefix through Fence. Consume it before
      # Pi sees the arguments, so it only suppresses the automatic resume.
      if [ "''${1:-}" = "--noughty-fresh" ]; then
        pi_resume=()
        shift
      fi
      case "''${1:-}" in
        install | remove | uninstall | update | list | config | -h | --help | -v | --version)
          pi_resume=()
          ;;
        *)
          if [ -n "$pi_mcp_config" ]; then
            pi_mcp_args=(--mcp-config "$pi_mcp_config")
          fi
          for arg in "$@"; do
            case "$arg" in
              -c | --continue | -r | --resume | --session | --session-id | --fork | --no-session | -p | --print | --mode)
                pi_resume=()
                break
                ;;
            esac
          done
          ;;
      esac

      # Pi enables built-in tools (read, bash, edit, write, grep, find, ls)
      # and discovered extension tools by default. Do not inject `--tools`
      # here: that flag is a strict allowlist that applies to built-in,
      # extension, and custom tools, so injecting only the built-in names
      # would hide every extension tool (subtask, lens, footer widgets,
      # MCP/adapter tools, etc.). Per-agent allowlists are expressed in the
      # agent's Pi-native frontmatter (`pi.tools` in `header.toml`).
      exec "${lib.getExe piPackage}" "''${pi_mcp_args[@]}" "''${pi_resume[@]}" "$@"
    '';
  };

  piFencedPackage = pkgs.writeShellApplication {
    name = "pi-fenced";
    runtimeInputs = [
      fencePackage
    ]
    ++ lib.optionals reaMcpEnabled [
      pkgs.coreutils
      pkgs.jq
    ]
    ++ fenceAgentShare.runtimeInputs
    ++ fenceWaylandBridge.runtimeInputs
    ++ fenceChromium.runtimeInputs
    ++ fenceLogging.runtimeInputs;
    text = ''
      ${lib.optionalString reaMcpEnabled ''
        pi_rea_mcp="''${NOUGHTY_PI_REA_MCP:-0}"
      ''}
      unset NOUGHTY_PI_REA_MCP

      if [[ "''${FENCE_SANDBOX:-0}" == 1 ]]; then
        export HERDR_AGENT=pi
        export NOUGHTY_AGENT_LAUNCH_COMMAND="pi-fenced"
        ${lib.optionalString reaMcpEnabled ''
          if [[ "$pi_rea_mcp" == 1 ]]; then
            tmp_pi_mcp="$(mktemp "''${TMPDIR:-/tmp}/pi-mcp-config.XXXXXX.json")"
            chmod 600 "$tmp_pi_mcp"
            # shellcheck disable=SC2329 # Invoked indirectly by the EXIT trap below.
            cleanup_nested_pi_mcp_config() {
              if [[ -n "$tmp_pi_mcp" ]]; then
                rm -f -- "$tmp_pi_mcp"
              fi
            }
            trap cleanup_nested_pi_mcp_config EXIT

            pi_mcp_source=${lib.escapeShellArg piMcpConfigPath}
            if [[ -f "$pi_mcp_source" ]]; then
              jq --arg cmd ${lib.escapeShellArg reaCommand} \
                '.mcpServers = ((.mcpServers // {}) + { rea: { type: "stdio", command: $cmd, args: ["--mcp"], enabled: true, directTools: false, lifecycle: "eager" } })' \
                "$pi_mcp_source" > "$tmp_pi_mcp"
            else
              jq -n --arg cmd ${lib.escapeShellArg reaCommand} \
                '{ mcpServers: { rea: { type: "stdio", command: $cmd, args: ["--mcp"], enabled: true, directTools: false, lifecycle: "eager" } } }' \
                > "$tmp_pi_mcp"
            fi

            pi_status=0
            NOUGHTY_PI_MCP_CONFIG="$tmp_pi_mcp" ${lib.getExe' piWrapperPackage "pi"} "$@" || pi_status=$?
            exit "$pi_status"
          fi
        ''}
        exec ${lib.getExe' piWrapperPackage "pi"} "$@"
      fi

      ${fenceAgentShare.captureShell}
      ${fenceMemoryCap.captureShell}
      ${fenceWaylandBridge.setupShell}
      ${fenceAgentShare.setupShell}
      ${fenceGit.setupShell}
      ${fenceChromium.setupShell}

      fence_log_agent="pi"
      ${fenceLogging.setupShell}

      ${lib.optionalString reaMcpEnabled ''
        tmp_pi_mcp=""
        # shellcheck disable=SC2329 # Invoked indirectly by add_fence_exit_cleanup_hook.
        cleanup_pi_mcp_config() {
          if [[ -n "$tmp_pi_mcp" ]]; then
            rm -f -- "$tmp_pi_mcp"
          fi
        }

        if [[ "$pi_rea_mcp" == 1 ]]; then
          tmp_pi_mcp="$(mktemp "''${TMPDIR:-/tmp}/pi-mcp-config.XXXXXX.json")"
          chmod 600 "$tmp_pi_mcp"
          pi_mcp_source=${lib.escapeShellArg piMcpConfigPath}
          if [[ -f "$pi_mcp_source" ]]; then
            jq --arg cmd ${lib.escapeShellArg reaCommand} \
              '.mcpServers = ((.mcpServers // {}) + { rea: { type: "stdio", command: $cmd, args: ["--mcp"], enabled: true, directTools: false, lifecycle: "eager" } })' \
              "$pi_mcp_source" > "$tmp_pi_mcp"
          else
            jq -n --arg cmd ${lib.escapeShellArg reaCommand} \
              '{ mcpServers: { rea: { type: "stdio", command: $cmd, args: ["--mcp"], enabled: true, directTools: false, lifecycle: "eager" } } }' \
              > "$tmp_pi_mcp"
          fi
          fence_args+=(--expose-host-path "$tmp_pi_mcp")
          fence_env+=("NOUGHTY_PI_MCP_CONFIG=$tmp_pi_mcp")
          add_fence_exit_cleanup_hook cleanup_pi_mcp_config
        fi
      ''}

      fence_mount=()
      ${lib.optionalString host.is.linux ''
        pi_fff_dir="$HOME/.pi/agent/pi-pretty/fff"
        mkdir -p -- "$pi_fff_dir"
        fence_mount=(
          ${lib.getExe pkgs.bubblewrap} --bind / / --dev-bind /dev /dev --perms 0700 --tmpfs "$pi_fff_dir" --
        )
        fence_args+=(--expose-host-path-rw "$pi_fff_dir")
      ''}

      # herdr identifies a pane's agent from the foreground process group
      # environ. Export the hint host-side so fence and the whole wrapper chain
      # inherit it; an inline post-`--` token would land only inside the sandbox
      # PID namespace, which herdr does not read.
      export HERDR_AGENT=pi

      export NOUGHTY_AGENT_LAUNCH_COMMAND="pi-fenced"
      ${fenceMemoryCap.setupShell}
      cd -- "$fence_empty_cwd"
      "''${fence_launch[@]}" "''${fence_mount[@]}" fence "''${fence_args[@]}" -- "''${fence_env[@]}" "''${fence_direnv[@]}" ${lib.getExe' piWrapperPackage "pi"} "$@"
    '';
  };
  piFencedReaPackage = pkgs.writeShellApplication {
    name = "pi-fenced-rea";
    text = ''
      export NOUGHTY_PI_REA_MCP=1
      exec ${lib.getExe piFencedPackage} "$@"
    '';
  };
  piShellAliases = lib.optionalAttrs fencedEnabled (
    {
      pi-fenced = lib.getExe piFencedPackage;
    }
    // lib.optionalAttrs reaMcpEnabled {
      pi-fenced-rea = lib.getExe piFencedReaPackage;
    }
  );

  piSettings = {
    defaultProvider = "google";
    defaultModel = "gemini-4-neon";
    defaultThinkingLevel = "medium";
    thinkingBudgets = {
      minimal = 1024;
      low = 4096;
      medium = 10240;
      high = 32768;
      xhigh = 64000;
    };
    hideThinkingBlock = true;
    enabledModels = [
      "anthropic/claude-fable-5-2"
      "anthropic/claude-haiku-5-5"
      "anthropic/claude-opus-5-5"
      "anthropic/claude-sonnet-5-5"
      "google/gemini-4-neon"
      "google/gemini-4-carbon"
      "google/gemini-4-hydrogen"
      "google/gemini-3.8-flash"
      "openai-codex/gpt-6.2-astra"
      "openai-codex/gpt-6.2-sol"
      "openai-codex/gpt-6.1-terra"
      "openai-codex/gpt-6-luna"
      "opencode-go/glm-5.3-flash"
      "opencode-go/glm-5.3"
    ];

    theme = piThemeName;
    quietStartup = true;
    clearOnStart = true;
    collapseChangelog = true;
    enableInstallTelemetry = false;
    enableAnalytics = false;
    doubleEscapeAction = "tree";
    treeFilterMode = "default";
    autocompleteMaxVisible = 8;
    # Let the terminal emulator draw the cursor, which restores WezTerm's
    # blinking Catppuccin cursor and trail. Pi's editor still paints its own
    # inverse block on top; the local hardware-cursor extension strips that
    # block while this key is true, and is inert when this key is false.
    showHardwareCursor = true;

    compaction = {
      enabled = true;
      keepRecentTokens = 20000;
    };
    retry = {
      enabled = true;
      maxRetries = 5;
      baseDelayMs = 3000;
      provider = {
        maxRetries = 3;
        maxRetryDelayMs = 120000;
      };
    };
    markdown.codeBlockIndent = " ";
    warnings.anthropicExtraUsage = true;

    # Declarative pi-cc-header configuration. `readOnlyConfig` stops the
    # extension writing this settings file, which Home Manager owns, so header
    # toggles such as /htg apply for the current session only. The remaining
    # keys pre-configure the header: `color = "b"` selects the blue logo.
    ccHeader = {
      readOnlyConfig = true;
      color = "b";
      slogan = "May Pi serve you well";
    };

    # Exact npm versions and Git revisions stay pinned during package updates.
    packages = [
      piMcpAdapterSource
      piSubagentsSource
      piLensSource
      {
        source = piLensTypescriptSource;
        extensions = [ ];
        skills = [ ];
        prompts = [ ];
        themes = [ ];
      }
      piFooterSource
      piSubCoreSource
      piCcHeaderSource
      piPrettySource
      rpivAskUserQuestionSource
      piTasksSource
    ];

    extensions = [ "-builtin:mcp" ];
    skills = [
      "skills"
    ];
    prompts = [
      "prompts/*.md"
    ];
    themes = [
      "themes/*.json"
    ];
    enableSkillCommands = true;
    npmCommand = [ "${piNpmPackage}/bin/pi-npm" ];

  };

  piMcpConfig = {
    settings = {
      # Keep direct tools opt-in per server. Project-level
      # `.pi/mcp-adapter.json` can override these settings.
      directTools = false;
      disableProxyTool = false;
      # Silence the advisory shown when 75 or more direct tools resolve. The
      # work hosts intentionally register the full Chainguard tool set, so
      # the count is a requirement, not an accident.
      warnOnLargeDirectTools = false;
      autoAuth = false;
      sampling = false;
      samplingAutoApprove = false;
    };
    # The adapter shallow-merges files by server name, so Pi-specific
    # `directTools` preferences must include full server entries rather than
    # partial overrides.
    mcpServers = mcpServerDefs.piServers;
  };

  piKeybindings = {
    # Unify quit across agents on Ctrl+D: works natively in Claude Code,
    # Codex, OpenCode, and Pi, so a single keybind covers every TUI.
    # `app.interrupt` stays on Escape, `app.clear` keeps Ctrl+C as the
    # editor-clear shortcut (non-exit semantics).
    "app.exit" = [ "ctrl+d" ];
    # Default is ["escape", "ctrl+c"]; drop Ctrl+C from list-cancel so the
    # key is reserved for editor-clear only.
    "tui.select.cancel" = [ "escape" ];
  };

  piFooterWidget = id: type: options: {
    inherit id type;
    enabled = true;
    inherit options;
  };

  piFooterColors = {
    # Match the Catppuccin roles used by ccstatusline: model and thinking
    # yellow, fast state mauve, cwd green, quota and cost red, context peach,
    # isolation purple. The white agent icon marks the footer as Pi at a
    # glance, distinguishing it from the Codex status line.
    agentIcon = "pi:text";
    model = "pi:warning";
    serviceTier = "pi:thinkingHigh";
    thinking = "pi:warning";
    cwd = "pi:success";
    quota = "pi:error";
    cost = "pi:error";
    context = "pi:bashMode";
    isolation = "pi:thinkingHigh";
  };

  # pi-footer owns the full footer layout while quota-status publishes compact
  # provider quota text through `ctx.ui.setStatus("noughty-quota:usage", ...)`.
  # Prefix separators live in widget icons so optional thinking/quota fields
  # disappear without leaving stray separators.
  piFooterConfig = {
    version = 1;
    enabled = true;
    preset = "pi-footer";
    separator = "none";
    separatorFg = "default";
    separatorBg = "default";
    iconMode = "text";
    minimalist = false;
    terminal = {
      widthMode = "full";
      colorLevel = "ansi256";
    };
    # pi-footer drops the extension status row entirely when every published
    # key is hidden. The noughty keys are duplicates of dedicated widgets, and
    # the MCP and pi-lens statuses are static noise. The pi-subagents keys stay
    # visible on purpose: they publish only during a subagent run, so transient
    # progress still surfaces without a permanent row.
    extensionStatusRow = {
      hiddenKeys = [
        "mcp"
        "mcp-auth"
        "noughty-quota:usage"
        "noughty-isolation:status"
        "noughty-service-tier:status"
        "pi-lens-lsp"
      ];
      knownKeys = [
        "mcp"
        "mcp-auth"
        "noughty-quota:usage"
        "noughty-isolation:status"
        "noughty-service-tier:status"
        "pi-lens-lsp"
      ];
    };
    lines = [
      (
        [
          # White Pi glyph so the footer reads as Pi at a glance.
          (piFooterWidget "agent-icon" "custom-text" {
            raw = true;
            fg = piFooterColors.agentIcon;
            text = " ";
          })
          # Bare model id and thinking level joined by a space, matching the
          # Codex status line's model-with-reasoning segment.
          (piFooterWidget "model" "model" {
            raw = true;
            fg = piFooterColors.model;
          })
          (piFooterWidget "thinking" "thinking-level" {
            icon = " ";
            fg = piFooterColors.thinking;
            hideWhenEmpty = true;
          })
          # Fast-mode state from pi-service-tier, mirroring the Codex status
          # line's fast-mode position after the model and reasoning segments.
          (piFooterWidget "service-tier" "external-status" {
            icon = " · ";
            fg = piFooterColors.serviceTier;
            externalStatusKey = "noughty-service-tier:status";
            hideWhenEmpty = true;
            trimValue = 0;
            preserveTrimStyles = true;
          })
          # Only the last path segment, matching the Claude Code status line.
          (piFooterWidget "cwd" "cwd-basename" {
            icon = " · ";
            fg = piFooterColors.cwd;
          })
        ]
        # Personal computers authenticate with the API key only, so no plan
        # quota exists. Show the estimated session spend from Pi's own usage
        # metrics in the same slot. Work hosts keep the subscription quota.
        ++ lib.optionals config.agentic.personalComputer [
          (piFooterWidget "cost" "cost" {
            icon = " · ";
            fg = piFooterColors.cost;
            costFormatStyle = "default";
          })
        ]
        ++ lib.optionals (!config.agentic.personalComputer) [
          (piFooterWidget "quota" "external-status" {
            icon = " · ";
            fg = piFooterColors.quota;
            externalStatusKey = "noughty-quota:usage";
            hideWhenEmpty = true;
            trimValue = 0;
            preserveTrimStyles = true;
          })
        ]
        ++ [
          (piFooterWidget "context-window" "context-window" {
            icon = " · ";
            fg = piFooterColors.context;
            tokenFormatStyle = "compact";
            contextConditionalColors = true;
            warningFg = "pi:warning";
            dangerFg = "pi:error";
          })
          (piFooterWidget "context-window-label" "custom-text" {
            raw = true;
            fg = piFooterColors.context;
            text = " window";
          })
          (piFooterWidget "context-used" "context" {
            icon = " · Context ";
            fg = piFooterColors.context;
            tokenFormatStyle = "compact";
            contextConditionalColors = true;
            warningFg = "pi:warning";
            dangerFg = "pi:error";
          })
          (piFooterWidget "context-used-label" "custom-text" {
            raw = true;
            fg = piFooterColors.context;
            text = " used";
          })
          (piFooterWidget "isolation" "external-status" {
            icon = " · ";
            fg = piFooterColors.isolation;
            externalStatusKey = "noughty-isolation:status";
            hideWhenEmpty = true;
            trimValue = 0;
            preserveTrimStyles = true;
          })
        ]
      )
    ];
  };

  piIsolationStatusExtension = ''
    import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";

    declare const process: {
      env: Record<string, string | undefined>;
    };

    const STATUS_KEY = "noughty-isolation:status";

    function isolationStatus(): string {
      return process.env.NOUGHTY_AGENT_ISOLATION === "Fenced" ? "Fenced" : "Unfenced";
    }

    export default function registerIsolationStatus(pi: ExtensionAPI): void {
      let ctx: ExtensionContext | undefined;

      function publish(): void {
        ctx?.ui.setStatus(STATUS_KEY, isolationStatus());
      }

      pi.on("session_start", (_event, context) => {
        ctx = context;
        publish();
      });

      pi.on("session_shutdown", () => {
        ctx?.ui.setStatus(STATUS_KEY, undefined);
        ctx = undefined;
      });
    }
  '';

  # The Pi extension is an in-process TS plugin, so it shells out to the Python
  # core directly: mkPluginAdapter renders the shim and the shim spawns
  # `core pi <event>`. The shim reads its paths from config.json at runtime, so
  # the helper copies the shim verbatim (no token substitution).
  piCommunicationRulesPlugin =
    if communicationRules.mkPluginAdapter == null then
      null
    else
      communicationRules.mkPluginAdapter {
        agent = "pi";
        shim = ./extensions/communication-rules/index.ts;
      };

  # The shim spawns this executable as `<adapterPath> pi <event>`; the scanner
  # wrapper bakes --policy-json and --rules, so the shim passes only the agent
  # and event. Native instructions carry the initial rules.
  piCommunicationRulesConfig = {
    adapterPath = communicationRules.executable;
  };

  piCommunicationRulesFiles = lib.optionalAttrs communicationRules.enable {
    ".pi/agent/extensions/communication-rules/config.json".text =
      builtins.toJSON piCommunicationRulesConfig;
    ".pi/agent/extensions/communication-rules/index.ts".text = piCommunicationRulesPlugin.pluginText;
  };

  # Herdr's Pi extension reports session identity and state to the multiplexer
  # over its control socket. Pi auto-discovers bare `.ts` files under
  # `extensions/`. The generated asset matches the installed Herdr release.
  piHerdrFiles = lib.optionalAttrs host.is.linux {
    ".pi/agent/extensions/herdr-agent-state.ts".source =
      "${herdrIntegrations}/home/.pi/agent/extensions/herdr-agent-state.ts";
    # Herdr Model Display shows the model and thinking level in the Herdr
    # Agents sidebar. This is the file that its `setup-pi` action copies.
    ".pi/agent/extensions/herdr-model-display.ts".source = pkgs.herdr-disp-model.passthru.piExtension;
  };

  # Hide the pi-lens diagnostics widget shown above the editor. It renders a
  # whole "pi-lens" line even when there are no diagnostics, and the useful
  # signal (the LSP status) already reaches the footer's extension status row.
  # `/lens-widget-toggle` still shows the widget on demand for one session.
  piLensConfig = {
    widget = {
      visible = false;
    };
  };

  # pi-pretty reads ~/.pi/agent/pi-pretty.json once at startup. The Shiki
  # theme name matches the Pi theme, every host runs Nerd Fonts so the icon
  # glyphs render, and `ls` is opt-in upstream so it is enabled here.
  piPrettyConfig = {
    theme = piThemeName;
    icons = "nerd";
    enableTools = [ "ls" ];
  };

  # sub-core does not fetch quota data on session start; it first renders cached
  # state, then waits for its refresh timer. Keep that timer short enough that
  # the footer fills in promptly, and refresh again when work starts.
  piSubCoreConfig = {
    version = 3;
    behavior = {
      refreshInterval = 5;
      minRefreshInterval = 5;
      refreshOnTurnStart = true;
      refreshOnToolResult = false;
    };
  };
in
lib.mkIf (noughtyLib.userHasTag "developer") {
  assertions = [
    {
      assertion = herdrIntegrations.version == pkgs.herdr.version;
      message = "The Pi Herdr integration must match Herdr ${pkgs.herdr.version}.";
    }
  ];

  sops.secrets.GEMINI_API_KEY = {
    sopsFile = aiSopsFile;
    mode = "0400";
  };

  sops.secrets.BASETEN_API_KEY = {
    sopsFile = aiSopsFile;
    mode = "0400";
  };

  sops.secrets.OPENCODE_API_KEY = lib.mkIf opencodeEnabled {
    sopsFile = aiSopsFile;
    mode = "0400";
  };

  sops.templates."pi-mcp-config" = {
    content = builtins.toJSON piMcpConfig;
    path = "${config.home.homeDirectory}/.pi/agent/mcp-adapter.json";
    mode = "0600";
  };

  home = {
    # Create writable state directories before fenced Pi sessions start.
    activation.piStateDirectories = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      mkdir -p \
        "${config.home.homeDirectory}/.pi-lens" \
        "${config.home.homeDirectory}/.pi/agent/state"
      chmod 700 \
        "${config.home.homeDirectory}/.pi-lens" \
        "${config.home.homeDirectory}/.pi/agent/state"
      if [[ -L "${config.home.homeDirectory}/.pi/agent/mcp.json" ]] \
        && [[ "$(readlink -- "${config.home.homeDirectory}/.pi/agent/mcp.json")" == "${config.xdg.configHome}/sops-nix/secrets/rendered/pi-mcp-config" ]]; then
        rm -f -- "${config.home.homeDirectory}/.pi/agent/mcp.json"
      fi
    '';

    packages = [
      piWrapperPackage
      piNpmPackage
    ]
    ++ lib.optional fencedEnabled piFencedPackage
    ++ lib.optional (fencedEnabled && reaMcpEnabled) piFencedReaPackage;
    file = {
      # Register models absent from Pi's bundled catalogue. Overrides alone
      # cannot add unknown IDs. Both OpenCode providers use the workspace key
      # on non-cg hosts.
      ".pi/agent/models.json" = {
        text = builtins.toJSON (
          lib.recursiveUpdate
            {
              providers.google.models = [
                {
                  id = "gemini-4-neon";
                  name = "Gemini 4 Neon";
                  reasoning = true;
                  thinkingLevelMap = {
                    off = null;
                    minimal = null;
                    low = "LOW";
                    medium = "MEDIUM";
                    high = "HIGH";
                    xhigh = null;
                    max = null;
                  };
                  input = [
                    "text"
                    "image"
                  ];
                  cost = {
                    input = 3;
                    output = 15;
                    cacheRead = 0.15;
                    cacheWrite = 0;
                  };
                  contextWindow = 1048576;
                  maxTokens = 65536;
                }
                {
                  id = "gemini-4-hydrogen";
                  name = "Gemini 4 Hydrogen";
                  reasoning = true;
                  thinkingLevelMap = {
                    off = null;
                    minimal = null;
                    low = "LOW";
                    medium = "MEDIUM";
                    high = "HIGH";
                    xhigh = null;
                    max = null;
                  };
                  input = [
                    "text"
                    "image"
                  ];
                  cost = {
                    input = 1.50;
                    output = 7.50;
                    cacheRead = 0.075;
                    cacheWrite = 0;
                  };
                  contextWindow = 1048576;
                  maxTokens = 65536;
                }
                {
                  id = "gemini-4-carbon";
                  name = "Gemini 4 Carbon";
                  reasoning = true;
                  thinkingLevelMap = {
                    off = null;
                    minimal = null;
                    low = "LOW";
                    medium = "MEDIUM";
                    high = "HIGH";
                    xhigh = null;
                    max = null;
                  };
                  input = [
                    "text"
                    "image"
                  ];
                  # On 1 December 2026, input/output/cacheRead rates become 4/20/0.20 USD per million tokens.
                  cost = {
                    input = 2;
                    output = 10;
                    cacheRead = 0.10;
                    cacheWrite = 0;
                  };
                  contextWindow = 1048576;
                  maxTokens = 32768;
                }
              ];
            }
            (
              lib.optionalAttrs opencodeEnabled {
                providers.opencode.apiKey = "$OPENCODE_API_KEY";
                providers."opencode-go".apiKey = "$OPENCODE_API_KEY";
              }
            )
        );
      };
      ".pi/agent/settings.json".text = builtins.toJSON piSettings;
      ".pi/agent/keybindings.json".text = builtins.toJSON piKeybindings;
      ".pi/agent/extensions/pi-footer.json".text = builtins.toJSON piFooterConfig;
      ".pi/agent/pi-pretty.json".text = builtins.toJSON piPrettyConfig;
      ".pi/agent/pi-sub-core-settings.json".text = builtins.toJSON piSubCoreConfig;
      ".pi/agent/subagents.json".text = builtins.toJSON piSubagentsConfig;
      # Provider-router deploys its static extension files beside the generated
      # provider map consumed at runtime.
      ".pi/agent/extensions/provider-router/agents.json".text =
        builtins.toJSON piAssistant.providerRouterMap;
      ".pi/agent/extensions/provider-router/thinking.json".text =
        builtins.toJSON piAssistant.providerRouterThinkingMap;
      ".pi/agent/extensions/provider-router/index.ts".source =
        "${piExtensionSources}/provider-router/index.ts";
      ".pi/agent/extensions/provider-router/types.d.ts".source = ./extensions/provider-router/types.d.ts;
      ".pi/agent/extensions/provider-router/LICENSE".source = ./extensions/provider-router/LICENSE;
      ".pi/agent/extensions/provider-router/README.md".source = ./extensions/provider-router/README.md;
      ".pi/agent/extensions/agent-guard/index.ts".text = piAgentGuardExtension;
      ".pi/agent/extensions/hardware-cursor/index.ts".source = ./extensions/hardware-cursor/index.ts;
      ".pi/agent/extensions/isolation-status/index.ts".text = piIsolationStatusExtension;
      ".pi/agent/extensions/prompt-template-display/index.ts".source =
        "${piExtensionSources}/prompt-template-display/index.ts";
      ".pi/agent/extensions/prompt-template-display/types.d.ts".source =
        ./extensions/prompt-template-display/types.d.ts;
      ".pi/agent/extensions/quota-status/index.ts".source = ./extensions/quota-status/index.ts;
      ".pi/agent/extensions/service-tier-status/index.ts".source =
        ./extensions/service-tier-status/index.ts;
      ".pi/agent/themes/${piThemeName}.json".text = builtins.toJSON piCatppuccinTheme;
      # pi-lens reads user preferences from ~/.pi-lens/config.json and never
      # writes the file back, so a store-backed symlink is safe here.
      ".pi-lens/config.json".text = builtins.toJSON piLensConfig;
    }
    // piCommunicationRulesFiles
    // piHerdrFiles
    // piAssistant.homeFiles;

  };

  programs = lib.mkIf fencedEnabled {
    bash.shellAliases = piShellAliases;
    fish.shellAliases = piShellAliases;
    zsh.shellAliases = piShellAliases;
  };
}
