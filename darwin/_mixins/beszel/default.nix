{
  config,
  lib,
  pkgs,
  ...
}:
let
  beszel = import ../../../lib/beszel.nix;
  isAgent = lib.elem config.noughty.host.name beszel.agents && beszel.key != null;
in
# nix-darwin has no Beszel module, so launchd runs the agent directly. The
# hub connects to it over the tailnet with SSH, and the agent accepts only
# the hub's key and runs no commands. It runs as root so it can read
# system-wide statistics.
lib.mkIf isAgent {
  launchd.daemons.beszel-agent.serviceConfig = {
    ProgramArguments = [ "${pkgs.beszel}/bin/beszel-agent" ];
    EnvironmentVariables = {
      KEY = beszel.key;
      LISTEN = toString beszel.agentPort;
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
