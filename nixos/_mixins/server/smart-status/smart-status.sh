#!/usr/bin/env bash
# Summarise S.M.A.R.T. health for every drive that smartctl finds, for
# Homepage and Gatus. A drive in standby is skipped, so the check never wakes
# a disk. The failing flag makes Caddy answer the health route with 503.

set -euo pipefail

dir="${SMART_STATUS_DIR}"

# smartctl sets bits in its exit status for drive conditions, so read the
# JSON instead of the exit status.
smartctl --json --scan | jq -r '.devices[] | "\(.name) \(.type)"' |
  while read -r name type; do
    smartctl --json --all --nocheck=standby,0 --device="${type}" "${name}" || true
  done |
  jq -s --arg updated "$(date -u +%FT%TZ)" '
    def raw($id): ([.ata_smart_attributes.table[]? | select(.id == $id) | .raw.value] | first) // 0;
    [.[] | select(.smart_status != null)] as $drives
    | {
        updated: $updated,
        disks: ($drives | length),
        healthy: ($drives | map(select(.smart_status.passed)) | length),
        failing: ($drives | map(select(.smart_status.passed | not) | .device.name)),
        max_temp: ($drives | map(.temperature.current // empty) | max),
        bad_sectors: ($drives | map(raw(5) + raw(197) + raw(198) + (.nvme_smart_health_information_log.media_errors // 0)) | add // 0),
        crc_errors: ($drives | map(raw(199)) | add // 0)
      }
    | .health = "\(.healthy)/\(.disks)"
  ' > "${dir}/status.json.tmp"
mv "${dir}/status.json.tmp" "${dir}/status.json"

if jq -e '.disks == 0 or .healthy < .disks' "${dir}/status.json" > /dev/null; then
  touch "${dir}/failing"
else
  rm -f "${dir}/failing"
fi
