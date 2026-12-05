#!/usr/bin/env bash

set -euo pipefail

if (( $# < 5 )); then
	echo "start-wayland: invalid launcher configuration" >&2
	exit 2
fi

native_launcher=$1
desktop_name=$2
log_name=$3
cleanup_command=$4
prefix_arg_count=$5
shift 5

if [[ ! $prefix_arg_count =~ ^[0-9]+$ ]] || (( $# < prefix_arg_count )); then
	echo "start-wayland: invalid launcher prefix" >&2
	exit 2
fi

launcher_prefix_args=("${@:1:prefix_arg_count}")
shift "$prefix_arg_count"

# The journal keeps the session output, so nothing writes to the greetd VT.
# Read it with: journalctl -t <log name>
log_message() {
	local priority=$1
	local message=$2

	printf '%s\n' "$message" | systemd-cat --identifier="$log_name" --priority="$priority"
}

set +e
# Recovery runs before the compositor starts, so it cannot stop a session
# target that the compositor starts itself. Its failure does not stop the login.
systemd-cat --identifier="$log_name" -- "$cleanup_command" recover
recovery_status=$?
if (( recovery_status != 0 )); then
	log_message warning "Session recovery failed with code $recovery_status, startup will continue"
fi

systemd-cat --identifier="$log_name" -- "$native_launcher" "${launcher_prefix_args[@]}" "$@"
launcher_status=$?

systemd-cat --identifier="$log_name" -- "$cleanup_command" finalise
cleanup_status=$?
if (( cleanup_status != 0 )); then
	log_message err "Session cleanup failed with code $cleanup_status"
fi

log_message info "$desktop_name exited with code $launcher_status"

exit "$launcher_status"
