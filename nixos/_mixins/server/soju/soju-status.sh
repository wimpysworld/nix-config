#!/usr/bin/env bash
# Write the Soju state for Homepage from Soju's Prometheus metrics: connected
# clients and networks, messages received, and failed network connections.
# A missing metric stops the run, so Homepage keeps the last good values.

set -euo pipefail

metrics=$(curl --fail --silent --show-error --max-time 5 "${SOJU_METRICS_URL}")

value() {
  awk -v name="$1" '$1 == name { print $2; exit }' <<< "${metrics}"
}

jq -n \
  --argjson clients "$(value soju_downstreams_active)" \
  --argjson networks "$(value soju_upstreams_active)" \
  --argjson messages "$(value soju_upstream_in_messages_total)" \
  --argjson connect_errors "$(value soju_upstream_connect_errors_total)" \
  '{clients: $clients, networks: $networks, messages: $messages, connect_errors: $connect_errors}' \
  > "${SOJU_STATUS_DIR}/status.json.tmp"
mv "${SOJU_STATUS_DIR}/status.json.tmp" "${SOJU_STATUS_DIR}/status.json"
