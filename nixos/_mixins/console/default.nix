{
  catppuccinPalette,
  config,
  lib,
  noughtyLib,
  pkgs,
  ...
}:
let
  inherit (config.noughty) host;
  useKmscon = host.is.workstation || noughtyLib.hostHasTag "kmscon";
  # Helper function to convert RGB array to comma-separated string for kmscon
  rgbToKmscon =
    colorName:
    let
      rgb = catppuccinPalette.getRGB colorName;
    in
    "${toString rgb.r},${toString rgb.g},${toString rgb.b}";
  # VTs to pre-activate at boot. Without this, logind only spawns kmscon
  # reactively when a user switches VTs, which leaves the initial TTY blank
  # on enabled hosts until you switch away and back.
  # greetd owns its VT, so kmscon must not run there. A kmscon login prompt
  # on that VT reads the keyboard behind the desktop session and draws text
  # when the greeter hands over to the session.
  greeterTty = "tty${toString config.services.greetd.settings.terminal.vt}";
  ttyList = lib.filter (tty: !(config.services.greetd.enable && tty == greeterTty)) [
    "tty1"
    "tty2"
    "tty3"
    "tty4"
    "tty5"
    "tty6"
    "tty7"
    "tty8"
  ];
  # kmscon sizes its font in device pixels and has no scale option, so
  # follow the Wayland scale of the primary display from the registry.
  kmsconFontSize = builtins.floor (20 * host.display.primaryScale + 0.5);
  kmsconExtraConfig = ''
    font-size=${toString kmsconFontSize}
    no-drm
    no-switchvt
    grab-scroll-up=
    grab-scroll-down=
    palette=custom
    palette-black=${rgbToKmscon "surface1"}
    palette-red=${rgbToKmscon "red"}
    palette-green=${rgbToKmscon "green"}
    palette-yellow=${rgbToKmscon "yellow"}
    palette-blue=${rgbToKmscon "blue"}
    palette-magenta=${rgbToKmscon "pink"}
    palette-cyan=${rgbToKmscon "teal"}
    palette-light-grey=${rgbToKmscon "subtext0"}
    palette-dark-grey=${rgbToKmscon "surface2"}
    palette-light-red=${rgbToKmscon "red"}
    palette-light-green=${rgbToKmscon "green"}
    palette-light-yellow=${rgbToKmscon "yellow"}
    palette-light-blue=${rgbToKmscon "blue"}
    palette-light-magenta=${rgbToKmscon "pink"}
    palette-light-cyan=${rgbToKmscon "teal"}
    palette-white=${rgbToKmscon "text"}
    palette-foreground=${rgbToKmscon "subtext1"}
    palette-background=${rgbToKmscon "base"}
    sb-size=16384
  '';
  useGeoclue = !host.is.server && !host.is.iso;
in
{
  catppuccin.tty.enable = true;

  console = {
    font = "${pkgs.tamzen}/share/consolefonts/TamzenForPowerline10x20.psf";
    keyMap = host.keyboard.consoleKeymap;
    packages = with pkgs; [ tamzen ];
  };

  fonts = {
    fontDir.enable = host.is.workstation;
    packages =
      with pkgs;
      lib.optionals host.is.workstation [
        fira-code
        nerd-fonts.fira-code
        work-sans
      ];
    fontconfig = lib.mkMerge [
      { enable = lib.mkDefault (host.is.workstation || useKmscon); }
      (lib.mkIf host.is.workstation {
        antialias = true;
        hinting = {
          autohint = false;
          enable = true;
          style = "slight";
        };
        subpixel = {
          rgba = "rgb";
          lcdfilter = "light";
        };
      })
    ];
  };

  i18n = {
    defaultLocale = host.keyboard.locale;
    extraLocaleSettings = {
      LC_ADDRESS = host.keyboard.locale;
      LC_IDENTIFICATION = host.keyboard.locale;
      LC_MEASUREMENT = host.keyboard.locale;
      LC_MONETARY = host.keyboard.locale;
      LC_NAME = host.keyboard.locale;
      LC_NUMERIC = host.keyboard.locale;
      LC_PAPER = host.keyboard.locale;
      LC_TELEPHONE = host.keyboard.locale;
      LC_TIME = host.keyboard.locale;
    };
  };

  location = lib.mkIf useGeoclue {
    provider = "geoclue2";
  };

  services = {
    automatic-timezoned.enable = useGeoclue;
    geoclue2 = {
      enable = useGeoclue;
      geoProviderUrl = "https://api.beacondb.net/v1/geolocate";
      submitData = false;
    };
    localtimed.enable = false;
    # TODO: Does compiling without fbterm help by odd sized displays?
    # - https://github.com/Aetf/kmscon/issues/18#issuecomment-612003371

    # kmscon delegates autologin to the agetty module in 26.05.
    getty.autologinUser = if host.is.iso then "nixos" else null;

    kmscon = lib.mkIf useKmscon {
      enable = true;
      hwRender = false;
      fonts = [
        {
          name = "FiraCode Nerd Font Mono";
          package = pkgs.nerd-fonts.fira-mono;
        }
      ];
      extraConfig = kmsconExtraConfig;
      useXkbConfig = true;
    };
    xserver.xkb.layout = host.keyboard.layout;
  };

  # Override the upstream kmsconvt@ template to add boot ordering and a getty
  # fallback. This drop-in applies to all instances (including those spawned
  # reactively by logind via the autovt@ alias).
  # Reference: https://github.com/noughtylinux/config/blob/main/system-manager/kmscon.nix
  #
  # Pre-activate kmscon on all VTs at boot. NixOS's wantedBy creates raw
  # symlinks without consulting DefaultInstance, so wantedBy on a bare template
  # (kmsconvt@) produces getty.target.wants/kmsconvt@.service which systemd
  # ignores. Explicit instances ensure the correct symlinks are created:
  # getty.target.wants/kmsconvt@ttyN.service -> ../kmsconvt@.service
  # This prevents the blank-screen problem on hosts where the
  # reactive autovt@ mechanism does not fire until a VT switch occurs.
  systemd.services = lib.mkIf useKmscon (
    {
      "kmsconvt@" = {
        after = [
          "systemd-user-sessions.service"
          "plymouth-quit-wait.service"
          "getty-pre.target"
          "dbus.service"
          "systemd-localed.service"
        ];
        before = [ "getty.target" ];
        conflicts = [ "getty@%i.service" ];
        onFailure = [ "getty@%i.service" ];
        unitConfig = {
          IgnoreOnIsolate = true;
          ConditionPathExists = "/dev/tty0";
        };
        serviceConfig = {
          Type = "idle";
        };
      };
    }
    // builtins.listToAttrs (
      map (tty: {
        name = "kmsconvt@${tty}";
        value = {
          wantedBy = [ "getty.target" ];
          # The template sets this, but each instance unit needs its own value.
          # A restart during a switch ends any login on that console.
          restartIfChanged = false;
        };
      }) ttyList
    )
  );

  # Prevent "Failed to open /etc/geoclue/conf.d/:" errors
  systemd.tmpfiles.rules = [
    "d /etc/geoclue/conf.d 0755 root root"
  ];

  time = {
    timeZone = lib.mkIf host.is.server "UTC";
  };
}
