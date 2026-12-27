#!/usr/bin/env bash
# Fast MPRIS + mpv/yt-dlp playback & album art resolver for Arzon Quickshell.
# Always serves reliable local file:// art paths (caching remote https:// mpris:artUrl
# and missing YouTube/local thumbnails asynchronously under ~/.cache/arzon/).
set -u
export LC_NUMERIC=C
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/arzon"
THUMB_DIR="$CACHE_DIR/music-thumbs"
ART_DIR="$CACHE_DIR/art"
mkdir -p "$THUMB_DIR" "$ART_DIR"

pls="$(timeout 1.2 playerctl -l 2>/dev/null || true)"
pcount="$(printf '%s\n' "$pls" | awk 'NF{c++} END{print c+0}')"

pref=""
[ -r "$STATE_DIR/media-player" ] && IFS= read -r pref < "$STATE_DIR/media-player" || true

pl=""
if [ -n "$pref" ] && printf '%s\n' "$pls" | grep -Fxq "$pref"; then
  pl="$pref"
elif printf '%s\n' "$pls" | grep -qx 'mpv'; then
  pl='mpv'
else
  pl="$(printf '%s\n' "$pls" | awk 'NF{print; exit}')"
fi

if [ -z "$pl" ]; then
  printf '{"has_player":false}\n'
  exit 0
fi

st="$(timeout 1 playerctl -p "$pl" status 2>/dev/null || echo Stopped)"
ti="$(timeout 1 playerctl -p "$pl" metadata title 2>/dev/null | tr -d '\r\n' || echo '')"
ar="$(timeout 1 playerctl -p "$pl" metadata artist 2>/dev/null | tr -d '\r\n' || echo '')"
au="$(timeout 1 playerctl -p "$pl" metadata mpris:artUrl 2>/dev/null | tr -d '\r\n' || echo '')"
url="$(timeout 1 playerctl -p "$pl" metadata xesam:url 2>/dev/null | tr -d '\r\n' || echo '')"
pos="$(timeout 1 playerctl -p "$pl" position 2>/dev/null || echo 0)"
len_us="$(timeout 1 playerctl -p "$pl" metadata mpris:length 2>/dev/null || echo 0)"
vol_raw="$(timeout 1 playerctl -p "$pl" volume 2>/dev/null || echo '')"

muted=false
vol_pct=100
mpv_state=""
mpv_error=""
mpv_errors=0
MPV_STATE_FILE="/tmp/arzon-wl-mpv-state.json"

if [ "$pl" = 'mpv' ] && [ -s "$MPV_STATE_FILE" ]; then
  IFS=$'\t' read -r mpv_state mpv_error mpv_errors mv mm < <(
    jq -r '[.state // "", .error // "", (.consecutive_errors // 0 | tostring), (.vol // 100 | tostring), (if .muted == true then "true" else "false" end)] | @tsv' "$MPV_STATE_FILE" 2>/dev/null || true
  )
  case "${mv:-}" in ''|*[!0-9]*) ;; *) vol_pct="$mv" ;; esac
  case "${mpv_errors:-}" in ''|*[!0-9]*) mpv_errors=0 ;; esac
  [ "${mm:-}" = 'true' ] && muted=true
elif [ "$pl" = 'mpv' ] && [ -S /tmp/arzon-mpv.sock ] && command -v socat >/dev/null 2>&1; then
  mv="$(printf '{"command":["get_property","volume"]}\n' | timeout 0.4 socat - /tmp/arzon-mpv.sock 2>/dev/null | jq -r '.data // empty' 2>/dev/null || true)"
  mm="$(printf '{"command":["get_property","mute"]}\n' | timeout 0.4 socat - /tmp/arzon-mpv.sock 2>/dev/null | jq -r '.data // false' 2>/dev/null || echo false)"
  [ -n "$mv" ] && vol_pct="$(awk -v v="$mv" 'BEGIN{printf "%d", (v+0.5)}')"
  [ "$mm" = 'true' ] && muted=true
elif [ -n "$vol_raw" ]; then
  vol_pct="$(awk -v v="$vol_raw" 'BEGIN{printf "%d", (v*100+0.5)}')"
fi

decode_file_uri() {
  local raw="${1#file://}"
  raw="${raw%%\?*}"
  if [[ "$raw" == *%* ]]; then
    local decoded
    decoded="$(printf '%b' "${raw//%/\\x}" 2>/dev/null || printf '%s' "$raw")"
    printf '%s' "$decoded"
  else
    printf '%s' "$raw"
  fi
}

extract_yt_id() {
  local s="${1:-}"
  if [[ "$s" =~ [?\&]v=([A-Za-z0-9_-]{11}) ]]; then
    printf '%s' "${BASH_REMATCH[1]}"
  elif [[ "$s" =~ youtu\.be/([A-Za-z0-9_-]{11}) ]]; then
    printf '%s' "${BASH_REMATCH[1]}"
  elif [[ "$s" =~ /shorts/([A-Za-z0-9_-]{11}) ]]; then
    printf '%s' "${BASH_REMATCH[1]}"
  elif [[ "$s" =~ /vi/([A-Za-z0-9_-]{11})/ ]]; then
    printf '%s' "${BASH_REMATCH[1]}"
  fi
}

spawn_fetch_url() {
  local src_url="$1" dst_file="$2" fail_file="$3" lock_file="$4"
  [ -f "$lock_file" ] && return 0
  if [ -f "$fail_file" ]; then
    local now mtime
    now="$(date +%s)"
    mtime="$(stat -c %Y "$fail_file" 2>/dev/null || echo 0)"
    [ $((now - mtime)) -lt 60 ] && return 0
  fi
  (
    : > "$lock_file"
    trap 'rm -f "$lock_file"' EXIT
    tmp="${dst_file}.tmp.$$"
    if timeout 8 curl -fsSL --max-time 7 -L -A "Mozilla/5.0 (X11; Linux x86_64)" "$src_url" -o "$tmp" 2>/dev/null && [ -s "$tmp" ]; then
      mv -f "$tmp" "$dst_file"
      rm -f "$fail_file"
    else
      rm -f "$tmp"
      touch "$fail_file"
    fi
  ) </dev/null >/dev/null 2>&1 &
}

spawn_fetch_yt() {
  local vid="$1" dst_file="$2" fail_file="$3" lock_file="$4"
  [ -f "$lock_file" ] && return 0
  if [ -f "$fail_file" ]; then
    local now mtime
    now="$(date +%s)"
    mtime="$(stat -c %Y "$fail_file" 2>/dev/null || echo 0)"
    [ $((now - mtime)) -lt 60 ] && return 0
  fi
  (
    : > "$lock_file"
    trap 'rm -f "$lock_file"' EXIT
    tmp="${dst_file}.tmp.$$"
    if (timeout 7 curl -fsSL --max-time 6 -L -A "Mozilla/5.0" "https://i.ytimg.com/vi/${vid}/hqdefault.jpg" -o "$tmp" 2>/dev/null && [ -s "$tmp" ]) \
       || (timeout 7 curl -fsSL --max-time 6 -L -A "Mozilla/5.0" "https://i.ytimg.com/vi/${vid}/mqdefault.jpg" -o "$tmp" 2>/dev/null && [ -s "$tmp" ]); then
      mv -f "$tmp" "$dst_file"
      rm -f "$fail_file"
    else
      rm -f "$tmp"
      touch "$fail_file"
    fi
  ) </dev/null >/dev/null 2>&1 &
}

spawn_extract_local_art() {
  local media_path="$1" dst_file="$2" fail_file="$3" lock_file="$4"
  command -v ffmpeg >/dev/null 2>&1 || return 0
  [ -f "$lock_file" ] && return 0
  [ -f "$fail_file" ] && return 0
  (
    : > "$lock_file"
    trap 'rm -f "$lock_file"' EXIT
    tmp="${dst_file}.tmp.$$.jpg"
    if timeout 5 ffmpeg -loglevel error -y -i "$media_path" -an -vcodec mjpeg -frames:v 1 "$tmp" 2>/dev/null && [ -s "$tmp" ]; then
      mv -f "$tmp" "$dst_file"
    else
      rm -f "$tmp"
      touch "$fail_file"
    fi
  ) </dev/null >/dev/null 2>&1 &
}

# Resolve track_id & reliable local art URI
tid=""
vid=""
art_uri=""
art_fetching=false

# 1) Direct YouTube ID from live xesam:url (stays accurate even when mpv auto-advances in playlist)
if [ -n "$url" ]; then
  vid="$(extract_yt_id "$url")"
  [ -n "$vid" ] && tid="yt:${vid}"
fi

# 2) Active state files from media-ctl.sh (media-current-id / media-current-art)
state_id=""
state_art=""
[ -r "$STATE_DIR/media-current-id" ] && IFS= read -r state_id < "$STATE_DIR/media-current-id" || true
[ -r "$STATE_DIR/media-current-art" ] && IFS= read -r state_art < "$STATE_DIR/media-current-art" || true

if [ "$pl" = 'mpv' ] && [ -z "$tid" ] && [ -n "$state_id" ]; then
  # Only trust state_id when xesam:url is empty or matches local/same track
  if [ -z "$url" ]; then
    tid="$state_id"
  fi
fi

# 3) Library title lookup fallback for mpv when neither url nor state_id yielded an ID
if [ "$pl" = 'mpv' ] && [ -z "$tid" ] && [ -n "$ti" ] && [ -s "$STATE_DIR/music-library.json" ]; then
  matched_id="$(jq -r --arg t "$ti" '
    (.[] | select((.title // "") == $t) | .id) // empty
  ' "$STATE_DIR/music-library.json" 2>/dev/null | head -n 1 || true)"
  [ -n "$matched_id" ] && tid="$matched_id"
fi

if [ -z "$vid" ] && [[ "$tid" == yt:* ]]; then
  vid="${tid#yt:}"
fi

# 4) Resolve art from mpris:artUrl (local file or cached remote URL)
if [ -n "$au" ]; then
  case "$au" in
    file://*)
      fp="$(decode_file_uri "$au")"
      [ -s "$fp" ] && art_uri="file://${fp}"
      ;;
    /*)
      [ -s "$au" ] && art_uri="file://${au}"
      ;;
    http://*|https://*)
      key="$(printf '%s' "$au" | sha256sum | cut -c1-20)"
      dst="$ART_DIR/url-${key}.img"
      fail="$ART_DIR/url-${key}.fail"
      lock="/tmp/arzon-art-url-${key}.lock"
      if [ -s "$dst" ]; then
        art_uri="file://${dst}"
      else
        spawn_fetch_url "$au" "$dst" "$fail" "$lock"
        art_fetching=true
      fi
      ;;
  esac
fi

# 5) Resolve YouTube thumbnail from ~/.cache/arzon/music-thumbs/ (or auto-download it)
if [ -z "$art_uri" ] && [ -n "$vid" ]; then
  cand="$THUMB_DIR/${vid}.jpg"
  if [ -s "$cand" ]; then
    art_uri="file://${cand}"
  else
    fail="$ART_DIR/yt-${vid}.fail"
    lock="/tmp/arzon-art-yt-${vid}.lock"
    spawn_fetch_yt "$vid" "$cand" "$fail" "$lock"
    art_fetching=true
  fi
fi

# 6) Fallback to media-current-art when mpv track matches state_id
if [ -z "$art_uri" ] && [ "$pl" = 'mpv' ] && [ -n "$state_art" ] && [ -s "$state_art" ]; then
  if [ -z "$tid" ] || [ "$tid" = "$state_id" ]; then
    art_uri="file://${state_art}"
  fi
fi

# 7) Local audio file embedded cover art fallback for mpv
if [ -z "$art_uri" ] && [ "$pl" = 'mpv' ] && [ -n "$url" ]; then
  local_fp=""
  case "$url" in
    file://*) local_fp="$(decode_file_uri "$url")" ;;
    /*)       local_fp="$url" ;;
  esac
  if [ -n "$local_fp" ] && [ -f "$local_fp" ]; then
    key="$(printf '%s' "$local_fp" | sha256sum | cut -c1-20)"
    dst="$ART_DIR/local-${key}.jpg"
    fail="$ART_DIR/local-${key}.noart"
    lock="/tmp/arzon-art-local-${key}.lock"
    if [ -s "$dst" ]; then
      art_uri="file://${dst}"
    elif [ ! -f "$fail" ]; then
      spawn_extract_local_art "$local_fp" "$dst" "$fail" "$lock"
      art_fetching=true
    fi
  fi
fi

jq -cn \
  --arg pl "$pl" \
  --arg st "$st" \
  --arg ti "$ti" \
  --arg ar "$ar" \
  --arg au "$art_uri" \
  --arg tid "$tid" \
  --arg ms "$mpv_state" \
  --arg me "$mpv_error" \
  --argjson mec "$mpv_errors" \
  --argjson pc "$pcount" \
  --arg pos "$pos" \
  --arg len "$len_us" \
  --argjson vp "$vol_pct" \
  --argjson mu "$muted" \
  --argjson af "$art_fetching" '
  ($pos | tonumber? // 0 | floor) as $p |
  ($len | tonumber? // 0 | . / 1000000 | floor) as $d |
  {
    has_player: true,
    player: $pl,
    player_count: $pc,
    status: $st,
    title: (if ($ti | length) > 0 then $ti else "Unknown track" end),
    artist: $ar,
    art: $au,
    art_fetching: $af,
    track_id: $tid,
    mpv_state: $ms,
    mpv_error: $me,
    mpv_errors: $mec,
    pos: $p,
    dur: $d,
    vol: $vp,
    muted: $mu
  }'
