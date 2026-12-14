{
  catppuccinPalette,
  config,
  inputs,
  lib,
  outputs,
  pkgs,
  stateVersion,
  ...
}:
let
  inherit (config.noughty) host;
  username = config.noughty.user.name;
in
{
  imports = [
    # Custom Home Manager modules go here
    #outputs.homeManagerModules.mymodule
    ../lib/noughty

    # Modules exported from other flakes:
    inputs.catppuccin.homeModules.catppuccin
    inputs.direnv-instant.homeModules.direnv-instant
    inputs.sops-nix.homeManagerModules.sops
    inputs.mac-app-util.homeManagerModules.default
    inputs.nix-index-database.homeModules.nix-index
    inputs.lan-mouse.homeManagerModules.default
    inputs.handy.homeManagerModules.default
    ./_mixins/activation-checks
    ./_mixins/agentic
    ./_mixins/development
    ./_mixins/filesync
    ./_mixins/scripts
    ./_mixins/desktop
    ./_mixins/hardware
    ./_mixins/services
    ./_mixins/terminal
    ./_mixins/users
  ];

  # Enable the Catppuccin theme
  catppuccin = {
    # Catppuccin 26.11 gates every port on the global switch. Keep each
    # port opt-in, as before, instead of enrolling them all.
    enable = true;
    autoEnable = false;
    inherit (catppuccinPalette) accent;
    inherit (catppuccinPalette) flavor;
    cursors.accent = catppuccinPalette.cursorAccent;
    # Use the Nixpkgs cursor build, which the greeter also uses and which
    # cache.nixos.org serves, instead of the uncached catppuccin/nix port.
    sources.cursors = pkgs.catppuccin-cursors;
    fish.enable = config.programs.fish.enable;
    zsh-syntax-highlighting.enable = config.programs.zsh.enable;
  };

  home = {
    inherit stateVersion;
    username = config.noughty.user.name;
    # Install LaunchAgents before sops-nix starts on the first activation.
    # The empty body preserves the upstream LaunchAgent setup script.
    activation.setupLaunchAgents = lib.mkIf host.is.darwin (
      lib.hm.dag.entryAfter [ "linkGeneration" ] (lib.mkDefault "")
    );
    activation.sops-nix = lib.mkIf host.is.darwin (
      lib.hm.dag.entryAfter [ "setupLaunchAgents" ] (
        if
          host.is.darwin
          && (config.launchd.agents.moltis.enable or false)
          && (config.launchd.agents.sops-nix.enable or false)
        then
          lib.mkForce ''
            if [[ ! -v DRY_RUN ]] && ! /bin/launchctl print "gui/$UID" >/dev/null 2>&1; then
              echo "SOPS: no GUI login domain. Log in and run Home Manager activation again." >&2
              exit 1
            fi
            run /bin/launchctl bootout "gui/$UID/org.nix-community.home.sops-nix" && true
            run /bin/launchctl bootstrap "gui/$UID" ${lib.escapeShellArg "${config.home.homeDirectory}/Library/LaunchAgents/org.nix-community.home.sops-nix.plist"}
          ''
        else
          lib.mkDefault ""
      )
    );
    # Force a user daemon reload and a sops-nix rerun after every switch.
    # sd-switch is enabled below, but it restarted a stale in-memory
    # sops-nix.service twice on ravi (the unit is a store symlink placed
    # outside systemd.user.services, so the generation diff can miss it),
    # which left sops templates rendering old content until a manual
    # daemon-reload. Assistant secret deployment requires this refresh to
    # succeed before it replaces the previously installed files.
    activation.refreshSopsNix = lib.mkMerge [
      (lib.mkIf host.is.linux (
        lib.hm.dag.entryBetween [ "reloadSystemd" ] [ "linkGeneration" "sops-nix" ] ''
          run ${pkgs.systemd}/bin/systemctl --user daemon-reload || ${
            if config.agentic.assistants.requiresSecrets then "exit 1" else "true"
          }
          run ${pkgs.systemd}/bin/systemctl --user restart sops-nix.service || ${
            if config.agentic.assistants.requiresSecrets then "exit 1" else "true"
          }
        ''
      ))
      (lib.mkIf (host.is.darwin && config.agentic.assistants.requiresSecrets) (
        lib.hm.dag.entryAfter [ "sops-nix" "linkGeneration" ] ''
          run ${pkgs.coreutils}/bin/env ${
            lib.escapeShellArgs (
              lib.mapAttrsToList (
                name: value: "${name}=${value}"
              ) config.launchd.agents.sops-nix.config.EnvironmentVariables
            )
          } ${config.launchd.agents.sops-nix.config.Program} || {
            echo "SOPS refresh failed. Dependent activation steps cannot continue." >&2
            exit 1
          }
        ''
      ))
    ];
    homeDirectory = if host.is.darwin then "/Users/${username}" else "/home/${username}";
    file = lib.mkIf (host.is.linux && !host.is.nixos && host.is.workstation) {
      ".config/fontconfig/fonts.conf".text = ''
        <?xml version="1.0"?>
        <!DOCTYPE fontconfig SYSTEM "fonts.dtd">
        <fontconfig>
          <match target="font">
            <edit name="antialias" mode="assign">
              <bool>true</bool>
            </edit>
            <edit name="hinting" mode="assign">
              <bool>true</bool>
            </edit>
            <edit name="hintstyle" mode="assign">
              <const>hintslight</const>
            </edit>
            <edit name="rgba" mode="assign">
              <const>rgb</const>
            </edit>
            <edit name="lcdfilter" mode="assign">
              <const>lcddefault</const>
            </edit>
          </match>
        </fontconfig>
      '';
    };
    packages =
      with pkgs;
      lib.optionals host.is.workstation [
        nerd-fonts.fira-code
        font-awesome
        noto-fonts-color-emoji
        noto-fonts-monochrome-emoji
        # Symbol and maths fallback; replaces Symbola with maintained fonts.
        (noto-fonts.override {
          variants = [
            "NotoSansSymbols"
            "NotoSansSymbols2"
            "NotoSansMath"
          ];
        })
        work-sans
        bebas-neue-2014-font
        bebas-neue-pro-font
        bebas-neue-rounded-font
        bebas-neue-semi-rounded-font
        bw-fusiona-font
        boycott-font
        commodore-64-pixelized-font
        corefonts
        digital-7-font
        dirty-ego-font
        fira-go
        fira-sans
        fixedsys-core-font
        fixedsys-excelsior-font
        impact-label-font
        lato
        liberation_ttf
        merriweather
        mocha-mattari-font
        nerd-fonts.space-mono
        nerd-fonts.symbols-only
        poppins-font
        source-serif
        spaceport-2006-font
        ubuntu-classic
        unscii
        zx-spectrum-7-font
      ]
      # NixOS installs Noto CJK through fonts.enableDefaultPackages. Other
      # Linux hosts need it for the monospace CJK fallback below.
      ++ lib.optionals (host.is.workstation && host.is.linux && !host.is.nixos) [
        noto-fonts-cjk-sans
      ];
    sessionVariables = {
      COLORTERM = "truecolor";
      EDITOR = "fresh";
      SUDO_EDITOR = "fresh";
      SYSTEMD_EDITOR = "fresh";
      VISUAL = "fresh";
    };
  };

  fonts = {
    fontconfig = {
      enable = host.is.workstation;
      defaultFonts = lib.mkIf host.is.workstation {
        serif = [
          "Merriweather"
          "Noto Color Emoji"
        ];
        sansSerif = [
          "Work Sans"
          "Noto Color Emoji"
        ];
        monospace = [
          "FiraCode Nerd Font Mono"
          "Font Awesome 7 Free"
          "Font Awesome 7 Brands"
          # CJK compatibility units such as ㎑ and ㏈, ahead of the symbol fonts.
          "Noto Sans Mono CJK JP"
          "Noto Sans Symbols 2"
          "Noto Sans Symbols"
          "Noto Sans Math"
          "Noto Emoji"
        ];
        emoji = [
          "Noto Color Emoji"
        ];
      };
      # Fontconfig 2.18 adds monospace to any family whose name contains
      # "mono", so apps that name FiraCode Nerd Font Mono fall back to the
      # monochrome Noto Emoji. A strong Noto Color Emoji fallback restores
      # colour emoji for them. Priority 51 applies it before the monospace
      # alias in 52-hm-default-fonts.conf, so generic monospace is unchanged.
      configFile.colour-emoji = lib.mkIf host.is.workstation {
        # Entries are off by default below home.stateVersion 26.11.
        enable = true;
        priority = 51;
        text = ''
          <?xml version="1.0"?>
          <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
          <fontconfig>
            <match target="pattern">
              <test name="family" compare="eq">
                <string>FiraCode Nerd Font Mono</string>
              </test>
              <edit name="family" mode="append" binding="strong">
                <string>Noto Color Emoji</string>
              </edit>
            </match>
          </fontconfig>
        '';
      };
    };
  };

  # Workaround home-manager bug with flakes
  # - https://github.com/nix-community/home-manager/issues/2033
  news.display = "silent";

  nixpkgs = {
    overlays = [
      # Overlays defined via overlays/default.nix and pkgs/default.nix
      outputs.overlays.localPackages
      outputs.overlays.modifiedPackages
      outputs.overlays.unstablePackages
    ];
    # Configure your nixpkgs instance
    config = {
      allowUnfree = true;
      permittedInsecurePackages = [
        "keybase-gui-6.6.3"
      ];
    };
  };

  programs = {
    bash = {
      initExtra = lib.mkIf config.programs.nh.enable ''
        # Set nh search to use the stable channel
        export NH_SEARCH_CHANNEL="$(noughty channel 2>/dev/null || echo nixos-unstable)"
      '';
    };
    fish = {
      enable = true;
      shellInit = lib.mkIf config.programs.nh.enable ''
        set fish_greeting ""
        # Set nh search to use the stable channel
        set -gx NH_SEARCH_CHANNEL (noughty channel 2>/dev/null; or echo nixos-unstable)
      '';
    };
    info.enable = !host.is.server;
    man.enable = !host.is.server;
    man.generateCaches = lib.mkIf host.is.darwin false;
    nh = {
      enable = true;
      flake = "${config.home.homeDirectory}/Zero/nix-config";
      clean = {
        dates = "weekly";
        enable = !host.is.nixos;
        extraArgs = "--keep 3 --keep-since 7d";
      };
    };
    nix-index.enable = !host.is.server;
    zsh = {
      initContent = lib.mkIf config.programs.nh.enable (
        lib.mkOrder 500 ''
          # Set nh search to use the stable channel
          export NH_SEARCH_CHANNEL="$(noughty channel 2>/dev/null || echo nixos-unstable)"
        ''
      );
    };
  };

  # https://dl.thalheim.io/
  sops = {
    package = lib.mkIf host.is.darwin (
      pkgs.callPackage ./sops-install-secrets-locked {
        upstream = (pkgs.callPackage inputs.sops-nix { }).sops-install-secrets;
        lockDir = "${config.xdg.stateHome}/sops-nix";
      }
    );
    age = {
      keyFile = "${config.xdg.configHome}/sops/age/keys.txt";
      generateKey = false;
    };
    defaultSopsFile = ../secrets/secrets.yaml;
    secrets = {
      flakehub_token = { };
    };
  };

  # Fix sops-nix launchd service PATH on Darwin
  launchd.agents.sops-nix = lib.mkIf host.is.darwin {
    enable = true;
    config = {
      EnvironmentVariables = {
        PATH = lib.mkForce "/usr/bin:/bin:/usr/sbin:/sbin";
      };
    };
  };

  systemd = lib.mkIf host.is.linux {
    user = {
      # Nicely reload system units when changing configs
      startServices = "sd-switch";
      systemctlPath = "${pkgs.systemd}/bin/systemctl";
      # Create age keys directory for SOPS
      tmpfiles = {
        rules = [
          "d ${config.xdg.configHome}/sops/age 0755 ${username} users - -"
        ];
      };
    };
  };

  targets.darwin.mac-app-util.enable = lib.mkDefault host.is.darwin;
  # On Linux distributions other than NixOS, add the Home profile and
  # distribution data directories to XDG_DATA_DIRS, so the session bus,
  # portals and other XDG lookups find what the profile installs.
  targets.genericLinux.enable = lib.mkDefault (host.is.linux && !host.is.nixos);

  xdg = {
    enable = host.is.linux;
    mime.enable = host.is.linux && host.is.workstation;
    desktopEntries = lib.mkIf (host.is.linux && host.is.workstation) {
      cups = {
        name = "Manage Printing";
        noDisplay = true;
      };
      fish = {
        name = "fish";
        noDisplay = true;
      };
    };
    userDirs = {
      enable = host.is.linux;
      createDirectories = lib.mkDefault true;
      # The default flips to false for stateVersion >= 26.05; pin true to keep
      # exporting XDG_*_DIR session variables as before.
      setSessionVariables = lib.mkDefault true;
      extraConfig = {
        SCREENSHOTS = "${config.xdg.userDirs.pictures}/Screenshots";
      };
    };
  };
}
