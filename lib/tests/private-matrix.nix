# Run by checks.x86_64-linux.private-matrix. Check deployment wiring and API side effects.
{
  lib,
  pkgs,
  nixosConfigurations,
  homeConfigurations,
}:
let
  inherit (nixosConfigurations) atrius;
  inherit (atrius) config;
  disabled =
    (atrius.extendModules {
      modules = [ { services.privateMatrix.enable = lib.mkForce false; } ];
    }).config;
  service = config.systemd.services.private-matrix-bootstrap;
  caddyExtraConfig = config.services.caddy.virtualHosts."matrix.wimpys.world".extraConfig;
  registrationSecret = "MATRIX_REGISTRATION_SHARED_SECRET";
  checkHome =
    host:
    let
      home = homeConfigurations."martin@${host}".config;
      agent = host;
      matrix = home.agentic.moltis.matrix;
      channel = home.agentic.moltis.settings.channels.matrix."matrix-${agent}";
      hooks = home.agentic.moltis.settings.hooks.hooks;
      hookCmd = (builtins.head hooks).command;
      agentsMd = builtins.readFile ../../home-manager/_mixins/agentic/moltis/AGENTS.md;
      secret = home.sops.secrets.MATRIX_PASSWORD;
    in
    assert matrix.enable;
    assert channel.room_allowlist == [ matrix.roomId ];
    assert !channel.reply_to_message;
    assert channel.mention_mode == "mention";
    assert channel.device_id == "MOLTIS_${lib.toUpper agent}";
    assert channel.operators == [ "@martin:matrix.wimpys.world" ];
    assert channel.private_instance;
    assert
      channel.user_allowlist == [
        "@martin:matrix.wimpys.world"
        "@skrye:matrix.wimpys.world"
        "@zannah:matrix.wimpys.world"
        "@traya:matrix.wimpys.world"
      ];
    assert builtins.length hooks == 1;
    assert (builtins.head hooks).name == "matrix-council-context";
    assert
      (builtins.head hooks).events == [
        "BeforeLLMCall"
        "BeforeToolCall"
      ];
    assert lib.hasInfix
      "Keep Telegram direct messages, Matrix direct messages, and Matrix group chats (`!the-cauldron:matrix.wimpys.world`) text-only by default. Send a voice note only when Martin explicitly asks for one."
      agentsMd;
    assert lib.hasInfix
      "write agent display names (`Skrye`, `Traya`, `Zannah`) in prose and inline code spans"
      agentsMd;
    assert secret.sopsFile == config.sops.secrets.${secret.key}.sopsFile;
    assert !(home.sops.secrets ? MATRIX_REGISTRATION_SHARED_SECRET);
    {
      deviceId = channel.device_id;
      inherit hookCmd;
    };
  checkedHomes = map checkHome [
    "skrye"
    "zannah"
    "traya"
  ];
  devices = map (h: h.deviceId) checkedHomes;
  skryeHook = (builtins.head checkedHomes).hookCmd;
in
assert config.services.privateMatrix.enable;
assert
  config.services.matrix-tuwunel.settings.global.well_known == {
    client = "https://matrix.wimpys.world";
    support_email = "kneel@darth.cc";
    support_mxid = "@martin:matrix.wimpys.world";
    support_role = "m.role.admin";
    support_page = "https://github.com/the-cauldron";
  };
assert builtins.all (a: a.assertion) config.assertions;
assert !(disabled.systemd.services ? private-matrix-bootstrap);
assert !(disabled.sops.secrets ? MATRIX_REGISTRATION_SHARED_SECRET);
assert lib.elem "tuwunel.service" service.requires;
assert lib.elem "tuwunel.service" service.after;
assert lib.elem "tuwunel.service" service.partOf;
assert
  config.systemd.services.tuwunel.serviceConfig.LoadCredential == [
    "${registrationSecret}:${config.sops.secrets.${registrationSecret}.path}"
  ];
assert builtins.length (lib.unique devices) == builtins.length devices;
assert lib.hasInfix "@matrix path /_matrix/* /_tuwunel/* /.well-known/matrix/*" caddyExtraConfig;
assert lib.hasInfix "file_server" caddyExtraConfig;
pkgs.runCommand "private-matrix"
  {
    bootstrapTests = atrius.pkgs.private-matrix-bootstrap.tests;
    avatars = atrius.pkgs.private-matrix-bootstrap.avatars;
    indexHtml = ../../nixos/_mixins/server/private-matrix/index.html;
    cauldronCss = ../../nixos/_mixins/server/private-matrix/cauldron.css;
    cauldronJs = ../../nixos/_mixins/server/private-matrix/cauldron.js;
    companionPy = ../../home-manager/_mixins/agentic/moltis/matrix-companion/companion.py;
    inherit skryeHook;
  }
  ''
    test -e "$bootstrapTests"
    test -s "$indexHtml"
    test -s "$cauldronCss"
    test -s "$cauldronJs"
    test -s "$avatars/the-cauldron.jpg"
    test -s "$avatars/conduit.png"
    test -s "$avatars/admins.png"
    test -s "$avatars/traya.jpg"
    test -s "$avatars/skrye.jpg"
    test -s "$avatars/zannah.jpg"
    test -s "$avatars/martin.png"
    grep -q '/mu.min.css' "$indexHtml"
    grep -q '/cauldron.css' "$indexHtml"
    grep -q '/cauldron.js' "$indexHtml"
    grep -q 'kneel@darth.cc' "$indexHtml"
    grep -q 'Holocron' "$indexHtml"
    grep -q '/_matrix/client/versions' "$cauldronJs"
    grep -q '/_tuwunel/server_version' "$cauldronJs"
    grep -q '/_matrix/client/v3/login' "$cauldronJs"
    grep -q '/.well-known/matrix/client' "$cauldronJs"
    grep -q '/.well-known/matrix/support' "$cauldronJs"
    grep -q '/_matrix/federation/v1/version' "$cauldronJs"
    grep -q 'is_conversational_room_message' "$skryeHook"
    grep -q 'Keep this Matrix group chat and Telegram direct messages text-only unless Martin explicitly asks for a voice note' "$companionPy"
    ${lib.getExe config.services.caddy.package} adapt --adapter caddyfile \
      --config ${config.services.caddy.configFile} > /dev/null
    touch "$out"
  ''
