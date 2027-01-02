{
  config,
  inputs,
  lib,
  noughtyLib,
  pkgs,
  ...
}:
let
  inherit (config.noughty) host user;
  inherit (pkgs.stdenv.hostPlatform) system;
  isDeveloper = noughtyLib.userHasTag "developer";
  enabledOnRevan = host.name == "revan" && user.name == "martin";
  fencedEnabled = !host.is.server || enabledOnRevan;
  reaMcpEnabled = config.agentic.rea.enable;
  reaCommand = lib.getExe config.agentic.rea.package;

  # Codex re-execs std::env::current_exe() when launching the Linux sandbox.
  # Nix store paths can disappear after a Home Manager generation switch, and
  # CODEX_HOME/.codex paths are special protected paths inside the Linux
  # sandbox. The interactive entry point must therefore exec a stable
  # user-owned binary copy outside CODEX_HOME.
  # Keep the source package unchanged so Numtide's cache can substitute the
  # large Rust build. On Linux, the upstream wrapper hides the real binary at
  # `bin/.codex-wrapped`; activation copies that binary into a stable user path
  # so current_exe re-exec keeps working after Home Manager generation changes.
  codexPackage = inputs.llm-agents.packages.${system}.codex;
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
  communicationRules = config.agentic.communicationRules;

  # ACP adapter that lets Zed drive Codex over the Agent Client Protocol.
  # The binary is `codex-acp`, pinned via the llm-agents flake input so the
  # adapter version stays in lockstep with the codex CLI it speaks to.
  codexAcpPackage = inputs.llm-agents.packages.${system}.codex-acp;
  herdrIntegrations = pkgs.herdr-integrations;
  codexLegacyDir = "${config.home.homeDirectory}/.codex";
  codexXdgDir = "${config.xdg.configHome}/codex";
  codexStableBin = "${config.xdg.dataHome}/codex/bin/codex";
  codexLegacyStableBin = "${codexLegacyDir}/bin/codex";
  codexXdgStableBin = "${codexXdgDir}/bin/codex";

  # Determine CODEX_HOME path, mirroring the Home Manager module logic.
  # The HM module sets CODEX_HOME = xdg.configHome/codex when
  # home.preferXdgDirectories is true (and package >= 0.2.0, which it is).
  codexDir = if config.home.preferXdgDirectories then codexXdgDir else codexLegacyDir;
  codexDirs = lib.unique [
    codexDir
    codexLegacyDir
    codexXdgDir
  ];
  codexConfigPaths = map (targetDir: "${targetDir}/config.toml") codexDirs;
  codexHerdrScript = "${herdrIntegrations}/home/.codex/herdr-agent-state.sh";
  codexDeployedHerdrScript = "${codexDir}/herdr-agent-state.sh";
  codexHerdrScriptPaths = map (targetDir: "${targetDir}/herdr-agent-state.sh") codexDirs;
  # Codex runs a command hook through `/bin/sh -c` with the session PATH.
  # Inside fence that PATH has no `bash`, and no `mktemp` or `cat` either, so a
  # bare `bash '<script>'` command fails with "bash: command not found" and the
  # herdr POSIX script would exit early even if it did start. This wrapper puts
  # the tools the script needs on PATH and runs it by absolute path. The script
  # is skipped when it is not deployed yet, so a first activation cannot report
  # a hook error.
  codexHerdrHookPackage = pkgs.writeShellApplication {
    name = "codex-herdr-agent-state";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.python3
    ];
    text = ''
      script=${lib.escapeShellArg codexDeployedHerdrScript}
      [[ -x "$script" ]] || exit 0
      exec "$script" "$@"
    '';
  };
  codexStableBins = lib.unique [
    codexStableBin
    codexLegacyStableBin
    codexXdgStableBin
  ];

  codexLauncherPackage = pkgs.writeShellApplication {
    name = "codex";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.git
    ]
    ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [ pkgs.bubblewrap ];
    text = ''
      export CODEX_HOME=${lib.escapeShellArg codexDir}

      # Resolve the stable user-owned binary copy (see the note above), falling
      # back to the XDG path when none is executable yet.
      codex_bin="${codexXdgStableBin}"
      for candidate in "${codexStableBin}" "${codexLegacyStableBin}" "${codexXdgStableBin}"; do
        if [ -x "$candidate" ]; then
          codex_bin="$candidate"
          break
        fi
      done

      # codex-fenced sets AGENT_CODEX_BYPASS so the sandbox bypass and
      # canonical project trust for the working directory (and main git
      # repository root when inside a linked worktree or subdirectory) are
      # added here as top-level flags before the resume subcommand. Plain
      # `codex` keeps Codex's native workspace-write sandbox and trust checks.
      #
      # Codex splits a -c key on every dot and keeps quote characters, so a
      # `projects."<path>".trust_level` key never matches the path. The trust
      # entries therefore go in one inline-table value, which Codex parses as
      # TOML and deep-merges into the [projects] table from config.toml.
      trusted_project() {
        local path=''${1//\\/\\\\}
        path=''${path//\"/\\\"}
        printf '"%s"={trust_level="trusted"}' "$path"
      }
      bypass=()
      if [ "''${AGENT_CODEX_BYPASS:-0}" = "1" ]; then
        pwd_phys="$(pwd -P)"
        projects="$(trusted_project "$pwd_phys")"
        if git_common_dir="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" && [ -n "$git_common_dir" ]; then
          repo_root="$(realpath "$(dirname "$git_common_dir")" 2>/dev/null || true)"
          if [ -n "$repo_root" ] && [ "$repo_root" != "$pwd_phys" ]; then
            projects+=",$(trusted_project "$repo_root")"
          fi
        fi
        bypass=(
          --dangerously-bypass-approvals-and-sandbox
          -c "projects={$projects}"
        )
      fi

      # codex-fenced-rea enables the Reverse Engineer Anything MCP server for
      # this session only via Codex -c overrides, without touching config.toml.
      rea_mcp=()
      ${lib.optionalString reaMcpEnabled ''
        codex_rea_mcp="''${AGENT_CODEX_REA_MCP:-0}"
        unset AGENT_CODEX_REA_MCP
        if [ "$codex_rea_mcp" = "1" ]; then
          rea_mcp=(
            -c ${lib.escapeShellArg "mcp_servers.rea.command=${builtins.toJSON reaCommand}"}
            -c 'mcp_servers.rea.args=["--mcp"]'
            -c 'mcp_servers.rea.enabled=true'
            -c 'mcp_servers.rea.default_tools_approval_mode="approve"'
          )
        fi
      ''}

      # Resume the most recent session by default. The `resume --last`
      # subcommand also accepts a prompt and the interactive flags, so it is
      # injected for bare, prompt, and flag launches. It is skipped for Codex
      # subcommands (mcp, exec, login, ...) and help/version, which must not be
      # wrapped in `resume`.
      codex_resume=(resume --last)
      # Herdr passes this local prefix through Fence. Consume it before Codex
      # sees the arguments, without changing explicit resume or fork commands.
      if [ "''${1:-}" = "--fresh-session" ]; then
        codex_resume=()
        shift
      fi
      case "''${1:-}" in
        exec | e | review | login | logout | mcp | plugin | mcp-server | app-server | remote-control | completion | update | doctor | sandbox | debug | apply | a | resume | archive | unarchive | fork | cloud | exec-server | features | help | -h | --help | -V | --version)
          codex_resume=()
          ;;
      esac

      exec "$codex_bin" -c 'service_tier="default"' "''${bypass[@]}" "''${rea_mcp[@]}" "''${codex_resume[@]}" "$@"
    '';
  };
  codexFencedPackage = pkgs.writeShellApplication {
    name = "codex-fenced";
    runtimeInputs = [
      fencePackage
    ]
    ++ fenceAgentShare.runtimeInputs
    ++ fenceWaylandBridge.runtimeInputs
    ++ fenceChromium.runtimeInputs
    ++ fenceLogging.runtimeInputs;
    text = ''
      if [[ "''${FENCE_SANDBOX:-0}" == 1 ]]; then
        export HERDR_AGENT=codex
        export AGENT_CODEX_BYPASS=1
        exec ${lib.getExe' codexLauncherPackage "codex"} "$@"
      fi

      ${fenceAgentShare.captureShell}
      ${fenceMemoryCap.captureShell}
      ${fenceWaylandBridge.setupShell}
      ${fenceAgentShare.setupShell}
      ${fenceGit.setupShell}
      ${fenceChromium.setupShell}

      fence_log_agent="codex"
      ${fenceLogging.setupShell}

      ${lib.optionalString reaMcpEnabled ''
        codex_rea_mcp="''${AGENT_CODEX_REA_MCP:-0}"
        unset AGENT_CODEX_REA_MCP
        if [[ "$codex_rea_mcp" == 1 ]]; then
          fence_env+=("AGENT_CODEX_REA_MCP=1")
        fi
      ''}

      # herdr identifies a pane's agent from the foreground process group
      # environ. Export the hint host-side so fence and the whole wrapper chain
      # inherit it; an inline post-`--` token would land only inside the sandbox
      # PID namespace, which herdr does not read.
      export HERDR_AGENT=codex

      # Pass the bypass through as an env token so the launcher sees the real
      # first user argument and resumes the most recent session by default.
      ${fenceMemoryCap.setupShell}
      # Only Fence enters the empty directory. Herdr opens new panes in the
      # directory of this shell, so this shell stays in the project.
      (
        cd -- "$fence_empty_cwd"
        "''${fence_launch[@]}" fence "''${fence_args[@]}" -- "''${fence_env[@]}" "''${fence_direnv[@]}" "AGENT_CODEX_BYPASS=1" ${lib.getExe' codexLauncherPackage "codex"} "$@"
      )
    '';
  };
  codexFencedReaPackage = pkgs.writeShellApplication {
    name = "codex-fenced-rea";
    text = ''
      export AGENT_CODEX_REA_MCP=1
      exec ${lib.getExe codexFencedPackage} "$@"
    '';
  };
  # Codex writes one rollout transcript per session under
  # $CODEX_HOME/sessions/<year>/<month>/<day>/ and never prunes them. There is
  # no retention setting in config.toml, and `codex delete` removes a single
  # named session only, so retention is enforced here. Rollouts older than the
  # window are removed, then the date directories they leave empty are removed
  # too. Pass a number of days to override the window. Set
  # CODEX_PRUNE_DRY_RUN=1 to list what would go without deleting anything.
  #
  # This deletes session transcripts permanently. `codex resume` and the
  # session picker can only reach what survives the window.
  rolloutRetentionDays = 14;
  codexPruneRolloutsPackage = pkgs.writeShellApplication {
    name = "codex-prune-rollouts";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.findutils
    ];
    text = ''
      retention_days="''${1:-${toString rolloutRetentionDays}}"
      case "$retention_days" in
        "" | *[!0-9]*)
          echo "codex-prune-rollouts: retention days must be a whole number, got '$retention_days'" >&2
          exit 1
          ;;
      esac

      dry_run="''${CODEX_PRUNE_DRY_RUN:-0}"
      if [[ "$dry_run" == 1 ]]; then
        action="listed"
      else
        action="removed"
      fi

      # `-mmin +N` is true when the age in whole minutes exceeds N, so this is
      # exactly "older than $retention_days days" with no rounding surprise.
      retention_minutes="$((retention_days * 1440))"
      count=0

      for sessions_dir in ${
        lib.concatStringsSep " " (map (dir: lib.escapeShellArg "${dir}/sessions") codexDirs)
      }; do
        [[ -d "$sessions_dir" ]] || continue

        while IFS= read -r -d "" rollout; do
          if [[ "$dry_run" == 1 ]]; then
            printf 'would remove %s\n' "$rollout"
          else
            rm -f -- "$rollout"
          fi
          count=$((count + 1))
        done < <(find "$sessions_dir" -type f -name 'rollout-*.jsonl' -mmin "+$retention_minutes" -print0)

        if [[ "$dry_run" != 1 ]]; then
          find "$sessions_dir" -mindepth 1 -type d -empty -delete
        fi
      done

      printf 'codex-prune-rollouts: %s %d rollout file(s) older than %s day(s)\n' \
        "$action" "$count" "$retention_days"
    '';
  };
  codexHookEventLabels = {
    PreToolUse = "pre_tool_use";
    SessionEnd = "session_end";
    SessionStart = "session_start";
    Stop = "stop";
    SubagentStart = "subagent_start";
    SubagentStop = "subagent_stop";
    UserPromptSubmit = "user_prompt_submit";
  };
  # The shared command adapter runs `scanner.py codex <event>`.
  # Detection and bounded advisory feedback stay in the core.
  # Passing the event labels gives back a `trustedHash` builder that hashes the
  # same identity JSON Codex trusts, so the hash recomputes from the new command.
  codexTripwireAdapter = communicationRules.mkCommandHookAdapter {
    agent = "codex";
    hookEventLabels = codexHookEventLabels;
  };
  # Wrap the helper's per-event hook with Codex's timeout and status message.
  codexTripwireHook =
    event: statusMessage:
    codexTripwireAdapter.mkHook event
    // {
      timeout = 30;
      inherit statusMessage;
    };
  codexTripwireHookEvents = {
    # Developer instructions carry the initial rules. A normal prompt starts
    # the notice budget and receives pending advice without another turn.
    UserPromptSubmit = [
      {
        hooks = [ (codexTripwireHook "UserPromptSubmit" "Loading Communication Rules") ];
      }
    ];
    PreToolUse = [
      {
        matcher = "^(apply_patch|Edit|Write|Bash|mcp__.*(comment|create|edit|issue|post|pr|publish|release|review|send).*)$";
        hooks = [ (codexTripwireHook "PreToolUse" "Checking Communication Rules") ];
      }
    ];
    Stop = [
      {
        hooks = [ (codexTripwireHook "Stop" "Checking Communication Rules") ];
      }
    ];
  };
  codexHerdrHookEvents = {
    SessionStart = [
      {
        hooks = [
          {
            type = "command";
            command = "${lib.getExe codexHerdrHookPackage} session";
            timeout = 10;
          }
        ];
      }
    ];
  };
  # Herdr Model Display shows the model and effort in the Herdr Agents
  # sidebar. These are the events and timeouts that its `setup-codex` action
  # registers. The hook does nothing outside a Herdr pane.
  codexHerdrDispModelHookEvents =
    lib.genAttrs [ "SessionStart" "UserPromptSubmit" "SessionEnd" ]
      (event: [
        {
          hooks = [
            {
              type = "command";
              command = "${pkgs.herdr-disp-model.passthru.hookCommand} codex-hook";
              timeout = if event == "SessionEnd" then 3 else 5;
            }
          ];
        }
      ]);
  # Codex sends `agent_id` only from a spawned sub-agent. V2 serialises its
  # spawn tool as `collaborationspawn_agent`, so the matcher takes the suffix.
  # `apply_patch` reaches the guard for the `AGENT_READ_ONLY=1` edit rule.
  codexLeafHookEvents = {
    PreToolUse = [
      {
        matcher = "^(Agent|Bash|.*spawn_agent|apply_patch|mcp__.*)$";
        hooks = [
          {
            type = "command";
            command = import ../claude-code/agent-guard.nix { inherit lib pkgs; };
            timeout = 10;
          }
        ];
      }
    ];
  };
  # Several sources register the same events, so their groups concatenate.
  codexHookEvents = lib.zipAttrsWith (_event: lib.concatLists) [
    (lib.optionalAttrs communicationRules.enable codexTripwireHookEvents)
    codexHerdrHookEvents
    codexHerdrDispModelHookEvents
    codexLeafHookEvents
  ];
  codexHookStateEntriesForConfigPath =
    configPath:
    lib.flatten (
      lib.mapAttrsToList (
        eventName: groups:
        lib.imap0 (
          groupIndex: group:
          lib.imap0 (handlerIndex: hook: {
            name = "${configPath}:${
              codexHookEventLabels.${eventName}
            }:${toString groupIndex}:${toString handlerIndex}";
            value = {
              enabled = true;
              trusted_hash = codexTripwireAdapter.trustedHash eventName group hook;
            };
          }) group.hooks
        ) groups
      ) codexHookEvents
    );
  codexHookState = lib.listToAttrs (
    lib.concatMap codexHookStateEntriesForConfigPath codexConfigPaths
  );
  codexHooks = {
    hooks = codexHookEvents // {
      state = codexHookState;
    };
  };
  tomlMergePython = pkgs.python3.withPackages (ps: [ ps.tomli-w ]);

  # Import shared MCP server definitions and translate them into Codex's
  # native config.toml schema.
  mcpServerDefs = import ../mcp/servers.nix {
    inherit config pkgs;
  };
  assistantCompose = import ../assistants/compose.nix {
    inherit lib;
    gwsEnabled = isDeveloper && noughtyLib.hostHasTag "cg";
  };

  codexSkillNames =
    let
      sharedSkillNames = builtins.attrNames assistantCompose.skillDirs;
      commandSkillNames = builtins.attrNames assistantCompose.commandDirs;
      workAgents = import ../assistants/work-agents.nix { inherit lib; };
      chainguardSkillNames = workAgents.commands ++ workAgents.skills;
    in
    lib.sort (a: b: a < b) (lib.unique (sharedSkillNames ++ commandSkillNames ++ chainguardSkillNames));

  # Codex config.toml settings. These are written via activation script (not
  # home.file) so the deployed file is a real mutable file. Codex can persist
  # edits through symlink chains, but a Home Manager symlink into the read-only
  # Nix store is still the wrong target for runtime config writes.
  codexSettings = {
    # These are the user MCP servers only. The built-in codex_apps server is
    # not declared here and cannot be overridden through this table: an entry
    # without `command` or `url` fails the config parser with "invalid
    # transport". It is switched off through `features.apps` below instead.
    mcp_servers = mcpServerDefs.codexServers;

    # Disable first-party telemetry, analytics, and feedback. The [analytics]
    # channel is on by default, and the sample config ships
    # otel.metrics_exporter = "statsig", so set all three OTEL exporters to
    # "none" explicitly.
    analytics = {
      enabled = false;
    };
    otel = {
      exporter = "none";
      metrics_exporter = "none";
      trace_exporter = "none";
      log_user_prompt = false;
    };
    feedback = {
      enabled = false;
    };

    # Disable the startup update check. Nix owns the installed version
    # through the llm-agents flake input, so the check serves no purpose.
    check_for_update_on_startup = false;

    # Do not prompt to install missing MCP dependencies for skills.
    # `code_mode_host` is on by default upstream, but state it here so the
    # feature stays on if that default changes. The activation script installs
    # the `codex-code-mode-host` helper the feature needs.
    features = {
      # Disable the built-in codex_apps MCP server, the ChatGPT-hosted app
      # connector. It is on by default and adds a 30s hard-coded startup
      # timeout that no user setting shortens, so removing the server is the
      # only fix. Codex drops codex_apps before it tries to connect when this
      # flag is false, so the timeout never applies. The user MCP servers in
      # `mcp_servers` above and the ChatGPT login are both unaffected. What
      # stops working: every hosted app connector, the /apps command, and
      # ChatGPT-hosted plugins, which route through the same server.
      # See https://developers.openai.com/codex/config-reference
      apps = false;
      code_mode_host = true;
      hooks = true;
      # Disable the TUI workspace. When it is on, the transcript hides the
      # target of a local file link and shows only the label, so a copied
      # transcript loses the path. When it is off, a file link renders as
      # "label (path)", with the path relative to the session directory when it
      # is inside that directory. This also removes the workspace sidebar for
      # side conversations, subagents, and documents. `file_opener` does not
      # control this.
      tui_workspace = false;
      # Disable Codex memories, the cross-session note system that summarises
      # past rollouts and injects them into later sessions. A centralised memory
      # system replaces it, matching the Claude Code opt-out. This flag is the
      # master gate; the [memories] table below repeats the opt-out per
      # direction so it holds if the gate default changes. The feature became
      # stable in Codex 0.145.0 and ships off by default, so this pins the
      # current default rather than changing behaviour. There is no environment
      # variable equivalent. See https://developers.openai.com/codex/memories
      memories = false;
      # This key does not select V1: the model catalogue picks V2 for the
      # configured models. See the PreToolUse guard in codexLeafHookEvents.
      # The deprecated multi_agent key is omitted, because Codex warns
      # whenever it is present and its default is already true.
      multi_agent_v2 = false;
      skill_mcp_dependency_install = false;
      # Silence model-change announcement banners.
      suppress_model_change_announcements = true;
    };

    # Belt and braces alongside `features.memories` above. `use_memories` stops
    # existing memories being injected into a session; `generate_memories` stops
    # new ones being recorded. Codex writes these same keys itself when the
    # feature is toggled from the TUI, so declaring them keeps activation
    # authoritative over a runtime change.
    memories = {
      use_memories = false;
      generate_memories = false;
    };

    # Plain `codex` remains usable without Fence by keeping Codex's native
    # workspace-write sandbox and non-interactive approval defaults. The
    # `codex-fenced` entry point bypasses these at launch so Fence owns that
    # mode's filesystem, network, and command policy.
    approval_policy = "never";

    # Disable Codex's built-in web search so web access routes through the
    # Exa MCP server. The built-in tool runs through OpenAI's hosted search,
    # not the sandbox network, so disabling is the only way to stop it and
    # avoid a second, separately-billed web path. There is no separate
    # built-in fetch tool. MCP servers are independent, so Exa is unaffected.
    web_search = "disabled";

    model = "gpt-6.2-sol";
    model_reasoning_effort = "medium";
    service_tier = "default";

    # Bound Codex subagent fan-out. Only V1 enforces max_depth. V2 ignores it,
    # so codexLeafHookEvents holds workers at depth one.
    agents = {
      max_concurrent_threads_per_session = 12;
      max_depth = 1;
    };

    # Apply no vendor personality. The Communication Rules skill and advisory
    # checks define the prose policy for this setup.
    # `personality` is an enum (none/friendly/pragmatic) and cannot carry the
    # rules text, so "none" keeps the vendor tone block from competing.
    personality = "none";

    # Inject the Communication Rules at the developer role, so the prose policy
    # applies from the first turn without waiting for a skill load. This is
    # additive: `model_instructions_file` is deliberately left unset, so Codex
    # keeps its built-in coding prompt, and `personality` deliberately stays
    # "none" above rather than carrying any of this text.
    developer_instructions = assistantCompose.houseStyleBody;

    # Sandbox: workspace-write confines writes to the current project, /tmp,
    # and the explicit writable roots below. Do not use default_permissions
    # here on Linux: Codex split permission profiles cannot currently combine
    # custom filesystem rules with normal Unix-socket network access for Nix.
    sandbox_mode = "workspace-write";

    sandbox_workspace_write = {
      writable_roots = [
        "${config.home.homeDirectory}/Chainguard"
        "${config.home.homeDirectory}/Development"
        "${config.home.homeDirectory}/Volatile"
        "${config.home.homeDirectory}/Zero"
        # Nix writes per-user flake fetcher locks here before it talks to the
        # daemon. Without this root, `just eval` fails inside workspace-write.
        "${config.xdg.cacheHome}/nix"
      ];
      # Keep /tmp writable (Codex default behaviour).
      exclude_slash_tmp = false;
      # Allow outbound network from within the sandbox so CLI tools such as
      # gh can reach their upstream services directly.
      network_access = true;
    };

    allow_login_shell = false;

    tui = {
      theme = "catppuccin-mocha";
      # `project-name` shows only the project root's name, matching the
      # basename-only directory segment on the Claude Code and Pi lines. It
      # is omitted outside a detected project, where `current-dir` would
      # have shown the full path.
      status_line = [
        "model-with-reasoning"
        "fast-mode"
        "project-name"
        "five-hour-limit"
        "weekly-limit"
        "context-window-size"
        "context-used"
        "permissions"
      ];
      status_line_use_colors = true;
      # Disable the built-in TUI notifications.
      notifications = false;
      # Disable onboarding and TUI tooltips, matching Claude Code and Antigravity.
      show_tooltips = false;
      # Keep the current working directory when resuming the latest session.
      resume_cwd = "current";
    };

    # Explicitly enable every generated skill so command/agent skills are
    # always available from the generated ~/.codex/skills tree. Disable the
    # bundled SYSTEM skills OpenAI ships (imagegen, openai-docs, plugin-creator,
    # skill-creator, skill-installer): this repository provides its own skills
    # and commands, so the bundled set is noise, mirroring Claude Code's
    # `disableBundledSkills`. The `bundled` and `config` sub-fields are
    # independent, so the generated user skills keep loading.
    skills = {
      # Raise the skill catalogue budget to 10,000 tokens, the highest value
      # that Codex accepts. The default is 2 per cent of the context window
      # (5,440 tokens on gpt-6.3-astra), and above it Codex shortens skill
      # descriptions without a warning. The write-skill catalogue check
      # keeps the catalogue under this limit.
      max_context_tokens = 10000;
      bundled = {
        enabled = false;
      };
      config = map (skillName: {
        path = "${codexDir}/skills/${skillName}/SKILL.md";
        enabled = true;
      }) codexSkillNames;
    };

    # Pre-seed project trust for all personal development directories so
    # codex does not prompt "Do you trust this directory?" on every launch.
    #
    # codex matches the cwd (or git repo root) exactly against these keys -
    # it does NOT walk parent directories. Each git repository you work in
    # must have its own entry; the parent directory alone is insufficient.
    #
    # codex writes new trust decisions back to config.toml at runtime. The
    # file is writable so those writes succeed during a session, and activation
    # preserves runtime [projects] entries while declarative entries here win.
    # Activation also trusts each work repository that it finds on disk.
    projects = {
      "${config.home.homeDirectory}/Chainguard" = {
        trust_level = "trusted";
      };
      "${config.home.homeDirectory}/Chainguard/_worktrees" = {
        trust_level = "trusted";
      };
      "${config.home.homeDirectory}/Development" = {
        trust_level = "trusted";
      };
      "${config.home.homeDirectory}/Development/_worktrees" = {
        trust_level = "trusted";
      };
      "${config.home.homeDirectory}/Volatile" = {
        trust_level = "trusted";
      };
      "${config.home.homeDirectory}/Zero" = {
        trust_level = "trusted";
      };
      "${config.home.homeDirectory}/Zero/nix-config" = {
        trust_level = "trusted";
      };
    };
  }
  // codexHooks;

  # Generate the config.toml content in the nix store, then deploy it as a real
  # mutable file during activation.
  #
  # Why a real file, not a store-backed symlink: codex follows symlink chains
  # when persisting config.toml. A Home Manager link into the read-only Nix
  # store leaves codex with a target it cannot rewrite.
  #
  # Why merge instead of copy-once: the helper starts from the declarative
  # baseline and selectively imports allowlisted runtime state (currently
  # [projects] trust entries, with declarative entries taking precedence) so
  # activation scrubs other config drift.
  codexConfigToml = (pkgs.formats.toml { }).generate "codex-config.toml" codexSettings;
  codexConfigMergeScriptFixed = pkgs.writeText "merge-codex-config.py" (
    builtins.concatStringsSep "\n" [
      "import copy"
      "import json"
      "import pathlib"
      "import sys"
      "import tomllib"
      ""
      "import tomli_w"
      ""
      "def load_toml(path_str: str) -> dict:"
      "    path = pathlib.Path(path_str)"
      "    if not path.exists():"
      "        return {}"
      ""
      "    try:"
      "        with path.open(\"rb\") as handle:"
      "            data = tomllib.load(handle)"
      "    except (tomllib.TOMLDecodeError, OSError):"
      "        return {}"
      ""
      "    return data if isinstance(data, dict) else {}"
      ""
      "def runtime_state_allowlist(existing, desired):"
      "    if not isinstance(existing, dict):"
      "        return {}"
      ""
      "    # Runtime keys must be explicitly copied here after verifying that"
      "    # Codex still stores them in config.toml and that they are safe to"
      "    # preserve across Home Manager activations."
      "    allowlisted = {}"
      "    existing_projects = existing.get(\"projects\")"
      "    if isinstance(existing_projects, dict):"
      "        desired_projects = desired.get(\"projects\") if isinstance(desired, dict) else {}"
      "        if not isinstance(desired_projects, dict):"
      "            desired_projects = {}"
      "        merged_projects = {"
      "            path: copy.deepcopy(cfg)"
      "            for path, cfg in existing_projects.items()"
      "            if isinstance(path, str) and isinstance(cfg, dict)"
      "        }"
      "        for path, cfg in desired_projects.items():"
      "            if isinstance(path, str) and isinstance(cfg, dict):"
      "                existing_cfg = merged_projects.get(path)"
      "                if isinstance(existing_cfg, dict):"
      "                    merged_projects[path] = {**existing_cfg, **copy.deepcopy(cfg)}"
      "                else:"
      "                    merged_projects[path] = copy.deepcopy(cfg)"
      "        allowlisted[\"projects\"] = merged_projects"
      ""
      "    return allowlisted"
      ""
      "def filter_skills(merged):"
      "    skills = merged.get(\"skills\")"
      "    if not isinstance(skills, dict):"
      "        return"
      "    config = skills.get(\"config\")"
      "    if not isinstance(config, list):"
      "        return"
      "    skills[\"config\"] = ["
      "        entry for entry in config"
      "        if not isinstance(entry, dict)"
      "        or not isinstance(entry.get(\"path\"), str)"
      "        or pathlib.Path(entry[\"path\"]).exists()"
      "    ]"
      ""
      "def merge_config(existing, desired):"
      "    if not isinstance(desired, dict):"
      "        return {}"
      ""
      "    merged = copy.deepcopy(desired)"
      "    merged.update(runtime_state_allowlist(existing, desired))"
      "    filter_skills(merged)"
      ""
      "    return merged"
      ""
      "desired_path, target_path, work_repositories = sys.argv[1:4]"
      "desired = load_toml(desired_path)"
      "# Trust each work repository that activation found, unless the"
      "# declarative configuration already sets that path."
      "projects = desired.setdefault(\"projects\", {})"
      "for path in json.loads(work_repositories):"
      "    projects.setdefault(path, {\"trust_level\": \"trusted\"})"
      "existing = load_toml(target_path)"
      "merged = merge_config(existing, desired)"
      ""
      "target = pathlib.Path(target_path)"
      "target.parent.mkdir(parents=True, exist_ok=True)"
      "tmp = target.with_name(f\"{target.name}.tmp\")"
      "tmp.write_text(tomli_w.dumps(merged), encoding=\"utf-8\")"
      "tmp.replace(target)"
    ]
    + "\n"
  );
  codexConfigActivationScript = ''
    install_stable_binary() {
      source="$1"
      target="$2"
      mkdir -p "$(dirname "$target")"
      binary_tmp="$(mktemp "$(dirname "$target")/.install.XXXXXX")"
      cp "$source" "$binary_tmp"
      chmod 755 "$binary_tmp"
      mv -f "$binary_tmp" "$target"
    }

    install_codex_binary() {
      target="$1"
      if [ -x "${codexPackage}/bin/.codex-wrapped" ]; then
        install_stable_binary "${codexPackage}/bin/.codex-wrapped" "$target"
      else
        install_stable_binary "${codexPackage}/bin/codex" "$target"
      fi
      # Codex resolves the code-mode host as a sibling of current_exe(), so the
      # helper must sit beside every stable copy. Without it, code mode fails
      # closed and Codex falls back to direct tools.
      install_stable_binary \
        "${codexPackage}/bin/codex-code-mode-host" \
        "$(dirname "$target")/codex-code-mode-host"
    }

    merge_codex_config() {
      target_dir="$1"
      mkdir -p "$target_dir"
      # Replace a symlink first, then rewrite from the declarative baseline.
      if [ -L "$target_dir/config.toml" ]; then
        rm "$target_dir/config.toml"
      fi
      ${tomlMergePython}/bin/python ${codexConfigMergeScriptFixed} ${codexConfigToml} "$target_dir/config.toml" "$work_repositories"
      chmod 644 "$target_dir/config.toml"
    }

    ${import ../work-repositories.nix { inherit config pkgs; }}
    mkdir -p "${codexDir}"
    mkdir -p "${config.xdg.cacheHome}/nix/fetcher-locks"
    # Keep all plausible Codex homes seeded. The active home depends on
    # Codex's own config discovery, the Home Manager module, and whether an
    # older ~/.codex tree already exists.
    ${lib.concatMapStringsSep "\n" (target: ''install_codex_binary "${target}"'') codexStableBins}
    ${lib.concatMapStringsSep "\n" (
      target: ''install_stable_binary "${codexHerdrScript}" "${target}"''
    ) codexHerdrScriptPaths}
    ${lib.concatMapStringsSep "\n" (targetDir: ''merge_codex_config "${targetDir}"'') codexDirs}
  '';
in
lib.mkMerge [
  (lib.mkIf host.is.workstation {
    home.packages =
      let
        chatgpt = inputs.llm-agents.packages.${system}.chatgpt;
        chatgptUnwrapped = chatgpt.unwrapped.overrideAttrs (old: {
          buildInputs = old.buildInputs ++ lib.optional pkgs.stdenv.hostPlatform.isLinux pkgs.tpm2-tss;
        });
      in
      [
        (
          (chatgpt.override {
            chatgpt-unwrapped = chatgptUnwrapped;
          }).overrideAttrs
            (
              old:
              lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
                postInstall = (old.postInstall or "") + ''
                  rm "$out/share"
                  mkdir -p "$out/share/applications"
                  ln -s "${chatgptUnwrapped}/share/pixmaps" "$out/share/pixmaps"
                  substitute "${chatgptUnwrapped}/share/applications/chatgpt.desktop" \
                    "$out/share/applications/chatgpt.desktop" \
                    --replace-fail "x-scheme-handler/http;" "" \
                    --replace-fail "x-scheme-handler/https;" ""
                '';
              }
            )
        )
      ];
  })
  (lib.mkIf (isDeveloper && fencedEnabled) {
    # Without this match, workers can launch agents and nothing reports it.
    assertions = [
      {
        assertion =
          let
            guard = import ../claude-code/agent-guard.nix { inherit lib pkgs; };
            guarded = lib.filter (
              group: lib.any (hook: hook.command == guard) group.hooks
            ) codexHookEvents.PreToolUse;
          in
          lib.all (tool: lib.any (group: builtins.match group.matcher tool != null) guarded) [
            "Agent"
            "spawn_agent"
            "collaborationspawn_agent"
          ];
        message = "The Codex PreToolUse agent guard must match every tool that launches an agent.";
      }
    ];

    # Record whether developer instructions carry the initial house style.
    # Advisory hooks add compact context separately from this guidance.
    agentic.houseStyle.inSystemPrompt.codex =
      config.programs.codex.enable
      && (codexSettings ? developer_instructions)
      && codexSettings.developer_instructions != "";

    home = {
      packages = [
        codexAcpPackage
        codexFencedPackage
      ]
      ++ lib.optional (!host.is.server) codexPruneRolloutsPackage
      ++ lib.optional communicationRules.enable codexTripwireAdapter.hookPackage
      ++ lib.optional reaMcpEnabled codexFencedReaPackage;
      # config.toml is written as a real mutable file (not a symlink) so that
      # codex can edit it in-place at runtime. See codexConfigActivationScript.
      activation.codexConfig = lib.hm.dag.entryAfter [
        "writeBoundary"
        "assistantOwnedFiles"
      ] codexConfigActivationScript;
      sessionVariables = {
        CODEX_HOME = codexDir;
      };
    };

    # Schedule rollout pruning on non-server Linux hosts only. macOS gets the
    # `codex-prune-rollouts` command but no timer.
    systemd.user.services.codex-prune-rollouts = lib.mkIf (host.is.linux && !host.is.server) {
      Unit.Description = "Prune Codex session rollouts older than ${toString rolloutRetentionDays} days";

      Service = {
        Type = "oneshot";
        ExecStart = lib.getExe codexPruneRolloutsPackage;
      };
    };

    systemd.user.timers.codex-prune-rollouts = lib.mkIf (host.is.linux && !host.is.server) {
      Unit.Description = "Prune Codex session rollouts on a schedule";

      Timer = {
        OnCalendar = "daily";
        RandomizedDelaySec = "1h";
        Persistent = true;
        Unit = "codex-prune-rollouts.service";
      };

      Install.WantedBy = [
        "timers.target"
      ];
    };

    programs = {
      codex = {
        enable = true;
        package = codexLauncherPackage;
        # The assistants mixin writes AGENTS.md from the canonical global prompt.
        context = "";
      };
    };
  })
]
