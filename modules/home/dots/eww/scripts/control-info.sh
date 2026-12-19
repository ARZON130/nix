#!/usr/bin/env bash
# Collects live compositor, Game Mode, Keep Awake, Night Light, Huion/HDMI-1,
# KDE Connect, DND, network, and uptime state for Eww.
# Returns cached state immediately when no panel consuming control_data is open.
set -u
export LC_TIME=en_US.UTF-8
export LC_NUMERIC=C

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
OPEN_WIN_FILE="/tmp/arzon-open-win"
CACHE_FILE="/tmp/arzon-cache-control.json"
GAMEMODE_FILE="/tmp/arzon-gamemode-active"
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

# === Game Mode (Picom + DND + Blanking) ===
game_mode=false
if [ -f "$GAMEMODE_FILE" ] || ! pgrep -x picom >/dev/null 2>&1; then
  game_mode=true
fi
if [ "$game_mode" = true ]; then
  game_mode_sub="Active (No Picom + DND)"
else
  game_mode_sub="Off (Normal)"
fi

# === Keep Awake (DPMS / Screen Blanking) ===
keep_awake=false
if [ -f "$KEEPAWAKE_FILE" ]; then
  keep_awake=true
elif command -v xset >/dev/null 2>&1; then
  xset_out="$(timeout 2 xset q 2>/dev/null || true)"
  if printf '%s\n' "$xset_out" | grep -q "DPMS is Disabled"; then
    keep_awake=true
  fi
fi

# === Brightness (Instant cache file only; never run ddcutil getvcp in defpoll) ===
brightness=100
if [ -r "$BRIGHTNESS_VAL_FILE" ]; then
  IFS= read -r brightness < "$BRIGHTNESS_VAL_FILE"
  case "$brightness" in ''|*[!0-9]*) brightness=100 ;; esac
  [ "$brightness" -gt 100 ] && brightness=100
  [ "$brightness" -lt 10 ] && brightness=10
fi

# === Night Light / Gamma ===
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

# === Huion Kamvas 13 (HDMI-1 Display & Stylus Mapping) ===
huion_on=false
huion_connected=false
hdmi_line="$(timeout 2 xrandr --query 2>/dev/null | grep "^HDMI-1 " | head -n 1 || true)"
case "$hdmi_line" in
  "HDMI-1 connected"*)
    huion_connected=true
    printf '%s' "$hdmi_line" | grep -Eq '[0-9]+x[0-9]+\+[0-9]+\+[0-9]+' && huion_on=true
    ;;
esac

if [ "$huion_on" = true ]; then huion_status="Active · HDMI-1"
elif [ "$huion_connected" = true ]; then huion_status="Connected (off)"
else huion_status="Disconnected"; fi

huion_tablet_found=false
huion_tablet_name="No tablet"
huion_mapped=false
huion_id=""

if command -v xsetwacom >/dev/null 2>&1; then
  wacom_line="$(timeout 2 xsetwacom --list devices 2>/dev/null | grep -iE 'huion|kamvas|gs1331|stylus' | head -n 1 || true)"
  if [ -n "$wacom_line" ]; then
    huion_tablet_found=true
    huion_tablet_name="$(printf '%s' "$wacom_line" | sed 's/[[:space:]]*id:.*//; s/[[:space:]]*$//')"
  fi
fi

if command -v xinput >/dev/null 2>&1; then
  xinput_all="$(timeout 2 xinput list 2>/dev/null | grep -iE 'huion|kamvas|gs1331' | grep 'slave  pointer' || true)"
  xinput_line="$(printf '%s\n' "$xinput_all" | grep -viE 'pad|dial' | head -n 1 || true)"
  [ -z "$xinput_line" ] && xinput_line="$(printf '%s\n' "$xinput_all" | head -n 1 || true)"
  if [ -n "$xinput_line" ]; then
    huion_tablet_found=true
    if [ "$huion_tablet_name" = "No tablet" ]; then
      huion_tablet_name="$(printf '%s' "$xinput_line" | sed -n 's/.*↳[[:space:]]*\(.*\)[[:space:]]*id=.*/\1/p' | sed 's/[[:space:]]*$//')"
    fi
    huion_id="$(printf '%s' "$xinput_line" | sed -n 's/.*id=\([0-9]\+\).*/\1/p')"
    if [ -n "$huion_id" ]; then
      ctm="$(timeout 2 xinput list-props "$huion_id" 2>/dev/null | awk -F: '/Coordinate Transformation Matrix/{gsub(/[[:space:]]/,"",$2); print $2; exit}')"
      if [ -n "$ctm" ] && [ "$ctm" != "1.000000,0.000000,0.000000,0.000000,1.000000,0.000000,0.000000,0.000000,1.000000" ]; then
        huion_mapped=true
      fi
    fi
  fi
fi

if [ "$huion_on" = false ]; then
  huion_mapped=false
fi

# === KDE Connect Phone Status ===
phone_connected=false
phone_name="Phone"
phone_status="No phone connected"
if command -v kdeconnect-cli >/dev/null 2>&1; then
  kc_name="$(timeout 1.5 kdeconnect-cli -a --name-only 2>/dev/null | head -n 1 || true)"
  if [ -n "$kc_name" ]; then
    phone_connected=true
    phone_name="$kc_name"
    phone_status="Connected · ${kc_name}"
  fi
else
  phone_status="Rebuild required"
fi

# === Notifications (Dunst DND) ===
dnd=false
if command -v dunstctl >/dev/null 2>&1; then
  [ "$(timeout 1 dunstctl is-paused 2>/dev/null || echo false)" = "true" ] && dnd=true
fi

# === Wi-Fi, Network & Uptime ===
wifi_on=false
wifi_label="Off"
if command -v nmcli >/dev/null 2>&1; then
  wifi_radio="$(timeout 2 nmcli radio wifi 2>/dev/null | head -n 1 || true)"
  if [ "$wifi_radio" = "enabled" ]; then
    wifi_on=true
    wifi_ssid="$(timeout 2 nmcli -t -f TYPE,STATE,CONNECTION dev 2>/dev/null | awk -F: '$1=="wifi" && $2=="connected" {print $3; exit}' || true)"
    if [ -n "$wifi_ssid" ]; then
      wifi_label="$wifi_ssid"
    else
      wifi_label="On"
    fi
  fi
fi

net_online=false; net_iface="No network"; net_ip="Offline"
route_info="$(timeout 2 ip -4 route get 1.1.1.1 2>/dev/null | head -n 1 || true)"
if [ -n "$route_info" ]; then
  net_online=true
  net_iface="$(printf '%s' "$route_info" | awk '{for(i=1;i<=NF;i++) if($i=="dev") print $(i+1)}')"
  net_ip="$(printf '%s' "$route_info" | awk '{for(i=1;i<=NF;i++) if($i=="src") print $(i+1)}')"
fi

up_str="$(timeout 2 uptime -p 2>/dev/null | sed 's/^up //' || echo 'online')"

# === JSON Output & Cache ===
out="$(jq -cn \
  --argjson game_mode "$game_mode" \
  --arg game_mode_sub "$game_mode_sub" \
  --argjson keep_awake "$keep_awake" \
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
