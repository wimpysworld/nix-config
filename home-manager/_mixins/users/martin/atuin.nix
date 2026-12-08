{
  config,
  lib,
  noughtyLib,
  ...
}:
let
  inherit (config.noughty) host;
  # Work machines keep their shell history local and never sync it.
  syncHistory = !(noughtyLib.hostHasTag "cg");
in
lib.mkIf (noughtyLib.isUser [ "martin" ] && host.is.workstation) {
  # Creates an infinite recursion if you do `catppuccin.atuin.enable = config.programs.atuin;`
  catppuccin.atuin.enable = true;

  programs = {
    # Atuin owns Ctrl-R in fish, so fzf must not bind it as well.
    fzf.historyWidget.fish.command = "";
    atuin = {
      enable = true;
      enableBashIntegration = config.programs.bash.enable;
      enableFishIntegration = config.programs.fish.enable;
      enableZshIntegration = config.programs.zsh.enable;
      flags = [ "--disable-up-arrow" ];
      settings = {
        auto_sync = syncHistory;
        update_check = false;
        dotfiles.enabled = false;
      }
      // lib.optionalAttrs syncHistory {
        key_path = config.sops.secrets.atuin_key.path;
        sync_frequency = "5m";
        sync.records = true;
      };
    };
  };

  sops = lib.mkIf syncHistory {
    secrets = {
      atuin_key.path = "${config.xdg.dataHome}/atuin/key";
    };
  };
}
