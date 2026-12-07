#!/bin/bash
#
# bt-name.sh - Show where the device is on the network as its Bluetooth name.
#
# A device that joined the Wi-Fi from wifi.conf gives no sign of which network
# it picked or what address it got. Reading the SD card was the only way to
# find out. This puts both into the Bluetooth name, so a Bluetooth scan from a
# phone or laptop answers it:
#
#   192.168.1.100 SchoolWiFi   on a Wi-Fi network
#   10.42.0.1 webquiz-setup    running a hotspot: join it, open the address
#   webquiz no network         not connected, or no address yet
#
# The name goes out two ways:
#   - Classic Bluetooth, discoverable with no time limit. Android phones and
#     laptops list it in their normal Bluetooth settings.
#   - A BLE beacon. iPhones do not list a device like this in Settings, but
#     scanner apps such as nRF Connect or LightBlue show the beacon's name.
#
# Pairing stays off, so nobody can pair with the device. It does answer bare
# connection requests: classic Bluetooth has to, or the device could not be
# discoverable at all.
#
# The name is only on the air for a short time after boot, to save power.
# bt-name-off.timer runs "bt-name.sh stop" 10 minutes after boot. That switches
# Bluetooth off and leaves a marker in /run, so later runs keep it off. /run is
# emptied at every boot, so the next boot shows the name again.
#
# Run by bt-name.service. The NetworkManager hook
# /etc/NetworkManager/dispatcher.d/90-bt-name restarts that service on every
# Wi-Fi change, so the name follows the network.
#
# Usage: bt-name.sh          show the name, or keep Bluetooth off after "stop"
#        bt-name.sh stop     switch Bluetooth off until the next boot

set -u

# shellcheck source=/dev/null
. "${WIFI_LIB:-/usr/local/bin/wifi-lib.sh}"

NO_NETWORK_NAME="webquiz no network"

# Advertising instance the beacon uses. Adding an instance with an id that is
# already in use replaces it, so each run updates the same beacon.
BLE_INSTANCE=1

# Left by "bt-name.sh stop". /run is emptied at every boot, so the marker only
# lasts until the next boot.
OFF_MARKER=/run/bt-name-off

# Bluetooth tools can wait forever when bluetoothd is not answering. Never let
# that hold up anything else.
bt() { timeout 10 "$@" </dev/null >/dev/null 2>&1; }

# Read one value from nmcli.
#
# "nmcli -g" writes ":" as "\:" and "\" as "\\", so a network called "a:b"
# comes back as "a\:b". Undo that, so the name shows the real network name.
#
# Usage: nm_get <field> <nmcli arguments...>
nm_get() {
  local field="$1"
  shift
  nmcli -g "$field" "$@" 2>/dev/null | head -1 | sed -e 's/\\\(.\)/\1/g'
}

# Work out the name from the current state of IFACE.
#
# The project names every NetworkManager profile after its SSID, but the SSID
# is read from the profile anyway, so this keeps working for profiles made by
# hand.
build_name() {
  local state uuid ip ssid

  state="$(nm_get GENERAL.STATE device show "$IFACE")"
  case "$state" in
    100*) ;;  # 100 (connected)
    *) echo "$NO_NETWORK_NAME"; return ;;
  esac

  uuid="$(nm_get GENERAL.CON-UUID device show "$IFACE")"
  ip="$(nm_get IP4.ADDRESS device show "$IFACE")"
  ip="${ip%%/*}"
  ssid=""
  [ -n "$uuid" ] && ssid="$(nm_get 802-11-wireless.ssid connection show "$uuid")"

  if [ -z "$ip" ] || [ -z "$ssid" ]; then
    echo "$NO_NETWORK_NAME"
    return
  fi
  echo "$ip $ssid"
}

# Build the BLE scan response that carries the name, as hex for btmgmt.
#
# A BLE scan response is 31 bytes, and 2 of them are the length and type of
# the name field, so the name gets at most 29 bytes. A longer name is cut and
# marked as shortened. The cut never splits a multi-byte character: iconv -c
# drops the broken tail.
#
# Usage: ble_scan_rsp <name>
ble_scan_rsp() {
  local name="$1" cut type hex
  cut="$(printf '%s' "$name" | head -c 29 | iconv -c -f UTF-8 -t UTF-8 2>/dev/null)"
  type="09"  # Complete Local Name
  [ "$cut" != "$name" ] && type="08"  # Shortened Local Name
  hex="$(printf '%s' "$cut" | od -An -tx1 | tr -d ' \n')"
  printf '%02x%s%s' $(( ${#hex} / 2 + 1 )) "$type" "$hex"
}

# Wait up to 20 seconds for "bluetoothctl show" to print the given text.
#
# bluetooth.service counts as started before bluetoothd has found the adapter
# and powered it on, so give it a moment rather than failing straight away.
#
# Usage: bt_wait "Powered: yes"   the adapter is on
#        bt_wait "Powered:"       the adapter is known, on or off
bt_wait() {
  local i
  for i in $(seq 1 20); do
    timeout 5 bluetoothctl show </dev/null 2>/dev/null | grep -q "$1" && return 0
    sleep 1
  done
  return 1
}

# Switch Bluetooth off: remove the beacon, stop being discoverable, and power
# the radio down. Each step is harmless when it was already done.
#
# The beacon is removed by hand because the kernel keeps it while the radio is
# off and would send it again if anything powered the radio back on.
bt_off() {
  local i

  if ! bt_wait "Powered:"; then
    log "No Bluetooth adapter found; nothing to switch off"
    return 0
  fi

  bt btmgmt rm-adv "$BLE_INSTANCE"
  bt bluetoothctl discoverable off

  # When bluetoothd starts, it powers the adapter on by itself just after it
  # finds it. A power off sent at that moment can be lost, so check that the
  # adapter stayed off, and try again if it did not.
  for i in 1 2 3 4 5; do
    bt bluetoothctl power off
    sleep 1
    timeout 5 bluetoothctl show </dev/null 2>/dev/null | grep -q "Powered: no" && return 0
  done
  warn "Could not switch Bluetooth off"
  return 1
}

# "stop" ends the name time for this boot. Later runs, such as the one the
# NetworkManager hook starts on a Wi-Fi change, find the marker and keep
# Bluetooth off.
if [ "${1:-}" = "stop" ] || [ -e "$OFF_MARKER" ]; then
  touch "$OFF_MARKER"
  log "The Bluetooth name time is over; keeping Bluetooth off until the next boot"
  bt_off
  exit $?
fi

if ! bt_wait "Powered: yes"; then
  # Some Pi models have no Bluetooth, and it can be switched off in
  # config.txt. That is not an error worth failing over.
  warn "No powered Bluetooth adapter found; not setting the Bluetooth name"
  exit 0
fi

name="$(build_name)"
log "Bluetooth name: $name"

failed=0

# --- Classic Bluetooth: Android phones and laptops --------------------------
bt bluetoothctl system-alias "$name"   || { warn "Could not set the Bluetooth name"; failed=1; }
bt bluetoothctl pairable off           || { warn "Could not turn pairing off"; failed=1; }
bt bluetoothctl discoverable-timeout 0 || { warn "Could not remove the discoverable time limit"; failed=1; }
bt bluetoothctl discoverable on        || { warn "Could not make the device discoverable"; failed=1; }

# --- BLE beacon: iPhone scanner apps ----------------------------------------
# -g marks the beacon as discoverable. -c (connectable) is left out, but the
# kernel makes the beacon connectable anyway while the adapter is connectable,
# which the classic part above needs.
bt btmgmt add-adv -g -s "$(ble_scan_rsp "$name")" "$BLE_INSTANCE" \
  || { warn "Could not start the BLE beacon"; failed=1; }

exit "$failed"
