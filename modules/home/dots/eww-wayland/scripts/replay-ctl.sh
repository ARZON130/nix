#!/usr/bin/env bash
# AMD VA-API Replay Buffer manager using gpu-screen-recorder (45s @ 60fps on DP-2 + default PipeWire audio).
# Commands: start | stop | toggle | save | status | waybar
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EWW_CFG="${ARZON_EWW_WL_CFG:-$HOME/.config/eww-wayland}"
[ -d "$EWW_CFG" ] || EWW_CFG="$(cd "$SCRIPT_DIR/.." && pwd)"

REPLAY_DIR="$HOME/Videos/Replays"
PID_FILE="/tmp/arzon-replay-gsr.pid"
LOG_FILE="/tmp/arzon-replay-gsr.log"
CONTROL_CACHE_FILE="/tmp/arzon-wl-cache-control.json"
REPLAY_SECS=45
REPLAY_FPS=60
REPLAY_OUT="DP-2"

notify() {
  local urg="${1:-low}" title="$2" body="$3"
  command -v notify-send >/dev/null 2>&1 && \
    setsid -f notify-send -u "$urg" -a "Replay Buffer" "$title" "$body" </dev/null >/dev/null 2>&1 || true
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
  return 1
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

start_replay() {
  if get_pid >/dev/null; then
    notify low "Replay Buffer" "Already running (${REPLAY_SECS}s · ${REPLAY_OUT})"
    refresh_ui
    return 0
  fi
  if ! command -v gpu-screen-recorder >/dev/null 2>&1; then
    notify normal "Replay Buffer" "gpu-screen-recorder not installed yet — run nh os switch first."
    refresh_ui
    return 1
  fi
  mkdir -p "$REPLAY_DIR"
  nohup gpu-screen-recorder \
    -w "$REPLAY_OUT" \
    -f "$REPLAY_FPS" \
    -a default_output \
    -c mp4 \
    -r "$REPLAY_SECS" \
    -o "$REPLAY_DIR" </dev/null >"$LOG_FILE" 2>&1 &
  local pid=$!
  printf '%s\n' "$pid" > "$PID_FILE"
  sleep 0.35
  if kill -0 "$pid" 2>/dev/null; then
    notify low "Replay Buffer ON" "Recording last ${REPLAY_SECS}s (${REPLAY_OUT} @ ${REPLAY_FPS}fps)"
  else
    rm -f "$PID_FILE"
    notify normal "Replay Buffer Error" "Failed to start gpu-screen-recorder (see /tmp/arzon-replay-gsr.log)"
    refresh_ui
    return 1
  fi
  refresh_ui
}

stop_replay() {
  local pid=""
  if pid="$(get_pid)"; then
    kill -INT "$pid" 2>/dev/null || true
    for _ in $(seq 1 15); do
      kill -0 "$pid" 2>/dev/null || break
      sleep 0.1
    done
    kill -0 "$pid" 2>/dev/null && kill -TERM "$pid" 2>/dev/null || true
    rm -f "$PID_FILE"
    notify low "Replay Buffer OFF" "Stopped background recording"
  fi
  refresh_ui
}

save_replay() {
  local pid=""
  if pid="$(get_pid)"; then
    mkdir -p "$REPLAY_DIR"
    kill -USR1 "$pid" 2>/dev/null || true
    notify normal "Replay Saved" "Saved last ${REPLAY_SECS}s to ~/Videos/Replays"
  else
    notify low "Replay Buffer" "Buffer is off — press Super + Alt + Shift + R to start."
  fi
}

case "${1:-status}" in
  start)  start_replay ;;
  stop)   stop_replay ;;
  toggle)
    if get_pid >/dev/null; then
      stop_replay
    else
      start_replay
    fi
    ;;
  save)   save_replay ;;
  status)
    if get_pid >/dev/null; then
      printf 'on\n'
    else
      printf 'off\n'
    fi
    ;;
  waybar)
    if get_pid >/dev/null; then
      printf '{"text":"<span font=\x27JetBrainsMono Nerd Font 10\x27 foreground=\x27#e2342a\x27>󰑊</span> REC","class":"active"}\n'
    else
      printf '{"text":"","class":"inactive"}\n'
    fi
    ;;
esac
