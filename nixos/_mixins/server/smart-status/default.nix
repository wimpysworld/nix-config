{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (config.noughty) host;
  statusDir = "/var/lib/smart-status";
  smartHosts = import ../../../../lib/smart-hosts.nix;
  smartStatus = pkgs.writeShellApplication {
    name = "smart-status";
    runtimeInputs = with pkgs; [
      coreutils
      jq
      smartmontools
    ];
    runtimeEnv = {
      SMART_STATUS_DIR = statusDir;
      # SnapRAID parity disks fill up by design, so the disk check leaves
      # them out.
      # Colon-separated, because shellcheck rejects quotes in the variable.
      SMART_DISK_EXCLUDES = lib.concatMapStringsSep ":" dirOf config.services.snapraid.parityFiles;
    };
    text = builtins.readFile ./smart-status.sh;
  };
  # A summary without a timestamp comes from the empty seed, before the first
  # run, so it counts as not ok.
  healthTemplate = ''{{ $s := readFile "status.json" | fromJson }}{{ $out := dict "ok" false "age_minutes" 0 "max_disk_percent" 0 }}{{ if $s.updated }}{{ $_ := set $out "ok" (eq $s.healthy $s.disks) }}{{ $_ := set $out "max_disk_percent" $s.max_disk_percent }}{{ $_ := set $out "age_minutes" (div (sub now.Unix (toDate "2006-01-02T15:04:05Z07:00" $s.updated).Unix) 60) }}{{ end }}{{ $out | toJson }}'';
in
lib.mkIf (lib.elem host.name smartHosts) {
  assertions = [
    {
      assertion = config.services.smartd.enable;
      message = "${host.name} is in lib/smart-hosts.nix, so it must run smartd.";
    }
  ];

  # Start from an empty record, so the routes answer before the first run.
  systemd.tmpfiles.rules = [
    "d ${statusDir} 0755 root root"
    "f ${statusDir}/status.json 0644 root root - {}"
  ];

  # The boot delay has passed on a running host, so the first deploy runs the
  # check at once. A later deploy waits for the next 10-minute run.
  systemd.timers.smart-status = {
    description = "Refresh the S.M.A.R.T. summary for Homepage and Gatus";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "2m";
      OnUnitActiveSec = "10m";
    };
  };

  systemd.services.smart-status = {
    description = "Write the S.M.A.R.T. summary for Homepage and Gatus";
    serviceConfig = {
      ExecStart = lib.getExe smartStatus;
      Type = "oneshot";
    };
  };

  # The health route answers 503 while a drive fails its health check, so the
  # Homepage status dot turns red. Gatus cannot compute a time difference, so
  # Caddy adds the age of the summary.
  services.caddy.virtualHosts."${host.name}.${config.noughty.network.tailNet}".extraConfig =
    lib.mkIf (config.services.caddy.enable && config.services.tailscale.enable)
      ''
        handle /smart-status {
          @notTailscale not remote_ip 100.64.0.0/10 fd7a:115c:a1e0::/48
          respond @notTailscale 403
          rewrite * /status.json
          root * ${statusDir}
          file_server
        }
        handle /smart-health {
          @notTailscale not remote_ip 100.64.0.0/10 fd7a:115c:a1e0::/48
          respond @notTailscale 403
          @smartFailing file {
            root ${statusDir}
            try_files /failing
          }
          root * ${statusDir}
          templates {
            mime application/json
          }
          header Content-Type application/json
          respond @smartFailing `${healthTemplate}` 503
          respond `${healthTemplate}` 200
        }
      '';
}
