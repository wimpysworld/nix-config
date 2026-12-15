{
  config,
  lib,
  noughtyLib,
  pkgs,
  ...
}:
let
  inherit (config.noughty) host;
  sopsFile = ../../../../../secrets/moltis.yaml;
  agent = lib.toUpper host.name;
  inherit (config.sops) secrets;
  companion = pkgs.writeShellApplication {
    name = "dependabot-companion";
    runtimeInputs = [ pkgs.python3 ];
    text = ''exec python3 ${./dependabot_companion.py} "$@"'';
  };
  # The hosts take turns, 15 minutes apart, so one merges while the other
  # waits for CI.
  onCalendar =
    if host.name == "skrye" then
      "*-*-* 00..07:00,30:00 Europe/London"
    else
      "*-*-* 00..07:15,45:00 Europe/London";
  service = {
    Unit = {
      Description = "Merge automated update pull requests";
      Wants = [ "sops-nix.service" ];
      After = [ "sops-nix.service" ];
    };
    Service = {
      Type = "oneshot";
      ExecStart = lib.getExe companion;
      # End the run before the other host's slot.
      TimeoutStartSec = "10min";
      Environment = [
        "DEPENDABOT_COMPANION_GITHUB_TOKEN_FILE=${secrets.dependabot-companion-github-token.path}"
        "DEPENDABOT_COMPANION_TELEGRAM_BOT_TOKEN_FILE=${secrets.dependabot-companion-telegram-bot-token.path}"
        "DEPENDABOT_COMPANION_TELEGRAM_CHAT_ID_FILE=${secrets.dependabot-companion-telegram-chat-id.path}"
        "TZDIR=${pkgs.tzdata}/share/zoneinfo"
        "SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
      ];
    };
  };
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
      dependabot-companion-github-token = {
        inherit sopsFile;
        key = "GITHUB_TOKEN_${agent}";
        mode = "0400";
      };
      dependabot-companion-telegram-bot-token = {
        inherit sopsFile;
        key = "TELEGRAM_BOT_${agent}";
        mode = "0400";
      };
      dependabot-companion-telegram-chat-id = {
        inherit sopsFile;
        key = "TELEGRAM_OPERATOR_IDS";
        mode = "0400";
      };
    };

    systemd.user.services = {
      dependabot-companion = service;
      # Start this unit by hand to run outside the window. No timer starts it.
      # Type=exec lets `systemctl start` return as soon as the run begins, so
      # RuntimeMaxSec takes over the 10-minute limit from TimeoutStartSec.
      dependabot-companion-now = lib.recursiveUpdate service {
        Unit.Description = "Merge automated update pull requests now";
        Service = {
          Type = "exec";
          ExecStart = "${lib.getExe companion} --now";
          RuntimeMaxSec = "10min";
        };
      };
    };

    systemd.user.timers.dependabot-companion = {
      Unit.Description = "Merge automated update pull requests overnight";
      Timer = {
        OnCalendar = onCalendar;
        Persistent = false;
      };
      Install.WantedBy = [ "timers.target" ];
    };
  }
