# Activation shell code that sets `work_repositories` to a JSON array of the
# Git repositories directly under ~/Chainguard. The Claude Code, Codex, and
# Antigravity trust steps read it, so the repository names stay out of this
# configuration and a new clone is trusted at the next activation. The array
# is empty when the directory does not exist or the search fails, because
# Home Manager runs activation with `set -eu -o pipefail`.
{ config, pkgs }:
let
  workDir = "${config.home.homeDirectory}/Chainguard";
in
''
  work_repositories='[]'
  if [[ -d ${pkgs.lib.escapeShellArg workDir} ]]; then
    work_repositories="$(
      ${pkgs.findutils}/bin/find ${pkgs.lib.escapeShellArg workDir} \
        -mindepth 2 -maxdepth 2 -name .git -printf '%h\n' 2>/dev/null |
        ${pkgs.lib.getExe pkgs.jq} -Rsc 'split("\n") | map(select(length > 0)) | sort'
    )" || work_repositories='[]'
  fi
''
