#!/usr/bin/env bash
# Wayland PipeWire/PulseAudio mixer helper for Quickshell AudioService.
# Supports toggleable Boost (100% default / 150% boosted), grouped multi-stream apps,
# and race-free volume coalescing.
set -u
export LC_NUMERIC=C
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
BOOST_FILE="$STATE_DIR/audio-boost"
LISTEN_PID_FILE="/tmp/arzon-wl-audio-listen.pid"
MEDIA_LISTEN_PID_FILE="/tmp/arzon-wl-media-listen.pid"
DRAG_TS_FILE="/tmp/arzon-wl-vol-dragging.ts"

mkdir -p "$STATE_DIR"

write_atomic() {
  local target="$1" val="$2" tmp
  tmp="${target}.tmp.$$"
  if printf '%s\n' "$val" > "$tmp" 2>/dev/null; then
    mv -f "$tmp" "$target" 2>/dev/null || rm -f "$tmp"
  else
    rm -f "$tmp"
  fi
}

spawn_detached() {
  if command -v setsid >/dev/null 2>&1; then
    setsid -f "$@" </dev/null >/dev/null 2>&1 7>&- 8>&- 9>&-
  else
    nohup "$@" </dev/null >/dev/null 2>&1 7>&- 8>&- 9>&- &
  fi
}

now_ms() {
  local t
  t="$(date +%s%3N 2>/dev/null || true)"
  case "$t" in
    ''|*[!0-9]*) t=$(( $(date +%s) * 1000 )) ;;
  esac
  printf '%s' "$t"
}

is_boost_enabled() {
  [ -r "$BOOST_FILE" ] && [ "$(tr -d '[:space:]' < "$BOOST_FILE" 2>/dev/null || true)" = "true" ]
}

active_max_vol() {
  if is_boost_enabled; then
    printf '150'
  else
    printf '100'
  fi
}

mark_dragging() {
  printf '%s\n' "$(now_ms)" > "$DRAG_TS_FILE" 2>/dev/null || true
}

clear_dragging() {
  rm -f "$DRAG_TS_FILE" 2>/dev/null || true
}

clamp_vol() {
  local v max_v="${2:-$(active_max_vol)}"
  v="$(printf '%.0f' "${1:-0}" 2>/dev/null || echo 0)"
  case "$v" in ''|*[!0-9]*) v=0 ;; esac
  [ "$v" -gt "$max_v" ] && v="$max_v"
  [ "$v" -lt 0 ] && v=0
  printf '%s' "$v"
}

norm_to_pct() {
  local raw="${1:-0}" max_v="${2:-$(active_max_vol)}"
  awk -v r="$raw" -v m="$max_v" 'BEGIN {
    v = int(((r + 0.0) * m / 99.0) + 0.5)
    if (v < 0) v = 0
    if (v > m) v = m
    printf "%d", v
  }'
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

set_app_vol_group() {
  local ids_csv="$1" pct="$2" sid
  local IFS=','
  for sid in $ids_csv; do
    case "$sid" in ''|*[!0-9]*) continue ;; esac
    timeout 2 pactl set-sink-input-volume "$sid" "${pct}%" >/dev/null 2>&1 || true
  done
}

toggle_app_mute_group() {
  local ids_csv="$1" first_id="" mute_state="" target_state="1" sid
  local IFS=','
  for sid in $ids_csv; do
    case "$sid" in ''|*[!0-9]*) continue ;; esac
    [ -z "$first_id" ] && first_id="$sid"
  done
  [ -n "$first_id" ] || return 0
  mute_state="$(timeout 1.5 pactl -f json list sink-inputs 2>/dev/null \
    | jq -r --argjson id "$first_id" 'map(select(.index == $id))[0].mute // false' 2>/dev/null || echo false)"
  [ "$mute_state" = "true" ] && target_state="0" || target_state="1"
  for sid in $ids_csv; do
    case "$sid" in ''|*[!0-9]*) continue ;; esac
    timeout 2 pactl set-sink-input-mute "$sid" "$target_state" >/dev/null 2>&1 || true
  done
}

notify_listener() {
  local pf lpid
  for pf in "$LISTEN_PID_FILE" "$MEDIA_LISTEN_PID_FILE"; do
    if [ -r "$pf" ]; then
      lpid=""
      IFS= read -r lpid < "$pf" || lpid=""
      [ -n "$lpid" ] && kill -USR1 "$lpid" 2>/dev/null || true
    fi
  done
}

clamp_all_over_100() {
  local mvol
  mvol="$(current_master_vol)"
  [ "$mvol" -gt 100 ] && set_master_vol_exact 100

  local over_ids sid
  over_ids="$(timeout 2 pactl -f json list sink-inputs 2>/dev/null | jq -r '
    .[] |
    ([(.volume // {}) | to_entries[]?.value.value_percent // empty | rtrimstr("%") | tonumber]
     | if length > 0 then (add / length | round) else 0 end) as $v |
    select($v > 100) | .index
  ' 2>/dev/null || true)"
  for sid in $over_ids; do
    case "$sid" in ''|*[!0-9]*) continue ;; esac
    timeout 2 pactl set-sink-input-volume "$sid" "100%" >/dev/null 2>&1 || true
  done
}

enqueue_vol() {
  local key="$1" val="$2" mode="$3" target_ids="${4:-}"
  local safe_key="${key//,/_}"
  local pending="/tmp/arzon-wl-vol-${safe_key}.pending"
  local wlock="/tmp/arzon-wl-vol-${safe_key}.wlock"
  local lock="/tmp/arzon-wl-vol-${safe_key}.lock"

  if command -v flock >/dev/null 2>&1; then
    exec 8>"$wlock"
    flock -w 1 8 || true
    write_atomic "$pending" "$val"
    mark_dragging
    exec 8>&- 2>/dev/null || true

    exec 9>"$lock"
    if flock -n 9; then
      exec 9>&- 2>/dev/null || true
      spawn_detached "$0" _vol-worker "$safe_key" "$mode" "$target_ids"
    else
      exec 9>&- 2>/dev/null || true
    fi
  else
    write_atomic "$pending" "$val"
    mark_dragging
    if [ "$mode" = "master" ]; then
      set_master_vol_exact "$val"
    else
      set_app_vol_group "$target_ids" "$val"
    fi
    clear_dragging
    notify_listener
  fi
}

run_vol_worker() {
  local safe_key="$1" mode="$2" target_ids="${3:-}"
  local pending="/tmp/arzon-wl-vol-${safe_key}.pending"
  local lock="/tmp/arzon-wl-vol-${safe_key}.lock"

  if command -v flock >/dev/null 2>&1; then
    exec 9>"$lock"
    flock -n 9 || exit 0
  fi

  local last="" cur="" idle_ticks=0
  while true; do
    cur="$(cat "$pending" 2>/dev/null || true)"
    case "$cur" in ''|*[!0-9]*) break ;; esac
    if [ "$cur" != "$last" ]; then
      mark_dragging
      if [ "$mode" = "master" ]; then
        set_master_vol_exact "$cur"
      else
        set_app_vol_group "$target_ids" "$cur"
      fi
      last="$cur"
      idle_ticks=0
    else
      idle_ticks=$(( idle_ticks + 1 ))
      [ "$idle_ticks" -ge 4 ] && break
    fi
    sleep 0.04
  done

  cur="$(cat "$pending" 2>/dev/null || true)"
  case "$cur" in
    ''|*[!0-9]*) ;;
    *)
      if [ "$cur" != "$last" ]; then
        if [ "$mode" = "master" ]; then
          set_master_vol_exact "$cur"
        else
          set_app_vol_group "$target_ids" "$cur"
        fi
      fi
      ;;
  esac

  clear_dragging
  notify_listener
  exec 9>&- 2>/dev/null || true
}

cmd="${1:-}"
case "$cmd" in
  _vol-worker)
    run_vol_worker "${2:-master}" "${3:-master}" "${4:-}"
    ;;
  toggle-boost)
    if is_boost_enabled; then
      write_atomic "$BOOST_FILE" "false"
      clamp_all_over_100
    else
      write_atomic "$BOOST_FILE" "true"
    fi
    clear_dragging
    notify_listener
    ;;
  set-boost)
    if [ "${2:-false}" = "true" ]; then
      write_atomic "$BOOST_FILE" "true"
    else
      write_atomic "$BOOST_FILE" "false"
      clamp_all_over_100
    fi
    clear_dragging
    notify_listener
    ;;
  master-vol)
    max_v="$(active_max_vol)"
    val="$(clamp_vol "${2:-0}" "$max_v")"
    enqueue_vol "master" "$val" "master"
    ;;
  master-vol-norm)
    max_v="$(active_max_vol)"
    val="$(norm_to_pct "${2:-0}" "$max_v")"
    enqueue_vol "master" "$val" "master"
    ;;
  step-up)
    step="${2:-5}"
    max_v="$(active_max_vol)"
    cur="$(current_master_vol)"
    next=$(( cur + step ))
    [ "$next" -gt "$max_v" ] && next="$max_v"
    set_master_vol_exact "$next"
    clear_dragging
    notify_listener
    ;;
  step-down)
    step="${2:-5}"
    cur="$(current_master_vol)"
    next=$(( cur - step ))
    [ "$next" -lt 0 ] && next=0
    set_master_vol_exact "$next"
    clear_dragging
    notify_listener
    ;;
  master-mute)
    timeout 2 pactl set-sink-mute @DEFAULT_SINK@ toggle >/dev/null 2>&1 || true
    clear_dragging
    notify_listener
    ;;
  mic-mute)
    timeout 2 pactl set-source-mute @DEFAULT_SOURCE@ toggle >/dev/null 2>&1 || true
    notify_listener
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
      notify_listener
    fi
    exec 9>&- 2>/dev/null || true
    ;;
  app-vol|set-app-vol)
    ids="${2:-}"
    if [ -n "$ids" ]; then
      max_v="$(active_max_vol)"
      val="$(clamp_vol "${3:-0}" "$max_v")"
      enqueue_vol "app-${ids}" "$val" "app" "$ids"
    fi
    ;;
  app-vol-norm)
    ids="${2:-}"
    if [ -n "$ids" ]; then
      max_v="$(active_max_vol)"
      val="$(norm_to_pct "${3:-0}" "$max_v")"
      enqueue_vol "app-${ids}" "$val" "app" "$ids"
    fi
    ;;
  app-mute)
    ids="${2:-}"
    if [ -n "$ids" ]; then
      toggle_app_mute_group "$ids"
      clear_dragging
      notify_listener
    fi
    ;;
  set-sink)
    target="${2:-}"
    if [ -n "$target" ]; then
      timeout 2 pactl set-default-sink "$target" >/dev/null 2>&1 || true
      for sid in $(timeout 2 pactl -f json list sink-inputs 2>/dev/null | jq -r '.[].index' 2>/dev/null || true); do
        timeout 2 pactl move-sink-input "$sid" "$target" >/dev/null 2>&1 || true
      done
      notify_listener
    fi
    ;;
esac
