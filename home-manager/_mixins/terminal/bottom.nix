{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (config.noughty) host;
  shellAliases = {
    htop = "${pkgs.bottom}/bin/btm --basic --tree --dot_marker";
    top = "${pkgs.bottom}/bin/btm --basic --tree --dot_marker";
  };
in
{
  catppuccin.bottom.enable = config.programs.bottom.enable;

  programs = {
    bottom = {
      enable = true;
      settings = {
        disk.name_filter = {
          is_list_ignored = true;
          list = [ "/dev/loop" ];
          regex = true;
          case_sensitive = false;
          whole_word = false;
        };
        flags = {
          dot_marker = false;
          table_gap = "none";
        };
        processes = {
          default_memory_value = true;
          default_tree = true;
        };
      };
    };
    bash.shellAliases = lib.mkIf config.programs.bottom.enable shellAliases;
    fish.shellAliases = lib.mkIf config.programs.bottom.enable shellAliases;
    zsh.shellAliases = lib.mkIf config.programs.bottom.enable shellAliases;
  };

  xdg = lib.mkIf (host.is.linux && host.is.workstation) {
    desktopEntries = {
      bottom = {
        name = "bottom";
        noDisplay = true;
      };
    };
  };
}
