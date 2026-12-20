#!/usr/bin/env bash
# Non-blocking Bluetooth actions (power, scan, pair/connect, Blueman) for Wayland Eww.
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EWW_CFG="${ARZON_EWW_WL_CFG:-$HOME/.config/eww-wayland}"
[ -d "$EWW_CFG" ] || EWW_CFG="$(cd "$SCRIPT_DIR/.." && pwd)"
BT_LOCK="/tmp/arzon-wl-bt.lock"

if command -v flock >/dev/null 2>&1; then
  exec 9>"$BT_LOCK"
  flock -n 9 || exit 0
fi

spawn_detached() {
  if command -v setsid >/dev/null 2>&1; then
    setsid -f "$@" </dev/null >/dev/null 2>&1 7>&- 8>&- 9>&-
  else
    nohup "$@" </dev/null >/dev/null 2>&1 7>&- 8>&- 9>&- &
  fi
}

refresh_bt_async() {
  rm -f /tmp/arzon-wl-cache-bt.json
  spawn_detached bash -c "sleep 0.2; timeout 2 eww -c '$EWW_CFG' poll bt_data </dev/null >/dev/null 2>&1 || true"
}

case "${1:-}" in
  power-toggle)
    if timeout 1.5 bluetoothctl show </dev/null 2>/dev/null | grep -q "Powered: yes"; then
      timeout 2 bluetoothctl power off </dev/null >/dev/null 2>&1 || true
    else
      timeout 2 bluetoothctl power on </dev/null >/dev/null 2>&1 || true
    fi
    refresh_bt_async
    ;;
  scan-toggle)
    if timeout 1.5 bluetoothctl show </dev/null 2>/dev/null | grep -q "Discovering: yes"; then
      timeout 2 bluetoothctl scan off </dev/null >/dev/null 2>&1 || true
      refresh_bt_async
    else
      timeout 2 bluetoothctl power on </dev/null >/dev/null 2>&1 || true
      spawn_detached bash -c "
        timeout 12 bluetoothctl scan on </dev/null >/dev/null 2>&1 || true
        timeout 2 bluetoothctl scan off </dev/null >/dev/null 2>&1 || true
        timeout 2 eww -c '$EWW_CFG' poll bt_data </dev/null >/dev/null 2>&1 || true
      "
      refresh_bt_async
    fi
    ;;
  toggle-device)
    mac="${2:-}"
    [ -z "$mac" ] && exit 0
    if timeout 1.5 bluetoothctl info "$mac" </dev/null 2>/dev/null | grep -q "Connected: yes"; then
      timeout 2 bluetoothctl disconnect "$mac" </dev/null >/dev/null 2>&1 || true
    else
      if ! timeout 1.5 bluetoothctl info "$mac" </dev/null 2>/dev/null | grep -q "Paired: yes"; then
        timeout 4 bluetoothctl pair "$mac" </dev/null >/dev/null 2>&1 || true
      fi
      timeout 2 bluetoothctl trust "$mac" </dev/null >/dev/null 2>&1 || true
      if ! timeout 4 bluetoothctl connect "$mac" </dev/null >/dev/null 2>&1; then
        command -v notify-send >/dev/null 2>&1 && \
          spawn_detached timeout 2 notify-send -u low "Bluetooth" "Failed to connect to $mac"
      fi
    fi
    refresh_bt_async
    ;;
  blueman)
    "$EWW_CFG/scripts/popup-toggle.sh" close </dev/null >/dev/null 2>&1 || true
    spawn_detached blueman-manager
    ;;
esac
