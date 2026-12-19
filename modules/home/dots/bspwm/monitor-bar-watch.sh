#!/usr/bin/env bash
# Singleton bspwm monitor watcher: relaunches Polybar (including huion on HDMI-1)
# automatically whenever a monitor is added or its geometry changes after login.
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

LOCK_FILE="/tmp/arzon-monitor-watch.lock"
PID_FILE="/tmp/arzon-monitor-watch.pid"
EWW_CFG="$HOME/.config/eww"

command -v bspc >/dev/null 2>&1 || exit 0

if command -v flock >/dev/null 2>&1; then
  exec 9>"$LOCK_FILE"
  flock -n 9 || exit 0
fi

BSPC_PID=""

cleanup() {
  trap - EXIT TERM INT HUP PIPE
  if [ -n "${BSPC_PID:-}" ]; then
    kill -TERM "$BSPC_PID" 2>/dev/null || true
    kill -9 "$BSPC_PID" 2>/dev/null || true
  fi
  pkill -TERM -P "$$" 2>/dev/null || true
  if [ -r "$PID_FILE" ] && [ "$(cat "$PID_FILE" 2>/dev/null || true)" = "$$" ]; then
    rm -f "$PID_FILE" 2>/dev/null || true
  fi
  exec 3<&- 2>/dev/null || true
  exec 9>&- 2>/dev/null || true
}

trap 'cleanup' EXIT
trap 'cleanup; exit 0' TERM INT HUP PIPE

printf '%s\n' "$$" > "$PID_FILE"

relaunch_bars() {
  sleep 0.3
  if timeout 2 xrandr --query 2>/dev/null | grep -Eq '^HDMI-1 connected.*[0-9]+x[0-9]+\+[0-9]+\+[0-9]+'; then
    if ! timeout 2 bspc query -D -m HDMI-1 2>/dev/null | grep -q .; then
      timeout 2 bspc monitor HDMI-1 -d 2 >/dev/null 2>&1 || true
    fi
  fi
  if command -v setsid >/dev/null 2>&1; then
    setsid -f "$EWW_CFG/scripts/settings-ctl.sh" launch-bar </dev/null >/dev/null 2>&1 3<&- 7>&- 8>&- 9>&-
  else
    nohup "$EWW_CFG/scripts/settings-ctl.sh" launch-bar </dev/null >/dev/null 2>&1 3<&- 7>&- 8>&- 9>&- &
  fi
}

while true; do
  if [ -z "${BSPC_PID:-}" ] || ! kill -0 "$BSPC_PID" 2>/dev/null; then
    exec 3<&- 2>/dev/null || true
    exec 3< <(exec bspc subscribe monitor_add monitor_geometry 2>/dev/null 9>&-)
    BSPC_PID=$!
  fi

  if IFS= read -r -t 5 -u 3 line; then
    case "$line" in
      monitor_add*|monitor_geometry*)
        # Debounce rapid XRandR/bspwm geometry bursts (~1s) before relaunching Polybar
        while IFS= read -r -t 1 -u 3 _; do :; done
        relaunch_bars
        ;;
    esac
  else
    rc=$?
    if [ "$rc" -le 128 ]; then
      # bspwm exited or restarted
      pgrep -x bspwm >/dev/null 2>&1 || exit 0
      BSPC_PID=""
      sleep 1
    fi
  fi
done
