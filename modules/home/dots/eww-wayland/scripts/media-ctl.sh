#!/usr/bin/env bash
# Async media controller for arzon-media:
# - MPRIS player selector & playback controls (mpv, firefox, kdeconnect, etc.)
# - Inline YouTube Music search (yt-dlp ytsearch8)
# - Liked Music sync (yt-dlp + Firefox cookies copied to /tmp to avoid DB lock) + ~/Music fallback
# - Background mpv playback (--no-video + mpv-mpris + IPC socket for queue/shuffle/next)
set -u
export LC_NUMERIC=C
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EWW_CFG="${ARZON_EWW_WL_CFG:-$HOME/.config/eww-wayland}"
[ -d "$EWW_CFG" ] || EWW_CFG="$(cd "$SCRIPT_DIR/.." && pwd)"

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
PLAYER_FILE="$STATE_DIR/media-player"
LIB_FILE="$STATE_DIR/music-library.json"
FAV_FILE="$STATE_DIR/music-favorites.json"
SEARCH_FILE="/tmp/arzon-wl-music-search.json"
FILTER_FILE="/tmp/arzon-wl-music-filter"
STATUS_FILE="/tmp/arzon-wl-music-status"
BUSY_FILE="/tmp/arzon-wl-music-busy"
MPV_PID_FILE="/tmp/arzon-wl-mpv.pid"
MPV_SOCK="/tmp/arzon-mpv.sock"
MPV_ART_FILE="/tmp/arzon-mpv-art"
ART_DIR="/tmp/arzon-eww-art"

mkdir -p "$STATE_DIR" "$ART_DIR" "$HOME/Music"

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
  find "$HOME/Music" -maxdepth 3 -type f \
    \( -iname '*.mp3' -o -iname '*.flac' -o -iname '*.ogg' -o -iname '*.opus' -o -iname '*.m4a' -o -iname '*.wav' \) \
    2>/dev/null | sort | head -n 120 | jq -R . | jq -cs '
      map(
        . as $p |
        ($p | split("/") | last | sub("\\.[^.]+$"; "")) as $name |
        {
          id: ("local:" + $p),
          title: $name,
          artist: "Local Music",
          url: $p,
          thumb: "",
          source: "local"
        }
      )
    '
}

emit_music_json() {
  ensure_files
  local busy=false status_msg="" filter_q=""
  [ -f "$BUSY_FILE" ] && busy=true
  [ -r "$STATUS_FILE" ] && IFS= read -r status_msg < "$STATUS_FILE" || status_msg=""
  [ -r "$FILTER_FILE" ] && IFS= read -r filter_q < "$FILTER_FILE" || filter_q=""
  local local_json
  local_json="$(scan_local_music_json)"

  jq -cn \
    --argjson busy "$busy" \
    --arg status_msg "$status_msg" \
    --arg filter_q "$filter_q" \
    --slurpfile lib "$LIB_FILE" \
    --slurpfile fav "$FAV_FILE" \
    --slurpfile srch "$SEARCH_FILE" \
    --argjson loc "$local_json" '
    ($fav[0] // []) as $favs |
    ($favs | map(.id)) as $fav_ids |
    (($lib[0].tracks // []) + $loc) as $raw_lib |
    (reduce ($favs + $raw_lib)[] as $t ({seen:[], out:[]};
      if (.seen | index($t.id)) == null then
        .seen += [$t.id] |
        .out += [$t + {fav: (($fav_ids | index($t.id)) != null)}]
      else . end
    )).out as $merged |
    ($filter_q | ascii_downcase) as $fq |
    (if ($fq | length) > 0 then
      [$merged[] | select(((.title // "") + " " + (.artist // "")) | ascii_downcase | contains($fq))]
     else $merged end) as $filtered |
    [($srch[0] // [])[] | . + {fav: (($fav_ids | index(.id)) != null)}] as $sres |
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

stop_mpv() {
  if [ -r "$MPV_PID_FILE" ]; then
    local pid=""
    IFS= read -r pid < "$MPV_PID_FILE" || pid=""
    [ -n "$pid" ] && kill -TERM "$pid" 2>/dev/null || true
    rm -f "$MPV_PID_FILE"
  fi
  rm -f "$MPV_SOCK"
}

cache_thumb_async() {
  local thumb="$1"
  [ -n "$thumb" ] || { rm -f "$MPV_ART_FILE"; return 0; }
  local hash file
  hash="$(printf '%s' "$thumb" | sha256sum | cut -d' ' -f1)"
  file="${ART_DIR}/${hash}.img"
  spawn_detached bash -c '
    [ -s "'"$file"'" ] || timeout 4 curl -fsSL --max-time 4 "'"$thumb"'" -o "'"$file"'" 2>/dev/null || rm -f "'"$file"'"
    [ -s "'"$file"'" ] && printf "%s\n" "'"$file"'" > "'"$MPV_ART_FILE"'"
  '
}

play_track() {
  local url="$1" title="${2:-Music}" artist="${3:-YouTube Music}" thumb="${4:-}"
  if ! command -v mpv >/dev/null 2>&1; then
    printf 'mpv not installed yet — run nh os switch\n' > "$STATUS_FILE"
    notify_low "Music" "mpv is not installed yet — run nh os switch first."
    push_music_ui
    return 1
  fi
  stop_mpv
  cache_thumb_async "$thumb"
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
  local url="$1" title="${2:-Track}"
  if [ -S "$MPV_SOCK" ] && command -v python3 >/dev/null 2>&1 || command -v arzon-python-gtk3 >/dev/null 2>&1; then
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
  play_track "$url" "$title"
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
  local pl_file="/tmp/arzon-wl-playlist.m3u"
  emit_music_json | jq -r '.library_items[].url' > "$pl_file"
  if [ ! -s "$pl_file" ]; then
    printf 'Library empty — click Sync or favorite a track\n' > "$STATUS_FILE"
    notify_low "Music" "Your library is empty — Sync Liked Music or add tracks to ~/Music."
    push_music_ui
    return 0
  fi
  stop_mpv
  local extra_arg=()
  [ "$do_shuffle" = "true" ] && extra_arg=(--shuffle)
  spawn_detached bash -c '
    mpv --no-video --no-terminal \
      --input-ipc-server="'"$MPV_SOCK"'" \
      --ytdl-format="bestaudio/best" \
      "$@" \
      --playlist="'"$pl_file"'" </dev/null >/dev/null 2>&1 &
    printf "%s\n" "$!" > "'"$MPV_PID_FILE"'"
  ' _ "${extra_arg[@]}"

  printf 'mpv\n' > "$PLAYER_FILE"
  if [ "$do_shuffle" = "true" ]; then
    printf 'Shuffling library...\n' > "$STATUS_FILE"
  else
    printf 'Playing library...\n' > "$STATUS_FILE"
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
    [ "$tab" = "music" ] && push_music_ui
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
      printf '%s' "$raw" | jq -c '
        [(.entries // [])[] | select(.id != null) | {
          id: ("yt:" + .id),
          title: ((.title // "Untitled") | .[0:44]),
          artist: ((.uploader // .channel // "YouTube") | .[0:28]),
          url: ("https://music.youtube.com/watch?v=" + .id),
          thumb: ((.thumbnails // [])[-1].url // ("https://i.ytimg.com/vi/" + .id + "/hqdefault.jpg")),
          source: "search"
        }]
      ' > "$SEARCH_FILE"
      cnt="$(jq 'length' "$SEARCH_FILE" 2>/dev/null || echo 0)"
      printf 'Found %s tracks for "%s"\n' "$cnt" "$query" > "$STATUS_FILE"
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
      printf '%s' "$raw" | jq -c --arg ts "$now_str" '{
        synced_at: $ts,
        tracks: [(.entries // [])[] | select(.id != null) | {
          id: ("yt:" + .id),
          title: ((.title // "Untitled") | .[0:44]),
          artist: ((.uploader // .channel // "YouTube Music") | .[0:28]),
          url: ("https://music.youtube.com/watch?v=" + .id),
          thumb: ((.thumbnails // [])[-1].url // ("https://i.ytimg.com/vi/" + .id + "/hqdefault.jpg")),
          source: "liked"
        }]
      }' > "$tmp_lib" && mv -f "$tmp_lib" "$LIB_FILE"
      cnt="$(jq '.tracks | length' "$LIB_FILE" 2>/dev/null || echo 0)"
      printf 'Synced %s Liked Music tracks (%s)\n' "$cnt" "$now_str" > "$STATUS_FILE"
      notify_low "YouTube Music Synced" "${cnt} Liked Music tracks cached locally"
    else
      printf 'Sync failed (sign into music.youtube.com in Firefox)\n' > "$STATUS_FILE"
      notify_low "Music Sync" "Could not read Liked Music — ensure you are signed in to YouTube Music in Firefox."
    fi
    rm -f "$BUSY_FILE"
    push_music_ui
    ;;

  play)
    play_track "${2:-}" "${3:-Music}" "${4:-YouTube Music}" "${5:-}"
    ;;

  queue)
    queue_track "${2:-}" "${3:-Track}"
    ;;

  play-all)
    play_library_list false
    ;;

  shuffle)
    play_library_list true
    ;;

  fav-toggle)
    ensure_files
    tid="${2:-}"; title="${3:-Untitled}"; artist="${4:-Music}"; url="${5:-}"; thumb="${6:-}"
    [ -z "$tid" ] && exit 0
    tmp_f="$(mktemp "${FAV_FILE}.tmp.XXXXXX")"
    jq -c \
      --arg id "$tid" \
      --arg title "$title" \
      --arg artist "$artist" \
      --arg url "$url" \
      --arg thumb "$thumb" '
      if any(.[]; .id == $id) then
        map(select(.id != $id))
      else
        [{id:$id, title:$title, artist:$artist, url:$url, thumb:$thumb, source:"favorite"}] + .
      end
    ' "$FAV_FILE" > "$tmp_f" && mv -f "$tmp_f" "$FAV_FILE"
    push_music_ui
    ;;
esac
