#!/usr/bin/env bash
# Per-workspace layout switcher for Hyprland 0.55.4 (dwindle -> master -> scrolling -> monocle).
# Applies strictly to the active workspace (normal or special) without touching other workspaces.
# Usage:
#   workspace-layout-cycle.sh            -> cycles to next supported layout
#   workspace-layout-cycle.sh <layout>   -> sets specific layout (dwindle|master|scrolling|monocle)
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

command -v hyprctl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1 || exit 0

LAYOUTS=("dwindle" "master" "scrolling" "monocle")

# Check if focused monitor currently has an active special workspace open
special_name="$(timeout 1.5 hyprctl monitors -j 2>/dev/null | jq -r '
  (.[] | select(.focused == true) | .specialWorkspace.name) // empty
' 2>/dev/null || true)"

ws_selector=""
ws_label=""
current_layout=""

if [ -n "$special_name" ]; then
  ws_selector="$special_name"
  ws_label="${special_name#special:}"
  current_layout="$(timeout 1.5 hyprctl workspaces -j 2>/dev/null | jq -r --arg n "$special_name" '
    (.[] | select(.name == $n) | .tiledLayout) // "dwindle"
  ' 2>/dev/null || echo "dwindle")"
else
  ws_json="$(timeout 1.5 hyprctl activeworkspace -j 2>/dev/null || true)"
  [ -n "$ws_json" ] || exit 0
  ws_id="" ws_name="" current_layout="dwindle"
  IFS=$'\x1f' read -r ws_id ws_name current_layout < <(
    printf '%s' "$ws_json" | jq -r '[
      (.id // "" | tostring),
      (.name // ""),
      (.tiledLayout // "dwindle")
    ] | join("\u001f")' 2>/dev/null || true
  )
  [ -n "$current_layout" ] || current_layout="dwindle"
  [ -n "$ws_id" ] || exit 0

  if [ -n "$ws_name" ] && [ "$ws_name" != "$ws_id" ]; then
    ws_selector="name:${ws_name}"
    ws_label="$ws_name"
  else
    ws_selector="$ws_id"
    ws_label="$ws_id"
  fi
fi

target_layout="${1:-}"
if [ -n "$target_layout" ]; then
  valid=false
  for lay in "${LAYOUTS[@]}"; do
    if [ "$lay" = "$target_layout" ]; then
      valid=true
      break
    fi
  done
  [ "$valid" = true ] || exit 1
  next_layout="$target_layout"
else
  next_layout="${LAYOUTS[0]}"
  for i in "${!LAYOUTS[@]}"; do
    if [ "${LAYOUTS[$i]}" = "$current_layout" ]; then
      next_idx=$(( (i + 1) % ${#LAYOUTS[@]} ))
      next_layout="${LAYOUTS[$next_idx]}"
      break
    fi
  done
fi

hyprctl keyword workspace "${ws_selector}, layout:${next_layout}" >/dev/null 2>&1 || exit 1

case "$next_layout" in
  dwindle)   pretty="Dwindle" ;;
  master)    pretty="Master" ;;
  scrolling) pretty="Scrolling" ;;
  monocle)   pretty="Monocle" ;;
  *)         pretty="$next_layout" ;;
esac

if command -v notify-send >/dev/null 2>&1; then
  notify-send -u low \
    -h boolean:transient:true \
    -h string:x-canonical-private-synchronous:arzon-ws-layout \
    -a "Hyprland" \
    "Workspace ${ws_label}" \
    "Layout: ${pretty}" >/dev/null 2>&1 || true
fi
