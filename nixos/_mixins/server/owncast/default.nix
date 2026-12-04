{
  config,
  lib,
  noughtyLib,
  pkgs,
  ...
}:
lib.mkIf (noughtyLib.hostHasTag "owncast") {
  environment = {
    shellAliases = {
      owncast-log = "journalctl _SYSTEMD_UNIT=owncast.service";
    };
    systemPackages = with pkgs; [
      owncast
    ];
  };
  noughty.backups.sqlite.databases.owncast = {
    path = "/var/lib/owncast/data/owncast.db";
    # The uploaded logo and emoji live outside the database, so stage them
    # alongside the snapshot for Restic.
    extraStageScript = ''
      for asset in /var/lib/owncast/data/emoji /var/lib/owncast/data/logo.*; do
        if [ -e "$asset" ] && ! cp -a "$asset" "$STAGE_DIR/"; then
          echo "WARNING: could not copy $asset; continuing without it" >&2
        fi
      done
    '';
  };
  services = {
    caddy = lib.mkIf config.services.owncast.enable {
      # Reverse proxy to the Owncast instance
      virtualHosts."wimpysworld.live" = {
        extraConfig = ''
          encode zstd gzip
          reverse_proxy ${config.services.owncast.listen}:${toString config.services.owncast.port}
        '';
        logFormat = lib.mkDefault ''
          output file /var/log/caddy/owncast.log
        '';
        serverAliases = [
          "origin.wimpysworld.live"
        ];
      };
      # Strip the www. and redirect to the apex domain
      virtualHosts."www.wimpysworld.live" = {
        extraConfig = ''
          redir https://{labels.1}.{labels.0}{uri} permanent
        '';
        logFormat = lib.mkDefault ''
          output file /var/log/caddy/owncast.log
        '';
      };
    };
    geoipupdate = {
      inherit (config.services.owncast) enable;
      settings = {
        AccountID = 1087490;
        EditionIDs = [
          "GeoLite2-City"
        ];
        LicenseKey = {
          _secret = "${config.sops.secrets.maxmind_key.path}";
        };
      };
    };
    owncast = {
      enable = true;
      listen = "127.0.0.1";
      openFirewall = true;
      port = 8383;
    };
  };

  sops = {
    secrets = {
      maxmind_key = {
        group = "root";
        mode = "0644";
        owner = "root";
        path = "/var/lib/GeoIP/license.key";
        sopsFile = ../../../../secrets/maxmind.yaml;
      };
    };
  };

  systemd.tmpfiles.rules = [
    # Create the directory for the shader cache required by VA-API on AMD
    "d /var/empty/.cache 0777 nobody users"
  ]
  ++ lib.optionals config.services.geoipupdate.enable [
    # https://owncast.online/docs/viewers/
    "L+ ${config.services.owncast.dataDir}/data/GeoLite2-City.mmdb - - - - ${config.services.geoipupdate.settings.DatabaseDirectory}/GeoLite2-City.mmdb"
  ];
}
