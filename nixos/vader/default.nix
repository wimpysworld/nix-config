# Provider:          Greybull Cloud vps-4gb VPS
# CPU:               2 vCPU
# RAM:               4GB
# Disk:              80GB (virtio-scsi, /dev/sda)
{ lib, modulesPath, ... }:
{
  imports = [
    (modulesPath + "/profiles/qemu-guest.nix")
  ];

  boot = {
    # Grow the root partition and filesystem when the plan is resized.
    growPartition = true;
    # The last console is /dev/console, so emergency shells reach the serial
    # console that `greybull console` attaches to.
    kernelParams = [
      "console=tty1"
      "console=ttyS0,115200n8"
    ];
    # The provider image boots BIOS GRUB from an MBR disk with no EFI system
    # partition, so systemd-boot cannot work here.
    loader = {
      efi.canTouchEfiVariables = lib.mkForce false;
      grub = {
        enable = true;
        device = "/dev/sda";
        # Keep the boot menu on the serial console, the way in when the
        # network is broken.
        extraConfig = ''
          serial --unit=0 --speed=115200
          terminal_input serial console
          terminal_output serial console
        '';
      };
      systemd-boot.enable = lib.mkForce false;
    };
  };

  # The provider image labels the root partition; there is no disko layout.
  fileSystems."/" = {
    device = "/dev/disk/by-label/nixos";
    fsType = "ext4";
    autoResize = true;
  };

  services.qemuGuest.enable = true;
}
