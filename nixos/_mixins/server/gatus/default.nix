{
  config,
  lib,
  noughtyLib,
  ...
}:
let
  inherit (config.noughty) host;
  inherit (config.noughty.network) tailNet;
  # Fleet checks test reachability only. Ping time from the VPS varies with
  # the tailnet path, so it is not a useful signal.
  tailnetPing = name: {
    inherit name;
    about = "${name} on the tailnet";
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
    builtins.removeAttrs endpoint [ "about" ]
    // {
      alerts = [
        (
          {
            type = "custom";
            description = endpoint.about;
          }
          // lib.optionalAttrs (endpoint.interval == "3h") {
            failure-threshold = 1;
            success-threshold = 1;
          }
        )
      ];
    };
  gatusPort = 8741;
  syncthingNetwork = import ../../../../lib/syncthing-network.nix;
  backupHosts = import ../../../../lib/backup-hosts.nix;
  snapraidHosts = import ../../../../lib/snapraid-hosts.nix;
  smartHosts = import ../../../../lib/smart-hosts.nix;
  beszel = import ../../../../lib/beszel.nix;
  registry = builtins.fromTOML (builtins.readFile ../../../../lib/registry-systems.toml);
  # Each check name ends with the host that runs the service, so an alert
  # says where to look. Tagged services read their host from the registry,
  # so the names follow a service when its tag moves to another host.
  hostsOf =
    tag: lib.attrNames (lib.filterAttrs (_name: entry: lib.elem tag (entry.tags or [ ])) registry);
  hostOf = tag: lib.concatStringsSep ", " (hostsOf tag);
  # Two identical instances on different providers monitor everything and
  # each other. The emoji tells them apart in the web UI and in Telegram.
  # Caddy serves each one on its own DNS-only hostname, so the status pages
  # do not depend on the Cloudflare proxy.
  instances = {
    atrius = {
      emoji = "🍕";
      hostname = "gatus-atrius.wimpys.world";
    };
    vader = {
      emoji = "🌷";
      hostname = "gatus-vader.wimpys.world";
    };
  };
  isGatus = noughtyLib.hostHasTag "gatus";
  instance = instances.${host.name} or null;
  # Each endpoint carries an `about` line, which becomes the alert description
  # in Telegram. withAlert moves it there, because Gatus has no such field.
  gatusEndpoint = name: {
    name = "Gatus ${instances.${name}.emoji} (${name})";
    about = "Status page at ${instances.${name}.hostname}";
    group = "Monitoring & Infrastructure";
    url = "https://${instances.${name}.hostname}";
    interval = "1m";
    conditions = [ "[STATUS] == 200" ];
  };
  # Services on the LAN or tailnet. The status pages are public, so they hide
  # the tailnet hostnames and ports.
  tailnetService =
    {
      name,
      about,
      group,
      url,
      conditions ? [ "[STATUS] == 200" ],
    }:
    {
      inherit
        name
        about
        group
        url
        conditions
        ;
      interval = "1m";
      ui = {
        hide-hostname = true;
        hide-port = true;
      };
    };
  # Cloudflare renews the edge certificates of proxied sites, and a lapsed
  # origin certificate shows up as an HTTP 526 in the availability checks.
  # So only the certificates that Caddy obtains are checked here: DNS-only
  # public sites, the tailnet names that come from Tailscale, and the Linux
  # Matters video site, which nothing in this fleet renews. Caddy renews about
  # 30 days before expiry, so 7 days left means renewal has been failing.
  certificateCheck =
    {
      name,
      server ? null,
    }:
    {
      name = if server == null then name else "${name} (${server})";
      about = "Certificate for ${name}";
      group = "Domain & Certificate Checks";
      url = "https://${name}";
      interval = "3h";
      ui.hide-hostname = lib.hasSuffix tailNet name;
      conditions = [ "[CERTIFICATE_EXPIRATION] > 168h" ];
    };
  domainCheck = name: {
    inherit name;
    about = "Domain registration for ${name}";
    group = "Domain & Certificate Checks";
    url = "https://${name}";
    interval = "3h";
    conditions = [ "[DOMAIN_EXPIRATION] > 168h" ];
  };
  # The discovery server answers 404 to a query without a device ID. A dead
  # backend gives a 502 from Caddy instead.
  syncthingDiscovery = node: {
    name = "Syncthing Discovery (${node})";
    about = "Global discovery server";
    group = "Monitoring & Infrastructure";
    url = "https://${syncthingNetwork.hostnames.${node}}/";
    interval = "1m";
    conditions = [ "[STATUS] == 404" ];
  };
  syncthingRelay = node: {
    name = "Syncthing Relay (${node})";
    about = "Relay server";
    group = "Monitoring & Infrastructure";
    url = "tcp://${syncthingNetwork.hostnames.${node}}:22067";
    interval = "1m";
    conditions = [ "[CONNECTED] == true" ];
  };
  # Caddy serves the age of the last nightly run, which starts at 03:00 with
  # up to 10 minutes of random delay. A failed condition leaves the alert's
  # error line empty, so the description names every failure it covers.
  backupHealth =
    node:
    tailnetService {
      name = "Backups (${node})";
      about = "Restic backup failed or is older than 27h, or a disk is over 90% full";
      group = "Backups";
      url = "https://${node}.${tailNet}/backup-health";
      conditions = [
        "[STATUS] == 200"
        "[BODY].result == ok"
        "[BODY].age_hours < 27"
        "[BODY].max_disk_percent < 90"
      ];
    };
  # SnapRAID syncs daily at 01:00 and scrubs on Mondays at 02:00.
  snapraidHealth =
    node:
    tailnetService {
      name = "SnapRAID (${node})";
      about = "SnapRAID sync or scrub failed, or is overdue";
      group = "Backups";
      url = "https://${node}.${tailNet}/snapraid-health";
      conditions = [
        "[STATUS] == 200"
        "[BODY].sync_ok == true"
        "[BODY].sync_age_hours < 27"
        "[BODY].scrub_ok == true"
        "[BODY].scrub_age_hours < 192"
      ];
    };
  # The summary refreshes every 10 minutes. The route answers 503 while a
  # drive fails its health check. The backup check already alerts on disk
  # space, so only hosts without one check it here.
  smartHealth =
    node:
    let
      checkSpace = !lib.elem node backupHosts;
    in
    tailnetService {
      name = "Disks (${node})";
      about =
        "A drive failed its S.M.A.R.T. health check, or the summary is older than 30m"
        + lib.optionalString checkSpace ", or a disk is over 90% full";
      group = "Storage";
      url = "https://${node}.${tailNet}/smart-health";
      conditions = [
        "[STATUS] == 200"
        "[BODY].ok == true"
        "[BODY].age_minutes < 30"
      ]
      ++ lib.optional checkSpace "[BODY].max_disk_percent < 90";
    };
  llamaSwap =
    node:
    tailnetService {
      name = "llama-swap (${node})";
      about = "LLM router";
      group = "AI Infra";
      url = "http://${node}.${tailNet}:8080/health";
    };
  # A one-token chat request through llama-swap proves that Gufo loads and
  # generates. llama-swap loads the model first when another model is
  # running, so the check allows a full minute.
  gufoChat =
    node:
    tailnetService {
      name = "Gufo chat (${node})";
      about = "Gufo failed a one-token chat request, or took over 60s";
      group = "AI Infra";
      url = "http://${node}.${tailNet}:8080/v1/chat/completions";
      conditions = [
        "[STATUS] == 200"
        "[RESPONSE_TIME] < 60000"
      ];
    }
    // {
      interval = "30m";
      method = "POST";
      headers."Content-Type" = "application/json";
      body = builtins.toJSON {
        model = "qwen4-35b-a3b";
        messages = [
          {
            role = "user";
            content = "Hi";
          }
        ];
        max_tokens = 1;
      };
      client.timeout = "60s";
    };
  # The summary refreshes every minute. A missing series means that a Gufo
  # update renamed a counter, so the Homepage card would show zeros.
  gufoHealth =
    node:
    tailnetService {
      name = "Gufo metrics (${node})";
      about = "The Gufo summary is older than 10m, Gufo is unreachable, or a Gufo counter is missing";
      group = "AI Infra";
      url = "https://${node}.${tailNet}/gufo-health";
      conditions = [
        "[STATUS] == 200"
        "[BODY].ok == true"
        "[BODY].age_minutes < 10"
      ];
    };
  moltis =
    node:
    tailnetService {
      name = "Moltis (${node})";
      about = "Moltis agent";
      group = "AI Infra";
      url = "https://${node}.${tailNet}:13443/health";
    };
  reframe =
    node:
    tailnetService {
      name = "ReFrame noVNC (${node})";
      about = "Browser remote desktop";
      group = "Home Lab";
      url = "https://${node}.${tailNet}/novnc/vnc.html";
    };
  endpoints = [
    {
      name = "Fibre Router";
      about = "Home fibre connection";
      group = "Monitoring & Infrastructure";
      url = "icmp://$GATUS_HOME_FIBRE_ROUTER";
      interval = "1m";
      ui.hide-hostname = true;
      conditions = [ "[RESPONSE_TIME] < 300" ];
    }
    # The office router is reachable only over the tailnet, so the path
    # from either VPS makes response time a poor signal.
    {
      name = "Lodge Router";
      about = "Office router at the lodge, over the tailnet";
      group = "Monitoring & Infrastructure";
      url = "icmp://router-lodge.${tailNet}";
      interval = "1m";
      ui.hide-hostname = true;
      conditions = [ "[CONNECTED] == true" ];
    }
  ]
  ++ map gatusEndpoint (builtins.attrNames instances)
  ++ map syncthingDiscovery (builtins.attrNames syncthingNetwork.hostnames)
  ++ map syncthingRelay (builtins.attrNames syncthingNetwork.hostnames)
  ++ [
    {
      name = "GoToSocial (${hostOf "gotosocial"})";
      about = "Fediverse server at wimpysworld.social";
      group = "Social & Websites";
      url = "https://wimpysworld.social/api/v1/instance";
      interval = "1m";
      conditions = [ "[STATUS] == 200" ];
    }
    {
      name = "Phanpy (${hostOf "gotosocial"})";
      about = "GoToSocial web client at app.wimpysworld.social";
      group = "Social & Websites";
      url = "https://app.wimpysworld.social";
      interval = "1m";
      conditions = [ "[STATUS] == 200" ];
    }
    {
      name = "Owncast Live (${hostOf "owncast"})";
      about = "Live streaming server at wimpysworld.live";
      group = "Social & Websites";
      url = "https://wimpysworld.live/api/status";
      interval = "1m";
      conditions = [ "[STATUS] == 200" ];
    }
    {
      name = "Wimpy's World (Cloudflare)";
      about = "Personal website at wimpys.world";
      group = "Social & Websites";
      url = "https://wimpys.world";
      interval = "1m";
      conditions = [
        "[STATUS] == 200"
        "[BODY] == pat(*Martin Wimpress</h1>*)"
      ];
    }
    {
      name = "ip.wimpys.world (Cloudflare)";
      about = "Public IP address Worker";
      group = "Social & Websites";
      url = "https://ip.wimpys.world";
      interval = "1m";
      conditions = [ "[STATUS] == 200" ];
    }
    {
      name = "Website (Cloudflare)";
      about = "Podcast website at linuxmatters.sh";
      group = "Linux Matters";
      url = "https://linuxmatters.sh";
      interval = "1m";
      conditions = [
        "[STATUS] == 200"
        "[BODY] == pat(*New episode every fortnight*)"
      ];
    }
    {
      name = "Video (external)";
      about = "Podcast video site at video.linuxmatters.net";
      group = "Linux Matters";
      url = "https://video.linuxmatters.net";
      interval = "1m";
      conditions = [
        "[STATUS] == 200"
        "[BODY] == pat(*<title>Linux Matters</title>*)"
      ];
    }
    {
      name = "The Cauldron (${hostOf "matrix"})";
      about = "Matrix homeserver";
      group = "AI Infra";
      url = "https://matrix.wimpys.world/_matrix/client/versions";
      interval = "1m";
      conditions = [ "[STATUS] == 200" ];
    }
    {
      name = "LibreChat (${hostOf "librechat"})";
      about = "AI chat at ai.wimpys.world";
      group = "AI Infra";
      url = "https://ai.wimpys.world";
      interval = "1m";
      conditions = [
        "[STATUS] == 200"
        "[BODY] == pat(*<title>LibreChat</title>*)"
      ];
    }
    # Tinyauth answers 401 before Caddy proxies to Roamgate, so these
    # checks cover the tunnel, Caddy, and Tinyauth, not Roamgate itself.
    {
      name = "Herdr (skrye)";
      about = "Herdr web terminal";
      group = "AI Infra";
      url = "https://herdr-skrye.wimpys.world";
      interval = "1m";
      conditions = [ "[STATUS] == 401" ];
    }
    {
      name = "Herdr (zannah)";
      about = "Herdr web terminal";
      group = "AI Infra";
      url = "https://herdr-zannah.wimpys.world";
      interval = "1m";
      conditions = [ "[STATUS] == 401" ];
    }
  ]
  # maul is offline until it is rebuilt. Add it back when it returns.
  ++ map llamaSwap [
    "revan"
    "skrye"
    "zannah"
  ]
  ++ map gufoChat (hostsOf "strix-halo")
  ++ map gufoHealth (hostsOf "strix-halo")
  ++ map moltis [
    "skrye"
    "traya"
    "zannah"
  ]
  ++ [
    (tailnetService {
      name = "Silo (${hostOf "silo"})";
      about = "Media server";
      group = "Home Lab";
      url = "http://${hostOf "silo"}.${tailNet}:8090/api/v1/health";
    })
    (tailnetService {
      name = "Silo Jellyfin API (${hostOf "silo"})";
      about = "Jellyfin-compatible endpoint";
      group = "Home Lab";
      url = "http://${hostOf "silo"}.${tailNet}:8096/System/Info/Public";
    })
    (tailnetService {
      name = "Silo Audiobookshelf API (${hostOf "silo"})";
      about = "Audiobookshelf-compatible endpoint";
      group = "Home Lab";
      url = "http://${hostOf "silo"}.${tailNet}:13378/ping";
    })
    {
      name = "Weave Notes (${hostOf "weave"})";
      about = "Notebook at notes.wimpys.world";
      group = "Home Lab";
      url = "https://notes.wimpys.world";
      interval = "1m";
      conditions = [ "[STATUS] == 200" ];
    }
    (tailnetService {
      name = "Soju IRC Bouncer (${hostOf "irc-bouncer"})";
      about = "IRC bouncer";
      group = "Home Lab";
      url = "tcp://${hostOf "irc-bouncer"}.${tailNet}:6667";
      conditions = [ "[CONNECTED] == true" ];
    })
    (tailnetService {
      name = "Homepage (${hostOf "homepage"})";
      about = "Dashboard";
      group = "Home Lab";
      url = "https://${hostOf "homepage"}.${tailNet}/";
    })
    (tailnetService {
      name = "Flood (skrye)";
      about = "Transmission web UI";
      group = "Home Lab";
      url = "http://skrye.${tailNet}:9091";
    })
  ]
  ++ map reframe [
    "skrye"
    "zannah"
  ]
  ++ map backupHealth backupHosts
  ++ map snapraidHealth snapraidHosts
  ++ map smartHealth smartHosts
  ++ [
    (tailnetService {
      name = "Beszel (${beszel.hub})";
      about = "Host metrics hub";
      group = "Monitoring & Infrastructure";
      url = "http://${beszel.hub}.${tailNet}:${toString beszel.port}/api/health";
    })
  ]
  ++ map tailnetPing [
    "atrius"
    "cognus"
    "revan"
    "skrye"
    "traya"
    "vader"
    "zannah"
  ]
  ++ map domainCheck [
    "wimpys.world"
    "wimpysworld.com"
    "wimpysworld.link"
    "wimpysworld.social"
    "wimpysworld.live"
    "linuxmatters.sh"
  ]
  ++ map certificateCheck (
    [
      {
        name = "matrix.wimpys.world";
        server = hostOf "matrix";
      }
      {
        name = "gatus-vader.wimpys.world";
        server = "vader";
      }
      {
        name = "gatus-atrius.wimpys.world";
        server = "atrius";
      }
      {
        name = "video.linuxmatters.net";
        server = "external";
      }
    ]
    ++ lib.mapAttrsToList (server: name: { inherit name server; }) syncthingNetwork.hostnames
    ++ [
      {
        name = syncthingNetwork.legacy.hostname;
        server = syncthingNetwork.legacy.host;
      }
    ]
    ++ map (node: { name = "${node}.${tailNet}"; }) [
      "atrius"
      "revan"
      "skrye"
      "vader"
      "zannah"
    ]
  );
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
            # The error line comes last, because it is empty when the
            # endpoint recovers or fails a condition, and Telegram trims it.
            text = lib.concatStringsSep "\n" [
              "[ALERT_TRIGGERED_OR_RESOLVED] [ENDPOINT_NAME]"
              "[ALERT_DESCRIPTION]"
              "${host.name} ${instance.emoji}"
              "[RESULT_ERRORS]"
            ];
          };
          placeholders.ALERT_TRIGGERED_OR_RESOLVED = {
            TRIGGERED = "🔴";
            RESOLVED = "🟢";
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

  networking.firewall.allowedTCPPorts = [
    80
    443
  ];

  services.caddy.virtualHosts.${instance.hostname}.extraConfig = ''
    encode zstd gzip
    reverse_proxy 127.0.0.1:${toString gatusPort}
  '';
}
