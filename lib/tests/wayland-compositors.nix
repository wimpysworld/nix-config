# The checks.x86_64-linux.wayland-compositors gate runs these assertions.
{
  lib,
  pkgs,
  enableHostIntegration ? false,
  nixosConfigurations ? { },
  homeConfigurations ? { },
}:
let
  contract = import ../wayland-compositors.nix;

  requiredHostConfigurationsExist =
    nixosConfigurations ? bane
    && nixosConfigurations ? felkor
    && nixosConfigurations ? skrye
    && homeConfigurations ? "martin@bane"
    && homeConfigurations ? "martin@felkor"
    && homeConfigurations ? "martin@skrye";
  felkorHome = homeConfigurations."martin@felkor".config;
  skryeHome = homeConfigurations."martin@skrye".config;
  logoutService = skryeHome.systemd.user.services.wayland-session-logout;

  # Home Manager issue 7124: the Home Manager portal directory hides every
  # backend that only NixOS installs, so Home Manager must list them all.
  portalNames = packages: map lib.getName packages;
  homeCoversNixosPortals =
    host:
    lib.all (
      name:
      builtins.elem name (portalNames homeConfigurations."martin@${host}".config.xdg.portal.extraPortals)
    ) (portalNames nixosConfigurations.${host}.config.xdg.portal.extraPortals);
  # Only hosts without NixOS register the portals with the user manager.
  skryeGenericHome =
    (homeConfigurations."martin@skrye".extendModules {
      modules = [ { targets.genericLinux.enable = true; } ];
    }).config;
  registersPortals =
    home:
    builtins.elem "xdg-desktop-portal" (portalNames home.systemd.user.packages)
    && builtins.elem "xdg-desktop-portal" (portalNames home.dbus.packages)
    && home.xdg.dataFile ? "xdg-desktop-portal/portals/wlr.portal"
    && home.xdg.dataFile ? "xdg-desktop-portal/portals/gtk.portal";
in
assert
  map (n: "custom/tag${n}") (builtins.attrNames contract.compositors.mango.waybar.tagIcons)
  == contract.compositors.mango.waybar.workspaceSettings.modules;
assert !enableHostIntegration || requiredHostConfigurationsExist;
# The package unit must stay in charge, so Home Manager adds only a drop-in.
assert !enableHostIntegration || !(felkorHome.systemd.user.targets ? mango-session);
assert !enableHostIntegration || homeCoversNixosPortals "bane";
assert !enableHostIntegration || homeCoversNixosPortals "skrye";
assert !enableHostIntegration || !(registersPortals skryeHome);
assert !enableHostIntegration || registersPortals skryeGenericHome;
# Stopping the session target must not stop the logout action.
assert !enableHostIntegration || !(logoutService.Unit ? PartOf);
assert !enableHostIntegration || !(logoutService ? Install);
pkgs.runCommand "wayland-compositor-contract" { } "touch $out"
