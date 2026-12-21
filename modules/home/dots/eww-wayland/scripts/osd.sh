#!/usr/bin/env bash
# Lightweight, non-blocking volume/mute/mic/brightness OSD via Dunst progress bar.
# Uses x-dunst-stack-tag and transient=true so rapid key repeats stay fluid and never
# clutter notification history.
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
AUDIO_BOOST_FILE="$STATE_DIR/audio-boost"
BRIGHTNESS_VAL_FILE="/tmp/arzon-brightness.val"

max_vol_cap() {
  local b="0"
  [ -r "$AUDIO_BOOST_FILE" ] && IFS= read -r b < "$AUDIO_BOOST_FILE" || b="0"
  if [ "$b" = "1" ] || [ "$b" = "true" ]; then echo 150; else echo 100; fi
}

send_osd() {
  local title="$1" body="$2" pct="${3:-}"
  command -v notify-send >/dev/null 2>&1 || return 0
  if [ -n "$pct" ]; then
    notify-send -u low -t 1500 -a "OSD" \
      -h "int:value:${pct}" \
      -h "string:x-dunst-stack-tag:arzon-osd" \
      -h "boolean:transient:true" \
      "$title" "$body" </dev/null >/dev/null 2>&1 &
  else
    notify-send -u low -t 1500 -a "OSD" \
      -h "string:x-dunst-stack-tag:arzon-osd" \
      -h "boolean:transient:true" \
      "$title" "$body" </dev/null >/dev/null 2>&1 &
  fi
}

show_volume_osd() {
  local vol muted icon bar_pct
  vol="$(timeout 1 pactl get-sink-volume @DEFAULT_SINK@ 2>/dev/null | awk -F'/' 'NR==1 {gsub(/[^0-9]/,"",$2); print $2}' || echo 0)"
  muted="$(timeout 1 pactl get-sink-mute @DEFAULT_SINK@ 2>/dev/null | awk '{print $2}' || echo no)"
  case "$vol" in ''|*[!0-9]*) vol=0 ;; esac
  [ "$vol" -gt 150 ] && vol=150
  bar_pct="$vol"
  [ "$bar_pct" -gt 100 ] && bar_pct=100

  if [ "$muted" = "yes" ] || [ "$vol" -eq 0 ]; then
    send_osd "󰝟  Volume" "Muted" 0
  else
    if [ "$vol" -lt 35 ]; then icon="󰕿"
    elif [ "$vol" -lt 70 ]; then icon="󰖀"
    else icon="󰕾"; fi
    send_osd "${icon}  Volume" "${vol}%" "$bar_pct"
  fi
}

show_mic_osd() {
  local muted
  muted="$(timeout 1 pactl get-source-mute @DEFAULT_SOURCE@ 2>/dev/null | awk '{print $2}' || echo no)"
  if [ "$muted" = "yes" ]; then
    send_osd "󰍭  Microphone" "Muted"
  else
    send_osd "󰍬  Microphone" "Active"
  fi
}

case "${1:-}" in
  vol-up)
    "$SCRIPT_DIR/audio-ctl.sh" step-up 5 </dev/null >/dev/null 2>&1 || true
    show_volume_osd
    ;;
  vol-down)
    "$SCRIPT_DIR/audio-ctl.sh" step-down 5 </dev/null >/dev/null 2>&1 || true
    show_volume_osd
    ;;
  vol-mute)
    timeout 1 pactl set-sink-mute @DEFAULT_SINK@ toggle </dev/null >/dev/null 2>&1 || true
    show_volume_osd
    ;;
  mic-mute)
    timeout 1 pactl set-source-mute @DEFAULT_SOURCE@ toggle </dev/null >/dev/null 2>&1 || true
    show_mic_osd
    ;;
  brightness)
    val="${2:-100}"
    case "$val" in ''|*[!0-9]*) val=100 ;; esac
    [ "$val" -gt 100 ] && val=100
    [ "$val" -lt 0 ] && val=0
    send_osd "󰃠  Brightness" "${val}%" "$val"
    ;;
  bright-up|bright-down)
    cur=100
    [ -r "$BRIGHTNESS_VAL_FILE" ] && IFS= read -r cur < "$BRIGHTNESS_VAL_FILE"
    case "$cur" in ''|*[!0-9]*) cur=100 ;; esac
    if [ "${1}" = "bright-up" ]; then next=$((cur + 10)); else next=$((cur - 10)); fi
    [ "$next" -gt 100 ] && next=100
    [ "$next" -lt 10 ] && next=10
    setsid -f "$SCRIPT_DIR/control-ctl.sh" brightness-set "$next" --no-osd </dev/null >/dev/null 2>&1
    send_osd "󰃠  Brightness" "${next}%" "$next"
    ;;
esac
