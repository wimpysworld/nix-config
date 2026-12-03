{
  fetchurl,
  lib,
  stdenvNoCC,
}:
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "phanpy";
  version = "2026.11.30.d173716";

  src = fetchurl {
    url = "https://github.com/cheeaun/phanpy/releases/download/${finalAttrs.version}/phanpy-dist.tar.gz";
    hash = "sha256-nTHdpsudmjpIp1zXaXI/iTEyqC8zsFhQCb6sI/DcXsY=";
  };

  # The tarball has no top-level directory, so extract it straight into $out.
  dontUnpack = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out
    tar -xzf $src -C $out
    runHook postInstall
  '';

  meta = {
    description = "Minimalistic opinionated Mastodon web client";
    homepage = "https://github.com/cheeaun/phanpy";
    changelog = "https://github.com/cheeaun/phanpy/releases/tag/${finalAttrs.version}";
    license = lib.licenses.mit;
    platforms = lib.platforms.all;
  };
})
