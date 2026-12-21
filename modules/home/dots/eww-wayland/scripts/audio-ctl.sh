#!/usr/bin/env bash
# Wayland PipeWire/PulseAudio mixer controller for Eww Audio Mixer, Control Center, and Waybar.
# Supports optional 150% Audio Boost (~/.local/state/arzon/audio-boost), exact 100%/150% ceiling,
# coalesced slider drags, and instant SIGUSR1 refresh of audio-listen.sh.
set -u
export LC_NUMERIC=C
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
AUDIO_BOOST_FILE="$STATE_DIR/audio-boost"
LISTEN_PID_FILE="/tmp/arzon-wl-audio-listen.pid"
DRAG_TS_FILE="/tmp/arzon-wl-vol-dragging.ts"
mkdir -p "$STATE_DIR"

now_ms() {
  local t
  t="$(date +%s%3N 2>/dev/null || true)"
  case "$t" in
    ''|*[!0-9]*) t=$(( $(date +%s) * 1000 )) ;;
  esac
  printf '%s' "$t"
}

mark_dragging() {
  printf '%s\n' "$(now_ms)" > "$DRAG_TS_FILE" 2>/dev/null || true
}

boost_enabled() {
  local b="0"
  [ -r "$AUDIO_BOOST_FILE" ] && IFS= read -r b < "$AUDIO_BOOST_FILE" || b="0"
  [ "$b" = "1" ] || [ "$b" = "true" ]
}

max_master_vol() {
  if boost_enabled; then
    printf '150'
  else
    printf '100'
  fi
}

clamp_vol() {
  local v max_v="${2:-100}"
  v="$(printf '%.0f' "${1:-0}" 2>/dev/null || echo 0)"
  case "$v" in ''|*[!0-9]*) v=0 ;; esac
  [ "$v" -gt "$max_v" ] && v="$max_v"
  [ "$v" -lt 0 ] && v=0
  printf '%s' "$v"
}

current_master_vol() {
  local v
  v="$(timeout 1.5 pactl get-sink-volume @DEFAULT_SINK@ 2>/dev/null | awk -F'/' 'NR==1 {gsub(/[^0-9]/,"",$2); print $2}' || echo 0)"
  case "$v" in ''|*[!0-9]*) v=0 ;; esac
  printf '%s' "$v"
}

set_master_vol_exact() {
  local pct="$1"
  timeout 2 pactl set-sink-volume @DEFAULT_SINK@ "${pct}%" >/dev/null 2>&1 || true
}

notify_listener() {
  if [ -r "$LISTEN_PID_FILE" ]; then
    local lpid=""
    IFS= read -r lpid < "$LISTEN_PID_FILE" || lpid=""
    [ -n "$lpid" ] && kill -USR1 "$lpid" 2>/dev/null || true
  fi
}

coalesce_vol() {
  local key="$1" val="$2" mode="$3" target_id="${4:-}"
  local pending="/tmp/arzon-wl-vol-${key}.pending"
  local lock="/tmp/arzon-wl-vol-${key}.lock"

  printf '%s\n' "$val" > "$pending"
  mark_dragging

  if command -v flock >/dev/null 2>&1; then
    exec 9>"$lock"
    flock -n 9 || exit 0
  fi

  local last="" cur=""
  sleep 0.04
  while true; do
    cur="$(cat "$pending" 2>/dev/null || true)"
    case "$cur" in ''|*[!0-9]*) break ;; esac
    if [ "$cur" != "$last" ]; then
      mark_dragging
      if [ "$mode" = "master" ]; then
        set_master_vol_exact "$cur"
      else
        timeout 2 pactl set-sink-input-volume "$target_id" "${cur}%" >/dev/null 2>&1 || true
      fi
      last="$cur"
    fi
    sleep 0.06
    cur="$(cat "$pending" 2>/dev/null || true)"
    [ "$cur" = "$last" ] && break
  done
  exec 9>&- 2>/dev/null || true
}

cmd="${1:-}"
case "$cmd" in
  master-vol)
    max_v="$(max_master_vol)"
    val="$(clamp_vol "${2:-0}" "$max_v")"
    coalesce_vol "master" "$val" "master"
    ;;
  step-up)
    step="${2:-5}"
    max_v="$(max_master_vol)"
    cur="$(current_master_vol)"
    next=$(( cur + step ))
    [ "$next" -gt "$max_v" ] && next="$max_v"
    set_master_vol_exact "$next"
    ;;
  step-down)
    step="${2:-5}"
    cur="$(current_master_vol)"
    next=$(( cur - step ))
    [ "$next" -lt 0 ] && next=0
    set_master_vol_exact "$next"
    ;;
  boost-toggle)
    if boost_enabled; then
      printf '0\n' > "$AUDIO_BOOST_FILE"
      cur="$(current_master_vol)"
      if [ "$cur" -gt 100 ]; then
        set_master_vol_exact 100
      fi
    else
      printf '1\n' > "$AUDIO_BOOST_FILE"
    fi
    notify_listener
    ;;
  master-mute)
    timeout 2 pactl set-sink-mute @DEFAULT_SINK@ toggle >/dev/null 2>&1 || true
    ;;
  mic-mute)
    timeout 2 pactl set-source-mute @DEFAULT_SOURCE@ toggle >/dev/null 2>&1 || true
    ;;
  next-sink)
    if command -v flock >/dev/null 2>&1; then
      exec 9>"/tmp/arzon-sink-switch.lock"
      flock -n 9 || exit 0
    fi
    cur_sink="$(timeout 2 pactl get-default-sink 2>/dev/null || true)"
    sinks_json="$(timeout 2 pactl -f json list sinks 2>/dev/null || echo '[]')"
    next_sink="$(printf '%s' "$sinks_json" | jq -r --arg cur "$cur_sink" '
      [.[].name] as $names |
      if ($names | length) == 0 then ""
      else
        (($names | index($cur)) // -1) as $i |
        $names[($i + 1) % ($names | length)]
      end
    ' 2>/dev/null || true)"
    if [ -n "$next_sink" ] && [ "$next_sink" != "$cur_sink" ]; then
      timeout 2 pactl set-default-sink "$next_sink" >/dev/null 2>&1 || true
      for sid in $(timeout 2 pactl -f json list sink-inputs 2>/dev/null | jq -r '.[].index' 2>/dev/null || true); do
        timeout 2 pactl move-sink-input "$sid" "$next_sink" >/dev/null 2>&1 || true
      done
    fi
    exec 9>&- 2>/dev/null || true
    ;;
  app-vol)
    id="${2:-}"
    if [ -n "$id" ]; then
      val="$(clamp_vol "${3:-0}" 100)"
      coalesce_vol "app-${id}" "$val" "app" "$id"
    fi
    ;;
  app-mute)
    id="${2:-}"
    [ -n "$id" ] && timeout 2 pactl set-sink-input-mute "$id" toggle >/dev/null 2>&1 || true
    ;;
  set-sink)
    target="${2:-}"
    if [ -n "$target" ]; then
      timeout 2 pactl set-default-sink "$target" >/dev/null 2>&1 || true
      for sid in $(timeout 2 pactl -f json list sink-inputs 2>/dev/null | jq -r '.[].index' 2>/dev/null || true); do
        timeout 2 pactl move-sink-input "$sid" "$target" >/dev/null 2>&1 || true
      done
    fi
    ;;
esac
