{
  config,
  lib,
  noughtyLib,
  ...
}:
let
  inherit (config.noughty) host;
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
        auto_sync = true;
        key_path = config.sops.secrets.atuin_key.path;
        sync_frequency = "5m";
        update_check = false;
        sync.records = true;
        dotfiles.enabled = false;
      };
    };
  };

  sops = {
    secrets = {
      atuin_key.path = "${config.xdg.dataHome}/atuin/key";
    };
  };
}
