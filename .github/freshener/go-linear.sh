#!/usr/bin/env bash
# Update go-linear from the latest stable GitHub release.
#
# nix-update refreshes both the source hash and vendorHash, and --build fails
# the job when a release needs a Go newer than buildGo127Module provides.
set -euo pipefail

PKG_NIX="pkgs/go-linear/default.nix"

current=$(awk '/^  version = "/ { sub(/^  version = "/, ""); sub(/".*/, ""); print; exit }' "$PKG_NIX")
latest=$(curl -fsSL "https://api.github.com/repos/chainguard-sandbox/go-linear/releases/latest" |
	jq -r '.tag_name' |
	sed 's/^v//')

if [[ -z "$current" ]]; then
	echo "❌ Could not determine current go-linear version"
	exit 1
fi
# The version reaches Nix source, so accept only digits and dots.
if [[ ! "$latest" =~ ^[0-9]+(\.[0-9]+)+$ ]]; then
	echo "❌ Could not determine latest go-linear version"
	exit 1
fi

echo "Current go-linear: ${current}"
echo "Latest go-linear:  ${latest}"

if [[ "$current" == "$latest" ]]; then
	echo "✅ go-linear is up to date"
	echo "updated=false" >>"$GITHUB_OUTPUT"
	exit 0
fi

nix run nixpkgs#nix-update -- --flake go-linear --version "$latest" --build

echo "✅ Updated ${PKG_NIX}"
git diff "$PKG_NIX"

{
	echo "updated=true"
	echo "version=${latest}"
	echo "files=${PKG_NIX}"
} >>"$GITHUB_OUTPUT"
