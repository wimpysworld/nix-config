#!/usr/bin/env bash
# Summarise S.M.A.R.T. health for every drive that smartctl finds, for
# Homepage and Gatus, with the use of each local filesystem. A drive in
# standby is skipped, so the check never wakes a disk. The failing flag makes
# Caddy answer the health route with 503.

set -euo pipefail

dir="${SMART_STATUS_DIR}"

# FUSE mounts report the space of another filesystem, or none at all. df
# exits non-zero when it cannot read one mount, so its status is ignored.
filesystems=$({ df --local --output=target,fstype,pcent \
  -x tmpfs -x devtmpfs -x efivarfs -x squashfs -x overlay -x ramfs || true; } |
  tail -n +2 |
  jq -R -s --arg exclude "${SMART_DISK_EXCLUDES}" '
    split("\n") | map(select(length > 0) | capture("^(?<mount>.+?)\\s+(?<type>\\S+)\\s+(?<used>[0-9]+)%$"))
    | ($exclude | split(":")) as $exclude
    | map(select((.type | startswith("fuse") | not) and (.mount as $m | $exclude | index($m) | not)))
    | map({(.mount): (.used | tonumber)}) | add // {}')

# The scan does not open the drives, so it reports SATA drives as SCSI. Let
# smartctl detect each type when it opens the drive. smartctl sets bits in its
# exit status for drive conditions, so read the JSON instead.
smartctl --json --scan | jq -r '.devices[].name' |
  while read -r name; do
    smartctl --json --all --nocheck=standby,0 "${name}" || true
  done |
  jq -s --arg updated "$(date -u +%FT%TZ)" --argjson filesystems "${filesystems}" '
    def raw($id): ([.ata_smart_attributes.table[]? | select(.id == $id) | .raw.value] | first) // 0;
    [.[] | select(.smart_status != null)] as $drives
    | {
        updated: $updated,
        disks: ($drives | length),
        healthy: ($drives | map(select(.smart_status.passed)) | length),
        failing: ($drives | map(select(.smart_status.passed | not) | .device.name)),
        max_temp: ($drives | map(.temperature.current // empty) | max),
        bad_sectors: ($drives | map(raw(5) + raw(197) + raw(198) + (.nvme_smart_health_information_log.media_errors // 0)) | add // 0),
        crc_errors: ($drives | map(raw(199)) | add // 0),
        filesystems: $filesystems,
        max_disk_percent: ([$filesystems[]] | max // 0)
      }
    | .health = "\(.healthy)/\(.disks)"
  ' > "${dir}/status.json.tmp"
mv "${dir}/status.json.tmp" "${dir}/status.json"

if jq -e '.disks == 0 or .healthy < .disks' "${dir}/status.json" > /dev/null; then
  touch "${dir}/failing"
else
  rm -f "${dir}/failing"
fi
