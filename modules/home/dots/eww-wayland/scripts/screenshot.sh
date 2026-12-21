#!/usr/bin/env bash
# Wayland/Hyprland screenshot engine (grim + slurp + wl-copy + hyprctl + dunst).
# Modes: smart (default), screen, delay, all, window, share-last
# Optional flags: --from-popup, --output <path>
set -u
export LC_NUMERIC=C
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

# === Configuration & Argument Parsing ===
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EWW_CFG="${ARZON_EWW_WL_CFG:-$HOME/.config/eww-wayland}"
[ -d "$EWW_CFG" ] || EWW_CFG="$(cd "$SCRIPT_DIR/.." && pwd)"
X11_SCRIPTS="$HOME/.config/eww/scripts"

MODE="${1:-smart}"
shift 2>/dev/null || true

FROM_POPUP=false
CUSTOM_OUT="${ARZON_SHOT_FILE:-}"
while [ "$#" -gt 0 ]; do
  case "$1" in
    --from-popup) FROM_POPUP=true ;;
    --output)
      shift
      CUSTOM_OUT="${1:-}"
      ;;
  esac
  shift 2>/dev/null || true
done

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
  command -v notify-send >/dev/null 2>&1 || return 0
  if [ -n "$icon" ]; then
    notify-send -u "$urgency" -a "Screenshot" -i "$icon" "$title" "$body" 8>&- 9>&- 2>/dev/null || true
  else
    notify-send -u "$urgency" -a "Screenshot" "$title" "$body" 8>&- 9>&- 2>/dev/null || true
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

# Close open Eww popup when launched from the screenshot menu or for interactive area/window captures.
# In `delay` mode triggered by keybind, intentionally keep popups/Hub/Rofi open so they can be captured!
open_win=""
[ -r "$OPEN_WIN_FILE" ] && IFS= read -r open_win < "$OPEN_WIN_FILE"
if [ "$FROM_POPUP" = true ]; then
  "$EWW_CFG/scripts/popup-toggle.sh" close >/dev/null 2>&1 || true
  sleep 0.22
elif [ "$MODE" = "smart" ] && [ -n "$open_win" ]; then
  "$EWW_CFG/scripts/popup-toggle.sh" close >/dev/null 2>&1 || true
  sleep 0.18
fi

if [ -n "$CUSTOM_OUT" ]; then
  mkdir -p "$(dirname "$CUSTOM_OUT")"
  FILE="$CUSTOM_OUT"
else
  mkdir -p "$SHOT_DIR"
  FILE="${SHOT_DIR}/$(date +%Y-%m-%d_%H-%M-%S).png"
fi

# Accent border color for slurp (#RRGGBBAA)
accent_hex="#ded6cc"
if [ -r "$BAR_COLORS_ENV" ]; then
  # shellcheck disable=SC1090
  source "$BAR_COLORS_ENV" 2>/dev/null || true
  [ -n "${ARZON_ACCENT:-}" ] && accent_hex="$ARZON_ACCENT"
fi
slurp_border="${accent_hex}ff"

focused_output() {
  timeout 1.5 hyprctl -j monitors 2>/dev/null | jq -r '(map(select(.focused == true))[0] // .[0]).name // "DP-2"' 2>/dev/null || echo "DP-2"
}

# === Capture Modes ===
captured=false
case "$MODE" in
  smart|area)
    if ! command -v slurp >/dev/null 2>&1; then
      notify critical "Screenshot" "slurp is not installed."
      exit 1
    fi
    geom="$(slurp -b 0a0a0b44 -c "$slurp_border" -w 2 2>/dev/null || true)"
    if [ -z "$geom" ]; then
      # User pressed Esc or right-clicked to cancel
      exit 0
    fi
    # Reject accidental micro-clicks (< 5x5 px) so we never save unusable 1x1 PNGs
    dims="${geom#* }"
    gw="${dims%x*}"
    gh="${dims#*x}"
    case "$gw" in ''|*[!0-9]*) gw=0 ;; esac
    case "$gh" in ''|*[!0-9]*) gh=0 ;; esac
    if [ "$gw" -lt 5 ] || [ "$gh" -lt 5 ]; then
      notify low "Screenshot cancelled" "Selection too small (${gw}x${gh}px) — drag to select an area"
      exit 0
    fi
    if grim -g "$geom" "$FILE" 2>/dev/null; then
      captured=true
    else
      rm -f "$FILE"
      notify critical "Screenshot failed" "grim could not capture the selected region."
      exit 1
    fi
    ;;
  window)
    win_geom="$(timeout 1.5 hyprctl -j activewindow 2>/dev/null | jq -r 'select(.at != null and .size != null and (.size[0] > 0)) | "\(.at[0]),\(.at[1]) \(.size[0])x\(.size[1])"' 2>/dev/null || true)"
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
      notify critical "Screenshot failed" "grim could not capture ${out}."
      exit 1
    fi
    ;;
  all)
    if grim "$FILE" 2>/dev/null; then
      captured=true
    else
      rm -f "$FILE"
      notify critical "Screenshot failed" "grim could not capture all displays."
      exit 1
    fi
    ;;
  delay)
    out="$(focused_output)"
    for sec in 3 2 1; do
      notify-send -r "$COUNTDOWN_NOTIFY_ID" -u low -t 900 -a "Screenshot" "Screenshot (${out})" "Capturing in ${sec}s..." 8>&- 9>&- 2>/dev/null || true
      sleep 1
    done
    sleep 0.12
    out="$(focused_output)"
    if grim -o "$out" "$FILE" 2>/dev/null; then
      captured=true
    else
      rm -f "$FILE"
      notify critical "Screenshot failed" "grim could not capture ${out}."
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
  [ -z "$CUSTOM_OUT" ] && printf '%s\n' "$FILE" > "$LAST_SHOT_FILE"
  if command -v wl-copy >/dev/null 2>&1; then
    wl-copy -t image/png < "$FILE" 8>&- 9>&- 2>/dev/null || true
  fi
  short_path="${FILE/#$HOME/\~}"
  notify normal "Screenshot saved" "Copied to clipboard · ${short_path}" "$FILE"
else
  rm -f "$FILE"
  exit 1
fi
