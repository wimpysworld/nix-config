#!/usr/bin/env bash
# Report new SATA link errors from the kernel log to the Gatus Telegram chat.
# The journal cursor file makes each run read only the lines that are new
# since the last run, so no error is reported twice or missed.

set -euo pipefail

cursor="${STATE_DIRECTORY}/cursor"

errors=$(journalctl -k --no-pager -o cat --cursor-file="${cursor}" |
  grep -E 'ata[0-9]+(\.[0-9]+)?: (failed command|exception Emask|hard resetting link|SATA link down|COMRESET failed)' || true)

if [ -z "${errors}" ]; then
  exit 0
fi

summary=""
while read -r port; do
  count=$(grep -cE "${port}(\.[0-9]+)?:" <<< "${errors}")
  disk=""
  mount=""
  for dev in /sys/block/sd*; do
    if readlink -f "${dev}/device" | grep -qE "/${port}/"; then
      disk=$(basename "${dev}")
      mount=$(lsblk -nro MOUNTPOINT "/dev/${disk}" | grep -m 1 . || true)
    fi
  done
  summary+="${port} (${disk:-unknown}${mount:+, ${mount}}): ${count} errors"$'\n'
done < <(grep -oE 'ata[0-9]+' <<< "${errors}" | sort -uV)

notify-telegram "⚠️ SATA link errors on $(hostname)
${summary}Check: journalctl -k | grep ata"
