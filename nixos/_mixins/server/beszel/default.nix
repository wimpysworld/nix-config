{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (config.noughty) host;
  inherit (config.noughty.network) tailNet;
  beszel = import ../../../../lib/beszel.nix;
  isHub = host.name == beszel.hub;
  isAgent = lib.elem host.name beszel.agents && beszel.key != null;
  # The hub syncs its systems from config.yml at every start, and removes
  # systems that are not in the file.
  systemsConfig = (pkgs.formats.yaml { }).generate "beszel-config.yml" {
    systems = map (name: {
      inherit name;
      host = "${name}.${tailNet}";
      port = beszel.agentPort;
    }) beszel.agents;
  };
  # The hub refuses to create a system without an owner, so it installs the
  # systems only once an account exists. The account comes from the sops
  # credentials on first start, so this guards a hub whose first start ran
  # without them.
  installSystemsConfig = pkgs.writeShellApplication {
    name = "beszel-install-systems";
    runtimeInputs = with pkgs; [
      coreutils
      sqlite
    ];
    text = ''
      db=beszel_data/data.db
      if [ -s "$db" ] && [ "$(sqlite3 "$db" 'SELECT COUNT(*) FROM users;')" -gt 0 ]; then
        install -D -m 0644 ${systemsConfig} beszel_data/config.yml
      else
        rm -f beszel_data/config.yml
        echo "No Beszel account yet, so the systems are not installed." >&2
      fi
    '';
  };
in
lib.mkMerge [
  # The firewall trusts the tailnet interface and keeps both ports closed on
  # public interfaces, so the hub and the agents listen on every address.
  (lib.mkIf isHub {
    services.beszel.hub = {
      enable = true;
      host = "0.0.0.0";
      inherit (beszel) port;
      environmentFile = config.sops.templates."beszel-hub.env".path;
    };

    # On its first start only, the hub creates the account and the
    # PocketBase superuser from these. Homepage signs in with the same login.
    sops = {
      secrets = {
        beszel-user-email = {
          sopsFile = ../../../../secrets/homepage.yaml;
          key = "HOMEPAGE_VAR_BESZEL_USERNAME";
          owner = "root";
          group = "root";
          mode = "0400";
        };
        beszel-user-password = {
          sopsFile = ../../../../secrets/homepage.yaml;
          key = "HOMEPAGE_VAR_BESZEL_PASSWORD";
          owner = "root";
          group = "root";
          mode = "0400";
        };
      };
      templates."beszel-hub.env" = {
        content = ''
          BESZEL_HUB_USER_EMAIL=${config.sops.placeholder.beszel-user-email}
          BESZEL_HUB_USER_PASSWORD=${config.sops.placeholder.beszel-user-password}
        '';
        owner = "root";
        group = "root";
        mode = "0400";
        restartUnits = [ "beszel-hub.service" ];
      };
    };
    systemd.services.beszel-hub.serviceConfig.ExecStartPre = [
      (lib.getExe installSystemsConfig)
    ];
  })

  (lib.mkIf isAgent {
    services.beszel.agent = {
      enable = true;
      environment = {
        KEY = beszel.key;
        LISTEN = toString beszel.agentPort;
      }
      // lib.optionalAttrs (lib.elem host.name beszel.virtualMachines) {
        SENSORS = "";
      };
    };
  })
]
