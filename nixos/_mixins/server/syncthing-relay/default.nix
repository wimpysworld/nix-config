{
  config,
  lib,
  noughtyLib,
  pkgs,
  ...
}:
let
  network = import ../../../../lib/syncthing-network.nix;
in
lib.mkIf (noughtyLib.hostHasTag "syncthing-relay") {
  services.syncthing.relay = {
    enable = true;
    pools = [ ];
    port = 22067;
    statusListenAddress = "127.0.0.1";
    providedBy = "Wimpy's World";
  };

  networking.firewall.allowedTCPPorts = [ config.services.syncthing.relay.port ];

  # Homepage reads the relay status over the tailnet. The public interface
  # also accepts this hostname, so Caddy refuses callers outside the tailnet.
  services.caddy.virtualHosts."${config.noughty.host.name}.${config.noughty.network.tailNet}".extraConfig =
    lib.mkIf config.services.tailscale.enable ''
      handle /relay-status {
        @notTailscale not remote_ip 100.64.0.0/10 fd7a:115c:a1e0::/48
        respond @notTailscale 403
        rewrite * /status
        reverse_proxy 127.0.0.1:${toString config.services.syncthing.relay.statusPort}
      }
    '';

  sops.secrets = lib.genAttrs [ "relay_cert" "relay_key" ] (_: {
    sopsFile = ../../../../secrets/syncthing-relay.yaml;
    mode = "0400";
  });

  systemd.services.syncthing-relay = {
    restartTriggers = [ ../../../../secrets/syncthing-relay.yaml ];
    serviceConfig = {
      UMask = "0077";
      StateDirectoryMode = "0700";
      LoadCredential = [
        "cert.pem:${config.sops.secrets.relay_cert.path}"
        "key.pem:${config.sops.secrets.relay_key.path}"
      ];
    };
    preStart = ''
      if [ -e "$STATE_DIRECTORY/cert.pem" ] || [ -e "$STATE_DIRECTORY/key.pem" ]; then
        test -s "$STATE_DIRECTORY/cert.pem"
        test -s "$STATE_DIRECTORY/key.pem"
      else
        install -m 0600 "$CREDENTIALS_DIRECTORY/key.pem" "$STATE_DIRECTORY/key.pem"
        install -m 0600 "$CREDENTIALS_DIRECTORY/cert.pem" "$STATE_DIRECTORY/cert.pem"
      fi
      # Syncthing resolves the home directory as it loads, before it reads
      # --home, and panics when the service environment has no HOME.
      relay_id="$(HOME="$STATE_DIRECTORY" ${lib.getExe pkgs.syncthing} device-id --home "$STATE_DIRECTORY")"
      if [ "$relay_id" != "${network.relayId}" ]; then
        echo "The existing relay identity does not match the configured client pin." >&2
        exit 1
      fi
    '';
  };
}
