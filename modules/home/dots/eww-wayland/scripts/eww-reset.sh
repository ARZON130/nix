#!/usr/bin/env bash
# Emergency clean reset for Wayland Eww daemon (.eww-wrapped), listeners, and locks.
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EWW_CFG="${ARZON_EWW_WL_CFG:-$HOME/.config/eww-wayland}"
[ -d "$EWW_CFG" ] || EWW_CFG="$(cd "$SCRIPT_DIR/.." && pwd)"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
GUARD_LOCK="/tmp/arzon-wl-eww-reset.guard"

if command -v flock >/dev/null 2>&1; then
  exec 9>"$GUARD_LOCK"
  flock -n 9 || exit 0
fi

spawn_detached() {
  if command -v setsid >/dev/null 2>&1; then
    setsid -f "$@" </dev/null >/dev/null 2>&1 7>&- 8>&- 9>&-
  else
    nohup "$@" </dev/null >/dev/null 2>&1 7>&- 8>&- 9>&- &
  fi
}

pkill -TERM -f "[a]udio-listen\.sh" 2>/dev/null || true
pkill -TERM -f "[m]edia-listen\.sh" 2>/dev/null || true
pkill -TERM -f "[p]actl subscribe" 2>/dev/null || true

timeout 2 eww -c "$EWW_CFG" kill >/dev/null 2>&1 9>&- || true
pkill -TERM -x ".eww-wrapped" 2>/dev/null || true

for _ in $(seq 1 20); do
  pgrep -x ".eww-wrapped" >/dev/null 2>&1 || break
  sleep 0.1
done

if pgrep -x ".eww-wrapped" >/dev/null 2>&1; then
  pkill -9 -x ".eww-wrapped" 2>/dev/null || true
  sleep 0.1
fi

rm -f /tmp/arzon-wl-*.lock /tmp/arzon-wl-*.pending /tmp/arzon-open-win /tmp/arzon-wl-popup.ts

if [ ! -s "$STATE_DIR/settings.json" ] || [ ! -s "$STATE_DIR/theme.scss" ]; then
  "$EWW_CFG/scripts/settings-ctl.sh" init >/dev/null 2>&1 9>&- || true
fi

spawn_detached eww -c "$EWW_CFG" daemon

ok=false
for _ in $(seq 1 30); do
  if timeout 2 eww -c "$EWW_CFG" ping >/dev/null 2>&1 9>&-; then
    ok=true
    break
  fi
  sleep 0.1
done

exec 9>&- 2>/dev/null || true
rm -f "$GUARD_LOCK" 2>/dev/null || true

if [ "$ok" = true ]; then
  notify-send -u low -a "Arzon Eww" "Eww Wayland Restarted" "Clean daemon reset complete" 2>/dev/null || true
else
  notify-send -u critical -a "Arzon Eww" "Eww Wayland Restart Failed" "Daemon did not respond to ping" 2>/dev/null || true
  exit 1
fi
