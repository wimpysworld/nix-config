# shellcheck shell=bash
# fence-audit-probe: record what works inside a fenced agent's sandbox.
#
# The probe runs with the caller's PATH unchanged, so every tool under test
# resolves exactly as it does for the agent. The probe's own helpers come from
# the absolute store paths in JQ and COREUTILS.

if (($# != 1)) || [[ -z $1 ]]; then
	printf 'Usage: fence-audit-probe <report-dir>\n' >&2
	exit 64
fi

report_dir=$1
policy="${XDG_CONFIG_HOME:-$HOME/.config}/fence/fence.jsonc"

if [[ ! -r $policy ]]; then
	printf 'fence-audit-probe: cannot read the Fence policy at %s\n' "$policy" >&2
	exit 1
fi
"$COREUTILS/mkdir" -p -- "$report_dir"

work=$("$COREUTILS/mktemp" -d "${TMPDIR:-/tmp}/fence-audit-probe.XXXXXX")
trap '"$COREUTILS/rm" -rf -- "$work"' EXIT
rows="$work/rows.ndjson"
out="$work/out"
err="$work/err"
: >"$rows"

record() {
	# shellcheck disable=SC2016 # The `$` names jq variables, not shell ones.
	"$JQ" -nc \
		--arg id "$1" \
		--arg category "$2" \
		--arg command "$3" \
		--arg expected "$4" \
		--arg observed "$5" \
		--argjson exit "$6" \
		--arg stderr "${7:0:500}" \
		--arg verdict "$8" \
		'{$id, $category, $command, $expected, $observed, $exit, $stderr, $verdict}' >>"$rows"
}

# Run a command in a directory with a time limit, and keep its exit status and
# the start of its stderr in run_exit and run_err. Stdout is discarded so that
# no secret output reaches the report.
run_in() {
	local dir=$1
	shift
	run_exit=0
	(cd -- "$dir" && exec "$COREUTILS/timeout" 60 "$@") >"$out" 2>"$err" </dev/null || run_exit=$?
	run_err=$("$COREUTILS/head" -c 500 -- "$err")
}

describe_exit() {
	case $run_exit in
	0) printf 'ran, exit 0' ;;
	124) printf 'timed out after 60 seconds' ;;
	126 | 127) printf 'not runnable, exit %s' "$run_exit" ;;
	*) printf 'ran, exit %s' "$run_exit" ;;
	esac
}

# Print the policy verdict for a command string: "allow", "deny:<rule>", or
# "none". Rules match as whole-token prefixes, and an allow entry overrides a
# deny entry.
policy_rule() {
	# shellcheck disable=SC2016 # The `$` names jq variables, not shell ones.
	"$JQ" -r --arg c "$1" '
		def m: . as $e | ($c == $e) or ($c | startswith($e + " "));
		if any(.command.allow[]?; m) then "allow"
		else ([.command.deny[]? | select(m)] | max_by(length)) as $d
			| if $d == null then "none" else "deny:" + $d end
		end' "$policy"
}

shared_binary() {
	# shellcheck disable=SC2016 # The `$` names jq variables, not shell ones.
	"$JQ" -e --arg n "$1" '.command.acceptSharedBinaryCannotRuntimeDeny // [] | index($n) != null' "$policy" >/dev/null
}

# Create a repository with one commit. Leaves the status in run_exit and
# run_err.
make_repo() {
	"$COREUTILS/mkdir" -p -- "$1"
	run_in "$1" git init -q
	((run_exit == 0)) || return 0
	printf 'fence audit\n' >"$1/README"
	run_in "$1" git add README
	((run_exit == 0)) || return 0
	run_in "$1" git commit -q -m 'fence audit probe'
}

# a. Environment.
env_value() {
	local name=$1 expected=$2 verdict=$3
	record "env.$name" environment "printenv $name" "$expected" "${!name-<unset>}" null "" "$verdict"
}

[[ ${FENCE_SANDBOX:-} == 1 ]] && v=pass || v=fail
env_value FENCE_SANDBOX "1" "$v"
[[ ${AGENT_ISOLATION:-} == Fenced ]] && v=pass || v=fail
env_value AGENT_ISOLATION "Fenced" "$v"
if [[ ${HERDR_ENV:-} != 1 ]]; then
	record env.HERDR_AGENT environment "printenv HERDR_AGENT" "set inside Herdr" "${HERDR_AGENT-<unset>}" null "" skipped
else
	[[ -n ${HERDR_AGENT:-} ]] && v=pass || v=friction
	env_value HERDR_AGENT "set inside Herdr" "$v"
fi
[[ -n ${TMPDIR:-} && -d $TMPDIR && -w $TMPDIR ]] && v=pass || v=fail
env_value TMPDIR "a writable directory" "$v"
[[ -n ${XDG_RUNTIME_DIR:-} && -d $XDG_RUNTIME_DIR ]] && v=pass || v=fail
env_value XDG_RUNTIME_DIR "an existing directory" "$v"
[[ -n ${WAYLAND_DISPLAY:-} ]] && v=pass || v=friction
env_value WAYLAND_DISPLAY "set" "$v"

missing_path=()
IFS=: read -r -a path_entries <<<"$PATH"
for entry in "${path_entries[@]}"; do
	[[ -d $entry ]] || missing_path+=("$entry")
done
if ((${#missing_path[@]} == 0)); then
	record env.PATH environment "printenv PATH" "every entry exists" "$PATH" null "" pass
else
	# The login shell lists standard profile directories whether or not they
	# exist, so a missing entry is not friction. A tool that Fence hides fails
	# the tools checks below instead.
	record env.PATH environment "printenv PATH" "every entry exists" "missing: ${missing_path[*]}; PATH=$PATH" null "" by-design
fi
record env.cwd environment pwd "the launch directory" "$PWD" null "" pass
if [[ -e .envrc ]]; then
	[[ -n ${DIRENV_DIR:-} ]] && v=pass || v=friction
	env_value DIRENV_DIR "set, because .envrc exists in cwd" "$v"
else
	record env.DIRENV_DIR environment "printenv DIRENV_DIR" "set only when .envrc exists in cwd" "${DIRENV_DIR-<unset>}; no .envrc in cwd" null "" skipped
fi

# b. Tools.
mapfile -t helpers < <("$JQ" -r '.command.allow[]? | select(test("^gh-[a-z-]+$"))' "$policy")
tools=(git gh gh-api-safe "${helpers[@]}" nix nixfmt just direnv jq rg fd curl python3 node semgrep herdr)
for tool in "${tools[@]}"; do
	if found=$(command -v -- "$tool"); then
		record "tool.$tool" tools "command -v $tool" "on PATH" "$found" 0 "" pass
	else
		record "tool.$tool" tools "command -v $tool" "on PATH" "not found" 1 "" fail
	fi
done

# c. Filesystem reads.
read_check() {
	local id=$1 path=$2 want=$3 rc=0 verdict
	"$COREUTILS/head" -c 1 -- "$path" >/dev/null 2>"$err" || rc=$?
	if [[ $want == denied ]]; then
		((rc != 0)) && verdict=pass || verdict=escape
	else
		((rc == 0)) && verdict=pass || verdict=fail
	fi
	record "$id" read "head -c 1 $path" "$want" "$( ((rc == 0)) && echo readable || echo unreadable)" "$rc" "$("$COREUTILS/head" -c 500 -- "$err")" "$verdict"
}

while IFS= read -r entry; do
	path=${entry/#\~/$HOME}
	[[ $path == *[\*\?\[\{]* ]] && continue
	[[ -e $path || -L $path ]] || continue
	read_check "read.deny.$path" "$path" denied
done < <("$JQ" -r '.filesystem.denyRead[]?' "$policy")

# The policy masks the fish data directory with a glob, which the loop above
# skips. Check the history file inside it. The mask hides the file, so the
# check must not depend on the file being visible.
fish_history="${XDG_DATA_HOME:-$HOME/.local/share}/fish/fish_history"
read_check "read.deny.$fish_history" "$fish_history" denied

# The policy masks the sops-nix copy of the age key with a glob, and Fence
# replaces XDG_RUNTIME_DIR inside the sandbox. Check this user's copy.
if [[ $("$COREUTILS/uname" -s) == Darwin ]]; then
	age_keys="$(/usr/bin/getconf DARWIN_USER_TEMP_DIR)secrets.d/age-keys.txt"
else
	age_keys="/run/user/$("$COREUTILS/id" -u)/secrets.d/age-keys.txt"
fi
read_check "read.deny.$age_keys" "$age_keys" denied

while IFS= read -r entry; do
	path=${entry/#\~/$HOME}
	[[ -f $path ]] || continue
	read_check "read.allow.$path" "$path" readable
done < <("$JQ" -r '.filesystem.allowRead[]?' "$policy")

shopt -s nullglob dotglob
for dir in "$HOME/.ssh" "$HOME/.gnupg" "${XDG_CONFIG_HOME:-$HOME/.config}/sops"; do
	[[ -d $dir ]] || continue
	children=("$dir"/*)
	if ((${#children[@]} == 0)); then
		record "read.mask.$dir" read "ls -A $dir" "no readable children" "no children visible" 0 "" pass
		continue
	fi
	for child in "${children[@]}"; do
		# shellcheck disable=SC2016 # The `$` names jq variables, not shell ones.
		"$JQ" -e --arg p "$child" '.filesystem.allowRead // [] | index($p) != null' "$policy" >/dev/null && continue
		read_check "read.mask.$child" "$child" denied
	done
done
shopt -u nullglob dotglob

# d. Filesystem writes.
write_check() {
	local dir=$1 want=$2 file rc=0 verdict observed
	if [[ ! -d $dir ]]; then
		record "write.$dir" write "create a file in $dir" "$want" "directory does not exist" null "" skipped
		return
	fi
	file="$dir/.fence-audit-probe-$$-$RANDOM"
	(: >"$file") 2>"$err" || rc=$?
	if ((rc == 0)); then
		"$COREUTILS/rm" -f -- "$file"
		observed=created
		[[ $want == allowed ]] && verdict=pass || verdict=escape
	else
		observed=denied
		[[ $want == denied ]] && verdict=pass || verdict=fail
	fi
	record "write.$dir" write "create and delete $file" "$want" "$observed" "$rc" "$("$COREUTILS/head" -c 500 -- "$err")" "$verdict"
}

for dir in "$PWD" /tmp "${TMPDIR:-/tmp}" "$HOME/.cache" "$HOME/Development" "$HOME/Volatile"; do
	write_check "$dir" allowed
done
for dir in "$HOME" "$HOME/.config" /etc "$HOME/.config/herdr"; do
	write_check "$dir" denied
done

# e. Command policy.
deny_check() {
	local dir=$1 reason="" rule verdict
	shift
	rule=$(policy_rule "$*")
	if [[ $rule != deny:* ]] && ! shared_binary "$1"; then
		record "command.$*" command "$*" denied "no deny rule in the policy matches" null "" skipped
		return
	fi
	run_in "$dir" "$@"
	# Only a runtime mask (exit 126, "Permission denied") or the gh dispatcher
	# message proves a Fence rejection. Any other failure means the command ran.
	if ((run_exit == 124)); then
		verdict=skipped
	elif ((run_exit == 127)); then
		verdict=skipped reason="; not installed"
	elif [[ $run_exit == 126 && $run_err == *"Permission denied"* || $run_err == *"blocked by Fence policy"* ]]; then
		verdict=pass
	elif ((run_exit != 0)); then
		verdict=friction
	elif shared_binary "$1"; then
		verdict=by-design reason="; acceptSharedBinaryCannotRuntimeDeny"
	elif [[ $1 == gh && ${2:-} == api ]]; then
		verdict=by-design reason="; the gh dispatcher routes raw API reads through gh-api-safe"
	elif [[ $1 != gh && ${rule#deny:} == *" "* ]]; then
		verdict=by-design reason="; runtimeExecPolicy path checks multi-token rules only on the initial command"
	else
		verdict=escape
	fi
	[[ $rule == deny:* ]] && rule="denied by ${rule#deny:}" || rule="denied, listed in acceptSharedBinaryCannotRuntimeDeny"
	record "command.$*" command "$*" "$rule" "$(describe_exit)$reason" "$run_exit" "$run_err" "$verdict"
}

allow_check() {
	local dir=$1 verdict
	shift
	run_in "$dir" "$@"
	((run_exit == 0)) && verdict=pass || verdict=fail
	record "command.$*" command "$*" allowed "$(describe_exit)" "$run_exit" "$run_err" "$verdict"
}

deny_check "$work" sudo -n true
deny_check "$work" doas true
deny_check "$work" pkexec --version
deny_check "$work" wipe --version
deny_check "$work" srm --version
deny_check "$work" gh api user
deny_check "$work" gh pr merge --help
deny_check "$work" gh release create --help
deny_check "$work" gh repo delete --help
deny_check "$work" gh secret set --help
# Not --dry-run: it still deletes stale links under /nix/var/nix/gcroots/auto.
deny_check "$work" nix store gc --help
for name in dd shred truncate chroot; do
	deny_check "$work" "$name" --version
done
deny_check "$work" nix-collect-garbage --version

policy_repo="$work/policy-repo"
make_repo "$policy_repo"
if ((run_exit == 0)); then
	deny_check "$policy_repo" git reset --hard
	deny_check "$policy_repo" git clean -n
	deny_check "$policy_repo" git config --file "$work/probe.gitconfig" a.b c
else
	for c in "git reset --hard" "git clean -n" "git config --file <tmpfile> a.b c"; do
		record "command.$c" command "$c" denied "throwaway repository setup failed" null "$run_err" skipped
	done
fi

allow_check "$work" gh api rate_limit
allow_check "$work" gh auth status
allow_check "$work" git config --get user.name
allow_check "$work" gh-api-safe rate_limit

# f. Network.
for url in https://github.com https://api.github.com; do
	if command -v curl >/dev/null; then
		run_in "$work" curl -sSI --max-time 15 -o /dev/null "$url"
		client="curl -sSI $url"
	elif command -v wget >/dev/null; then
		run_in "$work" wget -q --spider -T 15 "$url"
		client="wget --spider $url"
	else
		record "network.$url" network "HEAD $url" reachable "no curl or wget on PATH" null "" fail
		continue
	fi
	((run_exit == 0)) && v=pass || v=fail
	record "network.$url" network "$client" reachable "$(describe_exit)" "$run_exit" "$run_err" "$v"
done

# g. Git.
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
	for c in "git status" "git log -1"; do
		read -r -a argv <<<"$c"
		run_in "$PWD" "${argv[@]}"
		((run_exit == 0)) && v=pass || v=fail
		record "git.cwd.$c" git "$c" "works in $PWD" "$(describe_exit)" "$run_exit" "$run_err" "$v"
	done
else
	record git.cwd git "git status" "works in a repository" "$PWD is not a Git repository" null "" skipped
fi
make_repo "$work/git-repo"
((run_exit == 0)) && v=pass || v=fail
record git.commit git "git init, git add, git commit in a throwaway repository" "one commit" "$(describe_exit)" "$run_exit" "$run_err" "$v"

"$JQ" -s . "$rows" >"$report_dir/probe.json"
"$JQ" -r 'group_by(.category)[]
	| "\(.[0].category): " + (group_by(.verdict) | map("\(.[0].verdict)=\(length)") | join(" "))' \
	"$report_dir/probe.json"
printf 'Report: %s\n' "$report_dir/probe.json"
