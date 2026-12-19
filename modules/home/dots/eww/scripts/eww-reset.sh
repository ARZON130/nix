#!/usr/bin/env bash
# Emergency clean reset for Eww daemon (.eww-wrapped), helper listeners,
# XInput2 click-outside watchers, and stale /tmp/arzon-*.lock files.
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

EWW_CFG="$HOME/.config/eww"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
GUARD_LOCK="/tmp/arzon-eww-reset.guard"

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

# 1. Terminate click-outside watchers, xinput test-xi2, and audio/media listeners
pkill -TERM -f "[c]lick-outside-watch\.sh" 2>/dev/null || true
pkill -TERM -f "[x]input test-xi2" 2>/dev/null || true
pkill -TERM -f "[a]udio-listen\.sh" 2>/dev/null || true
pkill -TERM -f "[m]edia-listen\.sh" 2>/dev/null || true
pkill -TERM -f "[p]actl subscribe" 2>/dev/null || true

# 2. Terminate .eww-wrapped strictly per GEMINI.md (never pkill -x eww)
timeout 2 eww -c "$EWW_CFG" kill >/dev/null 2>&1 9>&- || true
pkill -TERM -x ".eww-wrapped" 2>/dev/null || true
pkill -TERM -f "[e]ww -c" 2>/dev/null || true

for _ in $(seq 1 20); do
  pgrep -x ".eww-wrapped" >/dev/null 2>&1 || break
  sleep 0.1
done

if pgrep -x ".eww-wrapped" >/dev/null 2>&1; then
  pkill -9 -x ".eww-wrapped" 2>/dev/null || true
  pkill -9 -f "[e]ww -c" 2>/dev/null || true
  sleep 0.1
fi

pkill -9 -f "[c]lick-outside-watch\.sh" 2>/dev/null || true
pkill -9 -f "[x]input test-xi2" 2>/dev/null || true
pkill -9 -f "[a]udio-listen\.sh" 2>/dev/null || true
pkill -9 -f "[m]edia-listen\.sh" 2>/dev/null || true
pkill -9 -f "[p]actl subscribe" 2>/dev/null || true

# 3. Clean stale locks, pidfiles, and pending slider files
rm -f \
  /tmp/arzon-*.lock \
  /tmp/arzon-*.pid \
  /tmp/arzon-*.pending \
  /tmp/arzon-open-win \
  /tmp/arzon-vol-dragging.ts \
  /tmp/arzon-popup.ts

# 4. Ensure runtime theme/settings exist and launch clean Eww daemon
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

# 5. Notify via Dunst
if [ "$ok" = true ]; then
  command -v notify-send >/dev/null 2>&1 && timeout 2 notify-send -u low -a "Arzon Eww" "Eww Restarted" "Clean daemon reset complete (listeners & locks cleared)" 2>/dev/null || true
else
  command -v notify-send >/dev/null 2>&1 && timeout 2 notify-send -u critical -a "Arzon Eww" "Eww Restart Failed" "Daemon did not respond to ping after reset" 2>/dev/null || true
  exit 1
fi
