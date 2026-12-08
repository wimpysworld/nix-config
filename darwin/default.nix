{
  config,
  inputs,
  lib,
  pkgs,
  stateVersion,
  ...
}:
let
  inherit (config.noughty) host;
  username = config.noughty.user.name;
  # Derive Apple locale strings from the keyboard locale.
  # "en_GB.UTF-8" -> "en_GB" (strip encoding suffix)
  # "en_GB" -> "en-GB" (Apple language tag uses hyphens)
  appleLocale = lib.head (lib.splitString "." host.keyboard.locale);
  appleLanguage = builtins.replaceStrings [ "_" ] [ "-" ] appleLocale;
in
{
  imports = [
    # Common configuration shared with nixos
    ../common
    ../lib/noughty
    inputs.determinate.darwinModules.default
    inputs.mac-app-util.darwinModules.default
    inputs.nix-homebrew.darwinModules.nix-homebrew
    ./_mixins/beszel
    ./_mixins/desktop
    ./_mixins/features
    ./_mixins/rosetta
    ./_mixins/rustdesk
  ];

  environment = {
    shells = [ pkgs.fish ];
    # Darwin-specific packages; common packages are in ../common
    systemPackages = with pkgs; [
      mas
      plistwatch
    ];

    variables = {
      SHELL = "${pkgs.fish}/bin/fish";
    };
  };

  homebrew = {
    enable = true;
    onActivation = {
      autoUpdate = false;
      upgrade = true;
      cleanup = "zap";
    };
  };

  nix-homebrew = {
    enable = true;
    enableRosetta = if (pkgs.stdenv.hostPlatform.system == "aarch64-darwin") then true else false;
    autoMigrate = true;
    user = "${username}";
    mutableTaps = true;
  };

  # Determinate Nix darwin module configuration
  determinateNix = {
    enable = true;
    # Enable native Linux builder (aarch64-linux, x86_64-linux) via macOS
    # Virtualization framework. Access is gated - request via FlakeHub.
    # Note: external-builders is managed by determinateNixd; setting it in
    # customSettings is blocked by the module (disallowedOptions).
    determinateNixd.builder.state = "enabled";
    customSettings = {
      experimental-features = [
        "nix-command"
        "flakes"
      ];
      # Disable global registry
      flake-registry = "";
      # Use Numtide's cache for llm-agents.nix packages such as Codex.
      extra-substituters = [
        "https://cache.numtide.com"
        "https://nix.wimpys.world"
      ];
      extra-trusted-public-keys = [
        "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
        "nix.wimpys.world-1:fphFHD2f+iEG5G81lFRgU84MB6N9ScHGFvB6D64tLmo="
      ];
      # Allow wheel users to set client-side Nix options (e.g. netrc-file
      # for FlakeHub Cache authentication via fh apply).
      trusted-users = [
        "root"
        "@admin"
      ];
      warn-dirty = false;
    };
  };

  # Prevent audio stutter and UI jank during builds.
  # The daemon's scheduling policy propagates to all build processes.
  nix.daemonProcessType = "Background";
  nix.daemonIOLowPriority = true;

  programs = {
    gnupg.agent = {
      enable = true;
      enableSSHSupport = true;
    };
  };

  users.users.${username}.openssh.authorizedKeys.keys = [
    "ssh-rsa AAAAB3NzaC1yc2EAAAABIwAAAQEAywaYwPN4LVbPqkc+kUc7ZVazPBDy4LCAud5iGJdr7g9CwLYoudNjXt/98Oam5lK7ai6QPItK6ECj5+33x/iFpWb3Urr9SqMc/tH5dU1b9N/9yWRhE2WnfcvuI0ms6AXma8QGp1pj/DoLryPVQgXvQlglHaDIL1qdRWFqXUO2u30X5tWtDdOoR02UyAtYBttou4K0rG7LF9rRaoLYP9iCBLxkMJbCIznPD/pIYa6Fl8V8/OVsxYiFy7l5U0RZ7gkzJv8iNz+GG8vw2NX4oIJfAR4oIk3INUvYrKvI2NSMSw5sry+z818fD1hK+soYLQ4VZ4hHRHcf4WV4EeVa5ARxdw== Martin Wimpress"
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBJeUfdVu6cy38crpBhsQVmoMizDfnZGetS0t8UNhUrB"
  ];

  # Enable TouchID for sudo authentication
  security.pam.services.sudo_local.touchIdAuth = true;

  system = {
    # Change only the shell of the existing, unmanaged admin account.
    activationScripts.postActivation.text = lib.mkAfter ''
      userRecord=${lib.escapeShellArg "/Users/${username}"}
      currentShell=$(/usr/bin/dscl . -read "$userRecord" UserShell)
      currentShell="''${currentShell#UserShell: }"
      if [ "$currentShell" != "/run/current-system/sw/bin/fish" ]; then
        /usr/bin/dscl . -change "$userRecord" UserShell "$currentShell" /run/current-system/sw/bin/fish
      fi
    '';
    primaryUser = "${username}";
    inherit stateVersion;
    defaults = {
      CustomUserPreferences = {
        "com.apple.AdLib" = {
          allowApplePersonalizedAdvertising = false;
        };
        "com.apple.controlcenter" = {
          BatteryShowPercentage = true;
        };
        "com.apple.desktopservices" = {
          # Avoid creating .DS_Store files on network or USB volumes
          DSDontWriteNetworkStores = true;
          DSDontWriteUSBStores = true;
        };
        "com.apple.finder" = {
          _FXSortFoldersFirst = true;
          FXDefaultSearchScope = "SCcf"; # Search current folder by default
          ShowExternalHardDrivesOnDesktop = true;
          ShowHardDrivesOnDesktop = false;
          ShowMountedServersOnDesktop = true;
          ShowRemovableMediaOnDesktop = true;
        };
        # Prevent Photos from opening automatically
        "com.apple.ImageCapture".disableHotPlug = true;
        "com.apple.screencapture" = {
          location = "~/Pictures/Screenshots";
          type = "png";
        };
        "com.apple.SoftwareUpdate" = {
          AutomaticCheckEnabled = true;
          # Check for software updates daily, not just once per week
          ScheduleFrequency = 1;
          # Download newly available updates in background
          AutomaticDownload = 0;
          # Install System data files & security updates
          CriticalUpdateInstall = 1;
        };
        "com.apple.TimeMachine".DoNotOfferNewDisksForBackup = true;
        # Turn on app auto-update
        "com.apple.commerce".AutoUpdate = true;
        NSGlobalDomain = {
          AppleLanguages = [ appleLanguage ];
          AppleLocale = appleLocale;
        };
      };
      NSGlobalDomain = {
        AppleICUForce24HourTime = true;
        AppleInterfaceStyle = "Dark";
        AppleInterfaceStyleSwitchesAutomatically = false;
        AppleMeasurementUnits = "Centimeters";
        AppleMetricUnits = 1;
        AppleTemperatureUnit = "Celsius";
        InitialKeyRepeat = 15;
        KeyRepeat = 2;
        NSAutomaticCapitalizationEnabled = false;
        NSAutomaticDashSubstitutionEnabled = false;
        NSAutomaticPeriodSubstitutionEnabled = false;
        NSAutomaticQuoteSubstitutionEnabled = false;
        NSAutomaticSpellingCorrectionEnabled = true;
        NSNavPanelExpandedStateForSaveMode = true;
        NSNavPanelExpandedStateForSaveMode2 = true;
        # Disable switching to Space with open windows when switching apps
        AppleSpacesSwitchOnActivate = false;
      };
      SoftwareUpdate = {
        AutomaticallyInstallMacOSUpdates = false;
      };
      dock = {
        orientation = "left";
        # TODO: Make this user-specific
        persistent-apps = [
          "/Applications/Nix Apps/Brave Browser.app"
          "/Users/${username}/Applications/Home Manager Apps/Telegram.app"
          "/Users/${username}/Applications/Home Manager Apps/Discord.app"
          "/Applications/Zed.app"
          "/Applications/Ghostty.app"
          "/System/Applications/Music.app"
          "/System/Applications/Apps.app"
        ];
        show-recents = false;
        tilesize = 48;
        # Disable hot corners
        wvous-bl-corner = 1;
        wvous-br-corner = 1;
        wvous-tl-corner = 1;
        wvous-tr-corner = 1;
        # Mission Control and Spaces preferences
        mru-spaces = false; # Disable automatic rearranging of Spaces
        expose-animation-duration = 0.1; # Faster Mission Control animations
        expose-group-apps = false; # Don't group windows by application in Mission Control
      };
      finder = {
        _FXShowPosixPathInTitle = true;
        FXEnableExtensionChangeWarning = false;
        FXPreferredViewStyle = "Nlsv";
        AppleShowAllExtensions = true;
        QuitMenuItem = true;
        ShowPathbar = true;
        ShowStatusBar = true;
      };
      menuExtraClock = {
        ShowAMPM = false;
        ShowDate = 1; # Always
        ShowSeconds = false;
        Show24Hour = true;
      };
      screensaver = {
        askForPassword = true;
        askForPasswordDelay = 300;
      };
      smb.NetBIOSName = host.name;
      trackpad = {
        Clicking = true;
        TrackpadRightClick = true; # enable two finger right click
      };
    };
  };
}
