#!/usr/bin/env bash
# Rofi clipboard history picker powered by cliphist + wl-copy.
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

if ! command -v cliphist >/dev/null 2>&1; then
  command -v notify-send >/dev/null 2>&1 && \
    notify-send -u low -a "Clipboard" "Clipboard History" "Run nixos-rebuild switch to install cliphist." 2>/dev/null || true
  exit 0
fi

selection="$(cliphist list 2>/dev/null | rofi -dmenu -i -p "󰅌  Clipboard" -theme "$HOME/.config/rofi/launcher.rasi" 2>/dev/null || true)"
[ -z "$selection" ] && exit 0

printf '%s\n' "$selection" | cliphist decode | wl-copy >/dev/null 2>&1 || true
