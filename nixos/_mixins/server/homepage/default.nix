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
  tailnetHost = "${host.name}.${tailNet}";
  homepagePort = 8082;

  registry = builtins.fromTOML (builtins.readFile ../../../../lib/registry-systems.toml);
  # Tailscale machine names of the devices that get a card. Revan reads their
  # state from its own `tailscale status`, so no API token is needed.
  tailnetDevices = [
    "atrius"
    "bane"
    "cognus"
    "felkor"
    "ipad"
    "iphone-13-pro"
    "lenovo-tb-j706l"
    "maul"
    "ravi"
    "revan"
    "router-lodge"
    "shaa"
    "sidious"
    "skrye"
    "tanis"
    "travel-router-ax1800"
    "travel-router-beryl-ax"
    "travel-router-slate-plus"
    "traya"
    "vader"
    "zannah"
  ];
  tailnetStatusDir = "/var/lib/tailnet-status";
  # Peers report LastSeen only while offline, so an online device shows the
  # time of this run. Mullvad exit nodes report no OS, so they are skipped.
  tailnetStatus = pkgs.writeShellApplication {
    name = "tailnet-status";
    runtimeInputs = with pkgs; [
      coreutils
      jq
      tailscale
    ];
    text = ''
      tailscale status --json | jq --arg now "$(date -u +%FT%TZ)" '
        [(.Self | .local = true)] + [.Peer[]]
        | map(select(.OS != ""))
        | map({
            key: (.DNSName | split(".")[0]),
            value: {
              online: .Online,
              lastSeen: (if .Online then $now else .LastSeen end),
              address: (.TailscaleIPs[0] // ""),
              connection: (
                if .local then "local"
                elif (.Online | not) then "-"
                elif (.CurAddr // "") != "" then "direct"
                else "relay " + (.Relay // "?")
                end
              )
            }
          })
        | from_entries
      ' > "${tailnetStatusDir}/status.json.tmp"
      mv "${tailnetStatusDir}/status.json.tmp" "${tailnetStatusDir}/status.json"
    '';
  };
  syncDefs = import ../../../../home-manager/_mixins/filesync/syncthing-devices.nix;
  syncNetwork = import ../../../../lib/syncthing-network.nix;

  hostsWithTag =
    tag: lib.attrNames (lib.filterAttrs (_name: entry: lib.elem tag (entry.tags or [ ])) registry);

  isNixOSTailnetHost =
    _name: entry:
    let
      tags = entry.tags or [ ];
    in
    lib.hasSuffix "-linux" entry.platform
    && (entry.kind == "computer" || entry.kind == "server")
    && !(lib.elem "iso" tags)
    && !(lib.elem "steamdeck" tags)
    && !(lib.elem "wsl" tags)
    && !(lib.elem "openstack" tags);

  tailnetHosts = lib.attrNames (lib.filterAttrs isNixOSTailnetHost registry);
  syncthingHosts = lib.filter (node: builtins.hasAttr node syncDefs.devices) tailnetHosts;
  roamgateHosts = hostsWithTag "roamgate";
  # Caddy on NixOS and Tailscale Serve on Darwin offer Moltis to the tailnet.
  moltisHosts = hostsWithTag "moltis";
  roamgateTunnelIds = {
    skrye = "070f7266-acd1-445c-9128-90ebda04a95e";
    zannah = "2fc365ae-359c-46fa-9f02-301946b8db15";
  };
  reframeHosts = hostsWithTag "reframe";
  # maul is offline until it is rebuilt. Remove it from this list when it
  # returns.
  offlineHosts = [ "maul" ];
  backupHosts = import ../../../../lib/backup-hosts.nix;
  snapraidHosts = import ../../../../lib/snapraid-hosts.nix;
  smartHosts = import ../../../../lib/smart-hosts.nix;
  beszel = import ../../../../lib/beszel.nix;
  beszelUrl = "http://${beszel.hub}.${tailNet}:${toString beszel.port}";
  # sops keeps key names in plain text. The Beszel widgets appear once the
  # hub's superuser login is in secrets/homepage.yaml.
  hasBeszelLogin = lib.hasInfix "\nHOMEPAGE_VAR_BESZEL_PASSWORD:" (
    "\n" + builtins.readFile ../../../../secrets/homepage.yaml
  );
  beszelWidget =
    extra:
    lib.optionalAttrs hasBeszelLogin {
      widget = {
        type = "beszel";
        url = beszelUrl;
        username = "{{HOMEPAGE_VAR_BESZEL_USERNAME}}";
        password = "{{HOMEPAGE_VAR_BESZEL_PASSWORD}}";
        version = 2;
      }
      // extra;
    };
  inferenceHosts = lib.filter (name: !lib.elem name offlineHosts) (hostsWithTag "inference");
  # Gufo serves the chat models on these hosts, and the gufo-status module
  # adds up its last 24 hours.
  strixHaloHosts = hostsWithTag "strix-halo";
in
lib.mkIf (noughtyLib.hostHasTag "homepage") {
  environment.shellAliases = {
    homepage-log = "journalctl _SYSTEMD_UNIT=homepage-dashboard.service";
  };

  sops = {
    secrets = {
      HOMEPAGE_VAR_SILO_API_KEY = {
        sopsFile = ../../../../secrets/homepage.yaml;
        owner = "root";
        group = "root";
        mode = "0400";
      };
      HOMEPAGE_VAR_SYNCTHING_API_KEY = {
        sopsFile = ../../../../secrets/syncthing.yaml;
        key = "apikey";
        owner = "root";
        group = "root";
        mode = "0400";
      };
      HOMEPAGE_VAR_CLOUDFLARE_ACCOUNT_ID = {
        sopsFile = ../../../../secrets/cloudflare.yaml;
        key = "CLOUDFLARE_ACCOUNT_ID";
        owner = "root";
        group = "root";
        mode = "0400";
      };
      HOMEPAGE_VAR_CLOUDFLARE_API_TOKEN = {
        sopsFile = ../../../../secrets/cloudflare.yaml;
        key = "CLOUDFLARE_API_TOKEN";
        owner = "root";
        group = "root";
        mode = "0400";
      };
    }
    //
      lib.genAttrs
        (lib.optionals hasBeszelLogin [
          "HOMEPAGE_VAR_BESZEL_USERNAME"
          "HOMEPAGE_VAR_BESZEL_PASSWORD"
        ])
        (_: {
          sopsFile = ../../../../secrets/homepage.yaml;
          owner = "root";
          group = "root";
          mode = "0400";
        });

    templates."homepage.env" = {
      content = ''
        HOMEPAGE_VAR_SILO_API_KEY=${config.sops.placeholder.HOMEPAGE_VAR_SILO_API_KEY}
        HOMEPAGE_VAR_SYNCTHING_API_KEY=${config.sops.placeholder.HOMEPAGE_VAR_SYNCTHING_API_KEY}
        HOMEPAGE_VAR_CLOUDFLARE_ACCOUNT_ID=${config.sops.placeholder.HOMEPAGE_VAR_CLOUDFLARE_ACCOUNT_ID}
        HOMEPAGE_VAR_CLOUDFLARE_API_TOKEN=${config.sops.placeholder.HOMEPAGE_VAR_CLOUDFLARE_API_TOKEN}
      ''
      + lib.optionalString hasBeszelLogin ''
        HOMEPAGE_VAR_BESZEL_USERNAME=${config.sops.placeholder.HOMEPAGE_VAR_BESZEL_USERNAME}
        HOMEPAGE_VAR_BESZEL_PASSWORD=${config.sops.placeholder.HOMEPAGE_VAR_BESZEL_PASSWORD}
      '';
      owner = "root";
      group = "root";
      mode = "0400";
      restartUnits = [ "homepage-dashboard.service" ];
    };
  };

  services = {
    # Caddy does not sort a path route past the catch-all @homepage route, so
    # this block goes last, after the status routes from other modules.
    caddy.virtualHosts."${tailnetHost}".extraConfig =
      lib.mkIf (config.services.caddy.enable && config.services.tailscale.enable)
        (
          lib.mkAfter ''
            handle /tailnet-status {
              @notTailscale not remote_ip 100.64.0.0/10 fd7a:115c:a1e0::/48
              respond @notTailscale 403
              rewrite * /status.json
              root * ${tailnetStatusDir}
              file_server
            }
            @homepage not path /syncthing /syncthing/* /socket /uploads /uploads/*
            handle @homepage {
              reverse_proxy 127.0.0.1:${toString homepagePort}
            }
          ''
        );

    homepage-dashboard = {
      enable = true;
      listenPort = homepagePort;
      openFirewall = false;
      environmentFiles = [ config.sops.templates."homepage.env".path ];
      allowedHosts = lib.concatStringsSep "," [
        "localhost:${toString homepagePort}"
        "127.0.0.1:${toString homepagePort}"
        host.name
        "${host.name}:${toString homepagePort}"
        tailnetHost
        "${tailnetHost}:${toString homepagePort}"
      ];

      settings = {
        title = "Wimpy's World";
        description = "Infrastructure, Media & Tailnet Dashboard";
        theme = "dark";
        color = "slate";
        headerStyle = "clean";
        statusStyle = "dot";
        hideVersion = true;
        layout = {
          "Media & Notes (Revan)" = {
            style = "row";
            columns = 4;
          };
          "AI & Agents" = {
            style = "row";
            columns = 4;
          };
          "Monitoring & Infrastructure" = {
            style = "row";
            columns = 3;
          };
          "Websites" = {
            style = "row";
            columns = 2;
          };
          "Social" = {
            style = "row";
            columns = 3;
          };
          "Remote Access" = {
            style = "row";
            columns = 3;
          };
          "Tailnet Devices" = {
            style = "row";
            columns = 4;
          };
          "Syncthing Fleet" = {
            style = "row";
            columns = 4;
          };
          "Syncthing Servers" = {
            style = "row";
            columns = 2;
          };
          "Storage" = {
            style = "row";
            columns = 3;
          };
        };
      };

      widgets = [
        {
          resources = {
            label = "Revan";
            cpu = true;
            memory = true;
            cputemp = true;
            uptime = true;
            units = "metric";
          };
        }
        {
          resources = {
            label = "Storage";
            expanded = true;
            disk = [
              "/"
              "/srv/pool"
              "/mnt/snapshot"
            ];
          };
        }
        {
          search = {
            provider = "custom";
            url = "https://kagi.com/search?q=";
            suggestionUrl = "https://kagi.com/api/autosuggest?q=";
            showSearchSuggestions = true;
            target = "_blank";
          };
        }
      ];

      services = [
        {
          "Media & Notes (Revan)" = [
            {
              "Silo" = {
                icon = "jellyfin.svg";
                href = "http://${tailnetHost}:8090";
                description = "Silo media server on revan";
                siteMonitor = "http://127.0.0.1:8090/api/v1/health";
                widget = {
                  type = "jellyfin";
                  url = "http://127.0.0.1:8096";
                  key = "{{HOMEPAGE_VAR_SILO_API_KEY}}";
                  version = 2;
                  enableBlocks = true;
                  enableNowPlaying = true;
                  enableUser = true;
                  showEpisodeNumber = true;
                  fields = [
                    "movies"
                    "series"
                    "episodes"
                  ];
                };
              };
            }
            {
              "Silo (Jellyfin API)" = {
                icon = "jellyfin.svg";
                href = "http://${tailnetHost}:8096";
                description = "Jellyfin-compatible endpoint on revan";
                siteMonitor = "http://127.0.0.1:8096/System/Info/Public";
                widget = {
                  type = "customapi";
                  url = "http://127.0.0.1:8096/System/Info/Public";
                  mappings = [
                    {
                      field = "ServerName";
                      label = "Server";
                      format = "text";
                    }
                    {
                      field = "Version";
                      label = "Compat";
                      format = "text";
                    }
                  ];
                };
              };
            }
            {
              "Silo (Audiobookshelf API)" = {
                icon = "audiobookshelf.svg";
                href = "http://${tailnetHost}:13378";
                description = "Audiobookshelf-compatible endpoint on revan";
                siteMonitor = "http://127.0.0.1:13378/ping";
                widget = {
                  type = "customapi";
                  url = "http://127.0.0.1:13378/status";
                  mappings = [
                    {
                      field = "app";
                      label = "Surface";
                      format = "text";
                    }
                    {
                      field = "serverVersion";
                      label = "Compat";
                      format = "text";
                    }
                  ];
                };
              };
            }
            {
              "Weave Notes" = {
                icon = "mdi-language-markdown";
                href = "https://notes.wimpys.world";
                description = "Zettelkasten notebook web interface";
                siteMonitor = "http://127.0.0.1:8000";
                widget = {
                  type = "cloudflared";
                  accountid = "{{HOMEPAGE_VAR_CLOUDFLARE_ACCOUNT_ID}}";
                  tunnelid = "49acf03b-9085-4d78-a60c-154b54d02406";
                  key = "{{HOMEPAGE_VAR_CLOUDFLARE_API_TOKEN}}";
                };
              };
            }
          ];
        }
        {
          "AI & Agents" = [
            {
              "LibreChat" = {
                icon = "librechat.svg";
                href = "https://ai.wimpys.world";
                description = "Self-hosted AI chat platform";
                siteMonitor = "http://127.0.0.1:3080";
                widget = {
                  type = "cloudflared";
                  accountid = "{{HOMEPAGE_VAR_CLOUDFLARE_ACCOUNT_ID}}";
                  tunnelid = "1efaa599-51f7-4825-b2fa-3df1233883e6";
                  key = "{{HOMEPAGE_VAR_CLOUDFLARE_API_TOKEN}}";
                };
              };
            }
          ]
          # llama-swap listens on every interface and the firewall trusts the
          # tailnet, so Homepage reads each host directly.
          ++ (map (node: {
            "llama-swap (${node})" = {
              icon = "ollama.svg";
              href = "https://${node}.${tailNet}:18443";
              description = "LLM inference router on ${node}";
              siteMonitor = "http://${node}.${tailNet}:8080/health";
              widget =
                if lib.elem node strixHaloHosts then
                  {
                    type = "customapi";
                    url = "https://${node}.${tailNet}/gufo-status";
                    refreshInterval = 60000;
                    mappings = [
                      {
                        field = "model";
                        label = "Model";
                        format = "text";
                      }
                      {
                        field = "requests_24h";
                        label = "Requests (24h)";
                        format = "number";
                      }
                      {
                        field = "gen_tps_24h";
                        label = "Gen tok/s";
                        format = "float";
                      }
                      {
                        field = "draft_acceptance_24h";
                        label = "Acceptance";
                        format = "percent";
                      }
                    ];
                  }
                else
                  {
                    type = "customapi";
                    url = "http://${node}.${tailNet}:8080/running";
                    mappings = [
                      {
                        field = "running";
                        label = "Loaded Models";
                        format = "size";
                      }
                    ];
                  };
            };
          }) inferenceHosts)
          ++ (map (node: {
            "Roamgate (${node})" = {
              icon = "terminal.svg";
              href = "https://herdr-${node}.wimpys.world";
              description = "Herdr Roamgate web terminal on ${node}";
              ping = "${node}.${tailNet}";
            }
            // lib.optionalAttrs (builtins.hasAttr node roamgateTunnelIds) {
              widget = {
                type = "cloudflared";
                accountid = "{{HOMEPAGE_VAR_CLOUDFLARE_ACCOUNT_ID}}";
                tunnelid = roamgateTunnelIds.${node};
                key = "{{HOMEPAGE_VAR_CLOUDFLARE_API_TOKEN}}";
              };
            };
          }) roamgateHosts)
          ++ (map (node: {
            "Moltis (${node})" = {
              icon = "mdi-robot-outline";
              href = "https://${node}.${tailNet}:13443";
              description = "Moltis agent on ${node}";
              siteMonitor = "https://${node}.${tailNet}:13443/health";
              # Moltis sums its stored 30-second samples, so these 24-hour
              # totals survive a restart. Each request reads about 2,900
              # samples, so the widget refreshes once a minute.
              widget = {
                type = "customapi";
                url = "https://${node}.${tailNet}:13443/api/metrics/insights?days=1";
                refreshInterval = 60000;
                mappings = [
                  {
                    field = "completions";
                    label = "Completions";
                    format = "number";
                  }
                  {
                    field = "input_tokens";
                    label = "Tokens in";
                    format = "number";
                  }
                  {
                    field = "output_tokens";
                    label = "Tokens out";
                    format = "number";
                  }
                  {
                    field = "tool_executions";
                    label = "Tool calls";
                    format = "number";
                  }
                ];
              };
            };
          }) moltisHosts);
        }
        {
          "Monitoring & Infrastructure" = [
            {
              "Gatus 🌷" = {
                icon = "gatus.svg";
                href = "https://gatus-vader.wimpys.world";
                description = "Uptime and certificate status from vader";
                siteMonitor = "https://gatus-vader.wimpys.world";
                widget = {
                  type = "gatus";
                  url = "https://gatus-vader.wimpys.world";
                };
              };
            }
            {
              "Gatus 🍕" = {
                icon = "gatus.svg";
                href = "https://gatus-atrius.wimpys.world";
                description = "Uptime and certificate status from atrius";
                siteMonitor = "https://gatus-atrius.wimpys.world";
                widget = {
                  type = "gatus";
                  url = "https://gatus-atrius.wimpys.world";
                };
              };
            }
            {
              "Beszel" = {
                icon = "beszel.svg";
                href = beszelUrl;
                description = "Host metrics hub on ${beszel.hub}";
                siteMonitor = "${beszelUrl}/api/health";
              }
              // beszelWidget {
                fields = [
                  "systems"
                  "up"
                ];
              };
            }
          ]
          ++ map (node: {
            "${node}" = {
              icon = "beszel.svg";
              href = beszelUrl;
              ping = "${node}.${tailNet}";
            }
            // beszelWidget {
              systemId = node;
              # The widget shows at most four fields. A virtual machine has
              # no real temperature sensors, and a host with a GPU shows it
              # in place of the root disk.
              fields =
                if lib.elem node beszel.virtualMachines then
                  [
                    "cpu"
                    "memory"
                    "disk"
                    "network"
                  ]
                else
                  [
                    "cpu"
                    "memory"
                    (if (registry.${node}.gpu.vendors or [ ]) != [ ] then "gpu" else "disk")
                    "temp"
                  ];
            };
          }) beszel.agents;
        }
        {
          "Websites" = [
            {
              "Wimpy's World" = {
                icon = "mdi-web";
                href = "https://wimpys.world";
                description = "Personal blog and notes";
                siteMonitor = "https://wimpys.world";
                widget = {
                  type = "customapi";
                  url = "https://wimpys.world/blog/index.json";
                  refreshInterval = 3600000;
                  mappings = [
                    {
                      label = "Posts";
                      format = "size";
                    }
                    {
                      field = {
                        "0" = "title";
                      };
                      label = "Latest";
                      format = "text";
                    }
                  ];
                };
              };
            }
            {
              "ip.wimpys.world" = {
                icon = "mdi-ip-network";
                href = "https://ip.wimpys.world";
                description = "Public IP address Cloudflare Worker";
                siteMonitor = "https://ip.wimpys.world";
              };
            }
            {
              "Linux Matters" = {
                icon = "mdi-podcast";
                href = "https://linuxmatters.sh";
                description = "Linux Matters podcast website";
                siteMonitor = "https://linuxmatters.sh";
                widget = {
                  type = "customapi";
                  url = "https://itunes.apple.com/lookup?id=1682797246";
                  refreshInterval = 3600000;
                  mappings = [
                    {
                      field = {
                        results = {
                          "0" = "trackCount";
                        };
                      };
                      label = "Episodes";
                      format = "number";
                    }
                    {
                      field = {
                        results = {
                          "0" = "releaseDate";
                        };
                      };
                      label = "Latest";
                      format = "date";
                      dateStyle = "medium";
                    }
                    {
                      field = {
                        results = {
                          "0" = "trackTimeMillis";
                        };
                      };
                      label = "Runtime";
                      format = "duration";
                    }
                  ];
                };
              };
            }
          ];
        }
        {
          "Social" = [
            {
              "The Cauldron (Matrix)" = {
                icon = "matrix.svg";
                href = "https://matrix.wimpys.world";
                description = "Tuwunel Matrix homeserver on ${lib.concatStringsSep ", " (hostsWithTag "matrix")}";
                siteMonitor = "https://matrix.wimpys.world/_matrix/client/versions";
                widget = {
                  type = "customapi";
                  url = "https://matrix.wimpys.world/_matrix/client/versions";
                  mappings = [
                    {
                      field = {
                        "net.zemos.msc4383.server" = "name";
                      };
                      label = "Server";
                      format = "text";
                    }
                    {
                      field = {
                        "net.zemos.msc4383.server" = "version";
                      };
                      label = "Version";
                      format = "text";
                    }
                    {
                      field = "versions";
                      label = "Specs";
                      format = "size";
                    }
                  ];
                };
              };
            }
            {
              "GoToSocial" = {
                icon = "gotosocial.svg";
                href = "https://wimpysworld.social";
                description = "Fediverse instance on ${lib.concatStringsSep ", " (hostsWithTag "gotosocial")}";
                widget = {
                  type = "customapi";
                  url = "https://wimpysworld.social/api/v1/instance";
                  headers = {
                    "User-Agent" = "Homepage";
                  };
                  mappings = [
                    {
                      field = "version";
                      label = "Version";
                      format = "text";
                    }
                    {
                      field = {
                        stats = "user_count";
                      };
                      label = "Users";
                      format = "number";
                    }
                    {
                      field = {
                        stats = "status_count";
                      };
                      label = "Statuses";
                      format = "number";
                    }
                    {
                      field = {
                        stats = "domain_count";
                      };
                      label = "Peers";
                      format = "number";
                    }
                  ];
                };
              };
            }
            {
              "Phanpy" = {
                icon = "mdi-mastodon";
                href = "https://app.wimpysworld.social";
                description = "Phanpy web client for GoToSocial on ${lib.concatStringsSep ", " (hostsWithTag "gotosocial")}";
                siteMonitor = "https://app.wimpysworld.social";
                # Phanpy runs in the browser, so its build record is the only
                # data it serves. It shows whether the freshener keeps it current.
                widget = {
                  type = "customapi";
                  url = "https://app.wimpysworld.social/version.json";
                  mappings = [
                    {
                      field = "buildTime";
                      label = "Built";
                      format = "relativeDate";
                    }
                    {
                      field = "commitHash";
                      label = "Commit";
                      format = "text";
                    }
                  ];
                };
              };
            }
            {
              "Owncast Live" = {
                icon = "owncast.svg";
                href = "https://wimpysworld.live";
                description = "Production live streaming server on ${lib.concatStringsSep ", " (hostsWithTag "owncast")}";
                siteMonitor = "https://wimpysworld.live/api/status";
                widget = {
                  type = "customapi";
                  url = "https://wimpysworld.live/api/status";
                  mappings = [
                    {
                      field = "online";
                      label = "Stream";
                      format = "text";
                      remap = [
                        {
                          value = true;
                          to = "Live";
                        }
                        {
                          value = false;
                          to = "Offline";
                        }
                      ];
                    }
                    {
                      field = "versionNumber";
                      label = "Version";
                      format = "text";
                    }
                  ];
                };
              };
            }
            {
              "Soju IRC Bouncer" = {
                icon = "mdi-forum-outline";
                href = "https://${tailnetHost}";
                description = "Multi-network IRC bouncer on revan (:6667)";
                ping = "127.0.0.1";
                # Soju's own metrics, turned into JSON every minute on revan.
                widget = {
                  type = "customapi";
                  url = "https://${tailnetHost}/soju-status";
                  mappings = [
                    {
                      field = "clients";
                      label = "Clients";
                      format = "number";
                    }
                    {
                      field = "networks";
                      label = "Networks";
                      format = "number";
                    }
                    {
                      field = "messages";
                      label = "Messages";
                      format = "number";
                    }
                    {
                      field = "connect_errors";
                      label = "Connect errors";
                      format = "number";
                    }
                  ];
                };
              };
            }
          ];
        }
        {
          "Remote Access" =
            (map (node: {
              "ReFrame noVNC (${node})" = {
                icon = "novnc.svg";
                href = "https://${node}.${tailNet}/novnc";
                description = "Browser remote desktop on ${node}";
                ping = "${node}.${tailNet}";
                widget = {
                  type = "customapi";
                  url = "https://${node}.${tailNet}/reframe-status";
                  mappings = [
                    {
                      field = "state";
                      label = "State";
                      format = "text";
                    }
                    {
                      field = "viewers";
                      label = "Viewers";
                      format = "number";
                    }
                    {
                      field = "last_viewer";
                      label = "Last viewer";
                      format = "text";
                    }
                    {
                      field = "last_ended";
                      label = "Last session";
                      format = "relativeDate";
                    }
                  ];
                };
              };
            }) reframeHosts)
            ++ [
              {
                "Flood / Transmission (skrye)" = {
                  icon = "flood.svg";
                  href = "https://skrye.${tailNet}:19091";
                  description = "Flood web UI for Transmission on skrye";
                  ping = "skrye.${tailNet}";
                  widget = {
                    type = "transmission";
                    url = "http://skrye.${tailNet}:9091";
                  };
                };
              }
            ];
        }
        {
          "Tailnet Devices" = map (name: {
            ${name} = {
              icon = "tailscale.svg";
              ping = "${name}.${tailNet}";
              widget = {
                type = "customapi";
                url = "https://${tailnetHost}/tailnet-status";
                mappings = [
                  {
                    field.${name} = "online";
                    label = "State";
                    format = "text";
                    remap = [
                      {
                        value = true;
                        to = "Online";
                      }
                      {
                        value = false;
                        to = "Offline";
                      }
                    ];
                  }
                  {
                    field.${name} = "lastSeen";
                    label = "Last seen";
                    format = "relativeDate";
                  }
                  {
                    field.${name} = "address";
                    label = "Address";
                    format = "text";
                  }
                  {
                    field.${name} = "connection";
                    label = "Connection";
                    format = "text";
                  }
                ];
              };
            };
          }) tailnetDevices;
        }
        {
          "Syncthing Fleet" = map (node: {
            "Syncthing (${node})" = {
              icon = "syncthing.svg";
              href = "https://${node}.${tailNet}/syncthing/";
              description = "Syncthing web GUI on ${node}";
              ping = "${node}.${tailNet}";
              # Every host shares one API key, and Caddy proxies the REST API
              # on the tailnet, so each card shows that host's sync state.
              widget = {
                type = "customapi";
                url = "https://${node}.${tailNet}/syncthing/rest/db/completion";
                headers = {
                  "X-API-Key" = "{{HOMEPAGE_VAR_SYNCTHING_API_KEY}}";
                };
                mappings = [
                  {
                    field = "completion";
                    label = "Completion";
                    format = "percent";
                  }
                  {
                    field = "globalItems";
                    label = "Items";
                    format = "number";
                  }
                  {
                    field = "globalBytes";
                    label = "Size";
                    format = "bytes";
                  }
                  {
                    field = "needItems";
                    label = "Pending";
                    format = "number";
                  }
                ];
              };
            };
          }) syncthingHosts;
        }
        {
          "Syncthing Servers" = lib.concatLists (
            lib.mapAttrsToList (node: hostname: [
              {
                "Syncthing Discovery (${node})" = {
                  icon = "syncthing.svg";
                  href = "https://${hostname}/";
                  description = "Global discovery server on ${node}";
                  ping = hostname;
                };
              }
              {
                "Syncthing Relay (${node})" = {
                  icon = "syncthing.svg";
                  description = "Relay server on ${node} (:22067)";
                  ping = hostname;
                  widget = {
                    type = "customapi";
                    url = "https://${node}.${tailNet}/relay-status";
                    mappings = [
                      {
                        field = "numConnections";
                        label = "Clients";
                        format = "number";
                      }
                      {
                        field = "numActiveSessions";
                        label = "Sessions";
                        format = "number";
                      }
                      {
                        field = "bytesProxied";
                        label = "Proxied";
                        format = "bytes";
                      }
                      {
                        field = "uptimeSeconds";
                        label = "Uptime";
                        format = "duration";
                      }
                    ];
                  };
                };
              }
            ]) syncNetwork.hostnames
          );
        }
        {
          "Storage" =
            map (node: {
              "Restic (${node})" = {
                icon = "mdi-backup-restore";
                description = "Nightly Restic backups on ${node}";
                widget = {
                  type = "customapi";
                  url = "https://${node}.${tailNet}/backup-status";
                  mappings = [
                    {
                      field = "finished";
                      label = "Last run";
                      format = "relativeDate";
                    }
                    {
                      field = "result";
                      label = "Result";
                      format = "text";
                    }
                    {
                      field = {
                        repositories = {
                          r2 = "snapshots";
                        };
                      };
                      label = "R2";
                      format = "number";
                    }
                    {
                      field = {
                        repositories = {
                          idrive = "snapshots";
                        };
                      };
                      label = "IDrive";
                      format = "number";
                    }
                  ];
                };
              };
            }) backupHosts
            ++ map (node: {
              "SnapRAID (${node})" = {
                icon = "mdi-harddisk";
                description = "SnapRAID parity on ${node}";
                widget = {
                  type = "customapi";
                  url = "https://${node}.${tailNet}/snapraid-status";
                  mappings = [
                    {
                      field.sync = "finished";
                      label = "Last sync";
                      format = "relativeDate";
                    }
                    {
                      field.sync = "result";
                      label = "Sync";
                      format = "text";
                    }
                    {
                      field.scrub = "finished";
                      label = "Last scrub";
                      format = "relativeDate";
                    }
                    {
                      field.scrub = "result";
                      label = "Scrub";
                      format = "text";
                    }
                  ];
                };
              };
            }) snapraidHosts
            # The dot turns red while a drive fails its health check. Drives
            # in standby are not counted.
            ++ map (node: {
              "Disks (${node})" = {
                icon = "mdi-harddisk-plus";
                description = "S.M.A.R.T. health on ${node}";
                siteMonitor = "https://${node}.${tailNet}/smart-health";
                widget = {
                  type = "customapi";
                  url = "https://${node}.${tailNet}/smart-status";
                  mappings = [
                    {
                      field = "health";
                      label = "Healthy";
                      format = "text";
                    }
                    {
                      field = "max_temp";
                      label = "Hottest";
                      format = "number";
                      suffix = "°C";
                    }
                    {
                      field = "bad_sectors";
                      label = "Bad sectors";
                      format = "number";
                    }
                    {
                      field = "crc_errors";
                      label = "CRC errors";
                      format = "number";
                    }
                  ];
                };
              };
            }) smartHosts;
        }
      ];
    };
  };

  systemd.tmpfiles.rules = [
    "d ${tailnetStatusDir} 0755 root root"
  ];

  systemd.services.tailnet-status = {
    description = "Write the tailnet device status for Homepage";
    after = [ "tailscaled.service" ];
    serviceConfig = {
      ExecStart = lib.getExe tailnetStatus;
      Type = "oneshot";
    };
  };

  systemd.timers.tailnet-status = {
    description = "Refresh the tailnet device status for Homepage";
    wantedBy = [ "timers.target" ];
    timerConfig.OnCalendar = "minutely";
  };

  systemd.services.homepage-dashboard = {
    after = [ "sops-nix.service" ];
    wants = [ "sops-nix.service" ];
    environment = {
      HOMEPAGE_PROXY_DISABLE_IPV6 = "true";
    };
    unitConfig = {
      RequiresMountsFor = [
        "/srv/pool"
        "/mnt/snapshot"
      ];
    };
  };
}
