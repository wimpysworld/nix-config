#!/usr/bin/env bash
# The mint-tokens build runs this file through its postCheck in
# tokens/default.nix, with mint-tokens.sh as $1 and login-browser.sh as $2.
set -euo pipefail
# A BASH_ENV hook could rewrite PATH in each child bash and reach the real tools.
unset BASH_ENV ENV

script=${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/mint-tokens.sh}
login_browser=${2:-${script%/*}/login-browser.sh}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/home/.docker"
log="$tmp/log"

cat >"$tmp/bin/gcloud" <<'EOF'
#!/usr/bin/env bash
printf 'gcloud %s\n' "$*" >>"$TEST_LOG"
if [[ "$*" == 'auth login '* ]]; then
    printf 'login-env browser=%s hint=%s\n' "${BROWSER-unset}" "${MINT_LOGIN_HINT-unset}" >>"$TEST_LOG"
elif [[ -n "${BROWSER+set}" ]]; then
    printf 'browser leaked to gcloud %s\n' "$*" >>"$TEST_LOG"
fi
case "$*" in
'auth application-default print-access-token')
    grep -Fq 'gcloud auth login ' "$TEST_LOG" && exit "${POST_ADC_EXIT:-0}"
    exit "${ADC_EXIT:-0}" ;;
'auth print-access-token')
    [[ "${TOKEN_STATE:-valid}" != timeout ]] || exit 124
    [[ "${TOKEN_STATE:-valid}" != empty ]] || exit 0
    printf '%s\n' SECRET_GCLOUD_TOKEN
    grep -Fq 'gcloud auth login ' "$TEST_LOG" && exit 0
    exit "${USER_EXIT:-0}" ;;
'auth list '*) printf '%s\n' 'user@example.com' ;;
'auth login '*) exit "${GCLOUD_LOGIN_EXIT:-0}" ;;
esac
EOF
cat >"$tmp/bin/curl" <<'EOF'
#!/usr/bin/env bash
printf 'curl %s\n' "$*" >>"$TEST_LOG"
[[ "$*" != *SECRET* ]] || exit 90
input=$(cat)
[[ "$input" == *SECRET_GCLOUD_TOKEN* ]] || exit 91
[[ "$*" == *'--connect-timeout 10 --max-time 30 --max-filesize 1048576'* ]] || exit 92
state=${DRIVE_STATE:-valid}
if [[ "${DRIVE_REPAIR:-0}" == 1 ]] && grep -Fq 'gcloud auth login ' "$TEST_LOG"; then
    state=valid
fi
printf '%s\n' SECRET_API_ERROR >&2
case "$*" in
*oauth2/v2/tokeninfo*)
    [[ "$*" == *'--request POST --get --data-urlencode access_token@-'* ]] || exit 93
    case "$state" in
    network) exit 6 ;;
    timeout) exit 28 ;;
    api) exit 22 ;;
    malformed) echo 'not json' ;;
    metadata) echo '{}' ;;
    missing) echo '{"scope":"https://www.googleapis.com/auth/drive.readonly https://www.googleapis.com/auth/drive.file"}' ;;
    *) echo '{"scope":"https://www.googleapis.com/auth/cloud-platform https://www.googleapis.com/auth/drive"}' ;;
    esac ;;
*drive/v3/about*)
    [[ "$*" == *'--header @- --output /dev/null'* ]] || exit 94
    [[ "$input" == 'Authorization: Bearer SECRET_GCLOUD_TOKEN' ]] || exit 95
    [[ "$state" != drive-api ]] || exit 22
    [[ "$state" != drive-network ]] || exit 6
    ;;
*) exit 98 ;;
esac
EOF
cat >"$tmp/bin/chainctl" <<'EOF'
#!/usr/bin/env bash
printf 'chainctl %s\n' "$*" >>"$TEST_LOG"
if [[ "$*" == *'auth token --audience='* ]]; then
    audience=
    for argument in "$@"; do
        [[ "$argument" != --audience=* ]] || audience=${argument#--audience=}
    done
    printf 'probe skip-auto-login=%s audience=%s\n' \
        "${CHAINGUARD_DEFAULT_SKIP_AUTO_LOGIN:-unset}" "$audience" >>"$TEST_LOG"
    [[ "${CHAINGUARD_DEFAULT_SKIP_AUTO_LOGIN:-}" == true ]] || exit 88
    [[ $(readlink "/proc/$$/fd/0") == /dev/null ]] || exit 89
    printf '%s\n' 'SECRET_TOKEN'
    printf '%s\n' 'SECRET_TOKEN_ERROR' >&2
    if [[ "${PROBE_SLEEP_AUDIENCE:-}" == "$audience" ]]; then
        printf '%s\n' "$$" >"${PROBE_STARTED:?}"
        trap '' INT TERM
        while true; do sleep 1; done
    fi
    for invalid in ${INVALID_AUDIENCES:-}; do
        [[ "$audience" != "$invalid" ]] || exit 1
    done
fi
if [[ "$*" == 'config unset auth.mode' ]]; then
    printf '%s\n' 'auth.mode was not set'
fi
if [[ -n "${CHAIN_FAIL_MATCH:-}" && "$*" == *"$CHAIN_FAIL_MATCH"* ]]; then
    printf '%s\n' 'mock chainctl error' >&2
    exit 1
fi
EOF
cat >"$tmp/bin/xdg-open" <<'EOF'
#!/usr/bin/env bash
printf 'xdg-open %s\n' "$*" >>"$TEST_LOG"
exit 99
EOF
for helper in docker-credential-gcloud docker-credential-cgr; do
    cat >"$tmp/bin/$helper" <<EOF
#!/usr/bin/env bash
printf '$helper %s\n' "\$*" >>"\$TEST_LOG"
cat >/dev/null
exit "\${DOCKER_EXIT:-0}"
EOF
done
cat >"$tmp/bin/google-chrome-stable" <<'EOF'
#!/usr/bin/env bash
printf 'chrome %s\n' "$*" >>"$TEST_LOG"
EOF
cat >"$tmp/bin/mcp-private" <<'EOF'
#!/usr/bin/env bash
printf 'mcp-private %s\n' "$*" >>"$TEST_LOG"
exit "${MCP_EXIT:-0}"
EOF
cat >"$tmp/bin/gh-sync" <<'EOF'
#!/usr/bin/env bash
printf 'gh-sync\n' >>"$TEST_LOG"
state=${GH_SYNC_STATE:-complete}
if grep -Eq '^gh auth (login|refresh) ' "$TEST_LOG"; then
    state=${GH_SYNC_AFTER:-complete}
fi
mkdir -p "${MINT_GH_MISSING_SCOPES%/*}"
case "$state" in
complete) rm -f "$MINT_GH_MISSING_SCOPES" ;;
missing) printf '%s\n' project workflow >"$MINT_GH_MISSING_SCOPES" ;;
logged-out) printf '%s\n' 'not logged in' >"$MINT_GH_MISSING_SCOPES" ;;
locked) exit 75 ;;
broken) exit 1 ;;
esac
EOF
cat >"$tmp/bin/gh" <<'EOF'
#!/usr/bin/env bash
printf 'gh %s\n' "$*" >>"$TEST_LOG"
printf 'gh-env browser=%s token=%s\n' "${GH_BROWSER-unset}" "${GH_TOKEN-unset}" >>"$TEST_LOG"
exit "${GH_LOGIN_EXIT:-0}"
EOF
cat >"$tmp/bin/session-env" <<'EOF'
#!/usr/bin/env bash
printf 'session-env %s\n' "$*" >>"$TEST_LOG"
[[ -z "${SESSION_ENV_DISPLAY:-}" ]] || printf "export WAYLAND_DISPLAY='%s'\n" "$SESSION_ENV_DISPLAY"
EOF
chmod +x "$tmp/bin/"*
# The Nix build sandbox has no /usr/bin/env.
sed -i "1s|.*|#!$BASH|" "$tmp/bin/"*

export PATH="$tmp/bin:$PATH"
export HOME="$tmp/home"
export XDG_CONFIG_HOME="$tmp/home/.config"
export DOCKER_CONFIG="$tmp/home/.docker"
export TEST_LOG="$log"
export MINT_PROD_AUDIENCES='prod mcp-prod'
export MINT_STAGE_AUDIENCES='stage mcp-stage'
export MINT_MCP_TOKENS="$tmp/bin/mcp-private"
export MINT_STAGE_ENV='stage.example'
export MINT_LOGIN_BROWSER="$tmp/bin/login-browser"
export MINT_GH_CREDENTIAL_SYNC="$tmp/bin/gh-sync"
export MINT_GH_MISSING_SCOPES="$tmp/home/.local/state/gh/missing-scopes"
export MINT_GH_SCOPES='gist,project,repo'
export MINT_GH_UNCHECKED_STATUS=75
export GH_TOKEN=SECRET_GH_TOKEN
export WAYLAND_DISPLAY=wayland-1
export GOOGLE_WORKSPACE_CLI_CONFIG_DIR="$XDG_CONFIG_HOME/gws"
unset GOOGLE_WORKSPACE_CLI_TOKEN GOOGLE_WORKSPACE_CLI_CREDENTIALS_FILE
unset GOOGLE_WORKSPACE_CLI_CLIENT_ID GOOGLE_WORKSPACE_CLI_CLIENT_SECRET MINT_GWS_ACCOUNT
unset MINT_DEV_AUDIENCES
export MINT_DEV_ENV=

fail() {
    echo "FAIL: $*" >&2
    exit 1
}
assert_log() {
    grep -Fq -- "$1" "$log" || fail "log does not contain: $1"
}
assert_no_log() {
    if grep -Fq -- "$1" "$log"; then
        fail "log contains: $1"
    fi
}
line_of() {
    grep -n -F -- "$1" "$log" | head -1 | cut -d: -f1
}
dev_config="$XDG_CONFIG_HOME/chainctl/alice.yaml"
assert_development_untouched() {
    assert_no_log 'development'
    assert_no_log 'alice'
    assert_no_log 'dev.example'
    assert_no_log 'xdg-open '
    [[ $(cat "$dev_config") == 'existing development config' ]] ||
        fail 'development config was created or rewritten'
}
run_success() {
    : >"$log"
    rm -rf "$XDG_CONFIG_HOME/chainctl"
    mkdir -p "${dev_config%/*}"
    printf '%s\n' 'existing development config' >"$dev_config"
    "$@"
    assert_development_untouched
}

: >"$log"
env -u MINT_PROD_AUDIENCES bash "$script" --help >"$tmp/help"
assert_no_log 'gcloud '
grep -Fq 'Usage: mint-tokens' "$tmp/help" || fail 'help is missing usage'
grep -Fq 'MINT_DEV_ENV=<name>.<domain> mint-tokens' "$tmp/help" || fail 'help is missing the dev opt-in'

for unsupported in '--bogus' '--force unexpected'; do
    : >"$log"
    read -r -a unsupported_args <<<"$unsupported"
    set +e
    bash "$script" "${unsupported_args[@]}" >"$tmp/unsupported-output" 2>&1
    status=$?
    set -e
    [[ "$status" == 2 ]] || fail "unsupported arguments returned $status instead of 2"
    assert_no_log 'gcloud '
done

for adc in 0 1; do
    for user in 0 1; do
        run_success env ADC_EXIT=$adc USER_EXIT=$user bash "$script" >"$tmp/matrix-output" 2>&1
        if ((adc == 0 && user == 0)); then
            assert_no_log 'gcloud auth login --update-adc'
        else
            assert_log 'gcloud auth login --update-adc'
        fi
        assert_no_log 'chainctl auth login '
        assert_no_log 'gws auth login '
        assert_log 'https://www.googleapis.com/oauth2/v2/tokeninfo'
        assert_log 'https://www.googleapis.com/drive/v3/about?fields=kind'
        [[ $(grep -c '^probe skip-auto-login=true ' "$log") == 4 ]] ||
            fail 'all production and staging audiences were not probed'
        for audience in prod mcp-prod stage mcp-stage; do
            assert_log "audience=$audience"
        done
        ! grep -Fq 'SECRET_TOKEN' "$tmp/matrix-output" || fail 'a probe token appeared in output'
        assert_log 'mcp-private '
    done
done

run_success env INVALID_AUDIENCES=prod bash "$script" >"$tmp/prod-invalid-output"
assert_log 'chainctl auth login --audience=prod --audience=mcp-prod'
assert_no_log 'auth login --audience=stage'

run_success env INVALID_AUDIENCES=stage bash "$script" >"$tmp/stage-invalid-output"
assert_no_log 'chainctl auth login --audience=prod'
assert_log 'auth login --audience=stage --audience=mcp-stage'

run_success bash "$script" --force >"$tmp/force-output"
assert_log 'gcloud auth login --update-adc --enable-gdrive-access --force'
assert_no_log 'gws '
[[ $(grep -c '^gcloud auth login ' "$log") == 1 ]] || fail '--force ran more than one gcloud login'
assert_log 'chainctl auth login --audience=prod --audience=mcp-prod'
assert_log 'auth login --audience=stage --audience=mcp-stage'
[[ $(grep -c '^probe skip-auto-login=true ' "$log") == 4 ]] || fail '--force skipped a probe'
if grep -Eq 'auth.mode was not set|SECRET_TOKEN' "$tmp/force-output"; then
    fail 'suppressed command output appeared during forced repair'
fi

: >"$log"
if CHAIN_FAIL_MATCH='config unset auth.mode' bash "$script" --force >"$tmp/unset-output" 2>&1; then
    fail 'production auth.mode unset failure returned success'
fi
grep -Fq 'mock chainctl error' "$tmp/unset-output" || fail 'production auth.mode unset error was hidden'
assert_development_untouched

for flags in '--force --headless' '--headless --force'; do
    read -r -a args <<<"$flags"
    run_success bash "$script" "${args[@]}" >"$tmp/headless-output" 2>&1
    assert_log 'gcloud auth login --update-adc --enable-gdrive-access --force --no-launch-browser'
    assert_no_log 'gws '
    assert_log 'login-env browser=unset hint=unset'
    [[ $(grep -c '^gcloud auth login ' "$log") == 1 ]] || fail 'headless login repeated'
done

run_success env INVALID_AUDIENCES='prod stage' bash "$script" --headless >/dev/null
assert_no_log 'gws auth login '
assert_log 'chainctl auth login --headless --audience=prod --audience=mcp-prod'
assert_log 'auth login --headless --audience=stage --audience=mcp-stage'

for flags in '' '--headless'; do
    read -r -a args <<<"$flags"
    run_success env DRIVE_STATE=missing DRIVE_REPAIR=1 bash "$script" "${args[@]}" >"$tmp/drive-repair-output"
    assert_log 'gcloud auth login --update-adc --enable-gdrive-access'
    assert_log '--force'
    [[ $(grep -c '^gcloud auth login ' "$log") == 1 ]] || fail 'Drive repair repeated login'
    [[ $(grep -c 'oauth2/v2/tokeninfo' "$log") == 2 ]] || fail 'Drive repair skipped verification'
done

for state in missing network api drive-api drive-network malformed metadata timeout; do
    for flags in '' '--force'; do
        : >"$log"
        read -r -a args <<<"$flags"
        if DRIVE_STATE="$state" bash "$script" "${args[@]}" >"$tmp/drive-output" 2>&1; then
            fail "invalid Drive state $state returned success"
        fi
        if [[ "$state" == missing || "$flags" == --force ]]; then
            [[ $(grep -c '^gcloud auth login ' "$log") == 1 ]] || fail 'repair did not use exactly one login'
            grep -Fq 'Verification after login failed' "$tmp/drive-output" || fail 'post-login error is missing'
        else
            assert_no_log 'gcloud auth login '
        fi
        if [[ "$state" == missing ]]; then
            grep -Fq 'Full Drive consent is missing' "$tmp/drive-output" || fail 'consent error is missing'
        fi
        assert_log 'mcp-private '
        assert_no_log 'docker-credential-gcloud'
        ! grep -Fq SECRET "$tmp/drive-output" || fail 'Drive probe leaked output'
    done
done

for state in empty timeout; do
    : >"$log"
    if TOKEN_STATE="$state" bash "$script" >"$tmp/token-output" 2>&1; then
        fail "gcloud token state $state returned success"
    fi
    assert_no_log 'curl '
    assert_log 'mcp-private '
    assert_no_log 'docker-credential-gcloud'
    ! grep -Fq SECRET "$tmp/token-output" || fail 'token probe leaked output'
done

: >"$log"
if POST_ADC_EXIT=1 bash "$script" --force >/dev/null 2>&1; then
    fail 'invalid ADC after login returned success'
fi
assert_no_log 'docker-credential-gcloud'
run_success env GOOGLE_WORKSPACE_CLI_TOKEN=SECRET_STALE bash "$script" >"$tmp/override-output" 2>&1
assert_no_log 'gws '
! grep -Fq SECRET "$tmp/override-output" || fail 'Workspace override leaked'

run_success env ADC_EXIT=1 INVALID_AUDIENCES='prod stage' bash "$script" >/dev/null
prod_login=$(line_of 'chainctl auth login --audience=prod')
stage_login=$(line_of 'auth login --audience=stage')
mcp_copy=$(line_of 'mcp-private ')
cgr_docker=$(line_of 'docker-credential-cgr')
first_gcloud=$(line_of 'gcloud ')
gcloud_login=$(line_of 'gcloud auth login ')
gcloud_docker=$(line_of 'docker-credential-gcloud')
last_chainctl=$(grep -n '^chainctl ' "$log" | tail -1 | cut -d: -f1)
((prod_login < stage_login && stage_login < mcp_copy && mcp_copy < cgr_docker)) ||
    fail 'Chainguard, MCP, and Docker ordering is wrong'
((last_chainctl < first_gcloud && cgr_docker < first_gcloud && gcloud_login < gcloud_docker)) ||
    fail 'Google Cloud authentication did not run last'
assert_log "login-env browser=$MINT_LOGIN_BROWSER %s hint=user@example.com"
assert_no_log 'browser leaked'

: >"$log"
if INVALID_AUDIENCES=stage CHAIN_FAIL_MATCH='auth login --audience=stage' bash "$script" >/dev/null 2>&1; then
    fail 'chainctl repair failure returned success'
fi
assert_no_log 'mcp-private'
assert_no_log 'gcloud '
assert_development_untouched

: >"$log"
if GCLOUD_LOGIN_EXIT=1 ADC_EXIT=1 bash "$script" >/dev/null 2>&1; then
    fail 'gcloud login failure returned success'
fi
assert_log 'mcp-private '
assert_no_log 'docker-credential-gcloud'

: >"$log"
if MCP_EXIT=1 bash "$script" >/dev/null 2>&1; then
    fail 'MCP failure returned success'
fi
assert_no_log 'gcloud '
assert_development_untouched

: >"$log"
if DOCKER_EXIT=1 bash "$script" >/dev/null 2>&1; then
    fail 'Docker helper failure returned success'
fi
assert_log 'mcp-private '
assert_development_untouched

: >"$log"
probe_started="$tmp/timeout-probe"
rm -f "$probe_started"
PROBE_SLEEP_AUDIENCE=stage PROBE_STARTED="$probe_started" \
    MINT_CHAINCTL_PROBE_TIMEOUT=0.1s MINT_CHAINCTL_PROBE_KILL_AFTER=0.1s \
    bash "$script" >"$tmp/timeout-output"
assert_log 'auth login --audience=stage --audience=mcp-stage'
timeout_probe_pid=$(cat "$probe_started")
if kill -0 "$timeout_probe_pid" 2>/dev/null; then
    fail 'timed-out chainctl probe is still running'
fi
assert_development_untouched

: >"$log"
probe_started="$tmp/interrupt-probe"
rm -f "$probe_started"
setsid env --default-signal=INT PROBE_SLEEP_AUDIENCE=prod PROBE_STARTED="$probe_started" \
    MINT_CHAINCTL_PROBE_TIMEOUT=30s MINT_CHAINCTL_PROBE_KILL_AFTER=0.1s \
    bash "$script" >"$tmp/interrupt-output" 2>&1 &
interrupt_pid=$!
for _ in {1..100}; do
    [[ -s "$probe_started" ]] && break
    sleep 0.02
done
[[ -s "$probe_started" ]] || fail 'interrupt test did not reach the chainctl probe'
kill -INT -- "-$interrupt_pid"
for _ in {1..100}; do
    ! kill -0 "$interrupt_pid" 2>/dev/null && break
    sleep 0.02
done
if kill -0 "$interrupt_pid" 2>/dev/null; then
    kill -KILL -- "-$interrupt_pid" 2>/dev/null || true
    fail 'mint-tokens did not exit promptly after SIGINT'
fi
set +e
wait "$interrupt_pid"
interrupt_status=$?
set -e
[[ "$interrupt_status" == 130 ]] || fail "SIGINT returned $interrupt_status instead of 130"
interrupt_probe_pid=$(cat "$probe_started")
if kill -0 "$interrupt_probe_pid" 2>/dev/null; then
    fail 'interrupted chainctl probe is still running'
fi
assert_no_log 'chainctl auth login '
assert_no_log 'mcp-private '
assert_development_untouched

for flags in '' '--force'; do
    read -r -a args <<<"$flags"
    : >"$log"
    rm -rf "$XDG_CONFIG_HOME/chainctl"
    env -u MINT_DEV_ENV bash "$script" "${args[@]}" >"$tmp/dev-default-output" 2>&1
    assert_no_log 'development'
    assert_no_log 'dev.example'
    [[ ! -e "$dev_config" ]] || fail 'the default run wrote a dev config'
    ! grep -Fq 'development' "$tmp/dev-default-output" || fail 'the default run checked the dev env'
done

: >"$log"
rm -rf "$XDG_CONFIG_HOME/chainctl"
MINT_DEV_ENV=alice.dev.example bash "$script" >"$tmp/dev-default-output"
assert_log 'probe skip-auto-login=true audience=https://console-api.alice.dev.example'
assert_log "--config $dev_config auth token"
assert_no_log 'auth login '
grep -Fq 'issuer: https://issuer.alice.dev.example' "$dev_config" || fail 'opt-in dev config is wrong'
[[ $(stat -c %a "$dev_config") == 600 ]] || fail 'dev config is not mode 600'
! grep -Fq SECRET_TOKEN "$tmp/dev-default-output" || fail 'a dev probe token appeared in output'

: >"$log"
if ! MINT_DEV_ENV=dev.example MINT_DEV_AUDIENCES='dev' INVALID_AUDIENCES='prod dev' \
    CHAIN_FAIL_MATCH='auth login --audience=dev' bash "$script" >/dev/null 2>"$tmp/dev-fail-output"; then
    fail 'a dev login failure stopped the run'
fi
grep -Fq 'development login for dev.example failed' "$tmp/dev-fail-output" || fail 'dev failure was not reported'
assert_log "--config $XDG_CONFIG_HOME/chainctl/dev.yaml auth login --audience=dev"
prod_login=$(line_of 'chainctl auth login --audience=prod')
dev_login=$(line_of 'auth login --audience=dev')
mcp_copy=$(line_of 'mcp-private ')
((prod_login < dev_login && dev_login < mcp_copy)) || fail 'dev login ordering is wrong'
assert_log 'docker-credential-cgr'

: >"$log"
MINT_DEV_ENV=dev.example MINT_DEV_AUDIENCES='dev' bash "$script" --force --headless >/dev/null 2>&1
assert_log "--config $XDG_CONFIG_HOME/chainctl/dev.yaml auth login --headless --audience=dev"

github_refresh='gh auth refresh -h github.com --scopes gist,project,repo'
github_login='gh auth login -h github.com -p https --scopes gist,project,repo'
github_syncs() {
    grep -c '^gh-sync$' "$log"
}

: >"$log"
bash "$script" >"$tmp/github-output" 2>&1
grep -Fq '✔ GitHub token has the required scopes.' "$tmp/github-output" || fail 'complete scopes were not reported'
assert_no_log 'gh auth '
[[ $(github_syncs) == 1 ]] || fail 'complete scopes did not sync exactly once'

: >"$log"
GH_SYNC_STATE=missing bash "$script" >"$tmp/github-output" 2>&1
assert_log "$github_refresh"
assert_log 'gh-env browser=unset token=unset'
assert_no_log 'gh auth login '
grep -Fq 'to add project workflow' "$tmp/github-output" || fail 'missing scopes were not reported'
[[ $(github_syncs) == 2 ]] || fail 'the refresh was not followed by a sync'
(($(line_of "$github_refresh") < $(grep -n '^gh-sync$' "$log" | tail -1 | cut -d: -f1))) ||
    fail 'the sync did not run after the refresh'

: >"$log"
GH_SYNC_STATE=logged-out bash "$script" >/dev/null 2>&1
assert_log "$github_login"
assert_no_log 'gh auth refresh '
[[ $(github_syncs) == 2 ]] || fail 'the login was not followed by a sync'

for state in locked broken; do
    : >"$log"
    GH_SYNC_STATE=$state bash "$script" --force >"$tmp/github-output" 2>&1 ||
        fail "a $state GitHub sync stopped the run"
    assert_no_log 'gh auth '
    grep -Fq 'GitHub step failed' "$tmp/github-output" || fail "a $state GitHub sync was not reported"
    assert_log 'mcp-private '
    assert_log 'docker-credential-gcloud'
done
GH_SYNC_STATE=locked bash "$script" >"$tmp/github-output" 2>&1
grep -Fq 'Unlock the keyring' "$tmp/github-output" || fail 'a locked keyring was not explained'

: >"$log"
bash "$script" --force >/dev/null 2>&1
assert_log "$github_refresh"
[[ $(github_syncs) == 2 ]] || fail 'the forced refresh was not followed by a sync'

: >"$log"
GH_SYNC_STATE=missing bash "$script" --headless >/dev/null 2>&1
assert_log "$github_refresh"
assert_log 'gh-env browser=true token=unset'

for after in missing logged-out; do
    : >"$log"
    GH_SYNC_STATE=missing GH_SYNC_AFTER=$after bash "$script" >"$tmp/github-output" 2>&1 ||
        fail 'an incomplete GitHub refresh stopped the run'
    grep -Fq 'GitHub step failed' "$tmp/github-output" || fail "an incomplete refresh ($after) was not reported"
done

: >"$log"
GH_SYNC_STATE=missing GH_LOGIN_EXIT=1 bash "$script" >"$tmp/github-output" 2>&1 ||
    fail 'a failed GitHub refresh stopped the run'
grep -Fq 'GitHub step failed' "$tmp/github-output" || fail 'a failed GitHub refresh was not reported'
[[ $(github_syncs) == 1 ]] || fail 'a failed refresh ran the sync again'
assert_log 'docker-credential-gcloud'

# With no display, the run imports the session variables before any login,
# and warns only when the user manager has no graphical session either.
no_session_warning='No graphical session found'
run_success env -u DISPLAY -u WAYLAND_DISPLAY SESSION_ENV_DISPLAY=wayland-test \
    bash "$script" >"$tmp/session-output" 2>&1
assert_log 'session-env '
[[ $(line_of 'session-env ') -lt $(line_of 'chainctl ') ]] || fail 'session-env ran after chainctl'
! grep -Fq "$no_session_warning" "$tmp/session-output" || fail 'an imported session still warned'
run_success env -u DISPLAY -u WAYLAND_DISPLAY bash "$script" >"$tmp/session-output" 2>&1
grep -Fq "$no_session_warning" "$tmp/session-output" || fail 'a missing session was not reported'
run_success env -u DISPLAY -u WAYLAND_DISPLAY bash "$script" --headless >"$tmp/session-output" 2>&1
! grep -Fq "$no_session_warning" "$tmp/session-output" || fail 'a headless run warned about the session'
run_success env WAYLAND_DISPLAY=wayland-1 bash "$script" >"$tmp/session-output" 2>&1
assert_no_log 'session-env '
! grep -Fq "$no_session_warning" "$tmp/session-output" || fail 'a run with a display warned'

for case in \
    'https://accounts.example/auth?a=1|https://accounts.example/auth?a=1&login_hint=me%2Bx%40example.com' \
    'https://accounts.example/auth|https://accounts.example/auth?login_hint=me%2Bx%40example.com'; do
    : >"$log"
    MINT_LOGIN_HINT='me+x@example.com' bash "$login_browser" "${case%%|*}"
    assert_log "chrome ${case#*|}"
done
: >"$log"
env -u MINT_LOGIN_HINT bash "$login_browser" 'https://accounts.example/auth?a=1'
[[ $(cat "$log") == 'chrome https://accounts.example/auth?a=1' ]] || fail 'login browser changed a URL without a hint'

echo 'mint-tokens tests passed'
