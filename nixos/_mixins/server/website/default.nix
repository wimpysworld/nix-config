{
  config,
  lib,
  noughtyLib,
  ...
}:
let
  username = config.noughty.user.name;
in
lib.mkIf (noughtyLib.isHost [ "malak" ]) {
  services = {
    caddy = {
      # LittleLinks and Vanity URLs
      virtualHosts."wimpysworld.link" = {
        extraConfig = ''
          encode zstd gzip
          root * /mnt/data/www/littlelink
          file_server
          redir /bluesky https://bsky.app/profile/wimpys.world temporary
          redir /discord https://discord.gg/vUsydfP temporary
          redir /facebook https://social.wimpys.world/@martin temporary
          redir /gaming https://www.youtube.com/channel/UC6D0aBP5pnWTGhQAvEmhUNw temporary
          redir /gaming-subscribe https://www.youtube.com/channel/UC6D0aBP5pnWTGhQAvEmhUNw?sub_confirmation=1 temporary
          redir /github https://github.com/wimpysworld/ temporary
          redir /insta https://www.instagram.com/wimpysworld temporary
          redir /instagram https://www.instagram.com/wimpysworld temporary
          redir /kit https://kit.co/wimpysworld temporary
          redir /lbry https://lbry.tv/@WimpysWorld:5 temporary
          redir /linkedin https://www.linkedin.com/in/martinwimpress/ temporary
          redir /mastodon https://fosstodon.org/@wimpy temporary
          redir /patreon https://www.patreon.com/wimpysworld temporary
          redir /social https://social.wimpys.world temporary
          redir /steam https://steamcommunity.com/id/wimpress/ temporary
          redir /telegram https://t.me/WimpysWorld temporary
          redir /tip https://streamelements.com/wimpysworld-2316/tip temporary
          redir /twitch https://www.twitch.tv/WimpysWorld temporary
          redir /twitter https://fosstodon.org/@wimpy temporary
          redir /website https://wimpys.world temporary
          redir /youtube-subscribe https://www.youtube.com/channel/UChpYmMp7EFaxuogUX1eAqyw?sub_confirmation=1 temporary
          redir /youtube https://www.youtube.com/channel/UChpYmMp7EFaxuogUX1eAqyw temporary
          handle_errors {
            redir * https://{http.request.host} temporary
            file_server
          }
        '';
        logFormat = lib.mkDefault ''
          output file /var/log/caddy/littlelink.log
        '';
        serverAliases = [
          "links.wimpys.world"
          "wimpysworld.info"
          "wimpysworld.io"
        ];
      };
      # Strip the www. and redirect to the apex domain
      # https://caddyserver.com/docs/caddyfile/patterns#redirect-www-subdomain
      virtualHosts."www.wimpysworld.link" = {
        extraConfig = ''
          redir https://{labels.1}.{labels.0}{uri} permanent
        '';
        logFormat = lib.mkDefault ''
          output file /var/log/caddy/littlelink.log
        '';
        serverAliases = [
          "www.wimpysworld.info"
          "www.wimpysworld.io"
        ];
      };
    };
  };

  systemd.tmpfiles.rules = [
    "d /mnt/data/www/littlelink 0755 ${username} users"
  ];
}
