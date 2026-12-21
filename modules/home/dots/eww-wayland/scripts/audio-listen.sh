#!/usr/bin/env bash
# Wayland PipeWire/PulseAudio live state listener for Eww Audio Mixer & Control Center.
# Exposes audio boost state (~/.local/state/arzon/audio-boost, max 150%), supports instant
# SIGUSR1 refresh on boost toggle, and prevents GTK3 slider drag feedback loops.
set -u
export LC_NUMERIC=C
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
AUDIO_BOOST_FILE="$STATE_DIR/audio-boost"
PID_FILE="/tmp/arzon-wl-audio-listen.pid"
PACTL_PID_FILE="/tmp/arzon-wl-audio-pactl.pid"
LOCK_FILE="/tmp/arzon-wl-audio-listen.lock"
INIT_LOCK_FILE="/tmp/arzon-wl-audio-listen-init.lock"
DRAG_TS_FILE="/tmp/arzon-wl-vol-dragging.ts"

MIN_INTERVAL_MS=160
DRAG_QUIET_MS=300

ORIG_PPID="${PPID:-1}"
WATCH_PID="$ORIG_PPID"
PACTL_PID=""
LAST_PAYLOAD=""
LAST_EMIT_MS=0
FORCE_REFRESH=0

mkdir -p "$STATE_DIR"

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

now_ms() {
  local t
  t="$(date +%s%3N 2>/dev/null || true)"
  case "$t" in
    ''|*[!0-9]*) t=$(( $(date +%s) * 1000 )) ;;
  esac
  printf '%s' "$t"
}

parent_alive() {
  [ -n "$WATCH_PID" ] && [ "$WATCH_PID" -gt 1 ] 2>/dev/null && kill -0 "$WATCH_PID" 2>/dev/null
}

is_slider_dragging() {
  local now="$1" ts=""
  [ -r "$DRAG_TS_FILE" ] || return 1
  IFS= read -r ts < "$DRAG_TS_FILE" || true
  case "$ts" in ''|*[!0-9]*) return 1 ;; esac
  [ $(( now - ts )) -lt "$DRAG_QUIET_MS" ]
}

cleanup() {
  trap - EXIT TERM INT HUP PIPE USR1
  if [ -n "${PACTL_PID:-}" ]; then
    kill -TERM "$PACTL_PID" 2>/dev/null || true
    kill -9 "$PACTL_PID" 2>/dev/null || true
  fi
  pkill -TERM -P "$$" 2>/dev/null || true
  pkill -9 -P "$$" 2>/dev/null || true
  if [ -r "$PID_FILE" ] && [ "$(cat "$PID_FILE" 2>/dev/null || true)" = "$$" ]; then
    rm -f "$PID_FILE" 2>/dev/null || true
  fi
  if [ -r "$PACTL_PID_FILE" ] && [ -n "${PACTL_PID:-}" ] && [ "$(cat "$PACTL_PID_FILE" 2>/dev/null || true)" = "$PACTL_PID" ]; then
    rm -f "$PACTL_PID_FILE" 2>/dev/null || true
  fi
  exec 3<&- 2>/dev/null || true
  exec 8>&- 2>/dev/null || true
  exec 9>&- 2>/dev/null || true
}

trap 'cleanup' EXIT
trap 'cleanup; exit 0' TERM INT HUP PIPE
trap 'FORCE_REFRESH=1' USR1

exec 8>"$INIT_LOCK_FILE"
flock -w 2 8 || exit 0

if [ -r "$PID_FILE" ]; then
  old_pid="$(cat "$PID_FILE" 2>/dev/null || true)"
  if [ -n "$old_pid" ] && [ "$old_pid" != "$$" ] && [ "$old_pid" != "$ORIG_PPID" ] && [ "$old_pid" != "$WATCH_PID" ]; then
    pkill -TERM -P "$old_pid" 2>/dev/null || true
    kill -TERM "$old_pid" 2>/dev/null || true
    sleep 0.06
  fi
fi
if [ -r "$PACTL_PID_FILE" ]; then
  old_pactl="$(cat "$PACTL_PID_FILE" 2>/dev/null || true)"
  [ -n "$old_pactl" ] && kill -TERM "$old_pactl" 2>/dev/null || true
fi

exec 9>"$LOCK_FILE"
if ! flock -n 9; then
  exec 8>&-
  exit 0
fi
printf '%s\n' "$$" > "$PID_FILE"
exec 8>&-

read_boost_bool() {
  local b="0"
  [ -r "$AUDIO_BOOST_FILE" ] && IFS= read -r b < "$AUDIO_BOOST_FILE" || b="0"
  if [ "$b" = "1" ] || [ "$b" = "true" ]; then
    printf 'true'
  else
    printf 'false'
  fi
}

emit() {
  local force="${1:-0}"
  local dsink sinks apps dsource mic_mute_raw mic_mute boost_bool payload
  dsink="$(timeout 2 pactl get-default-sink 2>/dev/null || echo '')"
  sinks="$(timeout 2 pactl -f json list sinks 2>/dev/null || echo '[]')"
  apps="$(timeout 2 pactl -f json list sink-inputs 2>/dev/null || echo '[]')"
  dsource="$(timeout 2 pactl get-default-source 2>/dev/null || echo '')"
  mic_mute_raw="$(timeout 2 pactl get-source-mute @DEFAULT_SOURCE@ 2>/dev/null || echo '')"
  mic_mute=false
  case "$mic_mute_raw" in *yes*) mic_mute=true ;; esac
  boost_bool="$(read_boost_bool)"
  [ -z "$sinks" ] && sinks='[]'
  [ -z "$apps" ] && apps='[]'

  payload="$(jq -cn \
    --arg dsink "$dsink" \
    --arg dsource "$dsource" \
    --argjson mic_mute "$mic_mute" \
    --argjson boost "$boost_bool" \
    --argjson sinks "$sinks" \
    --argjson apps "$apps" '
    def avg_pct:
      [(.volume // {}) | to_entries[]?.value.value_percent // empty
       | rtrimstr("%") | tonumber]
      | if length > 0 then (add / length | round) else 0 end;

    def clean_str($n):
      tostring | gsub("^\\([0-9]+\\)\\s*"; "") | if length > $n then .[0:$n] + "…" else . end;

    def short_sink:
      tostring
      | gsub("^\\([0-9]+\\)\\s*"; "")
      | gsub("Digital Stereo \\(HDMI\\)"; "HDMI")
      | gsub("Analog Stereo"; "Analog")
      | gsub("HD Audio Controller"; "Audio")
      | gsub("Starship/Matisse "; "")
      | gsub("Navi [0-9]+ "; "")
      | gsub("[[:space:]]+"; " ")
      | sub("^ "; "") | sub(" $"; "")
      | if length > 14 then .[0:13] + "…" else . end;

    ($sinks | map(select(.name == $dsink)) | .[0] // ($sinks[0] // null)) as $cur |
    {
      master: (
        if $cur == null then
          {volume: 0, mute: true, boost: $boost, over_100: false, vol_label: "MUTE", desc: "No output", short_desc: "No output", name: ""}
        else
          ($cur | avg_pct) as $raw_v |
          (if $raw_v > 150 then 150 elif $raw_v < 0 then 0 else $raw_v end) as $v |
          ($cur.mute // false) as $m |
          {
            volume: $v,
            mute: $m,
            boost: $boost,
            over_100: ($v > 100),
            vol_label: (if $m then "MUTE" else (($v | tostring) + "%") end),
            desc: (($cur.description // $cur.name // "Default output") | clean_str(28)),
            short_desc: (($cur.description // $cur.name // "Output") | short_sink),
            name: ($cur.name // "")
          }
        end
      ),
      mic: {
        mute: $mic_mute,
        label: (if $mic_mute then "Muted" else "Mic" end),
        name: $dsource
      },
      sinks: [
        $sinks[] | {
          id: .index,
          name: .name,
          desc: ((.description // .name) | clean_str(30)),
          active: (.name == $dsink)
        }
      ],
      apps: [
        $apps[] |
        (avg_pct) as $v |
        (.mute // false) as $m |
        ((.properties["media.name"] // "") | clean_str(22)) as $med |
        {
          id: .index,
          name: ((.properties["application.name"] // .properties["node.name"] // .properties["application.process.binary"] // ("Stream #" + (.index | tostring))) | clean_str(18)),
          media_suffix: (if $med != "" then " · " + $med else "" end),
          volume: $v,
          mute: $m,
          vol_label: (if $m then "MUTE" else (($v | tostring) + "%") end),
          corked: (.corked // false)
        }
      ]
    }
  ' 2>/dev/null || echo '{"master":{"volume":0,"mute":true,"boost":false,"over_100":false,"vol_label":"MUTE","desc":"Unavailable","short_desc":"Unavailable","name":""},"mic":{"mute":false,"label":"Mic","name":""},"sinks":[],"apps":[]}')"

  if [ "$force" = "1" ] || [ "$payload" != "$LAST_PAYLOAD" ]; then
    printf '%s\n' "$payload" || exit 0
    LAST_PAYLOAD="$payload"
    LAST_EMIT_MS="$(now_ms)"
  fi
}

for _ in $(seq 1 15); do
  parent_alive || exit 0
  timeout 2 pactl info >/dev/null 2>&1 && break
  sleep 0.4
done

emit 1

pending_emit=0
last_boost="$(read_boost_bool)"
while true; do
  parent_alive || exit 0

  if [ -z "${PACTL_PID:-}" ] || ! kill -0 "$PACTL_PID" 2>/dev/null; then
    exec 3<&- 2>/dev/null || true
    exec 3< <(exec pactl subscribe 2>/dev/null 8>&- 9>&-)
    PACTL_PID=$!
    printf '%s\n' "$PACTL_PID" > "$PACTL_PID_FILE"
  fi

  read_wait=1
  [ "$pending_emit" -eq 1 ] && read_wait=0.16

  if IFS= read -r -t "$read_wait" -u 3 line; then
    case "$line" in
      *sink*|*source*|*server*)
        while IFS= read -r -t 0.14 -u 3 _; do :; done
        pending_emit=1
        ;;
    esac
  else
    rc=$?
    if [ "$FORCE_REFRESH" -eq 1 ]; then
      FORCE_REFRESH=0
      emit 1
      last_boost="$(read_boost_bool)"
      continue
    fi
    if [ "$rc" -le 128 ]; then
      PACTL_PID=""
      sleep 0.4
      continue
    fi
  fi

  cur_boost="$(read_boost_bool)"
  if [ "$cur_boost" != "$last_boost" ] || [ "$FORCE_REFRESH" -eq 1 ]; then
    FORCE_REFRESH=0
    last_boost="$cur_boost"
    emit 1
    pending_emit=0
    continue
  fi

  if [ "$pending_emit" -eq 1 ]; then
    now="$(now_ms)"
    if is_slider_dragging "$now"; then
      continue
    fi
    if [ $(( now - LAST_EMIT_MS )) -lt "$MIN_INTERVAL_MS" ]; then
      continue
    fi
    emit 0
    pending_emit=0
  fi
done
