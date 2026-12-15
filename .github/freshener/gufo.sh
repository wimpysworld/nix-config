#!/usr/bin/env bash
# Update Gufo to the latest stable release tag when its build is in Cachix.
set -euo pipefail

REPO="gufo-org/gufo"
CACHE="https://gufo.cachix.org"

current=$(awk -F/ '/gufo.url = "github:gufo-org\/gufo\// { sub(/";$/, "", $NF); print $NF }' flake.nix)
if [[ -z "$current" ]]; then
  echo "❌ Could not determine current Gufo release"
  exit 1
fi

latest=$(curl -fsSL "https://api.github.com/repos/${REPO}/releases/latest" \
  | jq -er 'select(.draft == false and .prerelease == false) | .tag_name | select(test("^v[0-9]+\\.[0-9]+\\.[0-9]+$"))')

echo "Current Gufo: ${current}"
echo "Latest Gufo:  ${latest}"

if [[ "$current" == "$latest" ]]; then
  echo "✅ Gufo is up to date"
  echo "updated=false" >> "$GITHUB_OUTPUT"
  exit 0
fi

# Check the same output that the hosts use before changing either flake file.
out=$(nix eval --raw "github:${REPO}/${latest}#packages.x86_64-linux.default.outPath")
hash=$(basename "$out")
hash=${hash%%-*}
status=$(curl -s -o /dev/null -w '%{http_code}' "${CACHE}/${hash}.narinfo")
if [[ "$status" != "200" ]]; then
  echo "⏭️  ${out} is not in ${CACHE} (HTTP ${status}); skipping the update"
  echo "updated=false" >> "$GITHUB_OUTPUT"
  exit 0
fi

perl -0pi -e 's#gufo\.url = "github:gufo-org/gufo/[^"]+";#gufo.url = "github:gufo-org/gufo/'"$latest"'";#' flake.nix
nix flake update gufo

git diff -- flake.nix flake.lock

{
  echo "updated=true"
  echo "version=${latest}"
  echo "files=flake.nix flake.lock"
  echo "note=Moves Gufo from ${current} to ${latest}. The default build for this tag is in ${CACHE}. Review before merging."
  echo "automerge=false"
} >> "$GITHUB_OUTPUT"
