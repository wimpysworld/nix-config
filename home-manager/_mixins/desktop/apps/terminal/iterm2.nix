{
  catppuccinPalette,
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (config.noughty) host;
  profileGuid = "436D620D-807F-4114-967D-6886ABB3960B";
  colorValue =
    name:
    let
      inherit (catppuccinPalette.colors.${name}) rgb;
    in
    {
      "Color Space" = "sRGB";
      "Alpha Component" = catppuccinPalette.alpha.opaque;
      "Red Component" = rgb.r / 255.0;
      "Green Component" = rgb.g / 255.0;
      "Blue Component" = rgb.b / 255.0;
    };
  ansiColors = [
    "surface1"
    "red"
    "green"
    "yellow"
    "blue"
    "pink"
    "teal"
    "subtext1"
    "surface2"
    "red"
    "green"
    "yellow"
    "blue"
    "pink"
    "teal"
    "subtext0"
  ];
  profileColors =
    lib.mapAttrs (_: colorValue) {
      "Background Color" = "base";
      "Foreground Color" = "text";
      "Bold Color" = "text";
      "Cursor Color" = "rosewater";
      "Cursor Text Color" = "base";
      "Selection Color" = "rosewater";
      "Selected Text Color" = "base";
    }
    // lib.listToAttrs (
      lib.imap0 (
        index: name: lib.nameValuePair "Ansi ${toString index} Color" (colorValue name)
      ) ansiColors
    );
in
lib.mkIf (host.is.darwin && host.is.workstation) {
  home.packages = [ pkgs.iterm2 ];

  home.file."Library/Application Support/iTerm2/DynamicProfiles/default.json".text = builtins.toJSON {
    Profiles = [
      (
        profileColors
        // {
          Name = "Catppuccin Mocha";
          Guid = profileGuid;
          "Normal Font" = "FiraCodeNFM-Reg 16";
          "Use Non-ASCII Font" = false;
          "Use Separate Colors for Light and Dark Mode" = false;
          "Initial Use Transparency" = false;
          "Scrollback Lines" = 65536;
          "Unlimited Scrollback" = false;
        }
      )
    ];
  };

  targets.darwin.defaults."com.googlecode.iterm2" = {
    "Default Bookmark Guid" = profileGuid;
    AddNewTabAtEndOfTabs = true;
    CopySelection = true;
  };
}
