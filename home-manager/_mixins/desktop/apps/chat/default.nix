{
  config,
  inputs,
  lib,
  noughtyLib,
  pkgs,
  ...
}:
let
  inherit (config.noughty) host;

  # Catppuccin Halloy themes from the catppuccin flake
  # Personal messaging clients, and Halloy's connection to the personal IRC
  # bouncer, stay off work machines.
  isWorkHost = noughtyLib.hostHasTag "cg";
  useHalloy = noughtyLib.isUser [ "martin" ] && config.noughty.host.is.linux && !isWorkHost;
  catppuccinHalloy = inputs.catppuccin.packages.${pkgs.stdenv.hostPlatform.system}.halloy;

  # Halloy configuration as TOML with secret placeholders
  halloyConfig = ''
    theme = "catppuccin-mocha"

    [servers.Soju]
    nickname = "Wimpy"
    alt_nicks = ["flexiondotorg", "Wimpress"]
    username = "${config.noughty.user.name}"
    server = "revan.${config.noughty.network.tailNet}"
    port = 443
    use_tls = true
    use_websocket = true
    websocket_path = "/socket"

    [servers.Soju.sasl.plain]
    username = "${config.noughty.user.name}"
    password = "${config.sops.placeholder.SOJU_PASSWORD}"

    [font]
    family = "FiraCode Nerd Font Mono"
    size = 18

    [buffer.text_input]
    visibility = "focused"

    [buffer.nickname]
    color = "unique"

    [buffer.nickname.brackets]
    left = ""
    right = ""

    [buffer.timestamp]
    format = "%R"

    [buffer.timestamp.brackets]
    left = "["
    right = "]"

    [buffer.server_messages.join]
    enabled = true
    smart = 3600
    username_format = "short"

    [buffer.server_messages.part]
    enabled = false
    smart = 3600
    username_format = "short"

    [buffer.server_messages.quit]
    enabled = true
    smart = 3600
    username_format = "short"

    [buffer.channel.nicklist]
    position = "right"

    [buffer.channel.topic]
    enabled = true

    [actions.sidebar]
    buffer = "replace-pane"

    [notifications.highlight]
    show_toast = true
  '';
in
lib.mkIf host.is.workstation {
  home = {
    packages =
      with pkgs;
      lib.optionals (!isWorkHost) [ telegram-desktop ]
      ++ lib.optionals host.is.linux [ zoom-us ]
      ++ lib.optionals (noughtyLib.isUser [ "martin" ] && !isWorkHost) [
        (discord.override { withOpenASAR = true; })
      ]
      ++ lib.optionals (noughtyLib.isUser [ "martin" ] && host.is.linux && !isWorkHost) [ fractal ]
      ++ lib.optionals useHalloy [ halloy ]
      ++ lib.optionals (noughtyLib.isUser [ "martin" ] && host.is.nixos && !isWorkHost) [ fluffychat ];
  };

  sops = lib.mkIf useHalloy {
    secrets = {
      SOJU_PASSWORD.sopsFile = ../../../../../secrets/halloy.yaml;
    };
    templates."halloy-config.toml" = {
      content = halloyConfig;
      path = "${config.xdg.configHome}/halloy/config.toml";
    };
  };

  # Install Catppuccin Mocha theme for Halloy
  xdg.configFile."halloy/themes/catppuccin-mocha.toml" = lib.mkIf useHalloy {
    source = catppuccinHalloy + "/catppuccin-mocha.toml";
  };
}
