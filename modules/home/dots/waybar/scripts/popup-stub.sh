#!/usr/bin/env bash
# Placeholder click handler for Arzon Eww popups awaiting Phase 2 Wayland migration.
set -u

target="${1:-arzon-popup}"
if command -v notify-send >/dev/null 2>&1; then
  notify-send -u low -a "Waybar" "Popup pending (Phase 2)" "${target} will be migrated to Wayland in Phase 2."
fi
