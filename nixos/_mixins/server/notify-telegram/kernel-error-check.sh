#!/usr/bin/env bash
# Report new disk, filesystem and memory errors from the kernel log to the
# Gatus Telegram chat. The journal cursor file makes each run read only the
# lines that are new since the last run, so no error is reported twice or
# missed.

set -euo pipefail

cursor="${STATE_DIRECTORY}/cursor"
# journalctl advances this copy, and it replaces the cursor only after the
# alert is sent, so a failed alert is retried on the next run.
next="${cursor}.next"
rm -f "${next}"
if [ -f "${cursor}" ]; then
  cp "${cursor}" "${next}"
fi

journal=$(journalctl -k --no-pager -o cat --cursor-file="${next}")
report=""

# Empty ports log "SATA link down" at every boot, so link loss is not matched
# on its own. A failing link on a used port also logs these errors. Each port
# is named with its disk and mount point.
ata=$(grep -E 'ata[0-9]+(\.[0-9]+)?: (failed command|exception Emask|hard resetting link|COMRESET failed)' <<< "${journal}" || true)
if [ -n "${ata}" ]; then
  report+="SATA link errors:"$'\n'
  while read -r port; do
    count=$(grep -cE "${port}(\.[0-9]+)?:" <<< "${ata}")
    disk=""
    mount=""
    for dev in /sys/block/sd*; do
      if readlink -f "${dev}/device" | grep -qE "/${port}/"; then
        disk=$(basename "${dev}")
        mount=$(lsblk -nro MOUNTPOINT "/dev/${disk}" | grep -m 1 . || true)
      fi
    done
    report+="${port} (${disk:-unknown}${mount:+, ${mount}}): ${count} errors"$'\n'
  done < <(grep -oE 'ata[0-9]+' <<< "${ata}" | sort -uV)
  report+=$'\n'
fi

# Report the count and the first lines of each other kind of error. NVMe
# logs "Shutdown timeout" at boot, so only command timeouts and resets match.
add() {
  local label="$1" pattern="$2" matches
  matches=$(grep -E "${pattern}" <<< "${journal}" || true)
  if [ -n "${matches}" ]; then
    report+="${label}: $(wc -l <<< "${matches}")"$'\n'"$(head -n 3 <<< "${matches}")"$'\n\n'
  fi
}
add "Out-of-memory kills" '[Oo]ut of memory: Killed process'
add "Filesystem errors" 'EXT4-fs error|BTRFS (error|critical)|XFS \([^)]+\): .*([Cc]orrupt|Internal error|I/O error)'
add "Disk I/O errors" 'I/O error, dev (sd|nvme|vd)'
add "NVMe errors" 'nvme nvme[0-9]+: (I/O [0-9]+ .*timeout|controller is down|resetting controller|Device not ready)'

if [ -n "${report}" ]; then
  notify-telegram "⚠️ Kernel errors on $(hostname)

${report}Check: journalctl -k"
fi
mv "${next}" "${cursor}"
