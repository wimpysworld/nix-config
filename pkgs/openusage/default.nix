{
  lib,
  stdenvNoCC,
  fetchurl,
  autoPatchelfHook,
  glibc,
  versionCheckHook,
  writableTmpDirAsHomeHook,
}:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "openusage";
  version = "0.27.0";

  src =
    finalAttrs.passthru.sources.${stdenvNoCC.hostPlatform.system}
      or (throw "openusage: no binary available for ${stdenvNoCC.hostPlatform.system}");

  strictDeps = true;
  sourceRoot =
    if stdenvNoCC.hostPlatform.isDarwin then
      "openusage_${finalAttrs.version}_darwin_${
        if stdenvNoCC.hostPlatform.isAarch64 then "arm64" else "amd64"
      }"
    else
      ".";

  nativeBuildInputs = [
    writableTmpDirAsHomeHook
  ]
  ++ lib.optional stdenvNoCC.hostPlatform.isLinux autoPatchelfHook;
  buildInputs = lib.optional stdenvNoCC.hostPlatform.isLinux glibc;

  installPhase = ''
    runHook preInstall
    install -Dm0755 openusage "$out/bin/openusage"
    install -Dm0644 LICENSE "$out/share/licenses/openusage/LICENSE"
    runHook postInstall
  '';

  doInstallCheck = stdenvNoCC.buildPlatform.canExecute stdenvNoCC.hostPlatform;
  nativeInstallCheckInputs = [ versionCheckHook ];
  versionCheckKeepEnvironment = [ "HOME" ];
  versionCheckProgramArg = "--version";

  passthru.sources =
    let
      base = "https://github.com/janekbaraniewski/openusage/releases/download/v${finalAttrs.version}";
    in
    {
      x86_64-linux = fetchurl {
        url = "${base}/openusage_${finalAttrs.version}_linux_amd64.tar.gz";
        hash = "sha256-g10MOX4fOnMYIn2x/n3X44v/1cSycZxCgMARkN0mInw=";
      };
      aarch64-linux = fetchurl {
        url = "${base}/openusage_${finalAttrs.version}_linux_arm64.tar.gz";
        hash = "sha256-dqw2Gpueonn7Hmlz4oIwEon2eq66TQXku9prd5zYV+4=";
      };
      x86_64-darwin = fetchurl {
        url = "${base}/openusage_${finalAttrs.version}_darwin_amd64.tar.gz";
        hash = "sha256-Px71GVcHn8Z9mo5OSegHCqO1CvDgNB9pErzGf+KBgR0=";
      };
      aarch64-darwin = fetchurl {
        url = "${base}/openusage_${finalAttrs.version}_darwin_arm64.tar.gz";
        hash = "sha256-bYYeMx5LrusNctzJ1Hbv5nbTdrpgfluXuuTZz1tSoRw=";
      };
    };

  meta = {
    description = "Terminal dashboard for AI coding tool usage and spend";
    homepage = "https://github.com/janekbaraniewski/openusage";
    downloadPage = "https://github.com/janekbaraniewski/openusage/releases";
    license = lib.licenses.mit;
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
    maintainers = with lib.maintainers; [ flexiondotorg ];
    mainProgram = "openusage";
    platforms = lib.attrNames finalAttrs.passthru.sources;
  };
})
