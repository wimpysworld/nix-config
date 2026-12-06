{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.noughty.backups.sqlite;
  inherit (config.noughty) host;
  # Homepage reads the result of the last run from here over the tailnet.
  statusDir = "/var/lib/sqlite-backup-status";
  hasDatabases = cfg.databases != { };
  # Shellcheck rejects a function that nothing calls, so define stage_db only
  # when an entry has a SQLite path. Tuwunel alone on atrius has none.
  hasSqlitePaths = lib.any (db: db.path != null) (lib.attrValues cfg.databases);
  # SnapRAID parity disks fill up by design, so the disk check leaves them out.
  diskExcludes = builtins.toJSON (map dirOf config.services.snapraid.parityFiles);
  backupHosts = import ../../../../lib/backup-hosts.nix;

  # Directories that Restic reads in place, alongside the staging directory.
  backupPaths = [ cfg.stageDir ] ++ lib.concatMap (db: db.paths) (lib.attrValues cfg.databases);

  # Build the staging commands for each registered entry. An entry without a
  # SQLite path runs only its stage script, for example a database dump.
  stageEntries = lib.concatStringsSep "\n" (
    lib.mapAttrsToList (name: db: ''
      ${lib.optionalString (db.path != null) ''stage_db "${name}" "${db.path}"''}
      ${lib.optionalString (db.extraStageScript != "") ''
        STAGE_DIR="${cfg.stageDir}/${name}"
        mkdir -p "$STAGE_DIR"
        ${db.extraStageScript}
      ''}
    '') cfg.databases
  );

  sqliteBackupRun = pkgs.writeShellApplication {
    name = "sqlite-backup-run";
    runtimeInputs = with pkgs; [
      coreutils
      jq
      sqlite
      systemd
    ];
    text = ''
      set -euo pipefail

      STAGE_ROOT="${cfg.stageDir}"
      repositories='{}'

      # Record every run, including one that fails while staging, so a stale
      # or failed result never looks like the last good backup. The EXIT trap
      # calls these functions, which shellcheck cannot see.
      # shellcheck disable=SC2329
      write_status() {
        local rc="$1" overall=ok disks
        if [ "''${rc}" -ne 0 ]; then
          overall=failed
        fi
        if ! disks=$(df --local --output=target,pcent \
          -x tmpfs -x devtmpfs -x efivarfs -x squashfs -x overlay -x ramfs -x fuse.mergerfs |
          tail -n +2 |
          jq -R -s --argjson exclude '${diskExcludes}' '
            split("\n") | map(select(length > 0) | capture("^(?<mount>\\S+)\\s+(?<used>[0-9]+)%"))
            | map(select(.mount as $m | $exclude | index($m) | not))
            | map({(.mount): (.used | tonumber)}) | add // {}'); then
          disks='{}'
        fi
        jq -n --arg finished "$(date -u +%FT%TZ)" --arg result "''${overall}" \
          --argjson repositories "''${repositories}" --argjson disks "''${disks}" \
          '{finished: $finished, result: $result, repositories: $repositories,
            disks: $disks, max_disk_percent: ([$disks[]] | max // 0)}' > "${statusDir}/status.json.tmp"
        mv "${statusDir}/status.json.tmp" "${statusDir}/status.json"
      }

      # shellcheck disable=SC2329
      on_exit() {
        local rc=$?
        rm -rf "''${STAGE_ROOT}"
        write_status "''${rc}" || echo "WARNING: could not write ${statusDir}/status.json" >&2
      }
      trap on_exit EXIT

      rm -rf "''${STAGE_ROOT}"
      mkdir -p "''${STAGE_ROOT}"
      chmod 0700 "''${STAGE_ROOT}"

      ${lib.optionalString hasSqlitePaths ''
        stage_db() {
          local name="$1"
          local db_path="$2"
          local dest_dir="''${STAGE_ROOT}/''${name}"
          local dest_file="''${dest_dir}/''${name}.sqlite"

          if [ ! -r "''${db_path}" ]; then
            echo "ERROR: SQLite database not readable: ''${db_path}" >&2
            return 1
          fi

          mkdir -p "''${dest_dir}"
          echo "Snapshotting ''${name} (''${db_path})..."
          sqlite3 "''${db_path}" "$(printf "VACUUM INTO '%s';" "''${dest_file}")"

          local check
          check=$(sqlite3 "''${dest_file}" "PRAGMA integrity_check;")
          if [ "''${check}" != "ok" ]; then
            echo "ERROR: Integrity check failed for ''${name}: ''${check}" >&2
            return 1
          fi
          echo "Verified ''${name}: integrity_check=ok"
        }
      ''}

      ${stageEntries}

      failed=0
      for repo in local r2 idrive; do
        unit="restic-backups-sqlite-''${repo}.service"
        result=ok
        echo "Starting ''${unit}..."
        if ! systemctl start "''${unit}"; then
          echo "ERROR: ''${unit} failed" >&2
          result=failed
          failed=1
        fi
        if ! snapshots=$("/run/current-system/sw/bin/restic-sqlite-''${repo}" snapshots --no-lock --json | jq length); then
          snapshots=null
        fi
        repositories=$(jq --arg repo "''${repo}" --arg result "''${result}" --argjson snapshots "''${snapshots}" \
          '. + {($repo): {result: $result, snapshots: $snapshots}}' <<< "''${repositories}")
      done

      exit "''${failed}"
    '';
  };

  sqliteBackupCheck = pkgs.writeShellApplication {
    name = "sqlite-backup-check";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      set -euo pipefail
      failed=0
      for wrapper in restic-sqlite-local restic-sqlite-r2 restic-sqlite-idrive; do
        echo "Checking ''${wrapper} (5% data subset)..."
        if ! "/run/current-system/sw/bin/''${wrapper}" check --read-data-subset=5%; then
          echo "ERROR: ''${wrapper} check failed" >&2
          failed=1
        fi
      done
      exit "''${failed}"
    '';
  };

  gfsPruneOpts = [
    "--keep-daily 14"
    "--keep-weekly 8"
    "--keep-monthly 12"
    "--keep-yearly 3"
  ];

  commonBackupArgs = [
    "--tag"
    "sqlite"
    "--host"
    host.name
  ];
in
{
  options.noughty.backups.sqlite = {
    enable = lib.mkEnableOption "off-site Restic backups for registered SQLite databases";

    localPath = lib.mkOption {
      type = lib.types.str;
      default = "/mnt/data/backup/restic";
      description = "Local Restic repository path for fast recovery.";
    };

    stageDir = lib.mkOption {
      type = lib.types.str;
      default = "/mnt/data/backup/.sqlite-stage";
      description = "Temporary staging directory for consistent SQLite snapshots.";
    };

    databases = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            path = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              description = "Absolute path to the SQLite database file, or null for an entry without one.";
            };
            extraStageScript = lib.mkOption {
              type = lib.types.lines;
              default = "";
              description = ''
                Optional shell commands run after snapshotting the database, with
                STAGE_DIR set to this entry's staging directory.
              '';
            };
            paths = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ ];
              description = "Directories that Restic backs up in place, without staging a copy.";
            };
          };
        }
      );
      default = { };
      description = "SQLite databases to snapshot, integrity-check, and back up.";
    };
  };

  config = lib.mkMerge [
    {
      noughty.backups.sqlite.enable = lib.mkDefault hasDatabases;
    }

    (lib.mkIf (cfg.enable && hasDatabases) {
      assertions = [
        {
          assertion = lib.elem host.name backupHosts;
          message = "${host.name} runs Restic backups, so add it to lib/backup-hosts.nix for Gatus and Homepage.";
        }
      ];

      environment.systemPackages = [
        sqliteBackupRun
        sqliteBackupCheck
      ];

      # Gatus alerts on the nightly run through /backup-health, so only the
      # monthly repository check sends its own failure message.
      noughty.notify.telegram.units = [ "sqlite-backup-check" ];

      sops = {
        secrets = {
          restic-passphrase = {
            key = "passphrase";
            mode = "0400";
            owner = "root";
            sopsFile = ../../../../secrets/restic.yaml;
          };
          restic-cf-access-key-id = {
            key = "CLOUDFLARE_ACCESS_KEY_ID";
            mode = "0400";
            owner = "root";
            sopsFile = ../../../../secrets/cloudflare.yaml;
          };
          restic-cf-secret-access-key = {
            key = "CLOUDFLARE_SECRET_ACCESS_KEY";
            mode = "0400";
            owner = "root";
            sopsFile = ../../../../secrets/cloudflare.yaml;
          };
          restic-cf-endpoint = {
            key = "CLOUDFLARE_S3_API_ENDPOINT";
            mode = "0400";
            owner = "root";
            sopsFile = ../../../../secrets/cloudflare.yaml;
          };
          restic-idrive-access-key-id = {
            key = "IDRIVE_ACCESS_KEY_ID";
            mode = "0400";
            owner = "root";
            sopsFile = ../../../../secrets/idrive.yaml;
          };
          restic-idrive-secret-access-key = {
            key = "IDRIVE_SECRET_ACCESS_KEY";
            mode = "0400";
            owner = "root";
            sopsFile = ../../../../secrets/idrive.yaml;
          };
          restic-idrive-endpoint = {
            key = "IDRIVE_S3_API_ENDPOINT";
            mode = "0400";
            owner = "root";
            sopsFile = ../../../../secrets/idrive.yaml;
          };
        };

        templates = {
          "restic-repo-r2.txt" = {
            content = "s3:${config.sops.placeholder.restic-cf-endpoint}/wimpysworld-backups/${host.name}";
            mode = "0400";
            owner = "root";
          };
          "restic-env-r2.env" = {
            content = ''
              AWS_ACCESS_KEY_ID=${config.sops.placeholder.restic-cf-access-key-id}
              AWS_SECRET_ACCESS_KEY=${config.sops.placeholder.restic-cf-secret-access-key}
            '';
            mode = "0400";
            owner = "root";
          };
          "restic-repo-idrive.txt" = {
            content = "s3:https://${config.sops.placeholder.restic-idrive-endpoint}/wimpysworld-backups/${host.name}";
            mode = "0400";
            owner = "root";
          };
          "restic-env-idrive.env" = {
            content = ''
              AWS_ACCESS_KEY_ID=${config.sops.placeholder.restic-idrive-access-key-id}
              AWS_SECRET_ACCESS_KEY=${config.sops.placeholder.restic-idrive-secret-access-key}
            '';
            mode = "0400";
            owner = "root";
          };
        };
      };

      services.restic.backups = {
        sqlite-local = {
          createWrapper = true;
          extraBackupArgs = commonBackupArgs;
          initialize = true;
          passwordFile = config.sops.secrets.restic-passphrase.path;
          paths = backupPaths;
          pruneOpts = [ "--keep-daily 7" ];
          repository = cfg.localPath;
          timerConfig = null;
        };

        sqlite-r2 = {
          createWrapper = true;
          environmentFile = config.sops.templates."restic-env-r2.env".path;
          extraBackupArgs = commonBackupArgs;
          initialize = true;
          passwordFile = config.sops.secrets.restic-passphrase.path;
          paths = backupPaths;
          pruneOpts = gfsPruneOpts;
          repositoryFile = config.sops.templates."restic-repo-r2.txt".path;
          timerConfig = null;
        };

        sqlite-idrive = {
          createWrapper = true;
          environmentFile = config.sops.templates."restic-env-idrive.env".path;
          extraBackupArgs = commonBackupArgs;
          initialize = true;
          passwordFile = config.sops.secrets.restic-passphrase.path;
          paths = backupPaths;
          pruneOpts = gfsPruneOpts;
          repositoryFile = config.sops.templates."restic-repo-idrive.txt".path;
          timerConfig = null;
        };
      };

      systemd.tmpfiles.rules = [
        "d ${cfg.localPath} 0700 root root"
        "d ${statusDir} 0755 root root"
      ];

      # The status file holds times and counts, not secrets. Caddy refuses
      # callers outside the tailnet, because the public interface also accepts
      # this hostname on servers.
      services.caddy.virtualHosts."${host.name}.${config.noughty.network.tailNet}".extraConfig =
        lib.mkIf config.services.tailscale.enable ''
          handle /backup-status {
            @notTailscale not remote_ip 100.64.0.0/10 fd7a:115c:a1e0::/48
            respond @notTailscale 403
            rewrite * /status.json
            root * ${statusDir}
            file_server
          }
          # Gatus conditions cannot compute a time difference, so Caddy adds
          # the age of the last run when it serves the status.
          handle /backup-health {
            @notTailscale not remote_ip 100.64.0.0/10 fd7a:115c:a1e0::/48
            respond @notTailscale 403
            root * ${statusDir}
            templates {
              mime application/json
            }
            header Content-Type application/json
            respond `{{ $s := readFile "status.json" | fromJson }}{{ dict "result" $s.result "age_hours" (div (sub now.Unix (toDate "2006-01-02T15:04:05Z07:00" $s.finished).Unix) 3600) "max_disk_percent" $s.max_disk_percent | toJson }}`
          }
        '';

      # Staging, the local repository, and in-place paths can sit on separate
      # disks, so never run a backup unit before they are mounted, or it writes
      # to the root disk or backs up an empty mountpoint.
      systemd.services = {
        restic-backups-sqlite-local.unitConfig.RequiresMountsFor = backupPaths ++ [ cfg.localPath ];
        restic-backups-sqlite-r2.unitConfig.RequiresMountsFor = backupPaths;
        restic-backups-sqlite-idrive.unitConfig.RequiresMountsFor = backupPaths;

        sqlite-backup = {
          description = "Snapshot SQLite databases and push Restic backups";
          unitConfig.RequiresMountsFor = [
            cfg.stageDir
            cfg.localPath
          ];
          serviceConfig = {
            ExecStart = "${sqliteBackupRun}/bin/sqlite-backup-run";
            Type = "oneshot";
            User = "root";
          };
        };

        sqlite-backup-check = {
          description = "Verify SQLite Restic backup repositories";
          unitConfig.RequiresMountsFor = [ cfg.localPath ];
          serviceConfig = {
            ExecStart = "${sqliteBackupCheck}/bin/sqlite-backup-check";
            Type = "oneshot";
            User = "root";
          };
        };
      };

      systemd.timers = {
        sqlite-backup = {
          description = "Run daily SQLite Restic backups";
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnCalendar = "*-*-* 03:00:00";
            Persistent = true;
            RandomizedDelaySec = "10m";
          };
        };

        sqlite-backup-check = {
          description = "Run monthly SQLite Restic repository verification";
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnCalendar = "*-*-01 05:00:00";
            Persistent = true;
            RandomizedDelaySec = "15m";
          };
        };
      };
    })
  ];
}
