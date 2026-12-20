#!/usr/bin/env bash
# Notification Center actions for Wayland arzon-notif (DND toggle, clear history, dismiss item).
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EWW_CFG="${ARZON_EWW_WL_CFG:-$HOME/.config/eww-wayland}"
[ -d "$EWW_CFG" ] || EWW_CFG="$(cd "$SCRIPT_DIR/.." && pwd)"

refresh_notif() {
  timeout 2 eww -c "$EWW_CFG" poll notif_data >/dev/null 2>&1 || true
  timeout 2 eww -c "$EWW_CFG" poll control_data >/dev/null 2>&1 || true
}

case "${1:-}" in
  dnd-toggle)
    command -v dunstctl >/dev/null 2>&1 && timeout 2 dunstctl set-paused toggle >/dev/null 2>&1 || true
    refresh_notif
    ;;
  clear-all)
    if command -v dunstctl >/dev/null 2>&1; then
      timeout 2 dunstctl history-clear >/dev/null 2>&1 || true
      timeout 2 dunstctl close-all >/dev/null 2>&1 || true
    fi
    refresh_notif
    ;;
  remove)
    nid="${2:-}"
    if [ -n "$nid" ] && command -v dunstctl >/dev/null 2>&1; then
      timeout 2 dunstctl history-rm "$nid" >/dev/null 2>&1 || true
    fi
    refresh_notif
    ;;
esac
