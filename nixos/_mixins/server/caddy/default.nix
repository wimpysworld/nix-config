{
  config,
  lib,
  noughtyLib,
  pkgs,
  ...
}:
let
  inherit (config.noughty) host;
  username = config.noughty.user.name;
  basePath = "/syncthing";
  hasReframe = noughtyLib.hostHasTag "reframe";
  # Home Manager runs Moltis on hosts with this tag, bound to loopback.
  hasMoltis = noughtyLib.hostHasTag "moltis";
  # llama-swap offers its web UI over HTTPS on the tailnet name.
  isInference = noughtyLib.hostHasTag "inference";
  # Home Manager runs Syncthing only on hosts listed here, so Caddy proxies its
  # web UI only on those hosts.
  syncDefs = import ../../../../home-manager/_mixins/filesync/syncthing-devices.nix;
  isSyncthingHost = builtins.hasAttr host.name syncDefs.devices;
  syncthingConfig = ''
    redir ${basePath} ${basePath}/
    handle_path ${basePath}/* {
      reverse_proxy localhost:8384 {
        header_up Host localhost
      }
    }
  '';
  reframeConfig = ''
    # Redirect bare /novnc and /novnc/ to the noVNC client.
    # path=/websockify is relative to vnc.html's directory, so noVNC
    # will connect to wss://<host>/novnc/websockify.
    # autoconnect=true skips the connect dialog and connects immediately.
    redir /novnc /novnc/vnc.html?path=websockify&autoconnect=true 301
    redir /novnc/ /novnc/vnc.html?path=websockify&autoconnect=true 301

    # noVNC: WebSocket reverse proxy must be matched BEFORE
    # handle_path strips the prefix, otherwise Caddy's directive
    # ordering may route to file_server instead.
    handle /novnc/websockify {
      reverse_proxy 127.0.0.1:5900
    }

    # noVNC static assets (vnc.html, JS, CSS) served from the Nix store.
    handle_path /novnc/* {
      root * ${pkgs.novnc}/share/webapps/novnc
      file_server
    }
  '';
  # Enable Caddy for tailnet routes (Syncthing, ReFrame, Moltis, or llama-swap)
  # or for a public web service.
  useCaddy =
    (config.services.tailscale.enable && (isSyncthingHost || hasReframe || hasMoltis || isInference))
    || noughtyLib.hostHasAnyTag [
      "gotosocial"
      "matrix"
      "roamgate"
      "syncthing-discovery"
    ];
in
lib.mkIf useCaddy {
  environment = {
    shellAliases.caddy-log = "journalctl _SYSTEMD_UNIT=caddy.service";
  };
  services.caddy = {
    enable = true;
    email = "${username}@wimpysworld.com";
    globalConfig = ''
      servers {
        trusted_proxies cloudflare {
          interval 12h
          timeout 15s
        }
        trusted_proxies_strict
      }
    '';
    package = pkgs.caddy.withPlugins {
      plugins = [
        "github.com/WeidiDeng/caddy-cloudflare-ip@v0.0.0-20231130002422-f53b62aa13cb"
      ];
      hash = "sha256-Rc8nr4AJ2RuKOpEaLZLhroCgJh/bpt8F4QXHL/RTP54=";
    };
    virtualHosts."${host.name}.${config.noughty.network.tailNet}" = lib.mkMerge [
      # Caddy picks the Tailscale certificate manager by itself only when no
      # automation policy covers the name. A public site on the same host
      # makes the Caddyfile adapter write a policy for this name too, and that
      # policy falls back to Let's Encrypt, which cannot reach the tailnet.
      (lib.mkIf config.services.tailscale.enable {
        extraConfig = lib.mkBefore ''
          tls {
            get_certificate tailscale
          }
        '';
      })
      # Reverse proxy syncthing; which is configured/enabled via Home Manager.
      (lib.mkIf config.services.tailscale.enable {
        extraConfig = lib.mkIf (!hasReframe && isSyncthingHost) syncthingConfig;
        logFormat = lib.mkDefault ''
          output file /var/log/caddy/tailscale.log
        '';
      })
      # Tailnet-only routes for ReFrame noVNC.
      (lib.mkIf (config.services.tailscale.enable && hasReframe) {
        extraConfig = ''
          route {
            @notTailscale {
              not remote_ip 100.64.0.0/10 fd7a:115c:a1e0::/48
            }
            respond @notTailscale 403

            ${reframeConfig}
            ${lib.optionalString isSyncthingHost syncthingConfig}
          }
        '';
      })
    ];
    # Moltis runs without a password, so only the tailnet reaches it.
    # `lib/moltis-proxy.nix` makes each request look local to Moltis.
    virtualHosts."${host.name}.${config.noughty.network.tailNet}:13443" =
      lib.mkIf (config.services.tailscale.enable && hasMoltis)
        {
          extraConfig = ''
            tls {
              get_certificate tailscale
            }
            route {
              @notTailscale {
                not remote_ip 100.64.0.0/10 fd7a:115c:a1e0::/48
              }
              respond @notTailscale 403

              ${import ../../../../lib/moltis-proxy.nix {
                ownOrigin = "https://${host.name}.${config.noughty.network.tailNet}:13443";
              }}
            }
          '';
          logFormat = ''
            output file /var/log/caddy/tailscale.log
          '';
        };
  };
}
