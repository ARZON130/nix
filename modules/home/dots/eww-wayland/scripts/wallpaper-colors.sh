#!/usr/bin/env bash
# Resolves the active Wayland wallpaper via `awww query` and delegates HSL palette
# extraction to the shared ~/.config/eww/scripts/wallpaper-colors.sh script.
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

X11_COLORS="$HOME/.config/eww/scripts/wallpaper-colors.sh"

find_wayland_wallpaper() {
  if [ -n "${1:-}" ] && [ -f "$1" ]; then
    printf '%s' "$1"
    return 0
  fi

  if command -v awww >/dev/null 2>&1; then
    local img
    # Prefer DP-2 entry if present, otherwise first image from `awww query`
    img="$(timeout 2 awww query 2>/dev/null | awk '
      /DP-2/ && /image:/ { sub(/.*image:[[:space:]]*/, ""); print; found=1; exit }
      /image:/ && first == "" { sub(/.*image:[[:space:]]*/, ""); first=$0 }
      END { if (!found && first != "") print first }
    ' | tr -d '\r' || true)"
    if [ -n "$img" ] && [ -f "$img" ]; then
      printf '%s' "$img"
      return 0
    fi
  fi

  local wall_dir="$HOME/Pictures/Wallpapers"
  if [ -d "$wall_dir" ]; then
    local first_img
    first_img="$(find "$wall_dir" -maxdepth 3 -type f \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.webp' \) 2>/dev/null | sort -V | head -n 1 || true)"
    if [ -n "$first_img" ] && [ -f "$first_img" ]; then
      printf '%s' "$first_img"
      return 0
    fi
  fi

  return 1
}

IMG_PATH="$(find_wayland_wallpaper "${1:-}" || true)"
if [ -z "$IMG_PATH" ] || [ ! -f "$IMG_PATH" ]; then
  echo '{"ok":false,"error":"No active wallpaper found via awww query"}'
  exit 1
fi

exec "$X11_COLORS" "$IMG_PATH"
