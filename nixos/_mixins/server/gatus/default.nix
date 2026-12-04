{
  config,
  lib,
  noughtyLib,
  pkgs,
  ...
}:
let
  inherit (config.noughty) host;
  inherit (config.noughty.network) tailNet;
  # Fleet checks test reachability only. Ping time from the VPS varies with
  # the tailnet path, so it is not a useful signal.
  tailnetPing = name: {
    inherit name;
    group = "Tailnet Fleet";
    url = "icmp://${name}.${tailNet}";
    interval = "1m";
    ui.hide-hostname = true;
    conditions = [
      "[CONNECTED] == true"
    ];
  };
  # Alert on every endpoint. The certificate and domain checks run every
  # 3h, so they alert on the first failure instead of after 9h.
  withAlert =
    endpoint:
    endpoint
    // {
      alerts = [
        (
          {
            type = "custom";
          }
          // lib.optionalAttrs (endpoint.interval == "3h") {
            failure-threshold = 1;
            success-threshold = 1;
          }
        )
      ];
    };
  cloudflareSopsFile = ../../../../secrets + "/cloudflare.yaml";
  hasCloudflareSopsFile = builtins.pathExists cloudflareSopsFile;
  gatusPort = 8741;
  # Two identical instances on different providers monitor everything and
  # each other. The emoji tells them apart in the web UI and in Telegram.
  # Each one reuses an existing tunnel, whose token lives where it always has.
  instances = {
    atrius = {
      emoji = "🍕";
      hostname = "gatus-atrius.wimpys.world";
      tunnelTokenKey = "CLOUDFLARE_TUNNEL_TOKEN_GATUS";
      tunnelTokenSopsFile = cloudflareSopsFile;
    };
    vader = {
      emoji = "🌷";
      hostname = "gatus-vader.wimpys.world";
      tunnelTokenKey = "CLOUDFLARE_TUNNEL_TOKEN_WATCHDOG";
      tunnelTokenSopsFile = ../../../../secrets/gatus.yaml;
    };
  };
  isGatus = noughtyLib.hostHasTag "gatus";
  instance = instances.${host.name} or null;
  gatusEndpoint = name: {
    name = "Gatus ${instances.${name}.emoji}";
    group = "Monitoring & Infrastructure";
    url = "https://${instances.${name}.hostname}";
    interval = "1m";
    conditions = [
      "[STATUS] == 200"
      "[CERTIFICATE_EXPIRATION] > 48h"
    ];
  };
  # Check only public URLs and tailnet reachability, not the internal
  # services on revan.
  endpoints = [
    {
      name = "Fibre Router";
      group = "Monitoring & Infrastructure";
      url = "icmp://$GATUS_HOME_FIBRE_ROUTER";
      interval = "1m";
      ui.hide-hostname = true;
      conditions = [
        "[RESPONSE_TIME] < 300"
      ];
    }
    # The office router is reachable only over the tailnet, so the path
    # from either VPS makes response time a poor signal.
    {
      name = "Lodge Router";
      group = "Monitoring & Infrastructure";
      url = "icmp://router-lodge.${tailNet}";
      interval = "1m";
      ui.hide-hostname = true;
      conditions = [
        "[CONNECTED] == true"
      ];
    }
  ]
  ++ map gatusEndpoint (builtins.attrNames instances)
  ++ [
    {
      name = "The Cauldron (Matrix)";
      group = "Social & Websites";
      url = "https://matrix.wimpys.world/_matrix/client/versions";
      interval = "1m";
      conditions = [
        "[STATUS] == 200"
        "[CERTIFICATE_EXPIRATION] > 48h"
      ];
    }
    {
      name = "GoToSocial";
      group = "Social & Websites";
      url = "https://wimpysworld.social/api/v1/instance";
      interval = "1m";
      conditions = [
        "[STATUS] == 200"
        "[CERTIFICATE_EXPIRATION] > 48h"
      ];
    }
    {
      name = "Owncast Live";
      group = "Social & Websites";
      url = "https://wimpysworld.live/api/status";
      interval = "1m";
      conditions = [
        "[STATUS] == 200"
        "[CERTIFICATE_EXPIRATION] > 48h"
      ];
    }
    {
      name = "Wimpy's World";
      group = "Social & Websites";
      url = "https://wimpys.world";
      interval = "1m";
      conditions = [
        "[STATUS] == 200"
        "[BODY] == pat(*Martin Wimpress</h1>*)"
        "[CERTIFICATE_EXPIRATION] > 48h"
      ];
    }
    {
      name = "Website";
      group = "Linux Matters";
      url = "https://linuxmatters.sh";
      interval = "1m";
      conditions = [
        "[STATUS] == 200"
        "[BODY] == pat(*New episode every fortnight*)"
        "[CERTIFICATE_EXPIRATION] > 48h"
      ];
    }
    {
      name = "Video";
      group = "Linux Matters";
      url = "https://video.linuxmatters.net";
      interval = "1m";
      conditions = [
        "[STATUS] == 200"
        "[BODY] == pat(*<title>Linux Matters</title>*)"
        "[CERTIFICATE_EXPIRATION] > 48h"
      ];
    }
    {
      name = "LibreChat";
      group = "AI Infra";
      url = "https://ai.wimpys.world";
      interval = "1m";
      conditions = [
        "[STATUS] == 200"
        "[BODY] == pat(*<title>LibreChat</title>*)"
        "[CERTIFICATE_EXPIRATION] > 48h"
      ];
    }
    # Tinyauth answers 401 before Caddy proxies to Roamgate, so these
    # checks cover the tunnel, Caddy, and Tinyauth, not Roamgate itself.
    {
      name = "Herdr (skrye)";
      group = "AI Infra";
      url = "https://herdr-skrye.wimpys.world";
      interval = "1m";
      conditions = [
        "[STATUS] == 401"
        "[CERTIFICATE_EXPIRATION] > 48h"
      ];
    }
    {
      name = "Herdr (zannah)";
      group = "AI Infra";
      url = "https://herdr-zannah.wimpys.world";
      interval = "1m";
      conditions = [
        "[STATUS] == 401"
        "[CERTIFICATE_EXPIRATION] > 48h"
      ];
    }
    (tailnetPing "atrius")
    (tailnetPing "cognus")
    (tailnetPing "malak")
    (tailnetPing "revan")
    (tailnetPing "skrye")
    (tailnetPing "traya")
    (tailnetPing "vader")
    (tailnetPing "zannah")
    {
      name = "wimpys.world";
      group = "Domain & Certificate Checks";
      url = "https://wimpys.world";
      interval = "3h";
      conditions = [
        "[CERTIFICATE_EXPIRATION] > 48h"
        "[DOMAIN_EXPIRATION] > 168h"
      ];
    }
    {
      name = "wimpysworld.com";
      group = "Domain & Certificate Checks";
      url = "https://wimpysworld.com";
      interval = "3h";
      conditions = [
        "[CERTIFICATE_EXPIRATION] > 48h"
        "[DOMAIN_EXPIRATION] > 168h"
      ];
    }
    {
      name = "wimpysworld.link";
      group = "Domain & Certificate Checks";
      url = "https://wimpysworld.link";
      interval = "3h";
      conditions = [
        "[CERTIFICATE_EXPIRATION] > 48h"
        "[DOMAIN_EXPIRATION] > 168h"
      ];
    }
    {
      name = "wimpysworld.social";
      group = "Domain & Certificate Checks";
      url = "https://wimpysworld.social/api/v1/instance";
      interval = "3h";
      conditions = [
        "[CERTIFICATE_EXPIRATION] > 48h"
        "[DOMAIN_EXPIRATION] > 168h"
      ];
    }
    {
      name = "wimpysworld.live";
      group = "Domain & Certificate Checks";
      url = "https://wimpysworld.live/api/status";
      interval = "3h";
      conditions = [
        "[CERTIFICATE_EXPIRATION] > 48h"
        "[DOMAIN_EXPIRATION] > 168h"
      ];
    }
    {
      name = "linuxmatters.sh";
      group = "Domain & Certificate Checks";
      url = "https://linuxmatters.sh";
      interval = "3h";
      conditions = [
        "[CERTIFICATE_EXPIRATION] > 48h"
        "[DOMAIN_EXPIRATION] > 168h"
      ];
    }
  ];
in
lib.mkIf isGatus {
  assertions = [
    {
      assertion = instance != null;
      message = "${host.name} has the gatus tag but no entry in the Gatus instances in nixos/_mixins/server/gatus/default.nix.";
    }
  ];
  environment = {
    shellAliases = {
      gatus-log = "journalctl _SYSTEMD_UNIT=gatus.service";
    };
  };
  sops = {
    secrets = {
      gatus-tunnel-token = lib.mkIf hasCloudflareSopsFile {
        group = "root";
        key = instance.tunnelTokenKey;
        mode = "0400";
        owner = "root";
        sopsFile = instance.tunnelTokenSopsFile;
      };
      # systemd reads the environment file as root before it starts Gatus
      # as its dynamic user, so root alone needs access.
      gatus-env = {
        group = "root";
        mode = "0400";
        owner = "root";
        path = "/etc/gatus/secrets.env";
        sopsFile = ../../../../secrets/gatus.yaml;
      };
    };
  };
  services = {
    gatus = {
      enable = true;
      environmentFile = config.sops.secrets.gatus-env.path;
      openFirewall = lib.mkDefault false;
      settings = {
        connectivity = {
          checker = {
            target = "1.1.1.1:53";
            interval = "60s";
          };
        };
        storage = {
          type = "sqlite";
          path = "/var/lib/gatus/gatus.db";
        };
        ui = {
          title = "${instance.emoji} Wimpy's World Status";
          header = "${instance.emoji} Wimpy's World Status";
          description = "Powered by Gatus";
          link = "https://wimpys.world/";
          logo = "https://wimpys.world/favicon.png";
        };
        web = {
          address = "127.0.0.1";
          port = gatusPort;
        };
        # Send alerts to a direct chat with the Telegram bot. Both instances
        # share the bot. The telegram provider hard-codes its message, so the
        # custom provider calls the Bot API with a format that leads with the
        # instance emoji. The token and chat ID come from the gatus-env secret.
        alerting.custom = {
          url = "https://api.telegram.org/bot$GATUS_TELEGRAM_TOKEN/sendMessage";
          method = "POST";
          headers."Content-Type" = "application/json";
          body = builtins.toJSON {
            chat_id = "$GATUS_TELEGRAM_CHAT_ID";
            text = lib.concatStringsSep "\n" [
              "${instance.emoji} Gatus: [ALERT_TRIGGERED_OR_RESOLVED]"
              "[ENDPOINT_GROUP] / [ENDPOINT_NAME]"
              "[RESULT_CONDITIONS]"
              "Reported by ${host.name}"
            ];
          };
          placeholders.ALERT_TRIGGERED_OR_RESOLVED = {
            TRIGGERED = "🔴 DOWN";
            RESOLVED = "🟢 RECOVERED";
          };
          default-alert = {
            enabled = true;
            failure-threshold = 3;
            success-threshold = 2;
            send-on-resolved = true;
          };
        };
        endpoints = map withAlert endpoints;
      };
    };
  };

  systemd.services.cloudflared-gatus = lib.mkIf hasCloudflareSopsFile {
    description = "Cloudflare Tunnel connector for Gatus";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "simple";
      ExecStart = lib.concatStringsSep " " [
        (lib.getExe pkgs.cloudflared)
        "tunnel"
        "--no-autoupdate"
        "run"
        "--token-file"
        config.sops.secrets.gatus-tunnel-token.path
      ];
      Restart = lib.mkDefault "always";
      RestartSec = lib.mkDefault 5;
      User = lib.mkDefault "root";
      Group = lib.mkDefault "root";

      # Restrict the connector to outbound access and secret reads.
      NoNewPrivileges = true;
      PrivateTmp = true;
      ProtectSystem = "strict";
      ProtectHome = true;
      ProtectControlGroups = true;
      ProtectKernelLogs = true;
      ProtectKernelModules = true;
      ProtectKernelTunables = true;
      RestrictAddressFamilies = [
        "AF_INET"
        "AF_INET6"
        "AF_UNIX"
      ];
    };
  };

  # Remotely-managed tunnels store published application routing in
  # Cloudflare. cloudflare/tofu/tunnels.tf routes each instance hostname to
  # http://localhost:8741.
}
