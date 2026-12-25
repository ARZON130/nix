#!/usr/bin/env bash
# Per-window opacity / transparency toggle for Hyprland 0.55+.
# Verified against `hyprctl getprop address:<addr> opacity|opaque` and
# `hyprctl dispatch setprop address:<addr> opacity <val>`.
# Usage:
#   window-opacity-toggle.sh          -> toggles translucent (0.82 / 0.78) <-> solid (1.0)
#   window-opacity-toggle.sh opaque   -> toggles forced `opaque` property (solidifies glass windows)
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

MODE="${1:-toggle}"
TRANSLUCENT_ACTIVE="0.82"
TRANSLUCENT_INACTIVE="0.78"
NOTIFY_ID=9431

command -v hyprctl >/dev/null 2>&1 || exit 0
command -v jq >/dev/null 2>&1 || exit 0

addr="$(timeout 1.2 hyprctl activewindow -j 2>/dev/null | jq -r '.address // empty' 2>/dev/null || true)"
[ -n "$addr" ] || exit 0

win="address:${addr}"

notify_state() {
  local title="$1" body="$2"
  command -v notify-send >/dev/null 2>&1 || return 0
  notify-send -u low -r "$NOTIFY_ID" -t 1400 -a "Hyprland" "$title" "$body" 2>/dev/null || true
}

if [ "$MODE" = "opaque" ]; then
  cur_opaque="$(timeout 1.2 hyprctl getprop "$win" opaque 2>/dev/null | tr -d '[:space:]' || echo false)"
  if [ "$cur_opaque" = "true" ]; then
    hyprctl dispatch setprop "$win" opaque false >/dev/null 2>&1 || true
    notify_state "Window Opacity" "Normal glass / client alpha restored"
  else
    hyprctl --batch "dispatch setprop ${win} opacity 1; dispatch setprop ${win} opacity_inactive 1; dispatch setprop ${win} opaque true" >/dev/null 2>&1 || true
    notify_state "Window Opacity" "Forced solid opaque (100%)"
  fi
  exit 0
fi

cur_op="$(timeout 1.2 hyprctl getprop "$win" opacity 2>/dev/null | tr -d '[:space:]' || echo 1)"
cur_opaque="$(timeout 1.2 hyprctl getprop "$win" opaque 2>/dev/null | tr -d '[:space:]' || echo false)"

is_translucent="$(awk -v v="$cur_op" 'BEGIN { print (v + 0 < 0.99 && v + 0 > 0) ? 1 : 0 }')"

if [ "$cur_opaque" = "true" ]; then
  hyprctl --batch "dispatch setprop ${win} opaque false; dispatch setprop ${win} opacity 1; dispatch setprop ${win} opacity_inactive 1" >/dev/null 2>&1 || true
  notify_state "Window Opacity" "Normal (100%)"
elif [ "$is_translucent" = "1" ]; then
  hyprctl --batch "dispatch setprop ${win} opaque false; dispatch setprop ${win} opacity 1; dispatch setprop ${win} opacity_inactive 1" >/dev/null 2>&1 || true
  notify_state "Window Opacity" "Solid (100%)"
else
  hyprctl --batch "dispatch setprop ${win} opaque false; dispatch setprop ${win} opacity ${TRANSLUCENT_ACTIVE}; dispatch setprop ${win} opacity_inactive ${TRANSLUCENT_INACTIVE}" >/dev/null 2>&1 || true
  notify_state "Window Opacity" "Translucent (82%)"
fi
