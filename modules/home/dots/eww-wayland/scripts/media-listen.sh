#!/usr/bin/env bash
# Wayland MPRIS listener for Eww arzon-media with selectable active player
# (~/.local/state/arzon/media-player) and cached album art.
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
PLAYER_FILE="$STATE_DIR/media-player"
ART_DIR="/tmp/arzon-eww-art"
PID_FILE="/tmp/arzon-wl-media-listen.pid"
LOCK_FILE="/tmp/arzon-wl-media-listen.lock"
mkdir -p "$STATE_DIR" "$ART_DIR"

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
      [ -f "$path" ] && echo "$path" || echo ""
      ;;
    http://*|https://*)
      local hash file
      hash="$(printf '%s' "$url" | sha256sum | cut -d' ' -f1)"
      file="${ART_DIR}/${hash}.img"
      if [ ! -s "$file" ]; then
        timeout 3 curl -fsSL --max-time 3 "$url" -o "$file" 2>/dev/null || rm -f "$file"
      fi
      [ -s "$file" ] && echo "$file" || echo ""
      ;;
    *)
      [ -f "$url" ] && echo "$url" || echo ""
      ;;
  esac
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
  local raw_list players=() pref="" chosen="" p st title artist art_url art_path pl_lbl players_json payload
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
    title="$(printf '%s' "$title" | sed 's/^([0-9]\+)[[:space:]]*//' | tr -d '\r\n')"
    [ -z "$title" ] && [ "$st" != "Stopped" ] && title="Untitled"
    [ -z "$title" ] && title="Nothing playing"
    pl_lbl="$(short_player_name "$chosen")"
    [ -z "$artist" ] && artist="$pl_lbl"
    art_path="$(fetch_art "$art_url")"
    if [ -z "$art_path" ] && [ -r "/tmp/arzon-mpv-art" ] && [[ "$chosen" == mpv* ]]; then
      IFS= read -r art_path < /tmp/arzon-mpv-art || art_path=""
      [ -f "$art_path" ] || art_path=""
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
