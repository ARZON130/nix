#!/usr/bin/env bash
# PipeWire/PulseAudio mixer actions triggered by Eww Audio Mixer & Control Center.
# Coalesces rapid slider drags via latest-value pending files, drag timestamp coordination
# with audio-listen.sh, non-blocking flock, and timeout-bounded pactl calls.
set -u
export LC_NUMERIC=C
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

DRAG_TS_FILE="/tmp/arzon-vol-dragging.ts"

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

clamp_vol() {
  local v
  v="$(printf '%.0f' "${1:-0}" 2>/dev/null || echo 0)"
  case "$v" in ''|*[!0-9]*) v=0 ;; esac
  [ "$v" -gt 100 ] && v=100
  [ "$v" -lt 0 ] && v=0
  printf '%s' "$v"
}

coalesce_vol() {
  local key="$1" val="$2" mode="$3" target_id="${4:-}"
  local pending="/tmp/arzon-vol-${key}.pending"
  local lock="/tmp/arzon-vol-${key}.lock"

  # Record latest desired value and active drag timestamp immediately
  printf '%s\n' "$val" > "$pending"
  mark_dragging

  if command -v flock >/dev/null 2>&1; then
    exec 9>"$lock"
    flock -n 9 || exit 0
  fi

  local last="" cur=""
  # Short initial debounce window to coalesce rapid burst events from GTK3 scale
  sleep 0.05
  while true; do
    cur="$(cat "$pending" 2>/dev/null || true)"
    case "$cur" in ''|*[!0-9]*) break ;; esac
    if [ "$cur" != "$last" ]; then
      mark_dragging
      if [ "$mode" = "master" ]; then
        timeout 2 pactl set-sink-volume @DEFAULT_SINK@ "${cur}%" >/dev/null 2>&1 || true
      else
        timeout 2 pactl set-sink-input-volume "$target_id" "${cur}%" >/dev/null 2>&1 || true
      fi
      last="$cur"
    fi
    sleep 0.065
    cur="$(cat "$pending" 2>/dev/null || true)"
    [ "$cur" = "$last" ] && break
  done
  exec 9>&- 2>/dev/null || true
}

# === Command Dispatch ===
cmd="${1:-}"
case "$cmd" in
  master-vol)
    val="$(clamp_vol "${2:-0}")"
    coalesce_vol "master" "$val" "master"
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
      val="$(clamp_vol "${3:-0}")"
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
      # Move existing playback streams to the newly selected sink
      for sid in $(timeout 2 pactl -f json list sink-inputs 2>/dev/null | jq -r '.[].index' 2>/dev/null || true); do
        timeout 2 pactl move-sink-input "$sid" "$target" >/dev/null 2>&1 || true
      done
    fi
    ;;
esac
