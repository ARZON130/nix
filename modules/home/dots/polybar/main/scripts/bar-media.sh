#!/usr/bin/env bash
# Streams cleanly formatted MPRIS playback controls into Polybar with live theme colors.
set -u
trap 'exit 0' PIPE TERM INT

# === Paths & Constants ===
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
COLORS_ENV="$STATE_DIR/bar-colors.env"
SEP=$'\x1f'

# === Theme Loader ===
load_colors() {
  ARZON_FG="#d7cfc5"
  ARZON_ACCENT="#ded6cc"
  ARZON_MUTED="#9b948b"
  ARZON_SEP="#40d7cfc5"
  ARZON_MEDIA_ISLAND="true"
  ARZON_MEDIA_ZONE="center"
  # shellcheck disable=SC1090
  [ -f "$COLORS_ENV" ] && source "$COLORS_ENV" 2>/dev/null || true
}

# === Polybar Output Formatter ===
print_bar() {
  local st="$1" title="$2"
  if [ "$st" != "Playing" ] && [ "$st" != "Paused" ]; then
    echo ""
    return
  fi

  load_colors
  local raw clean play_icon note_col max_len
  max_len=18
  [ "${ARZON_MEDIA_ISLAND:-true}" = "false" ] && max_len=22

  raw="$(printf '%s' "$title" | tr -d '\r\n' | sed 's/^([0-9]\+)[[:space:]]*//; s/%{//g; s/^[[:space:]]*//; s/[[:space:]]*$//')"
  [ -z "$raw" ] && raw="Media"
  if [ "${#raw}" -gt "$max_len" ]; then
    clean="${raw:0:$((max_len - 1))}…"
  else
    clean="$raw"
  fi

  if [ "$st" = "Playing" ]; then
    play_icon="%{T3}%{F${ARZON_ACCENT}}󰏤%{F-}%{T-}"
    note_col="$ARZON_ACCENT"
  else
    play_icon="%{T3}%{F${ARZON_MUTED}}󰐊%{F-}%{T-}"
    note_col="$ARZON_MUTED"
  fi

  local prev_btn="%{A1:playerctl previous:}%{T3}%{F${ARZON_MUTED}}󰒮%{F-}%{T-}%{A}"
  local play_btn="%{A1:playerctl play-pause:}${play_icon}%{A}"
  local next_btn="%{A1:playerctl next:}%{T3}%{F${ARZON_MUTED}}󰒭%{F-}%{T-}%{A}"
  local title_btn="%{A1:\$HOME/.config/eww/scripts/popup-toggle.sh arzon-media:}%{T3}%{F${note_col}}󰎈%{F-}%{T-} %{F${ARZON_FG}}${clean}%{F-}%{A}"

  local body="${title_btn}  ${prev_btn}  ${play_btn}  ${next_btn}"

  if [ "${ARZON_MEDIA_ZONE:-center}" = "center" ]; then
    echo "%{F${ARZON_SEP}}·%{F-}  ${body}"
  else
    echo "${body}"
  fi
}

# === Event Loop ===
while true; do
  if playerctl status >/dev/null 2>&1; then
    playerctl --follow metadata --format "{{status}}${SEP}{{title}}" 2>/dev/null | \
    while IFS="$SEP" read -r st ti; do
      print_bar "$st" "$ti"
    done
    echo ""
  else
    echo ""
  fi
  sleep 2
done
