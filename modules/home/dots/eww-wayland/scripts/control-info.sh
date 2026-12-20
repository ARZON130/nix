#!/usr/bin/env bash
# Collects live Hyprland compositor, Game Mode, Caffeine, Night Light, Huion/HDMI-A-1,
# KDE Connect, DND, network, and uptime state for Wayland Eww popups.
set -u
export LC_TIME=en_US.UTF-8
export LC_NUMERIC=C
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
OPEN_WIN_FILE="/tmp/arzon-open-win"
CACHE_FILE="/tmp/arzon-wl-cache-control.json"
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

# === Game Mode (Hyprland animations/FX + DND) ===
game_mode=false
anim_enabled="$(timeout 1 hyprctl -j getoption animations:enabled 2>/dev/null | jq -r '.int // 1' 2>/dev/null || echo 1)"
if [ -f "$GAMEMODE_FILE" ] || [ "$anim_enabled" = "0" ]; then
  game_mode=true
fi
if [ "$game_mode" = true ]; then
  game_mode_sub="Active (No FX + DND)"
else
  game_mode_sub="Off (Normal)"
fi

# === Keep Awake (Caffeine / hypridle) ===
keep_awake=false
[ -f "$KEEPAWAKE_FILE" ] && keep_awake=true

# === Brightness (Instant cache file; avoids blocking ddcutil getvcp in defpoll) ===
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

# === Huion Kamvas 13 (HDMI-A-1 Display & Hyprland Tablet Mapping) ===
huion_on=false
huion_connected=false
mons_all="$(timeout 1.5 hyprctl -j monitors all 2>/dev/null || echo '[]')"
hdmi_state="$(printf '%s' "$mons_all" | jq -r 'map(select(.name == "HDMI-A-1"))[0] | if . == null then "missing" elif .disabled == true then "disabled" else "active" end' 2>/dev/null || echo "missing")"
case "$hdmi_state" in
  active)   huion_connected=true; huion_on=true ;;
  disabled) huion_connected=true; huion_on=false ;;
esac

if [ "$huion_on" = true ]; then huion_status="Active · HDMI-A-1"
elif [ "$huion_connected" = true ]; then huion_status="Connected (off)"
else huion_status="Disconnected"; fi

huion_tablet_found=false
huion_tablet_name="No tablet"
huion_mapped=false

dev_json="$(timeout 1.5 hyprctl -j devices 2>/dev/null || echo '{}')"
tab_name="$(printf '%s' "$dev_json" | jq -r '(.tablets // []) | map(.name // empty) | map(select(test("huion|kamvas|gs1331|stylus|pen"; "i")))[0] // (.tablets // [])[0].name // empty' 2>/dev/null || true)"
if [ -n "$tab_name" ]; then
  huion_tablet_found=true
  huion_tablet_name="$tab_name"
fi

tab_out="$(timeout 1 hyprctl -j getoption input:tablet:output 2>/dev/null | jq -r '.str // ""' 2>/dev/null || true)"
huion_tablet_output="FREE"
case "$tab_out" in
  ""|"[[EMPTY]]") huion_tablet_output="FREE" ;;
  *)              huion_tablet_output="$tab_out" ;;
esac
if [ "$huion_on" = true ] && [ "$tab_out" = "HDMI-A-1" ]; then
  huion_mapped=true
fi

drawing_mode=false
if [ -f "$DRAWING_MODE_FILE" ] && [ "$huion_on" = true ]; then
  drawing_mode=true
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
    wifi_label="${wifi_ssid:-On}"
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
  --arg huion_tablet_output "$huion_tablet_output" \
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
