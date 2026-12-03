#!/usr/bin/env bash
# Diff the wimpysworld.social Cloudflare zone against the JSON files in the
# given directory, then apply the differences after confirmation.

readonly zone_name="wimpysworld.social"
readonly dns_name="app.${zone_name}"
readonly api="https://api.cloudflare.com/client/v4"
readonly cache_phase="http_request_cache_settings"
readonly rule_filter='[(.rules // [])[] | {ref, description, expression, action, action_parameters, enabled, logging} | with_entries(select(.value != null))]'
readonly dns_filter='if . == null then null else {type, name, content, proxied} end'

if [[ -z "${CLOUDFLARE_API_TOKEN:-}" ]]; then
  echo "error: CLOUDFLARE_API_TOKEN is not set." >&2
  exit 1
fi
if [[ $# -ne 1 || ! -d "${1}" ]]; then
  echo "usage: gotosocial-cloudflare <directory with the JSON files>" >&2
  exit 1
fi
dir="${1}"

tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT

# Print the response body of one API call, and exit when the call fails.
# The token goes to curl on stdin, so it never appears in the process list.
cf_api() {
  local method="${1}" path="${2}" file="${3:-}" status
  local args=(-sS -X "${method}" -o "${tmp}/response" -w '%{http_code}' -K -)
  if [[ -n "${file}" ]]; then
    args+=(-H "Content-Type: application/json" --data-binary "@${file}")
  fi
  status=$(printf 'header = "Authorization: Bearer %s"\n' "${CLOUDFLARE_API_TOKEN}" |
    curl "${args[@]}" "${api}${path}")
  # A phase with no rules has no entrypoint ruleset.
  if [[ "${status}" == "404" && "${method}" == "GET" && "${path}" == */entrypoint ]]; then
    echo '{"result": {"rules": []}}'
    return 0
  fi
  if ! jq -e '.success == true' "${tmp}/response" >/dev/null 2>&1; then
    echo "error: ${method} ${path} failed with HTTP ${status}:" >&2
    jq '.errors' "${tmp}/response" >&2 2>/dev/null || cat "${tmp}/response" >&2
    exit 1
  fi
  cat "${tmp}/response"
}

zones=$(cf_api GET "/zones?name=${zone_name}")
if [[ $(jq '.result | length' <<<"${zones}") -ne 1 ]]; then
  echo "error: expected exactly one zone named ${zone_name}." >&2
  exit 1
fi
zone_id=$(jq -r '.result[0].id' <<<"${zones}")

changed=()
dns_id=""

# Print a diff for each item and record the items that differ in changed.
check() {
  local live item
  changed=()

  live=$(cf_api GET "/zones/${zone_id}/rulesets/phases/${cache_phase}/entrypoint")
  jq -S ".result | ${rule_filter}" <<<"${live}" >"${tmp}/cache.live"
  jq -S "${rule_filter}" "${dir}/cache-rules.json" >"${tmp}/cache.file"

  live=$(cf_api GET "/zones/${zone_id}/dns_records?name=${dns_name}")
  if [[ $(jq '.result | length' <<<"${live}") -gt 1 ]]; then
    echo "error: more than one DNS record is named ${dns_name}." >&2
    exit 1
  fi
  dns_id=$(jq -r '.result[0].id // empty' <<<"${live}")
  jq -S ".result[0] | ${dns_filter}" <<<"${live}" >"${tmp}/dns.live"
  jq -S "${dns_filter}" "${dir}/dns-app.json" >"${tmp}/dns.file"

  live=$(cf_api GET "/zones/${zone_id}/bot_management")
  jq '.result.fight_mode' <<<"${live}" >"${tmp}/bot.live"
  jq '.fight_mode' "${dir}/bot-management.json" >"${tmp}/bot.file"

  for item in cache dns bot; do
    if ! diff -u --label "live ${item}" --label "file ${item}" \
      "${tmp}/${item}.live" "${tmp}/${item}.file"; then
      changed+=("${item}")
    fi
  done
}

check
if [[ ${#changed[@]} -eq 0 ]]; then
  echo "Zone ${zone_name} matches the files."
  exit 0
fi

echo
echo "WARNING: a ruleset PUT replaces every rule in that phase." >&2
echo "Rules added in the dashboard show above as removals (-) and will be deleted." >&2
if ! { exec 3</dev/tty; } 2>/dev/null; then
  echo "error: no terminal to confirm the changes, aborting." >&2
  exit 1
fi
read -r -p "Apply the changes to ${zone_name}? [y/N] " answer <&3
exec 3<&-
case "${answer}" in
  y | yes) ;;
  *)
    echo "Aborted. No changes applied."
    exit 1
    ;;
esac

for item in "${changed[@]}"; do
  case "${item}" in
    cache)
      cf_api PUT "/zones/${zone_id}/rulesets/phases/${cache_phase}/entrypoint" \
        "${dir}/cache-rules.json" >/dev/null
      ;;
    dns)
      if [[ -n "${dns_id}" ]]; then
        cf_api PUT "/zones/${zone_id}/dns_records/${dns_id}" "${dir}/dns-app.json" >/dev/null
      else
        cf_api POST "/zones/${zone_id}/dns_records" "${dir}/dns-app.json" >/dev/null
      fi
      ;;
    bot)
      cf_api PUT "/zones/${zone_id}/bot_management" "${dir}/bot-management.json" >/dev/null
      ;;
  esac
  echo "Applied ${item}."
done

echo "Verifying..."
check
if [[ ${#changed[@]} -ne 0 ]]; then
  echo "error: differences remain after the apply: ${changed[*]}" >&2
  exit 1
fi
echo "Zone ${zone_name} matches the files."
