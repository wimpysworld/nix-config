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
lib.mkIf (host.is.workstation && noughtyLib.hostHasTag "studio") {

  home.packages = with pkgs; [
    obs-cli
    obs-cmd
  ];

  programs.obs-studio = {
    enable = true;
    plugins =
      with pkgs.obs-studio-plugins;
      [
        advanced-scene-switcher
        obs-3d-effect
        # obs-advanced-masks # fails to build with GCC 16 (-Wdiscarded-qualifiers) on nixos-26.11.
        obs-aitum-multistream
        obs-command-source
        obs-composite-blur
        # obs-dvd-screensaver # fails to build: obs_properties_add_button is deprecated on nixos-26.11.
        obs-gradient-source
        obs-gstreamer
        obs-markdown
        obs-move-transition
        obs-pipewire-audio-capture
        obs-rgb-levels
        obs-scale-to-sound
        obs-scene-as-transition
        obs-shaderfilter
        obs-source-clone
        obs-source-record
        obs-source-switcher
        # obs-stroke-glow-shadow # fails to build with GCC 16 (-Wdiscarded-qualifiers) on nixos-26.11.
        obs-teleport
        obs-transition-table
        obs-text-pthread
        obs-vaapi
        obs-vintage-filter
        obs-websocket
        pixel-art
        waveform
      ]
      ++ [
        pkgs.obs-urlsource
        pkgs.obs-vertical-canvas
        pkgs.obs-webkitgtk
      ];
  };

}
