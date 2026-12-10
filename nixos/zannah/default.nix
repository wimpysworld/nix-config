{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  username = config.noughty.user.name;
in
{
  imports = [
    inputs.nixos-hardware.nixosModules.framework-desktop-amd-ai-max-300-series
    ./disks.nix
    ./disks-snapshot.nix
  ];

  boot = {
    initrd.availableKernelModules = [
      "thunderbolt"
    ];
    # The Sedna dual M.2 card (ASMedia ASM1061) holds the /mnt/snapshot SSDs
    # on ata1 and ata2, and both logged CRC errors. Without NCQ and at
    # 3.0 Gbps, the link no longer times out on queued writes, as on revan.
    kernelParams = [ "libata.force=1.00:noncq,2.00:noncq,1:3.0Gbps,2:3.0Gbps" ];
    kernelModules = [
      "amdgpu"
      "kvm-amd"
    ];
    # The SSL USB interface handles all audio. Block the HD Audio driver so
    # that the Radeon HDMI and DisplayPort audio and the Ryzen analogue
    # audio never appear as sound cards.
    blacklistedKernelModules = [ "snd_hda_intel" ];
    swraid = {
      enable = true;
      mdadmConf = "MAILADDR=${username}@wimpys.world";
    };
  };

  boot.extraModprobeConfig = ''
    # Gufo's docs/install.md gives the GPU all of MemTotal except 4 GiB:
    # (128082 - 4096) MiB = 123986 MiB of GTT, or 123986 * 256 = 31740416 pages.
    options amdgpu gttsize=123986
    options ttm pages_limit=31740416
  '';

  hardware.mwProCapture.enable = true;

  systemd.tmpfiles.rules = [
    "d /home/${username}/.cache 0755 ${username} users -"
    "d /home/${username}/.local 0755 ${username} users -"
    "d /home/${username}/.local/share 0755 ${username} users -"
    "d /home/${username}/.local/share/containers 0700 ${username} users -"
    "d /home/${username}/Quickemu 0755 ${username} users -"
    "d /home/${username}/Development 0755 ${username} users -"
    "d /home/${username}/Volatile 0755 ${username} users -"
  ];

  # Show S.M.A.R.T. health for each drive in Beszel. smartd sends the alerts.
  services.beszel.agent.smartmon.enable = true;
}
