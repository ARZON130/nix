#!/usr/bin/env bash
# Wayland MPRIS listener for Eww arzon-media with selectable active player
# (~/.local/state/arzon/media-player) and local square-cropped album art cache.
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
THUMB_CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/arzon/music-thumbs"
PLAYER_FILE="$STATE_DIR/media-player"
CURRENT_ART_FILE="$STATE_DIR/media-current-art"
PID_FILE="/tmp/arzon-wl-media-listen.pid"
LOCK_FILE="/tmp/arzon-wl-media-listen.lock"
mkdir -p "$STATE_DIR" "$THUMB_CACHE_DIR"

ORIG_PPID="${PPID:-1}"
WATCH_PID="$ORIG_PPID"

find_eww_ancestor() {
  local cur="$$" depth=0 ppid="" comm=""
  while [ "$depth" -lt 8 ] && [ -n "$cur" ] && [ "$cur" -gt 1 ] 2>/dev/null; do
    ppid="$(ps -o ppid= -p "$cur" 2>/dev/null | tr -d ' ' || true)"
    [ -z "$ppid" ] || [ "$ppid" -le 1 ] 2>/dev/null && break
    comm="$(ps -o comm= -p "$ppid" 2>/dev/null | tr -d ' ' || true)"
    if [ "$comm" = ".eww-wrapped" ]; then
      printf '%s' "$ppid"
      return 0
    fi
    cur="$ppid"
    depth=$(( depth + 1 ))
  done
  return 1
}

if eww_anc="$(find_eww_ancestor)"; then
  WATCH_PID="$eww_anc"
fi

parent_alive() {
  [ -n "$WATCH_PID" ] && [ "$WATCH_PID" -gt 1 ] 2>/dev/null && kill -0 "$WATCH_PID" 2>/dev/null
}

cleanup() {
  trap - EXIT TERM INT HUP PIPE
  if [ -r "$PID_FILE" ] && [ "$(cat "$PID_FILE" 2>/dev/null || true)" = "$$" ]; then
    rm -f "$PID_FILE" 2>/dev/null || true
  fi
  exec 9>&- 2>/dev/null || true
}
trap 'cleanup' EXIT
trap 'cleanup; exit 0' TERM INT HUP PIPE

if [ -r "$PID_FILE" ]; then
  old_pid="$(cat "$PID_FILE" 2>/dev/null || true)"
  if [ -n "$old_pid" ] && [ "$old_pid" != "$$" ] && [ "$old_pid" != "$ORIG_PPID" ]; then
    kill -TERM "$old_pid" 2>/dev/null || true
    sleep 0.08
  fi
fi

exec 9>"$LOCK_FILE"
flock -n 9 || exit 0
printf '%s\n' "$$" > "$PID_FILE"

fetch_art() {
  local url="$1"
  [ -z "$url" ] && echo "" && return
  case "$url" in
    file://*)
      local path="${url#file://}"
      [ -s "$path" ] && echo "$path" || echo ""
      ;;
    http://*|https://*)
      local hash file tmp_raw tmp_jpg
      hash="$(printf '%s' "$url" | sha256sum | cut -c1-16)"
      file="${THUMB_CACHE_DIR}/mpris-${hash}.jpg"
      if [ ! -s "$file" ]; then
        tmp_raw="/tmp/arzon-mpris-art-${hash}-$$.img"
        if timeout 4 curl -fsSL --max-time 4 "$url" -o "$tmp_raw" 2>/dev/null && [ -s "$tmp_raw" ]; then
          tmp_jpg="${file}.tmp.$$.jpg"
          if command -v ffmpeg >/dev/null 2>&1 && timeout 6 ffmpeg -v error -nostdin -y -i "$tmp_raw" \
            -vf "crop=if(eq(iw\,480)*eq(ih\,360)\,270\,if(eq(iw\,640)*eq(ih\,480)\,360\,min(iw\,ih))):if(eq(iw\,480)*eq(ih\,360)\,270\,if(eq(iw\,640)*eq(ih\,480)\,360\,min(iw\,ih))),scale=160:160:flags=lanczos" \
            -frames:v 1 -q:v 3 "$tmp_jpg" </dev/null >/dev/null 2>&1 && [ -s "$tmp_jpg" ]; then
            mv -f "$tmp_jpg" "$file"
          else
            rm -f "$tmp_jpg"
            mv -f "$tmp_raw" "$file" 2>/dev/null || true
          fi
        fi
        rm -f "$tmp_raw"
      fi
      [ -s "$file" ] && echo "$file" || echo ""
      ;;
    *)
      [ -s "$url" ] && echo "$url" || echo ""
      ;;
  esac
}

# Resolve local cached cover directly from xesam:url (YouTube video ID or local file path)
resolve_track_cache_art() {
  local media_url="$1" vid="" key="" dst=""
  [ -n "$media_url" ] || return 1

  if [[ "$media_url" =~ [\?\&]v=([A-Za-z0-9_-]{6,}) ]]; then
    vid="${BASH_REMATCH[1]}"
  elif [[ "$media_url" =~ youtu\.be/([A-Za-z0-9_-]{6,}) ]]; then
    vid="${BASH_REMATCH[1]}"
  fi

  if [ -n "$vid" ]; then
    dst="${THUMB_CACHE_DIR}/${vid}.jpg"
    if [ -s "$dst" ]; then
      printf '%s' "$dst"
      return 0
    fi
    "$SCRIPT_DIR/media-ctl.sh" _fetch-one "yt:${vid}" "$media_url" "" >/dev/null 2>&1 || true
    if [ -s "$dst" ]; then
      printf '%s' "$dst"
      return 0
    fi
    return 1
  fi

  local fpath="$media_url"
  [[ "$fpath" == file://* ]] && fpath="${fpath#file://}"
  if [ -f "$fpath" ]; then
    key="local-$(printf '%s' "$fpath" | sha256sum | cut -c1-16)"
    dst="${THUMB_CACHE_DIR}/${key}.jpg"
    if [ -s "$dst" ]; then
      printf '%s' "$dst"
      return 0
    fi
    if [ ! -f "${THUMB_CACHE_DIR}/${key}.noart" ]; then
      "$SCRIPT_DIR/media-ctl.sh" _fetch-one "local:${fpath}" "$fpath" "" >/dev/null 2>&1 || true
      if [ -s "$dst" ]; then
        printf '%s' "$dst"
        return 0
      fi
    fi
  fi
  return 1
}

short_player_name() {
  local raw="$1"
  case "$raw" in
    mpv*)        printf 'mpv' ;;
    firefox*)    printf 'Firefox' ;;
    chromium*|chrome*) printf 'Chrome' ;;
    kdeconnect*) printf 'Phone' ;;
    spotify*)    printf 'Spotify' ;;
    "")          printf 'MPRIS' ;;
    *)           printf '%s' "${raw%%.*}" ;;
  esac
}

last_payload=""
emit_snapshot() {
  local raw_list players=() pref="" chosen="" p st title artist art_url media_url art_path pl_lbl players_json payload
  raw_list="$(timeout 1.5 playerctl -l 2>/dev/null || true)"
  if [ -n "$raw_list" ]; then
    mapfile -t players <<< "$raw_list"
  fi

  if [ -r "$PLAYER_FILE" ]; then
    IFS= read -r pref < "$PLAYER_FILE" || pref=""
  fi

  # Pick preferred player if still present; otherwise prefer Playing player, then mpv, then first
  if [ -n "$pref" ]; then
    for p in "${players[@]}"; do
      if [ "$p" = "$pref" ]; then chosen="$p"; break; fi
    done
  fi
  if [ -z "$chosen" ] && [ "${#players[@]}" -gt 0 ]; then
    for p in "${players[@]}"; do
      if [ "$(timeout 1 playerctl -p "$p" status 2>/dev/null || true)" = "Playing" ]; then
        chosen="$p"; break
      fi
    done
  fi
  if [ -z "$chosen" ] && [ "${#players[@]}" -gt 0 ]; then
    for p in "${players[@]}"; do
      case "$p" in mpv*) chosen="$p"; break ;; esac
    done
  fi
  [ -z "$chosen" ] && [ "${#players[@]}" -gt 0 ] && chosen="${players[0]}"

  if [ "${#players[@]}" -eq 0 ]; then
    players_json='[]'
  else
    players_json="$(printf '%s\n' "${players[@]}" | jq -R . | jq -cs .)"
  fi

  if [ -z "$chosen" ]; then
    payload="$(jq -cn --argjson pls "$players_json" \
      '{status:"Stopped", player:"", player_label:"No player", player_count:($pls|length), players:$pls, title:"Nothing playing", artist:"Search YouTube Music or sync library", art:""}')"
  else
    st="$(timeout 1 playerctl -p "$chosen" status 2>/dev/null || echo Stopped)"
    title="$(timeout 1 playerctl -p "$chosen" metadata title 2>/dev/null || true)"
    artist="$(timeout 1 playerctl -p "$chosen" metadata artist 2>/dev/null || true)"
    art_url="$(timeout 1 playerctl -p "$chosen" metadata mpris:artUrl 2>/dev/null || true)"
    media_url="$(timeout 1 playerctl -p "$chosen" metadata xesam:url 2>/dev/null || true)"
    title="$(printf '%s' "$title" | sed 's/^([0-9]\+)[[:space:]]*//' | tr -d '\r\n')"
    [ -z "$title" ] && [ "$st" != "Stopped" ] && title="Untitled"
    [ -z "$title" ] && title="Nothing playing"
    pl_lbl="$(short_player_name "$chosen")"
    [ -z "$artist" ] && artist="$pl_lbl"

    art_path=""
    if [[ "$chosen" == mpv* ]]; then
      # 1) Exact match via xesam:url (covers Play All / Shuffle / Queue / Next / Prev transitions)
      art_path="$(resolve_track_cache_art "$media_url" || true)"
      if [ -n "$art_path" ] && [ -s "$art_path" ]; then
        printf '%s\n' "$art_path" > "$CURRENT_ART_FILE" 2>/dev/null || true
      fi
      # 2) Direct local cover saved by media-ctl.sh play
      if [ -z "$art_path" ] && [ -r "$CURRENT_ART_FILE" ]; then
        IFS= read -r art_path < "$CURRENT_ART_FILE" || art_path=""
        [ -s "$art_path" ] || art_path=""
      fi
      # 3) Fallback to mpris:artUrl cached locally
      if [ -z "$art_path" ] && [ -n "$art_url" ]; then
        art_path="$(fetch_art "$art_url")"
      fi
    else
      art_path="$(fetch_art "$art_url")"
      if [ -z "$art_path" ] && [ -n "$media_url" ]; then
        art_path="$(resolve_track_cache_art "$media_url" || true)"
      fi
    fi

    payload="$(jq -cn \
      --arg status "$st" \
      --arg player "$chosen" \
      --arg player_label "$pl_lbl" \
      --argjson pls "$players_json" \
      --arg title "$title" \
      --arg artist "$artist" \
      --arg art "$art_path" \
      '{status:$status, player:$player, player_label:$player_label, player_count:($pls|length), players:$pls, title:$title, artist:$artist, art:$art}')"
  fi

  if [ "$payload" != "$last_payload" ]; then
    printf '%s\n' "$payload" || exit 0
    last_payload="$payload"
  fi
}

while true; do
  parent_alive || exit 0
  emit_snapshot
  sleep 1.2
done
