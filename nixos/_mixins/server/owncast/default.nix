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
  # The public site reaches Owncast through a Cloudflare tunnel, whose ingress
  # rules live in cloudflare/tofu/tunnels.tf.
  services = {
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
