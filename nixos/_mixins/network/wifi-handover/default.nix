{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (config.noughty) host;
  name = builtins.baseNameOf (builtins.toString ./.);
  shellApplication = pkgs.writeShellApplication {
    inherit name;
    runtimeInputs = with pkgs; [
      networkmanager
      util-linux
    ];
    text = builtins.readFile ./${name}.sh;
  };
in
# A laptop on a dock or a USB-C adapter otherwise holds a second address on the
# same LAN over Wi-Fi. Wi-Fi disconnects while any Ethernet device is connected.
lib.mkIf (host.is.laptop && host.network.wifi && config.networking.networkmanager.enable) {
  networking.networkmanager.dispatcherScripts = [
    {
      source = lib.getExe shellApplication;
      type = "basic";
    }
  ];
}
