#!/usr/bin/env bash
# Reads Dunst notification history and DND state as structured JSON for arzon-notif.
# Returns cached payload immediately when arzon-notif is closed to keep idle CPU near zero.
set -u
export LC_NUMERIC=C
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

OPEN_WIN_FILE="/tmp/arzon-open-win"
CACHE_FILE="/tmp/arzon-cache-notif.json"

open_win=""
[ -r "$OPEN_WIN_FILE" ] && IFS= read -r open_win < "$OPEN_WIN_FILE"
if [ "$open_win" != "arzon-notif" ] && [ -s "$CACHE_FILE" ]; then
  cat "$CACHE_FILE"
  exit 0
fi

emit_cached() {
  local payload="$1"
  printf '%s\n' "$payload" > "${CACHE_FILE}.tmp.$$" && mv -f "${CACHE_FILE}.tmp.$$" "$CACHE_FILE"
  printf '%s\n' "$payload"
}

if ! command -v dunstctl >/dev/null 2>&1; then
  emit_cached '{"dnd":false,"count":0,"items":[]}'
  exit 0
fi

dnd=false
[ "$(timeout 1 dunstctl is-paused 2>/dev/null || echo false)" = "true" ] && dnd=true

hist_raw="$(timeout 2 dunstctl history 2>/dev/null || echo '{}')"
now_s="$(date +%s)"
uptime_s="$(awk '{printf "%.0f", $1}' /proc/uptime 2>/dev/null || echo 0)"

out="$(printf '%s' "$hist_raw" | jq -cn \
  --argjson dnd "$dnd" \
  --argjson now "$now_s" \
  --argjson up "$uptime_s" \
  '
  def strip_html:
    tostring
    | gsub("<[^>]*>"; "")
    | gsub("&amp;"; "&")
    | gsub("&lt;"; "<")
    | gsub("&gt;"; ">")
    | gsub("&quot;"; "\"")
    | gsub("[\r\n]+"; " ")
    | gsub("[[:space:]]+"; " ")
    | sub("^ "; "") | sub(" $"; "");

  def clamp_str($n):
    if length > $n then .[0:$n] + "..." else . end;

  (input.data[0] // []) as $raw |
  [
    $raw[:20][] |
    (.appname.data // "System") as $app |
    (.summary.data // "" | strip_html) as $sum |
    (.body.data // "" | strip_html) as $bod |
    (.urgency.data // "NORMAL" | ascii_downcase) as $urg |
    ((.timestamp.data // 0) / 1000000 | floor) as $ts |
    (if $ts > 0 and $up >= $ts then ($now - ($up - $ts)) else $now end) as $epoch |
    {
      id: (.id.data // 0),
      app: ($app | clamp_str(22)),
      summary: ((if $sum != "" then $sum else $app end) | clamp_str(44)),
      body: ($bod | clamp_str(120)),
      time: ($epoch | strflocaltime("%H:%M")),
      urgency: $urg,
      is_phone: (($app | ascii_downcase) | test("kdeconnect|kde connect|phone"))
    }
  ] as $items |
  {
    dnd: $dnd,
    count: ($raw | length),
    items: $items
  }
  ' 2>/dev/null || echo '{"dnd":false,"count":0,"items":[]}')"

emit_cached "$out"
