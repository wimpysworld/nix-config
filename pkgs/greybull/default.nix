{
  fetchurl,
  lib,
  makeWrapper,
  nodejs_24,
  stdenvNoCC,
}:
let
  # The CLI's only runtime dependency, which itself has none.
  commander = fetchurl {
    url = "https://registry.npmjs.org/commander/-/commander-15.1.0.tgz";
    hash = "sha256-MI8WoyT20MiJwaOIhYho2E4bTrTiv4VsqgAfAcHFW98=";
  };
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "greybull";
  version = "0.5.0";

  src = fetchurl {
    url = "https://registry.npmjs.org/greybull/-/greybull-${finalAttrs.version}.tgz";
    hash = "sha256-a2ztjdJFz8OCZitsCoTVtawnICUUAmgDPtasInpXjt0=";
  };

  nativeBuildInputs = [ makeWrapper ];

  installPhase = ''
    runHook preInstall
    lib=$out/lib/node_modules/greybull
    mkdir -p $lib/node_modules/commander
    cp -r dist package.json AGENTS.md $lib/
    tar -xzf ${commander} -C $lib/node_modules/commander --strip-components=1
    makeWrapper ${lib.getExe nodejs_24} $out/bin/greybull --add-flags $lib/dist/index.js
    runHook postInstall
  '';

  meta = {
    description = "Command-line tool for Greybull compute, DNS, domains, and apps";
    homepage = "https://greybull.cloud/docs/cli";
    license = lib.licenses.mit;
    mainProgram = "greybull";
    platforms = lib.platforms.unix;
  };
})
