# Modern Web Guidance CLI from the npm registry tarball. The package has no npm
# dependencies, so it needs no lock file or node_modules.
{
  fetchurl,
  lib,
  makeWrapper,
  nodejs,
  stdenvNoCC,
}:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "modern-web-guidance";
  version = "1.0.4";

  src = fetchurl {
    url = "https://registry.npmjs.org/modern-web-guidance/-/modern-web-guidance-${finalAttrs.version}.tgz";
    hash = "sha256-D3KNLsgfz22c8r1t9g8fO+nwDpcshfIj7F61RU6HcuY=";
  };

  nativeBuildInputs = [ makeWrapper ];

  dontConfigure = true;
  dontBuild = true;

  # The CLI reads its version from package.json two levels above the script,
  # so the whole tarball layout is kept. DISABLE_TELEMETRY stops the detached
  # watchdog process that sends search queries and guide IDs to Google.
  installPhase = ''
    runHook preInstall

    mkdir -p "$out/lib/modern-web-guidance"
    cp -r . "$out/lib/modern-web-guidance"
    makeWrapper ${lib.getExe nodejs} "$out/bin/modern-web-guidance" \
      --add-flags "$out/lib/modern-web-guidance/skills/modern-web-guidance/modern-web.mjs" \
      --set DISABLE_TELEMETRY 1

    runHook postInstall
  '';

  meta = {
    description = "Search and retrieve Google Chrome guidance on modern web platform features";
    homepage = "https://developer.chrome.com/docs/modern-web-guidance";
    license = lib.licenses.asl20;
    mainProgram = "modern-web-guidance";
  };
})
