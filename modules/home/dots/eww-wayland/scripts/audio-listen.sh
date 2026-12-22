#!/usr/bin/env bash
# Wayland PipeWire/PulseAudio live state listener for Eww Audio Mixer & Control Center.
# Supports toggleable Boost (100% default / 150% boosted), normalized 0..99 slider_val
# (fixing Eww 0.6.0's set_value-before-set_upper clamp), grouped multi-stream apps,
# ghost corked stream filtering, SIGUSR1 immediate sync, and drag protection.
set -u
export LC_NUMERIC=C
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
BOOST_FILE="$STATE_DIR/audio-boost"
PID_FILE="/tmp/arzon-wl-audio-listen.pid"
PACTL_PID_FILE="/tmp/arzon-wl-audio-pactl.pid"
LOCK_FILE="/tmp/arzon-wl-audio-listen.lock"
INIT_LOCK_FILE="/tmp/arzon-wl-audio-listen-init.lock"
DRAG_TS_FILE="/tmp/arzon-wl-vol-dragging.ts"

MIN_INTERVAL_MS=140
DRAG_QUIET_MS=700

ORIG_PPID="${PPID:-1}"
WATCH_PID="$ORIG_PPID"
PACTL_PID=""
LAST_PAYLOAD=""
LAST_EMIT_MS=0
FORCE_REFRESH=0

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

emit() {
  local force="${1:-0}"
  local dsink sinks apps dsource mic_mute_raw mic_mute mpv_title="" boost=false max_vol=100 payload
  if [ -r "$BOOST_FILE" ] && [ "$(tr -d '[:space:]' < "$BOOST_FILE" 2>/dev/null || true)" = "true" ]; then
    boost=true
    max_vol=150
  fi

  dsink="$(timeout 2 pactl get-default-sink 2>/dev/null || echo '')"
  sinks="$(timeout 2 pactl -f json list sinks 2>/dev/null || echo '[]')"
  apps="$(timeout 2 pactl -f json list sink-inputs 2>/dev/null || echo '[]')"
  dsource="$(timeout 2 pactl get-default-source 2>/dev/null || echo '')"
  mic_mute_raw="$(timeout 2 pactl get-source-mute @DEFAULT_SOURCE@ 2>/dev/null || echo '')"
  mic_mute=false
  case "$mic_mute_raw" in *yes*) mic_mute=true ;; esac
  [ -z "$sinks" ] && sinks='[]'
  [ -z "$apps" ] && apps='[]'

  if printf '%s' "$apps" | grep -qi '"mpv"'; then
    mpv_title="$(timeout 0.8 playerctl -p mpv metadata title 2>/dev/null | tr -d '\r\n' || true)"
  fi

  payload="$(jq -cn \
    --arg dsink "$dsink" \
    --arg dsource "$dsource" \
    --arg mpv_title "$mpv_title" \
    --argjson boost "$boost" \
    --argjson max_vol "$max_vol" \
    --argjson mic_mute "$mic_mute" \
    --argjson sinks "$sinks" \
    --argjson apps "$apps" '
    def avg_pct:
      [(.volume // {}) | to_entries[]?.value.value_percent // empty
       | rtrimstr("%") | tonumber]
      | if length > 0 then (add / length | round) else 0 end
      | if . > 150 then 150 elif . < 0 then 0 else . end;

    # Map volume (0..max_vol) onto [0.00, 99.00] so Eww GtkScale (initial upper=100, page_size=1)
    # never clamps values > 99 and always reaches the exact far right edge at max_vol.
    def to_slider($v):
      (if $v > $max_vol then $max_vol elif $v < 0 then 0 else $v end) as $c |
      ((($c * 9900 / $max_vol) | round) / 100);

    def clean_str($n):
      tostring
      | gsub("^\\([0-9]+\\)\\s*"; "")
      | gsub("[[:space:]]+"; " ")
      | sub("^ "; "") | sub(" $"; "")
      | if length > $n then .[0:($n - 1)] + "…" else . end;

    def pretty_app:
      tostring
      | gsub("[[:space:]]+"; " ")
      | sub("^ "; "") | sub(" $"; "")
      | (ascii_downcase) as $lc
      | if $lc == "vesktop" then "Vesktop"
        elif $lc == "firefox" then "Firefox"
        elif $lc == "spotify" then "Spotify"
        elif $lc == "chromium" then "Chromium"
        elif $lc == "discord" then "Discord"
        elif $lc == "mpv" then "mpv"
        else . end
      | clean_str(20);

    def is_noise_media($raw; $app_lc):
      ($raw | ascii_downcase) as $mlc |
      ($raw == "" or $mlc == "(null)" or $mlc == "null" or $mlc == "n/a"
        or $mlc == "playback" or $mlc == "audiostream" or $mlc == "audio stream"
        or ($mlc | test("^audio stream #[0-9]+$"))
        or ($mlc | test("^alsa plug-in"))
        or ($mlc | test("^webrtc"))
        or ($mlc == $app_lc));

    def clean_media($app_name):
      ($app_name | ascii_downcase) as $alc |
      (tostring | gsub("^[[:space:]]+|[[:space:]]+$"; "") | gsub("\\s+[-—]\\s+mpv$"; "")) as $raw |
      if $alc == "mpv" then
        (if ($mpv_title | length) > 0 then ($mpv_title | clean_str(22))
         elif (is_noise_media($raw; $alc) | not) then ($raw | clean_str(22))
         else "" end)
      elif is_noise_media($raw; $alc) then
        ""
      else
        ($raw | clean_str(22))
      end;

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
      | if length > 15 then .[0:14] + "…" else . end;

    ($sinks | map(select(.name == $dsink)) | .[0] // ($sinks[0] // null)) as $cur |
    (
      [
        $apps[] |
        ((.properties["application.name"] // .properties["node.name"] // .properties["application.process.binary"] // ("Stream #" + (.index | tostring))) | pretty_app) as $aname |
        ($aname | ascii_downcase) as $alc |
        ((.properties["media.name"] // "") | clean_media($aname)) as $med |
        (.corked // false) as $corked |
        select(($corked | not) or ($med != "") or ($alc == "mpv" or $alc == "spotify" or $alc == "vlc")) |
        {
          id: .index,
          gkey: (if $med != "" then ($alc + "|" + ($med | ascii_downcase)) else $alc end),
          name: $aname,
          media: $med,
          volume: (avg_pct),
          mute: (.mute // false),
          corked: $corked
        }
      ]
      | reduce .[] as $item ({order: [], map: {}};
          ($item.gkey) as $k |
          if (.map[$k] // null) == null then
            .order += [$k] |
            .map[$k] = {
              id: $item.id,
              ids_arr: [$item.id],
              name: $item.name,
              media: $item.media,
              vols: [$item.volume],
              all_muted: $item.mute,
              all_corked: $item.corked
            }
          else
            .map[$k].ids_arr += [$item.id] |
            .map[$k].vols += [$item.volume] |
            .map[$k].all_muted = (.map[$k].all_muted and $item.mute) |
            .map[$k].all_corked = (.map[$k].all_corked and $item.corked)
          end
        )
      | [ .order[] as $k | .map[$k] |
          ((.vols | add) / (.vols | length) | round) as $v |
          (.all_muted) as $m |
          (.ids_arr | length) as $cnt |
          {
            id: .id,
            ids: (.ids_arr | map(tostring) | join(",")),
            stream_count: $cnt,
            name: .name,
            media_suffix: (if .media != "" then " · " + .media else "" end),
            volume: $v,
            slider_val: to_slider($v),
            over_100: ($v > 100),
            mute: $m,
            vol_label: (if $m then "MUTE" else (($v | tostring) + "%") end),
            corked: .all_corked
          }
        ]
    ) as $grouped_apps |
    {
      boost: $boost,
      max_vol: $max_vol,
      master: (
        if $cur == null then
          {volume: 0, slider_val: 0, mute: true, over_100: false, vol_label: "MUTE", desc: "No output", short_desc: "No output", name: ""}
        else
          ($cur | avg_pct) as $v |
          ($cur.mute // false) as $m |
          {
            volume: $v,
            slider_val: to_slider($v),
            mute: $m,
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
      apps: $grouped_apps
    }
  ' 2>/dev/null || echo '{"boost":false,"max_vol":100,"master":{"volume":0,"slider_val":0,"mute":true,"over_100":false,"vol_label":"MUTE","desc":"Unavailable","short_desc":"Unavailable","name":""},"mic":{"mute":false,"label":"Mic","name":""},"sinks":[],"apps":[]}')"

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
while true; do
  parent_alive || exit 0

  if [ -z "${PACTL_PID:-}" ] || ! kill -0 "$PACTL_PID" 2>/dev/null; then
    exec 3<&- 2>/dev/null || true
    exec 3< <(exec pactl subscribe 2>/dev/null 8>&- 9>&-)
    PACTL_PID=$!
    printf '%s\n' "$PACTL_PID" > "$PACTL_PID_FILE"
  fi

  read_wait=1
  [ "$pending_emit" -eq 1 ] && read_wait=0.14

  if IFS= read -r -t "$read_wait" -u 3 line; then
    case "$line" in
      *sink*|*source*|*server*)
        while IFS= read -r -t 0.10 -u 3 _; do :; done
        pending_emit=1
        ;;
    esac
  else
    rc=$?
    if [ "$FORCE_REFRESH" -eq 1 ]; then
      FORCE_REFRESH=0
      emit 1
      pending_emit=0
      continue
    fi
    if [ "$rc" -le 128 ]; then
      PACTL_PID=""
      sleep 0.4
      continue
    fi
  fi

  if [ "$FORCE_REFRESH" -eq 1 ]; then
    FORCE_REFRESH=0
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
