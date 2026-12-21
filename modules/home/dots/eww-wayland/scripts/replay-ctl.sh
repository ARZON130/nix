#!/usr/bin/env bash
# AMD VA-API Screen Recorder manager (gpu-screen-recorder on DP-2 @ 60fps + PipeWire default audio).
# Saves continuous MP4 recordings to ~/Videos/Recordings/rec_YYYY-MM-DD_HH-MM-SS.mp4.
# Commands: start | stop | toggle | rec-start | rec-stop | rec-toggle | status | elapsed | waybar | waybar-click
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EWW_CFG="${ARZON_EWW_WL_CFG:-$HOME/.config/eww-wayland}"
[ -d "$EWW_CFG" ] || EWW_CFG="$(cd "$SCRIPT_DIR/.." && pwd)"

REC_DIR="$HOME/Videos/Recordings"
PID_FILE="/tmp/arzon-replay-gsr.pid"
START_FILE="/tmp/arzon-replay-gsr.start"
REC_OUT_FILE="/tmp/arzon-replay-gsr.out"
LOG_FILE="/tmp/arzon-replay-gsr.log"
CONTROL_CACHE_FILE="/tmp/arzon-wl-cache-control.json"
REC_FPS=60
REC_OUT="DP-2"

notify() {
  local urg="${1:-low}" title="$2" body="$3"
  command -v notify-send >/dev/null 2>&1 && \
    setsid -f notify-send -u "$urg" -a "Recording" "$title" "$body" </dev/null >/dev/null 2>&1 || true
}

get_pid() {
  local pid=""
  if [ -r "$PID_FILE" ]; then
    IFS= read -r pid < "$PID_FILE" || pid=""
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
      printf '%s' "$pid"
      return 0
    fi
    rm -f "$PID_FILE"
  fi
  pid="$(pgrep -fo '(^|/)gpu-screen-recorder([[:space:]]|$)' 2>/dev/null || true)"
  if [ -n "$pid" ]; then
    printf '%s\n' "$pid" > "$PID_FILE"
    printf '%s' "$pid"
    return 0
  fi
  rm -f "$START_FILE" "$REC_OUT_FILE"
  return 1
}

elapsed_mmss() {
  local start_ts="" now_ts diff mins secs
  if [ -r "$START_FILE" ]; then
    IFS= read -r start_ts < "$START_FILE" || start_ts=""
  fi
  case "$start_ts" in ''|*[!0-9]*) return 1 ;; esac
  now_ts="$(printf '%(%s)T' -1)"
  diff=$(( now_ts - start_ts ))
  [ "$diff" -lt 0 ] && diff=0
  mins=$(( diff / 60 ))
  secs=$(( diff % 60 ))
  printf '%02d:%02d' "$mins" "$secs"
}

refresh_ui() {
  rm -f "$CONTROL_CACHE_FILE"
  if command -v eww >/dev/null 2>&1; then
    setsid -f bash -c '
      out="$("'"$EWW_CFG"'/scripts/control-info.sh" 2>/dev/null || true)"
      [ -n "$out" ] && timeout 2 eww -c "'"$EWW_CFG"'" update "control_data=${out}" >/dev/null 2>&1 || true
    ' </dev/null >/dev/null 2>&1 || true
  fi
}

stop_record() {
  local pid="" out_file=""
  if pid="$(get_pid)"; then
    [ -r "$REC_OUT_FILE" ] && IFS= read -r out_file < "$REC_OUT_FILE" || out_file=""
    kill -INT "$pid" 2>/dev/null || true
    for _ in $(seq 1 30); do
      kill -0 "$pid" 2>/dev/null || break
      sleep 0.1
    done
    kill -0 "$pid" 2>/dev/null && kill -TERM "$pid" 2>/dev/null || true
    for _ in $(seq 1 10); do
      kill -0 "$pid" 2>/dev/null || break
      sleep 0.1
    done
    rm -f "$PID_FILE" "$START_FILE" "$REC_OUT_FILE"
    if [ -n "$out_file" ] && [ -s "$out_file" ]; then
      notify normal "Recording saved" "Saved $(basename "$out_file") in ~/Videos/Recordings"
    else
      notify low "Recording stopped" "Screen recording stopped"
    fi
  fi
  refresh_ui
}

start_record() {
  if get_pid >/dev/null; then
    notify low "Recording" "Already recording (${REC_OUT} @ ${REC_FPS}fps)"
    refresh_ui
    return 0
  fi
  if ! command -v gpu-screen-recorder >/dev/null 2>&1; then
    notify normal "Recording error" "gpu-screen-recorder is not installed — run nh os switch."
    refresh_ui
    return 1
  fi
  mkdir -p "$REC_DIR"
  local out_file="${REC_DIR}/rec_$(date +%Y-%m-%d_%H-%M-%S).mp4"
  bash -c 'trap - INT TERM; exec gpu-screen-recorder "$@"' _ \
    -w "$REC_OUT" \
    -f "$REC_FPS" \
    -a default_output \
    -c mp4 \
    -o "$out_file" </dev/null >"$LOG_FILE" 2>&1 &
  local pid=$!
  printf '%s\n' "$pid" > "$PID_FILE"
  printf '%(%s)T\n' -1 > "$START_FILE"
  printf '%s\n' "$out_file" > "$REC_OUT_FILE"
  sleep 0.4
  if kill -0 "$pid" 2>/dev/null; then
    notify low "Recording started" "${REC_OUT} @ ${REC_FPS}fps · saving to ~/Videos/Recordings"
  else
    rm -f "$PID_FILE" "$START_FILE" "$REC_OUT_FILE"
    notify normal "Recording error" "Failed to start gpu-screen-recorder (see /tmp/arzon-replay-gsr.log)"
    refresh_ui
    return 1
  fi
  refresh_ui
}

case "${1:-status}" in
  start|rec-start)
    start_record
    ;;
  stop|rec-stop)
    stop_record
    ;;
  toggle|rec-toggle|waybar-click)
    if get_pid >/dev/null; then
      stop_record
    else
      start_record
    fi
    ;;
  elapsed)
    if get_pid >/dev/null; then
      elapsed_mmss || printf '00:00'
      printf '\n'
    else
      printf '00:00\n'
    fi
    ;;
  status)
    if get_pid >/dev/null; then
      printf 'on\n'
    else
      printf 'off\n'
    fi
    ;;
  waybar)
    if get_pid >/dev/null; then
      printf '{"text":"<span font=\x27JetBrainsMono Nerd Font Propo 11\x27 foreground=\x27#e2342a\x27>●</span> REC","class":"active recording"}\n'
    else
      printf '{"text":"","class":"inactive"}\n'
    fi
    ;;
esac
