#!/usr/bin/env bash
# Toggle active window between tiled and floating+pinned+centered (~60% screen).
# Uses only hyprctl + jq; safe no-op on fullscreen windows or empty workspaces.
set -euo pipefail

export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

win_json="$(hyprctl -j activewindow 2>/dev/null || true)"
addr="$(printf '%s' "$win_json" | jq -r '.address // ""')"
[ -n "$addr" ] && [ "$addr" != "null" ] || exit 0

fullscreen="$(printf '%s' "$win_json" | jq -r '.fullscreen // 0')"
if [ "$fullscreen" != "0" ] && [ "$fullscreen" != "false" ]; then
  exit 0
fi

floating="$(printf '%s' "$win_json" | jq -r '.floating // false')"
pinned="$(printf '%s' "$win_json" | jq -r '.pinned // false')"
has_pop="$(printf '%s' "$win_json" | jq -r '((.tags // []) | index("pop")) != null')"

if [ "$has_pop" = "true" ] || { [ "$floating" = "true" ] && [ "$pinned" = "true" ]; }; then
  batch=""
  [ "$pinned" = "true" ] && batch="${batch}dispatch pin address:${addr}; "
  [ "$has_pop" = "true" ] && batch="${batch}dispatch tagwindow -pop address:${addr}; "
  [ "$floating" = "true" ] && batch="${batch}dispatch togglefloating address:${addr}; "
  [ -n "$batch" ] && hyprctl --batch "$batch" >/dev/null 2>&1 || true
  exit 0
fi

mon_id="$(printf '%s' "$win_json" | jq -r '.monitor // 0')"
read -r mon_w mon_h < <(
  hyprctl -j monitors 2>/dev/null | jq -r --argjson id "$mon_id" '
    (.[] | select(.id == $id)) // .[0] |
    "\((.width / (.scale // 1)) | floor) \((.height / (.scale // 1)) | floor)"
  '
)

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
