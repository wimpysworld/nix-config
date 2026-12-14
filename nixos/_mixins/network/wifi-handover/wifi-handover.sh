#!/usr/bin/env bash

# NetworkManager dispatcher hook. NetworkManager passes the interface as the
# first argument and the event as the second.
action="${2:-}"

case "${action}" in
  up | down) ;;
  *) exit 0 ;;
esac

ethernet_connected=false
wifi_devices=()
wifi_states=()
while IFS=: read -r device type state; do
  case "${type}" in
    ethernet)
      if [[ "${state}" == "connected" ]]; then
        ethernet_connected=true
      fi
      ;;
    wifi)
      wifi_devices+=("${device}")
      wifi_states+=("${state}")
      ;;
  esac
done < <(nmcli -t -f DEVICE,TYPE,STATE device status)

for i in "${!wifi_devices[@]}"; do
  wifi="${wifi_devices[${i}]}"
  if [[ "${ethernet_connected}" == true ]]; then
    # The device autoconnect flag is a runtime setting, so a laptop that shuts
    # down docked still joins Wi-Fi at the next boot.
    nmcli device set "${wifi}" autoconnect no
    case "${wifi_states[${i}]}" in
      connected | connecting*)
        nmcli device disconnect "${wifi}"
        logger -t wifi-handover "Ethernet is connected, so ${wifi} is disconnected."
        ;;
    esac
  else
    # NetworkManager joins a known network when one is in range.
    nmcli device set "${wifi}" autoconnect yes
  fi
done
