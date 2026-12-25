#!/usr/bin/env bash
# AMD VA-API Screen Recorder manager (gpu-screen-recorder honoring qs-prefs.json).
# Saves continuous MP4 recordings to ~/Videos/Recordings/rec_YYYY-MM-DD_HH-MM-SS.mp4.
# Commands: start | stop | toggle | rec-start | rec-stop | rec-toggle | status | elapsed
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
QS_PREFS="$STATE_DIR/qs-prefs.json"
REC_DIR="$HOME/Videos/Recordings"
PID_FILE="/tmp/arzon-replay-gsr.pid"
START_FILE="/tmp/arzon-replay-gsr.start"
REC_OUT_FILE="/tmp/arzon-replay-gsr.out"
LOG_FILE="/tmp/arzon-replay-gsr.log"
CONTROL_CACHE_FILE="/tmp/arzon-wl-cache-control.json"
REC_FPS=60
REC_AUDIO_SYS=true
REC_AUDIO_MIC=false
REC_OUT="DP-2"

if [ -s "$QS_PREFS" ] && command -v jq >/dev/null 2>&1; then
  pref_fps="$(jq -r '.recFps // 60' "$QS_PREFS" 2>/dev/null || echo 60)"
  [ "$pref_fps" = "30" ] || [ "$pref_fps" = "60" ] && REC_FPS="$pref_fps"
  pref_dir="$(jq -r '.recDir // ""' "$QS_PREFS" 2>/dev/null || true)"
  [ -n "$pref_dir" ] && REC_DIR="$pref_dir"
  REC_AUDIO_SYS="$(jq -r 'if has("recAudioSystem") then (.recAudioSystem | tostring) else "true" end' "$QS_PREFS" 2>/dev/null || echo true)"
  REC_AUDIO_MIC="$(jq -r 'if has("recAudioMic") then (.recAudioMic | tostring) else "false" end' "$QS_PREFS" 2>/dev/null || echo false)"
fi

if command -v hyprctl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
  mon="$(timeout 1.2 hyprctl monitors -j 2>/dev/null | jq -r '(map(select(.focused == true))[0] // .[0]).name // empty' 2>/dev/null || true)"
  [ -n "$mon" ] && REC_OUT="$mon"
fi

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
      notify normal "Recording saved" "Saved $(basename "$out_file") in ${REC_DIR/#$HOME/\~}"
    else
      notify low "Recording stopped" "Screen recording stopped"
    fi
  fi
  rm -f "$CONTROL_CACHE_FILE"
}

start_record() {
  if get_pid >/dev/null; then
    notify low "Recording" "Already recording (${REC_OUT} @ ${REC_FPS}fps)"
    rm -f "$CONTROL_CACHE_FILE"
    return 0
  fi
  if ! command -v gpu-screen-recorder >/dev/null 2>&1; then
    notify normal "Recording error" "gpu-screen-recorder is not installed — run nh os switch."
    rm -f "$CONTROL_CACHE_FILE"
    return 1
  fi
  mkdir -p "$REC_DIR"
  local out_file="${REC_DIR}/rec_$(date +%Y-%m-%d_%H-%M-%S).mp4"
  local audio_spec=""
  if [ "$REC_AUDIO_SYS" = "true" ] && [ "$REC_AUDIO_MIC" = "true" ]; then
    audio_spec="default_output|default_input"
  elif [ "$REC_AUDIO_SYS" = "true" ]; then
    audio_spec="default_output"
  elif [ "$REC_AUDIO_MIC" = "true" ]; then
    audio_spec="default_input"
  fi

  local -a args=(-w "$REC_OUT" -f "$REC_FPS" -c mp4 -o "$out_file")
  [ -n "$audio_spec" ] && args+=(-a "$audio_spec")

  if command -v setsid >/dev/null 2>&1; then
    setsid -f gpu-screen-recorder "${args[@]}" </dev/null >"$LOG_FILE" 2>&1
  else
    nohup gpu-screen-recorder "${args[@]}" </dev/null >"$LOG_FILE" 2>&1 &
  fi

  sleep 0.4
  local pid=""
  pid="$(pgrep -fo '(^|/)gpu-screen-recorder([[:space:]]|$)' 2>/dev/null || true)"
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
    printf '%s\n' "$pid" > "$PID_FILE"
    printf '%(%s)T\n' -1 > "$START_FILE"
    printf '%s\n' "$out_file" > "$REC_OUT_FILE"
    notify low "Recording started" "${REC_OUT} @ ${REC_FPS}fps · saving to ${REC_DIR/#$HOME/\~}"
  else
    rm -f "$PID_FILE" "$START_FILE" "$REC_OUT_FILE"
    notify normal "Recording error" "Failed to start gpu-screen-recorder (see /tmp/arzon-replay-gsr.log)"
    rm -f "$CONTROL_CACHE_FILE"
    return 1
  fi
  rm -f "$CONTROL_CACHE_FILE"
}

case "${1:-status}" in
  start|rec-start)
    start_record
    ;;
  stop|rec-stop)
    stop_record
    ;;
  toggle|rec-toggle)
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
esac
