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

MPV_STATE_FILE="/tmp/arzon-wl-mpv-state.json"
MPV_PID_FILE="/tmp/arzon-wl-mpv.pid"
MPV_SOCK="/tmp/arzon-mpv.sock"

mpv_starting_or_alive() {
  local pid=""
  if [ -r "$MPV_PID_FILE" ]; then
    IFS= read -r pid < "$MPV_PID_FILE" || pid=""
    [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null && return 0
  fi
  if [ -S "$MPV_SOCK" ] && pgrep -f "input-ipc-server=${MPV_SOCK}" >/dev/null 2>&1; then
    return 0
  fi
  if [ -s "$MPV_STATE_FILE" ]; then
    local now mtime st_v
    now="$(date +%s)"
    mtime="$(stat -c %Y "$MPV_STATE_FILE" 2>/dev/null || echo 0)"
    if [ $((now - mtime)) -le 8 ]; then
      st_v="$(jq -r '.state // ""' "$MPV_STATE_FILE" 2>/dev/null || true)"
      [ "$st_v" = "loading" ] && return 0
    fi
  fi
  return 1
}

mpv_boot_fallback=false
pl=""
if [ -n "$pref" ] && printf '%s\n' "$pls" | grep -Fxq "$pref"; then
  pl="$pref"
elif printf '%s\n' "$pls" | grep -qx 'mpv'; then
  pl='mpv'
elif { [ -z "$pref" ] || [ "$pref" = 'mpv' ]; } && mpv_starting_or_alive; then
  pl='mpv'
  mpv_boot_fallback=true
  [ "$pcount" -eq 0 ] && pcount=1
else
  pl="$(printf '%s\n' "$pls" | awk 'NF{print; exit}')"
fi

if [ -z "$pl" ]; then
  printf '{"has_player":false}\n'
  exit 0
fi

st="Stopped"
ti=""
ar=""
au=""
url=""
pos="0"
len_us="0"
vol_raw=""

if [ "$mpv_boot_fallback" = true ]; then
  st="Playing"
else
  # Single playerctl D-Bus roundtrip instead of 8 sequential process spawns (~10ms vs ~117ms)
  meta_line="$(timeout 1 playerctl -p "$pl" metadata --format $'{{status}}\x1f{{title}}\x1f{{artist}}\x1f{{mpris:artUrl}}\x1f{{xesam:url}}\x1f{{position}}\x1f{{mpris:length}}\x1f{{volume}}' 2>/dev/null | head -n 1 | tr -d '\r' || true)"
  if [ -n "$meta_line" ]; then
    IFS=$'\x1f' read -r st ti ar au url pos_us len_us vol_raw <<< "$meta_line"
    [ -z "$st" ] && st="Stopped"
    case "${pos_us:-}" in
      ''|*[!0-9]*)
        pos="$(timeout 0.8 playerctl -p "$pl" position 2>/dev/null || echo 0)"
        ;;
      *)
        pos="$(( pos_us / 1000000 ))"
        ;;
    esac
    [ -z "$len_us" ] && len_us="0"
  else
    st="$(timeout 0.8 playerctl -p "$pl" status 2>/dev/null || echo Stopped)"
  fi
fi

muted=false
vol_pct=100
mpv_state=""
mpv_error=""
mpv_errors=0
mpv_url=""
mpv_dur=0
mpv_is_hls=false

if [ "$pl" = 'mpv' ] && [ -s "$MPV_STATE_FILE" ]; then
  IFS=$'\x1f' read -r mpv_state mpv_error mpv_errors mv mm mpv_url mdur mhls < <(
    jq -r '[.state // "", .error // "", (.consecutive_errors // 0 | tostring), (.vol // 100 | tostring), (if .muted == true then "true" else "false" end), (.url // ""), (.dur // 0 | tostring), (if .is_hls == true then "true" else "false" end)] | join("\u001f")' "$MPV_STATE_FILE" 2>/dev/null || true
  )
  case "${mv:-}" in ''|*[!0-9]*) ;; *) vol_pct="$mv" ;; esac
  case "${mpv_errors:-}" in ''|*[!0-9]*) mpv_errors=0 ;; esac
  case "${mdur:-}" in ''|*[!0-9]*) mpv_dur=0 ;; *) mpv_dur="$mdur" ;; esac
  [ "${mm:-}" = 'true' ] && muted=true
  [ "${mhls:-}" = 'true' ] && mpv_is_hls=true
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

# 1) Direct YouTube ID from live xesam:url or mpv-guard state URL (stays accurate on auto-advance & loading)
live_url="$url"
[ -z "$live_url" ] && [ "$pl" = 'mpv' ] && live_url="$mpv_url"
if [ -n "$live_url" ]; then
  vid="$(extract_yt_id "$live_url")"
  [ -n "$vid" ] && tid="yt:${vid}"
fi

# 2) Active state files from media-ctl.sh (media-current-id / media-current-art)
state_id=""
state_art=""
[ -r "$STATE_DIR/media-current-id" ] && IFS= read -r state_id < "$STATE_DIR/media-current-id" || true
[ -r "$STATE_DIR/media-current-art" ] && IFS= read -r state_art < "$STATE_DIR/media-current-art" || true

# Sync media-current-id whenever mpv auto-advances to a new track so library-json stays accurate
if [ "$pl" = 'mpv' ] && [ -n "$tid" ] && [ "$tid" != "$state_id" ]; then
  tmp_cid="${STATE_DIR}/media-current-id.tmp.$$"
  printf '%s\n' "$tid" > "$tmp_cid" 2>/dev/null && mv -f "$tmp_cid" "$STATE_DIR/media-current-id" 2>/dev/null || rm -f "$tmp_cid"
  state_id="$tid"
fi

if [ "$pl" = 'mpv' ] && [ -z "$tid" ] && [ -n "$state_id" ]; then
  if [ -z "$live_url" ]; then
    tid="$state_id"
  fi
fi

# 3) Library title lookup fallback for mpv when neither url nor state_id yielded an ID
if [ "$pl" = 'mpv' ] && [ -z "$tid" ] && [ -n "$ti" ] && [ -s "$STATE_DIR/music-library.json" ]; then
  matched_id="$(jq -r --arg t "$ti" '
    ((.tracks // [])[] | select((.title // "") == $t) | .id) // empty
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

# Safety net for HLS fallback streams whose FFmpeg duration inflates during playback/seek:
# prefer fixed duration from music-library.json / search cache when available, or clamp to mpv-guard's initial pinned duration.
fixed_dur=0
if [ "$pl" = 'mpv' ] && [ "$mpv_is_hls" = true ]; then
  if [ -n "$tid" ] && [ -s "$STATE_DIR/music-library.json" ]; then
    fixed_dur="$(jq -r --arg id "$tid" '
      ((.tracks // [])[] | select(.id == $id) | (.duration // 0 | tonumber? // 0 | floor))
    ' "$STATE_DIR/music-library.json" 2>/dev/null | head -n 1 || echo 0)"
    case "${fixed_dur:-}" in ''|*[!0-9]*) fixed_dur=0 ;; esac
  fi
  if [ "$fixed_dur" -le 0 ] && [ -n "$tid" ] && [ -s "/tmp/arzon-wl-music-search.json" ]; then
    fixed_dur="$(jq -r --arg id "$tid" '
      (.[] | select(.id == $id) | (.duration // 0 | tonumber? // 0 | floor))
    ' "/tmp/arzon-wl-music-search.json" 2>/dev/null | head -n 1 || echo 0)"
    case "${fixed_dur:-}" in ''|*[!0-9]*) fixed_dur=0 ;; esac
  fi
  if [ "$fixed_dur" -le 0 ] && [ "$mpv_dur" -gt 0 ]; then
    fixed_dur="$mpv_dur"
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
  --argjson fdur "$fixed_dur" \
  --argjson hls "$mpv_is_hls" \
  --argjson vp "$vol_pct" \
  --argjson mu "$muted" \
  --argjson af "$art_fetching" '
  ($pos | tonumber? // 0 | floor) as $p |
  ($len | tonumber? // 0 | . / 1000000 | floor) as $raw_d |
  (if ($hls and $fdur > 0) then $fdur
   elif ($raw_d > 0) then $raw_d
   else $fdur end) as $d |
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
