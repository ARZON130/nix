#!/usr/bin/env bash
# Async media controller for arzon-media:
# - MPRIS player selector, playback controls, interactive seek (mpv IPC + playerctl), and 0-150% stream volume
# - Inline YouTube Music search (yt-dlp ytsearch8)
# - Liked Music sync (yt-dlp + Firefox cookies copied to /tmp to avoid DB lock) + ~/Music fallback
# - Async square-cropped 160x160 local cover cache (~/.cache/arzon/music-thumbs/)
# - Pre-shuffled queue & scroll-preserving library selection so the playing track stays visible
set -u
export LC_NUMERIC=C
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EWW_CFG="${ARZON_EWW_WL_CFG:-$HOME/.config/eww-wayland}"
[ -d "$EWW_CFG" ] || EWW_CFG="$(cd "$SCRIPT_DIR/.." && pwd)"

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
THUMB_CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/arzon/music-thumbs"
BOOST_FILE="$STATE_DIR/audio-boost"
PLAYER_FILE="$STATE_DIR/media-player"
CURRENT_ART_FILE="$STATE_DIR/media-current-art"
CURRENT_ID_FILE="$STATE_DIR/media-current-id"
QUEUE_FILE="$STATE_DIR/music-queue.json"
SHUFFLE_FLAG_FILE="$STATE_DIR/music-shuffle"
PLAYLIST_FILE="$STATE_DIR/current-playlist.m3u"
LIB_FILE="$STATE_DIR/music-library.json"
FAV_FILE="$STATE_DIR/music-favorites.json"
SEARCH_FILE="/tmp/arzon-wl-music-search.json"
FILTER_FILE="/tmp/arzon-wl-music-filter"
WINDOW_FILE="/tmp/arzon-wl-music-window"
STATUS_FILE="/tmp/arzon-wl-music-status"
BUSY_FILE="/tmp/arzon-wl-music-busy"
VISIBLE_IDS_FILE="/tmp/arzon-wl-music-visible-ids"
PREFETCH_LOCK="/tmp/arzon-wl-thumb-prefetch.lock"
PREFETCH_AGAIN="/tmp/arzon-wl-thumb-prefetch.again"
MPV_PID_FILE="/tmp/arzon-wl-mpv.pid"
MPV_SOCK="/tmp/arzon-mpv.sock"
MEDIA_LISTEN_PID="/tmp/arzon-wl-media-listen.pid"
MEDIA_VOL_DRAG_TS="/tmp/arzon-wl-media-vol-dragging.ts"
MEDIA_SEEK_DRAG_TS="/tmp/arzon-wl-media-seek-dragging.ts"

WINDOW_SIZE=60
FULL_RENDER_MAX=200

active_max_vol() {
  if [ -r "$BOOST_FILE" ] && [ "$(tr -d '[:space:]' < "$BOOST_FILE" 2>/dev/null || true)" = "true" ]; then
    printf '150'
  else
    printf '100'
  fi
}

PY_BIN="$(command -v arzon-python-gtk3 2>/dev/null || command -v python3 2>/dev/null || true)"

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
  [ -s "$QUEUE_FILE" ] || printf '[]\n' > "$QUEUE_FILE"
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
      if [[ "$rest" =~ ^[0-9a-f]{16}$ ]]; then
        printf 'local-%s' "$rest"
      else
        printf 'local-%s' "$(printf '%s' "$rest" | sha256sum | cut -c1-16)"
      fi
      return 0
      ;;
  esac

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

current_status_msg() {
  local status_msg="" synced_at=""
  [ -r "$STATUS_FILE" ] && IFS= read -r status_msg < "$STATUS_FILE" || status_msg=""
  if [ -n "$status_msg" ]; then
    printf '%s' "$status_msg"
    return 0
  fi
  if [ -s "$LIB_FILE" ]; then
    synced_at="$(jq -r '.synced_at // ""' "$LIB_FILE" 2>/dev/null || true)"
  fi
  if [ -n "$synced_at" ]; then
    printf 'Synced · %s' "$synced_at"
  else
    printf 'Search YouTube Music or Sync Liked Music'
  fi
}

push_music_status() {
  local msg
  msg="$(current_status_msg)"
  timeout 2 eww -c "$EWW_CFG" update "music_status=${msg}" >/dev/null 2>&1 || true
}

emit_music_json() {
  local mode="${1:-auto}"
  ensure_files
  local busy=false status_msg="" filter_q="" current_id="" shuffle_on=false win_start="-1"
  [ -f "$BUSY_FILE" ] && busy=true
  [ -r "$STATUS_FILE" ] && IFS= read -r status_msg < "$STATUS_FILE" || status_msg=""
  [ -r "$FILTER_FILE" ] && IFS= read -r filter_q < "$FILTER_FILE" || filter_q=""
  [ -r "$CURRENT_ID_FILE" ] && IFS= read -r current_id < "$CURRENT_ID_FILE" || current_id=""
  if [ -r "$SHUFFLE_FLAG_FILE" ] && [ "$(cat "$SHUFFLE_FLAG_FILE" 2>/dev/null || true)" = "true" ]; then
    shuffle_on=true
  fi
  if [ "$mode" = "all" ]; then
    rm -f "$WINDOW_FILE"
    win_start="-1"
  elif [ "$mode" != "focus" ] && [ -r "$WINDOW_FILE" ]; then
    IFS= read -r win_start < "$WINDOW_FILE" || win_start="-1"
    case "$win_start" in ''|*[!0-9]*) win_start="-1" ;; esac
  fi

  local local_json cached_map out_json
  local_json="$(scan_local_music_json)"
  cached_map="$(cached_thumbs_map_json)"

  out_json="$(jq -cn \
    --arg mode "$mode" \
    --argjson win_start "$win_start" \
    --argjson win_size "$WINDOW_SIZE" \
    --argjson full_max "$FULL_RENDER_MAX" \
    --argjson busy "$busy" \
    --argjson shuffle_on "$shuffle_on" \
    --arg status_msg "$status_msg" \
    --arg filter_q "$filter_q" \
    --arg current_id "$current_id" \
    --arg tdir "$THUMB_CACHE_DIR" \
    --argjson cached "$cached_map" \
    --slurpfile lib "$LIB_FILE" \
    --slurpfile fav "$FAV_FILE" \
    --slurpfile srch "$SEARCH_FILE" \
    --slurpfile qids "$QUEUE_FILE" \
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
    ($qids[0] // []) as $queue_order |
    (if ($shuffle_on and ($queue_order | length) > 0 and (($filter_q | length) == 0)) then
      ($merged | map({key: .id, value: .}) | from_entries) as $by_id |
      ([ $queue_order[] | $by_id[.] | select(. != null) ]) as $in_q |
      ($in_q | map(.id)) as $in_q_ids |
      ($in_q + [ $merged[] | select(($in_q_ids | index(.id)) == null) ])
     else
      $merged
     end) as $ordered |
    ($filter_q | ascii_downcase) as $fq |
    (if ($fq | length) > 0 then
      [$ordered[] | select(((.title // "") + " " + (.artist // "")) | ascii_downcase | contains($fq))]
     else $ordered end) as $filtered |
    ($filtered | length) as $flen |
    (if ($current_id | length) > 0 then ([$ordered[].id] | index($current_id)) else null end) as $aidx |
    (if $aidx != null then $ordered[$aidx] else {id:"", title:"", artist:"", art:"", fav:false} end) as $active_tr |
    # Full render by default up to full_max (200) so user can freely scroll UP and DOWN (1..150).
    # Windowed mode is used only when user explicitly clicks Focus (◎), navigates pages, or library > full_max.
    (if ($fq | length) > 0 then
      { windowed: false, start: 0, items: $filtered[:$full_max] }
     elif ($mode == "focus" and $aidx != null) then
      # Center window around active track (20 above + 40 below), clamped cleanly to bounds
      ((($aidx - 20) | if . < 0 then 0 else . end) as $raw_s |
       (if ($flen > $win_size and ($raw_s + $win_size) > $flen) then ($flen - $win_size) else $raw_s end) as $s |
       { windowed: ($flen > $win_size), start: $s, items: $filtered[$s : ($s + $win_size)] })
     elif ($win_start >= 0 and $flen > $win_size) then
      ((if ($win_start + $win_size) > $flen then ($flen - $win_size) else $win_start end) | if . < 0 then 0 else . end) as $s |
      { windowed: true, start: $s, items: $filtered[$s : ($s + $win_size)] }
     elif ($flen > $full_max) then
      (if $aidx != null then
        ((($aidx - 20) | if . < 0 then 0 else . end) as $s |
         { windowed: true, start: $s, items: $filtered[$s : ($s + $win_size)] })
       else
        { windowed: true, start: 0, items: $filtered[0 : $win_size] }
       end)
     else
      { windowed: false, start: 0, items: $filtered }
     end) as $win |
    ($win.start) as $ws |
    ($ws + ($win.items | length)) as $we |
    [($srch[0] // [])[] | (with_art + {fav: (($fav_ids | index(.id)) != null)})] as $sres |
    {
      busy: $busy,
      shuffle_on: $shuffle_on,
      status_msg: (if ($status_msg | length) > 0 then $status_msg
                   elif (($lib[0].synced_at // "") | length) > 0 then ("Synced · " + ($lib[0].synced_at))
                   else "Search YouTube Music or Sync Liked Music" end),
      synced_at: ($lib[0].synced_at // ""),
      library_count: ($ordered | length),
      shown_count: $flen,
      favorites_count: ($favs | length),
      windowed: $win.windowed,
      window_start: $ws,
      window_end: $we,
      has_prev: ($win.windowed and $ws > 0),
      has_next: ($win.windowed and $we < $flen),
      window_label: (if $win.windowed then ("#" + (($ws + 1) | tostring) + "-" + ($we | tostring)) else "" end),
      active_pos: (if $aidx != null then ($aidx + 1) else 0 end),
      active_track: {
        id: ($active_tr.id // ""),
        title: ($active_tr.title // ""),
        artist: ($active_tr.artist // ""),
        art: ($active_tr.art // ""),
        fav: ($active_tr.fav // false)
      },
      search_results: ($sres[:8]),
      library_items: $win.items
    }')"

  # Save active window start if windowed, otherwise clear it
  local is_win new_ws
  is_win="$(printf '%s' "$out_json" | jq -r '.windowed // false' 2>/dev/null || echo false)"
  if [ "$is_win" = "true" ]; then
    new_ws="$(printf '%s' "$out_json" | jq -r '.window_start // 0' 2>/dev/null || echo 0)"
    printf '%s\n' "$new_ws" > "$WINDOW_FILE" 2>/dev/null || true
  else
    rm -f "$WINDOW_FILE" 2>/dev/null || true
  fi

  printf '%s' "$out_json" | jq -r '.library_items[].id' > "$VISIBLE_IDS_FILE" 2>/dev/null || true
  printf '%s\n' "$out_json"
}

push_music_ui() {
  local mode="${1:-auto}" payload status_msg
  payload="$(emit_music_json "$mode")"
  status_msg="$(printf '%s' "$payload" | jq -r '.status_msg // ""' 2>/dev/null || current_status_msg)"
  timeout 2 eww -c "$EWW_CFG" update "music_data=${payload}" "music_status=${status_msg}" >/dev/null 2>&1 || true
}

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
        [ "$after_cnt" -gt "$before_cnt" ] && push_music_ui false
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
    push_music_status
    return 1
  fi
  stop_mpv
  [ -n "$tid" ] && printf '%s\n' "$tid" > "$CURRENT_ID_FILE"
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
  push_music_status
  notify_media_listener
}

queue_track() {
  local url="$1" title="${2:-Track}" artist="${3:-YouTube Music}" thumb="${4:-}" tid="${5:-}"
  if [ -S "$MPV_SOCK" ] && [ -n "$PY_BIN" ]; then
    if "$PY_BIN" - "$MPV_SOCK" "$url" <<'PY' 2>/dev/null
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
      push_music_status
      return 0
    fi
  fi
  play_track "$url" "$title" "$artist" "$thumb" "$tid"
}

emit_filtered_library_array() {
  local respect_queue="${1:-false}"
  ensure_files
  local filter_q="" local_json shuffle_on=false
  [ -r "$FILTER_FILE" ] && IFS= read -r filter_q < "$FILTER_FILE" || filter_q=""
  if [ "$respect_queue" = "true" ] && [ -r "$SHUFFLE_FLAG_FILE" ] && [ "$(cat "$SHUFFLE_FLAG_FILE" 2>/dev/null || true)" = "true" ]; then
    shuffle_on=true
  fi
  local_json="$(scan_local_music_json)"
  jq -cn \
    --arg filter_q "$filter_q" \
    --argjson shuffle_on "$shuffle_on" \
    --slurpfile lib "$LIB_FILE" \
    --slurpfile fav "$FAV_FILE" \
    --slurpfile qids "$QUEUE_FILE" \
    --argjson loc "$local_json" '
    ($fav[0] // []) as $favs |
    (($lib[0].tracks // []) + $loc) as $raw_lib |
    (reduce ($favs + $raw_lib)[] as $t ({seen:[], out:[]};
      if (.seen | index($t.id)) == null then
        .seen += [$t.id] | .out += [$t]
      else . end
    )).out as $merged |
    ($qids[0] // []) as $queue_order |
    (if ($shuffle_on and ($queue_order | length) > 0 and (($filter_q | length) == 0)) then
      ($merged | map({key: .id, value: .}) | from_entries) as $by_id |
      ([ $queue_order[] | $by_id[.] | select(. != null) ]) as $in_q |
      ($in_q | map(.id)) as $in_q_ids |
      ($in_q + [ $merged[] | select(($in_q_ids | index(.id)) == null) ])
     else $merged end) as $ordered |
    ($filter_q | ascii_downcase) as $fq |
    if ($fq | length) > 0 then
      [$ordered[] | select(((.title // "") + " " + (.artist // "")) | ascii_downcase | contains($fq))]
    else $ordered end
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
    push_music_status
    return 1
  fi
  ensure_files

  local tracks_json=""
  if [ "$ctx" = "search" ]; then
    tracks_json="$(jq -c '. // []' "$SEARCH_FILE" 2>/dev/null || echo '[]')"
  else
    tracks_json="$(emit_filtered_library_array true)"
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
  printf '%s\n' "$tid" > "$CURRENT_ID_FILE"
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
  # Do NOT rebuild music_data when clicking an already-visible library row so scroll never resets!
  if [ "$ctx" = "library" ] && [ -r "$VISIBLE_IDS_FILE" ] && grep -Fqx "$tid" "$VISIBLE_IDS_FILE" 2>/dev/null; then
    push_music_status
  else
    push_music_ui auto
  fi
  notify_media_listener
}

shuffle_tracks_json() {
  local raw="$1"
  if [ -n "$PY_BIN" ]; then
    printf '%s' "$raw" | "$PY_BIN" -c '
import json, random, sys
items = json.load(sys.stdin)
random.shuffle(items)
json.dump(items, sys.stdout, separators=(",", ":"))
' 2>/dev/null && return 0
  fi
  printf '%s' "$raw" | jq -c '.[]' | shuf | jq -cs '.'
}

play_library_list() {
  local do_shuffle="${1:-false}"
  if ! command -v mpv >/dev/null 2>&1; then
    printf 'mpv not installed yet — run nh os switch\n' > "$STATUS_FILE"
    notify_low "Music" "mpv is not installed yet — run nh os switch first."
    push_music_status
    return 1
  fi
  ensure_files
  local tracks_json count
  tracks_json="$(emit_filtered_library_array false)"
  count="$(printf '%s' "$tracks_json" | jq 'length' 2>/dev/null || echo 0)"
  if [ "$count" -eq 0 ]; then
    printf 'Library empty — click Sync or favorite a track\n' > "$STATUS_FILE"
    notify_low "Music" "Your library is empty — Sync Liked Music or add tracks to ~/Music."
    push_music_status
    return 0
  fi

  if [ "$do_shuffle" = "true" ]; then
    tracks_json="$(shuffle_tracks_json "$tracks_json")"
    printf '%s' "$tracks_json" | jq -c '[.[].id]' > "$QUEUE_FILE"
    printf 'true\n' > "$SHUFFLE_FLAG_FILE"
  else
    printf '[]\n' > "$QUEUE_FILE"
    printf 'false\n' > "$SHUFFLE_FLAG_FILE"
  fi

  local first_id first_url first_title first_thumb
  IFS=$'\t' read -r first_id first_url first_title first_thumb < <(
    printf '%s' "$tracks_json" | jq -r '.[0] | [.id // "", .url // "", .title // "Music", .thumb // ""] | @tsv'
  )

  write_m3u_from_tracks_json "$tracks_json" "$PLAYLIST_FILE"
  stop_mpv
  [ -n "$first_id" ] && printf '%s\n' "$first_id" > "$CURRENT_ID_FILE"
  ensure_current_art_async "$first_id" "$first_url" "$first_thumb"

  spawn_detached bash -c '
    mpv --no-video --no-terminal \
      --input-ipc-server="'"$MPV_SOCK"'" \
      --ytdl-format="bestaudio/best" \
      --playlist="'"$PLAYLIST_FILE"'" </dev/null >/dev/null 2>&1 &
    printf "%s\n" "$!" > "'"$MPV_PID_FILE"'"
  '

  printf 'mpv\n' > "$PLAYER_FILE"
  if [ "$do_shuffle" = "true" ]; then
    printf 'Shuffled (%s tracks) · %s\n' "$count" "$first_title" > "$STATUS_FILE"
  else
    printf 'Playing (%s tracks) · %s\n' "$count" "$first_title" > "$STATUS_FILE"
  fi
  push_music_ui all
  notify_media_listener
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
  push_music_ui false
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

media_now_ms() {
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

enqueue_player_vol() {
  local raw_val="$1" is_norm="${2:-false}" max_v val
  local pending="/tmp/arzon-wl-media-vol.pending" wlock="/tmp/arzon-wl-media-vol.wlock" lock="/tmp/arzon-wl-media-vol.lock"
  max_v="$(active_max_vol)"
  if [ "$is_norm" = "true" ]; then
    val="$(awk -v r="$raw_val" -v m="$max_v" 'BEGIN { v = int(((r + 0.0) * m / 99.0) + 0.5); if (v < 0) v = 0; if (v > m) v = m; printf "%d", v }')"
  else
    val="$(printf '%.0f' "$raw_val" 2>/dev/null || echo 0)"
    case "$val" in ''|*[!0-9]*) val=0 ;; esac
    [ "$val" -gt "$max_v" ] && val="$max_v"
    [ "$val" -lt 0 ] && val=0
  fi

  if command -v flock >/dev/null 2>&1; then
    exec 8>"$wlock"
    flock -w 1 8 || true
    printf '%s\n' "$val" > "$pending"
    printf '%s\n' "$(media_now_ms)" > "$MEDIA_VOL_DRAG_TS" 2>/dev/null || true
    exec 8>&- 2>/dev/null || true

    exec 9>"$lock"
    if flock -n 9; then
      exec 9>&- 2>/dev/null || true
      spawn_detached "$0" _vol-worker
    else
      exec 9>&- 2>/dev/null || true
    fi
  else
    printf '%s\n' "$val" > "$pending"
    run_player_vol_worker
  fi
}

run_player_vol_worker() {
  local pending="/tmp/arzon-wl-media-vol.pending" lock="/tmp/arzon-wl-media-vol.lock"
  if command -v flock >/dev/null 2>&1; then
    exec 9>"$lock"
    flock -n 9 || exit 0
  fi

  local pl sid last="" cur="" idle_ticks=0
  pl="$(active_player)"
  sid="$(find_player_sink_input "$pl" || true)"
  while true; do
    cur="$(cat "$pending" 2>/dev/null || true)"
    case "$cur" in ''|*[!0-9]*) break ;; esac
    if [ "$cur" != "$last" ]; then
      printf '%s\n' "$(media_now_ms)" > "$MEDIA_VOL_DRAG_TS" 2>/dev/null || true
      if [ -n "$sid" ]; then
        timeout 1.5 pactl set-sink-input-volume "$sid" "${cur}%" >/dev/null 2>&1 || true
      else
        timeout 1.5 pactl set-sink-volume @DEFAULT_SINK@ "${cur}%" >/dev/null 2>&1 || true
      fi
      last="$cur"
      idle_ticks=0
    else
      idle_ticks=$(( idle_ticks + 1 ))
      [ "$idle_ticks" -ge 4 ] && break
    fi
    sleep 0.04
  done

  cur="$(cat "$pending" 2>/dev/null || true)"
  case "$cur" in
    ''|*[!0-9]*) ;;
    *)
      if [ "$cur" != "$last" ]; then
        if [ -n "$sid" ]; then
          timeout 1.5 pactl set-sink-input-volume "$sid" "${cur}%" >/dev/null 2>&1 || true
        else
          timeout 1.5 pactl set-sink-volume @DEFAULT_SINK@ "${cur}%" >/dev/null 2>&1 || true
        fi
      fi
      ;;
  esac

  rm -f "$MEDIA_VOL_DRAG_TS" 2>/dev/null || true
  notify_media_listener
  exec 9>&- 2>/dev/null || true
}

apply_seek_exact() {
  local secs="$1" pl="$2"
  if [[ "$pl" == mpv* ]] && [ -S "$MPV_SOCK" ] && [ -n "$PY_BIN" ]; then
    "$PY_BIN" - "$MPV_SOCK" "$secs" <<'PY' 2>/dev/null && return 0
import json, socket, sys
sock_p, secs = sys.argv[1], float(sys.argv[2])
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.settimeout(1.0)
s.connect(sock_p)
s.sendall((json.dumps({"command": ["seek", secs, "absolute"]}) + "\n").encode())
s.close()
PY
  fi
  if [ -n "$pl" ]; then
    timeout 1.5 playerctl -p "$pl" position "$secs" >/dev/null 2>&1 || true
  fi
}

query_active_duration() {
  local pl="$1" dur=0 raw_len=""
  if [[ "$pl" == mpv* ]] && [ -S "$MPV_SOCK" ] && [ -n "$PY_BIN" ]; then
    dur="$(timeout 0.5 "$PY_BIN" - "$MPV_SOCK" <<'PY' 2>/dev/null || echo 0
import json, socket, sys
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.settimeout(0.4)
s.connect(sys.argv[1])
s.sendall((json.dumps({"command": ["get_property", "duration"]}) + "\n").encode())
buf = b""
while b"\n" not in buf:
    c = s.recv(4096)
    if not c: break
    buf += c
s.close()
for line in buf.splitlines():
    try:
        o = json.loads(line.decode("utf-8", "ignore"))
        if "error" in o and isinstance(o.get("data"), (int, float)):
            print(int(round(o["data"])))
            break
    except Exception:
        pass
PY
)"
  fi
  case "$dur" in ''|*[!0-9]*) dur=0 ;; esac
  if [ "$dur" -le 0 ] && [ -n "$pl" ]; then
    raw_len="$(timeout 0.8 playerctl -p "$pl" metadata mpris:length 2>/dev/null || true)"
    case "$raw_len" in ''|*[!0-9]*) dur=0 ;; *) dur=$(( raw_len / 1000000 )) ;; esac
  fi
  printf '%s' "$dur"
}

enqueue_seek() {
  local raw_val="$1" is_norm="${2:-false}" val pending="/tmp/arzon-wl-media-seek.pending" wlock="/tmp/arzon-wl-media-seek.wlock" lock="/tmp/arzon-wl-media-seek.lock"
  if [ "$is_norm" = "true" ]; then
    local pl dur
    pl="$(active_player)"
    dur="$(query_active_duration "$pl")"
    [ "$dur" -gt 0 ] || return 0
    val="$(awk -v r="$raw_val" -v d="$dur" 'BEGIN { v = int(((r + 0.0) * d / 99.0) + 0.5); if (v < 0) v = 0; if (v > d) v = d; printf "%d", v }')"
  else
    val="$(printf '%.0f' "$raw_val" 2>/dev/null || echo 0)"
    case "$val" in ''|*[!0-9]*) val=0 ;; esac
    [ "$val" -lt 0 ] && val=0
  fi

  if command -v flock >/dev/null 2>&1; then
    exec 8>"$wlock"
    flock -w 1 8 || true
    printf '%s\n' "$val" > "$pending"
    printf '%s\n' "$(media_now_ms)" > "$MEDIA_SEEK_DRAG_TS" 2>/dev/null || true
    exec 8>&- 2>/dev/null || true

    exec 9>"$lock"
    if flock -n 9; then
      exec 9>&- 2>/dev/null || true
      spawn_detached "$0" _seek-worker
    else
      exec 9>&- 2>/dev/null || true
    fi
  else
    printf '%s\n' "$val" > "$pending"
    run_seek_worker
  fi
}

run_seek_worker() {
  local pending="/tmp/arzon-wl-media-seek.pending" lock="/tmp/arzon-wl-media-seek.lock"
  if command -v flock >/dev/null 2>&1; then
    exec 9>"$lock"
    flock -n 9 || exit 0
  fi

  local pl last="" cur="" idle_ticks=0
  pl="$(active_player)"
  while true; do
    cur="$(cat "$pending" 2>/dev/null || true)"
    case "$cur" in ''|*[!0-9]*) break ;; esac
    if [ "$cur" != "$last" ]; then
      printf '%s\n' "$(media_now_ms)" > "$MEDIA_SEEK_DRAG_TS" 2>/dev/null || true
      apply_seek_exact "$cur" "$pl"
      last="$cur"
      idle_ticks=0
    else
      idle_ticks=$(( idle_ticks + 1 ))
      [ "$idle_ticks" -ge 4 ] && break
    fi
    sleep 0.04
  done

  cur="$(cat "$pending" 2>/dev/null || true)"
  case "$cur" in
    ''|*[!0-9]*) ;;
    *) [ "$cur" != "$last" ] && apply_seek_exact "$cur" "$pl" ;;
  esac

  rm -f "$MEDIA_SEEK_DRAG_TS" 2>/dev/null || true
  notify_media_listener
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
  rm -f "$MEDIA_VOL_DRAG_TS" 2>/dev/null || true
  notify_media_listener
}

# === Command Dispatch ===
cmd="${1:-get}"
case "$cmd" in
  get)
    emit_music_json auto
    ;;

  set-tab)
    tab="${2:-now}"
    case "$tab" in now|music) ;; *) tab="now" ;; esac
    timeout 2 eww -c "$EWW_CFG" update "media_tab=${tab}" >/dev/null 2>&1 || true
    if [ "$tab" = "music" ]; then
      push_music_ui auto
      spawn_detached "$SCRIPT_DIR/media-ctl.sh" prefetch
    fi
    ;;

  sync-active|focus-active)
    [ -n "${2:-}" ] && printf '%s\n' "$2" > "$CURRENT_ID_FILE"
    push_music_ui focus
    ;;

  page-prev)
    cur_ws=0
    [ -r "$WINDOW_FILE" ] && IFS= read -r cur_ws < "$WINDOW_FILE" || cur_ws=0
    case "$cur_ws" in ''|*[!0-9]*) cur_ws=0 ;; esac
    next_ws=$(( cur_ws - 30 ))
    [ "$next_ws" -lt 0 ] && next_ws=0
    printf '%s\n' "$next_ws" > "$WINDOW_FILE"
    push_music_ui auto
    ;;

  page-next)
    cur_ws=0
    [ -r "$WINDOW_FILE" ] && IFS= read -r cur_ws < "$WINDOW_FILE" || cur_ws=0
    case "$cur_ws" in ''|*[!0-9]*) cur_ws=0 ;; esac
    next_ws=$(( cur_ws + 30 ))
    printf '%s\n' "$next_ws" > "$WINDOW_FILE"
    push_music_ui auto
    ;;

  show-all)
    rm -f "$WINDOW_FILE"
    push_music_ui all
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
        notify_media_listener
      fi
    fi
    ;;

  _vol-worker)
    run_player_vol_worker
    ;;

  _seek-worker)
    run_seek_worker
    ;;

  play-pause)
    pl="$(active_player)"
    if [ -n "$pl" ]; then
      timeout 1.5 playerctl -p "$pl" play-pause >/dev/null 2>&1 || true
    else
      timeout 1.5 playerctl play-pause >/dev/null 2>&1 || true
    fi
    notify_media_listener
    ;;

  next)
    pl="$(active_player)"
    if [ -n "$pl" ]; then
      timeout 1.5 playerctl -p "$pl" next >/dev/null 2>&1 || true
    else
      timeout 1.5 playerctl next >/dev/null 2>&1 || true
    fi
    sleep 0.12
    notify_media_listener
    ;;

  prev)
    pl="$(active_player)"
    if [ -n "$pl" ]; then
      timeout 1.5 playerctl -p "$pl" previous >/dev/null 2>&1 || true
    else
      timeout 1.5 playerctl previous >/dev/null 2>&1 || true
    fi
    sleep 0.12
    notify_media_listener
    ;;

  seek)
    enqueue_seek "${2:-0}" false
    ;;

  seek-norm)
    enqueue_seek "${2:-0}" true
    ;;

  vol-set)
    enqueue_player_vol "${2:-100}" false
    ;;

  vol-set-norm)
    enqueue_player_vol "${2:-99}" true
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
    notify_media_listener
    ;;

  set-player)
    [ -n "${2:-}" ] && printf '%s\n' "$2" > "$PLAYER_FILE"
    notify_media_listener
    ;;

  filter)
    printf '%s\n' "${2:-}" > "$FILTER_FILE"
    timeout 2 eww -c "$EWW_CFG" update "music_filter=${2:-}" >/dev/null 2>&1 || true
    push_music_ui false
    ;;

  search)
    query="${2:-}"
    timeout 2 eww -c "$EWW_CFG" update "music_query=${query}" >/dev/null 2>&1 || true
    [ -z "$query" ] && { printf '[]\n' > "$SEARCH_FILE"; push_music_ui false; exit 0; }
    if ! command -v yt-dlp >/dev/null 2>&1; then
      printf 'yt-dlp not installed yet — run nh os switch\n' > "$STATUS_FILE"
      push_music_status
      exit 0
    fi
    touch "$BUSY_FILE"
    printf 'Searching "%s"...\n' "$query" > "$STATUS_FILE"
    push_music_ui false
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
    push_music_ui false
    ;;

  sync)
    if ! command -v yt-dlp >/dev/null 2>&1; then
      printf 'yt-dlp not installed yet — run nh os switch\n' > "$STATUS_FILE"
      notify_low "Music Sync" "yt-dlp not installed yet — run nh os switch first."
      push_music_status
      exit 0
    fi
    touch "$BUSY_FILE"
    printf 'Syncing YouTube Liked Music...\n' > "$STATUS_FILE"
    push_music_ui false
    spawn_detached "$0" _sync-worker
    ;;

  _sync-worker)
    ensure_files
    ff_prof="$(find_firefox_profile_dir || true)"
    if [ -z "$ff_prof" ]; then
      printf 'Firefox profile not found — showing ~/Music & favorites\n' > "$STATUS_FILE"
      rm -f "$BUSY_FILE"
      push_music_ui false
      exit 0
    fi
    tmp_prof="$(mktemp -d /tmp/arzon-yt-cookies-XXXXXX)"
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
    push_music_ui false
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
