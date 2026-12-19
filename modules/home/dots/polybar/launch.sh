#!/usr/bin/env bash
# Polybar launcher wrapper for the primary Arzon config (DP-2 + HDMI-1 Huion).
set -u
export LC_TIME=en_US.UTF-8

# Terminate running Polybar instances cleanly (GEMINI.md NixOS rule)
polybar-msg cmd quit >/dev/null 2>&1 || true
pkill -f "/bin/polybar " 2>/dev/null || true

for _ in $(seq 1 25); do
  pgrep -f "/bin/polybar " >/dev/null 2>&1 || break
  sleep 0.1
done

exec "$HOME/.config/eww/scripts/settings-ctl.sh" launch-bar
