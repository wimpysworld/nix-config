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
      runtimeInputs = [ pkgs.python3 ];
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
      Type = "oneshot";
      ExecStart = lib.getExe companion;
      # End the run before the other host's slot.
      TimeoutStartSec = "10min";
      Environment = [
        "COMPANION_GITHUB_TOKEN_FILE=${secrets.companion-github-token.path}"
        "COMPANION_TELEGRAM_BOT_TOKEN_FILE=${secrets.companion-telegram-bot-token.path}"
        "COMPANION_TELEGRAM_CHAT_ID_FILE=${secrets.companion-telegram-chat-id.path}"
        "TZDIR=${pkgs.tzdata}/share/zoneinfo"
        "SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
      ];
    };
  };
  mergeService = mkService "Merge automated update and release pull requests" mergeCompanion;
  # The hosts take turns, so one acts while the other waits for CI.
  isSkrye = host.name == "skrye";
  mergeCalendar =
    if isSkrye then "*-*-* 00..07:00,30:00 Europe/London" else "*-*-* 00..07:15,45:00 Europe/London";
  releaseCalendar = if isSkrye then "*-*-* *:05:00" else "*-*-* *:35:00";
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
      merge-companion = mergeService;
      # Start this unit by hand to run outside the window. No timer starts it.
      # Type=exec lets `systemctl start` return as soon as the run begins, so
      # RuntimeMaxSec takes over the 10-minute limit from TimeoutStartSec.
      merge-companion-now = lib.recursiveUpdate mergeService {
        Unit.Description = "Merge automated update and release pull requests now";
        Service = {
          Type = "exec";
          ExecStart = "${lib.getExe mergeCompanion} --now";
          RuntimeMaxSec = "10min";
        };
      };
      release-companion = mkService "Cut requested and security patch releases" releaseCompanion;
    };

    systemd.user.timers = {
      merge-companion = {
        Unit.Description = "Merge automated update and release pull requests overnight";
        Timer = {
          OnCalendar = mergeCalendar;
          Persistent = false;
        };
        Install.WantedBy = [ "timers.target" ];
      };
      release-companion = {
        Unit.Description = "Cut requested and security patch releases hourly";
        Timer = {
          OnCalendar = releaseCalendar;
          Persistent = false;
        };
        Install.WantedBy = [ "timers.target" ];
      };
    };
  }
