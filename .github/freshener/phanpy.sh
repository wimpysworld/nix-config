#!/usr/bin/env bash
# Update phanpy from the latest stable GitHub release. Only date tags such as
# `2026.11.30.d173716` count. The package installs the prebuilt release asset
# `phanpy-dist.tar.gz`.
set -euo pipefail

PKG_NIX="pkgs/phanpy/default.nix"

current=$(awk '/^  version = "/ { sub(/^  version = "/, ""); sub(/".*/, ""); print; exit }' "$PKG_NIX")
latest=$(curl -fsSL "https://api.github.com/repos/cheeaun/phanpy/releases?per_page=30" |
	jq -r '[.[] | select(.draft == false and .prerelease == false and (.tag_name | test("^[0-9]{4}\\.[0-9]{2}\\.[0-9]{2}\\.[0-9a-f]+$")))][0].tag_name')

if [[ -z "$current" ]]; then
	echo "❌ Could not determine current phanpy version"
	exit 1
fi
if [[ -z "$latest" || "$latest" == "null" ]]; then
	echo "❌ Could not determine latest phanpy version"
	exit 1
fi

echo "Current phanpy: ${current}"
echo "Latest phanpy:  ${latest}"

if [[ "$current" == "$latest" ]]; then
	echo "✅ phanpy is up to date"
	echo "updated=false" >>"$GITHUB_OUTPUT"
	exit 0
fi

nix run nixpkgs#nix-update -- --flake phanpy --version "$latest" --build

echo "✅ Updated ${PKG_NIX}"
git diff "$PKG_NIX"

{
	echo "updated=true"
	echo "version=${latest}"
	echo "files=${PKG_NIX}"
} >>"$GITHUB_OUTPUT"
