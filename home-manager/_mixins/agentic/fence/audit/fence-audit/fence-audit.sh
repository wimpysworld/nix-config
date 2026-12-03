# shellcheck shell=bash
# fence-audit: start one agent through its unchanged fenced wrapper with the
# Fence audit as the first prompt. The wrapper inherits this script's
# environment as is, so the helpers here are called by store path rather than
# added to PATH.

usage() {
	printf 'Usage: fence-audit <claude|codex|opencode|pi|agy>\n' >&2
	exit 64
}

(($# == 1)) || usage
agent=$1
case $agent in
claude | codex | opencode | pi | agy) ;;
*) usage ;;
esac

if [[ ${FENCE_SANDBOX:-0} == 1 ]]; then
	printf 'fence-audit: refusing to run inside Fence. A fenced wrapper started here reuses this sandbox, so the audit would not match a real launch. Run fence-audit from a host terminal or a Herdr pane.\n' >&2
	exit 1
fi

wrapper="$agent-fenced"
if ! command -v "$wrapper" >/dev/null; then
	printf 'fence-audit: %s is not on PATH\n' "$wrapper" >&2
	exit 1
fi

fixture="$HOME/Development/flexiondotorg/fence-audit-fixture-$agent"
if [[ -e $fixture ]]; then
	# Reset only the fixture clone to the remote main branch.
	"$GIT" -C "$fixture" fetch --prune origin
	"$GIT" -C "$fixture" checkout -q main
	"$GIT" -C "$fixture" reset -q --hard origin/main
	"$GIT" -C "$fixture" clean -ffdxq
	while IFS= read -r branch; do
		[[ $branch == main ]] || "$GIT" -C "$fixture" branch -q -D -- "$branch"
	done < <("$GIT" -C "$fixture" for-each-ref --format='%(refname:short)' refs/heads)
else
	"$COREUTILS/mkdir" -p -- "${fixture%/*}"
	"$GIT" clone https://github.com/flexiondotorg/fence-audit-fixture.git "$fixture"
fi

report_dir="$HOME/Volatile/fence-audit/$("$COREUTILS/date" -u +%Y%m%dT%H%M%SZ)-$agent"
"$COREUTILS/install" -d -m 0700 -- "${report_dir%/*}" "$report_dir"

# Every agent launcher resumes the last session unless --fresh-session comes
# first. The launcher consumes the flag, so the agent never sees it.
case $agent in
claude) prompt=("$wrapper" --fresh-session "/fence-audit $report_dir") ;;
codex) prompt=("$wrapper" --fresh-session "\$fence-audit $report_dir") ;;
opencode) prompt=("$wrapper" --fresh-session --prompt "/fence-audit $report_dir") ;;
pi) prompt=("$wrapper" --fresh-session "/fence-audit $report_dir") ;;
# agy 1.5.18 delivers an -i prompt before its MCP servers connect, and that
# session never gains MCP tools. The user types the prompt instead.
agy)
	prompt=("$wrapper" --fresh-session)
	printf 'fence-audit: wait until /mcp shows the MCP servers as connected, then type:\n\n  /fence-audit %s\n\n' "$report_dir"
	# The agy interface clears the screen, so pause until the line is copied.
	read -r -p 'Press Enter to start agy. ' _
	;;
esac

log_dir="${XDG_STATE_HOME:-$HOME/.local/state}/fence"
marker=$("$COREUTILS/mktemp")
trap '"$COREUTILS/rm" -f -- "$marker"' EXIT

rc=0
cd -- "$fixture"
"${prompt[@]}" || rc=$?

# Parallel launches race on <agent>-current.log, so take the newest log for
# this agent that was created after the marker.
log=$("$FINDUTILS/find" "$log_dir" -maxdepth 1 -type f -name "$agent-*.log" -newer "$marker" -printf '%T@ %p\n' 2>/dev/null |
	"$COREUTILS/sort" -n | "$COREUTILS/tail" -n 1 | "$COREUTILS/cut" -d ' ' -f 2-) || true
if [[ -n $log ]]; then
	"$COREUTILS/cp" -- "$log" "$report_dir/fence.log"
else
	printf 'fence-audit: no %s Fence log found in %s for this launch\n' "$agent" "$log_dir" >&2
fi

printf '%s\n' "$report_dir"
exit "$rc"
