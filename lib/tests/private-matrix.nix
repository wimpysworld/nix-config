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
  service = config.systemd.services.private-matrix-bootstrap;
  checkHome =
    host:
    let
      home = homeConfigurations."martin@${host}".config;
      secret = home.sops.secrets.MATRIX_PASSWORD;
    in
    assert secret.sopsFile == config.sops.secrets.${secret.key}.sopsFile;
    assert !(home.sops.secrets ? MATRIX_REGISTRATION_SHARED_SECRET);
    true;
in
assert builtins.all checkHome [
  "skrye"
  "zannah"
  "traya"
];
assert lib.elem "tuwunel.service" service.requires;
assert lib.elem "tuwunel.service" service.after;
assert lib.elem "tuwunel.service" service.partOf;
pkgs.runCommand "private-matrix"
  {
    bootstrapTests = atrius.pkgs.private-matrix-bootstrap.tests;
  }
  ''
    test -e "$bootstrapTests"
    ${lib.getExe config.services.caddy.package} adapt --adapter caddyfile \
      --config ${config.services.caddy.configFile} > /dev/null
    touch "$out"
  ''
