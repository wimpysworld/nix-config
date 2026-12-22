{
  config,
  lib,
  noughtyLib,
  pkgs,
  ...
}:
let
  inherit (config.noughty) host;
  enabled =
    noughtyLib.isUser [ "martin" ] && noughtyLib.userHasTag "developer" && noughtyLib.hostHasTag "cg";

  chainguardPaths = import ../../../development/chainguard/paths.nix { inherit config; };
  inherit (config.sops) placeholder;

  # Public audiences stay here. The internal ones come from sops through the
  # placeholders, so they never appear in this public repository.
  productionAudiences = [
    "https://console-api.enforce.dev"
    "apk.cgr.dev"
    "cgr.dev"
    "libraries.cgr.dev"
  ];
  mcpAudiences = [
    "https://apk.cgr.dev/mcp"
    "https://cgr.dev/mcp"
    "https://versions.cgr.dev/mcp"
    placeholder.work_mcp_url_1
    placeholder.work_mcp_url_2
  ];
  stageMcpAudiences = [ placeholder.work_mcp_url_2_stage ];
  stageAudiences = [ "https://console-api.${placeholder.work_stage_env}" ] ++ stageMcpAudiences;
  joinAudiences = lib.concatStringsSep " ";

  # Every command below sources this file and exports its variables.
  loadTokensEnv = ''
    set -a
    # shellcheck source=/dev/null
    . ${lib.escapeShellArg chainguardPaths.tokensEnv}
    set +a
  '';

  githubCredentialSync = import ../../../development/github/credential-sync.nix {
    inherit config lib pkgs;
  };

  mcpTokens = pkgs.writeShellApplication {
    name = "mcp-tokens-private";
    runtimeInputs = [
      pkgs.chainctl
      pkgs.python3
    ];
    text = loadTokensEnv + ''
      export CHAINGUARD_DEFAULT_SKIP_AUTO_LOGIN=true
      read -r -a audiences <<<"$MINT_MCP_AUDIENCES"
      exec python3 "${./mcp-tokens.py}" "''${audiences[@]/#/--audience=}" "$@"
    '';
  };

  # Google skips its account chooser when the OAuth URL carries login_hint,
  # which gcloud never sends. Chrome comes from the system PATH so host
  # browser flags still apply.
  loginBrowser = pkgs.writeShellApplication {
    name = "mint-tokens-login-browser";
    runtimeInputs = [
      pkgs.jq
      pkgs.xdg-utils
    ];
    text = builtins.readFile ./login-browser.sh;
  };

  # A shell in a Herdr pane can lack the display variables that chainctl, gh,
  # and gcloud need to open a browser.
  sessionEnv = import ../../../scripts/session-env/package.nix {
    inherit lib pkgs;
    inherit (host) desktop;
  };

  mintTokens = pkgs.writeShellApplication {
    name = "mint-tokens";
    runtimeInputs = [
      pkgs.chainctl
      pkgs.coreutils
      pkgs.curl
      pkgs.gh
      pkgs.google-cloud-sdk
      pkgs.gnugrep
      pkgs.jq
    ]
    ++ lib.optional (host.is.linux && host.is.workstation) sessionEnv;
    text = loadTokensEnv + ''
      export MINT_MCP_TOKENS=${lib.escapeShellArg (lib.getExe mcpTokens)}
      export MINT_LOGIN_BROWSER=${lib.escapeShellArg (lib.getExe loginBrowser)}
      export MINT_GH_CREDENTIAL_SYNC=${lib.escapeShellArg (lib.getExe githubCredentialSync.package)}
      export MINT_GH_MISSING_SCOPES=${lib.escapeShellArg githubCredentialSync.missingScopesFile}
      export MINT_GH_SCOPES=${lib.escapeShellArg (lib.concatStringsSep "," githubCredentialSync.requiredScopes)}
      export MINT_GH_UNCHECKED_STATUS=${toString githubCredentialSync.uncheckedExitStatus}
      exec bash "${./mint-tokens.sh}" "$@"
    '';
    derivationArgs = {
      # The interrupt case starts mint-tokens in its own session with setsid.
      nativeBuildInputs = [
        pkgs.jq
        pkgs.util-linux
      ];
      postCheck =
        lib.optionalString pkgs.shellcheck-minimal.compiler.bootstrapAvailable ''
          ${lib.getExe pkgs.shellcheck-minimal} ${./tests/mint-tokens-tests.sh}
        ''
        + ''
          ${lib.getExe pkgs.bash} ${./tests/mint-tokens-tests.sh} ${./mint-tokens.sh} ${./login-browser.sh}
        '';
    };
  };

  productionRefresh = pkgs.writeShellApplication {
    name = "chainctl-auth-refresh-private";
    runtimeInputs = [ pkgs.chainctl ];
    text = loadTokensEnv + ''
      export CHAINGUARD_DEFAULT_SKIP_AUTO_LOGIN=true
      read -r -a audiences <<<"$MINT_PROD_AUDIENCES"
      exec chainctl auth login --refresh-only "''${audiences[@]/#/--audience=}" </dev/null
    '';
  };
  # The staging config names the staging environment, so it is written at
  # runtime from the sops-rendered environment, like mint-tokens does.
  stageRefresh = pkgs.writeShellApplication {
    name = "chainctl-auth-refresh-stage-private";
    runtimeInputs = [
      pkgs.chainctl
      pkgs.coreutils
    ];
    text = loadTokensEnv + ''
      config_dir=${lib.escapeShellArg "${config.xdg.configHome}/chainctl"}
      stage_config="$config_dir/stage-$MINT_STAGE_ENV.yaml"
      install -d -m700 "$config_dir"
      umask 077
      cat >"$stage_config" <<EOF
      default:
          skip-version-check: true
          social-login: google-oauth2
          use-refresh-token: true
      platform:
          api: https://console-api.$MINT_STAGE_ENV
          audience: https://console-api.$MINT_STAGE_ENV
          console: https://console.$MINT_STAGE_ENV
          issuer: https://issuer.$MINT_STAGE_ENV
      EOF
      export CHAINGUARD_DEFAULT_SKIP_AUTO_LOGIN=true
      read -r -a audiences <<<"$MINT_STAGE_AUDIENCES"
      exec chainctl --config "$stage_config" auth login --refresh-only "''${audiences[@]/#/--audience=}" </dev/null
    '';
  };
  refreshServices = [
    "chainctl-auth-refresh.service"
    "chainctl-auth-refresh-stage.service"
  ];
  mkRefreshService = description: package: {
    Unit = {
      Description = description;
      Wants = [ "sops-nix.service" ];
      After = [ "sops-nix.service" ];
    };
    Service = {
      Type = "simple";
      ExecStart = lib.getExe package;
      Restart = "always";
      RestartSec = 60;
    };
    Install.WantedBy = [ "default.target" ];
  };
in
lib.mkIf enabled {
  home.packages = [ mintTokens ];

  sops.templates."chainguard-tokens.env" = {
    path = chainguardPaths.tokensEnv;
    content = ''
      MINT_STAGE_ENV=${placeholder.work_stage_env}
      MINT_PROD_AUDIENCES="${joinAudiences (productionAudiences ++ mcpAudiences)}"
      MINT_STAGE_AUDIENCES="${joinAudiences stageAudiences}"
      MINT_MCP_AUDIENCES="${joinAudiences (mcpAudiences ++ stageMcpAudiences)}"
    '';
  };

  systemd.user.services = lib.mkIf host.is.linux {
    chainctl-auth-refresh = mkRefreshService "Refresh production chainctl auth tokens" productionRefresh;
    chainctl-auth-refresh-stage = mkRefreshService "Refresh staging chainctl auth tokens" stageRefresh;
    mcp-tokens = {
      Unit = {
        Description = "Copy Chainguard MCP tokens into Claude Code";
        Wants = refreshServices ++ [ "sops-nix.service" ];
        After = refreshServices ++ [ "sops-nix.service" ];
      };
      Service = {
        Type = "oneshot";
        ExecStart = "${lib.getExe mcpTokens} --quiet";
      };
    };
  };

  systemd.user.timers.mcp-tokens = lib.mkIf host.is.linux {
    Unit.Description = "Copy Chainguard MCP tokens into Claude Code on a schedule";
    Timer = {
      OnBootSec = "5m";
      OnUnitActiveSec = "30m";
      RandomizedDelaySec = "5m";
      Unit = "mcp-tokens.service";
    };
    Install.WantedBy = [ "timers.target" ];
  };
}
