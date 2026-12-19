#!/usr/bin/env bash
# Streams active MPRIS metadata and cached album art paths as JSON for Eww.
# Singleton with clean trap cleanup, broken-pipe exit, and bounded playerctl calls.
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

# === Constants & Cache ===
ART_DIR="/tmp/arzon-eww-art"
PID_FILE="/tmp/arzon-media-listen.pid"
LOCK_FILE="/tmp/arzon-media-listen.lock"
mkdir -p "$ART_DIR"
SEP=$'\x1f'
EMPTY_JSON='{"status":"Stopped","player":"MPRIS","title":"Nothing playing","artist":"No active media","art":""}'

ORIG_PPID="${PPID:-1}"
WATCH_PID="$ORIG_PPID"
PLAYERCTL_PID=""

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
  if [ -n "${PLAYERCTL_PID:-}" ]; then
    kill -TERM "$PLAYERCTL_PID" 2>/dev/null || true
    kill -9 "$PLAYERCTL_PID" 2>/dev/null || true
  fi
  pkill -TERM -P "$$" 2>/dev/null || true
  pkill -9 -P "$$" 2>/dev/null || true
  if [ -r "$PID_FILE" ] && [ "$(cat "$PID_FILE" 2>/dev/null || true)" = "$$" ]; then
    rm -f "$PID_FILE" 2>/dev/null || true
  fi
  exec 3<&- 2>/dev/null || true
  exec 9>&- 2>/dev/null || true
  local pgid
  pgid="$(ps -o pgid= -p "$$" 2>/dev/null | tr -d ' ' || true)"
  if [ "$pgid" = "$$" ]; then
    kill 0 2>/dev/null || true
  fi
}

trap 'cleanup' EXIT
trap 'cleanup; exit 0' TERM INT HUP PIPE

# Terminate any previous media-listen instance
if [ -r "$PID_FILE" ]; then
  old_pid="$(cat "$PID_FILE" 2>/dev/null || true)"
  if [ -n "$old_pid" ] && [ "$old_pid" != "$$" ] && [ "$old_pid" != "$ORIG_PPID" ]; then
    pkill -TERM -P "$old_pid" 2>/dev/null || true
    kill -TERM "$old_pid" 2>/dev/null || true
    sleep 0.1
  fi
fi

exec 9>"$LOCK_FILE"
flock -n 9 || exit 0
printf '%s\n' "$$" > "$PID_FILE"

# === Album Art Fetcher ===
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
      echo ""
      ;;
  esac
}

# === JSON Emitter ===
emit_line() {
  local status="$1" player="$2" title="$3" artist="$4" art_url="$5"
  if [ -z "$status" ] || [ "$status" = "Stopped" ]; then
    printf '%s\n' "$EMPTY_JSON" || exit 0
    return
  fi
  local clean_title clean_artist art_path payload
  clean_title="$(printf '%s' "$title" | sed 's/^([0-9]\+)[[:space:]]*//')"
  [ -z "$clean_title" ] && clean_title="Untitled"
  clean_artist="${artist:-${player:-MPRIS}}"
  art_path="$(fetch_art "$art_url")"

  payload="$(jq -cn \
    --arg status "$status" \
    --arg player "${player:-MPRIS}" \
    --arg title "$clean_title" \
    --arg artist "$clean_artist" \
    --arg art "$art_path" \
    '{status:$status, player:$player, title:$title, artist:$artist, art:$art}')"
  printf '%s\n' "$payload" || exit 0
}

# === Event Loop ===
printf '%s\n' "$EMPTY_JSON" || exit 0

while true; do
  parent_alive || exit 0
  if timeout 2 playerctl status >/dev/null 2>&1; then
    exec 3< <(exec playerctl --follow metadata --format "{{status}}${SEP}{{playerName}}${SEP}{{title}}${SEP}{{artist}}${SEP}{{mpris:artUrl}}" 2>/dev/null 9>&-)
    PLAYERCTL_PID=$!
    while true; do
      parent_alive || exit 0
      if IFS="$SEP" read -r -t 2 -u 3 st pl ti ar au; then
        emit_line "$st" "$pl" "$ti" "$ar" "$au"
      else
        rc=$?
        [ "$rc" -le 128 ] && break
      fi
    done
    exec 3<&- 2>/dev/null || true
    if [ -n "${PLAYERCTL_PID:-}" ]; then
      kill -TERM "$PLAYERCTL_PID" 2>/dev/null || true
      PLAYERCTL_PID=""
    fi
    printf '%s\n' "$EMPTY_JSON" || exit 0
  fi
  sleep 2
done
