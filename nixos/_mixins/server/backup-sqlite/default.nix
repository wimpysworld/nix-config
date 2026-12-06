{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.noughty.backups.sqlite;
  inherit (config.noughty) host;
  hasDatabases = cfg.databases != { };
  # Shellcheck rejects a function that nothing calls, so define stage_db only
  # when an entry has a SQLite path. Tuwunel alone on atrius has none.
  hasSqlitePaths = lib.any (db: db.path != null) (lib.attrValues cfg.databases);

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
      sqlite
      systemd
    ];
    text = ''
      set -euo pipefail

      STAGE_ROOT="${cfg.stageDir}"
      trap 'rm -rf "''${STAGE_ROOT}"' EXIT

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
      for unit in \
        restic-backups-sqlite-local.service \
        restic-backups-sqlite-r2.service \
        restic-backups-sqlite-idrive.service; do
        echo "Starting ''${unit}..."
        if ! systemctl start "''${unit}"; then
          echo "ERROR: ''${unit} failed" >&2
          failed=1
        fi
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
      environment.systemPackages = [
        sqliteBackupRun
        sqliteBackupCheck
      ];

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
      ];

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
