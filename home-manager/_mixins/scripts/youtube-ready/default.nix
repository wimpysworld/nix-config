{
  lib,
  noughtyLib,
  pkgs,
  ...
}:
let
  name = builtins.baseNameOf (builtins.toString ./.);
  shellApplication = pkgs.writeShellApplication {
    inherit name;
    runtimeInputs = with pkgs; [
      bc
      coreutils
      ffmpeg-full
      gawk
      gnugrep
    ];
    text = builtins.readFile ./${name}.sh;
  };
in
# Only the Strix Halo workstations encode video, so skip the ffmpeg-full closure elsewhere.
lib.mkIf (noughtyLib.hostHasTag "strix-halo") {
  home.packages = with pkgs; [ shellApplication ];
}
