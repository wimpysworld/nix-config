{
  lib,
  noughtyLib,
  ...
}:
lib.mkIf (noughtyLib.isHost [ "vader" ]) {
  networking = {
    useDHCP = lib.mkForce false;
    useNetworkd = true;
    usePredictableInterfaceNames = false;
  };
  # Greybull assigns static addresses. These values replace the network
  # configuration that cloud-init wrote for the provider image. DNS uses the
  # shared resolved policy, not the provider's.
  systemd.network.networks."10-eth0" = {
    matchConfig.Name = "eth0";
    address = [
      "157.173.75.88/26"
      "2001:678:d64:555:45:0:69:9673/64"
    ];
    routes = [
      { Gateway = "157.173.75.65"; }
      { Gateway = "2001:678:d64:555::1"; }
    ];
  };
}
