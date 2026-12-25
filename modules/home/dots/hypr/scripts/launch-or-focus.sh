#!/usr/bin/env bash
# Smart Launch-or-Focus for Hyprland windows.
# Usage:
#   launch-or-focus.sh [--new] <class-or-title-regex> <command> [args...]
# Examples:
#   launch-or-focus.sh "firefox" firefox
#   launch-or-focus.sh --new "firefox" firefox
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

FORCE_NEW=false
if [ "${1:-}" = "--new" ]; then
  FORCE_NEW=true
  shift
fi

if [ "$#" -lt 2 ]; then
  echo "Usage: launch-or-focus.sh [--new] <regex-pattern> <command> [args...]" >&2
  exit 1
fi

PATTERN="$1"
shift

spawn_detached() {
  if command -v setsid >/dev/null 2>&1; then
    setsid -f "$@" </dev/null >/dev/null 2>&1
  else
    nohup "$@" </dev/null >/dev/null 2>&1 &
  fi
}

if [ "$FORCE_NEW" != true ] && command -v hyprctl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
  addr="$(timeout 1.5 hyprctl clients -j 2>/dev/null | jq -r --arg pat "$PATTERN" '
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
  ' 2>/dev/null || true)"

  if [ -n "$addr" ]; then
    hyprctl dispatch focuswindow "address:${addr}" >/dev/null 2>&1 && exit 0
  fi
fi

spawn_detached "$@"
