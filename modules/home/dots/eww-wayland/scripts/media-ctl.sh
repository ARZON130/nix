#!/usr/bin/env bash
# Async media controller for arzon-media:
# - MPRIS player selector & playback controls (mpv, firefox, kdeconnect, etc.)
# - Inline YouTube Music search (yt-dlp ytsearch8)
# - Liked Music sync (yt-dlp + Firefox cookies copied to /tmp to avoid DB lock) + ~/Music fallback
# - Async square-cropped 160x160 local cover cache (~/.cache/arzon/music-thumbs/)
# - Background mpv playback (--no-video + mpv-mpris + IPC socket for queue/shuffle/next)
set -u
export LC_NUMERIC=C
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EWW_CFG="${ARZON_EWW_WL_CFG:-$HOME/.config/eww-wayland}"
[ -d "$EWW_CFG" ] || EWW_CFG="$(cd "$SCRIPT_DIR/.." && pwd)"

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
THUMB_CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/arzon/music-thumbs"
PLAYER_FILE="$STATE_DIR/media-player"
CURRENT_ART_FILE="$STATE_DIR/media-current-art"
PLAYLIST_FILE="$STATE_DIR/current-playlist.m3u"
LIB_FILE="$STATE_DIR/music-library.json"
FAV_FILE="$STATE_DIR/music-favorites.json"
SEARCH_FILE="/tmp/arzon-wl-music-search.json"
FILTER_FILE="/tmp/arzon-wl-music-filter"
STATUS_FILE="/tmp/arzon-wl-music-status"
BUSY_FILE="/tmp/arzon-wl-music-busy"
PREFETCH_LOCK="/tmp/arzon-wl-thumb-prefetch.lock"
PREFETCH_AGAIN="/tmp/arzon-wl-thumb-prefetch.again"
MPV_PID_FILE="/tmp/arzon-wl-mpv.pid"
MPV_SOCK="/tmp/arzon-mpv.sock"
MEDIA_LISTEN_PID="/tmp/arzon-wl-media-listen.pid"
MEDIA_VOL_DRAG_TS="/tmp/arzon-wl-media-vol-dragging.ts"

mkdir -p "$STATE_DIR" "$THUMB_CACHE_DIR" "$HOME/Music"

spawn_detached() {
  if command -v setsid >/dev/null 2>&1; then
    setsid -f "$@" </dev/null >/dev/null 2>&1 7>&- 8>&- 9>&-
  else
    nohup "$@" </dev/null >/dev/null 2>&1 7>&- 8>&- 9>&- &
  fi
}

notify_low() {
  command -v notify-send >/dev/null 2>&1 && \
    spawn_detached timeout 2 notify-send -u low -a "Music" "$1" "$2"
}

ensure_files() {
  [ -s "$LIB_FILE" ] || printf '{"synced_at":"","tracks":[]}\n' > "$LIB_FILE"
  [ -s "$FAV_FILE" ] || printf '[]\n' > "$FAV_FILE"
  [ -s "$SEARCH_FILE" ] || printf '[]\n' > "$SEARCH_FILE"
}

# Derive a safe, deterministic cache key (<id>.jpg) from a track id or URL.
thumb_key_for() {
  local tid="${1:-}" url="${2:-}" vid=""
  case "$tid" in
    yt:*)
      vid="${tid#yt:}"
      vid="$(printf '%s' "$vid" | tr -cd 'A-Za-z0-9_-')"
      [ -n "$vid" ] && { printf '%s' "$vid"; return 0; }
      ;;
    local:*)
      local rest="${tid#local:}"
      # If already a hashed local id (16 hex chars), reuse it directly; else hash the path
      if [[ "$rest" =~ ^[0-9a-f]{16}$ ]]; then
        printf 'local-%s' "$rest"
      else
        printf 'local-%s' "$(printf '%s' "$rest" | sha256sum | cut -c1-16)"
      fi
      return 0
      ;;
  esac

  # Extract YouTube video ID from URL if present
  if [[ "$url" =~ [\?\&]v=([A-Za-z0-9_-]{6,}) ]]; then
    printf '%s' "${BASH_REMATCH[1]}"
    return 0
  elif [[ "$url" =~ youtu\.be/([A-Za-z0-9_-]{6,}) ]]; then
    printf '%s' "${BASH_REMATCH[1]}"
    return 0
  fi

  local seed="${url:-$tid}"
  [ -n "$seed" ] || return 1
  printf 'local-%s' "$(printf '%s' "$seed" | sha256sum | cut -c1-16)"
}

thumb_path_for() {
  local key
  key="$(thumb_key_for "${1:-}" "${2:-}")" || return 1
  printf '%s/%s.jpg' "$THUMB_CACHE_DIR" "$key"
}

# Crop any aspect ratio (including 4:3 letterboxed 480x360/640x480 YT thumbs) to a crisp 160x160 square JPEG.
crop_square_jpg() {
  local src="$1" dst="$2" tmp_jpg
  [ -s "$src" ] || return 1
  tmp_jpg="${dst}.tmp.$$.jpg"
  if command -v ffmpeg >/dev/null 2>&1; then
    if timeout 8 ffmpeg -v error -nostdin -y -i "$src" \
      -vf "crop=if(eq(iw\,480)*eq(ih\,360)\,270\,if(eq(iw\,640)*eq(ih\,480)\,360\,min(iw\,ih))):if(eq(iw\,480)*eq(ih\,360)\,270\,if(eq(iw\,640)*eq(ih\,480)\,360\,min(iw\,ih))),scale=160:160:flags=lanczos" \
      -frames:v 1 -q:v 3 "$tmp_jpg" </dev/null >/dev/null 2>&1 && [ -s "$tmp_jpg" ]; then
      mv -f "$tmp_jpg" "$dst"
      return 0
    fi
    rm -f "$tmp_jpg"
  fi
  # Fallback: copy raw image if ffmpeg failed on an exotic format
  cp -f "$src" "$tmp_jpg" 2>/dev/null && [ -s "$tmp_jpg" ] && mv -f "$tmp_jpg" "$dst" && return 0
  rm -f "$tmp_jpg"
  return 1
}

fetch_one_thumb() {
  local tid="${1:-}" url="${2:-}" thumb_url="${3:-}"
  local key dst noart
  key="$(thumb_key_for "$tid" "$url")" || return 1
  dst="${THUMB_CACHE_DIR}/${key}.jpg"
  noart="${THUMB_CACHE_DIR}/${key}.noart"

  [ -s "$dst" ] && return 0

  # Local audio file: extract embedded cover art via ffmpeg (if present)
  if [[ "$tid" == local:* ]] || [ -f "$url" ]; then
    [ -f "$noart" ] && return 1
    local src_file="$url"
    [ -f "$src_file" ] || src_file="${tid#local:}"
    [ -f "$src_file" ] || { touch "$noart"; return 1; }
    if command -v ffmpeg >/dev/null 2>&1; then
      local tmp_jpg="${dst}.tmp.$$.jpg"
      if timeout 8 ffmpeg -v error -nostdin -y -i "$src_file" \
        -an -map 0:v:0 \
        -vf "crop=min(iw\,ih):min(iw\,ih),scale=160:160:flags=lanczos" \
        -frames:v 1 -q:v 3 "$tmp_jpg" </dev/null >/dev/null 2>&1 && [ -s "$tmp_jpg" ]; then
        mv -f "$tmp_jpg" "$dst"
        return 0
      fi
      rm -f "$tmp_jpg"
    fi
    touch "$noart"
    return 1
  fi

  # Remote YouTube / YouTube Music thumbnail: try provided URL first, then hqdefault fallback
  local tmp_raw="/tmp/arzon-thumb-raw-${key}-$$.img"
  local ok=false
  if [ -n "$thumb_url" ]; then
    if timeout 6 curl -fsSL --max-time 6 "$thumb_url" -o "$tmp_raw" 2>/dev/null && [ -s "$tmp_raw" ]; then
      ok=true
    else
      rm -f "$tmp_raw"
    fi
  fi
  if [ "$ok" != true ] && [[ "$key" != local-* ]]; then
    local fallback_url="https://i.ytimg.com/vi/${key}/hqdefault.jpg"
    if [ "$fallback_url" != "$thumb_url" ]; then
      if timeout 6 curl -fsSL --max-time 6 "$fallback_url" -o "$tmp_raw" 2>/dev/null && [ -s "$tmp_raw" ]; then
        ok=true
      else
        rm -f "$tmp_raw"
      fi
    fi
  fi

  if [ "$ok" = true ]; then
    if crop_square_jpg "$tmp_raw" "$dst"; then
      rm -f "$tmp_raw" "$noart"
      return 0
    fi
    rm -f "$tmp_raw"
  fi
  return 1
}

active_player() {
  local pref="" players=() p
  mapfile -t players < <(timeout 1.5 playerctl -l 2>/dev/null || true)
  [ -r "$PLAYER_FILE" ] && IFS= read -r pref < "$PLAYER_FILE" || pref=""
  if [ -n "$pref" ]; then
    for p in "${players[@]}"; do
      [ "$p" = "$pref" ] && { printf '%s' "$p"; return 0; }
    done
  fi
  for p in "${players[@]}"; do
    [ "$(timeout 1 playerctl -p "$p" status 2>/dev/null || true)" = "Playing" ] && { printf '%s' "$p"; return 0; }
  done
  [ "${#players[@]}" -gt 0 ] && printf '%s' "${players[0]}"
}

scan_local_music_json() {
  local items=() f h name tp
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    h="$(printf '%s' "$f" | sha256sum | cut -c1-16)"
    name="$(basename "$f")"
    name="${name%.*}"
    tp="${THUMB_CACHE_DIR}/local-${h}.jpg"
    items+=("$(jq -cn \
      --arg id "local:${h}" \
      --arg title "$name" \
      --arg url "$f" \
      --arg tp "$tp" \
      '{id:$id, title:$title, artist:"Local Music", url:$url, thumb:"", thumb_path:$tp, source:"local"}')")
  done < <(find "$HOME/Music" -maxdepth 3 -type f \
    \( -iname '*.mp3' -o -iname '*.flac' -o -iname '*.ogg' -o -iname '*.opus' -o -iname '*.m4a' -o -iname '*.wav' \) \
    2>/dev/null | sort | head -n 120)

  if [ "${#items[@]}" -eq 0 ]; then
    printf '[]'
  else
    printf '%s\n' "${items[@]}" | jq -cs '.'
  fi
}

cached_thumbs_map_json() {
  find "$THUMB_CACHE_DIR" -maxdepth 1 -type f -size +0c -name '*.jpg' -printf '%f\n' 2>/dev/null \
    | jq -R . | jq -cs 'map({key: ., value: true}) | from_entries'
}

emit_music_json() {
  ensure_files
  local busy=false status_msg="" filter_q=""
  [ -f "$BUSY_FILE" ] && busy=true
  [ -r "$STATUS_FILE" ] && IFS= read -r status_msg < "$STATUS_FILE" || status_msg=""
  [ -r "$FILTER_FILE" ] && IFS= read -r filter_q < "$FILTER_FILE" || filter_q=""
  local local_json cached_map
  local_json="$(scan_local_music_json)"
  cached_map="$(cached_thumbs_map_json)"

  jq -cn \
    --argjson busy "$busy" \
    --arg status_msg "$status_msg" \
    --arg filter_q "$filter_q" \
    --arg tdir "$THUMB_CACHE_DIR" \
    --argjson cached "$cached_map" \
    --slurpfile lib "$LIB_FILE" \
    --slurpfile fav "$FAV_FILE" \
    --slurpfile srch "$SEARCH_FILE" \
    --argjson loc "$local_json" '
    def thumb_fname:
      if (.thumb_path // "") != "" then
        (.thumb_path | split("/") | last)
      elif ((.id // "") | startswith("yt:")) then
        ((.id | sub("^yt:"; "")) + ".jpg")
      elif ((.id // "") | startswith("local:")) then
        ("local-" + (.id | sub("^local:"; "")) + ".jpg")
      else
        ""
      end;
    def with_art:
      (thumb_fname) as $fn |
      (if $fn != "" then ($tdir + "/" + $fn) else "" end) as $tp |
      . + {
        thumb_path: $tp,
        art: (if ($fn != "" and ($cached[$fn] == true)) then $tp else "" end)
      };
    ($fav[0] // []) as $favs |
    ($favs | map(.id)) as $fav_ids |
    (($lib[0].tracks // []) + $loc) as $raw_lib |
    (reduce ($favs + $raw_lib)[] as $t ({seen:[], out:[]};
      if (.seen | index($t.id)) == null then
        .seen += [$t.id] |
        .out += [($t | with_art) + {fav: (($fav_ids | index($t.id)) != null)}]
      else . end
    )).out as $merged |
    ($filter_q | ascii_downcase) as $fq |
    (if ($fq | length) > 0 then
      [$merged[] | select(((.title // "") + " " + (.artist // "")) | ascii_downcase | contains($fq))]
     else $merged end) as $filtered |
    [($srch[0] // [])[] | (with_art + {fav: (($fav_ids | index(.id)) != null)})] as $sres |
    {
      busy: $busy,
      status_msg: (if ($status_msg | length) > 0 then $status_msg
                   elif (($lib[0].synced_at // "") | length) > 0 then ("Synced · " + ($lib[0].synced_at))
                   else "Search YouTube Music or Sync Liked Music" end),
      synced_at: ($lib[0].synced_at // ""),
      library_count: ($merged | length),
      shown_count: ($filtered | length),
      favorites_count: ($favs | length),
      search_results: ($sres[:8]),
      library_items: ($filtered[:40])
    }'
}

push_music_ui() {
  local payload
  payload="$(emit_music_json)"
  timeout 2 eww -c "$EWW_CFG" update "music_data=${payload}" >/dev/null 2>&1 || true
}

# Backfill thumb_path in music-library.json if any existing entries lack it.
ensure_library_thumb_paths() {
  [ -s "$LIB_FILE" ] || return 0
  if jq -e '(.tracks // []) | any((.thumb_path // "") == "")' "$LIB_FILE" >/dev/null 2>&1; then
    local tmp_lib
    tmp_lib="$(mktemp "${LIB_FILE}.tmp.XXXXXX")"
    if jq -c --arg tdir "$THUMB_CACHE_DIR" '
      .tracks = [(.tracks // [])[] |
        if (.thumb_path // "") != "" then .
        elif ((.id // "") | startswith("yt:")) then
          . + {thumb_path: ($tdir + "/" + (.id | sub("^yt:"; "")) + ".jpg")}
        else . end
      ]
    ' "$LIB_FILE" > "$tmp_lib" 2>/dev/null && [ -s "$tmp_lib" ]; then
      mv -f "$tmp_lib" "$LIB_FILE"
    else
      rm -f "$tmp_lib"
    fi
  fi
}

run_prefetch_worker() {
  ensure_files
  ensure_library_thumb_paths

  if command -v flock >/dev/null 2>&1; then
    exec 8>"$PREFETCH_LOCK"
    if ! flock -n 8; then
      touch "$PREFETCH_AGAIN"
      exit 0
    fi
  fi

  while true; do
    rm -f "$PREFETCH_AGAIN"
    local local_json missing_file
    local_json="$(scan_local_music_json)"
    missing_file="$(mktemp /tmp/arzon-thumbs-queue-XXXXXX)"

    # Priority order: search results -> favorites -> synced library -> local ~/Music
    jq -r \
      --slurpfile srch "$SEARCH_FILE" \
      --slurpfile fav "$FAV_FILE" \
      --slurpfile lib "$LIB_FILE" \
      --argjson loc "$local_json" '
      (($srch[0] // []) + ($fav[0] // []) + ($lib[0].tracks // []) + $loc) |
      reduce .[] as $t ({seen:[], out:[]};
        if ($t.id // "") != "" and (.seen | index($t.id)) == null then
          .seen += [$t.id] | .out += [$t]
        else . end
      ) | .out[] |
      [(.id // ""), (.url // ""), (.thumb // "")] | @tsv
    ' -n 2>/dev/null | while IFS=$'\t' read -r tid url thumb; do
      [ -n "$tid" ] || continue
      local key dst noart
      key="$(thumb_key_for "$tid" "$url" || true)"
      [ -n "$key" ] || continue
      dst="${THUMB_CACHE_DIR}/${key}.jpg"
      noart="${THUMB_CACHE_DIR}/${key}.noart"
      [ -s "$dst" ] && continue
      [[ "$tid" == local:* ]] && [ -f "$noart" ] && continue
      printf '%s\0%s\0%s\0' "$tid" "$url" "$thumb"
    done > "$missing_file"

    if [ -s "$missing_file" ]; then
      # Process in small batches (12 items, 6 in parallel) and refresh Eww UI after each batch
      local batch_dir
      batch_dir="$(mktemp -d /tmp/arzon-thumbs-batch-XXXXXX)"
      local idx=0 bnum=0 bfile=""
      while IFS= read -r -d '' tid && IFS= read -r -d '' url && IFS= read -r -d '' thumb; do
        if [ $(( idx % 12 )) -eq 0 ]; then
          bnum=$(( bnum + 1 ))
          bfile="$(printf '%s/batch-%04d' "$batch_dir" "$bnum")"
        fi
        printf '%s\0%s\0%s\0' "$tid" "$url" "$thumb" >> "$bfile"
        idx=$(( idx + 1 ))
      done < "$missing_file"

      for bfile in "$batch_dir"/batch-*; do
        [ -s "$bfile" ] || continue
        local before_cnt after_cnt
        before_cnt="$(find "$THUMB_CACHE_DIR" -maxdepth 1 -type f -size +0c -name '*.jpg' 2>/dev/null | wc -l)"
        xargs -0 -P 6 -n 3 "$SCRIPT_DIR/media-ctl.sh" _fetch-one < "$bfile" >/dev/null 2>&1 || true
        after_cnt="$(find "$THUMB_CACHE_DIR" -maxdepth 1 -type f -size +0c -name '*.jpg' 2>/dev/null | wc -l)"
        [ "$after_cnt" -gt "$before_cnt" ] && push_music_ui
      done
      rm -rf "$batch_dir"
    fi
    rm -f "$missing_file"

    [ -f "$PREFETCH_AGAIN" ] || break
  done
}

lookup_track_by_id() {
  local tid="$1" local_json
  ensure_files
  local_json="$(scan_local_music_json)"
  jq -cn \
    --arg id "$tid" \
    --slurpfile srch "$SEARCH_FILE" \
    --slurpfile fav "$FAV_FILE" \
    --slurpfile lib "$LIB_FILE" \
    --argjson loc "$local_json" '
    (($srch[0] // []) + ($fav[0] // []) + ($lib[0].tracks // []) + $loc) |
    map(select(.id == $id))[0] // empty
  '
}

stop_mpv() {
  if [ -r "$MPV_PID_FILE" ]; then
    local pid=""
    IFS= read -r pid < "$MPV_PID_FILE" || pid=""
    [ -n "$pid" ] && kill -TERM "$pid" 2>/dev/null || true
    rm -f "$MPV_PID_FILE"
  fi
  rm -f "$MPV_SOCK"
}

ensure_current_art_async() {
  local tid="${1:-}" url="${2:-}" thumb="${3:-}"
  local dst
  dst="$(thumb_path_for "$tid" "$url" || true)"
  if [ -z "$dst" ]; then
    rm -f "$CURRENT_ART_FILE"
    return 0
  fi
  if [ -s "$dst" ]; then
    printf '%s\n' "$dst" > "$CURRENT_ART_FILE"
    return 0
  fi
  rm -f "$CURRENT_ART_FILE"
  spawn_detached "$SCRIPT_DIR/media-ctl.sh" _fetch-current "$tid" "$url" "$thumb"
}

play_track() {
  local url="$1" title="${2:-Music}" artist="${3:-YouTube Music}" thumb="${4:-}" tid="${5:-}"
  if ! command -v mpv >/dev/null 2>&1; then
    printf 'mpv not installed yet — run nh os switch\n' > "$STATUS_FILE"
    notify_low "Music" "mpv is not installed yet — run nh os switch first."
    push_music_ui
    return 1
  fi
  stop_mpv
  ensure_current_art_async "$tid" "$url" "$thumb"
  local display_title="$title"
  [ -n "$artist" ] && [ "$artist" != "YouTube Music" ] && display_title="${title} — ${artist}"

  spawn_detached bash -c '
    mpv --no-video --no-terminal \
      --force-media-title="$1" \
      --input-ipc-server="'"$MPV_SOCK"'" \
      --ytdl-format="bestaudio/best" \
      "$2" </dev/null >/dev/null 2>&1 &
    printf "%s\n" "$!" > "'"$MPV_PID_FILE"'"
  ' _ "$display_title" "$url"

  printf 'mpv\n' > "$PLAYER_FILE"
  printf 'Playing: %s\n' "$title" > "$STATUS_FILE"
  push_music_ui
}

queue_track() {
  local url="$1" title="${2:-Track}" artist="${3:-YouTube Music}" thumb="${4:-}" tid="${5:-}"
  if [ -S "$MPV_SOCK" ] && { command -v arzon-python-gtk3 >/dev/null 2>&1 || command -v python3 >/dev/null 2>&1; }; then
    local pybin
    pybin="$(command -v arzon-python-gtk3 2>/dev/null || command -v python3)"
    if "$pybin" - "$MPV_SOCK" "$url" <<'PY' 2>/dev/null
import json, socket, sys
sock_p, url = sys.argv[1], sys.argv[2]
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.settimeout(1.5)
s.connect(sock_p)
s.sendall((json.dumps({"command": ["loadfile", url, "append-play"]}) + "\n").encode())
s.close()
PY
    then
      printf 'Queued: %s\n' "$title" > "$STATUS_FILE"
      notify_low "Music Queue" "Added to queue: ${title}"
      push_music_ui
      return 0
    fi
  fi
  play_track "$url" "$title" "$artist" "$thumb" "$tid"
}

emit_filtered_library_array() {
  ensure_files
  local filter_q="" local_json
  [ -r "$FILTER_FILE" ] && IFS= read -r filter_q < "$FILTER_FILE" || filter_q=""
  local_json="$(scan_local_music_json)"
  jq -cn \
    --arg filter_q "$filter_q" \
    --slurpfile lib "$LIB_FILE" \
    --slurpfile fav "$FAV_FILE" \
    --argjson loc "$local_json" '
    ($fav[0] // []) as $favs |
    (($lib[0].tracks // []) + $loc) as $raw_lib |
    (reduce ($favs + $raw_lib)[] as $t ({seen:[], out:[]};
      if (.seen | index($t.id)) == null then
        .seen += [$t.id] | .out += [$t]
      else . end
    )).out as $merged |
    ($filter_q | ascii_downcase) as $fq |
    if ($fq | length) > 0 then
      [$merged[] | select(((.title // "") + " " + (.artist // "")) | ascii_downcase | contains($fq))]
    else $merged end
  '
}

write_m3u_from_tracks_json() {
  local tracks_json="$1" target="$2" tmp_pl
  tmp_pl="$(mktemp "${target}.tmp.XXXXXX")"
  {
    printf '#EXTM3U\n'
    printf '%s' "$tracks_json" | jq -r '.[] | select((.url // "") != "") |
      ((.title // "Untitled") | gsub("[\r\n]"; " ")) as $ti |
      ((.artist // "") | gsub("[\r\n]"; " ")) as $ar |
      "#EXTINF:-1," + (if ($ar != "" and $ar != "YouTube Music" and $ar != "Local Music") then ($ti + " — " + $ar) else $ti end) + "\n" + .url'
  } > "$tmp_pl" && mv -f "$tmp_pl" "$target"
}

play_from_context() {
  local ctx="${1:-library}" tid="${2:-}"
  if ! command -v mpv >/dev/null 2>&1; then
    printf 'mpv not installed yet — run nh os switch\n' > "$STATUS_FILE"
    notify_low "Music" "mpv is not installed yet — run nh os switch first."
    push_music_ui
    return 1
  fi
  ensure_files

  local tracks_json=""
  if [ "$ctx" = "search" ]; then
    tracks_json="$(jq -c '. // []' "$SEARCH_FILE" 2>/dev/null || echo '[]')"
  else
    tracks_json="$(emit_filtered_library_array)"
  fi

  local count start_idx tr_json
  count="$(printf '%s' "$tracks_json" | jq 'length' 2>/dev/null || echo 0)"
  if [ "$count" -eq 0 ]; then
    tr_json="$(lookup_track_by_id "$tid")"
    [ -n "$tr_json" ] || return 0
    IFS=$'\t' read -r url title artist thumb < <(printf '%s' "$tr_json" | jq -r '[.url // "", .title // "Music", .artist // "YouTube Music", .thumb // ""] | @tsv')
    play_track "$url" "$title" "$artist" "$thumb" "$tid"
    return 0
  fi

  start_idx="$(printf '%s' "$tracks_json" | jq -r --arg id "$tid" '[.[].id] | index($id) // 0' 2>/dev/null || echo 0)"
  tr_json="$(printf '%s' "$tracks_json" | jq -c --argjson i "$start_idx" '.[$i] // .[0]')"
  local url title artist thumb
  IFS=$'\t' read -r url title artist thumb < <(printf '%s' "$tr_json" | jq -r '[.url // "", .title // "Music", .artist // "YouTube Music", .thumb // ""] | @tsv')

  write_m3u_from_tracks_json "$tracks_json" "$PLAYLIST_FILE"
  stop_mpv
  ensure_current_art_async "$tid" "$url" "$thumb"

  spawn_detached bash -c '
    mpv --no-video --no-terminal \
      --input-ipc-server="'"$MPV_SOCK"'" \
      --ytdl-format="bestaudio/best" \
      --playlist-start="$1" \
      --playlist="'"$PLAYLIST_FILE"'" </dev/null >/dev/null 2>&1 &
    printf "%s\n" "$!" > "'"$MPV_PID_FILE"'"
  ' _ "$start_idx"

  printf 'mpv\n' > "$PLAYER_FILE"
  printf 'Playing (%s/%s): %s\n' "$(( start_idx + 1 ))" "$count" "$title" > "$STATUS_FILE"
  push_music_ui
}

play_library_list() {
  local do_shuffle="${1:-false}"
  if ! command -v mpv >/dev/null 2>&1; then
    printf 'mpv not installed yet — run nh os switch\n' > "$STATUS_FILE"
    notify_low "Music" "mpv is not installed yet — run nh os switch first."
    push_music_ui
    return 1
  fi
  ensure_files
  local tracks_json count
  tracks_json="$(emit_filtered_library_array)"
  count="$(printf '%s' "$tracks_json" | jq 'length' 2>/dev/null || echo 0)"
  if [ "$count" -eq 0 ]; then
    printf 'Library empty — click Sync or favorite a track\n' > "$STATUS_FILE"
    notify_low "Music" "Your library is empty — Sync Liked Music or add tracks to ~/Music."
    push_music_ui
    return 0
  fi
  write_m3u_from_tracks_json "$tracks_json" "$PLAYLIST_FILE"
  stop_mpv
  rm -f "$CURRENT_ART_FILE"
  local extra_arg=()
  [ "$do_shuffle" = "true" ] && extra_arg=(--shuffle)
  spawn_detached bash -c '
    mpv --no-video --no-terminal \
      --input-ipc-server="'"$MPV_SOCK"'" \
      --ytdl-format="bestaudio/best" \
      "$@" \
      --playlist="'"$PLAYLIST_FILE"'" </dev/null >/dev/null 2>&1 &
    printf "%s\n" "$!" > "'"$MPV_PID_FILE"'"
  ' _ "${extra_arg[@]}"

  printf 'mpv\n' > "$PLAYER_FILE"
  if [ "$do_shuffle" = "true" ]; then
    printf 'Shuffling %s tracks...\n' "$count" > "$STATUS_FILE"
  else
    printf 'Playing %s tracks...\n' "$count" > "$STATUS_FILE"
  fi
  push_music_ui
}

find_firefox_profile_dir() {
  local c best="" best_ts=0 ts wal_ts
  for c in \
    "$HOME"/.config/mozilla/firefox/*/cookies.sqlite \
    "$HOME"/.mozilla/firefox/*/cookies.sqlite; do
    [ -r "$c" ] || continue
    ts="$(stat -c '%Y' "$c" 2>/dev/null || echo 0)"
    if [ -r "${c}-wal" ]; then
      wal_ts="$(stat -c '%Y' "${c}-wal" 2>/dev/null || echo 0)"
      [ "$wal_ts" -gt "$ts" ] && ts="$wal_ts"
    fi
    if [ "$ts" -ge "$best_ts" ]; then
      best_ts="$ts"
      best="$c"
    fi
  done
  [ -n "$best" ] || return 1
  dirname "$best"
}

toggle_favorite() {
  ensure_files
  local tid="${1:-}" title="${2:-Untitled}" artist="${3:-Music}" url="${4:-}" thumb="${5:-}"
  [ -z "$tid" ] && return 0
  local tp
  tp="$(thumb_path_for "$tid" "$url" || true)"
  local tmp_f
  tmp_f="$(mktemp "${FAV_FILE}.tmp.XXXXXX")"
  jq -c \
    --arg id "$tid" \
    --arg title "$title" \
    --arg artist "$artist" \
    --arg url "$url" \
    --arg thumb "$thumb" \
    --arg tp "$tp" '
    if any(.[]; .id == $id) then
      map(select(.id != $id))
    else
      [{id:$id, title:$title, artist:$artist, url:$url, thumb:$thumb, thumb_path:$tp, source:"favorite"}] + .
    end
  ' "$FAV_FILE" > "$tmp_f" && mv -f "$tmp_f" "$FAV_FILE"
  push_music_ui
}

find_player_sink_input() {
  local pl="${1:-}" apps_json match_key title_hint=""
  apps_json="$(timeout 1.5 pactl -f json list sink-inputs 2>/dev/null || echo '[]')"
  [ -z "$apps_json" ] && return 1
  case "$pl" in
    mpv*) match_key="mpv" ;;
    firefox*) match_key="firefox" ;;
    chromium*|chrome*) match_key="chrom" ;;
    spotify*) match_key="spotify" ;;
    "") return 1 ;;
    *) match_key="${pl%%.*}" ;;
  esac
  title_hint="$(timeout 0.8 playerctl -p "$pl" metadata title 2>/dev/null | tr -d '\r\n' || true)"
  printf '%s' "$apps_json" | jq -r --arg key "$match_key" --arg hint "$title_hint" '
    def matches:
      (((.properties["application.name"] // "") + " " + (.properties["application.process.binary"] // "") + " " + (.properties["node.name"] // "")) | ascii_downcase | contains($key));
    [ .[] | select(matches) ] as $cands |
    if ($cands | length) == 0 then ""
    elif ($hint | length) > 2 then
      (($cands | map(select((.properties["media.name"] // "") | ascii_downcase | contains($hint | ascii_downcase | .[0:16]))) | .[0].index)
        // ($cands | map(select((.properties["media.name"] // "") | ascii_downcase | contains("youtube music"))) | .[0].index)
        // $cands[0].index | tostring)
    else
      ($cands[0].index | tostring)
    end
  ' 2>/dev/null
}

media_vol_now_ms() {
  local t
  t="$(date +%s%3N 2>/dev/null || true)"
  case "$t" in ''|*[!0-9]*) t=$(( $(date +%s) * 1000 )) ;; esac
  printf '%s' "$t"
}

notify_media_listener() {
  if [ -r "$MEDIA_LISTEN_PID" ]; then
    local lpid=""
    IFS= read -r lpid < "$MEDIA_LISTEN_PID" || lpid=""
    [ -n "$lpid" ] && kill -USR1 "$lpid" 2>/dev/null || true
  fi
}

coalesce_player_vol() {
  local raw_val="$1" val pending="/tmp/arzon-wl-media-vol.pending" lock="/tmp/arzon-wl-media-vol.lock"
  val="$(printf '%.0f' "$raw_val" 2>/dev/null || echo 0)"
  case "$val" in ''|*[!0-9]*) val=0 ;; esac
  [ "$val" -gt 150 ] && val=150
  [ "$val" -lt 0 ] && val=0

  printf '%s\n' "$val" > "$pending"
  printf '%s\n' "$(media_vol_now_ms)" > "$MEDIA_VOL_DRAG_TS" 2>/dev/null || true

  if command -v flock >/dev/null 2>&1; then
    exec 9>"$lock"
    flock -n 9 || exit 0
  fi

  local pl sid last="" cur=""
  pl="$(active_player)"
  sid="$(find_player_sink_input "$pl" || true)"
  sleep 0.04
  while true; do
    cur="$(cat "$pending" 2>/dev/null || true)"
    case "$cur" in ''|*[!0-9]*) break ;; esac
    if [ "$cur" != "$last" ]; then
      printf '%s\n' "$(media_vol_now_ms)" > "$MEDIA_VOL_DRAG_TS" 2>/dev/null || true
      if [ -n "$sid" ]; then
        timeout 1.5 pactl set-sink-input-volume "$sid" "${cur}%" >/dev/null 2>&1 || true
      else
        timeout 1.5 pactl set-sink-volume @DEFAULT_SINK@ "${cur}%" >/dev/null 2>&1 || true
      fi
      last="$cur"
    fi
    sleep 0.06
    cur="$(cat "$pending" 2>/dev/null || true)"
    [ "$cur" = "$last" ] && break
  done
  exec 9>&- 2>/dev/null || true
}

toggle_player_mute() {
  local pl sid
  pl="$(active_player)"
  sid="$(find_player_sink_input "$pl" || true)"
  if [ -n "$sid" ]; then
    timeout 1.5 pactl set-sink-input-mute "$sid" toggle >/dev/null 2>&1 || true
  else
    timeout 1.5 pactl set-sink-mute @DEFAULT_SINK@ toggle >/dev/null 2>&1 || true
  fi
  notify_media_listener
}

# === Command Dispatch ===
cmd="${1:-get}"
case "$cmd" in
  get)
    emit_music_json
    ;;

  set-tab)
    tab="${2:-now}"
    case "$tab" in now|music) ;; *) tab="now" ;; esac
    timeout 2 eww -c "$EWW_CFG" update "media_tab=${tab}" >/dev/null 2>&1 || true
    if [ "$tab" = "music" ]; then
      push_music_ui
      spawn_detached "$SCRIPT_DIR/media-ctl.sh" prefetch
    fi
    ;;

  prefetch)
    spawn_detached "$SCRIPT_DIR/media-ctl.sh" _prefetch-worker
    ;;

  _prefetch-worker)
    run_prefetch_worker
    ;;

  _fetch-one)
    fetch_one_thumb "${2:-}" "${3:-}" "${4:-}" || true
    ;;

  _fetch-current)
    tid="${2:-}"; url="${3:-}"; thumb="${4:-}"
    if fetch_one_thumb "$tid" "$url" "$thumb"; then
      dst="$(thumb_path_for "$tid" "$url" || true)"
      if [ -n "$dst" ] && [ -s "$dst" ]; then
        printf '%s\n' "$dst" > "$CURRENT_ART_FILE"
        push_music_ui
      fi
    fi
    ;;

  play-pause)
    pl="$(active_player)"
    if [ -n "$pl" ]; then
      timeout 1.5 playerctl -p "$pl" play-pause >/dev/null 2>&1 || true
    else
      timeout 1.5 playerctl play-pause >/dev/null 2>&1 || true
    fi
    ;;

  next)
    pl="$(active_player)"
    if [ -n "$pl" ]; then
      timeout 1.5 playerctl -p "$pl" next >/dev/null 2>&1 || true
    else
      timeout 1.5 playerctl next >/dev/null 2>&1 || true
    fi
    ;;

  prev)
    pl="$(active_player)"
    if [ -n "$pl" ]; then
      timeout 1.5 playerctl -p "$pl" previous >/dev/null 2>&1 || true
    else
      timeout 1.5 playerctl previous >/dev/null 2>&1 || true
    fi
    ;;

  vol-set)
    coalesce_player_vol "${2:-100}"
    ;;

  vol-mute)
    toggle_player_mute
    ;;

  next-player)
    mapfile -t pls < <(timeout 1.5 playerctl -l 2>/dev/null || true)
    if [ "${#pls[@]}" -eq 0 ]; then
      exit 0
    fi
    cur=""
    [ -r "$PLAYER_FILE" ] && IFS= read -r cur < "$PLAYER_FILE" || cur=""
    next_idx=0
    for i in "${!pls[@]}"; do
      if [ "${pls[$i]}" = "$cur" ]; then
        next_idx=$(( (i + 1) % ${#pls[@]} ))
        break
      fi
    done
    printf '%s\n' "${pls[$next_idx]}" > "$PLAYER_FILE"
    ;;

  set-player)
    [ -n "${2:-}" ] && printf '%s\n' "$2" > "$PLAYER_FILE"
    ;;

  filter)
    printf '%s\n' "${2:-}" > "$FILTER_FILE"
    timeout 2 eww -c "$EWW_CFG" update "music_filter=${2:-}" >/dev/null 2>&1 || true
    push_music_ui
    ;;

  search)
    query="${2:-}"
    timeout 2 eww -c "$EWW_CFG" update "music_query=${query}" >/dev/null 2>&1 || true
    [ -z "$query" ] && { printf '[]\n' > "$SEARCH_FILE"; push_music_ui; exit 0; }
    if ! command -v yt-dlp >/dev/null 2>&1; then
      printf 'yt-dlp not installed yet — run nh os switch\n' > "$STATUS_FILE"
      push_music_ui
      exit 0
    fi
    touch "$BUSY_FILE"
    printf 'Searching "%s"...\n' "$query" > "$STATUS_FILE"
    push_music_ui
    spawn_detached "$0" _search-worker "$query"
    ;;

  _search-worker)
    query="${2:-}"
    raw="$(timeout 25 yt-dlp --flat-playlist --dump-single-json --no-warnings "ytsearch8:${query}" 2>/dev/null || true)"
    if [ -n "$raw" ] && printf '%s' "$raw" | jq -e '.entries' >/dev/null 2>&1; then
      printf '%s' "$raw" | jq -c --arg tdir "$THUMB_CACHE_DIR" '
        def best_thumb:
          ((.thumbnails // []) | map(select(.url != null and (.url | test("googleusercontent\\.com")))) | max_by((.width // 0) * (.height // 0)) | .url) //
          ((.thumbnails // []) | map(select(.url != null and (.width // 0) > 0 and (.width == .height))) | max_by(.width) | .url) //
          ((.thumbnails // []) | map(select(.url != null)) | last | .url) //
          ("https://i.ytimg.com/vi/" + .id + "/hqdefault.jpg");
        [(.entries // [])[] | select(.id != null) | {
          id: ("yt:" + .id),
          title: ((.title // "Untitled") | .[0:44]),
          artist: ((.uploader // .channel // "YouTube") | .[0:28]),
          url: ("https://music.youtube.com/watch?v=" + .id),
          thumb: best_thumb,
          thumb_path: ($tdir + "/" + .id + ".jpg"),
          source: "search"
        }]
      ' > "$SEARCH_FILE"
      cnt="$(jq 'length' "$SEARCH_FILE" 2>/dev/null || echo 0)"
      printf 'Found %s tracks for "%s"\n' "$cnt" "$query" > "$STATUS_FILE"
      spawn_detached "$SCRIPT_DIR/media-ctl.sh" prefetch
    else
      printf '[]\n' > "$SEARCH_FILE"
      printf 'No results for "%s"\n' "$query" > "$STATUS_FILE"
    fi
    rm -f "$BUSY_FILE"
    push_music_ui
    ;;

  sync)
    if ! command -v yt-dlp >/dev/null 2>&1; then
      printf 'yt-dlp not installed yet — run nh os switch\n' > "$STATUS_FILE"
      notify_low "Music Sync" "yt-dlp not installed yet — run nh os switch first."
      push_music_ui
      exit 0
    fi
    touch "$BUSY_FILE"
    printf 'Syncing YouTube Liked Music...\n' > "$STATUS_FILE"
    push_music_ui
    spawn_detached "$0" _sync-worker
    ;;

  _sync-worker)
    ensure_files
    ff_prof="$(find_firefox_profile_dir || true)"
    if [ -z "$ff_prof" ]; then
      printf 'Firefox profile not found — showing ~/Music & favorites\n' > "$STATUS_FILE"
      rm -f "$BUSY_FILE"
      push_music_ui
      exit 0
    fi
    tmp_prof="$(mktemp -d /tmp/arzon-yt-cookies-XXXXXX)"
    # Copy cookies DB (and WAL/SHM if open) to /tmp so an open Firefox never locks SQLite
    cp -f "$ff_prof/cookies.sqlite"* "$tmp_prof/" 2>/dev/null || true
    raw="$(timeout 45 yt-dlp \
      --cookies-from-browser "firefox:${tmp_prof}" \
      --flat-playlist \
      --dump-single-json \
      --playlist-end 150 \
      --no-warnings \
      "https://music.youtube.com/playlist?list=LM" 2>/dev/null || true)"
    rm -rf "$tmp_prof"

    if [ -n "$raw" ] && printf '%s' "$raw" | jq -e '.entries | length > 0' >/dev/null 2>&1; then
      now_str="$(date '+%d/%m %H:%M')"
      tmp_lib="$(mktemp "${LIB_FILE}.tmp.XXXXXX")"
      printf '%s' "$raw" | jq -c --arg ts "$now_str" --arg tdir "$THUMB_CACHE_DIR" '
        def best_thumb:
          ((.thumbnails // []) | map(select(.url != null and (.url | test("googleusercontent\\.com")))) | max_by((.width // 0) * (.height // 0)) | .url) //
          ((.thumbnails // []) | map(select(.url != null and (.width // 0) > 0 and (.width == .height))) | max_by(.width) | .url) //
          ((.thumbnails // []) | map(select(.url != null)) | last | .url) //
          ("https://i.ytimg.com/vi/" + .id + "/hqdefault.jpg");
        {
          synced_at: $ts,
          tracks: [(.entries // [])[] | select(.id != null) | {
            id: ("yt:" + .id),
            title: ((.title // "Untitled") | .[0:44]),
            artist: ((.uploader // .channel // "YouTube Music") | .[0:28]),
            url: ("https://music.youtube.com/watch?v=" + .id),
            thumb: best_thumb,
            thumb_path: ($tdir + "/" + .id + ".jpg"),
            source: "liked"
          }]
        }
      ' > "$tmp_lib" && mv -f "$tmp_lib" "$LIB_FILE"
      cnt="$(jq '.tracks | length' "$LIB_FILE" 2>/dev/null || echo 0)"
      printf 'Synced %s Liked Music tracks (%s)\n' "$cnt" "$now_str" > "$STATUS_FILE"
      notify_low "YouTube Music Synced" "${cnt} Liked Music tracks cached locally"
      spawn_detached "$SCRIPT_DIR/media-ctl.sh" prefetch
    else
      printf 'Sync failed (sign into music.youtube.com in Firefox)\n' > "$STATUS_FILE"
      notify_low "Music Sync" "Could not read Liked Music — ensure you are signed in to YouTube Music in Firefox."
    fi
    rm -f "$BUSY_FILE"
    push_music_ui
    ;;

  play)
    play_track "${2:-}" "${3:-Music}" "${4:-YouTube Music}" "${5:-}" "${6:-}"
    ;;

  play-from)
    play_from_context "${2:-library}" "${3:-}"
    ;;

  play-id)
    tid="${2:-}"
    [ -z "$tid" ] && exit 0
    tr_json="$(lookup_track_by_id "$tid")"
    [ -n "$tr_json" ] || exit 0
    IFS=$'\t' read -r url title artist thumb < <(printf '%s' "$tr_json" | jq -r '[.url // "", .title // "Music", .artist // "YouTube Music", .thumb // ""] | @tsv')
    play_track "$url" "$title" "$artist" "$thumb" "$tid"
    ;;

  queue)
    queue_track "${2:-}" "${3:-Track}" "${4:-YouTube Music}" "${5:-}" "${6:-}"
    ;;

  queue-id)
    tid="${2:-}"
    [ -z "$tid" ] && exit 0
    tr_json="$(lookup_track_by_id "$tid")"
    [ -n "$tr_json" ] || exit 0
    IFS=$'\t' read -r url title artist thumb < <(printf '%s' "$tr_json" | jq -r '[.url // "", .title // "Track", .artist // "YouTube Music", .thumb // ""] | @tsv')
    queue_track "$url" "$title" "$artist" "$thumb" "$tid"
    ;;

  play-all)
    play_library_list false
    ;;

  shuffle)
    play_library_list true
    ;;

  fav-toggle)
    toggle_favorite "${2:-}" "${3:-Untitled}" "${4:-Music}" "${5:-}" "${6:-}"
    ;;

  fav-id)
    tid="${2:-}"
    [ -z "$tid" ] && exit 0
    tr_json="$(lookup_track_by_id "$tid")"
    [ -n "$tr_json" ] || exit 0
    IFS=$'\t' read -r title artist url thumb < <(printf '%s' "$tr_json" | jq -r '[.title // "Untitled", .artist // "Music", .url // "", .thumb // ""] | @tsv')
    toggle_favorite "$tid" "$title" "$artist" "$url" "$thumb"
    ;;
esac
