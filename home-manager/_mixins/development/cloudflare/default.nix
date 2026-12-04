{
  config,
  lib,
  noughtyLib,
  pkgs,
  ...
}:
let
  inherit (config.noughty) host;
in
lib.mkIf
  (host.is.workstation && noughtyLib.userHasTag "developer" && noughtyLib.isUser [ "martin" ])
  {
    # Prefer standalone TypeScript over Wrangler's bundled copy in the profile.
    home.packages = [
      (lib.lowPrio pkgs.wrangler)
      (pkgs.callPackage ./wrangler {
        accountIdPath = config.sops.secrets.CLOUDFLARE_ACCOUNT_ID.path;
        apiTokenPath = config.sops.secrets.CLOUDFLARE_API_TOKEN.path;
      })
    ];

    # The TOFU_* secrets and CLOUDFLARE_EMAIL_ROUTING feed `just cloudflare-plan`
    # and `just cloudflare-apply`.
    sops.secrets =
      lib.genAttrs
        [
          "CLOUDFLARE_ACCOUNT_ID"
          "CLOUDFLARE_API_TOKEN"
          "CLOUDFLARE_EMAIL_ROUTING"
          "TOFU_R2_ACCESS_KEY_ID"
          "TOFU_R2_SECRET_ACCESS_KEY"
          "TOFU_STATE_PASSPHRASE"
        ]
        (key: {
          inherit key;
          sopsFile = ../../../../secrets/cloudflare.yaml;
          mode = "0400";
        });
  }
