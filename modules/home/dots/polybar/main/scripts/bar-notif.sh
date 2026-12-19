#!/usr/bin/env bash
# Compact Polybar notification bell module: shows DND crossed-bell or active bell + history count.
# Keeps icon and count inside one clickable tag so the whole pill toggles arzon-notif.
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
BAR_COLORS_ENV="$STATE_DIR/bar-colors.env"

ARZON_FG="#d7cfc5"
ARZON_MUTED="#9b948b"
ARZON_ACCENT="#ded6cc"
[ -r "$BAR_COLORS_ENV" ] && . "$BAR_COLORS_ENV"

paused="false"
count="0"
if command -v dunstctl >/dev/null 2>&1; then
  paused="$(timeout 1 dunstctl is-paused 2>/dev/null || echo false)"
  hist_c="$(timeout 1 dunstctl count history 2>/dev/null || echo 0)"
  disp_c="$(timeout 1 dunstctl count displayed 2>/dev/null || echo 0)"
  case "$hist_c" in ''|*[!0-9]*) hist_c=0 ;; esac
  case "$disp_c" in ''|*[!0-9]*) disp_c=0 ;; esac
  count=$(( hist_c + disp_c ))
fi
case "$count" in ''|*[!0-9]*) count=0 ;; esac

cmd="\$HOME/.config/eww/scripts/popup-toggle.sh arzon-notif"
if [ "$paused" = "true" ]; then
  if [ "$count" -gt 0 ]; then
    printf '%%{A1:%s:}%%{T3}%%{F%s}󰂛%%{F-}%%{T-} %%{T4}%%{F%s}%s%%{F-}%%{T-}%%{A}\n' "$cmd" "$ARZON_MUTED" "$ARZON_MUTED" "$count"
  else
    printf '%%{A1:%s:}%%{T3}%%{F%s}󰂛%%{F-}%%{T-}%%{A}\n' "$cmd" "$ARZON_MUTED"
  fi
elif [ "$count" -gt 0 ]; then
  printf '%%{A1:%s:}%%{T3}%%{F%s}󰂚%%{F-}%%{T-} %%{T4}%%{F%s}%s%%{F-}%%{T-}%%{A}\n' "$cmd" "$ARZON_ACCENT" "$ARZON_FG" "$count"
else
  printf '%%{A1:%s:}%%{T3}%%{F%s}󰂚%%{F-}%%{T-}%%{A}\n' "$cmd" "$ARZON_MUTED"
fi
