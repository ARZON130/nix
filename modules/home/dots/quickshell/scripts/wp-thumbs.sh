#!/usr/bin/env bash
# Disk-backed thumbnail scanner & low-priority async warmer for Arzon Quickshell Wallpaper Picker.
# Stores deterministic 480px WebP thumbnails in ~/.cache/arzon/wp-thumbs/ keyed by sha256(path|size|mtime)
# so edited/replaced wallpapers invalidate automatically and orphaned thumbs are pruned safely.
# Usage:
#   wp-thumbs.sh scan <wallpapers_dir>   -> prints JSON array [{path, name, ext, dims, thumb}]
#   wp-thumbs.sh warm <wallpapers_dir>   -> generates missing thumbs with nice -n 19 & prunes orphans
set -u
export LC_ALL=C
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

CMD="${1:-scan}"
WALL_DIR="${2:-$HOME/Pictures/Wallpapers}"
THUMB_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/arzon/wp-thumbs"
DIMS_CACHE="/tmp/arzon-qs-wp-dims.tsv"
LOCK_FILE="/tmp/arzon-wp-thumbs.lock"
GAMEMODE_FLAG="/tmp/arzon-gamemode-active"
THUMB_WIDTH=480

mkdir -p "$THUMB_DIR"

thumb_key_for() {
  local p="$1" st key
  st="$(stat -c '%s|%Y' "$p" 2>/dev/null || echo '0|0')"
  key="$(printf '%s|%s' "$p" "$st" | sha256sum | cut -c1-16)"
  printf '%s' "$key"
}

detect_encoder() {
  if command -v ffmpeg >/dev/null 2>&1; then
    if ffmpeg -hide_banner -encoders 2>/dev/null | grep -q 'libwebp'; then
      printf 'ffmpeg-webp'
      return 0
    fi
    printf 'ffmpeg-jpg'
    return 0
  fi
  if command -v magick >/dev/null 2>&1; then
    printf 'magick-webp'
    return 0
  fi
  if command -v vipsthumbnail >/dev/null 2>&1; then
    printf 'vips-webp'
    return 0
  fi
  printf 'none'
}

generate_one_thumb() {
  local src="$1" dst="$2" enc="$3" tmp
  tmp="${dst}.tmp.$$"
  case "$enc" in
    ffmpeg-webp)
      nice -n 19 ffmpeg -hide_banner -loglevel error -nostdin -y \
        -i "$src" \
        -vf "scale='min(${THUMB_WIDTH},iw)':-2:flags=lanczos" \
        -frames:v 1 -c:v libwebp -quality 82 -compression_level 3 \
        -f webp "$tmp" </dev/null >/dev/null 2>&1
      ;;
    ffmpeg-jpg)
      nice -n 19 ffmpeg -hide_banner -loglevel error -nostdin -y \
        -i "$src" \
        -vf "scale='min(${THUMB_WIDTH},iw)':-2:flags=lanczos" \
        -frames:v 1 -q:v 4 \
        -f mjpeg "$tmp" </dev/null >/dev/null 2>&1
      ;;
    magick-webp)
      nice -n 19 magick "$src"[0] -auto-orient -thumbnail "${THUMB_WIDTH}x>" -quality 82 "webp:${tmp}" </dev/null >/dev/null 2>&1
      ;;
    vips-webp)
      nice -n 19 vipsthumbnail "$src" --size "${THUMB_WIDTH}x" -o "${tmp}[Q=82]" </dev/null >/dev/null 2>&1
      ;;
    *)
      return 1
      ;;
  esac
  if [ -s "$tmp" ]; then
    mv -f "$tmp" "$dst"
    return 0
  fi
  rm -f "$tmp"
  return 1
}

if [ ! -d "$WALL_DIR" ]; then
  if [ "$CMD" = "scan" ]; then
    printf '[]\n'
  else
    printf 'GENERATED=0\n'
  fi
  exit 0
fi

case "$CMD" in
  scan)
    touch "$DIMS_CACHE" 2>/dev/null || true
    has_ffp=0
    command -v ffprobe >/dev/null 2>&1 && has_ffp=1
    tmp_dims="${DIMS_CACHE}.tmp.$$"
    : > "$tmp_dims"

    find "$WALL_DIR" -maxdepth 2 -type f \( \
      -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' \
      -o -iname '*.webp' -o -iname '*.avif' -o -iname '*.bmp' \
    \) | sort | while IFS= read -r p; do
      [ -r "$p" ] || continue
      dims="$(awk -F'\t' -v k="$p" '$1==k {print $2; exit}' "$DIMS_CACHE" 2>/dev/null || true)"
      if [ -z "$dims" ] && [ "$has_ffp" = '1' ]; then
        dims="$(timeout 1 ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=s=x:p=0 "$p" 2>/dev/null | head -n 1 || true)"
        case "$dims" in [0-9]*x[0-9]*) ;; *) dims='' ;; esac
      fi
      [ -n "$dims" ] && printf '%s\t%s\n' "$p" "$dims" >> "$tmp_dims"

      key="$(thumb_key_for "$p")"
      thumb=""
      if [ -s "${THUMB_DIR}/${key}.webp" ]; then
        thumb="${THUMB_DIR}/${key}.webp"
      elif [ -s "${THUMB_DIR}/${key}.jpg" ]; then
        thumb="${THUMB_DIR}/${key}.jpg"
      fi
      printf '%s\t%s\t%s\n' "$p" "$dims" "$thumb"
    done | jq -R -s '
      split("\n")
      | map(select(length > 0))
      | map(split("\t") | {
          path: .[0],
          name: (.[0] | split("/") | last | sub("\\.[^.]+$"; "")),
          ext: (.[0] | split(".") | last | ascii_upcase),
          dims: ((.[1] // "") | gsub("x"; "×")),
          thumb: (.[2] // "")
        })
    '
    mv -f "$tmp_dims" "$DIMS_CACHE" 2>/dev/null || rm -f "$tmp_dims"
    ;;

  warm)
    if command -v flock >/dev/null 2>&1; then
      exec 9>"$LOCK_FILE"
      flock -n 9 || { printf 'GENERATED=0\n'; exit 0; }
    fi

    # Respect Game Mode immediately
    if [ -f "$GAMEMODE_FLAG" ]; then
      printf 'GENERATED=0\nABORTED=gamemode\n'
      exit 0
    fi

    enc="$(detect_encoder)"
    if [ "$enc" = "none" ]; then
      printf 'GENERATED=0\n'
      exit 0
    fi
    ext="webp"
    [ "$enc" = "ffmpeg-jpg" ] && ext="jpg"

    valid_list="$(mktemp "${THUMB_DIR}/.valid.XXXXXX")"
    trap 'rm -f "$valid_list" "${THUMB_DIR}"/*.tmp.* 2>/dev/null || true' EXIT

    generated=0
    aborted=false

    while IFS= read -r p; do
      [ -r "$p" ] || continue
      if [ -f "$GAMEMODE_FLAG" ]; then
        aborted=true
        break
      fi
      key="$(thumb_key_for "$p")"
      dst="${THUMB_DIR}/${key}.${ext}"
      printf '%s\n' "$(basename "$dst")" >> "$valid_list"
      if [ ! -s "$dst" ]; then
        if generate_one_thumb "$p" "$dst" "$enc"; then
          generated=$((generated + 1))
        fi
      fi
    done < <(find "$WALL_DIR" -maxdepth 2 -type f \( \
      -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' \
      -o -iname '*.webp' -o -iname '*.avif' -o -iname '*.bmp' \
    \) | sort)

    # Prune orphaned thumbnails strictly inside ~/.cache/arzon/wp-thumbs/ only after a full non-aborted pass
    if [ "$aborted" = false ] && [ -s "$valid_list" ]; then
      for existing in "$THUMB_DIR"/*.webp "$THUMB_DIR"/*.jpg; do
        [ -e "$existing" ] || continue
        base="$(basename "$existing")"
        if ! grep -qxF "$base" "$valid_list" 2>/dev/null; then
          rm -f "$existing"
        fi
      done
    fi

    printf 'GENERATED=%d\n' "$generated"
    if [ "$aborted" = true ]; then
      printf 'ABORTED=gamemode\n'
    fi
    ;;

  *)
    printf 'Usage: %s {scan|warm} [wallpapers_dir]\n' "$0" >&2
    exit 1
    ;;
esac
