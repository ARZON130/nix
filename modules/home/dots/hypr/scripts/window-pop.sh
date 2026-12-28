#!/usr/bin/env bash
# Toggle active window between tiled and floating+pinned+centered (~60% screen).
# Uses only hyprctl + jq; safe no-op on fullscreen windows or empty workspaces.
set -euo pipefail

export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

command -v hyprctl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1 || exit 0

win_json="$(timeout 1.5 hyprctl -j activewindow 2>/dev/null || true)"
[ -n "$win_json" ] || exit 0

addr="" fullscreen="0" floating="false" pinned="false" has_pop="false" mon_id="0"
IFS=$'\x1f' read -r addr fullscreen floating pinned has_pop mon_id < <(
  printf '%s' "$win_json" | jq -r '[
    (.address // ""),
    (.fullscreen // 0 | tostring),
    (.floating // false | tostring),
    (.pinned // false | tostring),
    ((((.tags // []) | index("pop")) != null) | tostring),
    (.monitor // 0 | tostring)
  ] | join("\u001f")' 2>/dev/null || true
) || true
[ -n "$addr" ] && [ "$addr" != "null" ] || exit 0

if [ "$fullscreen" != "0" ] && [ "$fullscreen" != "false" ]; then
  exit 0
fi

if [ "$has_pop" = "true" ] || { [ "$floating" = "true" ] && [ "$pinned" = "true" ]; }; then
  batch=""
  [ "$pinned" = "true" ] && batch="${batch}dispatch pin address:${addr}; "
  [ "$has_pop" = "true" ] && batch="${batch}dispatch tagwindow -pop address:${addr}; "
  [ "$floating" = "true" ] && batch="${batch}dispatch togglefloating address:${addr}; "
  [ -n "$batch" ] && hyprctl --batch "$batch" >/dev/null 2>&1 || true
  exit 0
fi

mon_w="" mon_h=""
read -r mon_w mon_h < <(
  timeout 1.5 hyprctl -j monitors 2>/dev/null | jq -r --argjson id "${mon_id:-0}" '
    (.[] | select(.id == $id)) // .[0] |
    "\((.width / (.scale // 1)) | floor) \((.height / (.scale // 1)) | floor)"
  ' 2>/dev/null || true
) || true

mon_w="${mon_w:-1920}"
mon_h="${mon_h:-1080}"

target_w=$(( mon_w * 60 / 100 ))
target_h=$(( mon_h * 65 / 100 ))
[ "$target_w" -lt 720 ] && target_w=720
[ "$target_w" -gt 1160 ] && target_w=1160
[ "$target_h" -lt 480 ] && target_h=480
[ "$target_h" -gt 720 ] && target_h=720

batch=""
[ "$floating" != "true" ] && batch="${batch}dispatch togglefloating address:${addr}; "
batch="${batch}dispatch resizewindowpixel exact ${target_w} ${target_h},address:${addr}; "
batch="${batch}dispatch centerwindow; "
[ "$pinned" != "true" ] && batch="${batch}dispatch pin address:${addr}; "
batch="${batch}dispatch alterzorder top,address:${addr}; "
batch="${batch}dispatch tagwindow +pop address:${addr}"

hyprctl --batch "$batch" >/dev/null 2>&1 || true
