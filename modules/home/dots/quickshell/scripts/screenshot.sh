#!/usr/bin/env bash
# Wayland/Hyprland screenshot engine (grim + slurp + satty + wl-copy + hyprctl).
# Modes: smart (default), active-window (window), pick-window, annotate (satty),
#        screen, delay, all, share-last
# Optional flags: --output <path>
set -u
export LC_NUMERIC=C
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

MODE="${1:-smart}"
shift 2>/dev/null || true

CUSTOM_OUT="${ARZON_SHOT_FILE:-}"
while [ "$#" -gt 0 ]; do
  case "$1" in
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
    setsid -f "$SCRIPT_DIR/kdeconnect-share.sh" "$last_file" </dev/null >/dev/null 2>&1 8>&- 9>&-
  else
    nohup "$SCRIPT_DIR/kdeconnect-share.sh" "$last_file" </dev/null >/dev/null 2>&1 8>&- 9>&- &
  fi
  exit 0
fi

if ! command -v grim >/dev/null 2>&1; then
  notify critical "Screenshot" "grim is not installed."
  exit 1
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
  if command -v hyprctl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
    local o
    o="$(timeout 1.5 hyprctl -j monitors 2>/dev/null | jq -r '(map(select(.focused == true))[0] // .[0]).name // "DP-2"' 2>/dev/null || true)"
    [ -n "$o" ] && { printf '%s\n' "$o"; return 0; }
  fi
  printf 'DP-2\n'
}

write_last_shot() {
  local p="$1" tmp
  tmp="${LAST_SHOT_FILE}.tmp.$$"
  if printf '%s\n' "$p" > "$tmp" 2>/dev/null; then
    mv -f "$tmp" "$LAST_SHOT_FILE" 2>/dev/null || rm -f "$tmp"
  else
    rm -f "$tmp"
  fi
}

validate_geom_size() {
  local geom="$1" dims gw gh
  dims="${geom#* }"
  gw="${dims%x*}"
  gh="${dims#*x}"
  case "$gw" in ''|*[!0-9]*) gw=0 ;; esac
  case "$gh" in ''|*[!0-9]*) gh=0 ;; esac
  [ "$gw" -ge 5 ] && [ "$gh" -ge 5 ]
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
    [ -z "$geom" ] && exit 0
    if ! validate_geom_size "$geom"; then
      notify low "Screenshot cancelled" "Selection too small — drag to select an area"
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

  active-window|window)
    if ! command -v hyprctl >/dev/null 2>&1 || ! command -v jq >/dev/null 2>&1; then
      notify critical "Screenshot" "hyprctl or jq is not installed."
      exit 1
    fi
    win_info="$(timeout 1.5 hyprctl activewindow -j 2>/dev/null || true)"
    win_geom="$(printf '%s' "$win_info" | jq -r '
      select(type == "object" and (.address // "") != "" and (.at | type) == "array" and (.size | type) == "array" and (.size[0] > 0) and (.size[1] > 0)) |
      "\(.at[0] | floor),\(.at[1] | floor) \(.size[0] | floor)x\(.size[1] | floor)"
    ' 2>/dev/null || true)"
    if [ -z "$win_geom" ]; then
      notify normal "Screenshot" "No focused window to capture."
      exit 1
    fi
    if grim -g "$win_geom" "$FILE" 2>/dev/null; then
      captured=true
    else
      rm -f "$FILE"
      notify critical "Screenshot failed" "grim could not capture active window (${win_geom})."
      exit 1
    fi
    ;;

  pick-window)
    if ! command -v slurp >/dev/null 2>&1 || ! command -v hyprctl >/dev/null 2>&1 || ! command -v jq >/dev/null 2>&1; then
      notify critical "Screenshot" "slurp, hyprctl, or jq is not installed."
      exit 1
    fi
    rects="$(timeout 1.5 hyprctl --batch "j/monitors;j/clients" 2>/dev/null | jq -rs '
      (.[0] // []) as $mons |
      (.[1] // []) as $clients |
      ([$mons[] | select(.disabled != true) | .activeWorkspace.id]) as $active_ws |
      $clients[] |
      select(.mapped == true and .hidden == false and (.size[0] > 0) and (.size[1] > 0)) |
      select((.workspace.id as $wid | $active_ws | index($wid)) != null) |
      "\(.at[0] | floor),\(.at[1] | floor) \(.size[0] | floor)x\(.size[1] | floor) \(.class // .title // "window")"
    ' 2>/dev/null || true)"
    if [ -z "$rects" ]; then
      notify low "Screenshot" "No visible windows on active workspaces."
      exit 0
    fi
    geom="$(printf '%s\n' "$rects" | slurp -r -b 0a0a0b44 -c "$slurp_border" -w 2 2>/dev/null || true)"
    [ -z "$geom" ] && exit 0
    if grim -g "$geom" "$FILE" 2>/dev/null; then
      captured=true
    else
      rm -f "$FILE"
      notify critical "Screenshot failed" "grim could not capture picked window."
      exit 1
    fi
    ;;

  annotate|satty)
    if ! command -v slurp >/dev/null 2>&1; then
      notify critical "Screenshot" "slurp is not installed."
      exit 1
    fi
    geom="$(slurp -b 0a0a0b44 -c "$slurp_border" -w 2 2>/dev/null || true)"
    [ -z "$geom" ] && exit 0
    if ! validate_geom_size "$geom"; then
      notify low "Screenshot cancelled" "Selection too small — drag to select an area"
      exit 0
    fi
    if ! command -v satty >/dev/null 2>&1; then
      if grim -g "$geom" "$FILE" 2>/dev/null; then
        captured=true
        notify normal "Satty pending rebuild" "Saved raw screenshot; run nh os switch to enable Satty editor" "$FILE"
      else
        rm -f "$FILE"
        exit 1
      fi
    else
      exec 9>&- 2>/dev/null || true
      tmp_raw="$(mktemp /tmp/arzon-satty-XXXXXX.png)"
      trap 'rm -f "${tmp_raw:-}"' EXIT
      if ! grim -g "$geom" "$tmp_raw" 2>/dev/null; then
        rm -f "$tmp_raw"
        notify critical "Screenshot failed" "grim could not capture the selected region."
        exit 1
      fi
      satty \
        --filename "$tmp_raw" \
        --output-filename "$FILE" \
        --copy-command "wl-copy -t image/png" \
        --early-exit \
        --save-after-copy >/dev/null 2>&1 || true
      rm -f "$tmp_raw"
      if [ -s "$FILE" ]; then
        [ -z "$CUSTOM_OUT" ] && write_last_shot "$FILE"
        if command -v wl-copy >/dev/null 2>&1; then
          wl-copy -t image/png < "$FILE" 8>&- >/dev/null 2>&1 || true
        fi
        short_path="${FILE/#$HOME/\~}"
        notify normal "Annotated screenshot saved" "Copied to clipboard · ${short_path}" "$FILE"
      fi
      exit 0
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
      if command -v notify-send >/dev/null 2>&1; then
        notify-send -r "$COUNTDOWN_NOTIFY_ID" -u low -t 900 -a "Screenshot" "Screenshot (${out})" "Capturing in ${sec}s..." 8>&- 9>&- 2>/dev/null || true
      fi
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
  [ -z "$CUSTOM_OUT" ] && write_last_shot "$FILE"
  if command -v wl-copy >/dev/null 2>&1; then
    wl-copy -t image/png < "$FILE" 8>&- 9>&- >/dev/null 2>&1 || true
  fi
  short_path="${FILE/#$HOME/\~}"
  notify normal "Screenshot saved" "Copied to clipboard · ${short_path}" "$FILE"
else
  rm -f "$FILE"
  exit 1
fi
