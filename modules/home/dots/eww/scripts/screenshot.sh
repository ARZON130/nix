#!/usr/bin/env bash
# Fast X11 screenshot engine inspired by Ryoku (maim + slop + xclip + dunst).
# Modes: smart (default), window, screen, delay, share-last
set -u
export LC_NUMERIC=C
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

# === Configuration & Concurrency Lock ===
MODE="${1:-smart}"
FROM_POPUP="${2:-}"
SHOT_DIR="$HOME/Pictures/Screenshots"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
BAR_COLORS_ENV="$STATE_DIR/bar-colors.env"
EWW_CFG="$HOME/.config/eww"
LOCK_FILE="/tmp/arzon-screenshot.lock"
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
    setsid -f "$EWW_CFG/scripts/kdeconnect-share.sh" "$last_file" </dev/null >/dev/null 2>&1 8>&- 9>&-
  else
    nohup "$EWW_CFG/scripts/kdeconnect-share.sh" "$last_file" </dev/null >/dev/null 2>&1 8>&- 9>&- &
  fi
  exit 0
fi

if ! command -v maim >/dev/null 2>&1; then
  notify critical "Screenshot" "maim is not installed. Run nixos-rebuild switch first."
  exit 1
fi

# Close arzon-screenshot (or any open popup) and wait briefly so it never appears in the shot
open_win=""
[ -r "$OPEN_WIN_FILE" ] && IFS= read -r open_win < "$OPEN_WIN_FILE"
if [ "$FROM_POPUP" = "--from-popup" ] || [ -n "$open_win" ]; then
  "$EWW_CFG/scripts/popup-toggle.sh" close >/dev/null 2>&1 || true
  sleep 0.18
fi

mkdir -p "$SHOT_DIR"
FILE="${SHOT_DIR}/$(date +%Y-%m-%d_%H-%M-%S).png"

# Convert active theme accent hex (#RRGGBB) to normalized slop RGBA (r,g,b,0.22)
accent_hex="#7cb7ff"
if [ -r "$BAR_COLORS_ENV" ]; then
  # shellcheck disable=SC1090
  . "$BAR_COLORS_ENV"
  [ -n "${ARZON_ACCENT:-}" ] && accent_hex="$ARZON_ACCENT"
fi
slop_rgba="$(awk -v hex="${accent_hex#\#}" 'BEGIN {
  if (length(hex) != 6) hex = "7cb7ff"
  r = strtonum("0x" substr(hex, 1, 2)) / 255
  g = strtonum("0x" substr(hex, 3, 2)) / 255
  b = strtonum("0x" substr(hex, 5, 2)) / 255
  printf "%.3f,%.3f,%.3f,0.95", r, g, b
}')"

# === Capture Modes ===
captured=false
case "$MODE" in
  smart)
    if ! command -v slop >/dev/null 2>&1; then
      notify critical "Screenshot" "slop is not installed yet. Run nixos-rebuild switch first."
      exit 1
    fi
    # Clean border-only selection (no -l highlight fill, which turns white under Picom EGL + Firefox)
    # Single click selects the clicked window; click-and-drag selects an arbitrary area
    if maim -u -s -b 2 -c "$slop_rgba" "$FILE" 2>/dev/null; then
      captured=true
    else
      rm -f "$FILE"
      exit 0
    fi
    ;;
  window)
    win_id=""
    if command -v xdotool >/dev/null 2>&1; then
      win_id="$(xdotool getactivewindow 2>/dev/null || true)"
    fi
    if [ -z "$win_id" ] && command -v bspc >/dev/null 2>&1; then
      win_id="$(bspc query -N -n focused.window 2>/dev/null || true)"
    fi
    if [ -n "$win_id" ] && maim -u -i "$win_id" "$FILE" 2>/dev/null; then
      captured=true
    else
      rm -f "$FILE"
      notify normal "Screenshot" "No focused window to capture."
      exit 1
    fi
    ;;
  screen)
    if maim -u -g 1920x1080+0+0 "$FILE" 2>/dev/null; then
      captured=true
    else
      rm -f "$FILE"
      exit 1
    fi
    ;;
  delay)
    for sec in 3 2 1; do
      notify-send -r "$COUNTDOWN_NOTIFY_ID" -u low -t 900 -a "Screenshot" "Screenshot" "Capturing fullscreen in ${sec}s..." 2>/dev/null || true
      sleep 1
    done
    sleep 0.12
    if maim -u -g 1920x1080+0+0 "$FILE" 2>/dev/null; then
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
  if command -v xclip >/dev/null 2>&1; then
    # Close lock FDs so xclip's background clipboard holder never retains LOCK_FILE
    xclip -selection clipboard -t image/png -i "$FILE" </dev/null >/dev/null 2>&1 8>&- 9>&- || true
  fi
  notify normal "Screenshot saved" "Copied to clipboard" "$FILE"
else
  rm -f "$FILE"
  exit 1
fi
