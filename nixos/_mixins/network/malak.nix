{
  lib,
  noughtyLib,
  ...
}:
lib.mkIf (noughtyLib.isHost [ "malak" ]) {
  networking = {
    defaultGateway = "116.202.241.193";
    defaultGateway6 = {
      address = "fe80::1";
      interface = "eth0";
    };
    firewall = {
      allowedTCPPorts = [
        80
        443
      ];
    };
    interfaces.eth0.ipv4.addresses = [
      {
        address = "116.202.241.253";
        prefixLength = 26;
      }
    ];
    interfaces.eth0.ipv6.addresses = [
      {
        address = "2a01:4f8:241:3f6d::1";
        prefixLength = 64;
      }
    ];
    useDHCP = lib.mkForce false;
    usePredictableInterfaceNames = false;
  };
}
