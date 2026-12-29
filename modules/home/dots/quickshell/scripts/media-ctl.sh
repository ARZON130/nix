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

if ! command -v jq >/dev/null 2>&1; then
  echo "media-ctl: missing required dependency 'jq'" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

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
PLAYLISTS_FILE="$STATE_DIR/music-playlists.json"
PLAYLISTS_DIR="$STATE_DIR/music-playlists"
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
MPV_STATE_FILE="/tmp/arzon-wl-mpv-state.json"
MPV_ACTION_LOCK="/tmp/arzon-wl-mpv-action.lock"
MPV_PLAYLIST_CTX_FILE="/tmp/arzon-wl-mpv-playlist.ctx"
MPV_GUARD_SCRIPT="$SCRIPT_DIR/mpv-guard.lua"
MPV_YTDL_FORMAT="bestaudio[acodec=opus][protocol=https]/bestaudio[ext=webm][protocol=https]/bestaudio[ext=m4a][protocol=https]/bestaudio[protocol=https]/bestaudio[protocol!=m3u8_native]/bestaudio/best"
MPV_YTDL_EXTRACTOR_ARGS="extractor-args=youtube:player_skip=js"
MPV_LAVF_RECONNECT="reconnect=1,reconnect_streamed=1,reconnect_delay_max=3"
MEDIA_LISTEN_PID="/tmp/arzon-wl-media-listen.pid"
MEDIA_VOL_DRAG_TS="/tmp/arzon-wl-media-vol-dragging.ts"
MEDIA_SEEK_DRAG_TS="/tmp/arzon-wl-media-seek-dragging.ts"

WINDOW_SIZE=60
FULL_RENDER_MAX=2000

active_max_vol() {
  if [ -r "$BOOST_FILE" ] && [ "$(tr -d '[:space:]' < "$BOOST_FILE" 2>/dev/null || true)" = "true" ]; then
    printf '150'
  else
    printf '100'
  fi
}

PY_BIN="$(command -v arzon-python-gtk3 2>/dev/null || command -v python3 2>/dev/null || true)"

mkdir -p "$STATE_DIR" "$PLAYLISTS_DIR" "$THUMB_CACHE_DIR" "$HOME/Music"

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
  mkdir -p "$STATE_DIR" "$PLAYLISTS_DIR"
  [ -s "$LIB_FILE" ] || printf '{"synced_at":"","tracks":[]}\n' > "$LIB_FILE"
  [ -s "$FAV_FILE" ] || printf '[]\n' > "$FAV_FILE"
  [ -s "$SEARCH_FILE" ] || printf '[]\n' > "$SEARCH_FILE"
  [ -s "$QUEUE_FILE" ] || printf '[]\n' > "$QUEUE_FILE"
  ensure_playlists_catalog
}

sanitize_playlist_id() {
  local raw="${1:-}" pid=""
  raw="$(printf '%s' "$raw" | tr -d '\r\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
  case "$raw" in
    *"list="*)
      pid="${raw#*list=}"
      pid="${pid%%&*}"
      pid="${pid%%#*}"
      ;;
    *"/browse/"*)
      pid="${raw#*/browse/}"
      pid="${pid%%\?*}"
      pid="${pid%%/*}"
      ;;
    *)
      pid="$raw"
      ;;
  esac
  # YouTube Music browse URLs prefix playlist IDs with "VL" (e.g. VLLM, VLPL...)
  case "$pid" in
    VLLM) pid="LM" ;;
    VLPL*|VLRD*|VLLR*|VLOL*) pid="${pid#VL}" ;;
  esac
  pid="$(printf '%s' "$pid" | tr -cd 'A-Za-z0-9_-')"
  printf '%s' "$pid"
}

playlist_cache_file() {
  local pid
  pid="$(sanitize_playlist_id "${1:-LM}")"
  [ -n "$pid" ] || pid="LM"
  printf '%s/%s.json' "$PLAYLISTS_DIR" "$pid"
}

ensure_playlists_catalog() {
  mkdir -p "$PLAYLISTS_DIR"
  local lm_file="$PLAYLISTS_DIR/LM.json"
  # One-time migration: seed LM cache from existing music-library.json if present
  if [ ! -s "$lm_file" ] && [ -s "$LIB_FILE" ]; then
    cp -f "$LIB_FILE" "$lm_file" 2>/dev/null || true
  fi
  if [ ! -s "$PLAYLISTS_FILE" ] || ! jq -e '.playlists | type == "array"' "$PLAYLISTS_FILE" >/dev/null 2>&1; then
    local lm_cnt=0 lm_ts=""
    if [ -s "$lm_file" ]; then
      lm_cnt="$(jq '.tracks | length' "$lm_file" 2>/dev/null || echo 0)"
      lm_ts="$(jq -r '.synced_at // ""' "$lm_file" 2>/dev/null || echo '')"
    fi
    jq -cn --argjson cnt "$lm_cnt" --arg ts "$lm_ts" '{
      active_id: "LM",
      playlists: [
        { id: "LM", title: "Liked Music", count: $cnt, synced_at: $ts, manual: false, builtin: true }
      ]
    }' > "$PLAYLISTS_FILE"
  fi
}

active_playlist_id() {
  ensure_playlists_catalog
  local pid
  pid="$(jq -r '.active_id // "LM"' "$PLAYLISTS_FILE" 2>/dev/null || echo "LM")"
  pid="$(sanitize_playlist_id "$pid")"
  [ -n "$pid" ] || pid="LM"
  printf '%s' "$pid"
}

playlist_title_for() {
  local pid="${1:-LM}"
  ensure_playlists_catalog
  local t
  t="$(jq -r --arg id "$pid" '(.playlists // [])[] | select(.id == $id) | .title // ""' "$PLAYLISTS_FILE" 2>/dev/null | head -n 1 || true)"
  if [ -n "$t" ]; then
    printf '%s' "$t"
  elif [ "$pid" = "LM" ]; then
    printf 'Liked Music'
  else
    printf '%s' "$pid"
  fi
}

activate_playlist_cache() {
  local pid="${1:-LM}"
  local cache_f tmp_lib
  cache_f="$(playlist_cache_file "$pid")"
  tmp_lib="$(mktemp "${LIB_FILE}.tmp.XXXXXX")"
  if [ -s "$cache_f" ]; then
    cp -f "$cache_f" "$tmp_lib" && mv -f "$tmp_lib" "$LIB_FILE"
  else
    printf '{"synced_at":"","tracks":[]}\n' > "$tmp_lib" && mv -f "$tmp_lib" "$LIB_FILE"
  fi
}

# Stream full library + playlists + favorites + search payload to QML via jq --slurpfile.
# Never passes large JSON payloads through --argjson argv, avoiding Linux MAX_ARG_STRLEN (128KB) E2BIG.
emit_library_json() {
  ensure_files
  local cur_id="" shuf=false busy=false smsg=""
  [ -r "$CURRENT_ID_FILE" ] && IFS= read -r cur_id < "$CURRENT_ID_FILE" || true
  if [ -r "$SHUFFLE_FLAG_FILE" ] && [ "$(tr -d '[:space:]' < "$SHUFFLE_FLAG_FILE" 2>/dev/null || true)" = "true" ]; then
    shuf=true
  fi
  [ -f "$BUSY_FILE" ] && busy=true
  [ -r "$STATUS_FILE" ] && IFS= read -r smsg < "$STATUS_FILE" || true

  local lib_f="$LIB_FILE" pl_f="$PLAYLISTS_FILE" fav_f="$FAV_FILE" sr_f="$SEARCH_FILE" cached_f=""
  local tmp_dir=""
  tmp_dir="$(mktemp -d /tmp/arzon-libjson-XXXXXX)"
  trap 'rm -rf "${tmp_dir:-}"' RETURN

  cached_f="$tmp_dir/cached.json"
  find "$THUMB_CACHE_DIR" -maxdepth 1 -type f -size +0c -name '*.jpg' -printf '%f\n' 2>/dev/null \
    | jq -Rs 'split("\n") | map(select(length > 0) | {key: ., value: true}) | from_entries' > "$cached_f" 2>/dev/null || printf '{}\n' > "$cached_f"

  local jq_prog='
    ($lib_arr[0] // {synced_at:"", tracks:[]}) as $lib |
    ($pl_arr[0] // {active_id:"LM", playlists:[]}) as $pl |
    ($fav_arr[0] // []) as $fav |
    ($sr_arr[0] // []) as $sr |
    ($cached_arr[0] // {}) as $cached |
    ($fav | map(if type == "string" then . elif type == "object" then (.id // empty) else empty end)) as $fids |
    ($fids | map({key: ., value: true}) | from_entries) as $fmap |
    def yt_vid:
      if ((.id // "") | test("^yt:[A-Za-z0-9_-]{11}$")) then (.id | sub("^yt:"; "")) else "" end;
    def best_remote_thumb($vid):
      if ((.thumbnail // "") | tostring | test("^https?://")) then (.thumbnail | tostring)
      elif ((.thumb // "") | tostring | test("^https?://")) then (.thumb | tostring)
      elif ((.thumbnails // []) | type == "array" and length > 0) then
        (((.thumbnails | map(select(type == "object" and (.url // "") != "" and ((.url | tostring) | test("^https?://")))) | last | .url) // "") | tostring)
      else "" end |
      if . != "" then .
      elif ($vid | length) == 11 then ("https://i.ytimg.com/vi/" + $vid + "/mqdefault.jpg")
      else "" end;
    def resolve_art:
      (yt_vid) as $vid |
      (if (.thumb_path // "") != "" then (.thumb_path | split("/") | last)
       elif ($vid | length) == 11 then ($vid + ".jpg")
       elif ((.id // "") | startswith("local:")) then ("local-" + (.id | sub("^local:"; "")) + ".jpg")
       else "" end) as $fn |
      if ($fn != "" and $cached[$fn] == true) then ($tdir + "/" + $fn)
      else best_remote_thumb($vid)
      end;
    def fmt_track:
      (.id // "") as $tid |
      (yt_vid) as $vid |
      {
        id: $tid,
        title: (.title // "Untitled"),
        artist: (.artist // "YouTube Music"),
        art: resolve_art,
        fallback_art: (if ($vid | length) == 11 then ("https://i.ytimg.com/vi/" + $vid + "/mqdefault.jpg") else "" end),
        fav: ($fmap[$tid] == true)
      };
    (($lib.tracks // []) | map(select(type == "object") | fmt_track)) as $items |
    (($sr // []) | map(select(type == "object") | fmt_track)) as $sitems |
    ($items | map(.id) | index($cid)) as $apos |
    ($pl.active_id // "LM") as $apid |
    (($pl.playlists // [])
      | if length > 0 then .
        else [{id:"LM", title:"Liked Music", count:($items | length), synced_at:($lib.synced_at // ""), manual:false, builtin:true}]
        end
      | map(if .id == $apid and (.count // 0) == 0 and ($items | length) > 0 then . + {count: ($items | length)} else . end)
    ) as $plist |
    {
      busy: $busy,
      shuffle_on: $shuf,
      status_msg: $smsg,
      synced_at: ($lib.synced_at // ""),
      library_count: ($items | length),
      favorites_count: ($fids | length),
      active_pos: ($apos // -1),
      active_track: (if $apos != null then $items[$apos] else null end),
      active_playlist_id: $apid,
      playlists: $plist,
      library_items: $items,
      search_results: $sitems
    }
  '

  # Fast-path: single jq pass when all state files exist and are valid JSON
  if [ -s "$lib_f" ] && [ -s "$pl_f" ] && [ -s "$fav_f" ] && [ -s "$sr_f" ]; then
    if jq -cn \
      --slurpfile lib_arr "$lib_f" \
      --slurpfile pl_arr "$pl_f" \
      --slurpfile fav_arr "$fav_f" \
      --slurpfile sr_arr "$sr_f" \
      --slurpfile cached_arr "$cached_f" \
      --arg tdir "$THUMB_CACHE_DIR" \
      --arg cid "$cur_id" \
      --argjson shuf "$shuf" \
      --argjson busy "$busy" \
      --arg smsg "$smsg" \
      "$jq_prog" 2>/dev/null; then
      return 0
    fi
  fi

  # Safe fallback: sanitize any missing/corrupt file individually
  if [ ! -s "$lib_f" ] || ! jq -e 'type == "object"' "$lib_f" >/dev/null 2>&1; then
    printf '{"synced_at":"","tracks":[]}\n' > "$tmp_dir/lib.json"
    lib_f="$tmp_dir/lib.json"
  fi
  if [ ! -s "$pl_f" ] || ! jq -e 'type == "object" and (.playlists | type == "array")' "$pl_f" >/dev/null 2>&1; then
    printf '{"active_id":"LM","playlists":[{"id":"LM","title":"Liked Music","count":0,"synced_at":"","manual":false,"builtin":true}]}\n' > "$tmp_dir/pl.json"
    pl_f="$tmp_dir/pl.json"
  fi
  if [ ! -s "$fav_f" ] || ! jq -e 'type == "array"' "$fav_f" >/dev/null 2>&1; then
    printf '[]\n' > "$tmp_dir/fav.json"
    fav_f="$tmp_dir/fav.json"
  fi
  if [ ! -s "$sr_f" ] || ! jq -e 'type == "array"' "$sr_f" >/dev/null 2>&1; then
    printf '[]\n' > "$tmp_dir/sr.json"
    sr_f="$tmp_dir/sr.json"
  fi

  jq -cn \
    --slurpfile lib_arr "$lib_f" \
    --slurpfile pl_arr "$pl_f" \
    --slurpfile fav_arr "$fav_f" \
    --slurpfile sr_arr "$sr_f" \
    --slurpfile cached_arr "$cached_f" \
    --arg tdir "$THUMB_CACHE_DIR" \
    --arg cid "$cur_id" \
    --argjson shuf "$shuf" \
    --argjson busy "$busy" \
    --arg smsg "$smsg" \
    "$jq_prog"
}

run_sync_playlist() {
  ensure_files
  local pid ptitle cache_f ff_prof tmp_prof="" tmp_jsonl="" tmp_lib="" tmp_cat="" tmp_mirror=""
  pid="$(sanitize_playlist_id "${1:-}")"
  [ -n "$pid" ] || pid="$(active_playlist_id)"
  ptitle="$(playlist_title_for "$pid")"
  cache_f="$(playlist_cache_file "$pid")"

  if ! command -v yt-dlp >/dev/null 2>&1; then
    local msg="yt-dlp not installed"
    printf '%s\n' "$msg" > "$STATUS_FILE"
    rm -f "$BUSY_FILE"
    printf '%s\n' "$msg" >&2
    return 1
  fi

  touch "$BUSY_FILE"
  printf 'Syncing %s...\n' "$ptitle" > "$STATUS_FILE"

  cleanup_sync() {
    rm -f "${tmp_jsonl:-}" "${tmp_lib:-}" "${tmp_cat:-}" "${tmp_mirror:-}" "$BUSY_FILE"
    [ -n "${tmp_prof:-}" ] && rm -rf "$tmp_prof"
  }
  trap cleanup_sync RETURN

  ff_prof="$(find_firefox_profile_dir || true)"
  if [ -z "$ff_prof" ]; then
    local msg="Firefox profile not found — sign in to YouTube Music in Firefox"
    printf '%s\n' "$msg" > "$STATUS_FILE"
    printf '%s\n' "$msg" >&2
    return 1
  fi

  tmp_prof="$(mktemp -d /tmp/arzon-yt-cookies-XXXXXX)"
  tmp_jsonl="$(mktemp /tmp/arzon-yt-sync-XXXXXX.jsonl)"
  cp -f "$ff_prof/cookies.sqlite"* "$tmp_prof/" 2>/dev/null || true

  local yt_rc=0
  timeout 90 yt-dlp \
    --cookies-from-browser "firefox:${tmp_prof}" \
    --flat-playlist \
    --dump-json \
    --playlist-end 2000 \
    --no-warnings \
    "https://music.youtube.com/playlist?list=${pid}" > "$tmp_jsonl" 2>/dev/null || yt_rc=$?

  if [ -s "$tmp_jsonl" ] && jq -se 'length > 0' "$tmp_jsonl" >/dev/null 2>&1; then
    local now_str cnt resolved_title
    now_str="$(date '+%d/%m %H:%M')"
    tmp_lib="$(mktemp "${cache_f}.tmp.XXXXXX")"
    if jq -sc --arg ts "$now_str" --arg tdir "$THUMB_CACHE_DIR" --arg pid "$pid" --arg fallback_title "$ptitle" '
      def best_thumb:
        (if ((.thumbnail // "") | tostring | test("^https?://")) then (.thumbnail | tostring) else null end) //
        ((.thumbnails // []) | map(select(.url != null and (.url | test("googleusercontent\\.com")))) | max_by((.width // 0) * (.height // 0)) | .url) //
        ((.thumbnails // []) | map(select(.url != null and (.width // 0) > 0 and (.width == .height))) | max_by(.width) | .url) //
        ((.thumbnails // []) | map(select(.url != null and ((.url | tostring) | test("^https?://")))) | last | .url) //
        (if ((.id // "") | tostring | test("^[A-Za-z0-9_-]{11}$")) then ("https://i.ytimg.com/vi/" + (.id | tostring) + "/mqdefault.jpg") else "" end);
      ([.[] | select(type == "object" and .id != null)]) as $entries |
      ((if $pid == "LM" then "Liked Music"
        else (($entries[0].playlist_title // $entries[0].playlist // $fallback_title) | tostring)
        end) | if length > 0 then . else $fallback_title end) as $resolved_title |
      {
        id: $pid,
        title: $resolved_title,
        synced_at: $ts,
        tracks: [$entries[] | {
          id: ("yt:" + .id),
          title: ((.title // "Untitled") | .[0:64]),
          artist: ((.uploader // .channel // "YouTube Music") | .[0:36]),
          url: ("https://music.youtube.com/watch?v=" + .id),
          duration: ((.duration // 0) | tonumber? // 0 | floor),
          thumb: best_thumb,
          thumb_path: ($tdir + "/" + .id + ".jpg"),
          source: (if $pid == "LM" then "liked" else "playlist" end)
        }]
      }
    ' "$tmp_jsonl" > "$tmp_lib" && [ -s "$tmp_lib" ]; then
      mv -f "$tmp_lib" "$cache_f"
      tmp_lib=""
    else
      local msg="Failed to parse ${ptitle} playlist data"
      printf '%s\n' "$msg" > "$STATUS_FILE"
      printf '%s\n' "$msg" >&2
      return 1
    fi

    cnt="$(jq '.tracks | length' "$cache_f" 2>/dev/null || echo 0)"
    resolved_title="$(jq -r '.title // ""' "$cache_f" 2>/dev/null || echo "$ptitle")"
    [ -n "$resolved_title" ] || resolved_title="$ptitle"

    tmp_cat="$(mktemp "${PLAYLISTS_FILE}.tmp.XXXXXX")"
    if jq -c --arg id "$pid" --arg title "$resolved_title" --argjson cnt "$cnt" --arg ts "$now_str" '
      .playlists = (
        if ((.playlists // []) | any(.id == $id)) then
          (.playlists | map(if .id == $id then . + { title: $title, count: $cnt, synced_at: $ts } else . end))
        else
          ((.playlists // []) + [{ id: $id, title: $title, count: $cnt, synced_at: $ts, manual: true, builtin: ($id == "LM") }])
        end
      )
    ' "$PLAYLISTS_FILE" > "$tmp_cat" && [ -s "$tmp_cat" ]; then
      mv -f "$tmp_cat" "$PLAYLISTS_FILE"
      tmp_cat=""
    fi

    if [ "$(active_playlist_id)" = "$pid" ]; then
      tmp_mirror="$(mktemp "${LIB_FILE}.tmp.XXXXXX")"
      cp -f "$cache_f" "$tmp_mirror" && mv -f "$tmp_mirror" "$LIB_FILE"
      tmp_mirror=""
    fi

    local ok_msg="Synced ${resolved_title} (${cnt} tracks · ${now_str})"
    printf '%s\n' "$ok_msg" > "$STATUS_FILE"
    notify_low "YouTube Music Synced" "${resolved_title}: ${cnt} tracks cached locally"
    spawn_detached "$SCRIPT_DIR/media-ctl.sh" prefetch
    printf '%s\n' "$ok_msg"
    return 0
  else
    local err_msg="Sync failed for ${ptitle} (check Firefox YouTube sign-in)"
    [ "$yt_rc" -eq 124 ] && err_msg="Sync timed out for ${ptitle}"
    printf '%s\n' "$err_msg" > "$STATUS_FILE"
    notify_low "Music Sync" "Could not read ${ptitle} — ensure you are signed in to YouTube Music in Firefox."
    printf '%s\n' "$err_msg" >&2
    return 1
  fi
}

run_discover_playlists() {
  ensure_files
  local ff_prof tmp_prof="" tmp_jsonl="" tmp_cat=""

  if ! command -v yt-dlp >/dev/null 2>&1; then
    local msg="yt-dlp not installed"
    printf '%s\n' "$msg" > "$STATUS_FILE"
    rm -f "$BUSY_FILE"
    printf '%s\n' "$msg" >&2
    return 1
  fi

  touch "$BUSY_FILE"
  printf 'Discovering YouTube playlists...\n' > "$STATUS_FILE"

  cleanup_disc() {
    rm -f "${tmp_jsonl:-}" "${tmp_cat:-}" "$BUSY_FILE"
    [ -n "${tmp_prof:-}" ] && rm -rf "$tmp_prof"
  }
  trap cleanup_disc RETURN

  ff_prof="$(find_firefox_profile_dir || true)"
  if [ -z "$ff_prof" ]; then
    local msg="Firefox profile not found"
    printf '%s\n' "$msg" > "$STATUS_FILE"
    printf '%s\n' "$msg" >&2
    return 1
  fi

  tmp_prof="$(mktemp -d /tmp/arzon-yt-cookies-XXXXXX)"
  tmp_jsonl="$(mktemp /tmp/arzon-yt-pl-XXXXXX.jsonl)"
  cp -f "$ff_prof/cookies.sqlite"* "$tmp_prof/" 2>/dev/null || true

  timeout 35 yt-dlp \
    --cookies-from-browser "firefox:${tmp_prof}" \
    --flat-playlist \
    --dump-json \
    --no-warnings \
    "https://www.youtube.com/feed/playlists" > "$tmp_jsonl" 2>/dev/null || true

  if [ -s "$tmp_jsonl" ] && jq -se 'length > 0' "$tmp_jsonl" >/dev/null 2>&1; then
    tmp_cat="$(mktemp "${PLAYLISTS_FILE}.tmp.XXXXXX")"
    if jq -cn --slurpfile cat "$PLAYLISTS_FILE" --slurpfile found "$tmp_jsonl" '
      ($cat[0] // { active_id: "LM", playlists: [] }) as $cur |
      ($cur.playlists // []) as $existing |
      ($existing | map({ key: .id, value: . }) | from_entries) as $emap |
      ($found | map(
        select(type == "object" and (.id // "") != "" and .id != "WL" and .id != "LL" and .id != "LM") |
        {
          id: (.id | tostring),
          title: ((.title // .id) | tostring | .[0:48]),
          count: (if ($emap[.id | tostring] != null) then ($emap[.id | tostring].count // 0) else 0 end),
          synced_at: (if ($emap[.id | tostring] != null) then ($emap[.id | tostring].synced_at // "") else "" end),
          manual: (if ($emap[.id | tostring] != null) then ($emap[.id | tostring].manual // false) else false end),
          builtin: false
        }
      )) as $disc |
      ($disc | map(.id)) as $dids |
      ($emap["LM"] // { id: "LM", title: "Liked Music", count: 0, synced_at: "", manual: false, builtin: true }) as $lm |
      ($existing | map(select(.id != "LM" and (.manual == true) and (($dids | index(.id)) == null)))) as $manuals |
      {
        active_id: ($cur.active_id // "LM"),
        playlists: ([$lm] + $disc + $manuals)
      }
    ' > "$tmp_cat" && [ -s "$tmp_cat" ]; then
      mv -f "$tmp_cat" "$PLAYLISTS_FILE"
      tmp_cat=""
      local pl_cnt ok_msg
      pl_cnt="$(jq '.playlists | length' "$PLAYLISTS_FILE" 2>/dev/null || echo 1)"
      ok_msg="Found ${pl_cnt} playlists in your YouTube library"
      printf '%s\n' "$ok_msg" > "$STATUS_FILE"
      printf '%s\n' "$ok_msg"
      return 0
    fi
  fi

  local err_msg="Could not discover playlists (check Firefox YouTube sign-in)"
  printf '%s\n' "$err_msg" > "$STATUS_FILE"
  printf '%s\n' "$err_msg" >&2
  return 1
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
  return 0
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
  return 0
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
      reduce .[] as $t ({seen:{}, out:[]};
        if ($t.id // "") != "" and (.seen[$t.id] | not) then
          .seen[$t.id] = true | .out += [$t]
        else . end
      ) | .out[] |
      [(.id // ""), (.url // ""), (.thumb // "")] | join("\u001f")
    ' -n 2>/dev/null | while IFS=$'\x1f' read -r tid url thumb; do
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

mpv_ipc_cmd() {
  local payload="$1"
  [ -S "$MPV_SOCK" ] || return 1
  if [ -n "$PY_BIN" ]; then
    "$PY_BIN" - "$MPV_SOCK" "$payload" <<'PY' 2>/dev/null && return 0
import socket, sys
sock_p, payload = sys.argv[1], sys.argv[2]
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.settimeout(0.4)
s.connect(sock_p)
s.sendall((payload + "\n").encode("utf-8"))
s.close()
PY
  fi
  if command -v socat >/dev/null 2>&1; then
    printf '%s\n' "$payload" | timeout 0.5 socat -T 0.1 - "UNIX-CONNECT:${MPV_SOCK}" >/dev/null 2>&1 && return 0
  fi
  return 1
}

mpv_is_alive() {
  [ -S "$MPV_SOCK" ] || return 1
  local pid=""
  if [ -r "$MPV_PID_FILE" ]; then
    IFS= read -r pid < "$MPV_PID_FILE" || pid=""
    [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null && return 0
  fi
  pgrep -f "input-ipc-server=${MPV_SOCK}" >/dev/null 2>&1
}

playlist_ctx_signature() {
  local ctx="$1" count="$2"
  local shuf="false" apid="LM" lm=0 fm=0 sm=0 qm=0
  if [ -r "$SHUFFLE_FLAG_FILE" ] && [ "$(tr -d '[:space:]' < "$SHUFFLE_FLAG_FILE" 2>/dev/null || true)" = "true" ]; then
    shuf="true"
  fi
  apid="$(active_playlist_id)"
  [ -f "$LIB_FILE" ] && lm="$(stat -c '%Y:%s' "$LIB_FILE" 2>/dev/null || echo 0)"
  [ -f "$FAV_FILE" ] && fm="$(stat -c '%Y:%s' "$FAV_FILE" 2>/dev/null || echo 0)"
  [ -f "$SEARCH_FILE" ] && sm="$(stat -c '%Y:%s' "$SEARCH_FILE" 2>/dev/null || echo 0)"
  [ -f "$QUEUE_FILE" ] && qm="$(stat -c '%Y:%s' "$QUEUE_FILE" 2>/dev/null || echo 0)"
  printf '%s|%s|%s|%s|%s|%s|%s|%s' "$ctx" "$apid" "$shuf" "$count" "$lm" "$fm" "$sm" "$qm"
}

acquire_mpv_lock() {
  if command -v flock >/dev/null 2>&1; then
    exec 7>"$MPV_ACTION_LOCK"
    flock -w 2 7 || true
  fi
}

release_mpv_lock() {
  exec 7>&- 2>/dev/null || true
}

write_mpv_state_atomic() {
  local state_val="${1:-loading}" url_val="${2:-}" tmp_st
  tmp_st="$(mktemp "${MPV_STATE_FILE}.tmp.XXXXXX")"
  if jq -cn \
    --arg st "$state_val" \
    --arg url "$url_val" \
    --argjson ts "$(date +%s)" \
    '{pid:0, state:$st, error:"", consecutive_errors:0, vol:100, muted:false, paused:false, idle:false, pos:0, dur:0, playlist_pos:0, playlist_count:0, url:$url, ts:$ts}' \
    > "$tmp_st" 2>/dev/null && [ -s "$tmp_st" ]; then
    mv -f "$tmp_st" "$MPV_STATE_FILE"
  else
    rm -f "$tmp_st"
  fi
}

stop_mpv() {
  local pid=""
  if [ -r "$MPV_PID_FILE" ]; then
    IFS= read -r pid < "$MPV_PID_FILE" || pid=""
    rm -f "$MPV_PID_FILE"
  fi
  [ -n "$pid" ] && kill -TERM "$pid" 2>/dev/null || true
  pkill -TERM -f "input-ipc-server=${MPV_SOCK}" 2>/dev/null || true

  # Wait cleanly up to ~400ms so old mpv releases IPC socket and cannot clobber new state
  local i=0
  while [ "$i" -lt 10 ]; do
    local alive=false
    [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null && alive=true
    pgrep -f "input-ipc-server=${MPV_SOCK}" >/dev/null 2>&1 && alive=true
    [ "$alive" = false ] && break
    sleep 0.04
    i=$(( i + 1 ))
  done
  [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null && kill -KILL "$pid" 2>/dev/null || true
  pkill -KILL -f "input-ipc-server=${MPV_SOCK}" 2>/dev/null || true
  rm -f "$MPV_SOCK" "$MPV_STATE_FILE" "$MPV_PLAYLIST_CTX_FILE"
}

normalize_play_url() {
  local raw="${1:-}"
  case "$raw" in
    https://music.youtube.com/watch\?*)
      printf 'https://www.youtube.com/watch?%s' "${raw#https://music.youtube.com/watch?}"
      ;;
    *)
      printf '%s' "$raw"
      ;;
  esac
}

launch_mpv_single() {
  local display_title="$1" raw_url="$2"
  local url
  url="$(normalize_play_url "$raw_url")"
  write_mpv_state_atomic "loading" "$url"
  spawn_detached bash -c '
    mpv --no-video --no-terminal --force-window=no \
      --keep-open=no --idle=no --loop-playlist=no \
      --force-media-title="$1" \
      --input-ipc-server="'"$MPV_SOCK"'" \
      --script="'"$MPV_GUARD_SCRIPT"'" \
      --ytdl-format="'"$MPV_YTDL_FORMAT"'" \
      --ytdl-raw-options-append="'"$MPV_YTDL_EXTRACTOR_ARGS"'" \
      --ytdl-raw-options-append="no-playlist=" \
      --stream-lavf-o="'"$MPV_LAVF_RECONNECT"'" \
      --cache=yes --demuxer-max-bytes=32MiB --demuxer-readahead-secs=20 \
      "$2" </dev/null >/dev/null 2>&1 &
    printf "%s\n" "$!" > "'"$MPV_PID_FILE"'"
  ' _ "$display_title" "$url"
}

launch_mpv_playlist() {
  local start_idx="${1:-0}" first_url="${2:-}"
  write_mpv_state_atomic "loading" "$(normalize_play_url "$first_url")"
  spawn_detached bash -c '
    mpv --no-video --no-terminal --force-window=no \
      --keep-open=no --idle=no --loop-playlist=no \
      --prefetch-playlist=yes \
      --input-ipc-server="'"$MPV_SOCK"'" \
      --script="'"$MPV_GUARD_SCRIPT"'" \
      --ytdl-format="'"$MPV_YTDL_FORMAT"'" \
      --ytdl-raw-options-append="'"$MPV_YTDL_EXTRACTOR_ARGS"'" \
      --ytdl-raw-options-append="no-playlist=" \
      --stream-lavf-o="'"$MPV_LAVF_RECONNECT"'" \
      --cache=yes --demuxer-max-bytes=32MiB --demuxer-readahead-secs=20 \
      --playlist-start="$1" \
      --playlist="'"$PLAYLIST_FILE"'" </dev/null >/dev/null 2>&1 &
    printf "%s\n" "$!" > "'"$MPV_PID_FILE"'"
  ' _ "$start_idx"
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
  acquire_mpv_lock
  stop_mpv
  [ -n "$tid" ] && printf '%s\n' "$tid" > "$CURRENT_ID_FILE"
  ensure_current_art_async "$tid" "$url" "$thumb"
  local display_title="$title"
  [ -n "$artist" ] && [ "$artist" != "YouTube Music" ] && display_title="${title} — ${artist}"

  launch_mpv_single "$display_title" "$url"

  printf 'mpv\n' > "$PLAYER_FILE"
  printf 'Playing: %s\n' "$title" > "$STATUS_FILE"
  release_mpv_lock
  push_music_status
  notify_media_listener
}

queue_track() {
  local raw_url="$1" title="${2:-Track}" artist="${3:-YouTube Music}" thumb="${4:-}" tid="${5:-}"
  local url payload
  url="$(normalize_play_url "$raw_url")"
  [ -n "$url" ] || return 1
  if [ -S "$MPV_SOCK" ]; then
    payload="$(jq -cn --arg u "$url" '{command:["loadfile",$u,"insert-next-play"]}')"
    if mpv_ipc_cmd "$payload"; then
      printf 'Queued next: %s\n' "$title" > "$STATUS_FILE"
      notify_low "Music Queue" "Up next: ${title}"
      push_music_status
      return 0
    fi
  fi
  play_track "$url" "$title" "$artist" "$thumb" "$tid"
}

emit_filtered_library_array() {
  local respect_queue="${1:-false}"
  ensure_files
  local local_json shuffle_on=false
  if [ "$respect_queue" = "true" ] && [ -r "$SHUFFLE_FLAG_FILE" ] && [ "$(tr -d '[:space:]' < "$SHUFFLE_FLAG_FILE" 2>/dev/null || true)" = "true" ]; then
    shuffle_on=true
  fi
  local_json="$(scan_local_music_json)"
  jq -cn \
    --argjson shuffle_on "$shuffle_on" \
    --slurpfile lib "$LIB_FILE" \
    --slurpfile fav "$FAV_FILE" \
    --slurpfile qids "$QUEUE_FILE" \
    --argjson loc "$local_json" '
    ($fav[0] // []) as $favs |
    (($lib[0].tracks // []) + $loc) as $raw_lib |
    (reduce ($favs + $raw_lib)[] as $t ({seen:{}, out:[]};
      if .seen[$t.id] then .
      else .seen[$t.id] = true | .out += [$t] end
    )).out as $merged |
    ($qids[0] // []) as $queue_order |
    if ($shuffle_on and ($queue_order | length) > 0) then
      ($merged | map({key: .id, value: .}) | from_entries) as $by_id |
      ([ $queue_order[] | $by_id[.] | select(. != null) ]) as $in_q |
      ($in_q | map({key: .id, value: true}) | from_entries) as $in_q_map |
      ($in_q + [ $merged[] | select($in_q_map[.id] != true) ])
    else $merged end
  '
}

write_m3u_from_tracks_json() {
  local tracks_json="$1" target="$2" tmp_pl
  tmp_pl="$(mktemp "${target}.tmp.XXXXXX")"
  if {
    printf '#EXTM3U\n'
    printf '%s' "$tracks_json" | jq -r '.[] | select((.url // "") != "") |
      ((.title // "Untitled") | gsub("[\r\n]"; " ")) as $ti |
      ((.artist // "") | gsub("[\r\n]"; " ")) as $ar |
      ((.url // "") | sub("^https://music\\.youtube\\.com/watch\\?"; "https://www.youtube.com/watch?")) as $u |
      "#EXTINF:-1," + (if ($ar != "" and $ar != "YouTube Music" and $ar != "Local Music") then ($ti + " — " + $ar) else $ti end) + "\n" + $u'
  } > "$tmp_pl" && [ -s "$tmp_pl" ]; then
    mv -f "$tmp_pl" "$target"
  else
    rm -f "$tmp_pl"
    return 1
  fi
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
  acquire_mpv_lock

  local tracks_json=""
  if [ "$ctx" = "search" ]; then
    tracks_json="$(jq -c '. // []' "$SEARCH_FILE" 2>/dev/null || echo '[]')"
  else
    tracks_json="$(emit_filtered_library_array true)"
  fi

  local count=0 start_idx=0 url="" title="" artist="" thumb=""
  IFS=$'\x1f' read -r count start_idx url title artist thumb < <(
    printf '%s' "$tracks_json" | jq -r --arg id "$tid" '
      length as $cnt |
      if $cnt == 0 then
        "0\u001f0\u001f\u001f\u001f\u001f"
      else
        (([.[].id] | index($id)) // 0) as $idx |
        (.[$idx] // .[0]) as $tr |
        [($cnt | tostring), ($idx | tostring), ($tr.url // ""), ($tr.title // "Music"), ($tr.artist // "YouTube Music"), ($tr.thumb // "")] | join("\u001f")
      end
    ' 2>/dev/null || printf '0\x1f0\x1f\x1f\x1f\x1f'
  )
  case "$count" in ''|*[!0-9]*) count=0 ;; esac
  case "$start_idx" in ''|*[!0-9]*) start_idx=0 ;; esac

  if [ "$count" -eq 0 ]; then
    release_mpv_lock
    local tr_json
    tr_json="$(lookup_track_by_id "$tid")"
    [ -n "$tr_json" ] || return 0
    IFS=$'\x1f' read -r url title artist thumb < <(
      printf '%s' "$tr_json" | jq -r '[
        (.url // ""),
        (if (.title // "") != "" then .title else "Music" end),
        (if (.artist // "") != "" then .artist else "YouTube Music" end),
        (.thumb // "")
      ] | join("\u001f")'
    )
    play_track "$url" "$title" "$artist" "$thumb" "$tid"
    return 0
  fi

  local ctx_sig prev_sig=""
  ctx_sig="$(playlist_ctx_signature "$ctx" "$count")"
  [ -r "$MPV_PLAYLIST_CTX_FILE" ] && IFS= read -r prev_sig < "$MPV_PLAYLIST_CTX_FILE" || prev_sig=""

  printf '%s\n' "$tid" > "$CURRENT_ID_FILE"
  ensure_current_art_async "$tid" "$url" "$thumb"

  # Fast-path: jump in-place via mpv IPC when the same playlist is already running (zero restart)
  local jumped=false
  if [ "$ctx_sig" = "$prev_sig" ] && [ -s "$PLAYLIST_FILE" ] && mpv_is_alive; then
    local norm_url jump_payload
    norm_url="$(normalize_play_url "$url")"
    write_mpv_state_atomic "loading" "$norm_url"
    jump_payload="$(jq -cn --argjson idx "$start_idx" '{command:["playlist-play-index",$idx]}')"
    if mpv_ipc_cmd "$jump_payload"; then
      mpv_ipc_cmd '{"command":["set_property","pause",false]}' >/dev/null 2>&1 || true
      jumped=true
    fi
  fi

  if [ "$jumped" != true ]; then
    write_m3u_from_tracks_json "$tracks_json" "$PLAYLIST_FILE"
    stop_mpv
    printf '%s\n' "$ctx_sig" > "$MPV_PLAYLIST_CTX_FILE"
    launch_mpv_playlist "$start_idx" "$url"
  fi

  printf 'mpv\n' > "$PLAYER_FILE"
  printf 'Playing (%s/%s): %s\n' "$(( start_idx + 1 ))" "$count" "$title" > "$STATUS_FILE"
  release_mpv_lock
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
  acquire_mpv_lock
  local tracks_json count
  tracks_json="$(emit_filtered_library_array false)"
  count="$(printf '%s' "$tracks_json" | jq 'length' 2>/dev/null || echo 0)"
  if [ "$count" -eq 0 ]; then
    release_mpv_lock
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
  IFS=$'\x1f' read -r first_id first_url first_title first_thumb < <(
    printf '%s' "$tracks_json" | jq -r '.[0] | [.id // "", .url // "", .title // "Music", .thumb // ""] | join("\u001f")'
  )

  write_m3u_from_tracks_json "$tracks_json" "$PLAYLIST_FILE"
  stop_mpv
  playlist_ctx_signature "library" "$count" > "$MPV_PLAYLIST_CTX_FILE"
  [ -n "$first_id" ] && printf '%s\n' "$first_id" > "$CURRENT_ID_FILE"
  ensure_current_art_async "$first_id" "$first_url" "$first_thumb"

  launch_mpv_playlist 0 "$first_url"

  printf 'mpv\n' > "$PLAYER_FILE"
  if [ "$do_shuffle" = "true" ]; then
    printf 'Shuffled (%s tracks) · %s\n' "$count" "$first_title" > "$STATUS_FILE"
  else
    printf 'Playing (%s tracks) · %s\n' "$count" "$first_title" > "$STATUS_FILE"
  fi
  release_mpv_lock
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
    local tmp_p="${pending}.tmp.$$"
    printf '%s\n' "$val" > "$tmp_p" && mv -f "$tmp_p" "$pending" || rm -f "$tmp_p"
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
    local tmp_p="${pending}.tmp.$$"
    printf '%s\n' "$val" > "$tmp_p" && mv -f "$tmp_p" "$pending" || rm -f "$tmp_p"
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
  case "$secs" in ''|*[!0-9]*) secs=0 ;; esac
  if [[ "$pl" == mpv* ]] && [ -S "$MPV_SOCK" ]; then
    mpv_ipc_cmd "{\"command\":[\"seek\",${secs},\"absolute\"]}" && return 0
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
    local tmp_p="${pending}.tmp.$$"
    printf '%s\n' "$val" > "$tmp_p" && mv -f "$tmp_p" "$pending" || rm -f "$tmp_p"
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
    local tmp_p="${pending}.tmp.$$"
    printf '%s\n' "$val" > "$tmp_p" && mv -f "$tmp_p" "$pending" || rm -f "$tmp_p"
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

  library-json)
    emit_library_json
    ;;

  set-tab)
    tab="${2:-now}"
    case "$tab" in now|music) ;; *) tab="now" ;; esac
    if [ "$tab" = "music" ]; then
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
    pref_pl=""
    [ -r "$PLAYER_FILE" ] && IFS= read -r pref_pl < "$PLAYER_FILE" || pref_pl=""
    if { [ -z "$pref_pl" ] || [[ "$pref_pl" == mpv* ]]; } && mpv_is_alive && mpv_ipc_cmd '{"command":["cycle","pause"]}'; then
      :
    else
      pl="$(active_player)"
      if [[ "$pl" == mpv* ]] && [ -S "$MPV_SOCK" ] && mpv_ipc_cmd '{"command":["cycle","pause"]}'; then
        :
      elif [ -n "$pl" ]; then
        timeout 1.5 playerctl -p "$pl" play-pause >/dev/null 2>&1 || true
      else
        timeout 1.5 playerctl play-pause >/dev/null 2>&1 || true
      fi
    fi
    notify_media_listener
    ;;

  next)
    pref_pl=""
    [ -r "$PLAYER_FILE" ] && IFS= read -r pref_pl < "$PLAYER_FILE" || pref_pl=""
    if { [ -z "$pref_pl" ] || [[ "$pref_pl" == mpv* ]]; } && mpv_is_alive && mpv_ipc_cmd '{"command":["playlist-next"]}'; then
      :
    else
      pl="$(active_player)"
      if [[ "$pl" == mpv* ]] && [ -S "$MPV_SOCK" ] && mpv_ipc_cmd '{"command":["playlist-next"]}'; then
        :
      elif [ -n "$pl" ]; then
        timeout 1.5 playerctl -p "$pl" next >/dev/null 2>&1 || true
      else
        timeout 1.5 playerctl next >/dev/null 2>&1 || true
      fi
    fi
    notify_media_listener
    ;;

  prev)
    pref_pl=""
    [ -r "$PLAYER_FILE" ] && IFS= read -r pref_pl < "$PLAYER_FILE" || pref_pl=""
    if { [ -z "$pref_pl" ] || [[ "$pref_pl" == mpv* ]]; } && mpv_is_alive && mpv_ipc_cmd '{"command":["playlist-prev"]}'; then
      :
    else
      pl="$(active_player)"
      if [[ "$pl" == mpv* ]] && [ -S "$MPV_SOCK" ] && mpv_ipc_cmd '{"command":["playlist-prev"]}'; then
        :
      elif [ -n "$pl" ]; then
        timeout 1.5 playerctl -p "$pl" previous >/dev/null 2>&1 || true
      else
        timeout 1.5 playerctl previous >/dev/null 2>&1 || true
      fi
    fi
    notify_media_listener
    ;;

  seek)
    val="$(printf '%.0f' "${2:-0}" 2>/dev/null || echo 0)"
    case "$val" in ''|*[!0-9]*) val=0 ;; esac
    pref_pl=""
    [ -r "$PLAYER_FILE" ] && IFS= read -r pref_pl < "$PLAYER_FILE" || pref_pl=""
    if { [ -z "$pref_pl" ] || [ "$pref_pl" = "mpv" ]; } && [ -S "$MPV_SOCK" ] && mpv_ipc_cmd "{\"command\":[\"seek\",${val},\"absolute\"]}"; then
      :
    else
      pl="$(active_player)"
      apply_seek_exact "$val" "$pl"
    fi
    notify_media_listener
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
    ;;

  search)
    query="${2:-}"
    if [ -z "$query" ]; then
      printf '[]\n' > "$SEARCH_FILE"
      rm -f "$BUSY_FILE"
      printf 'Search cleared\n'
      exit 0
    fi
    if ! command -v yt-dlp >/dev/null 2>&1; then
      printf 'yt-dlp not installed\n' > "$STATUS_FILE"
      rm -f "$BUSY_FILE"
      printf 'yt-dlp not installed\n' >&2
      exit 1
    fi
    touch "$BUSY_FILE"
    printf 'Searching "%s"...\n' "$query" > "$STATUS_FILE"
    raw="$(timeout 25 yt-dlp --flat-playlist --dump-single-json --no-warnings "ytsearch8:${query}" 2>/dev/null || true)"
    if [ -n "$raw" ] && printf '%s' "$raw" | jq -e '.entries' >/dev/null 2>&1; then
      tmp_sr="$(mktemp "${SEARCH_FILE}.tmp.XXXXXX")"
      if printf '%s' "$raw" | jq -c --arg tdir "$THUMB_CACHE_DIR" '
        def best_thumb:
          (if ((.thumbnail // "") | tostring | test("^https?://")) then (.thumbnail | tostring) else null end) //
          ((.thumbnails // []) | map(select(.url != null and (.url | test("googleusercontent\\.com")))) | max_by((.width // 0) * (.height // 0)) | .url) //
          ((.thumbnails // []) | map(select(.url != null and (.width // 0) > 0 and (.width == .height))) | max_by(.width) | .url) //
          ((.thumbnails // []) | map(select(.url != null and ((.url | tostring) | test("^https?://")))) | last | .url) //
          (if ((.id // "") | tostring | test("^[A-Za-z0-9_-]{11}$")) then ("https://i.ytimg.com/vi/" + (.id | tostring) + "/mqdefault.jpg") else "" end);
        [(.entries // [])[] | select(.id != null) | {
          id: ("yt:" + .id),
          title: ((.title // "Untitled") | .[0:44]),
          artist: ((.uploader // .channel // "YouTube") | .[0:28]),
          url: ("https://music.youtube.com/watch?v=" + .id),
          duration: ((.duration // 0) | tonumber? // 0 | floor),
          thumb: best_thumb,
          thumb_path: ($tdir + "/" + .id + ".jpg"),
          source: "search"
        }]
      ' > "$tmp_sr" && [ -s "$tmp_sr" ]; then
        mv -f "$tmp_sr" "$SEARCH_FILE"
      else
        rm -f "$tmp_sr"
      fi
      cnt="$(jq 'length' "$SEARCH_FILE" 2>/dev/null || echo 0)"
      printf 'Found %s tracks for "%s"\n' "$cnt" "$query" > "$STATUS_FILE"
      rm -f "$BUSY_FILE"
      spawn_detached "$SCRIPT_DIR/media-ctl.sh" prefetch
      printf 'Found %s tracks for "%s"\n' "$cnt" "$query"
      exit 0
    else
      printf '[]\n' > "$SEARCH_FILE"
      printf 'No results for "%s"\n' "$query" > "$STATUS_FILE"
      rm -f "$BUSY_FILE"
      printf 'No results for "%s"\n' "$query"
      exit 0
    fi
    ;;

  _search-worker)
    exec "$0" search "${2:-}"
    ;;

  sync)
    run_sync_playlist "${2:-}"
    exit $?
    ;;

  _sync-worker)
    run_sync_playlist "${2:-}"
    exit $?
    ;;

  discover-playlists)
    run_discover_playlists
    exit $?
    ;;

  _discover-playlists-worker)
    run_discover_playlists
    exit $?
    ;;

  select-playlist)
    ensure_files
    pid="$(sanitize_playlist_id "${2:-}")"
    [ -n "$pid" ] || exit 0
    tmp_cat="$(mktemp "${PLAYLISTS_FILE}.tmp.XXXXXX")"
    jq -c --arg id "$pid" '.active_id = $id' "$PLAYLISTS_FILE" > "$tmp_cat" && mv -f "$tmp_cat" "$PLAYLISTS_FILE"
    activate_playlist_cache "$pid"
    ptitle="$(playlist_title_for "$pid")"
    cnt="$(jq '.tracks | length' "$LIB_FILE" 2>/dev/null || echo 0)"
    if [ "$cnt" -eq 0 ]; then
      printf 'Selected %s (not synced yet)\n' "$ptitle" > "$STATUS_FILE"
      printf 'NEEDS_SYNC:%s\n' "$pid"
    else
      printf '%s (%s tracks)\n' "$ptitle" "$cnt" > "$STATUS_FILE"
      printf 'OK:%s:%s\n' "$pid" "$cnt"
    fi
    ;;

  add-playlist)
    ensure_files
    pid="$(sanitize_playlist_id "${2:-}")"
    if [ -z "$pid" ]; then
      printf 'Invalid playlist URL or ID\n' > "$STATUS_FILE"
      printf 'Invalid playlist URL or ID\n' >&2
      exit 1
    fi
    tmp_cat="$(mktemp "${PLAYLISTS_FILE}.tmp.XXXXXX")"
    jq -c --arg id "$pid" '
      .active_id = $id |
      .playlists = (
        if ((.playlists // []) | any(.id == $id)) then
          .playlists
        else
          ((.playlists // []) + [{ id: $id, title: (if $id == "LM" then "Liked Music" else $id end), count: 0, synced_at: "", manual: ($id != "LM"), builtin: ($id == "LM") }])
        end
      )
    ' "$PLAYLISTS_FILE" > "$tmp_cat" && mv -f "$tmp_cat" "$PLAYLISTS_FILE"
    activate_playlist_cache "$pid"
    run_sync_playlist "$pid"
    exit $?
    ;;

  remove-playlist)
    ensure_files
    pid="$(sanitize_playlist_id "${2:-}")"
    if [ -z "$pid" ] || [ "$pid" = "LM" ]; then
      exit 0
    fi
    cur_active="$(active_playlist_id)"
    tmp_cat="$(mktemp "${PLAYLISTS_FILE}.tmp.XXXXXX")"
    jq -c --arg id "$pid" '
      .playlists = ((.playlists // []) | map(select(.id != $id or .builtin == true))) |
      .active_id = (if .active_id == $id then "LM" else .active_id end)
    ' "$PLAYLISTS_FILE" > "$tmp_cat" && mv -f "$tmp_cat" "$PLAYLISTS_FILE"
    rm -f "$(playlist_cache_file "$pid")"
    if [ "$cur_active" = "$pid" ]; then
      activate_playlist_cache "LM"
    fi
    printf 'Removed playlist\n' > "$STATUS_FILE"
    push_music_ui all
    ;;

  mark-watched)
    vid="${2:-}"
    vid="${vid#yt:}"
    vid="$(printf '%s' "$vid" | tr -cd 'A-Za-z0-9_-')"
    [ "${#vid}" -ge 6 ] || exit 1
    command -v yt-dlp >/dev/null 2>&1 || exit 1
    ff_prof="$(find_firefox_profile_dir || true)"
    [ -n "$ff_prof" ] || exit 1
    tmp_prof="$(mktemp -d /tmp/arzon-yt-watch-XXXXXX)"
    trap 'rm -rf "${tmp_prof:-}"' EXIT
    cp -f "$ff_prof/cookies.sqlite"* "$tmp_prof/" 2>/dev/null || true
    rc=0
    timeout 25 yt-dlp \
      --quiet \
      --no-warnings \
      --simulate \
      --mark-watched \
      --cookies-from-browser "firefox:${tmp_prof}" \
      "https://music.youtube.com/watch?v=${vid}" >/dev/null 2>&1 || rc=$?
    rm -rf "$tmp_prof"
    tmp_prof=""
    if [ "$rc" -eq 0 ]; then
      printf 'OK\n'
      exit 0
    fi
    exit "$rc"
    ;;

  play)
    play_track "${2:-}" "${3:-Music}" "${4:-YouTube Music}" "${5:-}" "${6:-}"
    ;;

  stop-mpv)
    acquire_mpv_lock
    stop_mpv
    release_mpv_lock
    ;;

  play-from)
    play_from_context "${2:-library}" "${3:-}"
    ;;

  play-id)
    tid="${2:-}"
    [ -z "$tid" ] && exit 0
    tr_json="$(lookup_track_by_id "$tid")"
    [ -n "$tr_json" ] || exit 0
    IFS=$'\x1f' read -r url title artist thumb < <(
      printf '%s' "$tr_json" | jq -r '[
        (.url // ""),
        (if (.title // "") != "" then .title else "Music" end),
        (if (.artist // "") != "" then .artist else "YouTube Music" end),
        (.thumb // "")
      ] | join("\u001f")'
    )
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
    IFS=$'\x1f' read -r url title artist thumb < <(
      printf '%s' "$tr_json" | jq -r '[
        (.url // ""),
        (if (.title // "") != "" then .title else "Track" end),
        (if (.artist // "") != "" then .artist else "YouTube Music" end),
        (.thumb // "")
      ] | join("\u001f")'
    )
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
    IFS=$'\x1f' read -r title artist url thumb < <(
      printf '%s' "$tr_json" | jq -r '[
        (if (.title // "") != "" then .title else "Untitled" end),
        (if (.artist // "") != "" then .artist else "Music" end),
        (.url // ""),
        (.thumb // "")
      ] | join("\u001f")'
    )
    toggle_favorite "$tid" "$title" "$artist" "$url" "$thumb"
    ;;
esac
