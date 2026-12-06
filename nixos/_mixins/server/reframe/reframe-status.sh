#!/usr/bin/env bash
# Write the ReFrame state for Homepage: whether the stack runs, how many noVNC
# viewers are connected, and who used it last. Caddy logs a WebSocket session
# when it closes, so the last entry for /novnc/websockify is the last session.

set -euo pipefail

# The streamer starts only while a viewer is connected, so it is not checked.
state=running
for unit in reframe-server@main.service reframe@main.socket reframe-websockify.service; do
  if ! systemctl is-active --quiet "${unit}"; then
    state=stopped
  fi
done

# Each viewer holds one connection from Caddy to websockify.
viewers=$(ss -H -t state established '( sport = :5900 )' | wc -l)

last=$({ tail -n 20000 "${CADDY_LOG}" 2>/dev/null || true; } |
  jq -c -R 'fromjson? | select((.request.uri? // "" | startswith("/novnc/websockify")) and .status == 101)' |
  tail -n 1)

last_viewer=null
last_ended=null
if [ -n "${last}" ]; then
  ip=$(jq -r '.request.remote_ip // ""' <<< "${last}")
  device=$(tailscale status --json |
    jq -r --arg ip "${ip}" '[.Self] + [.Peer[]] | map(select(.TailscaleIPs | index($ip))) | (.[0].DNSName // "") | split(".")[0]')
  last_viewer=$(jq -n --arg name "${device:-${ip}}" '$name')
  last_ended=$(jq '.ts | floor | todate' <<< "${last}")
fi

jq -n --arg state "${state}" --argjson viewers "${viewers}" \
  --argjson last_viewer "${last_viewer}" --argjson last_ended "${last_ended}" \
  '{state: $state, viewers: $viewers, last_viewer: $last_viewer, last_ended: $last_ended}' \
  > "${REFRAME_STATUS_DIR}/status.json.tmp"
mv "${REFRAME_STATUS_DIR}/status.json.tmp" "${REFRAME_STATUS_DIR}/status.json"
