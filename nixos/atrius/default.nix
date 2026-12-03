# Provider:          Fyra Stack BASE-2G VPS (Chicago)
# CPU:               2 vCPU Intel Cascade Lake
# RAM:               2GB
# Disk:              40GB SAS3 SSD (virtio, /dev/vda)
{ lib, modulesPath, ... }:
{
  imports = [
    (modulesPath + "/profiles/qemu-guest.nix")
  ];

  boot = {
    # Grow the root partition and filesystem when the plan is resized.
    growPartition = true;
    kernelParams = [
      "console=ttyS0,115200n8"
      "console=tty1"
    ];
    # The provider image boots GRUB from the removable EFI path, and OVMF keeps
    # no boot entries in its EFI variables. Keep that boot path.
    loader = {
      efi.canTouchEfiVariables = lib.mkForce false;
      grub = {
        enable = true;
        device = "nodev";
        efiSupport = true;
        efiInstallAsRemovable = true;
      };
      systemd-boot.enable = lib.mkForce false;
    };
  };

  # The provider image labels the partitions; there is no disko layout.
  fileSystems = {
    "/" = {
      device = "/dev/disk/by-label/nixos";
      fsType = "ext4";
      autoResize = true;
    };
    "/boot" = {
      device = "/dev/disk/by-label/ESP";
      fsType = "vfat";
    };
  };

  services.qemuGuest.enable = true;
}
