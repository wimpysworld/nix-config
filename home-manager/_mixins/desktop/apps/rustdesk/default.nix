{
  config,
  lib,
  noughtyLib,
  pkgs,
  ...
}:
# Work machines carry no remote-access tools.
lib.mkIf
  (config.noughty.host.is.linux && config.noughty.host.is.workstation && !noughtyLib.hostHasTag "cg")
  {
    home.packages = [ pkgs.rustdesk-flutter ];
  }
