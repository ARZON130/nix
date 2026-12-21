#!/usr/bin/env bash
# Fast DDC/CI display brightness module for Waybar (reads cached brightness value).
set -u

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
COLORS_ENV="$STATE_DIR/bar-colors.env"
BRIGHTNESS_VAL_FILE="/tmp/arzon-brightness.val"

ARZON_CYAN="#8dc4c7"
ARZON_ACCENT="#ded6cc"
# shellcheck disable=SC1090
[ -r "$COLORS_ENV" ] && source "$COLORS_ENV" 2>/dev/null || true

val=100
if [ -r "$BRIGHTNESS_VAL_FILE" ]; then
  IFS= read -r val < "$BRIGHTNESS_VAL_FILE" || val=100
  case "$val" in ''|*[!0-9]*) val=100 ;; esac
fi
[ "$val" -gt 100 ] && val=100
[ "$val" -lt 10 ] && val=10

if [ "$val" -ge 75 ]; then
  glyph="󰃠"
elif [ "$val" -ge 40 ]; then
  glyph="󰃟"
else
  glyph="󰃞"
fi

text="<span font='JetBrainsMono Nerd Font Propo 11' foreground='${ARZON_ACCENT}'>${glyph}</span> ${val}%"
tooltip="Monitor Brightness (DDC/CI): ${val}%\nLeft: Control Center · Scroll: Adjust ±5%"

jq -cn --arg text "$text" --arg tooltip "$tooltip" \
  '{text: $text, tooltip: $tooltip, class: "brightness"}'
