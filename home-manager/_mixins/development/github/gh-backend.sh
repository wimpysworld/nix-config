# shellcheck shell=bash
# gh-backend: run the real gh for the dispatcher and the GitHub helpers.
#
# gh prints a multi-line `gh event listen` hint on stderr after pull request
# commands when it detects a coding agent from the environment, and it has no
# setting to turn the hint off. Fenced agents often capture stderr together
# with stdout, so the hint corrupts captured URLs and JSON. Inside Fence, gh
# runs without the variables that it reads to detect Claude Code, Codex,
# OpenCode, Antigravity, and Pi. The names follow `internal/agents/detect.go`
# in gh.

: "${GH_BACKEND_GH:?GH_BACKEND_GH must name the real gh binary}"

if [[ ${FENCE_SANDBOX:-0} == 1 ]]; then
	unset AI_AGENT ANTIGRAVITY_AGENT CLAUDECODE CLAUDE_CODE CODEX_CI CODEX_SANDBOX CODEX_THREAD_ID OPENCODE

	# gh detects Pi from a `/.pi/agent` segment in PATH.
	IFS=: read -ra path_entries <<<"${PATH}"
	kept_entries=()
	for entry in "${path_entries[@]}"; do
		[[ ${entry} == */.pi/agent* ]] || kept_entries+=("${entry}")
	done
	PATH=$(
		IFS=:
		printf '%s' "${kept_entries[*]}"
	)
	export PATH

	# gh turns its spinner off for a detected agent, so keep it off.
	export GH_SPINNER_DISABLED=1
fi

exec -a "$0" "${GH_BACKEND_GH}" "$@"
