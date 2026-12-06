{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (config.noughty) host;
  statusDir = "/var/lib/snapraid-status";
  snapraidHosts = import ../../../../lib/snapraid-hosts.nix;
  snapraidRecord = pkgs.writeShellApplication {
    name = "snapraid-record";
    runtimeInputs = with pkgs; [
      coreutils
      jq
    ];
    runtimeEnv.SNAPRAID_STATUS_DIR = statusDir;
    text = builtins.readFile ./snapraid-record.sh;
  };
  # The units run with ProtectSystem=strict, so the "+" prefix runs the
  # recorder outside the sandbox.
  record = kind: {
    serviceConfig.ExecStopPost = [ "+${lib.getExe snapraidRecord} ${kind}" ];
  };
in
lib.mkIf config.services.snapraid.enable {
  assertions = [
    {
      assertion = lib.elem host.name snapraidHosts;
      message = "${host.name} runs SnapRAID, so add it to lib/snapraid-hosts.nix for Gatus and Homepage.";
    }
  ];

  # Start from an empty record, so the health route answers before the first
  # sync and scrub have run.
  systemd.tmpfiles.rules = [
    "d ${statusDir} 0755 root root"
    "f ${statusDir}/status.json 0644 root root - {}"
  ];

  systemd.services.snapraid-sync = record "sync";
  systemd.services.snapraid-scrub = record "scrub";

  # Gatus conditions cannot compute a time difference, so Caddy adds the age
  # of each run. A run that has not happened yet counts as ok with age 0.
  services.caddy.virtualHosts."${host.name}.${config.noughty.network.tailNet}".extraConfig =
    lib.mkIf config.services.tailscale.enable ''
      handle /snapraid-status {
        @notTailscale not remote_ip 100.64.0.0/10 fd7a:115c:a1e0::/48
        respond @notTailscale 403
        rewrite * /status.json
        root * ${statusDir}
        file_server
      }
      handle /snapraid-health {
        @notTailscale not remote_ip 100.64.0.0/10 fd7a:115c:a1e0::/48
        respond @notTailscale 403
        root * ${statusDir}
        templates {
          mime application/json
        }
        header Content-Type application/json
        respond `{{ $s := readFile "status.json" | fromJson }}{{ $out := dict }}{{ range $kind := list "sync" "scrub" }}{{ $r := get $s $kind }}{{ if $r }}{{ $_ := set $out (printf "%s_ok" $kind) (eq $r.result "success") }}{{ $_ := set $out (printf "%s_age_hours" $kind) (div (sub now.Unix (toDate "2006-01-02T15:04:05Z07:00" $r.finished).Unix) 3600) }}{{ else }}{{ $_ := set $out (printf "%s_ok" $kind) true }}{{ $_ := set $out (printf "%s_age_hours" $kind) 0 }}{{ end }}{{ end }}{{ $out | toJson }}`
      }
    '';
}
