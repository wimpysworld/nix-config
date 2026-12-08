{
  config,
  lib,
  noughtyLib,
  pkgs,
  ...
}:
let
  inherit (config.noughty) host;
in
lib.mkIf
  (
    host.is.workstation
    && noughtyLib.userHasTag "developer"
    && noughtyLib.isUser [ "martin" ]
    && !(noughtyLib.hostHasTag "cg")
  )
  {
    # The greybull CLI for Greybull compute, DNS, and domains. The wrapper reads
    # the scoped API key from sops, so neither shell nor agent exports it.
    home.packages = [
      (pkgs.callPackage ./wrapper {
        apiKeyPath = config.sops.secrets.GREYBULL_API_KEY.path;
      })
    ];

    sops.secrets.GREYBULL_API_KEY = {
      sopsFile = ../../../../secrets/greybull.yaml;
      mode = "0400";
    };
  }
