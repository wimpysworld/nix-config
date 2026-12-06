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
in
lib.mkMerge [
  # The firewall trusts the tailnet interface and keeps both ports closed on
  # public interfaces, so the hub and the agents listen on every address.
  (lib.mkIf isHub {
    services.beszel.hub = {
      enable = true;
      host = "0.0.0.0";
      inherit (beszel) port;
    };
    systemd.services.beszel-hub.serviceConfig.ExecStartPre = [
      "${pkgs.coreutils}/bin/install -D -m 0644 ${systemsConfig} beszel_data/config.yml"
    ];
  })

  (lib.mkIf isAgent {
    services.beszel.agent = {
      enable = true;
      environment = {
        KEY = beszel.key;
        LISTEN = toString beszel.agentPort;
      };
    };
  })
]
