#!/usr/bin/env bash
# Streams cleanly formatted MPRIS playback status as Waybar JSON with Pango markup.
# Cleans up child playerctl processes immediately on exit/SIGPIPE so reloads never leak processes.
set -u

PLAYERCTL_PID=""
cleanup() {
  [ -n "$PLAYERCTL_PID" ] && kill "$PLAYERCTL_PID" 2>/dev/null || true
  exit 0
}
trap cleanup EXIT PIPE TERM INT HUP

# === Paths & Constants ===
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
COLORS_ENV="$STATE_DIR/bar-colors.env"
SEP=$'\x1f'

# === Theme Loader ===
load_colors() {
  ARZON_FG="#d7cfc5"
  ARZON_ACCENT="#ded6cc"
  ARZON_MUTED="#9b948b"
  ARZON_MEDIA_ISLAND="true"
  # shellcheck disable=SC1090
  [ -r "$COLORS_ENV" ] && source "$COLORS_ENV" 2>/dev/null || true
}

pango_escape() {
  local s="$1"
  s="${s//&/&amp;}"
  s="${s//</&lt;}"
  s="${s//>/&gt;}"
  printf '%s' "$s"
}

# === Waybar JSON Formatter ===
emit_empty() {
  printf '{"text":"","tooltip":"","class":"stopped"}\n' || exit 0
}

print_bar() {
  local st="$1" title="$2" artist="${3:-}"
  if [ "$st" != "Playing" ] && [ "$st" != "Paused" ]; then
    emit_empty
    return
  fi

  load_colors
  local raw clean esc_clean play_glyph play_col note_col max_len text tooltip cls
  max_len=18
  [ "${ARZON_MEDIA_ISLAND:-true}" = "false" ] && max_len=22

  raw="$(printf '%s' "$title" | tr -d '\r\n' | sed 's/^([0-9]\+)[[:space:]]*//; s/^[[:space:]]*//; s/[[:space:]]*$//')"
  [ -z "$raw" ] && raw="Media"
  if [ "${#raw}" -gt "$max_len" ]; then
    clean="${raw:0:$((max_len - 1))}…"
  else
    clean="$raw"
  fi
  esc_clean="$(pango_escape "$clean")"

  if [ "$st" = "Playing" ]; then
    play_glyph="󰏤"
    play_col="$ARZON_ACCENT"
    note_col="$ARZON_ACCENT"
    cls="playing"
  else
    play_glyph="󰐊"
    play_col="$ARZON_MUTED"
    note_col="$ARZON_MUTED"
    cls="paused"
  fi

  text="<span font='JetBrainsMono Nerd Font Propo 11' foreground='${note_col}'>󰎈</span> <span foreground='${ARZON_FG}'>${esc_clean}</span>  <span font='JetBrainsMono Nerd Font Propo 11' foreground='${play_col}'>${play_glyph}</span>"

  if [ -n "$artist" ]; then
    tooltip="${st}: ${artist} — ${raw}"$'\n'"Left: Media Popup · Right: Play/Pause · Scroll: Next/Prev"
  else
    tooltip="${st}: ${raw}"$'\n'"Left: Media Popup · Right: Play/Pause · Scroll: Next/Prev"
  fi

  jq -cn --arg text "$text" --arg tooltip "$tooltip" --arg cls "$cls" \
    '{text: $text, tooltip: $tooltip, class: $cls}' || exit 0
}

# === Event Loop ===
while true; do
  # Self-terminate if parent Waybar disappeared
  [ "${PPID:-1}" -le 1 ] && exit 0
  if playerctl status >/dev/null 2>&1; then
    exec 3< <(playerctl --follow metadata --format "{{status}}${SEP}{{title}}${SEP}{{artist}}" 2>/dev/null)
    PLAYERCTL_PID="$!"
    while true; do
      if IFS="$SEP" read -t 3 -r -u 3 st ti ar; then
        print_bar "$st" "$ti" "$ar"
      else
        rc=$?
        [ "${PPID:-1}" -le 1 ] && exit 0
        # rc > 128 means timeout; keep waiting while playerctl is alive
        if [ "$rc" -le 128 ]; then
          break
        fi
        kill -0 "$PLAYERCTL_PID" 2>/dev/null || break
      fi
    done
    exec 3<&-
    kill "$PLAYERCTL_PID" 2>/dev/null || true
    wait "$PLAYERCTL_PID" 2>/dev/null || true
    PLAYERCTL_PID=""
    emit_empty
  else
    emit_empty
  fi
  sleep 2
done
