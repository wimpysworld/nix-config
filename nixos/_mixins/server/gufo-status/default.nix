{
  config,
  lib,
  noughtyLib,
  pkgs,
  ...
}:
let
  inherit (config.noughty) host;
  statusDir = "/var/lib/gufo-status";
  gufoStatus = pkgs.writeShellApplication {
    name = "gufo-status";
    runtimeInputs = with pkgs; [
      coreutils
      curl
      jq
    ];
    runtimeEnv = {
      GUFO_STATUS_DIR = statusDir;
      GUFO_STATUS_LLAMA_SWAP = "http://127.0.0.1:${toString config.services.llama-swap.port}";
    };
    text = builtins.readFile ./gufo-status.sh;
  };
  # A summary without a timestamp comes from the empty seed, before the first
  # run, so it counts as not ok. A missing series means that a Gufo update
  # renamed a counter. An unreachable scrape of llama-swap or Gufo is not ok.
  healthTemplate = ''{{ $s := readFile "status.json" | fromJson }}{{ $out := dict "ok" false "age_minutes" 0 "missing_metrics" 0 }}{{ if $s.updated }}{{ $_ := set $out "missing_metrics" (len $s.missing_metrics) }}{{ $_ := set $out "ok" (and (eq (len $s.missing_metrics) 0) (ne $s.model "unreachable")) }}{{ $_ := set $out "age_minutes" (div (sub now.Unix (toDate "2006-01-02T15:04:05Z07:00" $s.updated).Unix) 60) }}{{ end }}{{ $out | toJson }}'';
in
lib.mkIf
  (noughtyLib.hostHasTags [
    "inference"
    "strix-halo"
  ])
  {
    users.users.gufo-status = {
      isSystemUser = true;
      group = "gufo-status";
    };
    users.groups.gufo-status = { };

    # Start from an empty record, so the routes answer before the first run.
    systemd.tmpfiles.rules = [
      "d ${statusDir} 0755 gufo-status gufo-status"
      "f ${statusDir}/status.json 0644 gufo-status gufo-status - {}"
    ];

    systemd.timers.gufo-status = {
      description = "Refresh the Gufo summary for Homepage and Gatus";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "1m";
        OnUnitActiveSec = "1m";
      };
    };

    # Caddy reads the summary, so the state directory is world-readable and
    # the service runs as a fixed user rather than a dynamic one.
    systemd.services.gufo-status = {
      description = "Write the Gufo summary for Homepage and Gatus";
      after = [ "llama-swap.service" ];
      serviceConfig = {
        ExecStart = lib.getExe gufoStatus;
        Type = "oneshot";
        User = "gufo-status";
        Group = "gufo-status";
        StateDirectory = "gufo-status";
        StateDirectoryMode = "0755";
        UMask = "0022";
        CapabilityBoundingSet = [ "" ];
        LockPersonality = true;
        MemoryDenyWriteExecute = true;
        NoNewPrivileges = true;
        PrivateDevices = true;
        PrivateTmp = true;
        ProtectClock = true;
        ProtectControlGroups = true;
        ProtectHome = true;
        ProtectHostname = true;
        ProtectKernelLogs = true;
        ProtectKernelModules = true;
        ProtectKernelTunables = true;
        ProtectProc = "invisible";
        ProtectSystem = "strict";
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
        ];
        RestrictNamespaces = true;
        RestrictRealtime = true;
        RestrictSUIDSGID = true;
        SystemCallArchitectures = "native";
        SystemCallFilter = [ "@system-service" ];
        IPAddressDeny = "any";
        IPAddressAllow = "localhost";
      };
    };

    # Gatus cannot compute a time difference, so Caddy adds the age of the
    # summary.
    services.caddy.virtualHosts."${host.name}.${config.noughty.network.tailNet}".extraConfig =
      lib.mkIf (config.services.caddy.enable && config.services.tailscale.enable)
        ''
          handle /gufo-status {
            @notTailscale not remote_ip 100.64.0.0/10 fd7a:115c:a1e0::/48
            respond @notTailscale 403
            rewrite * /status.json
            root * ${statusDir}
            file_server
          }
          handle /gufo-health {
            @notTailscale not remote_ip 100.64.0.0/10 fd7a:115c:a1e0::/48
            respond @notTailscale 403
            root * ${statusDir}
            templates {
              mime application/json
            }
            header Content-Type application/json
            respond `${healthTemplate}` 200
          }
        '';
  }
