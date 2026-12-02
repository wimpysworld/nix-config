#!/usr/bin/env bash
# Update modern-web-guidance from the latest npm release, and warn when the
# upstream SKILL.md changed, because the adapted skill in the assistants tree
# describes the CLI at the pinned version.
set -euo pipefail

PKG_NIX="pkgs/modern-web-guidance/default.nix"
PROVENANCE="home-manager/_mixins/agentic/assistants/skills/modern-web-guidance/provenance.json"
SKILL_PATH="skills/modern-web-guidance/SKILL.md"

current=$(awk '/^  version = "/ { sub(/^  version = "/, ""); sub(/".*/, ""); print; exit }' "$PKG_NIX")
latest=$(curl -fsSL "https://registry.npmjs.org/modern-web-guidance/latest" | jq -r '.version')

if [[ -z "$current" ]]; then
	echo "❌ Could not determine current modern-web-guidance version"
	exit 1
fi
if [[ -z "$latest" || "$latest" == "null" ]]; then
	echo "❌ Could not determine latest modern-web-guidance version"
	exit 1
fi

echo "Current modern-web-guidance: ${current}"
echo "Latest modern-web-guidance:  ${latest}"

if [[ "$current" == "$latest" ]]; then
	echo "✅ modern-web-guidance is up to date"
	echo "updated=false" >>"$GITHUB_OUTPUT"
	exit 0
fi

nix run nixpkgs#nix-update -- --flake modern-web-guidance --version "$latest" --build

echo "✅ Updated ${PKG_NIX}"
git diff "$PKG_NIX"

# Compare the new upstream SKILL.md with the hash that the adapted skill
# recorded. A difference still opens the pull request, but with a note and
# with auto-merge off, so that someone reviews the adapted skill first.
out=$(nix build --no-link --print-out-paths .#modern-web-guidance)
recorded=$(jq -r --arg p "$SKILL_PATH" '.[] | select(.source_path == $p) | .sha256' "$PROVENANCE")
upstream=$(sha256sum "${out}/lib/modern-web-guidance/${SKILL_PATH}" | cut -d' ' -f1)
drift=""
if [[ "$upstream" != "$recorded" ]]; then
	drift="Upstream ${SKILL_PATH} changed in ${latest}. Review the adapted skill against it and update ${PROVENANCE} before merging."
	echo "::warning title=modern-web-guidance skill drift::${drift}"
else
	echo "✅ Upstream ${SKILL_PATH} is unchanged"
fi

{
	echo "updated=true"
	echo "version=${latest}"
	echo "files=${PKG_NIX}"
	if [[ -n "$drift" ]]; then
		echo "note=${drift}"
		echo "automerge=false"
	fi
} >>"$GITHUB_OUTPUT"
