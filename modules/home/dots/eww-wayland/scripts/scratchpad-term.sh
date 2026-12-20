#!/usr/bin/env bash
# Toggles a floating, centered Alacritty scratchpad on Hyprland special:term.
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

if timeout 1 hyprctl -j clients 2>/dev/null | jq -e 'any(.[]; .class == "ArzonScratchpad")' >/dev/null 2>&1; then
  hyprctl dispatch togglespecialworkspace term >/dev/null 2>&1 || true
else
  setsid -f alacritty --class ArzonScratchpad </dev/null >/dev/null 2>&1
fi
