#!/usr/bin/env bash
# Wayland/Hyprland screenshot engine (grim + slurp + wl-copy + hyprctl + dunst).
# Modes: smart (default), window, screen, delay, share-last
set -u
export LC_NUMERIC=C
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

# === Configuration & Concurrency Lock ===
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EWW_CFG="${ARZON_EWW_WL_CFG:-$HOME/.config/eww-wayland}"
[ -d "$EWW_CFG" ] || EWW_CFG="$(cd "$SCRIPT_DIR/.." && pwd)"
X11_SCRIPTS="$HOME/.config/eww/scripts"

MODE="${1:-smart}"
FROM_POPUP="${2:-}"
SHOT_DIR="$HOME/Pictures/Screenshots"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
BAR_COLORS_ENV="$STATE_DIR/bar-colors.env"
LOCK_FILE="/tmp/arzon-wl-screenshot.lock"
OPEN_WIN_FILE="/tmp/arzon-open-win"
LAST_SHOT_FILE="/tmp/arzon-last-screenshot"
COUNTDOWN_NOTIFY_ID=9421

if command -v flock >/dev/null 2>&1; then
  exec 9>"$LOCK_FILE"
  flock -n 9 || exit 0
fi

notify() {
  local urgency="${1:-normal}" title="$2" body="$3" icon="${4:-}"
  if [ -n "$icon" ]; then
    notify-send -u "$urgency" -a "Screenshot" -i "$icon" "$title" "$body" 2>/dev/null || true
  else
    notify-send -u "$urgency" -a "Screenshot" "$title" "$body" 2>/dev/null || true
  fi
}

# === Share Last Screenshot via KDE Connect ===
if [ "$MODE" = "share-last" ]; then
  "$EWW_CFG/scripts/popup-toggle.sh" close >/dev/null 2>&1 || true
  last_file=""
  if [ -r "$LAST_SHOT_FILE" ]; then
    IFS= read -r last_file < "$LAST_SHOT_FILE"
    [ -f "$last_file" ] || last_file=""
  fi
  if [ -z "$last_file" ] && [ -d "$SHOT_DIR" ]; then
    last_file="$(find "$SHOT_DIR" -maxdepth 1 -type f -name '*.png' -printf '%T@ %p\n' 2>/dev/null | sort -rn | head -n 1 | cut -d' ' -f2- || true)"
  fi
  if [ -z "$last_file" ] || [ ! -f "$last_file" ]; then
    notify low "Screenshot" "No recent screenshot found in ~/Pictures/Screenshots."
    exit 0
  fi
  if command -v setsid >/dev/null 2>&1; then
    setsid -f "$X11_SCRIPTS/kdeconnect-share.sh" "$last_file" </dev/null >/dev/null 2>&1 8>&- 9>&-
  else
    nohup "$X11_SCRIPTS/kdeconnect-share.sh" "$last_file" </dev/null >/dev/null 2>&1 8>&- 9>&- &
  fi
  exit 0
fi

if ! command -v grim >/dev/null 2>&1; then
  notify critical "Screenshot" "grim is not installed."
  exit 1
fi

# Close any open Eww popup before capturing
open_win=""
[ -r "$OPEN_WIN_FILE" ] && IFS= read -r open_win < "$OPEN_WIN_FILE"
if [ "$FROM_POPUP" = "--from-popup" ] || [ -n "$open_win" ]; then
  "$EWW_CFG/scripts/popup-toggle.sh" close >/dev/null 2>&1 || true
  sleep 0.20
fi

mkdir -p "$SHOT_DIR"
FILE="${SHOT_DIR}/$(date +%Y-%m-%d_%H-%M-%S).png"

# Accent border color for slurp (#RRGGBBAA)
accent_hex="#ded6cc"
if [ -r "$BAR_COLORS_ENV" ]; then
  # shellcheck disable=SC1090
  source "$BAR_COLORS_ENV" 2>/dev/null || true
  [ -n "${ARZON_ACCENT:-}" ] && accent_hex="$ARZON_ACCENT"
fi
slurp_border="${accent_hex}ff"

focused_output() {
  timeout 1 hyprctl -j monitors 2>/dev/null | jq -r '(map(select(.focused == true))[0] // .[0]).name // "DP-2"' 2>/dev/null || echo "DP-2"
}

# === Capture Modes ===
captured=false
case "$MODE" in
  smart)
    if ! command -v slurp >/dev/null 2>&1; then
      notify critical "Screenshot" "slurp is not installed."
      exit 1
    fi
    geom="$(slurp -b 0a0a0b44 -c "$slurp_border" -w 2 2>/dev/null || true)"
    if [ -z "$geom" ]; then
      exit 0
    fi
    if grim -g "$geom" "$FILE" 2>/dev/null; then
      captured=true
    else
      rm -f "$FILE"
      exit 1
    fi
    ;;
  window)
    win_geom="$(timeout 1 hyprctl -j activewindow 2>/dev/null | jq -r 'select(.at != null and .size != null and (.size[0] > 0)) | "\(.at[0]),\(.at[1]) \(.size[0])x\(.size[1])"' 2>/dev/null || true)"
    if [ -n "$win_geom" ] && grim -g "$win_geom" "$FILE" 2>/dev/null; then
      captured=true
    else
      rm -f "$FILE"
      notify normal "Screenshot" "No focused window to capture."
      exit 1
    fi
    ;;
  screen)
    out="$(focused_output)"
    if grim -o "$out" "$FILE" 2>/dev/null; then
      captured=true
    else
      rm -f "$FILE"
      exit 1
    fi
    ;;
  delay)
    out="$(focused_output)"
    for sec in 3 2 1; do
      notify-send -r "$COUNTDOWN_NOTIFY_ID" -u low -t 900 -a "Screenshot" "Screenshot" "Capturing ${out} in ${sec}s..." 2>/dev/null || true
      sleep 1
    done
    sleep 0.12
    if grim -o "$out" "$FILE" 2>/dev/null; then
      captured=true
    else
      rm -f "$FILE"
      exit 1
    fi
    ;;
  *)
    notify low "Screenshot" "Unknown capture mode: ${MODE}"
    exit 1
    ;;
esac

# === Clipboard Copy & Thumbnail Notification ===
if [ "$captured" = true ] && [ -s "$FILE" ]; then
  printf '%s\n' "$FILE" > "$LAST_SHOT_FILE"
  if command -v wl-copy >/dev/null 2>&1; then
    wl-copy -t image/png < "$FILE" 8>&- 9>&- 2>/dev/null || true
  fi
  notify normal "Screenshot saved" "Copied to clipboard" "$FILE"
else
  rm -f "$FILE"
  exit 1
fi
