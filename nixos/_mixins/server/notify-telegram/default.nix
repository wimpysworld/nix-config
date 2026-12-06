{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.noughty.notify.telegram;
  inherit (config.noughty) host;
  hasSmartd = config.services.smartd.enable;
  notifyTelegram = pkgs.writeShellApplication {
    name = "notify-telegram";
    runtimeInputs = [ pkgs.curl ];
    runtimeEnv.NOTIFY_TELEGRAM_ENV = config.sops.secrets.notify-telegram-env.path;
    text = builtins.readFile ./notify-telegram.sh;
  };
  # smartd runs its mailer as `mailer -i <recipient>` with an email on stdin,
  # and sets SMARTD_SUBJECT and SMARTD_FULLMESSAGE, so the message comes from
  # those variables.
  smartdTelegram = pkgs.writeShellApplication {
    name = "smartd-telegram";
    runtimeInputs = [
      pkgs.coreutils
      notifyTelegram
    ];
    text = ''
      cat > /dev/null
      notify-telegram "💽 ''${SMARTD_SUBJECT:-smartd warning}

      ''${SMARTD_FULLMESSAGE:-}"
    '';
  };
in
{
  options.noughty.notify.telegram.units = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    example = [ "snapraid-sync" ];
    description = ''
      systemd services, without the .service suffix, that send a Telegram
      message to the Gatus chat when they fail.
    '';
  };

  config = lib.mkIf (cfg.units != [ ] || hasSmartd) {
    environment.systemPackages = [ notifyTelegram ];

    # The Gatus environment file already holds the bot token and chat ID.
    sops.secrets.notify-telegram-env = {
      sopsFile = ../../../../secrets/gatus.yaml;
      key = "gatus-env";
      owner = "root";
      group = "root";
      mode = "0400";
    };

    # Send disk health warnings to Telegram instead of email.
    services.smartd.notifications.mail = lib.mkIf hasSmartd {
      enable = true;
      mailer = lib.getExe smartdTelegram;
    };

    systemd.services = {
      "notify-telegram@" = {
        description = "Send a Telegram message that %i failed";
        serviceConfig = {
          Type = "oneshot";
          ExecStart = ''${lib.getExe notifyTelegram} "🔴 %i failed on ${host.name}. Check: journalctl -u %i -n 50"'';
        };
      };
    }
    // lib.genAttrs cfg.units (_: {
      unitConfig.OnFailure = [ "notify-telegram@%N.service" ];
    });
  };
}
