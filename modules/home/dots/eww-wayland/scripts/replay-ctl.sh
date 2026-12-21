#!/usr/bin/env bash
# AMD VA-API Screen Recorder & Replay Buffer manager (gpu-screen-recorder on DP-2 @ 60fps + PipeWire audio).
# Modes (mutually exclusive):
#   - Continuous recording -> ~/Videos/Recordings/rec_YYYY-MM-DD_HH-MM-SS.mp4
#   - 45s Replay Buffer    -> ~/Videos/Replays/
# Commands: start | stop | toggle | save | rec-start | rec-stop | rec-toggle | mode | status | waybar | waybar-click
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EWW_CFG="${ARZON_EWW_WL_CFG:-$HOME/.config/eww-wayland}"
[ -d "$EWW_CFG" ] || EWW_CFG="$(cd "$SCRIPT_DIR/.." && pwd)"

REPLAY_DIR="$HOME/Videos/Replays"
REC_DIR="$HOME/Videos/Recordings"
PID_FILE="/tmp/arzon-replay-gsr.pid"
MODE_FILE="/tmp/arzon-replay-gsr.mode"
REC_OUT_FILE="/tmp/arzon-replay-gsr.out"
LOG_FILE="/tmp/arzon-replay-gsr.log"
CONTROL_CACHE_FILE="/tmp/arzon-wl-cache-control.json"
REPLAY_SECS=45
REPLAY_FPS=60
REPLAY_OUT="DP-2"

notify() {
  local urg="${1:-low}" title="$2" body="$3"
  command -v notify-send >/dev/null 2>&1 && \
    setsid -f notify-send -u "$urg" -a "Gravação" "$title" "$body" </dev/null >/dev/null 2>&1 || true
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
  rm -f "$MODE_FILE" "$REC_OUT_FILE"
  return 1
}

get_mode() {
  if ! get_pid >/dev/null; then
    printf 'off'
    return 0
  fi
  local m=""
  [ -r "$MODE_FILE" ] && IFS= read -r m < "$MODE_FILE" || m=""
  case "$m" in
    record|replay) printf '%s' "$m" ;;
    *)             printf 'replay' ;;
  esac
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

stop_active() {
  local silent="${1:-false}" pid="" mode="" out_file=""
  if pid="$(get_pid)"; then
    mode="$(get_mode)"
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
    rm -f "$PID_FILE" "$MODE_FILE" "$REC_OUT_FILE"
    if [ "$silent" != "true" ]; then
      if [ "$mode" = "record" ]; then
        if [ -n "$out_file" ] && [ -s "$out_file" ]; then
          notify normal "Gravação salva" "Salva em ${out_file/#$HOME/\~}"
        else
          notify low "Gravação encerrada" "Gravação de tela parada"
        fi
      else
        notify low "Replay 45s desligado" "Buffer em segundo plano parado"
      fi
    fi
  fi
  [ "$silent" != "true" ] && refresh_ui
}

start_replay() {
  local cur_mode
  cur_mode="$(get_mode)"
  if [ "$cur_mode" = "replay" ]; then
    notify low "Replay 45s" "Já está ativo (${REPLAY_SECS}s · ${REPLAY_OUT})"
    refresh_ui
    return 0
  fi
  if [ "$cur_mode" = "record" ]; then
    stop_active false
  fi
  if ! command -v gpu-screen-recorder >/dev/null 2>&1; then
    notify normal "Gravação" "gpu-screen-recorder não encontrado — rode nh os switch."
    refresh_ui
    return 1
  fi
  mkdir -p "$REPLAY_DIR"
  bash -c 'trap - INT TERM; exec gpu-screen-recorder "$@"' _ \
    -w "$REPLAY_OUT" \
    -f "$REPLAY_FPS" \
    -a default_output \
    -c mp4 \
    -r "$REPLAY_SECS" \
    -o "$REPLAY_DIR" </dev/null >"$LOG_FILE" 2>&1 &
  local pid=$!
  printf '%s\n' "$pid" > "$PID_FILE"
  printf 'replay\n' > "$MODE_FILE"
  rm -f "$REC_OUT_FILE"
  sleep 0.4
  if kill -0 "$pid" 2>/dev/null; then
    notify low "Replay 45s ativo" "Gravando últimos ${REPLAY_SECS}s (${REPLAY_OUT} @ ${REPLAY_FPS}fps)"
  else
    rm -f "$PID_FILE" "$MODE_FILE"
    notify normal "Erro no Replay" "Falha ao iniciar gpu-screen-recorder (veja /tmp/arzon-replay-gsr.log)"
    refresh_ui
    return 1
  fi
  refresh_ui
}

start_record() {
  local cur_mode
  cur_mode="$(get_mode)"
  if [ "$cur_mode" = "record" ]; then
    notify low "Gravação" "Já está gravando (${REPLAY_OUT} @ ${REPLAY_FPS}fps)"
    refresh_ui
    return 0
  fi
  if [ "$cur_mode" = "replay" ]; then
    stop_active true
  fi
  if ! command -v gpu-screen-recorder >/dev/null 2>&1; then
    notify normal "Gravação" "gpu-screen-recorder não encontrado — rode nh os switch."
    refresh_ui
    return 1
  fi
  mkdir -p "$REC_DIR"
  local out_file="${REC_DIR}/rec_$(date +%Y-%m-%d_%H-%M-%S).mp4"
  bash -c 'trap - INT TERM; exec gpu-screen-recorder "$@"' _ \
    -w "$REPLAY_OUT" \
    -f "$REPLAY_FPS" \
    -a default_output \
    -c mp4 \
    -o "$out_file" </dev/null >"$LOG_FILE" 2>&1 &
  local pid=$!
  printf '%s\n' "$pid" > "$PID_FILE"
  printf 'record\n' > "$MODE_FILE"
  printf '%s\n' "$out_file" > "$REC_OUT_FILE"
  sleep 0.4
  if kill -0 "$pid" 2>/dev/null; then
    notify low "Gravando tela" "${REPLAY_OUT} @ ${REPLAY_FPS}fps · salvando em ~/Videos/Recordings"
  else
    rm -f "$PID_FILE" "$MODE_FILE" "$REC_OUT_FILE"
    notify normal "Erro na Gravação" "Falha ao iniciar gpu-screen-recorder (veja /tmp/arzon-replay-gsr.log)"
    refresh_ui
    return 1
  fi
  refresh_ui
}

save_replay() {
  local pid="" mode=""
  mode="$(get_mode)"
  if [ "$mode" = "replay" ] && pid="$(get_pid)"; then
    mkdir -p "$REPLAY_DIR"
    kill -USR1 "$pid" 2>/dev/null || true
    notify normal "Replay salvo" "Últimos ${REPLAY_SECS}s salvos em ~/Videos/Replays"
  elif [ "$mode" = "record" ]; then
    notify low "Gravação ativa" "Gravação contínua em andamento — clique em Parar para salvar."
  else
    notify low "Replay 45s" "Desligado — use Super + Alt + Shift + R ou o Control Center."
  fi
}

case "${1:-status}" in
  start)  start_replay ;;
  stop)   stop_active false ;;
  toggle)
    if [ "$(get_mode)" = "replay" ]; then
      stop_active false
    else
      start_replay
    fi
    ;;
  save)   save_replay ;;
  rec-start) start_record ;;
  rec-stop)
    if [ "$(get_mode)" = "record" ]; then
      stop_active false
    fi
    ;;
  rec-toggle)
    if [ "$(get_mode)" = "record" ]; then
      stop_active false
    else
      start_record
    fi
    ;;
  waybar-click)
    case "$(get_mode)" in
      record) stop_active false ;;
      replay) save_replay ;;
    esac
    ;;
  mode)
    printf '%s\n' "$(get_mode)"
    ;;
  status)
    if get_pid >/dev/null; then
      printf 'on\n'
    else
      printf 'off\n'
    fi
    ;;
  waybar)
    case "$(get_mode)" in
      record)
        printf '{"text":"<span font=\x27JetBrainsMono Nerd Font Propo 11\x27 foreground=\x27#e2342a\x27>󰑊</span> REC","class":"active recording"}\n'
        ;;
      replay)
        printf '{"text":"<span font=\x27JetBrainsMono Nerd Font Propo 11\x27 foreground=\x27#e2342a\x27>󰑋</span> 45s","class":"active replay"}\n'
        ;;
      *)
        printf '{"text":"","class":"inactive"}\n'
        ;;
    esac
    ;;
esac
