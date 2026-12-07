# Motherboard:       Gigabye Z390 Designare
# CPU:               Intel i9 9900K
# GPU:               NVIDIA RTX 2000E Ada Generation
# RAM:               64GB DDR4
# NVME0:             512GB Corsair Force MP600
# NVME1:             1TB Corsair Force MP600
# SATA2:             12TB Ultrastar He12
# SATA3:             12TB Ultrastar He12
# Slot 1 (PCIEX16):  Sedna PCIe Quad M.2 SATA III (6G) SSD Adapter (12TB)
# Slot 2 (PCIEX1_1): Sedna PCIe Dual M.2 SATA III (6G) SSD Adapter (4TB)
# Slot 3 (PCIEX8):   NVIDIA RTX 2000E Ada Generation
# Slot 4 (PCIEX1_2): Sedna PCIe Dual M.2 SATA III (6G) SSD Adapter (4TB)
# Slot 5 (PCIEX4):   Sedna PCIe Quad M.2 SATA III (6G) SSD Adapter (12TB)

{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  username = config.noughty.user.name;
  # SATA ports on the Sedna M.2 adapters. The onboard Intel ports, ata1-4,
  # carry the HDDs and keep their defaults. Moving a card to another slot
  # changes these numbers.
  # Two Marvell 88SE9230 quad cards. They ignore a link speed limit.
  marvellPorts = [
    5
    6
    7
    8
    13
    14
    15
    16
  ];
  # Two ASMedia ASM1061 dual cards.
  asmediaPorts = [
    21
    22
    23
    24
  ];
in
{
  imports = [
    inputs.nixos-hardware.nixosModules.common-cpu-intel
    inputs.nixos-hardware.nixosModules.common-gpu-nvidia
    inputs.nixos-hardware.nixosModules.common-pc
    inputs.nixos-hardware.nixosModules.common-pc-ssd
    ./disks.nix
    ./disks-home.nix
    ./disks-snapraid.nix
    ./disks-snapraid-extra.nix
    ./disks-snapshot.nix
  ];

  boot = {
    initrd.availableKernelModules = [ "thunderbolt" ];
    # The adapters logged CRC errors and queued-write timeouts. Without NCQ
    # the controllers no longer time out on deep write queues, and a
    # half-speed link tolerates a weaker signal path where the controller
    # honours the limit.
    kernelParams = [
      "libata.force=${
        lib.concatStringsSep "," (
          map (port: "${toString port}.00:noncq") (marvellPorts ++ asmediaPorts)
          ++ map (port: "${toString port}:3.0Gbps") asmediaPorts
        )
      }"
    ];
    kernelModules = [
      "kvm-intel"
      "nvidia"
    ];
    swraid = {
      enable = true;
      mdadmConf = "MAILADDR=${username}@wimpys.world";
    };
  };

  environment.systemPackages = with pkgs; [
    mergerfs
    mergerfs-tools
  ];

  fileSystems."/srv/pool" = {
    fsType = "fuse.mergerfs";
    device = "/mnt/data_*";
    options = [
      "cache.files=partial"
      "category.create=mspmfs"
      "dropcacheonclose=true"
      "fsname=pool"
      "minfreespace=16G"
      "moveonenospc=true"
    ];
  };

  hardware = {
    intelgpu.computeRuntime = "legacy";
    nvidia = {
      open = false;
      prime = {
        intelBusId = "PCI:0:2:0";
        nvidiaBusId = "PCI:2:0:0";
        # Make the Intel iGPU default. The NVIDIA RTX 2000E Ada Generation is for CUDA/NVENC
        reverseSync.enable = true;
      };
    };
  };

  powerManagement.cpuFreqGovernor = "powersave";

  services = {
    snapraid = {
      enable = true;
      exclude = [ "/.state_data/" ];
      extraConfig = ''
        autosave 256
      '';
      contentFiles = [
        "/home/${username}/.snapraid.content"
        "/mnt/data_01/.snapraid.content"
        "/mnt/data_06/.snapraid.content"
      ];
      dataDisks = {
        d1 = "/mnt/data_01/";
        d2 = "/mnt/data_02/";
        d3 = "/mnt/data_03/";
        d4 = "/mnt/data_04/";
        d5 = "/mnt/data_05/";
        d6 = "/mnt/data_06/";
        d7 = "/mnt/data_07/";
        d8 = "/mnt/data_08/";
        d9 = "/mnt/data_09/";
        d10 = "/mnt/data_10/";
      };
      parityFiles = [
        "/mnt/parity_01/snapraid.parity"
        "/mnt/parity_02/snapraid.parity"
      ];
      touchBeforeSync = true;
    };
  };

  #Seed the initial directories to coerce mergerfs mspmfs to "balance" the data
  # - Balance Films over data_01,06 (2x4TB)
  # - Balance TV over data_02,04,07 (3x2TB)
  # - Balance everything else over data_03,05,08 (3x2TB)
  systemd.tmpfiles.rules = [
    "d /mnt/data_01/Films           0755 ${username} users"
    "d /mnt/data_01/Films_Education 0755 ${username} users"
    "d /mnt/data_01/Films_Kids      0755 ${username} users"
    "d /mnt/data_01/Films_Short     0755 ${username} users"
    "d /mnt/data_01/Films_Archived  0755 ${username} users"
    "d /mnt/data_06/Films           0755 ${username} users"
    "d /mnt/data_06/Films_Education 0755 ${username} users"
    "d /mnt/data_06/Films_Kids      0755 ${username} users"
    "d /mnt/data_06/Films_Short     0755 ${username} users"
    "d /mnt/data_06/Films_Archived  0755 ${username} users"
    "d /mnt/data_09/Films           0755 ${username} users"
    "d /mnt/data_09/Films_Education 0755 ${username} users"
    "d /mnt/data_09/Films_Kids      0755 ${username} users"
    "d /mnt/data_09/Films_Short     0755 ${username} users"
    "d /mnt/data_09/Films_Archived  0755 ${username} users"

    "d /mnt/data_02/TV              0755 ${username} users"
    "d /mnt/data_02/TV_Kids         0755 ${username} users"
    "d /mnt/data_04/TV              0755 ${username} users"
    "d /mnt/data_04/TV_Kids         0755 ${username} users"
    "d /mnt/data_07/TV              0755 ${username} users"
    "d /mnt/data_07/TV_Kids         0755 ${username} users"
    "d /mnt/data_10/TV              0755 ${username} users"
    "d /mnt/data_10/TV_Kids         0755 ${username} users"

    "d /mnt/data_03/Archive         0755 ${username} users"
    "d /mnt/data_03/Films_Home      0755 ${username} users"
    "d /mnt/data_03/Internet        0755 ${username} users"
    "d /mnt/data_03/Internet_Kids   0755 ${username} users"
    "d /mnt/data_03/Projects        0755 ${username} users"
    "d /mnt/data_03/Retro           0755 ${username} users"
    "d /mnt/data_05/Archive         0755 ${username} users"
    "d /mnt/data_05/Films_Home      0755 ${username} users"
    "d /mnt/data_05/Internet        0755 ${username} users"
    "d /mnt/data_05/Internet_Kids   0755 ${username} users"
    "d /mnt/data_05/Projects        0755 ${username} users"
    "d /mnt/data_05/Retro           0755 ${username} users"
    "d /mnt/data_08/Archive         0755 ${username} users"
    "d /mnt/data_08/Films_Home      0755 ${username} users"
    "d /mnt/data_08/Internet        0755 ${username} users"
    "d /mnt/data_08/Internet_Kids   0755 ${username} users"
    "d /mnt/data_08/Projects        0755 ${username} users"
    "d /mnt/data_08/Retro           0755 ${username} users"

    "d /mnt/parity_01               0755 ${username} users"
    "d /mnt/parity_02               0755 ${username} users"
    "d /srv/pool                    0755 ${username} users"
  ];

  # Revan keeps its backup data on /mnt/snapshot, not /mnt/data.
  noughty.backups.sqlite = {
    localPath = "/mnt/snapshot/backup/restic";
    stageDir = "/mnt/snapshot/backup/.sqlite-stage";
  };

  # Chart every SnapRAID disk, the snapshot disk and /home in Beszel, and
  # show S.M.A.R.T. health for each drive. smartd still sends the alerts.
  services.beszel.agent = {
    smartmon.enable = true;
    # Report the NVIDIA GPU only, not the idle Intel iGPU.
    environment.GPU_COLLECTOR = "nvidia-smi";
    environment.EXTRA_FILESYSTEMS =
      lib.concatMapStringsSep ","
        (
          path:
          let
            mount = lib.removeSuffix "/" path;
          in
          "${mount}__${baseNameOf mount}"
        )
        (
          lib.attrValues config.services.snapraid.dataDisks
          ++ map dirOf config.services.snapraid.parityFiles
          ++ [
            "/mnt/snapshot"
            "/home"
          ]
        );
  };

  # Send a Telegram message when SnapRAID cannot sync or scrub the array,
  # and when a SATA link times out or resets.
  noughty.notify.telegram.ataErrors = true;
  noughty.notify.telegram.units = [
    "snapraid-scrub"
    "snapraid-sync"
  ];
}
