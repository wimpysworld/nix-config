# Gate: the flake check checks.x86_64-linux.reframe runs this test.
{
  flake,
  homeFlake,
  lib,
}:
let
  targetNames = [
    "skrye"
    "zannah"
  ];
  untaggedNames = [
    "bane"
    "ravi"
    "tanis"
  ];

  configFor = name: flake.nixosConfigurations.${name}.config;
  homeConfigFor = name: homeFlake.homeConfigurations."martin@${name}".config;
  hasLine = line: text: builtins.elem line (lib.splitString "\n" text);
  indexOf = needle: text: builtins.stringLength (builtins.head (lib.splitString needle text));

  targetPasses =
    name:
    let
      config = configFor name;
      reframeConfig = config.sops.templates.reframe-main.content;
      passwordLines = lib.filter (lib.hasPrefix "password=") (lib.splitString "\n" reframeConfig);
      secret = config.sops.secrets.reframe-password;
      template = config.sops.templates.reframe-main;
      websockify = config.systemd.services.reframe-websockify;
      websockifyConfig = websockify.serviceConfig;
      caddyConfig =
        config.services.caddy.virtualHosts."${name}.${config.noughty.network.tailNet}".extraConfig;
    in
    lib.all (value: value) [
      (builtins.elem "reframe" config.noughty.host.tags)
      config.services.reframe.enable
      (config.services.reframe.configs == { })
      (builtins.elem "uinput" config.boot.kernelModules)
      (builtins.elem "reframe" config.users.users.martin.extraGroups)

      (hasLine "ip=127.0.0.1" reframeConfig)
      (hasLine "port=5933" reframeConfig)
      (lib.length passwordLines == 1)
      (lib.hasPrefix "password=<SOPS:" (builtins.head passwordLines))
      (lib.hasSuffix ":PLACEHOLDER>" (builtins.head passwordLines))

      config.sops.useSystemdActivation
      (lib.hasSuffix "/secrets/reframe.yaml" (toString secret.sopsFile))
      (secret.key == "password")
      (secret.owner == "root")
      (secret.group == "root")
      (secret.mode == "0400")
      (template.path == "/etc/reframe/main.conf")
      (template.owner == "reframe")
      (template.group == "root")
      (template.mode == "0440")

      (builtins.elem "reframe-server@main.service" websockify.after)
      (builtins.elem "reframe-server@main.service" websockify.requires)
      (lib.hasSuffix "websockify 127.0.0.1:5900 127.0.0.1:5933" websockifyConfig.ExecStart)
      (websockifyConfig.RestrictAddressFamilies == [ "AF_INET" ])
      (websockifyConfig.IPAddressDeny == "any")
      (websockifyConfig.IPAddressAllow == "localhost")

      config.services.tailscale.enable
      (lib.hasInfix "not remote_ip 100.64.0.0/10 fd7a:115c:a1e0::/48" caddyConfig)
      (lib.hasInfix "respond @notTailscale 403" caddyConfig)
      (lib.hasInfix "reverse_proxy 127.0.0.1:5900" caddyConfig)
      (lib.hasInfix "handle /novnc/websockify" caddyConfig)
      (lib.hasInfix "handle_path /novnc/*" caddyConfig)
      (indexOf "respond @notTailscale 403" caddyConfig < indexOf "redir /novnc " caddyConfig)
      (indexOf "respond @notTailscale 403" caddyConfig < indexOf "redir /syncthing " caddyConfig)
      (indexOf "redir /novnc " caddyConfig < indexOf "handle /novnc/websockify" caddyConfig)
      (indexOf "handle /novnc/websockify" caddyConfig < indexOf "handle_path /novnc/*" caddyConfig)
    ];

  sessionPasses = name: (homeConfigFor name).systemd.user.services ? reframe-session;

  untaggedPasses =
    name:
    let
      config = configFor name;
      homeConfig = homeConfigFor name;
      # A host without a tailnet Caddy site cannot route /novnc.
      caddyConfig =
        config.services.caddy.virtualHosts."${name}.${config.noughty.network.tailNet}".extraConfig or "";
    in
    lib.all (value: value) [
      (!(builtins.elem "reframe" config.noughty.host.tags))
      (!config.services.reframe.enable)
      (!(builtins.elem "reframe" config.users.users.martin.extraGroups))
      (!(config.sops.secrets ? reframe-password))
      (!(config.sops.templates ? reframe-main))
      (!(config.systemd.services ? "reframe-server@main"))
      (!(config.systemd.services ? reframe-websockify))
      (!(homeConfig.systemd.user.services ? reframe-session))
      (!(lib.hasInfix "/novnc" caddyConfig))
    ];

  reframePackage = (configFor "skrye").services.reframe.package;
  autostartCheck = flake.nixosConfigurations.skrye.pkgs.runCommand "reframe-no-autostart" { } ''
    test ! -e ${reframePackage}/etc/xdg/autostart/reframe-session.desktop
    grep -qx 'User=reframe' ${reframePackage}/lib/systemd/system/reframe-server@.service
    ! grep -q '^User=' ${reframePackage}/lib/systemd/system/reframe-streamer@.service
    ! grep -Eq 'CAP_DAC_OVERRIDE|CAP_DAC_READ_SEARCH' ${reframePackage}/lib/systemd/system/reframe-streamer@.service
    touch "$out"
  '';
in
assert lib.all targetPasses targetNames;
assert lib.all sessionPasses targetNames;
assert lib.all untaggedPasses untaggedNames;
autostartCheck
