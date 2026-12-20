#!/usr/bin/env bash
# Non-blocking Notification Center actions for Wayland arzon-notif.
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EWW_CFG="${ARZON_EWW_WL_CFG:-$HOME/.config/eww-wayland}"
[ -d "$EWW_CFG" ] || EWW_CFG="$(cd "$SCRIPT_DIR/.." && pwd)"

spawn_detached() {
  if command -v setsid >/dev/null 2>&1; then
    setsid -f "$@" </dev/null >/dev/null 2>&1 7>&- 8>&- 9>&-
  else
    nohup "$@" </dev/null >/dev/null 2>&1 7>&- 8>&- 9>&- &
  fi
}

refresh_notif_async() {
  spawn_detached timeout 2 eww -c "$EWW_CFG" poll notif_data
  spawn_detached timeout 2 eww -c "$EWW_CFG" poll control_data
}

case "${1:-}" in
  dnd-toggle)
    command -v dunstctl >/dev/null 2>&1 && timeout 1.5 dunstctl set-paused toggle </dev/null >/dev/null 2>&1 || true
    refresh_notif_async
    ;;
  clear-all)
    if command -v dunstctl >/dev/null 2>&1; then
      timeout 1.5 dunstctl history-clear </dev/null >/dev/null 2>&1 || true
      timeout 1.5 dunstctl close-all </dev/null >/dev/null 2>&1 || true
    fi
    refresh_notif_async
    ;;
  remove)
    nid="${2:-}"
    if [ -n "$nid" ] && command -v dunstctl >/dev/null 2>&1; then
      timeout 1.5 dunstctl history-rm "$nid" </dev/null >/dev/null 2>&1 || true
    fi
    refresh_notif_async
    ;;
esac
