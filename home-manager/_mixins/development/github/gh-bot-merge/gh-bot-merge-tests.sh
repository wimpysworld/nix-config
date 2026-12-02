#!/usr/bin/env bash

# gh-bot-merge-tests: runnable policy and execution test suite for gh-bot-merge.
#
# Can be run standalone:
#   bash home-manager/_mixins/development/github/gh-bot-merge/gh-bot-merge-tests.sh
# or from Nix checkPhase with the built executable passed as $1.

set -uo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
target_bin="${1:-}"
helper_script="${script_dir}/gh-bot-merge.sh"

if [[ -z ${target_bin} && ! -r ${helper_script} ]]; then
	printf 'gh-bot-merge-tests: cannot read %s\n' "${helper_script}" >&2
	exit 1
fi

work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT

stub_dir="${work}/bin"
state_dir="${work}/state"
mkdir -p "${stub_dir}" "${state_dir}"

cat >"${stub_dir}/gh" <<EOF
#!${BASH}
EOF
cat >>"${stub_dir}/gh" <<'STUB'
set -uo pipefail

call_num=$(($(wc -l <"${GH_STUB_STATE}/calls") + 1))
printf '%s\n' "$*" >>"${GH_STUB_STATE}/calls"
: >"${GH_STUB_STATE}/argv-${call_num}"
for arg in "$@"; do
	printf '%s\n' "${arg}" >>"${GH_STUB_STATE}/argv-${call_num}"
done

if [[ $# -ge 2 && $1 == "pr" && $2 == "view" ]]; then
	if [[ -r "${GH_STUB_STATE}/view-exit" ]]; then
		exit "$(cat "${GH_STUB_STATE}/view-exit")"
	fi
	cat "${GH_STUB_STATE}/pr.json"
	exit 0
fi

if [[ $# -ge 2 && $1 == "api" && $2 == "user" ]]; then
	printf '%s\n' "${GH_STUB_VIEWER:-flexiondotorg}"
	exit 0
fi

if [[ $# -ge 3 && $1 == "api" && $2 == "--paginate" && $3 == repos/*/pulls/*/files* ]]; then
	if [[ -r "${GH_STUB_STATE}/files-exit" ]]; then
		exit "$(cat "${GH_STUB_STATE}/files-exit")"
	fi
	jq_expr=""
	for ((i = 1; i <= $#; i++)); do
		if [[ "${!i}" == "--jq" ]]; then
			next=$((i + 1))
			jq_expr="${!next}"
			break
		fi
	done
	if [[ -r "${GH_STUB_STATE}/files-raw.json" ]]; then
		if [[ -n "${jq_expr}" ]]; then
			jq -c "${jq_expr}" "${GH_STUB_STATE}/files-raw.json"
		else
			cat "${GH_STUB_STATE}/files-raw.json"
		fi
	elif [[ -r "${GH_STUB_STATE}/paginated-files.jsonl" ]]; then
		cat "${GH_STUB_STATE}/paginated-files.jsonl"
	fi
	exit 0
fi

if [[ $# -ge 2 && $1 == "api" && $2 == "graphql" ]]; then
	if [[ -r "${GH_STUB_STATE}/graphql-exit" ]]; then
		exit "$(cat "${GH_STUB_STATE}/graphql-exit")"
	fi
	cat "${GH_STUB_STATE}/graphql.json"
	exit 0
fi

if [[ $# -ge 2 && $1 == "api" && " $* " == *"/issues/"*"/timeline"* ]]; then
	if [[ -r "${GH_STUB_STATE}/issue-timeline.json" ]]; then
		cat "${GH_STUB_STATE}/issue-timeline.json"
	else
		printf '[]\n'
	fi
	exit 0
fi

if [[ $# -ge 2 && $1 == "api" && " $* " == *"/actions/runs"* ]]; then
	expected_sha="$(jq -r '.headRefOid // ""' "${GH_STUB_STATE}/pr.json" 2>/dev/null || true)"
	if [[ -n "${expected_sha}" && " $* " != *"head_sha=${expected_sha}"* ]]; then
		printf 'unexpected actions/runs query without expected head_sha=%s: %s\n' "${expected_sha}" "$*" >&2
		exit 98
	fi
	if [[ -r "${GH_STUB_STATE}/actions-runs.json" ]]; then
		cat "${GH_STUB_STATE}/actions-runs.json"
	else
		printf '{"workflow_runs":[]}\n'
	fi
	exit 0
fi

if [[ $# -ge 2 && $1 == "pr" && $2 == "review" ]]; then
	printf '%s\n' "$*" >>"${GH_STUB_STATE}/reviews"
	exit "${GH_STUB_REVIEW_EXIT:-0}"
fi

if [[ $# -ge 2 && $1 == "pr" && $2 == "merge" ]]; then
	printf '%s\n' "$*" >>"${GH_STUB_STATE}/merges"
	if [[ " $* " == *" --admin "* ]]; then
		exit "${GH_STUB_ADMIN_MERGE_EXIT:-0}"
	fi
	exit "${GH_STUB_STD_MERGE_EXIT:-0}"
fi

printf 'unexpected gh stub invocation: %s\n' "$*" >&2
exit 99
STUB
chmod +x "${stub_dir}/gh"

export PATH="${stub_dir}:${PATH}"
export GH_BOT_MERGE_GH_BIN="${stub_dir}/gh"
export GH_STUB_STATE="${state_dir}"

passes=0
failures=0
status=0
stdout=""
stderr=""

pass() {
	passes=$((passes + 1))
	printf 'ok: %s\n' "$1"
}

fail() {
	failures=$((failures + 1))
	printf 'FAIL: %s\n' "$1" >&2
	if [[ -n ${2:-} ]]; then
		printf '      %s\n' "$2" >&2
	fi
}

readonly DEFAULT_HEAD_OID='0123456789abcdef0123456789abcdef01234567'
readonly STALE_HEAD_OID='fedcba9876543210fedcba9876543210fedcba98'

write_graphql_json() {
	local extra_jq="${1:-.}"

	jq -n \
		--arg default_oid "${DEFAULT_HEAD_OID}" \
		'
		{
			data: {
				repository: {
					pullRequest: {
						reviewThreads: {
							pageInfo: {
								hasNextPage: false
							},
							nodes: [
								{ isResolved: true }
							]
						},
						latestOpinionatedReviews: {
							pageInfo: {
								hasNextPage: false
							},
							nodes: []
						}
					}
				}
			}
		} | '"${extra_jq}"'
		| .data.repository.pullRequest.latestOpinionatedReviews.nodes |= map(
			if (type == "object") and (has("commit") | not) then
				. + { commit: { oid: $default_oid } }
			else
				.
			end
		)' >"${state_dir}/graphql.json"
}

reset_stub() {
	rm -f "${state_dir}"/*
	: >"${state_dir}/calls"
	: >"${state_dir}/reviews"
	: >"${state_dir}/merges"
	write_graphql_json
}

write_pr_json() {
	local owner="${1:-wimpysworld}"
	local author="${2:-app/dependabot}"
	local head_ref="${3:-dependabot/nix/nixpkgs-3ec6363}"
	local extra_jq="${4:-.}"

	jq -n \
		--arg owner "${owner}" \
		--arg author "${author}" \
		--arg head_ref "${head_ref}" \
		--arg head_oid "${DEFAULT_HEAD_OID}" \
		'{
			number: 42,
			state: "OPEN",
			isDraft: false,
			mergeable: "MERGEABLE",
			mergeStateStatus: "BLOCKED",
			author: { login: $author },
			headRefName: $head_ref,
			headRefOid: $head_oid,
			headRepositoryOwner: { login: $owner },
			isCrossRepository: false,
			labels: [
				{ name: "dependencies" },
				{ name: "automated" }
			],
			files: [
				{ path: "flake.lock" }
			],
			statusCheckRollup: [
				{
					__typename: "CheckRun",
					name: "Build",
					status: "COMPLETED",
					conclusion: "SUCCESS"
				},
				{
					__typename: "CheckRun",
					name: "Release",
					status: "COMPLETED",
					conclusion: "SKIPPED"
				},
				{
					__typename: "CheckRun",
					name: "Advisory",
					status: "COMPLETED",
					conclusion: "NEUTRAL"
				},
				{
					__typename: "StatusContext",
					context: "ci/status",
					state: "SUCCESS"
				}
			],
			reviewDecision: "REVIEW_REQUIRED"
		} | '"${extra_jq}"' | .changedFiles = (.changedFiles // ((.files // []) | length))' >"${state_dir}/pr.json"
}

run_helper() {
	if [[ -n ${target_bin} ]]; then
		stdout="$("${target_bin}" "$@" 2>"${work}/stderr")"
		status=$?
	else
		stdout="$(bash -euo pipefail "${helper_script}" "$@" 2>"${work}/stderr")"
		status=$?
	fi
	stderr="$(cat "${work}/stderr")"
}

call_count() {
	wc -l <"${state_dir}/calls" | tr -d ' '
}

review_count() {
	wc -l <"${state_dir}/reviews" | tr -d ' '
}

merge_count() {
	wc -l <"${state_dir}/merges" | tr -d ' '
}

assert_cli_rejected() {
	local label="$1"
	shift
	reset_stub
	run_helper "$@"
	if [[ ${status} -ne 64 ]]; then
		fail "${label}" "expected exit 64, got ${status}: ${stderr}"
	elif [[ $(call_count) -ne 0 ]]; then
		fail "${label}" "gh was called despite CLI policy rejection"
	else
		pass "${label}"
	fi
}

assert_pr_rejected() {
	local label="$1"
	local url="$2"
	local expected_substr="${3:-}"
	run_helper "${url}"
	if [[ ${status} -ne 64 ]]; then
		fail "${label}" "expected exit 64, got ${status}: ${stderr}"
	elif [[ $(review_count) -ne 0 || $(merge_count) -ne 0 ]]; then
		fail "${label}" "mutating gh subcommand was called on rejected PR"
	elif [[ -n ${expected_substr} && ${stderr} != *"${expected_substr}"* ]]; then
		fail "${label}" "expected '${expected_substr}' in stderr, got: ${stderr}"
	else
		pass "${label}"
	fi
}

# 1. --help and CLI argument checks
reset_stub
run_helper --help
if [[ ${status} -ne 0 || ${stdout} != *"USAGE"* || ${stdout} != *"trusted-peer"* || ${stdout} != *"team:do-not-merge"* || $(call_count) -ne 0 ]]; then
	fail '--help prints usage and exits 0' "status=${status}"
else
	pass '--help prints usage and exits 0'
fi

assert_cli_rejected 'no arguments'
assert_cli_rejected 'too many arguments' --dry-run https://github.com/wimpysworld/nix-config/pull/42 extra
assert_cli_rejected 'reordered --dry-run after URL' https://github.com/wimpysworld/nix-config/pull/42 --dry-run
assert_cli_rejected 'unknown flag' --admin https://github.com/wimpysworld/nix-config/pull/42
assert_cli_rejected 'flag as URL' --dry-run
assert_cli_rejected 'unknown organization' https://github.com/nixos/nixpkgs/pull/42
assert_cli_rejected 'http scheme' http://github.com/wimpysworld/nix-config/pull/42
assert_cli_rejected 'issues URL instead of pull' https://github.com/wimpysworld/nix-config/issues/42
assert_cli_rejected 'zero PR number' https://github.com/wimpysworld/nix-config/pull/0
assert_cli_rejected 'dot repository' https://github.com/wimpysworld/./pull/42
assert_cli_rejected 'dot-dot repository' https://github.com/wimpysworld/../pull/42
assert_cli_rejected 'extra path segment' https://github.com/wimpysworld/nix-config/pull/42/files

# 2. Metadata state, draft, fork, mergeable, and CI check rejections
url_ww='https://github.com/wimpysworld/nix-config/pull/42'

reset_stub
write_pr_json wimpysworld 'app/dependabot' 'dependabot/nix/nixpkgs-3ec6363' '.state = "CLOSED"'
assert_pr_rejected 'reject closed PR' "${url_ww}" 'not OPEN'

reset_stub
write_pr_json wimpysworld 'app/dependabot' 'dependabot/nix/nixpkgs-3ec6363' '.isDraft = true'
assert_pr_rejected 'reject draft PR' "${url_ww}" 'draft'

reset_stub
write_pr_json wimpysworld 'app/dependabot' 'dependabot/nix/nixpkgs-3ec6363' '.isCrossRepository = true'
assert_pr_rejected 'reject fork PR (isCrossRepository=true)' "${url_ww}" 'fork'

reset_stub
write_pr_json wimpysworld 'app/dependabot' 'dependabot/nix/nixpkgs-3ec6363' '.headRepositoryOwner.login = "attacker-fork"'
assert_pr_rejected 'reject fork PR (mismatched headRepositoryOwner)' "${url_ww}" 'fork'

reset_stub
write_pr_json wimpysworld 'app/dependabot' 'dependabot/nix/nixpkgs-3ec6363' '.mergeable = "CONFLICTING"'
assert_pr_rejected 'reject conflicting PR' "${url_ww}" 'not mergeable'

reset_stub
write_pr_json wimpysworld 'app/dependabot' 'dependabot/nix/nixpkgs-3ec6363' '.headRefOid = ""'
assert_pr_rejected 'reject PR with empty headRefOid' "${url_ww}" 'no headRefOid'

# Catches a merge of a commit pushed after the caller checked the pinned head.
reset_stub
write_pr_json wimpysworld 'github-actions[bot]' 'ci/nix-hash-1.3.3'
run_helper --match-head-commit "${STALE_HEAD_OID}" "${url_ww}"
if [[ ${status} -ne 64 ]]; then
	fail 'reject head that differs from --match-head-commit' "expected exit 64, got ${status}: ${stderr}"
elif [[ $(review_count) -ne 0 || $(merge_count) -ne 0 ]]; then
	fail 'reject head that differs from --match-head-commit' "reviews=$(review_count) merges=$(merge_count)"
else
	pass 'reject head that differs from --match-head-commit'
fi

# Catches an empty or malformed pin that silently disables the head check.
assert_cli_rejected 'empty --match-head-commit' --match-head-commit '' "${url_ww}"
assert_cli_rejected 'non-SHA --match-head-commit' --dry-run --match-head-commit main "${url_ww}"

# Catches a matching pin that is rejected, which stalls every pinned release merge.
reset_stub
write_pr_json wimpysworld 'github-actions[bot]' 'ci/nix-hash-1.3.3' '.reviewDecision = "APPROVED"'
run_helper --dry-run --match-head-commit "${DEFAULT_HEAD_OID}" "${url_ww}"
if [[ ${status} -ne 0 ]]; then
	fail 'dry-run accepts matching --match-head-commit' "status ${status}: ${stderr}"
elif [[ $(review_count) -ne 0 || $(merge_count) -ne 0 ]]; then
	fail 'dry-run accepts matching --match-head-commit' "reviews=$(review_count) merges=$(merge_count)"
else
	pass 'dry-run accepts matching --match-head-commit without mutating'
fi

reset_stub
write_pr_json wimpysworld 'github-actions[bot]' 'ci/nix-hash-1.3.3' '.reviewDecision = "APPROVED"'
run_helper --match-head-commit "${DEFAULT_HEAD_OID}" "${url_ww}"
if [[ ${status} -ne 0 ]]; then
	fail 'merge accepts matching --match-head-commit' "status ${status}: ${stderr}"
elif [[ $(review_count) -ne 0 || $(merge_count) -ne 1 ]]; then
	fail 'merge accepts matching --match-head-commit' "reviews=$(review_count) merges=$(merge_count)"
elif ! grep -q -- "--match-head-commit ${DEFAULT_HEAD_OID}" "${state_dir}/merges"; then
	fail 'merge accepts matching --match-head-commit' "$(cat "${state_dir}/merges")"
else
	pass 'merge accepts matching --match-head-commit and merges once at that commit'
fi

reset_stub
write_pr_json wimpysworld 'app/dependabot' 'dependabot/nix/nixpkgs-3ec6363' '.statusCheckRollup = []'
run_helper "${url_ww}"
if [[ ${status} -ne 0 ]]; then
	fail 'accept empty statusCheckRollup on dependabot PR' "status ${status}: ${stderr}"
elif [[ $(review_count) -ne 1 || $(merge_count) -ne 1 ]]; then
	fail 'accept empty statusCheckRollup on dependabot PR approves and merges once' \
		"reviews=$(review_count) merges=$(merge_count)"
else
	pass 'accept empty statusCheckRollup on dependabot PR when repository has no CI'
fi

reset_stub
write_pr_json wimpysworld 'github-actions[bot]' 'update_flake_lock_action' '.statusCheckRollup = []'
run_helper "${url_ww}"
if [[ ${status} -ne 0 ]]; then
	fail 'accept empty statusCheckRollup on github-actions PR' "status ${status}: ${stderr}"
elif [[ $(review_count) -ne 1 || $(merge_count) -ne 1 ]]; then
	fail 'accept empty statusCheckRollup on github-actions PR approves and merges once' \
		"reviews=$(review_count) merges=$(merge_count)"
else
	pass 'accept empty statusCheckRollup on github-actions PR when repository has no CI'
fi

reset_stub
write_pr_json wimpysworld 'sith-skrye' 'fix/no-ci-repo' '.files = [{path: "README.md"}] | .statusCheckRollup = []'
GH_STUB_VIEWER=sith-zannah run_helper "${url_ww}"
if [[ ${status} -ne 0 ]]; then
	fail 'accept empty statusCheckRollup on trusted-peer PR' "status ${status}: ${stderr}"
elif [[ $(review_count) -ne 1 || $(merge_count) -ne 1 ]]; then
	fail 'accept empty statusCheckRollup on trusted-peer PR approves and merges once' \
		"reviews=$(review_count) merges=$(merge_count)"
else
	pass 'accept empty statusCheckRollup on trusted-peer PR when repository has no CI'
fi

reset_stub
write_pr_json wimpysworld 'flexiondotorg' 'chainctl-0.2.391' \
	'.files = [{path: "pkgs/chainctl/default.nix"}] | .statusCheckRollup = []'
assert_pr_rejected 'reject empty statusCheckRollup on freshener PR' "${url_ww}" 'no statusCheckRollup entries'

reset_stub
write_pr_json wimpysworld 'app/dependabot' 'dependabot/nix/nixpkgs-3ec6363' \
	'.statusCheckRollup += [{__typename: "CheckRun", name: "Nix ❄️", status: "COMPLETED", conclusion: "FAILURE"}]'
assert_pr_rejected 'reject unapproved failing CheckRun and name check' "${url_ww}" 'Nix ❄️'

reset_stub
write_pr_json wimpysworld 'app/dependabot' 'dependabot/nix/nixpkgs-3ec6363' \
	'.statusCheckRollup += [{__typename: "CheckRun", name: "Nix ❄️", status: "COMPLETED", conclusion: "FAILURE"}]'
write_graphql_json '.data.repository.pullRequest.latestOpinionatedReviews.nodes = [{author: {login: "sith-zannah"}, state: "APPROVED", commit: {oid: "'"${STALE_HEAD_OID}"'"}}]'
assert_pr_rejected 'reject failing CheckRun on dependabot PR when peer approval commit is stale' "${url_ww}" 'Nix ❄️'

reset_stub
write_pr_json wimpysworld 'app/dependabot' 'dependabot/nix/nixpkgs-3ec6363' \
	'.statusCheckRollup += [{__typename: "CheckRun", name: "Nix ❄️", status: "COMPLETED", conclusion: "FAILURE"}]'
write_graphql_json '.data.repository.pullRequest.latestOpinionatedReviews.nodes = [{author: {login: "sith-zannah"}, state: "APPROVED", commit: {oid: "'"${DEFAULT_HEAD_OID}"'"}}]'
GH_STUB_VIEWER=sith-zannah run_helper "${url_ww}"
if [[ ${status} -ne 0 ]]; then
	fail 'accept dependabot PR with unrelated failing CheckRun after commit-pinned peer approval' "status ${status}: ${stderr}"
elif [[ $(review_count) -ne 0 || $(merge_count) -ne 1 ]]; then
	fail 'dependabot PR with prior commit-pinned peer approval skips duplicate review and merges once' \
		"reviews=$(review_count) merges=$(merge_count)"
else
	pass 'accept dependabot PR with unrelated failing CheckRun when trusted peer approved headRefOid'
fi

reset_stub
write_pr_json wimpysworld 'github-actions[bot]' 'update_flake_lock_action' \
	'.statusCheckRollup += [{__typename: "CheckRun", name: "Publish", status: "COMPLETED", conclusion: "FAILURE"}]'
write_graphql_json '.data.repository.pullRequest.latestOpinionatedReviews.nodes = [{author: {login: "sith-skrye"}, state: "APPROVED", commit: {oid: "'"${DEFAULT_HEAD_OID}"'"}}]'
GH_STUB_VIEWER=sith-skrye run_helper "${url_ww}"
if [[ ${status} -ne 0 ]]; then
	fail 'accept github-actions PR with unrelated failing CheckRun after commit-pinned peer approval' "status ${status}: ${stderr}"
elif [[ $(review_count) -ne 0 || $(merge_count) -ne 1 ]]; then
	fail 'github-actions PR with prior commit-pinned peer approval skips duplicate review and merges once' \
		"reviews=$(review_count) merges=$(merge_count)"
else
	pass 'accept github-actions PR with unrelated failing CheckRun when trusted peer approved headRefOid'
fi

reset_stub
write_pr_json wimpysworld 'app/dependabot' 'dependabot/nix/nixpkgs-3ec6363' \
	'.statusCheckRollup += [{__typename: "CheckRun", name: "Nix ❄️", status: "COMPLETED", conclusion: "FAILURE"}, {__typename: "CheckRun", name: "Test Suite", status: "IN_PROGRESS", conclusion: null}]'
write_graphql_json '.data.repository.pullRequest.latestOpinionatedReviews.nodes = [{author: {login: "sith-zannah"}, state: "APPROVED", commit: {oid: "'"${DEFAULT_HEAD_OID}"'"}}]'
assert_pr_rejected 'reject dependabot PR with in_progress CheckRun even when approved by trusted peer' "${url_ww}" 'Test Suite'

reset_stub
write_pr_json wimpysworld 'sith-skrye' 'fix/failing-ci' \
	'.files = [{path: "Cargo.lock"}] | .reviewDecision = "APPROVED" | .statusCheckRollup += [{__typename: "CheckRun", name: "Nix ❄️", status: "COMPLETED", conclusion: "FAILURE"}]'
write_graphql_json '.data.repository.pullRequest.latestOpinionatedReviews.nodes = [{author: {login: "sith-zannah"}, state: "APPROVED", commit: {oid: "'"${DEFAULT_HEAD_OID}"'"}}]'
GH_STUB_VIEWER=sith-zannah assert_pr_rejected 'reject trusted-peer PR with failing CheckRun even when approved' "${url_ww}" 'Nix ❄️'

reset_stub
write_pr_json wimpysworld 'app/dependabot' 'dependabot/nix/nixpkgs-3ec6363' \
	'.statusCheckRollup += [{__typename: "CheckRun", name: "Test Suite", status: "IN_PROGRESS", conclusion: null}]'
assert_pr_rejected 'reject in_progress CheckRun and name check' "${url_ww}" 'Test Suite'

reset_stub
write_pr_json wimpysworld 'app/dependabot' 'dependabot/nix/nixpkgs-3ec6363' \
	'.statusCheckRollup += [{__typename: "StatusContext", context: "external/gate", state: "PENDING"}]'
assert_pr_rejected 'reject pending StatusContext and name check' "${url_ww}" 'external/gate'

# 3. Author & branch policy rejections
reset_stub
write_pr_json wimpysworld 'mallory' 'dependabot/nix/nixpkgs-3ec6363'
assert_pr_rejected 'reject untrusted author on dependabot branch' "${url_ww}" 'does not match'

reset_stub
write_pr_json wimpysworld 'dependabot[bot]' 'feature/not-dependabot'
assert_pr_rejected 'reject dependabot author on non-dependabot branch' "${url_ww}" 'does not match'

reset_stub
write_pr_json wimpysworld 'github-actions[bot]' 'feature/arbitrary-branch'
assert_pr_rejected 'reject github-actions author on arbitrary branch' "${url_ww}" 'does not match'

# 4. Freshener policy rejections
reset_stub
write_pr_json wimpysworld 'flexiondotorg' 'chainctl-0.2.391' \
	'.files = [{path: "pkgs/chainctl/default.nix"}]'
assert_pr_rejected 'reject freshener PR outside wimpysworld/nix-config' \
	'https://github.com/wimpysworld/nyala/pull/42' 'requires an APPROVED review from another trusted peer'

reset_stub
write_pr_json wimpysworld 'flexiondotorg' 'chainctl-0.2.391' \
	'.labels = [{name: "dependencies"}] | .files = [{path: "pkgs/chainctl/default.nix"}]'
GH_STUB_VIEWER=sith-zannah assert_pr_rejected \
	'reject freshener PR missing automated label' "${url_ww}" 'does not match'

reset_stub
write_pr_json wimpysworld 'flexiondotorg' 'chainctl-0.2.391' \
	'.files = [{path: "pkgs/chainctl/default.nix"}, {path: ".github/workflows/freshener.yml"}]'
GH_STUB_VIEWER=sith-zannah assert_pr_rejected \
	'reject freshener PR touching workflow file' "${url_ww}" 'does not match'

# 5. Trusted-peer policy: reviewThreads, latestOpinionatedReviews, and peer review
for peer_case in 'flexiondotorg:sith-zannah' 'sith-skrye:sith-zannah' 'sith-traya:sith-skrye' 'sith-zannah:sith-traya'; do
	author="${peer_case%%:*}"
	viewer="${peer_case##*:}"
	reset_stub
	write_pr_json wimpysworld "${author}" "feat/${author}-change" '.labels = [] | .files = [{path: "src/main.rs"}]'
	GH_STUB_VIEWER="${viewer}" run_helper --dry-run "${url_ww}"
	if [[ ${status} -ne 0 ]]; then
		fail "trusted-peer dry-run ${author} reviewed by ${viewer}" "status ${status}: ${stderr}"
	elif [[ ${stdout} != *"class=trusted-peer"* || ${stdout} != *"--approve=yes"* ]]; then
		fail "trusted-peer dry-run output ${author} reviewed by ${viewer}" "stdout: ${stdout}"
	elif [[ $(review_count) -ne 0 || $(merge_count) -ne 0 ]]; then
		fail "trusted-peer dry-run did not mutate ${author}" "reviews=$(review_count) merges=$(merge_count)"
	else
		pass "trusted-peer dry-run accepts ${author} reviewed by ${viewer} without mutating"
	fi
done

for author in flexiondotorg sith-skrye; do
	reset_stub
	write_pr_json wimpysworld "${author}" "feat/${author}-merge" '.labels = [] | .files = [{path: "src/main.rs"}]'
	GH_STUB_VIEWER=sith-zannah run_helper "${url_ww}"
	if [[ ${status} -ne 0 ]]; then
		fail "sith-zannah merges trusted-peer PR by ${author}" "status ${status}: ${stderr}"
	elif [[ $(review_count) -ne 1 || $(merge_count) -ne 1 ]]; then
		fail "sith-zannah approves and merges trusted-peer PR by ${author} once" \
			"reviews=$(review_count) merges=$(merge_count)"
	else
		pass "sith-zannah approves and merges trusted-peer PR by ${author} with 0 unresolved threads and green CI"
	fi
done

reset_stub
write_pr_json wimpysworld 'sith-skrye' 'fix/security-update' '.files = [{path: "Cargo.lock"}]'
GH_STUB_VIEWER=flexiondotorg run_helper "${url_ww}"
if [[ ${status} -ne 0 ]]; then
	fail 'authorised operator merges trusted-peer PR' "status ${status}: ${stderr}"
elif [[ $(review_count) -ne 1 || $(merge_count) -ne 1 ]]; then
	fail 'authorised operator approves and merges trusted-peer PR once' "reviews=$(review_count) merges=$(merge_count)"
else
	pass 'authorised operator approves and merges trusted-peer PR'
fi

reset_stub
write_pr_json wimpysworld 'sith-skrye' 'fix/unresolved-thread' '.files = [{path: "Cargo.lock"}]'
write_graphql_json '.data.repository.pullRequest.reviewThreads.nodes = [{isResolved: true}, {isResolved: false}]'
GH_STUB_VIEWER=sith-zannah assert_pr_rejected \
	'reject trusted-peer PR with unresolved review thread' "${url_ww}" 'has 1 unresolved review thread(s)'

reset_stub
write_pr_json wimpysworld 'app/dependabot' 'dependabot/nix/nixpkgs-3ec6363'
write_graphql_json '.data.repository.pullRequest.reviewThreads.nodes = [{isResolved: true}, {isResolved: false}]'
assert_pr_rejected \
	'reject dependabot PR with unresolved review thread' "${url_ww}" 'has 1 unresolved review thread(s)'

reset_stub
write_pr_json wimpysworld 'github-actions[bot]' 'update_flake_lock_action' '.reviewDecision = "APPROVED"'
write_graphql_json '.data.repository.pullRequest.reviewThreads.nodes = [{isResolved: false}]'
assert_pr_rejected \
	'reject github-actions PR with unresolved review thread' "${url_ww}" 'has 1 unresolved review thread(s)'

reset_stub
write_pr_json wimpysworld 'flexiondotorg' 'chainctl-0.2.391' \
	'.files = [{path: "pkgs/chainctl/default.nix"}]'
write_graphql_json '.data.repository.pullRequest.reviewThreads.nodes = [{isResolved: false}]'
assert_pr_rejected \
	'reject freshener PR with unresolved review thread' "${url_ww}" 'has 1 unresolved review thread(s)'

reset_stub
write_pr_json wimpysworld 'sith-skrye' 'fix/too-many-threads' '.files = [{path: "Cargo.lock"}]'
write_graphql_json '.data.repository.pullRequest.reviewThreads.pageInfo.hasNextPage = true'
GH_STUB_VIEWER=sith-zannah assert_pr_rejected \
	'reject trusted-peer PR when reviewThreads hasNextPage is true' "${url_ww}" \
	'more than 100 review threads or 50 opinionated reviews'

reset_stub
write_pr_json wimpysworld 'sith-skrye' 'fix/too-many-reviews' '.files = [{path: "Cargo.lock"}]'
write_graphql_json '.data.repository.pullRequest.latestOpinionatedReviews.pageInfo.hasNextPage = true'
GH_STUB_VIEWER=sith-zannah assert_pr_rejected \
	'reject trusted-peer PR when latestOpinionatedReviews hasNextPage is true' "${url_ww}" \
	'more than 100 review threads or 50 opinionated reviews'

reset_stub
write_pr_json wimpysworld 'sith-skrye' 'fix/changes-requested' '.files = [{path: "Cargo.lock"}]'
write_graphql_json '.data.repository.pullRequest.latestOpinionatedReviews.nodes = [{author: {login: "sith-traya"}, state: "CHANGES_REQUESTED"}]'
GH_STUB_VIEWER=sith-zannah assert_pr_rejected \
	'reject trusted-peer PR when latestOpinionatedReviews has CHANGES_REQUESTED' "${url_ww}" 'requesting changes'

reset_stub
write_pr_json wimpysworld 'sith-skrye' 'fix/self-merge' '.files = [{path: "Cargo.lock"}]'
GH_STUB_VIEWER=sith-skrye assert_pr_rejected \
	'reject trusted-peer self-merge without peer approval' "${url_ww}" \
	'pull request #42 authored by sith-skrye requires an APPROVED review from another trusted peer before merging'

reset_stub
write_pr_json wimpysworld 'sith-skrye' 'fix/self-merge-approved' '.files = [{path: "Cargo.lock"}] | .reviewDecision = "APPROVED"'
write_graphql_json '.data.repository.pullRequest.latestOpinionatedReviews.nodes = [{author: {login: "sith-zannah"}, state: "APPROVED", commit: {oid: "'"${DEFAULT_HEAD_OID}"'"}}]'
GH_STUB_VIEWER=sith-skrye run_helper "${url_ww}"
if [[ ${status} -ne 0 ]]; then
	fail 'accept trusted-peer self-merge when approved by sith-zannah' "status ${status}: ${stderr}"
elif [[ $(review_count) -ne 0 || $(merge_count) -ne 1 ]]; then
	fail 'trusted-peer self-merge skips review and calls merge once' \
		"reviews=$(review_count) merges=$(merge_count)"
else
	pass 'accept trusted-peer self-merge when another trusted peer (sith-zannah) has APPROVED it'
fi

reset_stub
write_pr_json wimpysworld 'sith-skrye' 'fix/self-merge-stale-approval' '.files = [{path: "Cargo.lock"}] | .reviewDecision = "APPROVED"'
write_graphql_json '.data.repository.pullRequest.latestOpinionatedReviews.nodes = [{author: {login: "sith-zannah"}, state: "APPROVED", commit: {oid: "'"${STALE_HEAD_OID}"'"}}]'
GH_STUB_VIEWER=sith-skrye assert_pr_rejected \
	'reject trusted-peer self-merge when peer approval commit.oid is stale' "${url_ww}" \
	"stale peer approval on commit ${STALE_HEAD_OID} (expected headRefOid ${DEFAULT_HEAD_OID})"

reset_stub
write_pr_json wimpysworld 'sith-skrye' 'fix/peer-viewer-stale-approval' '.files = [{path: "Cargo.lock"}] | .reviewDecision = "APPROVED"'
write_graphql_json '.data.repository.pullRequest.latestOpinionatedReviews.nodes = [{author: {login: "sith-traya"}, state: "APPROVED", commit: {oid: "'"${STALE_HEAD_OID}"'"}}]'
GH_STUB_VIEWER=sith-zannah run_helper "${url_ww}"
if [[ ${status} -ne 0 ]]; then
	fail 'trusted-peer viewer re-approves when prior peer approval commit.oid is stale' "status ${status}: ${stderr}"
elif [[ $(review_count) -ne 1 || $(merge_count) -ne 1 ]]; then
	fail 'trusted-peer viewer issues fresh --approve when prior approval is stale' \
		"reviews=$(review_count) merges=$(merge_count)"
else
	pass 'trusted-peer viewer issues fresh --approve when prior peer approval is on an older commit'
fi

reset_stub
write_pr_json wimpysworld 'sith-skrye' 'fix/unauthorised-reviewer' '.files = [{path: "Cargo.lock"}]'
GH_STUB_VIEWER=mallory assert_pr_rejected 'reject unauthorised trusted-peer viewer' "${url_ww}" 'not authorised'

for pkg in roamgate herdr-ctx-bar herdr-disp-model; do
	reset_stub
	write_pr_json wimpysworld 'sith-skrye' "fix/${pkg}" \
		'.files = [{path: ("pkgs/" + "'"${pkg}"'" + "/default.nix")}]'
	GH_STUB_VIEWER=sith-zannah run_helper "${url_ww}"
	if [[ ${status} -ne 0 ]]; then
		fail "accept trusted-peer change to ${pkg} when reviewed by peer" "status ${status}: ${stderr}"
	elif [[ $(review_count) -ne 1 || $(merge_count) -ne 1 ]]; then
		fail "trusted-peer change to ${pkg} approves and merges once" \
			"reviews=$(review_count) merges=$(merge_count)"
	else
		pass "accept trusted-peer change to ${pkg} when reviewed by peer"
	fi
done

reset_stub
write_pr_json wimpysworld 'sith-skrye' 'fix/large-change' \
	'.files = [{path: "src/main.rs"}] | .changedFiles = 101'
GH_STUB_VIEWER=sith-zannah assert_pr_rejected \
	'reject trusted-peer PR when paginated file list is still incomplete' "${url_ww}" 'changed file list is incomplete'
if grep -q 'changedFiles' "${state_dir}/argv-1"; then
	pass 'request changedFiles with pull request metadata'
else
	fail 'request changedFiles with pull request metadata' "$(cat "${state_dir}/argv-1")"
fi

reset_stub
write_pr_json wimpysworld 'sith-skrye' 'fix/large-change-complete' \
	'.files = [{path: "docs/file-1.md"}] | .changedFiles = 101'
jq -n '[range(1; 102) | {filename: ("docs/file-\(.).md"), previous_filename: null, status: "modified"}]' \
	>"${state_dir}/files-raw.json"
GH_STUB_VIEWER=sith-zannah run_helper --dry-run "${url_ww}"
if [[ ${status} -ne 0 ]]; then
	fail 'accept trusted-peer PR >100 files when paginated REST files complete list' "status ${status}: ${stderr}"
else
	pass 'accept trusted-peer PR >100 files when paginated REST files complete list'
fi
if grep -qF '.[] | {path: (.filename // ""), previousPath: (.previous_filename // ""), changeType: ((.status // "") | ascii_upcase)}' "${state_dir}/argv-2"; then
	pass 'pass expected jq filter to paginated files endpoint'
else
	fail 'pass expected jq filter to paginated files endpoint' "$(cat "${state_dir}/argv-2" 2>/dev/null || true)"
fi

reset_stub
write_pr_json wimpysworld 'sith-skrye' 'fix/large-change-mismatch' \
	'.files = [{path: "docs/file-1.md"}] | .changedFiles = 101'
jq -n '[range(1; 103) | {filename: ("docs/file-\(.).md"), previous_filename: null, status: "modified"}]' \
	>"${state_dir}/files-raw.json"
GH_STUB_VIEWER=sith-zannah assert_pr_rejected \
	'reject trusted-peer PR when paginated file count mismatches changedFiles' "${url_ww}" 'changed file list is incomplete'

reset_stub
write_pr_json wimpysworld 'sith-skrye' 'fix/large-change-duplicate' \
	'.files = [{path: "docs/file-1.md"}] | .changedFiles = 101'
jq -n '[range(1; 101) | {filename: ("docs/file-\(.).md"), previous_filename: null, status: "modified"}] + [{filename: "docs/file-1.md", previous_filename: null, status: "modified"}]' \
	>"${state_dir}/files-raw.json"
GH_STUB_VIEWER=sith-zannah assert_pr_rejected \
	'reject trusted-peer PR when paginated file list contains duplicate paths' "${url_ww}" 'changed file list is incomplete'

reset_stub
write_pr_json wimpysworld 'sith-skrye' 'fix/large-change-safe-rename' \
	'.files = [{path: "docs/file-1.md"}] | .changedFiles = 101'
jq -n '[range(1; 101) | {filename: ("docs/file-\(.).md"), previous_filename: null, status: "modified"}] + [{filename: "docs/new-name.md", previous_filename: "docs/old-name.md", status: "renamed"}]' \
	>"${state_dir}/files-raw.json"
GH_STUB_VIEWER=sith-zannah run_helper --dry-run "${url_ww}"
if [[ ${status} -ne 0 ]]; then
	fail 'accept >100-file PR when REST rename has safe previous_filename' "status=${status} stderr=${stderr}"
else
	pass 'accept >100-file PR when REST rename has safe previous_filename'
fi

# 6. Valid Dependabot PRs (--dry-run and full merge across allowed owners)
for owner in wimpysworld linuxmatters quickemu-project flexiondotorg; do
	reset_stub
	write_pr_json "${owner}" 'dependabot[bot]' 'dependabot/github_actions/actions/checkout-7'
	run_helper --dry-run "https://github.com/${owner}/repo/pull/42/"
	if [[ ${status} -ne 0 ]]; then
		fail "dry-run dependabot on ${owner}" "status ${status}: ${stderr}"
	elif [[ ${stdout} != *"class=dependabot"* || ${stdout} != *"--approve=yes"* ]]; then
		fail "dry-run dependabot output on ${owner}" "stdout: ${stdout}"
	elif [[ $(review_count) -ne 0 || $(merge_count) -ne 0 ]]; then
		fail "dry-run dependabot did not mutate on ${owner}" "reviews=$(review_count) merges=$(merge_count)"
	else
		pass "dry-run accepts dependabot[bot] on ${owner} without mutating"
	fi
done

reset_stub
write_pr_json linuxmatters 'app/dependabot' 'dependabot/nix/nixpkgs-3ec6363'
run_helper 'https://github.com/linuxmatters/jive-vocals/pull/42'
if [[ ${status} -ne 0 ]]; then
	fail 'merge app/dependabot PR' "status ${status}: ${stderr}"
elif [[ $(review_count) -ne 1 || $(merge_count) -ne 1 ]]; then
	fail 'merge app/dependabot PR calls review once and merge once' "reviews=$(review_count) merges=$(merge_count)"
elif grep -q -- '--admin' "${state_dir}/merges"; then
	fail 'merge app/dependabot PR tries non-admin squash merge first' "$(cat "${state_dir}/merges")"
elif ! grep -q -- "--squash --delete-branch --match-head-commit ${DEFAULT_HEAD_OID}" "${state_dir}/merges"; then
	fail 'merge app/dependabot PR passes --match-head-commit' "$(cat "${state_dir}/merges")"
else
	pass 'merge app/dependabot PR approves and squash-merges with --match-head-commit without --admin when allowed'
fi

# 7. Fallback to --admin when ruleset rejects non-admin merge after approval
reset_stub
write_pr_json wimpysworld 'app/dependabot' 'dependabot/nix/nixpkgs-3ec6363'
GH_STUB_STD_MERGE_EXIT=1 run_helper "${url_ww}"
if [[ ${status} -ne 0 ]]; then
	fail 'fallback to --admin merge' "status ${status}: ${stderr}"
elif [[ $(review_count) -ne 1 || $(merge_count) -ne 2 ]]; then
	fail 'fallback to --admin merge tries standard then --admin' "reviews=$(review_count) merges=$(merge_count)"
elif ! head -n 1 "${state_dir}/merges" | grep -q -- "--squash --delete-branch --match-head-commit ${DEFAULT_HEAD_OID}"; then
	fail 'fallback first merge call uses --match-head-commit' "$(cat "${state_dir}/merges")"
elif ! tail -n 1 "${state_dir}/merges" | grep -q -- "--admin --squash --delete-branch --match-head-commit ${DEFAULT_HEAD_OID}"; then
	fail 'fallback second merge call uses --admin and --match-head-commit' "$(cat "${state_dir}/merges")"
else
	pass 'fallback to --admin passes --match-head-commit on both standard and --admin merge calls'
fi

# 8. Valid GitHub Actions automated update branches
for ga_branch in update_flake_lock_action ci/update-electron-toolchain ci/nix-hash-1.3.2 tailor-alter freshen/packages; do
	reset_stub
	write_pr_json wimpysworld 'github-actions[bot]' "${ga_branch}" '.reviewDecision = "APPROVED"'
	run_helper "${url_ww}"
	if [[ ${status} -ne 0 ]]; then
		fail "github-actions branch ${ga_branch}" "status ${status}: ${stderr}"
	elif [[ $(review_count) -ne 0 || $(merge_count) -ne 1 ]]; then
		fail "github-actions branch ${ga_branch} skips approve when already APPROVED" \
			"reviews=$(review_count) merges=$(merge_count)"
	else
		pass "github-actions[bot] on '${ga_branch}' merges cleanly"
	fi
done

# 9. Valid wimpysworld/nix-config Freshener PRs (self-authored by flexiondotorg)
for pkg in brave chainctl claude-themes-catppuccin defold handy herdr-ctx-bar herdr-disp-model lan-mouse manuscript moltis openusage roamgate silo-server weave wolfictl yam; do
	reset_stub
	pkg_file="pkgs/${pkg}/default.nix"
	if [[ ${pkg} == "brave" ]]; then
		pkg_file="pkgs/brave/release.nix"
	fi
	write_pr_json wimpysworld 'flexiondotorg' "${pkg}-1.2.3" \
		".files = [{path: \"${pkg_file}\"}, {path: \"flake.lock\"}]"
	run_helper --dry-run "${url_ww}"
	if [[ ${status} -ne 0 ]]; then
		fail "freshener dry-run ${pkg}" "status ${status}: ${stderr}"
	elif [[ ${stdout} != *"class=freshener"* || ${stdout} != *"--approve=no"* || ${stdout} != *"--admin=yes"* ]]; then
		fail "freshener dry-run output ${pkg}" "stdout: ${stdout}"
	else
		pass "freshener dry-run accepts ${pkg} with --approve=no --admin=yes"
	fi
done

reset_stub
write_pr_json wimpysworld 'flexiondotorg' 'chainctl-0.2.391' \
	'.files = [{path: "pkgs/chainctl/default.nix"}]'
run_helper "${url_ww}"
if [[ ${status} -ne 0 ]]; then
	fail 'freshener merge execution' "status ${status}: ${stderr}"
elif [[ $(review_count) -ne 0 || $(merge_count) -ne 1 ]]; then
	fail 'freshener merge skips self-approval and runs admin merge once' \
		"reviews=$(review_count) merges=$(merge_count)"
elif ! grep -q -- "--admin --squash --delete-branch --match-head-commit ${DEFAULT_HEAD_OID}" "${state_dir}/merges"; then
	fail 'freshener merge uses --admin --squash --delete-branch --match-head-commit' "$(cat "${state_dir}/merges")"
else
	pass 'freshener PR by viewer skips self-approval and merges with --admin and --match-head-commit'
fi

reset_stub
write_pr_json Oval-Tutu 'dependabot[bot]' 'dependabot/go_modules/ebitengine-2.8.0'
run_helper --dry-run "https://github.com/Oval-Tutu/game/pull/42"
if [[ ${status} -ne 0 ]]; then
	fail 'Oval-Tutu mixed-case URL dry-run' "status ${status}: ${stderr}"
else
	pass 'dry-run accepts mixed-case Oval-Tutu URL and owner login'
fi

reset_stub
write_pr_json Oval-Tutu 'dependabot[bot]' 'dependabot/go_modules/ebitengine-2.8.0'
run_helper --dry-run "https://github.com/oval-tutu/game/pull/42"
if [[ ${status} -ne 0 ]]; then
	fail 'oval-tutu lowercase URL against Oval-Tutu owner login' "status ${status}: ${stderr}"
else
	pass 'dry-run accepts lowercase oval-tutu URL when GitHub returns Oval-Tutu owner login'
fi

reset_stub
write_pr_json wimpysworld 'community-dev' 'fix-typo' \
	'.isCrossRepository = true | .headRepositoryOwner.login = "community-dev" | .additions = 10 | .deletions = 2 | .changedFiles = 1 | .files = [{path: "README.md"}]'
run_helper --dry-run "https://github.com/wimpysworld/tailor/pull/42"
if [[ ${status} -ne 0 || ${stdout} != *"class=community"* ]]; then
	fail 'small non-sensitive community fork PR accepted' "status ${status} stdout=${stdout} stderr=${stderr}"
else
	pass 'dry-run accepts small non-sensitive community fork PR as community'
fi

for sensitive_path in "npins/sources.json" ".github/dependabot.yml" "renovate.json" "foo.gemspec" ".goreleaser.yml" ".goreleaser.yaml" ".envrc"; do
	reset_stub
	write_pr_json wimpysworld 'community-dev' 'edit-sensitive' \
		".isCrossRepository = true | .headRepositoryOwner.login = \"community-dev\" | .additions = 5 | .deletions = 1 | .changedFiles = 1 | .files = [{path: \"${sensitive_path}\"}]"
	run_helper --dry-run "https://github.com/wimpysworld/tailor/pull/42"
	if [[ ${status} -ne 64 ]]; then
		fail "reject community PR touching ${sensitive_path}" "status ${status} stdout=${stdout}"
	else
		pass "reject community PR touching ${sensitive_path}"
	fi
done

reset_stub
write_pr_json wimpysworld 'community-dev' 'rename-workflow' \
	'.isCrossRepository = true | .headRepositoryOwner.login = "community-dev" | .additions = 1 | .deletions = 1 | .changedFiles = 1 | .files = [{path: "notes.txt", changeType: "RENAMED"}]'
cat >"${state_dir}/files-raw.json" <<'EOF'
[{"filename":"notes.txt","previous_filename":".github/workflows/build.yml","status":"renamed"}]
EOF
run_helper --dry-run "https://github.com/wimpysworld/tailor/pull/42"
if [[ ${status} -ne 64 ]]; then
	fail 'reject community PR renaming sensitive workflow to benign path' "status ${status} stdout=${stdout}"
else
	pass 'reject community PR renaming sensitive workflow to benign path'
fi

reset_stub
write_pr_json wimpysworld 'community-dev' 'large-labeled' \
	'.isCrossRepository = true | .headRepositoryOwner.login = "community-dev" | .additions = 400 | .deletions = 50 | .changedFiles = 1 | .labels = [{name: "team:merge"}] | .files = [{path: "README.md"}]'
cat >"${state_dir}/issue-timeline.json" <<EOF
[{"event":"committed","sha":"${DEFAULT_HEAD_OID}"},{"event":"labeled","label":{"name":"team:merge"},"actor":{"login":"untrusted-triage"}}]
EOF
run_helper --dry-run "https://github.com/wimpysworld/tailor/pull/42"
if [[ ${status} -ne 64 ]]; then
	fail 'reject team:merge label applied by untrusted actor' "status ${status} stdout=${stdout}"
else
	pass 'reject team:merge label applied by untrusted actor'
fi

reset_stub
write_pr_json wimpysworld 'community-dev' 'large-labeled-stale' \
	'.isCrossRepository = true | .headRepositoryOwner.login = "community-dev" | .additions = 400 | .deletions = 50 | .changedFiles = 1 | .labels = [{name: "team:merge"}] | .files = [{path: "README.md"}]'
cat >"${state_dir}/issue-timeline.json" <<EOF
[{"event":"committed","sha":"${STALE_HEAD_OID}"},{"event":"labeled","label":{"name":"team:merge"},"actor":{"login":"flexiondotorg"}},{"event":"committed","sha":"${DEFAULT_HEAD_OID}"}]
EOF
run_helper --dry-run "https://github.com/wimpysworld/tailor/pull/42"
if [[ ${status} -ne 64 ]]; then
	fail 'reject team:merge label followed by post-label commit in timeline' "status ${status} stdout=${stdout}"
else
	pass 'reject team:merge label followed by post-label commit in timeline'
fi

reset_stub
write_pr_json wimpysworld 'community-dev' 'large-labeled-valid' \
	'.isCrossRepository = true | .headRepositoryOwner.login = "community-dev" | .additions = 400 | .deletions = 50 | .changedFiles = 1 | .labels = [{name: "team:merge"}] | .files = [{path: "README.md"}]'
cat >"${state_dir}/issue-timeline.json" <<EOF
[{"event":"committed","sha":"${DEFAULT_HEAD_OID}"},{"event":"labeled","label":{"name":"team:merge"},"actor":{"login":"flexiondotorg"}}]
EOF
run_helper --dry-run "https://github.com/wimpysworld/tailor/pull/42"
if [[ ${status} -ne 0 || ${stdout} != *"class=community"* ]]; then
	fail 'accept verified fresh team:merge label on community PR' "status ${status} stdout=${stdout} stderr=${stderr}"
else
	pass 'accept verified fresh team:merge label on community PR'
fi

reset_stub
write_pr_json wimpysworld 'community-dev' 'held-workflow' \
	'.isCrossRepository = true | .headRepositoryOwner.login = "community-dev" | .additions = 10 | .deletions = 2 | .changedFiles = 1 | .statusCheckRollup = [] | .files = [{path: "README.md"}]'
cat >"${state_dir}/actions-runs.json" <<'EOF'
{"workflow_runs":[{"name":"CI","status":"completed","conclusion":"action_required"}]}
EOF
run_helper --dry-run "https://github.com/wimpysworld/tailor/pull/42"
if [[ ${status} -ne 64 ]]; then
	fail 'reject community PR with action_required workflow run' "status ${status} stdout=${stdout}"
else
	pass 'reject community PR with action_required workflow run'
fi

reset_stub
write_pr_json wimpysworld 'app/dependabot' 'dependabot/go_modules/golang.org/x/net-0.47.0' '.statusCheckRollup = []'
cat >"${state_dir}/actions-runs.json" <<'EOF'
{"workflow_runs":[{"name":"Test","event":"pull_request","status":"completed","conclusion":"action_required"}]}
EOF
assert_pr_rejected 'reject dependabot PR with held pull_request workflow run' "${url_ww}" 'Test (completed/action_required); wait for them to finish'

reset_stub
write_pr_json wimpysworld 'app/dependabot' 'dependabot/go_modules/golang.org/x/net-0.47.0'
cat >"${state_dir}/actions-runs.json" <<'EOF'
{"workflow_runs":[{"name":"Build","event":"pull_request","status":"completed","conclusion":"success"},{"name":"Lint","event":"pull_request","status":"in_progress","conclusion":null}]}
EOF
assert_pr_rejected 'reject dependabot PR with in-progress pull_request workflow run' "${url_ww}" 'Lint (in_progress/pending)'

reset_stub
write_pr_json wimpysworld 'app/dependabot' 'dependabot/go_modules/golang.org/x/net-0.47.0'
cat >"${state_dir}/actions-runs.json" <<'EOF'
{"workflow_runs":[{"name":"Lint","event":"pull_request","status":"queued","conclusion":null}]}
EOF
assert_pr_rejected 'reject dependabot PR with queued pull_request workflow run' "${url_ww}" 'Lint (queued/pending)'

reset_stub
write_pr_json wimpysworld 'app/dependabot' 'dependabot/go_modules/golang.org/x/net-0.47.0' '.statusCheckRollup = []'
cat >"${state_dir}/actions-runs.json" <<'EOF'
{"workflow_runs":[{"name":"Test","event":"pull_request","status":"completed","conclusion":"failure"}]}
EOF
assert_pr_rejected 'reject dependabot PR with empty statusCheckRollup when pull_request workflow runs exist' "${url_ww}" 'no statusCheckRollup entries but has pull_request workflow runs'

reset_stub
write_pr_json wimpysworld 'app/dependabot' 'dependabot/go_modules/golang.org/x/net-0.47.0'
cat >"${state_dir}/actions-runs.json" <<'EOF'
{"workflow_runs":[{"name":"Build","event":"pull_request","status":"completed","conclusion":"success"},{"name":"Publish","event":"push","status":"in_progress","conclusion":null}]}
EOF
run_helper --dry-run "${url_ww}"
if [[ ${status} -ne 0 || ${stdout} != *"class=dependabot"* ]]; then
	fail 'accept dependabot PR with finished pull_request runs and an unrelated push run' "status ${status} stdout=${stdout} stderr=${stderr}"
else
	pass 'accept dependabot PR with finished pull_request runs and an unrelated push run'
fi

# 10. team:do-not-merge label rejections across author classes and casing
url_tailor='https://github.com/wimpysworld/tailor/pull/42'

for dnm_label in 'team:do-not-merge' 'TEAM:DO-NOT-MERGE'; do
	reset_stub
	write_pr_json wimpysworld 'app/dependabot' 'dependabot/nix/nixpkgs-3ec6363' \
		".labels += [{name: \"${dnm_label}\"}]"
	assert_pr_rejected "reject dependabot PR carrying ${dnm_label}" "${url_ww}" 'carries the team:do-not-merge label'
done

for dnm_label in 'team:do-not-merge' 'TEAM:DO-NOT-MERGE'; do
	reset_stub
	write_pr_json wimpysworld 'sith-skrye' 'fix/do-not-merge' \
		".labels = [{name: \"${dnm_label}\"}] | .files = [{path: \"src/main.rs\"}]"
	GH_STUB_VIEWER=sith-zannah assert_pr_rejected \
		"reject trusted-peer PR carrying ${dnm_label}" "${url_ww}" 'carries the team:do-not-merge label'
done

for dnm_label in 'team:do-not-merge' 'TEAM:DO-NOT-MERGE'; do
	reset_stub
	write_pr_json wimpysworld 'community-dev' 'small-dnm' \
		".isCrossRepository = true | .headRepositoryOwner.login = \"community-dev\" | .additions = 10 | .deletions = 2 | .changedFiles = 1 | .labels = [{name: \"${dnm_label}\"}] | .files = [{path: \"README.md\"}]"
	assert_pr_rejected "reject small community PR carrying ${dnm_label}" "${url_tailor}" 'carries the team:do-not-merge label'
done

for dnm_label in 'team:do-not-merge' 'TEAM:DO-NOT-MERGE'; do
	reset_stub
	write_pr_json wimpysworld 'community-dev' 'merge-and-dnm' \
		".isCrossRepository = true | .headRepositoryOwner.login = \"community-dev\" | .additions = 400 | .deletions = 50 | .changedFiles = 1 | .labels = [{name: \"team:merge\"}, {name: \"${dnm_label}\"}] | .files = [{path: \"README.md\"}]"
	cat >"${state_dir}/issue-timeline.json" <<EOF
[{"event":"committed","sha":"${DEFAULT_HEAD_OID}"},{"event":"labeled","label":{"name":"team:merge"},"actor":{"login":"flexiondotorg"}}]
EOF
	assert_pr_rejected "reject community PR carrying both team:merge and ${dnm_label}" "${url_tailor}" 'carries the team:do-not-merge label'
done

# 11. Lane A community size and file-count boundaries (150 lines / 5 files)
reset_stub
write_pr_json wimpysworld 'community-dev' 'lane-a-at-limit' \
	'.isCrossRepository = true | .headRepositoryOwner.login = "community-dev" | .additions = 100 | .deletions = 50 | .changedFiles = 5 | .files = [{path: "docs/1.md"}, {path: "docs/2.md"}, {path: "docs/3.md"}, {path: "docs/4.md"}, {path: "docs/5.md"}]'
run_helper --dry-run "${url_tailor}"
if [[ ${status} -ne 0 || ${stdout} != *"class=community"* ]]; then
	fail 'accept community PR at 150 lines and 5 files' "status ${status} stdout=${stdout} stderr=${stderr}"
else
	pass 'accept community PR at 150 lines and 5 files'
fi

reset_stub
write_pr_json wimpysworld 'community-dev' 'lane-a-over-lines' \
	'.isCrossRepository = true | .headRepositoryOwner.login = "community-dev" | .additions = 101 | .deletions = 50 | .changedFiles = 5 | .files = [{path: "docs/1.md"}, {path: "docs/2.md"}, {path: "docs/3.md"}, {path: "docs/4.md"}, {path: "docs/5.md"}]'
assert_pr_rejected 'reject community PR with 151 lines' "${url_tailor}" 'does not match'

reset_stub
write_pr_json wimpysworld 'community-dev' 'lane-a-over-files' \
	'.isCrossRepository = true | .headRepositoryOwner.login = "community-dev" | .additions = 6 | .deletions = 0 | .changedFiles = 6 | .files = [{path: "docs/1.md"}, {path: "docs/2.md"}, {path: "docs/3.md"}, {path: "docs/4.md"}, {path: "docs/5.md"}, {path: "docs/6.md"}]'
assert_pr_rejected 'reject community PR with 6 files' "${url_tailor}" 'does not match'

printf '%s: %s passed, %s failed\n' \
	"$([[ ${failures} -eq 0 ]] && printf PASS || printf FAIL)" \
	"${passes}" "${failures}"
[[ ${failures} -eq 0 ]]
