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
  mergeCompanion = mkCompanion "merge-companion" "merge_companion.py";
  releaseCompanion = mkCompanion "release-companion" "release_companion.py";
  mkService = description: companion: {
    Unit = {
      Description = description;
      Wants = [ "sops-nix.service" ];
      After = [ "sops-nix.service" ];
    };
    Service = {
      # Type=exec lets `systemctl start` return as soon as the run begins.
      Type = "exec";
      ExecStart = lib.getExe companion;
      Environment = [
        "COMPANION_GITHUB_TOKEN_FILE=${secrets.companion-github-token.path}"
        "COMPANION_TELEGRAM_BOT_TOKEN_FILE=${secrets.companion-telegram-bot-token.path}"
        "COMPANION_TELEGRAM_CHAT_ID_FILE=${secrets.companion-telegram-chat-id.path}"
        "SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
      ];
    };
  };
  # The hosts take turns, so one acts while the other waits for CI. Each
  # release run starts five minutes after the same host's merge run.
  isSkrye = host.name == "skrye";
  mergeCalendar = if isSkrye then "*-*-* *:00,30:00" else "*-*-* *:15,45:00";
  releaseCalendar = if isSkrye then "*-*-* *:05,35:00" else "*-*-* *:20,50:00";
in
lib.mkIf
  (
    noughtyLib.isUser [ "martin" ]
    && noughtyLib.isHost [
      "skrye"
      "zannah"
    ]
    && host.is.linux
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

    systemd.user.services = {
      merge-companion = mkService "Merge automated update and release pull requests" mergeCompanion;
      release-companion = mkService "Release merged security fixes" releaseCompanion;
    };

    systemd.user.timers = {
      merge-companion = {
        Unit.Description = "Merge automated update and release pull requests every 30 minutes";
        Timer = {
          OnCalendar = mergeCalendar;
          Persistent = false;
        };
        Install.WantedBy = [ "timers.target" ];
      };
      release-companion = {
        Unit.Description = "Release merged security fixes every 30 minutes";
        Timer = {
          OnCalendar = releaseCalendar;
          Persistent = false;
        };
        Install.WantedBy = [ "timers.target" ];
      };
    };
  }
