#!/usr/bin/env bash
# Bluetooth actions (power, scan, pair/connect, Blueman) for Eww panels.
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

# === Configuration & Concurrency Lock ===
EWW_CFG="$HOME/.config/eww"
BT_LOCK="/tmp/arzon-bt.lock"

if command -v flock >/dev/null 2>&1; then
  exec 9>"$BT_LOCK"
  flock -n 9 || exit 0
fi

# === Helpers ===
spawn_detached() {
  if command -v setsid >/dev/null 2>&1; then
    setsid -f "$@" </dev/null >/dev/null 2>&1 8>&- 9>&-
  else
    nohup "$@" </dev/null >/dev/null 2>&1 8>&- 9>&- &
  fi
}

refresh_bt() {
  sleep 0.25
  timeout 2 eww -c "$EWW_CFG" poll bt_data >/dev/null 2>&1 || true
}

# === Command Dispatch ===
case "${1:-}" in
  power-toggle)
    if timeout 2 bluetoothctl show 2>/dev/null | grep -q "Powered: yes"; then
      timeout 3 bluetoothctl power off >/dev/null 2>&1 || true
    else
      timeout 3 bluetoothctl power on >/dev/null 2>&1 || true
    fi
    refresh_bt
    ;;
  scan-toggle)
    if timeout 2 bluetoothctl show 2>/dev/null | grep -q "Discovering: yes"; then
      timeout 3 bluetoothctl scan off >/dev/null 2>&1 || true
      refresh_bt
    else
      timeout 3 bluetoothctl power on >/dev/null 2>&1 || true
      # Run a bounded 12-second discovery session in the background with lock FDs closed
      (
        timeout 12 bluetoothctl scan on >/dev/null 2>&1 || true
        timeout 3 bluetoothctl scan off >/dev/null 2>&1 || true
        timeout 2 eww -c "$EWW_CFG" poll bt_data >/dev/null 2>&1 || true
      ) </dev/null >/dev/null 2>&1 8>&- 9>&- &
      refresh_bt
    fi
    ;;
  toggle-device)
    mac="${2:-}"
    [ -z "$mac" ] && exit 0
    if timeout 2 bluetoothctl info "$mac" 2>/dev/null | grep -q "Connected: yes"; then
      timeout 3 bluetoothctl disconnect "$mac" >/dev/null 2>&1 || true
    else
      if ! timeout 2 bluetoothctl info "$mac" 2>/dev/null | grep -q "Paired: yes"; then
        timeout 5 bluetoothctl pair "$mac" >/dev/null 2>&1 || true
      fi
      timeout 3 bluetoothctl trust "$mac" >/dev/null 2>&1 || true
      if ! timeout 5 bluetoothctl connect "$mac" >/dev/null 2>&1; then
        notify-send -u low "Bluetooth" "Failed to connect to $mac" 2>/dev/null || true
      fi
    fi
    refresh_bt
    ;;
  blueman)
    "$EWW_CFG/scripts/popup-toggle.sh" close
    spawn_detached blueman-manager
    ;;
esac
