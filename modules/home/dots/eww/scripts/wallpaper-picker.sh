#!/usr/bin/env bash
# Visual Rofi wallpaper picker with cached 16:9 thumbnails, dual-monitor apply
# (DP-2 + HDMI-1), and automatic Arzon theme sync when wallpaper colors are enabled.
set -u
export LC_NUMERIC=C
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

# === Paths & CLI Flags ===
LOCK_FILE="/tmp/arzon-wallpicker.lock"
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/arzon/wall-thumbs"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
SETTINGS_FILE="$STATE_DIR/settings.json"
ROFI_COLORS="$STATE_DIR/rofi-colors.rasi"
ROFI_THEME="$HOME/.config/rofi/wallpaper.rasi"
EWW_CFG="$HOME/.config/eww"
DEFAULT_WALL_DIR="$HOME/Pictures/Wallpapers"

CUSTOM_DIR=""
BUILD_ONLY=false

while [ $# -gt 0 ]; do
  case "$1" in
    --dir)
      CUSTOM_DIR="${2:-}"
      shift 2
      ;;
    --build-cache)
      BUILD_ONLY=true
      shift
      ;;
    *)
      shift
      ;;
  esac
done

# Non-blocking flock prevents duplicate picker windows on hotkey spam
if command -v flock >/dev/null 2>&1; then
  exec 9>"$LOCK_FILE"
  flock -n 9 || exit 0
fi

mkdir -p "$CACHE_DIR" "$DEFAULT_WALL_DIR"

# === Directory & Tool Discovery ===
resolve_wall_dir() {
  if [ -n "$CUSTOM_DIR" ] && [ -d "$CUSTOM_DIR" ]; then
    printf '%s' "$CUSTOM_DIR"
    return 0
  fi

  local bg_cfg="$HOME/.config/nitrogen/bg-saved.cfg"
  if [ -f "$bg_cfg" ]; then
    local file_path dir_path
    file_path="$(sed -n 's/^file=//p' "$bg_cfg" | head -n 1)"
    if [ -n "$file_path" ]; then
      dir_path="$(dirname "$file_path")"
      if [ -d "$dir_path" ] && [ "$dir_path" != "$HOME" ] && [ "$dir_path" != "/" ]; then
        printf '%s' "$dir_path"
        return 0
      fi
    fi
  fi

  local nitro_cfg="$HOME/.config/nitrogen/nitrogen.cfg"
  if [ -f "$nitro_cfg" ]; then
    local dirs d
    dirs="$(sed -n 's/^dirs=//p' "$nitro_cfg" | head -n 1)"
    IFS=';' read -r -a dir_arr <<< "$dirs"
    for d in "${dir_arr[@]}"; do
      if [ -n "$d" ] && [ -d "$d" ] && [ "$d" != "$HOME" ] && [ "$d" != "/" ]; then
        printf '%s' "$d"
        return 0
      fi
    done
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
    if [ -x "$p" ]; then
      printf '%s' "$p"
      return 0
    fi
  done
  return 1
}

MAGICK_BIN="$(find_tool magick '/nix/store/*-imagemagick-*/bin/magick' || true)"
CONVERT_BIN="$(find_tool convert '/nix/store/*-imagemagick-*/bin/convert' || true)"
FFMPEG_BIN="$(find_tool ffmpeg '/nix/store/*-ffmpeg-*/bin/ffmpeg' || true)"
GDK_THUMB_BIN="$(find_tool gdk-pixbuf-thumbnailer '/nix/store/*-gdk-pixbuf-*/bin/gdk-pixbuf-thumbnailer' || true)"

# === Thumbnail Cache ===
thumb_path_for() {
  local img="$1"
  local meta hash
  meta="$(stat -c '%n|%Y|%s' "$img" 2>/dev/null || printf '%s' "$img")"
  hash="$(printf '%s' "$meta" | sha256sum | cut -d' ' -f1)"
  printf '%s/%s.png' "$CACHE_DIR" "$hash"
}

make_thumb() {
  local img="$1" out="$2"
  [ -s "$out" ] && return 0
  local tmp="${out}.tmp.$$"

  if [ -n "$MAGICK_BIN" ]; then
    "$MAGICK_BIN" "${img}[0]" -auto-orient -thumbnail '320x180^' -gravity center -extent 320x180 "png:${tmp}" 2>/dev/null || rm -f "$tmp"
  elif [ -n "$CONVERT_BIN" ]; then
    "$CONVERT_BIN" "${img}[0]" -auto-orient -thumbnail '320x180^' -gravity center -extent 320x180 "png:${tmp}" 2>/dev/null || rm -f "$tmp"
  elif [ -n "$FFMPEG_BIN" ]; then
    "$FFMPEG_BIN" -v error -y -i "$img" -vf "scale=320:180:force_original_aspect_ratio=increase,crop=320:180" -frames:v 1 -f image2 "$tmp" 2>/dev/null || rm -f "$tmp"
  elif [ -n "$GDK_THUMB_BIN" ]; then
    "$GDK_THUMB_BIN" -s 320 "$img" "$tmp" 2>/dev/null || rm -f "$tmp"
  fi

  if [ -s "$tmp" ]; then
    mv -f "$tmp" "$out"
  else
    rm -f "$tmp"
  fi
}

# === Wallpaper Application ===
apply_wallpaper() {
  local img="$1"
  local applied=false

  if command -v nitrogen >/dev/null 2>&1; then
    if nitrogen --head=0 --set-zoom-fill --save "$img" >/dev/null 2>&1; then
      applied=true
    fi
    if xrandr --listmonitors 2>/dev/null | grep -q "HDMI-1"; then
      nitrogen --head=1 --set-zoom-fill --save "$img" >/dev/null 2>&1 || true
    fi
  fi

  if [ "$applied" != true ] && command -v feh >/dev/null 2>&1; then
    feh --bg-fill "$img" >/dev/null 2>&1 && applied=true
  fi

  # Ensure nitrogen.cfg remembers this wallpaper directory if dirs= is empty
  local nitro_cfg="$HOME/.config/nitrogen/nitrogen.cfg"
  if [ -f "$nitro_cfg" ] && grep -q '^dirs=$' "$nitro_cfg" 2>/dev/null; then
    local wall_dir_parent
    wall_dir_parent="$(dirname "$img")"
    sed -i "s|^dirs=$|dirs=${wall_dir_parent};|" "$nitro_cfg" 2>/dev/null || true
  fi

  if [ "$applied" = true ]; then
    local use_wall="false"
    if [ -s "$SETTINGS_FILE" ]; then
      use_wall="$(jq -r '.use_wallpaper_colors // false' "$SETTINGS_FILE" 2>/dev/null || echo false)"
    fi
    if [ "$use_wall" = "true" ]; then
      setsid -f "$EWW_CFG/scripts/settings-ctl.sh" pull-wallpaper "$img" </dev/null >/dev/null 2>&1 8>&- 9>&-
    else
      notify-send -u low "Wallpaper Applied" "$(basename "$img") (DP-2 + HDMI-1)" 2>/dev/null || true
    fi
  else
    notify-send -u low "Wallpaper" "Failed to apply $(basename "$img")" 2>/dev/null || true
  fi
}

# === Scan, Cache & Launch Rofi Picker ===
if [ ! -s "$ROFI_COLORS" ]; then
  "$EWW_CFG/scripts/settings-ctl.sh" init >/dev/null 2>&1 || true
fi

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

# Generate missing thumbnails in parallel (max 4 workers, closing lock FD 9)
running=0
for img in "${IMAGES[@]}"; do
  tpath="$(thumb_path_for "$img")"
  if [ ! -s "$tpath" ]; then
    make_thumb "$img" "$tpath" </dev/null 9>&- &
    running=$((running + 1))
    if [ "$running" -ge 4 ]; then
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

# Close any open Eww popups before launching the visual picker
"$EWW_CFG/scripts/popup-toggle.sh" close >/dev/null 2>&1 || true

rofi_input() {
  local img base label tpath icon
  for img in "${IMAGES[@]}"; do
    base="$(basename "$img")"
    label="${base%.*}"
    if [ "${#label}" -gt 22 ]; then
      label="${label:0:21}…"
    fi
    tpath="$(thumb_path_for "$img")"
    if [ -s "$tpath" ]; then
      icon="$tpath"
    else
      icon="$img"
    fi
    printf '%s\0icon\x1f%s\n' "$label" "$icon"
  done
}

short_dir="${WALL_DIR/#$HOME/~}"
idx="$(
  rofi_input | rofi -dmenu -i -show-icons \
    -p "󰸉  Wallpapers" \
    -mesg "${#IMAGES[@]} images in ${short_dir}" \
    -theme "$ROFI_THEME" \
    -format 'i' 2>/dev/null || true
)"

if [ -n "$idx" ] && [ "$idx" -ge 0 ] 2>/dev/null && [ "$idx" -lt "${#IMAGES[@]}" ]; then
  apply_wallpaper "${IMAGES[$idx]}"
fi
