#!/usr/bin/env bash
# Fast Wayland/Hyprland telemetry poller for Control Center, Hub, and Power popups.
# - Returns cached JSON in < 3 ms when no dependent popup is open.
# - Consolidates 4 Hyprland queries into 1 single `hyprctl --batch` + 1 `jq -s` pass.
# - Uses pure /proc/uptime, 1-call nmcli wifi detection, and TTL-cached KDE Connect lookup.
set -u
export LC_TIME=en_US.UTF-8
export LC_NUMERIC=C
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
OPEN_WIN_FILE="/tmp/arzon-open-win"
CONTROL_PAGE_FILE="/tmp/arzon-control-page"
CACHE_FILE="/tmp/arzon-wl-cache-control.json"
PHONE_CACHE_FILE="/tmp/arzon-wl-cache-phone"
GAMEMODE_FILE="/tmp/arzon-gamemode-active"
DRAWING_MODE_FILE="/tmp/arzon-drawing-mode"
KEEPAWAKE_FILE="/tmp/arzon-keep-awake"
BRIGHTNESS_VAL_FILE="/tmp/arzon-brightness.val"
NIGHTLIGHT_FILE="$STATE_DIR/nightlight"

open_win=""
[ -r "$OPEN_WIN_FILE" ] && IFS= read -r open_win < "$OPEN_WIN_FILE"
case "$open_win" in
  arzon-control|arzon-settings|arzon-power) ;;
  *)
    if [ -s "$CACHE_FILE" ]; then
      cat "$CACHE_FILE"
      exit 0
    fi
    ;;
esac

control_page="home"
[ -r "$CONTROL_PAGE_FILE" ] && IFS= read -r control_page < "$CONTROL_PAGE_FILE"

# === Single-Call Batched Hyprland Query (6 queries -> 1 IPC + 1 jq) ===
hdmi_state="missing"
dp_state="active"
hdmi_mirror=""
anim_enabled="1"
tab_out=""
tab_transform="0"
tab_left_handed="0"
huion_tablet_name=""

hypr_batch="$(timeout 1.5 hyprctl --batch "j/monitors all;j/getoption animations:enabled;j/getoption input:tablet:output;j/devices;j/getoption input:tablet:transform;j/getoption input:tablet:left_handed" 2>/dev/null || true)"
if [ -n "$hypr_batch" ]; then
  eval "$(
    printf '%s' "$hypr_batch" | jq -rs '
      (.[0] // []) as $mons |
      (.[1] // {}) as $anim |
      (.[2] // {}) as $tabopt |
      (.[3] // {}) as $devs |
      (.[4] // {}) as $ttrans |
      (.[5] // {}) as $tlh |
      ($mons | map(select(.name == "HDMI-A-1"))[0] |
        if . == null then "missing"
        elif .disabled == true then "disabled"
        else "active" end) as $hstate |
      ($mons | map(select(.name == "DP-2"))[0] |
        if . == null then "missing"
        elif .disabled == true then "disabled"
        else "active" end) as $dstate |
      ($mons | map(select(.name == "HDMI-A-1"))[0].mirrorOf // "") as $hmir |
      ($anim.int // 1 | tostring) as $aen |
      ($tabopt.str // "") as $tout |
      ($ttrans.int // 0 | tostring) as $ttr |
      ($tlh.int // 0 | tostring) as $tlhv |
      (($devs.tablets // []) | map(.name // empty) |
        map(select(test("huion|kamvas|gs1331|stylus|pen"; "i")))[0] //
        ($devs.tablets // [])[0].name // "") as $tname |
      "hdmi_state=" + ($hstate | @sh),
      "dp_state=" + ($dstate | @sh),
      "hdmi_mirror=" + ($hmir | @sh),
      "anim_enabled=" + ($aen | @sh),
      "tab_out=" + ($tout | @sh),
      "tab_transform=" + ($ttr | @sh),
      "tab_left_handed=" + ($tlhv | @sh),
      "huion_tablet_name=" + ($tname | @sh)
    ' 2>/dev/null || true
  )"
fi

# === Game Mode ===
game_mode=false
if [ -f "$GAMEMODE_FILE" ] || [ "$anim_enabled" = "0" ]; then
  game_mode=true
fi
[ "$game_mode" = true ] && game_mode_sub="Active (No FX + DND)" || game_mode_sub="Off (Normal)"

# === Keep Awake (Caffeine / hypridle) & Screen Recording / Replay Buffer ===
keep_awake=false
[ -f "$KEEPAWAKE_FILE" ] && keep_awake=true

replay_on=false
rec_on=false
rec_mode="off"
rec_sub="Pronto · AMD VA-API 60fps"
if pgrep -f '(^|/)gpu-screen-recorder([[:space:]]|$)' >/dev/null 2>&1; then
  rmode=""
  [ -r "/tmp/arzon-replay-gsr.mode" ] && IFS= read -r rmode < "/tmp/arzon-replay-gsr.mode" || rmode=""
  if [ "$rmode" = "record" ]; then
    rec_on=true
    rec_mode="record"
    rec_sub="Gravando tela..."
  else
    replay_on=true
    rec_mode="replay"
    rec_sub="Replay 45s ativo"
  fi
fi

# === Brightness (Instant cache file; never blocks on I2C getvcp) ===
brightness=100
if [ -r "$BRIGHTNESS_VAL_FILE" ]; then
  IFS= read -r brightness < "$BRIGHTNESS_VAL_FILE"
  case "$brightness" in ''|*[!0-9]*) brightness=100 ;; esac
  [ "$brightness" -gt 100 ] && brightness=100
  [ "$brightness" -lt 10 ] && brightness=10
fi

# === Night Light (hyprsunset / wlsunset) ===
nightlight_level=0
if [ -r "$NIGHTLIGHT_FILE" ]; then
  IFS= read -r nightlight_level < "$NIGHTLIGHT_FILE"
  case "$nightlight_level" in ''|*[!0-9]*) nightlight_level=0 ;; esac
  [ "$nightlight_level" -gt 100 ] && nightlight_level=100
fi
nightlight_on=false
nightlight_label="Off"
if [ "$nightlight_level" -gt 0 ]; then
  nightlight_on=true
  kelvin=$(( 6500 - (nightlight_level * 31) ))
  nightlight_label="${kelvin}K"
fi

# === Huion Kamvas 13 (HDMI-A-1 Display & Tablet Mapping) ===
huion_on=false
huion_connected=false
case "$hdmi_state" in
  active)   huion_connected=true; huion_on=true ;;
  disabled) huion_connected=true; huion_on=false ;;
esac

if [ "$huion_on" = true ]; then huion_status="Active · HDMI-A-1"
elif [ "$huion_connected" = true ]; then huion_status="Connected (off)"
else huion_status="Disconnected"; fi

huion_tablet_found=false
if [ -n "$huion_tablet_name" ]; then
  huion_tablet_found=true
else
  huion_tablet_name="No tablet"
fi

huion_tablet_output="FREE"
case "$tab_out" in
  ""|"[[EMPTY]]") huion_tablet_output="FREE" ;;
  *)              huion_tablet_output="$tab_out" ;;
esac
huion_mapped=false
[ "$huion_on" = true ] && [ "$tab_out" = "HDMI-A-1" ] && huion_mapped=true

huion_display_mode="single"
if [ "$huion_on" = true ] && [ "$dp_state" = "disabled" ]; then
  huion_display_mode="huion-only"
elif [ "$huion_on" = true ] && [ -n "$hdmi_mirror" ] && [ "$hdmi_mirror" != "none" ]; then
  huion_display_mode="mirror"
elif [ "$huion_on" = true ]; then
  huion_display_mode="extend"
fi

huion_rotation=0
if [ "$tab_transform" = "2" ] || [ "$tab_left_handed" = "1" ]; then
  huion_rotation=180
fi

drawing_mode=false
[ -f "$DRAWING_MODE_FILE" ] && [ "$huion_on" = true ] && drawing_mode=true

# === KDE Connect Phone Status (20s TTL cache; bypassed on Share subpage) ===
phone_connected=false
phone_name="Phone"
phone_status="No phone connected"
kc_name=""
now_sec="$(printf '%(%s)T' -1)"
phone_cache_fresh=false
if [ "$control_page" != "share" ] && [ -r "$PHONE_CACHE_FILE" ]; then
  IFS='|' read -r p_ts p_val < "$PHONE_CACHE_FILE" || true
  case "$p_ts" in
    ''|*[!0-9]*) ;;
    *)
      if [ $(( now_sec - p_ts )) -lt 20 ]; then
        kc_name="$p_val"
        phone_cache_fresh=true
      fi
      ;;
  esac
fi

if [ "$phone_cache_fresh" != true ] && command -v kdeconnect-cli >/dev/null 2>&1; then
  kc_name="$(timeout 1.2 kdeconnect-cli -a --name-only 2>/dev/null | head -n 1 || true)"
  printf '%s|%s\n' "$now_sec" "$kc_name" > "${PHONE_CACHE_FILE}.tmp.$$" && mv -f "${PHONE_CACHE_FILE}.tmp.$$" "$PHONE_CACHE_FILE"
fi

if [ -n "$kc_name" ]; then
  phone_connected=true
  phone_name="$kc_name"
  phone_status="Connected · ${kc_name}"
fi

# === Notifications (Dunst DND) ===
dnd=false
if command -v dunstctl >/dev/null 2>&1; then
  [ "$(timeout 1 dunstctl is-paused 2>/dev/null || echo false)" = "true" ] && dnd=true
fi

# === Wi-Fi (1-call nmcli fast path) ===
wifi_on=false
wifi_label="Off"
if command -v nmcli >/dev/null 2>&1; then
  wifi_line="$(timeout 1.5 nmcli -t -f TYPE,STATE,CONNECTION dev 2>/dev/null | awk -F: '$1=="wifi" {print $2 ":" $3; exit}' || true)"
  case "$wifi_line" in
    connected:*)
      wifi_on=true
      wifi_label="${wifi_line#connected:}"
      [ -z "$wifi_label" ] && wifi_label="On"
      ;;
    disconnected:*|connecting*)
      wifi_on=true
      wifi_label="On"
      ;;
    unavailable:*|"")
      wifi_on=false
      wifi_label="Off"
      ;;
  esac
fi

# === Network Route & Pure /proc/uptime ===
net_online=false; net_iface="No network"; net_ip="Offline"
route_info="$(ip -4 route get 1.1.1.1 2>/dev/null | head -n 1 || true)"
if [ -n "$route_info" ]; then
  net_online=true
  net_iface="$(printf '%s' "$route_info" | awk '{for(i=1;i<=NF;i++) if($i=="dev") print $(i+1)}')"
  net_ip="$(printf '%s' "$route_info" | awk '{for(i=1;i<=NF;i++) if($i=="src") print $(i+1)}')"
fi

up_str="online"
if [ -r /proc/uptime ]; then
  read -r up_raw _ < /proc/uptime
  up_s="${up_raw%%.*}"
  up_d=$(( up_s / 86400 ))
  up_h=$(( (up_s % 86400) / 3600 ))
  up_m=$(( (up_s % 3600) / 60 ))
  if [ "$up_d" -gt 0 ]; then
    up_str="${up_d}d ${up_h}h"
  elif [ "$up_h" -gt 0 ]; then
    up_str="${up_h}h ${up_m}m"
  else
    up_str="${up_m}m"
  fi
fi

# === JSON Output & Cache ===
out="$(jq -cn \
  --argjson game_mode "$game_mode" \
  --arg game_mode_sub "$game_mode_sub" \
  --argjson keep_awake "$keep_awake" \
  --argjson replay_on "$replay_on" \
  --argjson rec_on "$rec_on" \
  --arg rec_mode "$rec_mode" \
  --arg rec_sub "$rec_sub" \
  --argjson brightness "$brightness" \
  --argjson nightlight_on "$nightlight_on" \
  --argjson nightlight_level "$nightlight_level" \
  --arg nightlight_label "$nightlight_label" \
  --argjson huion_on "$huion_on" \
  --argjson huion_connected "$huion_connected" \
  --arg huion_status "$huion_status" \
  --argjson huion_tablet_found "$huion_tablet_found" \
  --arg huion_tablet_name "${huion_tablet_name:0:26}" \
  --argjson huion_mapped "$huion_mapped" \
  --arg huion_tablet_output "$huion_tablet_output" \
  --arg huion_display_mode "$huion_display_mode" \
  --argjson huion_rotation "$huion_rotation" \
  --argjson drawing_mode "$drawing_mode" \
  --argjson phone_connected "$phone_connected" \
  --arg phone_name "${phone_name:0:22}" \
  --arg phone_status "${phone_status:0:28}" \
  --argjson dnd "$dnd" \
  --argjson wifi_on "$wifi_on" \
  --arg wifi_label "${wifi_label:0:18}" \
  --argjson net_online "$net_online" \
  --arg net_iface "${net_iface:-Network}" \
  --arg net_ip "${net_ip:-Offline}" \
  --arg uptime "$up_str" \
  '{
    game_mode:$game_mode,
    game_mode_sub:$game_mode_sub,
    keep_awake:$keep_awake,
    replay_on:$replay_on,
    rec_on:$rec_on,
    rec_mode:$rec_mode,
    rec_sub:$rec_sub,
    brightness:$brightness,
    nightlight_on:$nightlight_on,
    nightlight_level:$nightlight_level,
    nightlight_label:$nightlight_label,
    huion_on:$huion_on,
    huion_connected:$huion_connected,
    huion_status:$huion_status,
    huion_tablet_found:$huion_tablet_found,
    huion_tablet_name:$huion_tablet_name,
    huion_mapped:$huion_mapped,
    huion_tablet_output:$huion_tablet_output,
    huion_display_mode:$huion_display_mode,
    huion_rotation:$huion_rotation,
    drawing_mode:$drawing_mode,
    phone_connected:$phone_connected,
    phone_name:$phone_name,
    phone_status:$phone_status,
    dnd:$dnd,
    wifi_on:$wifi_on,
    wifi_label:$wifi_label,
    net_online:$net_online,
    net_iface:$net_iface,
    net_ip:$net_ip,
    uptime:$uptime
  }')"

printf '%s\n' "$out" > "${CACHE_FILE}.tmp.$$" && mv -f "${CACHE_FILE}.tmp.$$" "$CACHE_FILE"
printf '%s\n' "$out"
