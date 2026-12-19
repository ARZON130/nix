#!/usr/bin/env bash
# Notification Center actions for arzon-notif (DND toggle, clear history, dismiss single item).
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

EWW_CFG="$HOME/.config/eww"

refresh_notif() {
  timeout 2 eww -c "$EWW_CFG" poll notif_data >/dev/null 2>&1 || true
  timeout 2 eww -c "$EWW_CFG" poll control_data >/dev/null 2>&1 || true
}

case "${1:-}" in
  dnd-toggle)
    if command -v dunstctl >/dev/null 2>&1; then
      timeout 2 dunstctl set-paused toggle >/dev/null 2>&1 || true
    fi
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
