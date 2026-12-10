#!/usr/bin/env bash
# Update the Gufo flake input when upstream has pushed the new build to its Cachix cache.
set -euo pipefail

REPO="gufo-org/gufo"
CACHE="https://gufo.cachix.org"

locked_rev() {
  jq -r '.nodes[.nodes.root.inputs.gufo].locked.rev // empty' flake.lock
}

current=$(locked_rev)
if [[ -z "$current" ]]; then
  echo "❌ Could not determine current Gufo revision"
  exit 1
fi

nix flake update gufo
latest=$(locked_rev)

echo "Current Gufo: ${current}"
echo "Latest Gufo:  ${latest}"

if [[ "$current" == "$latest" ]]; then
  echo "✅ Gufo is up to date"
  echo "updated=false" >> "$GITHUB_OUTPUT"
  exit 0
fi

# Hold the update until the cache serves the new build, so hosts never compile Gufo locally.
out=$(nix eval --raw "github:${REPO}/${latest}#packages.x86_64-linux.default.outPath")
hash=$(basename "$out")
hash=${hash%%-*}
status=$(curl -s -o /dev/null -w '%{http_code}' "${CACHE}/${hash}.narinfo")
if [[ "$status" != "200" ]]; then
  echo "⏭️  ${out} is not in ${CACHE} (HTTP ${status}); discarding the update"
  git checkout -- flake.lock
  echo "updated=false" >> "$GITHUB_OUTPUT"
  exit 0
fi

tag=$(curl -fsSL "https://api.github.com/repos/${REPO}/tags?per_page=100" \
  | jq -r --arg rev "$latest" 'first(.[] | select(.commit.sha == $rev) | .name) // empty')
version=${tag:-${latest:0:7}}

git diff flake.lock

{
  echo "updated=true"
  echo "version=${version}"
  echo "files=flake.lock"
  echo "note=Moves gufo from ${current} to ${latest}${tag:+ (${tag})}. The build is in ${CACHE}. Review before merging."
  echo "automerge=false"
} >> "$GITHUB_OUTPUT"
