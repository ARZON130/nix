#!/usr/bin/env bash
# Disk-backed thumbnail scanner & low-priority async warmer for Arzon Quickshell Wallpaper Picker.
# Stores deterministic 480px WebP thumbnails in ~/.cache/arzon/wp-thumbs/ keyed by sha256(path|size|mtime)
# alongside a lightweight hue/saturation/mtime TSV cache so edited/replaced wallpapers invalidate
# automatically and orphaned thumbs + metadata entries are pruned safely.
# Usage:
#   wp-thumbs.sh scan <wallpapers_dir>   -> prints JSON array [{path, name, ext, dims, width, height, thumb, hue, sat, mtime}]
#   wp-thumbs.sh warm <wallpapers_dir>   -> generates missing thumbs & color meta with nice -n 19 & prunes orphans
set -u
export LC_ALL=C
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

CMD="${1:-scan}"
WALL_DIR="${2:-$HOME/Pictures/Wallpapers}"
THUMB_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/arzon/wp-thumbs"
DIMS_CACHE="/tmp/arzon-qs-wp-dims.tsv"
META_CACHE="${THUMB_DIR}/meta.tsv"
LOCK_FILE="/tmp/arzon-wp-thumbs.lock"
GAMEMODE_FLAG="/tmp/arzon-gamemode-active"
THUMB_WIDTH=480

mkdir -p "$THUMB_DIR"

thumb_key_for_stat() {
  local p="$1" st="$2"
  printf '%s|%s' "$p" "$st" | sha256sum | cut -c1-16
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

# Extract dominant HSL hue bucket (0..11 = 12x30° slices, 99 = low-saturation neutral/mono)
# and saturation (0..100) from an 8x8 area-averaged RGB24 sample of the 480px thumbnail.
# Uses a saturation-weighted 12-bucket histogram so vivid accents aren't washed out to gray.
extract_color_meta() {
  local img="$1" res=""
  if command -v ffmpeg >/dev/null 2>&1 && command -v od >/dev/null 2>&1 && command -v awk >/dev/null 2>&1; then
    res="$(
      nice -n 19 ffmpeg -hide_banner -loglevel error -nostdin \
        -i "$img" -vf "scale=8:8:flags=area" -frames:v 1 -f rawvideo -pix_fmt rgb24 - </dev/null 2>/dev/null \
      | od -An -tu1 -v 2>/dev/null \
      | awk '
        BEGIN {
          n = 0
        }
        {
          for (i = 1; i <= NF; i++) {
            vals[n++] = $i + 0
          }
        }
        END {
          px = int(n / 3)
          if (px <= 0) {
            printf "-1\t0"
            exit 0
          }
          sat_sum = 0.0
          chrom_cnt = 0
          for (b = 0; b < 12; b++) {
            hist[b] = 0.0
            bsat[b] = 0.0
            bcnt[b] = 0
          }
          for (p = 0; p < px; p++) {
            r = vals[p * 3] / 255.0
            g = vals[p * 3 + 1] / 255.0
            b = vals[p * 3 + 2] / 255.0

            mx = r; if (g > mx) mx = g; if (b > mx) mx = b
            mn = r; if (g < mn) mn = g; if (b < mn) mn = b
            d = mx - mn
            l = (mx + mn) * 0.5

            if (d <= 0.0001) {
              s = 0.0
            } else {
              denom = 1.0 - ((2.0 * l - 1.0) >= 0 ? (2.0 * l - 1.0) : -(2.0 * l - 1.0))
              s = (denom > 0.0001) ? (d / denom) : 0.0
              if (s > 1.0) s = 1.0
            }

            sat_sum += s

            # Chromatic pixel threshold (ignore near-gray / crushed black / blown white)
            if (s >= 0.14 && l > 0.05 && l < 0.95 && d > 0.0001) {
              if (mx == r) {
                h = ((g - b) / d)
                if (g < b) h += 6.0
              } else if (mx == g) {
                h = ((b - r) / d) + 2.0
              } else {
                h = ((r - g) / d) + 4.0
              }
              deg = h * 60.0
              if (deg < 0.0) deg += 360.0
              bucket = int(((deg + 15.0) % 360.0) / 30.0)
              if (bucket < 0) bucket = 0
              if (bucket > 11) bucket = 11

              dl = (2.0 * l - 1.0)
              if (dl < 0.0) dl = -dl
              w = s * (1.0 - dl * 0.45)
              hist[bucket] += w
              bsat[bucket] += s
              bcnt[bucket]++
              chrom_cnt++
            }
          }

          avg_sat = int((sat_sum / px) * 100.0 + 0.5)
          if (avg_sat < 0) avg_sat = 0
          if (avg_sat > 100) avg_sat = 100

          best_b = -1
          best_w = 0.0
          for (b = 0; b < 12; b++) {
            if (hist[b] > best_w) {
              best_w = hist[b]
              best_b = b
            }
          }

          if (best_b < 0 || avg_sat < 14 || chrom_cnt < 4) {
            printf "99\t%d", avg_sat
          } else {
            dom_sat = int((bsat[best_b] / bcnt[best_b]) * 100.0 + 0.5)
            out_sat = (dom_sat > avg_sat) ? int((avg_sat * 0.55 + dom_sat * 0.45) + 0.5) : avg_sat
            if (out_sat < 0) out_sat = 0
            if (out_sat > 100) out_sat = 100
            printf "%d\t%d", best_b, out_sat
          }
        }
      '
    )"
  fi
  if [ -n "$res" ]; then
    printf '%s' "$res"
    return 0
  fi
  printf '%s\t%s' "-1" "0"
  return 1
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
    PY_BIN="$(command -v arzon-python-gtk3 2>/dev/null || command -v python3 2>/dev/null || true)"
    if [ -n "$PY_BIN" ]; then
      "$PY_BIN" - "$WALL_DIR" "$THUMB_DIR" "$DIMS_CACHE" "$META_CACHE" <<'PY'
import hashlib, json, os, shutil, subprocess, sys

wall_dir, thumb_dir, dims_cache, meta_cache = sys.argv[1:5]
exts = {".png", ".jpg", ".jpeg", ".webp", ".avif", ".bmp"}

dims_map = {}
try:
    with open(dims_cache, "r", encoding="utf-8", errors="replace") as f:
        for line in f:
            parts = line.rstrip("\r\n").split("\t")
            if len(parts) >= 2 and parts[0] and parts[1]:
                dims_map[parts[0]] = parts[1]
except OSError:
    pass

meta_hue = {}
meta_sat = {}
try:
    with open(meta_cache, "r", encoding="utf-8", errors="replace") as f:
        for line in f:
            parts = line.rstrip("\r\n").split("\t")
            if len(parts) >= 3 and parts[0]:
                try:
                    h = int(parts[1])
                    if h == -1 or (0 <= h <= 11) or h == 99:
                        meta_hue[parts[0]] = h
                        try:
                            meta_sat[parts[0]] = max(0, min(100, int(parts[2])))
                        except ValueError:
                            meta_sat[parts[0]] = 0
                except ValueError:
                    pass
except OSError:
    pass

paths = []
try:
    for entry in os.scandir(wall_dir):
        if entry.is_file(follow_symlinks=False):
            if os.path.splitext(entry.name)[1].lower() in exts:
                paths.append(entry.path)
        elif entry.is_dir(follow_symlinks=False):
            try:
                for sub in os.scandir(entry.path):
                    if sub.is_file(follow_symlinks=False) and os.path.splitext(sub.name)[1].lower() in exts:
                        paths.append(sub.path)
            except OSError:
                pass
except OSError:
    pass

paths.sort()
ffprobe_bin = shutil.which("ffprobe")
out = []
new_dims_lines = []

for p in paths:
    if not os.access(p, os.R_OK):
        continue
    try:
        st = os.stat(p)
        size, mtime = st.st_size, int(st.st_mtime)
    except OSError:
        size, mtime = 0, 0

    dims = dims_map.get(p, "")
    if not dims and ffprobe_bin:
        try:
            r = subprocess.run(
                [ffprobe_bin, "-v", "error", "-select_streams", "v:0",
                 "-show_entries", "stream=width,height", "-of", "csv=s=x:p=0", p],
                capture_output=True, text=True, timeout=1.0, check=False,
            )
            cand = (r.stdout.splitlines()[0].strip() if r.stdout else "")
            wh_parts = cand.split("x")
            if len(wh_parts) == 2 and wh_parts[0].isdigit() and wh_parts[1].isdigit():
                dims = cand
        except Exception:
            pass
    if dims:
        new_dims_lines.append(f"{p}\t{dims}\n")

    key = hashlib.sha256(f"{p}|{size}|{mtime}".encode("utf-8", "surrogateescape")).hexdigest()[:16]
    thumb = ""
    cand_webp = os.path.join(thumb_dir, f"{key}.webp")
    cand_jpg = os.path.join(thumb_dir, f"{key}.jpg")
    if os.path.isfile(cand_webp) and os.path.getsize(cand_webp) > 0:
        thumb = cand_webp
    elif os.path.isfile(cand_jpg) and os.path.getsize(cand_jpg) > 0:
        thumb = cand_jpg

    base = os.path.basename(p)
    stem, dot_ext = os.path.splitext(base)
    ext_upper = dot_ext.lstrip(".").upper()
    w, h = 0, 0
    if "x" in dims:
        wp, hp = dims.split("x", 1)
        if wp.isdigit() and hp.isdigit():
            w, h = int(wp), int(hp)

    out.append({
        "path": p,
        "name": stem,
        "ext": ext_upper,
        "dims": dims.replace("x", "\u00d7"),
        "width": w,
        "height": h,
        "thumb": thumb,
        "hue": meta_hue.get(key, -1),
        "sat": meta_sat.get(key, 0),
        "mtime": mtime,
    })

tmp_dims = f"{dims_cache}.tmp.{os.getpid()}"
try:
    with open(tmp_dims, "w", encoding="utf-8") as f:
        f.writelines(new_dims_lines)
    os.replace(tmp_dims, dims_cache)
except OSError:
    try:
        os.unlink(tmp_dims)
    except OSError:
        pass

print(json.dumps(out, ensure_ascii=False, separators=(",", ":")))
PY
      exit 0
    fi

    touch "$DIMS_CACHE" 2>/dev/null || true
    touch "$META_CACHE" 2>/dev/null || true
    has_ffp=0
    command -v ffprobe >/dev/null 2>&1 && has_ffp=1

    declare -A DIMS_MAP=()
    if [ -s "$DIMS_CACHE" ]; then
      while IFS=$'\t' read -r dp dd _; do
        [ -n "$dp" ] && [ -n "$dd" ] && DIMS_MAP["$dp"]="$dd"
      done < "$DIMS_CACHE"
    fi

    declare -A META_HUE=()
    declare -A META_SAT=()
    if [ -s "$META_CACHE" ]; then
      while IFS=$'\t' read -r mk mh ms _mm; do
        [ -n "$mk" ] || continue
        case "$mh" in -1|[0-9]|1[01]|99) ;; *) continue ;; esac
        case "$ms" in [0-9]*) ;; *) ms=0 ;; esac
        META_HUE["$mk"]="$mh"
        META_SAT["$mk"]="$ms"
      done < "$META_CACHE"
    fi

    tmp_dims="${DIMS_CACHE}.tmp.$$"
    : > "$tmp_dims"

    find "$WALL_DIR" -maxdepth 2 -type f \( \
      -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' \
      -o -iname '*.webp' -o -iname '*.avif' -o -iname '*.bmp' \
    \) | sort | while IFS= read -r p; do
      [ -r "$p" ] || continue
      dims="${DIMS_MAP[$p]:-}"
      if [ -z "$dims" ] && [ "$has_ffp" = '1' ]; then
        dims="$(timeout 1 ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=s=x:p=0 "$p" 2>/dev/null | head -n 1 || true)"
        case "$dims" in [0-9]*x[0-9]*) ;; *) dims='' ;; esac
      fi
      [ -n "$dims" ] && printf '%s\t%s\n' "$p" "$dims" >> "$tmp_dims"

      st="$(stat -c '%s|%Y' "$p" 2>/dev/null || echo '0|0')"
      mtime="${st##*|}"
      case "$mtime" in [0-9]*) ;; *) mtime=0 ;; esac
      key="$(thumb_key_for_stat "$p" "$st")"

      thumb=""
      if [ -s "${THUMB_DIR}/${key}.webp" ]; then
        thumb="${THUMB_DIR}/${key}.webp"
      elif [ -s "${THUMB_DIR}/${key}.jpg" ]; then
        thumb="${THUMB_DIR}/${key}.jpg"
      fi

      hue="${META_HUE[$key]:--1}"
      sat="${META_SAT[$key]:-0}"
      printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$p" "$dims" "$thumb" "$hue" "$sat" "$mtime"
    done | jq -R -s '
      split("\n")
      | map(select(length > 0))
      | map(
          split("\t")
          | (.[1] // "") as $rawDims
          | ($rawDims | split("x")) as $wh
          | {
              path: .[0],
              name: (.[0] | split("/") | last | sub("\\.[^.]+$"; "")),
              ext: (.[0] | split(".") | last | ascii_upcase),
              dims: ($rawDims | gsub("x"; "×")),
              width: (if ($wh | length) == 2 then ($wh[0] | tonumber? // 0) else 0 end),
              height: (if ($wh | length) == 2 then ($wh[1] | tonumber? // 0) else 0 end),
              thumb: (.[2] // ""),
              hue: ((.[3] // "-1") | tonumber? // -1),
              sat: ((.[4] // "0") | tonumber? // 0),
              mtime: ((.[5] // "0") | tonumber? // 0)
            }
        )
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

    declare -A META_LINE=()
    if [ -s "$META_CACHE" ]; then
      while IFS=$'\t' read -r mk mh ms mm; do
        [ -n "$mk" ] || continue
        case "$mh" in [0-9]|1[01]|99) ;; *) continue ;; esac
        case "$ms" in [0-9]*) ;; *) ms=0 ;; esac
        case "$mm" in [0-9]*) ;; *) mm=0 ;; esac
        META_LINE["$mk"]="${mk}"$'\t'"${mh}"$'\t'"${ms}"$'\t'"${mm}"
      done < "$META_CACHE"
    fi

    valid_list="$(mktemp "${THUMB_DIR}/.valid.XXXXXX")"
    valid_meta="$(mktemp "${THUMB_DIR}/.meta.XXXXXX")"
    trap 'rm -f "$valid_list" "$valid_meta" "${THUMB_DIR}"/*.tmp.* 2>/dev/null || true' EXIT

    generated=0
    meta_generated=0
    aborted=false

    while IFS= read -r p; do
      [ -r "$p" ] || continue
      if [ -f "$GAMEMODE_FLAG" ]; then
        aborted=true
        break
      fi
      st="$(stat -c '%s|%Y' "$p" 2>/dev/null || echo '0|0')"
      mtime="${st##*|}"
      case "$mtime" in [0-9]*) ;; *) mtime=0 ;; esac
      key="$(thumb_key_for_stat "$p" "$st")"
      dst="${THUMB_DIR}/${key}.${ext}"
      printf '%s\n' "$(basename "$dst")" >> "$valid_list"
      if [ ! -s "$dst" ]; then
        if generate_one_thumb "$p" "$dst" "$enc"; then
          generated=$((generated + 1))
        fi
      fi

      if [ -z "${META_LINE[$key]:-}" ]; then
        src_for_color="$p"
        [ -s "$dst" ] && src_for_color="$dst"
        cm="$(extract_color_meta "$src_for_color" || true)"
        ch="${cm%%$'\t'*}"
        cs="${cm#*$'\t'}"
        case "$ch" in [0-9]|1[01]|99)
          case "$cs" in [0-9]*) ;; *) cs=0 ;; esac
          META_LINE["$key"]="${key}"$'\t'"${ch}"$'\t'"${cs}"$'\t'"${mtime}"
          meta_generated=$((meta_generated + 1))
          ;;
        esac
      fi

      if [ -n "${META_LINE[$key]:-}" ]; then
        printf '%s\n' "${META_LINE[$key]}" >> "$valid_meta"
      fi
    done < <(find "$WALL_DIR" -maxdepth 2 -type f \( \
      -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' \
      -o -iname '*.webp' -o -iname '*.avif' -o -iname '*.bmp' \
    \) | sort)

    # Prune orphaned thumbnails & metadata strictly inside ~/.cache/arzon/wp-thumbs/ only after a full non-aborted pass
    if [ "$aborted" = false ] && [ -s "$valid_list" ]; then
      for existing in "$THUMB_DIR"/*.webp "$THUMB_DIR"/*.jpg; do
        [ -e "$existing" ] || continue
        base="$(basename "$existing")"
        if ! grep -qxF "$base" "$valid_list" 2>/dev/null; then
          rm -f "$existing"
        fi
      done
      mv -f "$valid_meta" "$META_CACHE" 2>/dev/null || true
    elif [ "$meta_generated" -gt 0 ]; then
      # Interrupted by Game Mode: preserve partial progress without pruning existing cache entries
      tmp_merge="${META_CACHE}.tmp.$$"
      : > "$tmp_merge"
      for k in "${!META_LINE[@]}"; do
        printf '%s\n' "${META_LINE[$k]}" >> "$tmp_merge"
      done
      mv -f "$tmp_merge" "$META_CACHE" 2>/dev/null || rm -f "$tmp_merge"
    fi

    total_gen=$((generated + meta_generated))
    printf 'GENERATED=%d\nMETA_GENERATED=%d\n' "$total_gen" "$meta_generated"
    if [ "$aborted" = true ]; then
      printf 'ABORTED=gamemode\n'
    fi
    ;;

  *)
    printf 'Usage: %s {scan|warm} [wallpapers_dir]\n' "$0" >&2
    exit 1
    ;;
esac
