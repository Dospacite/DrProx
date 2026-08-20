#!/usr/bin/env bash
# Drives the installed Flutter application through repeated real RFCOMM
# sessions. Unlike the old host-side bridge, this covers Android permission,
# BluetoothSocket, the native coordinator, loopback bridge, PTY client, prompt,
# and hw-version handshake.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ADB_BIN="${ADB_BIN:-$(command -v adb || true)}"
if [ -z "$ADB_BIN" ] && [ -x /home/ege/Android/Sdk/platform-tools/adb ]; then
  ADB_BIN=/home/ege/Android/Sdk/platform-tools/adb
fi
[ -x "$ADB_BIN" ] || { echo "adb required"; exit 1; }
"$ADB_BIN" get-state >/dev/null 2>&1 || { echo "no adb device"; exit 1; }

CYCLES="${PM3_CYCLES:-3}"
TMP_DIR="$(mktemp -d)"
trap 'rm -r "$TMP_DIR"' EXIT

dump_ui() {
  "$ADB_BIN" shell uiautomator dump /sdcard/drprox-probe.xml >/dev/null
  "$ADB_BIN" pull /sdcard/drprox-probe.xml "$TMP_DIR/ui.xml" >/dev/null
}

has_desc() {
  dump_ui
  grep -q "$1" "$TMP_DIR/ui.xml"
}

tap_desc() {
  local description="$1"
  export DRPROX_DESC="$description"
  dump_ui
  local point
  point="$(perl -0777 -ne '
    my $d = $ENV{"DRPROX_DESC"};
    if (/content-desc="\Q$d\E"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"/) {
      print int(($1+$3)/2), " ", int(($2+$4)/2);
    }
  ' "$TMP_DIR/ui.xml")"
  [ -n "$point" ] || { echo "UI action not found: $description"; exit 1; }
  read -r x y <<<"$point"
  "$ADB_BIN" shell input tap "$x" "$y"
}

wait_for() {
  local description="$1"
  local attempts="${2:-15}"
  for ((i=0; i<attempts; i++)); do
    if has_desc "$description"; then return 0; fi
    if grep -q 'Connection failed' "$TMP_DIR/ui.xml"; then return 1; fi
    sleep 1
  done
  return 1
}

"$ADB_BIN" shell am start -W -n com.drprox.drprox/.MainActivity >/dev/null
sleep 2
if has_desc 'Bluetooth access needed'; then
  echo "grant Nearby devices permission in DrProx, then rerun"
  exit 1
fi
if grep -q 'Bluetooth is off' "$TMP_DIR/ui.xml"; then
  echo "turn Bluetooth on, then rerun"
  exit 1
fi

if grep -q 'REPORTED BY THE DEVICE' "$TMP_DIR/ui.xml"; then
  tap_desc 'Disconnect'
  sleep 1
fi

for ((cycle=1; cycle<=CYCLES; cycle++)); do
  tap_desc 'Connect'
  if ! wait_for 'REPORTED BY THE DEVICE' 25; then
    echo "cycle $cycle failed to reach a verified device session"
    grep -o 'content-desc="Connection failed[^\"]*"' "$TMP_DIR/ui.xml" || true
    exit 1
  fi
  echo "cycle $cycle ready"
  tap_desc 'Disconnect'
  sleep 1
  has_desc 'No device' || { echo "cycle $cycle did not disconnect cleanly"; exit 1; }
done

echo "$CYCLES verified Android app connection cycles passed"
