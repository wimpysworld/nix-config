{
  lib,
  noughtyLib,
  ...
}:
lib.mkIf (noughtyLib.isHost [ "atrius" ]) {
  networking = {
    useDHCP = lib.mkForce false;
    useNetworkd = true;
    usePredictableInterfaceNames = false;
  };
  # Fyra Stack assigns a /32 IPv4 address behind an on-link gateway. These
  # values replace the network configuration that cloud-init wrote for the
  # provider image. DNS uses the shared resolved policy, not the provider's.
  systemd.network.networks."10-eth0" = {
    matchConfig.Name = "eth0";
    address = [
      "144.225.80.73/32"
      "2602:f41f:10:1040:171f:ad3:8b65:29a9/128"
      "2602:f41f:10:2c19::1/64"
    ];
    routes = [
      {
        Gateway = "144.225.80.254";
        GatewayOnLink = true;
      }
      { Gateway = "fe80::1040:ffff"; }
    ];
  };
}
