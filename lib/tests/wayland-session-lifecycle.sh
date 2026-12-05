#!/usr/bin/env bash

set -euo pipefail

: "${out:?}"

cleanup_source=$1
launcher_source=$2
session_source=$3
fake_path=$4
runtime_path=$5

export PATH="$fake_path/bin:$runtime_path"
export FAKE_EVENT_LOG="$TMPDIR/events"
export FAKE_JOURNAL_DIR="$TMPDIR"

assert_status() {
	local expected=$1
	local actual=$2

	if (( actual != expected )); then
		printf 'expected status %d, got %d\n' "$expected" "$actual" >&2
		exit 1
	fi
}

assert_log() {
	local expected=$1

	printf '%s' "$expected" >"$TMPDIR/expected"
	diff -u "$TMPDIR/expected" "$FAKE_EVENT_LOG"
}

reset_case() {
	: >"$FAKE_EVENT_LOG"
	unset FAKE_ADAPTER_STATUS FAKE_CLEANUP_FAILURES FAKE_CLEANUP_STATUS
	unset FAKE_DBUS_STATUS FAKE_LAUNCHER_STATUS FAKE_PLAYERCTL_STATUS
	unset FAKE_SYSTEMCTL_FAILURES FAKE_SYSTEMCTL_INACTIVE FAKE_SYSTEMCTL_NOT_FOUND
	unset FAKE_SYSTEMCTL_STATUS FAKE_SYSTEMCTL_UNLOADED FAKE_SYSTEMCTL_WANTS
}

for command in \
	systemctl \
	dbus-update-activation-environment \
	wayland-session-cleanup \
	wayland-session-adapter \
	fake-launcher \
	systemd-cat \
	playerctl \
	hostname \
	bluetoothctl; do
	test "$(command -v "$command")" = "$fake_path/bin/$command"
done

reset_case
export FAKE_SYSTEMCTL_WANTS='alpha.service ignored.target beta.service gamma.socket'
bash "$cleanup_source" test-session.target test-portal.service 2 DISPLAY XDG_SESSION_TYPE finalise \
	2>"$TMPDIR/cleanup-finalise.stderr"
assert_log $'systemctl <--user> <stop> <test-session.target>\nsystemctl <--user> <stop> <test-portal.service>\ndbus-update-activation-environment <--systemd> <DISPLAY=> <XDG_SESSION_TYPE=>\nsystemctl <--user> <unset-environment> <DISPLAY> <XDG_SESSION_TYPE>\nsystemctl <--user> <show> <--property=Wants> <--value> <test-session.target>\nsystemctl <--user> <list-units> <--all> <--plain> <--no-legend> <--full> <--> <test-session.target> <test-portal.service> <alpha.service> <beta.service>\nsystemctl <--user> <reset-failed> <test-session.target> <test-portal.service> <alpha.service> <beta.service>\n'

reset_case
export FAKE_DBUS_STATUS=8
export FAKE_SYSTEMCTL_FAILURES='--user stop test-session.target|--user show --property=Wants --value test-session.target'
set +e
bash "$cleanup_source" test-session.target test-portal.service 2 DISPLAY XDG_SESSION_TYPE finalise \
	2>"$TMPDIR/cleanup-failures.stderr"
status=$?
set -e
assert_status 1 "$status"
assert_log $'systemctl <--user> <stop> <test-session.target>\nsystemctl <--user> <show> <--property=LoadState> <--value> <test-session.target>\nsystemctl <--user> <show> <--property=ActiveState> <--value> <test-session.target>\nsystemctl <--user> <stop> <test-portal.service>\ndbus-update-activation-environment <--systemd> <DISPLAY=> <XDG_SESSION_TYPE=>\nsystemctl <--user> <unset-environment> <DISPLAY> <XDG_SESSION_TYPE>\nsystemctl <--user> <show> <--property=Wants> <--value> <test-session.target>\nsystemctl <--user> <show> <--property=LoadState> <--value> <test-session.target>\nsystemctl <--user> <list-units> <--all> <--plain> <--no-legend> <--full> <--> <test-session.target> <test-portal.service>\nsystemctl <--user> <reset-failed> <test-session.target> <test-portal.service>\n'
grep -Fx 'wayland-session-cleanup: stop test-session.target failed with code 7' \
	"$TMPDIR/cleanup-failures.stderr" >/dev/null
grep -Fx 'wayland-session-cleanup: neutralise D-Bus activation environment failed with code 8' \
	"$TMPDIR/cleanup-failures.stderr" >/dev/null
grep -Fx 'wayland-session-cleanup: read direct wants for test-session.target failed with code 7' \
	"$TMPDIR/cleanup-failures.stderr" >/dev/null

reset_case
export FAKE_SYSTEMCTL_WANTS='alpha.service ignored.target beta.service'
bash "$cleanup_source" test-session.target test-portal.service 2 DISPLAY XDG_SESSION_TYPE prepare
assert_log $'systemctl <--user> <stop> <test-session.target>\nsystemctl <--user> <stop> <test-portal.service>\n'

reset_case
export FAKE_SYSTEMCTL_WANTS='alpha.service ignored.target beta.service'
# reset-failed fails on a portal that systemd has not loaded.
export FAKE_SYSTEMCTL_UNLOADED=test-portal.service
bash "$cleanup_source" test-session.target test-portal.service 2 DISPLAY XDG_SESSION_TYPE recover
assert_log $'systemctl <--user> <stop> <test-session.target>\nsystemctl <--user> <stop> <test-portal.service>\nsystemctl <--user> <show> <--property=Wants> <--value> <test-session.target>\nsystemctl <--user> <list-units> <--all> <--plain> <--no-legend> <--full> <--> <test-session.target> <test-portal.service> <alpha.service> <beta.service>\nsystemctl <--user> <reset-failed> <test-session.target> <alpha.service> <beta.service>\n'

reset_case
export FAKE_SYSTEMCTL_FAILURES='--user stop missing.target|--user stop inactive.service|--user show --property=Wants --value missing.target'
export FAKE_SYSTEMCTL_INACTIVE=inactive.service
export FAKE_SYSTEMCTL_NOT_FOUND=missing.target
bash "$cleanup_source" missing.target inactive.service 0 recover
assert_log $'systemctl <--user> <stop> <missing.target>\nsystemctl <--user> <show> <--property=LoadState> <--value> <missing.target>\nsystemctl <--user> <stop> <inactive.service>\nsystemctl <--user> <show> <--property=LoadState> <--value> <inactive.service>\nsystemctl <--user> <show> <--property=ActiveState> <--value> <inactive.service>\nsystemctl <--user> <show> <--property=Wants> <--value> <missing.target>\nsystemctl <--user> <show> <--property=LoadState> <--value> <missing.target>\nsystemctl <--user> <list-units> <--all> <--plain> <--no-legend> <--full> <--> <missing.target> <inactive.service>\nsystemctl <--user> <reset-failed> <missing.target> <inactive.service>\n'

reset_case
bash "$session_source" test-session.target session 2 DISPLAY XDG_SESSION_TYPE start
assert_log $'dbus-update-activation-environment <--systemd> <DISPLAY> <XDG_SESSION_TYPE>\nsystemctl <--user> <start> <test-session.target>\n'

reset_case
bash "$session_source" test-session.target compositor 2 DISPLAY XDG_SESSION_TYPE start
assert_log $'dbus-update-activation-environment <--systemd> <DISPLAY> <XDG_SESSION_TYPE>\nsystemctl <--user> <start> <test-session.target>\n'

reset_case
export FAKE_SYSTEMCTL_FAILURES='--user start test-session.target'
bash "$session_source" test-session.target compositor 2 DISPLAY XDG_SESSION_TYPE start \
	2>"$TMPDIR/compositor-start.stderr"
assert_log $'dbus-update-activation-environment <--systemd> <DISPLAY> <XDG_SESSION_TYPE>\nsystemctl <--user> <start> <test-session.target>\n'
grep -Fx 'wayland-session: startup failed with code 7, the compositor owns test-session.target' \
	"$TMPDIR/compositor-start.stderr" >/dev/null

reset_case
export FAKE_DBUS_STATUS=6
bash "$session_source" test-session.target compositor 2 DISPLAY XDG_SESSION_TYPE start \
	2>"$TMPDIR/compositor-import.stderr"
assert_log $'dbus-update-activation-environment <--systemd> <DISPLAY> <XDG_SESSION_TYPE>\n'
grep -Fx 'wayland-session: startup failed with code 6, the compositor owns test-session.target' \
	"$TMPDIR/compositor-import.stderr" >/dev/null

reset_case
set +e
bash "$session_source" test-session.target unknown 2 DISPLAY XDG_SESSION_TYPE start 2>/dev/null
status=$?
set -e
assert_status 2 "$status"
assert_log ''

reset_case
export FAKE_DBUS_STATUS=6
set +e
bash "$session_source" test-session.target session 2 DISPLAY XDG_SESSION_TYPE start
status=$?
set -e
assert_status 6 "$status"
assert_log $'dbus-update-activation-environment <--systemd> <DISPLAY> <XDG_SESSION_TYPE>\n'

reset_case
export FAKE_SYSTEMCTL_FAILURES='--user start test-session.target'
set +e
bash "$session_source" test-session.target session 2 DISPLAY XDG_SESSION_TYPE start
status=$?
set -e
assert_status 7 "$status"
assert_log $'dbus-update-activation-environment <--systemd> <DISPLAY> <XDG_SESSION_TYPE>\nsystemctl <--user> <start> <test-session.target>\n'

reset_case
bash "$session_source" test-session.target session 2 DISPLAY XDG_SESSION_TYPE logout
assert_log $'systemctl <--user> <start> <--no-block> <wayland-session-logout.service>\n'

reset_case
bash "$session_source" test-session.target session 2 DISPLAY XDG_SESSION_TYPE logout
bash "$session_source" test-session.target session 2 DISPLAY XDG_SESSION_TYPE logout
assert_log $'systemctl <--user> <start> <--no-block> <wayland-session-logout.service>\nsystemctl <--user> <start> <--no-block> <wayland-session-logout.service>\n'

reset_case
export FAKE_SYSTEMCTL_FAILURES='--user start --no-block wayland-session-logout.service'
set +e
bash "$session_source" test-session.target session 2 DISPLAY XDG_SESSION_TYPE logout
status=$?
set -e
assert_status 7 "$status"
assert_log $'systemctl <--user> <start> <--no-block> <wayland-session-logout.service>\n'

reset_case
export FAKE_PLAYERCTL_STATUS=13
set +e
bash "$session_source" test-session.target session 2 DISPLAY XDG_SESSION_TYPE logout-action
status=$?
set -e
assert_status 13 "$status"
assert_log $'playerctl <--all-players> <pause>\nwayland-session-cleanup <prepare>\nwayland-session-adapter <logout>\n'

reset_case
export FAKE_ADAPTER_STATUS=17
set +e
bash "$session_source" test-session.target session 2 DISPLAY XDG_SESSION_TYPE logout-action
status=$?
set -e
assert_status 17 "$status"
assert_log $'playerctl <--all-players> <pause>\nwayland-session-cleanup <prepare>\nwayland-session-adapter <logout>\n'

reset_case
export FAKE_CLEANUP_FAILURES=prepare
export FAKE_CLEANUP_STATUS=19
export FAKE_ADAPTER_STATUS=17
set +e
bash "$session_source" test-session.target session 2 DISPLAY XDG_SESSION_TYPE logout-action \
	2>"$TMPDIR/logout-failure.stderr"
status=$?
set -e
assert_status 17 "$status"
assert_log $'playerctl <--all-players> <pause>\nwayland-session-cleanup <prepare>\nwayland-session-adapter <logout>\n'
grep -Fx 'wayland-session-cleanup: fake prepare warning' "$TMPDIR/logout-failure.stderr" >/dev/null

reset_case
export FAKE_PLAYERCTL_STATUS=13
export FAKE_CLEANUP_FAILURES=prepare
export FAKE_CLEANUP_STATUS=19
set +e
bash "$session_source" test-session.target session 2 DISPLAY XDG_SESSION_TYPE logout-action \
	2>"$TMPDIR/logout-precedence.stderr"
status=$?
set -e
assert_status 13 "$status"
assert_log $'playerctl <--all-players> <pause>\nwayland-session-cleanup <prepare>\nwayland-session-adapter <logout>\n'
grep -Fx 'wayland-session-cleanup: fake prepare warning' "$TMPDIR/logout-precedence.stderr" >/dev/null

reset_case
bash "$launcher_source" \
	"$fake_path/bin/fake-launcher" 'Test compositor' test-session \
	"$fake_path/bin/wayland-session-cleanup" 0
assert_log $'wayland-session-cleanup <recover>\nfake-launcher\nwayland-session-cleanup <finalise>\n'

reset_case
export FAKE_CLEANUP_FAILURES='recover|finalise'
export FAKE_CLEANUP_STATUS=29
export FAKE_LAUNCHER_STATUS=23
set +e
bash "$launcher_source" \
	"$fake_path/bin/fake-launcher" 'Test compositor' test-session \
	"$fake_path/bin/wayland-session-cleanup" 1 --prefix session-argument \
	2>"$TMPDIR/launcher.stderr"
status=$?
set -e
assert_status 23 "$status"
assert_log $'wayland-session-cleanup <recover>\nfake-launcher <--prefix> <session-argument>\nwayland-session-cleanup <finalise>\n'
grep -F 'wayland-session-cleanup: fake recover warning' "$TMPDIR/journal-test-session" >/dev/null
grep -F 'Session recovery failed with code 29, startup will continue' \
	"$TMPDIR/journal-test-session" >/dev/null
grep -F 'Session cleanup failed with code 29' "$TMPDIR/journal-test-session" >/dev/null
grep -F 'Test compositor exited with code 23' "$TMPDIR/journal-test-session" >/dev/null

touch "$out"
