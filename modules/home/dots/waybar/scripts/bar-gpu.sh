#!/usr/bin/env bash
# Fast AMD GPU utilization and temperature module for Waybar (JSON + Pango).
set -u

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
COLORS_ENV="$STATE_DIR/bar-colors.env"

ARZON_FG="#d7cfc5"
ARZON_ACCENT="#ded6cc"
ARZON_ALERT="#e2342a"
# shellcheck disable=SC1090
[ -r "$COLORS_ENV" ] && source "$COLORS_ENV" 2>/dev/null || true

busy="--"
for p in /sys/class/drm/card*/device/gpu_busy_percent; do
  if [ -r "$p" ]; then
    IFS= read -r busy < "$p" || busy="--"
    break
  fi
done

temp=""
for h in /sys/class/hwmon/hwmon*; do
  [ -r "$h/name" ] || continue
  IFS= read -r hname < "$h/name" || continue
  if [ "$hname" = "amdgpu" ] && [ -r "$h/temp1_input" ]; then
    IFS= read -r raw_t < "$h/temp1_input" || raw_t=""
    case "$raw_t" in ''|*[!0-9]*) ;; *) temp=$(( raw_t / 1000 )) ;; esac
    break
  fi
done

icon_col="$ARZON_ACCENT"
cls="normal"
case "$busy" in
  ''|*[!0-9]*) ;;
  *)
    if [ "$busy" -ge 85 ]; then
      icon_col="$ARZON_ALERT"
      cls="high"
    fi
    ;;
esac

if [ -n "$temp" ]; then
  text="<span font='JetBrainsMono Nerd Font Propo 11' foreground='${icon_col}'>󰢮</span> ${busy}% ${temp}°C"
  tooltip="AMD GPU: ${busy}% load · ${temp}°C\nLeft: System Monitor"
else
  text="<span font='JetBrainsMono Nerd Font Propo 11' foreground='${icon_col}'>󰢮</span> ${busy}%"
  tooltip="AMD GPU: ${busy}% load\nLeft: System Monitor"
fi

jq -cn --arg text "$text" --arg tooltip "$tooltip" --arg cls "$cls" \
  '{text: $text, tooltip: $tooltip, class: $cls}'
