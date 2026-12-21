#!/usr/bin/env bash
# Wayland visual Rofi wallpaper picker with parallel cached 16:9 thumbnails
# (~/.cache/arzon/wallpaper-thumbs/), active wallpaper highlight, awww img apply,
# and automatic Arzon theme sync when wallpaper colors are enabled.
set -u
export LC_NUMERIC=C
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EWW_CFG="${ARZON_EWW_WL_CFG:-$HOME/.config/eww-wayland}"
[ -d "$EWW_CFG" ] || EWW_CFG="$(cd "$SCRIPT_DIR/.." && pwd)"

LOCK_FILE="/tmp/arzon-wl-wallpicker.lock"
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/arzon/wallpaper-thumbs"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
SETTINGS_FILE="$STATE_DIR/settings.json"
ROFI_COLORS="$STATE_DIR/rofi-colors.rasi"
ROFI_THEME="$HOME/.config/rofi/wallpaper.rasi"
DEFAULT_WALL_DIR="$HOME/Pictures/Wallpapers"

CUSTOM_DIR=""
BUILD_ONLY=false
while [ $# -gt 0 ]; do
  case "$1" in
    --dir) CUSTOM_DIR="${2:-}"; shift 2 ;;
    --build-cache) BUILD_ONLY=true; shift ;;
    *) shift ;;
  esac
done

if command -v flock >/dev/null 2>&1; then
  exec 9>"$LOCK_FILE"
  flock -n 9 || exit 0
fi

mkdir -p "$CACHE_DIR" "$DEFAULT_WALL_DIR"

CURRENT_WALL=""
if command -v awww >/dev/null 2>&1; then
  CURRENT_WALL="$(timeout 2 awww query 2>/dev/null | sed -n 's/.*image:[[:space:]]*//p' | head -n 1 | tr -d '\r' || true)"
fi

resolve_wall_dir() {
  if [ -n "$CUSTOM_DIR" ] && [ -d "$CUSTOM_DIR" ]; then
    printf '%s' "$CUSTOM_DIR"
    return 0
  fi
  if [ -n "$CURRENT_WALL" ] && [ -f "$CURRENT_WALL" ]; then
    local cur_dir
    cur_dir="$(dirname "$CURRENT_WALL")"
    if [ -d "$cur_dir" ] && [ "$cur_dir" != "$HOME" ] && [ "$cur_dir" != "/" ]; then
      printf '%s' "$cur_dir"
      return 0
    fi
  fi
  printf '%s' "$DEFAULT_WALL_DIR"
}

find_tool() {
  local name="$1" glob_pat="$2"
  if command -v "$name" >/dev/null 2>&1; then
    command -v "$name"
    return 0
  fi
  local p
  for p in $glob_pat; do
    if [ -x "$p" ]; then printf '%s' "$p"; return 0; fi
  done
  return 1
}

MAGICK_BIN="$(find_tool magick '/nix/store/*-imagemagick-*/bin/magick' || true)"
CONVERT_BIN="$(find_tool convert '/nix/store/*-imagemagick-*/bin/convert' || true)"
FFMPEG_BIN="$(find_tool ffmpeg '/nix/store/*-ffmpeg-*/bin/ffmpeg' || true)"
GDK_THUMB_BIN="$(find_tool gdk-pixbuf-thumbnailer '/nix/store/*-gdk-pixbuf-*/bin/gdk-pixbuf-thumbnailer' || true)"
PY_GTK_BIN="$(command -v arzon-python-gtk3 2>/dev/null || true)"

thumb_path_for() {
  local img="$1" meta hash
  meta="$(stat -c '%n|%Y|%s' "$img" 2>/dev/null || printf '%s' "$img")"
  hash="$(printf '%s' "$meta" | sha256sum | cut -d' ' -f1)"
  printf '%s/%s.png' "$CACHE_DIR" "$hash"
}

make_thumb() {
  local img="$1" out="$2"
  [ -s "$out" ] && return 0
  local tmp="${out}.tmp.$$"
  # Generate clean proportional 16:9 (320x180) center-cropped thumbnail
  if [ -n "$FFMPEG_BIN" ]; then
    "$FFMPEG_BIN" -v error -y -i "$img" -vf "scale=320:180:force_original_aspect_ratio=increase,crop=320:180" -frames:v 1 -f image2 "$tmp" 2>/dev/null || rm -f "$tmp"
  elif [ -n "$MAGICK_BIN" ]; then
    "$MAGICK_BIN" "${img}[0]" -auto-orient -thumbnail '320x180^' -gravity center -extent 320x180 "png:${tmp}" 2>/dev/null || rm -f "$tmp"
  elif [ -n "$CONVERT_BIN" ]; then
    "$CONVERT_BIN" "${img}[0]" -auto-orient -thumbnail '320x180^' -gravity center -extent 320x180 "png:${tmp}" 2>/dev/null || rm -f "$tmp"
  elif [ -n "$PY_GTK_BIN" ]; then
    "$PY_GTK_BIN" - "$img" "$tmp" <<'PY' 2>/dev/null || rm -f "$tmp"
import sys, gi
gi.require_version("GdkPixbuf", "2.0")
from gi.repository import GdkPixbuf
src, dst = sys.argv[1], sys.argv[2]
pb = GdkPixbuf.Pixbuf.new_from_file(src)
w, h = pb.get_width(), pb.get_height()
tw, th = 320, 180
scale = max(tw / float(w), th / float(h))
sw, sh = max(tw, int(round(w * scale))), max(th, int(round(h * scale)))
scaled = pb.scale_simple(sw, sh, GdkPixbuf.InterpType.BILINEAR)
ox, oy = (sw - tw) // 2, (sh - th) // 2
cropped = scaled.new_subpixbuf(ox, oy, tw, th)
cropped.savev(dst, "png", [], [])
PY
  elif [ -n "$GDK_THUMB_BIN" ]; then
    "$GDK_THUMB_BIN" -s 320 "$img" "$tmp" 2>/dev/null || rm -f "$tmp"
  fi
  if [ -s "$tmp" ]; then mv -f "$tmp" "$out"; else rm -f "$tmp"; fi
}

apply_wallpaper() {
  local img="$1"
  if ! pgrep -x awww-daemon >/dev/null 2>&1; then
    setsid -f awww-daemon </dev/null >/dev/null 2>&1 8>&- 9>&-
    sleep 0.4
  fi

  if awww img "$img" --transition-type grow --transition-duration 0.6 >/dev/null 2>&1; then
    local use_wall="false"
    [ -s "$SETTINGS_FILE" ] && use_wall="$(jq -r '.use_wallpaper_colors // false' "$SETTINGS_FILE" 2>/dev/null || echo false)"
    if [ "$use_wall" = "true" ]; then
      setsid -f "$EWW_CFG/scripts/settings-ctl.sh" pull-wallpaper "$img" </dev/null >/dev/null 2>&1 8>&- 9>&-
    else
      notify-send -u low "Wallpaper Applied" "$(basename "$img") (DP-2 + HDMI-A-1)" 2>/dev/null || true
    fi
  else
    notify-send -u low "Wallpaper" "Failed to apply $(basename "$img")" 2>/dev/null || true
  fi
}

[ ! -s "$ROFI_COLORS" ] && "$EWW_CFG/scripts/settings-ctl.sh" init >/dev/null 2>&1 || true

WALL_DIR="$(resolve_wall_dir)"
mkdir -p "$WALL_DIR"

mapfile -d '' -t IMAGES < <(
  find "$WALL_DIR" -maxdepth 3 -type f \
    \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.webp' \) \
    -print0 2>/dev/null | sort -zV
)

if [ "${#IMAGES[@]}" -eq 0 ]; then
  if [ "$BUILD_ONLY" = true ]; then
    printf 'wall_dir=%s count=0\n' "$WALL_DIR"
    exit 0
  fi
  notify-send -u low "Wallpapers" "No images found in ${WALL_DIR}" 2>/dev/null || true
  exit 0
fi

# Generate missing 16:9 thumbnails in parallel
running=0
max_jobs=6
for img in "${IMAGES[@]}"; do
  tpath="$(thumb_path_for "$img")"
  if [ ! -s "$tpath" ]; then
    make_thumb "$img" "$tpath" </dev/null 9>&- &
    running=$((running + 1))
    if [ "$running" -ge "$max_jobs" ]; then
      wait -n 2>/dev/null || wait
      running=$((running - 1))
    fi
  fi
done
wait

if [ "$BUILD_ONLY" = true ]; then
  cached=0
  for img in "${IMAGES[@]}"; do
    [ -s "$(thumb_path_for "$img")" ] && cached=$((cached + 1))
  done
  printf 'wall_dir=%s count=%d cached=%d\n' "$WALL_DIR" "${#IMAGES[@]}" "$cached"
  exit 0
fi

"$EWW_CFG/scripts/popup-toggle.sh" close >/dev/null 2>&1 || true

ACTIVE_IDX=""
for i in "${!IMAGES[@]}"; do
  if [ -n "$CURRENT_WALL" ] && [ "${IMAGES[$i]}" = "$CURRENT_WALL" ]; then
    ACTIVE_IDX="$i"
    break
  fi
done

rofi_input() {
  local i img base label tpath icon
  for i in "${!IMAGES[@]}"; do
    img="${IMAGES[$i]}"
    base="$(basename "$img")"
    label="${base%.*}"
    label="${label//_/ }"
    [ "${#label}" -gt 24 ] && label="${label:0:23}…"
    [ -n "$ACTIVE_IDX" ] && [ "$i" = "$ACTIVE_IDX" ] && label="★ ${label}"
    tpath="$(thumb_path_for "$img")"
    [ -s "$tpath" ] && icon="$tpath" || icon="$img"
    printf '%s\0icon\x1f%s\n' "$label" "$icon"
  done
}

short_dir="${WALL_DIR/#$HOME/~}"
cur_base=""
[ -n "$CURRENT_WALL" ] && cur_base=" · Active: $(basename "${CURRENT_WALL%.*}")"
rofi_args=(
  -dmenu -i -show-icons
  -p "󰸉  Wallpapers"
  -mesg "${#IMAGES[@]} wallpapers in ${short_dir}${cur_base}"
  -theme "$ROFI_THEME"
  -format 'i'
)
[ -n "$ACTIVE_IDX" ] && rofi_args+=(-a "$ACTIVE_IDX" -selected-row "$ACTIVE_IDX")

idx="$(rofi_input | rofi "${rofi_args[@]}" 2>/dev/null || true)"

if [ -n "$idx" ] && [ "$idx" -ge 0 ] 2>/dev/null && [ "$idx" -lt "${#IMAGES[@]}" ]; then
  apply_wallpaper "${IMAGES[$idx]}"
fi
