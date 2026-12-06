# Upstream go.mod requires Go 1.27, newer than the default `go` in Nixpkgs.
{
  lib,
  buildGo127Module,
  fetchFromGitHub,
}:

buildGo127Module (finalAttrs: {
  pname = "go-linear";
  version = "2.6.0";

  src = fetchFromGitHub {
    owner = "chainguard-sandbox";
    repo = "go-linear";
    tag = "v${finalAttrs.version}";
    hash = "sha256-Fa7aWlL1UyaH++GCd7H0qcHZt7cjeMWlHm8kLGiGMgw=";
  };

  vendorHash = "sha256-XhrCcI/kScM0SJKn2ghfZC91Uut61Ylg9zZ4MsEeWNM=";

  subPackages = [ "cmd/linear" ];

  ldflags = [
    "-s"
    "-w"
    "-X github.com/chainguard-sandbox/go-linear/v2/pkg/linear.Version=v${finalAttrs.version}"
  ];

  # Install as go-linear, as upstream releases do, to avoid a clash with the
  # Linear desktop application.
  postInstall = ''
    mv "$out/bin/linear" "$out/bin/go-linear"
  '';

  meta = {
    description = "CLI and Go SDK for Linear";
    homepage = "https://github.com/chainguard-sandbox/go-linear";
    changelog = "https://github.com/chainguard-sandbox/go-linear/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.asl20;
    mainProgram = "go-linear";
    platforms = lib.platforms.linux ++ lib.platforms.darwin;
  };
})
