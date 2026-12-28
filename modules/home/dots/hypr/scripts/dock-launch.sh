#!/usr/bin/env bash
# Keyboard-first launcher for Workspace-aligned Dock Slots (Super + Alt + 1..9).
# Reads dockPinnedIds[N-1] and dockLaunchOnWorkspace from ~/.local/state/arzon/qs-prefs.json:
# - Empty slot ("") -> exits silently with code 0.
# - Window already open -> focuses it via launch-or-focus.sh.
# - Window not open -> switches to workspace N (when dockLaunchOnWorkspace=true), then launches app.
# - Supports known dock IDs and custom entries formatted as: custom:<window_class>|<command>
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

SLOT="${1:-}"
case "$SLOT" in
  [1-9]) ;;
  *) exit 0 ;;
esac

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LAUNCH_FOCUS="$SCRIPT_DIR/launch-or-focus.sh"
if [ ! -x "$LAUNCH_FOCUS" ]; then
  LAUNCH_FOCUS="$HOME/arzon130/modules/home/dots/hypr/scripts/launch-or-focus.sh"
fi
[ -x "$LAUNCH_FOCUS" ] || exit 0

# Default 9 workspace-aligned dock slots (mirrors Prefs.qml defaultDockPinnedIds)
DEFAULT_PINS=(
  "steam"
  ""
  "vesktop"
  "firefox"
  "alacritty"
  "org.gnome.nautilus"
  "org.kde.kdeconnect.app"
  ""
  ""
)

IDX=$((SLOT - 1))
APP_ID="${DEFAULT_PINS[$IDX]}"
LAUNCH_ON_WS=true

PREFS_FILE="${XDG_STATE_HOME:-$HOME/.local/state}/arzon/qs-prefs.json"
if [ -r "$PREFS_FILE" ] && command -v jq >/dev/null 2>&1; then
  IFS=$'\x1f' read -r pref_slot pref_ws < <(
    jq -r --argjson idx "$IDX" '[
      (if (.dockPinnedIds | type) == "array" and (.dockPinnedIds | length) > $idx
       then (.dockPinnedIds[$idx] // "")
       else "__USE_DEFAULT__" end),
      (if has("dockLaunchOnWorkspace") then (.dockLaunchOnWorkspace | tostring) else "true" end)
    ] | join("\u001f")' "$PREFS_FILE" 2>/dev/null || printf '__USE_DEFAULT__\x1ftrue'
  )
  if [ "${pref_slot:-__USE_DEFAULT__}" != "__USE_DEFAULT__" ]; then
    APP_ID="$pref_slot"
  fi
  [ "${pref_ws:-true}" = "false" ] && LAUNCH_ON_WS=false
fi

# Trim leading/trailing whitespace
APP_ID="$(printf '%s' "$APP_ID" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"

# Empty / reserved slot -> exit cleanly without launching anything
if [ -z "$APP_ID" ]; then
  exit 0
fi

find_open_window_addr() {
  local pat="$1"
  command -v hyprctl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1 || return 1
  timeout 1.5 hyprctl clients -j 2>/dev/null | jq -r --arg pat "$pat" '
    [ .[]
      | select(.mapped == true and .hidden == false)
      | select(
          ((.class // "") | test($pat; "i"))
          or ((.initialClass // "") | test($pat; "i"))
          or ((.title // "") | test($pat; "i"))
        )
    ]
    | sort_by(.focusHistoryID // 9999)
    | .[0].address // empty
  ' 2>/dev/null || true
}

dispatch_and_launch() {
  local pat="$1" addr=""
  shift
  addr="$(find_open_window_addr "$pat" || true)"
  if [ -n "$addr" ]; then
    hyprctl dispatch focuswindow "address:${addr}" >/dev/null 2>&1 && exit 0
  fi
  if [ "$LAUNCH_ON_WS" = true ] && command -v hyprctl >/dev/null 2>&1; then
    hyprctl dispatch workspace "$SLOT" >/dev/null 2>&1 || true
  fi
  exec "$LAUNCH_FOCUS" --new "$pat" "$@"
}

# Custom format: custom:<window_class>|<command>
case "$APP_ID" in
  custom:*)
    payload="${APP_ID#custom:}"
    if [[ "$payload" == *"|"* ]]; then
      cls="${payload%%|*}"
      cmd="${payload#*|}"
    else
      cls="$payload"
      cmd="$payload"
    fi
    cls="$(printf '%s' "$cls" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
    cmd="$(printf '%s' "$cmd" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
    [ -n "$cmd" ] || exit 0
    [ -z "$cls" ] && cls="${cmd%% *}"
    dispatch_and_launch "$cls" sh -c "$cmd"
    ;;
esac

APP_ID_LC="$(printf '%s' "$APP_ID" | tr '[:upper:]' '[:lower:]')"
APP_ID_LC="${APP_ID_LC%.desktop}"

case "$APP_ID_LC" in
  steam)
    dispatch_and_launch "^steam$" steam
    ;;
  vesktop)
    dispatch_and_launch "vesktop|discord" vesktop
    ;;
  firefox)
    dispatch_and_launch "firefox" firefox
    ;;
  alacritty)
    dispatch_and_launch "^Alacritty$|^alacritty$" alacritty
    ;;
  org.gnome.nautilus|nautilus)
    dispatch_and_launch "org\.gnome\.Nautilus|nautilus" nautilus
    ;;
  org.kde.kdeconnect.app|kdeconnect-app)
    dispatch_and_launch "org\.kde\.kdeconnect\.app|kdeconnect" kdeconnect-app
    ;;
  *)
    bin_name="${APP_ID_LC##*.}"
    if command -v "$bin_name" >/dev/null 2>&1; then
      dispatch_and_launch "$bin_name" "$bin_name"
    fi
    exit 0
    ;;
esac
