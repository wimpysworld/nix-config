{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (config.noughty) host;
  hasSmartd = config.services.smartd.enable;
  # Laptops suspend and roam, so their failed units and kernel errors would
  # send noise. They still send smartd warnings.
  watchHost = !host.is.laptop && !host.is.iso;
  notifyTelegram = pkgs.writeShellApplication {
    name = "notify-telegram";
    runtimeInputs = [ pkgs.curl ];
    runtimeEnv.NOTIFY_TELEGRAM_ENV = config.sops.secrets.notify-telegram-env.path;
    text = builtins.readFile ./notify-telegram.sh;
  };
  kernelErrorCheck = pkgs.writeShellApplication {
    name = "kernel-error-check";
    runtimeInputs = with pkgs; [
      coreutils
      gnugrep
      nettools
      systemd
      util-linux
      notifyTelegram
    ];
    text = builtins.readFile ./kernel-error-check.sh;
  };
  # A top-level drop-in applies to every system service. The drop-in with the
  # same name for notify-telegram@ replaces it there, so a failed message
  # cannot trigger another one.
  onFailureDropIn = pkgs.runCommand "notify-telegram-on-failure" { } ''
    mkdir -p "$out/lib/systemd/system/service.d" "$out/lib/systemd/system/notify-telegram@.service.d"
    printf '[Unit]\nOnFailure=notify-telegram@%%N.service\n' \
      > "$out/lib/systemd/system/service.d/10-notify-telegram.conf"
    printf '[Unit]\nOnFailure=\n' \
      > "$out/lib/systemd/system/notify-telegram@.service.d/10-notify-telegram.conf"
  '';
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
  config = lib.mkIf (watchHost || hasSmartd) {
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

    # Every system service that fails sends a message, so a new service needs
    # no extra wiring.
    systemd.packages = lib.optional watchHost onFailureDropIn;

    # Check the kernel log every 10 minutes, so a flapping link sends at most
    # one message in each interval.
    systemd.timers.kernel-error-check = lib.mkIf watchHost {
      description = "Check the kernel log for disk, filesystem and memory errors";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = "*:0/10";
        Persistent = true;
      };
    };

    systemd.services = {
      kernel-error-check = lib.mkIf watchHost {
        description = "Report disk, filesystem and memory errors to Telegram";
        serviceConfig = {
          ExecStart = lib.getExe kernelErrorCheck;
          StateDirectory = "kernel-error-check";
          Type = "oneshot";
        };
      };

      "notify-telegram@" = {
        description = "Send a Telegram message that %i failed";
        serviceConfig = {
          Type = "oneshot";
          ExecStart = ''${lib.getExe notifyTelegram} "🔴 %i failed on ${host.name}. Check: journalctl -u %i -n 50"'';
        };
      };
    };
  };
}
