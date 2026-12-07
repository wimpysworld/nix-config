{
  config,
  lib,
  pkgs,
  ...
}:
let
  beszel = import ../../../lib/beszel.nix;
  isAgent = lib.elem config.noughty.host.name beszel.agents && beszel.key != null;
  tailnetHost = "${config.noughty.host.name}.${config.noughty.network.tailNet}";
in
# nix-darwin has no Beszel module, so launchd runs the agent directly. The
# hub connects to it over the tailnet with SSH, and the agent accepts only
# the hub's key and runs no commands. It runs as root so it can read
# system-wide statistics.
#
# The agent listens only on the tailnet address, so the LAN cannot reach it.
# The agent ignores a failed listen and never retries, so the wrapper waits
# until the Tailscale app is up and the tailnet name resolves.
lib.mkIf isAgent {
  launchd.daemons.beszel-agent.serviceConfig = {
    ProgramArguments = [
      "/bin/sh"
      "-c"
      ''
        until /sbin/ping -c 1 -t 1 -q ${tailnetHost} >/dev/null 2>&1; do sleep 5; done
        exec ${pkgs.beszel}/bin/beszel-agent
      ''
    ];
    EnvironmentVariables = {
      KEY = beszel.key;
      LISTEN = "${tailnetHost}:${toString beszel.agentPort}";
      # macmon reads Apple Silicon GPU use without sudo.
      GPU_COLLECTOR = "macmon";
      PATH = "${pkgs.macmon}/bin:/usr/bin:/bin:/usr/sbin:/sbin";
    };
    KeepAlive = true;
    RunAtLoad = true;
    StandardErrorPath = "/var/log/beszel-agent.log";
    StandardOutPath = "/var/log/beszel-agent.log";
  };
}
