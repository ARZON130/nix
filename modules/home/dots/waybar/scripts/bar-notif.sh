#!/usr/bin/env bash
# Compact Waybar notification bell module: shows Dunst DND crossed-bell or active bell + count.
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
BAR_COLORS_ENV="$STATE_DIR/bar-colors.env"

ARZON_FG="#d7cfc5"
ARZON_MUTED="#9b948b"
ARZON_ACCENT="#ded6cc"
# shellcheck disable=SC1090
[ -r "$BAR_COLORS_ENV" ] && source "$BAR_COLORS_ENV" 2>/dev/null || true

paused="false"
count=0
if command -v dunstctl >/dev/null 2>&1; then
  paused="$(timeout 1 dunstctl is-paused 2>/dev/null || echo false)"
  hist_c="$(timeout 1 dunstctl count history 2>/dev/null || echo 0)"
  disp_c="$(timeout 1 dunstctl count displayed 2>/dev/null || echo 0)"
  case "$hist_c" in ''|*[!0-9]*) hist_c=0 ;; esac
  case "$disp_c" in ''|*[!0-9]*) disp_c=0 ;; esac
  count=$(( hist_c + disp_c ))
fi
case "$count" in ''|*[!0-9]*) count=0 ;; esac

if [ "$paused" = "true" ]; then
  cls="dnd"
  dnd_label="DND active"
  if [ "$count" -gt 0 ]; then
    text="<span font='JetBrainsMono Nerd Font Propo 11' foreground='${ARZON_MUTED}'>󰂛</span> <span foreground='${ARZON_MUTED}'>${count}</span>"
  else
    text="<span font='JetBrainsMono Nerd Font Propo 11' foreground='${ARZON_MUTED}'>󰂛</span>"
  fi
elif [ "$count" -gt 0 ]; then
  cls="unread"
  dnd_label="Active"
  text="<span font='JetBrainsMono Nerd Font Propo 11' foreground='${ARZON_ACCENT}'>󰂚</span> <span foreground='${ARZON_FG}'>${count}</span>"
else
  cls="empty"
  dnd_label="Active"
  text="<span font='JetBrainsMono Nerd Font Propo 11' foreground='${ARZON_MUTED}'>󰂚</span>"
fi

tooltip="Notifications: ${count} (${dnd_label})"$'\n'"Left: Notification Center · Right: Toggle DND"
jq -cn --arg text "$text" --arg tooltip "$tooltip" --arg cls "$cls" \
  '{text: $text, tooltip: $tooltip, class: $cls}'
