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
REC_STATE_FILE="$STATE_DIR/rec-state"
LOCK_FILE="/tmp/arzon-replay-gsr.lock"
LOG_FILE="/tmp/arzon-replay-gsr.log"
REC_FPS=60
REC_AUDIO_SYS=true
REC_AUDIO_MIC=false
REC_OUT="DP-2"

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

load_rec_config() {
  if [ -s "$QS_PREFS" ] && command -v jq >/dev/null 2>&1; then
    local p_fps p_dir p_sys p_mic
    IFS=$'\x1f' read -r p_fps p_dir p_sys p_mic < <(
      jq -r '[
        (.recFps // 60 | tostring),
        (.recDir // ""),
        (if has("recAudioSystem") then (.recAudioSystem | tostring) else "true" end),
        (if has("recAudioMic") then (.recAudioMic | tostring) else "false" end)
      ] | join("\u001f")' "$QS_PREFS" 2>/dev/null || true
    )
    if [ "$p_fps" = "30" ] || [ "$p_fps" = "60" ]; then
      REC_FPS="$p_fps"
    fi
    [ -n "${p_dir:-}" ] && REC_DIR="$p_dir"
    [ -n "${p_sys:-}" ] && REC_AUDIO_SYS="$p_sys"
    [ -n "${p_mic:-}" ] && REC_AUDIO_MIC="$p_mic"
  fi

  if command -v hyprctl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
    local mon
    mon="$(timeout 1.2 hyprctl monitors -j 2>/dev/null | jq -r '(map(select(.focused == true))[0] // .[0]).name // empty' 2>/dev/null || true)"
    [ -n "$mon" ] && REC_OUT="$mon"
  fi
}

acquire_lock() {
  if command -v flock >/dev/null 2>&1; then
    exec 9>"$LOCK_FILE"
    flock -n 9 || exit 0
  fi
}

notify() {
  local urg="${1:-low}" title="$2" body="$3"
  command -v notify-send >/dev/null 2>&1 && \
    setsid -f notify-send -u "$urg" -a "Recording" "$title" "$body" </dev/null >/dev/null 2>&1 9>&- || true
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
    write_atomic "$PID_FILE" "$pid"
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
    write_atomic "$REC_STATE_FILE" "off|0"
    if [ -n "$out_file" ] && [ -s "$out_file" ]; then
      local out_dir
      out_dir="$(dirname "$out_file")"
      notify normal "Recording saved" "Saved $(basename "$out_file") in ${out_dir/#$HOME/\~}"
    else
      notify low "Recording stopped" "Screen recording stopped"
    fi
  else
    write_atomic "$REC_STATE_FILE" "off|0"
  fi
}

start_record() {
  load_rec_config
  if get_pid >/dev/null; then
    notify low "Recording" "Already recording (${REC_OUT} @ ${REC_FPS}fps)"
    return 0
  fi
  if ! command -v gpu-screen-recorder >/dev/null 2>&1; then
    notify normal "Recording error" "gpu-screen-recorder is not installed — run nh os switch."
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
    setsid -f gpu-screen-recorder "${args[@]}" </dev/null >"$LOG_FILE" 2>&1 9>&-
  else
    nohup gpu-screen-recorder "${args[@]}" </dev/null >"$LOG_FILE" 2>&1 9>&- &
  fi

  sleep 0.4
  local pid="" start_ts=""
  pid="$(pgrep -fo '(^|/)gpu-screen-recorder([[:space:]]|$)' 2>/dev/null || true)"
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
    start_ts="$(printf '%(%s)T' -1)"
    write_atomic "$PID_FILE" "$pid"
    write_atomic "$START_FILE" "$start_ts"
    write_atomic "$REC_OUT_FILE" "$out_file"
    write_atomic "$REC_STATE_FILE" "on|${start_ts}"
    notify low "Recording started" "${REC_OUT} @ ${REC_FPS}fps · saving to ${REC_DIR/#$HOME/\~}"
  else
    rm -f "$PID_FILE" "$START_FILE" "$REC_OUT_FILE"
    write_atomic "$REC_STATE_FILE" "off|0"
    notify normal "Recording error" "Failed to start gpu-screen-recorder (see /tmp/arzon-replay-gsr.log)"
    return 1
  fi
}

case "${1:-status}" in
  start|rec-start)
    acquire_lock
    start_record
    ;;
  stop|rec-stop)
    acquire_lock
    stop_record
    ;;
  toggle|rec-toggle)
    acquire_lock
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
