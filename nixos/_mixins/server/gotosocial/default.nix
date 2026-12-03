{
  config,
  lib,
  noughtyLib,
  pkgs,
  ...
}:
let
  gotosocial-media-backup = pkgs.writeShellApplication {
    name = "gotosocial-media-backup";
    runtimeInputs = with pkgs; [
      coreutils
      gnugrep
      gnused
      rclone
    ];
    text = builtins.readFile ./gotosocial-media-backup.sh;
  };
in
lib.mkMerge [
  (lib.mkIf (noughtyLib.isHost [ "malak" ]) {
    environment = {
      shellAliases = {
        gotosocial-log = "journalctl _SYSTEMD_UNIT=gotosocial.service";
      };
    };
    # The nixpkgs gotosocial-admin wrapper uses `systemd-run -u gotosocial-admin.service`
    # without passing EnvironmentFile. A drop-in supplies the S3 credentials to
    # that transient unit without defining a static unit that would block systemd-run.
    systemd.services.gotosocial-admin = {
      overrideStrategy = "asDropin";
      serviceConfig.EnvironmentFile = config.sops.secrets.gotosocial-env.path;
    };
    systemd.services.gotosocial = {
      environment.GTS_WAZERO_COMPILATION_CACHE = "/var/cache/gotosocial";
      serviceConfig.CacheDirectory = "gotosocial";
    };
    sops = {
      secrets = {
        gotosocial-env = {
          group = "gotosocial";
          mode = "0600";
          owner = "gotosocial";
          path = "/mnt/data/gotosocial/secrets.env";
          sopsFile = ../../../../secrets/gotosocial.yaml;
        };
      };
    };
    services = {
      caddy = lib.mkIf config.services.gotosocial.enable {
        # Reverse proxy to the GoToSocial instance
        virtualHosts."${config.services.gotosocial.settings.host}" = {
          extraConfig = ''
            encode zstd gzip
            reverse_proxy ${config.services.gotosocial.settings.bind-address}:${toString config.services.gotosocial.settings.port} {
              # Flush immediately, to prevent buffered response to the client
              flush_interval -1
              # Cloudflare appends the visitor IP, and GoToSocial trusts only loopback.
              header_up X-Forwarded-For {client_ip}
            }
            # https://docs.gotosocial.org/en/latest/advanced/healthchecks/
            handle /livez {
              respond 403
            }
            handle /readyz {
              respond 403
            }
          '';
          logFormat = lib.mkDefault ''
            output file /var/log/caddy/gotosocial.log
          '';
        };
        # Serve the Phanpy web client
        virtualHosts."app.${config.services.gotosocial.settings.host}" = {
          extraConfig = ''
            encode zstd gzip
            header X-Robots-Tag "noindex, nofollow"
            root * ${pkgs.phanpy}
            file_server
          '';
          logFormat = lib.mkDefault ''
            output file /var/log/caddy/gotosocial.log
          '';
        };
        # Strip the www. and redirect to the apex domain
        virtualHosts."www.${config.services.gotosocial.settings.host}" = {
          extraConfig = ''
            redir https://${config.services.gotosocial.settings.host}{uri} permanent
          '';
          logFormat = lib.mkDefault ''
            output file /var/log/caddy/gotosocial.log
          '';
        };
      };
      gotosocial = {
        enable = true;
        environmentFile = config.sops.secrets.gotosocial-env.path;
        settings = {
          accounts-allow-custom-css = true;
          accounts-custom-css-length = 16384;
          advanced-rate-limit-exceptions = [
            "62.31.16.153/29"
            "80.209.186.64/28"
          ];
          bind-address = "127.0.0.1";
          cache = {
            s3-object-info = 16000;
          };
          db-type = "sqlite";
          # https://docs.gotosocial.org/en/latest/advanced/replicating-sqlite/
          db-sqlite-journal-mode = "WAL";
          db-sqlite-synchronous = "NORMAL";
          media-emoji-local-max-size = "200KiB";
          media-emoji-remote-max-size = "200KiB";
          host = "wimpysworld.social";
          instance-expose-public-timeline = false;
          instance-inject-mastodon-version = true;
          instance-languages = [ "en" ];
          landing-page-user = "martin";
          letsencrypt-enabled = false;
          media-description-max-chars = 1500;
          media-ffmpeg-pool-size = 1;
          media-remote-cache-duration = "14 days";
          port = 8282;
          statuses-max-chars = 1000;
          statuses-media-max-files = 5;
          statuses-poll-max-options = 5;
          statuses-cleanup-remote-older-than = "4 months";
          storage-backend = "s3";
          storage-s3-bucket = "wimpysworld-gotosocial";
          storage-s3-bucket-lookup = "path";
          storage-s3-proxy = false;
          storage-s3-redirect-url = "https://media.wimpysworld.social";
          storage-s3-region = "auto";
          storage-s3-use-ssl = true;
        };
      };
    };

    noughty.backups.sqlite.databases.gotosocial = {
      path = "/var/lib/gotosocial/database.sqlite";
      extraStageScript = ''
        export_tmp="/tmp/gotosocial-export-$$.json"
        rm -f "$export_tmp"
        /run/current-system/sw/bin/gotosocial-admin export --path "$export_tmp"
        mv "$export_tmp" "$STAGE_DIR/export.json"
      '';
    };

    systemd.tmpfiles.rules = [
      "d /mnt/data/gotosocial           0755 gotosocial gotosocial"
      "d /mnt/data/gotosocial/storage   0755 gotosocial gotosocial"
    ];
  })

  # Daily backup of local-only persistent GoToSocial media to R2 and IDrive e2.
  (lib.mkIf (noughtyLib.isHost [ "malak" ]) {
    environment.systemPackages = [
      gotosocial-media-backup
    ];

    sops.templates."gotosocial-media-backup.env" = {
      content = ''
        RCLONE_CONFIG_R2_TYPE=s3
        RCLONE_CONFIG_R2_PROVIDER=Cloudflare
        RCLONE_CONFIG_R2_ACCESS_KEY_ID=${config.sops.placeholder.restic-cf-access-key-id}
        RCLONE_CONFIG_R2_SECRET_ACCESS_KEY=${config.sops.placeholder.restic-cf-secret-access-key}
        RCLONE_CONFIG_R2_ENDPOINT=${config.sops.placeholder.restic-cf-endpoint}
        RCLONE_CONFIG_R2_ACL=private
        RCLONE_CONFIG_IDRIVE_TYPE=s3
        RCLONE_CONFIG_IDRIVE_PROVIDER=IDrive
        RCLONE_CONFIG_IDRIVE_ACCESS_KEY_ID=${config.sops.placeholder.restic-idrive-access-key-id}
        RCLONE_CONFIG_IDRIVE_SECRET_ACCESS_KEY=${config.sops.placeholder.restic-idrive-secret-access-key}
        RCLONE_CONFIG_IDRIVE_ENDPOINT=${config.sops.placeholder.restic-idrive-endpoint}
      '';
      mode = "0400";
      owner = "root";
    };

    systemd.services.gotosocial-media-backup = {
      description = "Copy local-only persistent GoToSocial media to R2 and IDrive e2";
      serviceConfig = {
        EnvironmentFile = config.sops.templates."gotosocial-media-backup.env".path;
        ExecStart = "${gotosocial-media-backup}/bin/gotosocial-media-backup";
        Type = "oneshot";
        User = "root";
      };
    };

    systemd.timers.gotosocial-media-backup = {
      description = "Run daily GoToSocial local-only media backup to R2 and IDrive e2";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = "*-*-* 04:00:00";
        Persistent = true;
        RandomizedDelaySec = "10m";
      };
    };
  })

  # Prepare cognus, the migration target, without touching the live malak host.
  # The GoToSocial database lives on a dedicated volume mounted at
  # /var/lib/gotosocial, so the service must wait for that mount before it
  # starts, or it would write the database to the root disk instead.
  (lib.mkIf (noughtyLib.isHost [ "cognus" ]) {
    systemd.services.gotosocial.unitConfig.RequiresMountsFor = "/var/lib/gotosocial";
  })
]
