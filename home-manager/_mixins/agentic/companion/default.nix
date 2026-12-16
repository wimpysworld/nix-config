{
  config,
  lib,
  noughtyLib,
  pkgs,
  ...
}:
let
  inherit (config.noughty) host;
  inherit (config.sops) secrets;
  sopsFile = ../../../../secrets/moltis.yaml;
  agent = lib.toUpper host.name;
  # Only the Python sources, so an edit to this file restarts no companion.
  source = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.fileFilter (file: file.hasExt "py") ./.;
  };
  mkCompanion =
    name: script:
    pkgs.writeShellApplication {
      inherit name;
      # The companions run each project's `just release` inside its `nix develop` shell.
      runtimeInputs = [
        pkgs.git
        pkgs.just
        pkgs.nix
        pkgs.python3
      ];
      text = ''exec python3 ${source}/${script} "$@"'';
    };
  environment = {
    COMPANION_GITHUB_TOKEN_FILE = secrets.companion-github-token.path;
    COMPANION_TELEGRAM_BOT_TOKEN_FILE = secrets.companion-telegram-bot-token.path;
    COMPANION_TELEGRAM_CHAT_ID_FILE = secrets.companion-telegram-chat-id.path;
    SSL_CERT_FILE = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
  };
  # The hosts merge 10 minutes apart, so one acts while the others wait for
  # CI. A release is rare and waits two hours after a fix, so each host checks
  # once an hour, five minutes after one of its merge runs.
  minutes =
    {
      skrye = {
        merge = [
          0
          30
        ];
        release = [ 5 ];
      };
      zannah = {
        merge = [
          10
          40
        ];
        release = [ 45 ];
      };
      traya = {
        merge = [
          20
          50
        ];
        release = [ 25 ];
      };
    }
    .${host.name};
  companions = {
    merge-companion = {
      description = "Merge automated update and reviewed pull requests";
      package = mkCompanion "merge-companion" "merge_companion.py";
      minutes = minutes.merge;
      every = "every 30 minutes";
    };
    release-companion = {
      description = "Release merged security fixes";
      package = mkCompanion "release-companion" "release_companion.py";
      minutes = minutes.release;
      every = "hourly";
    };
  };
  pad = minute: lib.fixedWidthNumber 2 minute;
in
lib.mkIf
  (
    noughtyLib.isUser [ "martin" ]
    && noughtyLib.isHost [
      "skrye"
      "traya"
      "zannah"
    ]
  )
  {
    sops.secrets = {
      companion-github-token = {
        inherit sopsFile;
        key = "GITHUB_TOKEN_${agent}";
        mode = "0400";
      };
      companion-telegram-bot-token = {
        inherit sopsFile;
        key = "TELEGRAM_BOT_${agent}";
        mode = "0400";
      };
      companion-telegram-chat-id = {
        inherit sopsFile;
        key = "TELEGRAM_OPERATOR_IDS";
        mode = "0400";
      };
    };

    systemd.user.services = lib.mkIf host.is.linux (
      lib.mapAttrs (_: companion: {
        Unit = {
          Description = companion.description;
          Wants = [ "sops-nix.service" ];
          After = [ "sops-nix.service" ];
        };
        Service = {
          # Type=exec lets `systemctl start` return as soon as the run begins.
          Type = "exec";
          ExecStart = lib.getExe companion.package;
          Environment = lib.mapAttrsToList (name: value: "${name}=${value}") environment;
        };
      }) companions
    );

    systemd.user.timers = lib.mkIf host.is.linux (
      lib.mapAttrs (_: companion: {
        Unit.Description = "${companion.description} ${companion.every}";
        Timer = {
          OnCalendar = "*-*-* *:${lib.concatMapStringsSep "," pad companion.minutes}:00";
          Persistent = false;
        };
        Install.WantedBy = [ "timers.target" ];
      }) companions
    );

    # macOS has no systemd. launchd never starts a second run while one is active.
    launchd.agents = lib.mkIf host.is.darwin (
      lib.mapAttrs (name: companion: {
        enable = true;
        config = {
          ProgramArguments = [ (lib.getExe companion.package) ];
          EnvironmentVariables = environment;
          StartCalendarInterval = map (minute: { Minute = minute; }) companion.minutes;
          StandardOutPath = "${config.home.homeDirectory}/Library/Logs/${name}.log";
          StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/${name}.log";
        };
      }) companions
    );
  }
