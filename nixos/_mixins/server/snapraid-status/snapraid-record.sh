#!/usr/bin/env bash
# Record the finish time and result of a SnapRAID sync or scrub. systemd runs
# this from ExecStopPost and sets SERVICE_RESULT to "success" or the failure.

set -euo pipefail

kind="$1"
file="${SNAPRAID_STATUS_DIR}/status.json"

if [ ! -s "${file}" ]; then
  echo '{}' > "${file}"
fi

jq --arg kind "${kind}" --arg finished "$(date -u +%FT%TZ)" --arg result "${SERVICE_RESULT:-unknown}" \
  '. + {($kind): {finished: $finished, result: $result}}' "${file}" > "${file}.tmp"
mv "${file}.tmp" "${file}"
