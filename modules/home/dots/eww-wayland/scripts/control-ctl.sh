#!/usr/bin/env bash
# Non-blocking Wayland/Hyprland system actions for Control Center & Power menu.
# - Applies DDC/CI brightness to ALL compatible monitors (e.g. DP-2 + HDMI-A-1) in parallel
#   using cached I2C bus numbers (--bus N --noverify --sleep-multiplier 0.1).
# - Coalesces rapid slider drags via pending files + singleton flock workers without
#   spawning mid-drag Eww polls or OSD floods.
set -u
export LC_NUMERIC=C
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EWW_CFG="${ARZON_EWW_WL_CFG:-$HOME/.config/eww-wayland}"
[ -d "$EWW_CFG" ] || EWW_CFG="$(cd "$SCRIPT_DIR/.." && pwd)"
X11_SCRIPTS="$HOME/.config/eww/scripts"

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
SETTINGS_FILE="$STATE_DIR/settings.json"
GAMEMODE_FILE="/tmp/arzon-gamemode-active"
KEEPAWAKE_FILE="/tmp/arzon-keep-awake"
BRIGHTNESS_VAL_FILE="/tmp/arzon-brightness.val"
BRIGHTNESS_OSD_FLAG="/tmp/arzon-wl-brightness.osd"
DDC_BUS_CACHE="/tmp/arzon-wl-ddc-buses.cache"
CONTROL_PAGE_FILE="/tmp/arzon-control-page"
CONTROL_CACHE_FILE="/tmp/arzon-wl-cache-control.json"
BT_CACHE_FILE="/tmp/arzon-wl-cache-bt.json"
PHONE_CACHE_FILE="/tmp/arzon-wl-cache-phone"
NIGHTLIGHT_FILE="$STATE_DIR/nightlight"
NIGHTLIGHT_LAST_FILE="$STATE_DIR/nightlight-last"
HUION_STATE_FILE="$STATE_DIR/huion-enabled"
HUION_MAPPED_FILE="$STATE_DIR/huion-mapped"
HUION_TABLET_OUT_FILE="$STATE_DIR/huion-tablet-output"
HUION_DISPLAY_MODE_FILE="$STATE_DIR/huion-display-mode"
HUION_ROTATION_FILE="$STATE_DIR/huion-rotation"
DRAWING_MODE_FILE="/tmp/arzon-drawing-mode"

mkdir -p "$STATE_DIR"

# === Helpers ===
spawn_detached() {
  if command -v setsid >/dev/null 2>&1; then
    setsid -f "$@" </dev/null >/dev/null 2>&1 7>&- 8>&- 9>&-
  else
    nohup "$@" </dev/null >/dev/null 2>&1 7>&- 8>&- 9>&- &
  fi
}

poll_control_async() {
  rm -f "$CONTROL_CACHE_FILE"
  spawn_detached bash -c '
    out="$("'"$EWW_CFG"'/scripts/control-info.sh" 2>/dev/null || true)"
    [ -n "$out" ] && timeout 2 eww -c "'"$EWW_CFG"'" update "control_data=${out}" >/dev/null 2>&1 || true
  '
}

poll_bt_async() {
  rm -f "$BT_CACHE_FILE"
  spawn_detached timeout 2 eww -c "$EWW_CFG" poll bt_data
}

poll_notif_async() {
  spawn_detached timeout 2 eww -c "$EWW_CFG" poll notif_data
}

notify_low() {
  local app="$1" title="$2" body="$3"
  command -v notify-send >/dev/null 2>&1 && \
    spawn_detached timeout 2 notify-send -u low -a "$app" "$title" "$body"
}

active_monitors_sig() {
  timeout 1 hyprctl -j monitors 2>/dev/null | jq -r '[.[] | select(.disabled != true) | .name] | sort | join(",")' 2>/dev/null || echo "default"
}

# Cache DDC/CI I2C bus numbers keyed by active monitor topology so brightness writes
# hit all compatible displays (DP-2 + HDMI-A-1) in parallel without re-scanning I2C.
get_ddc_buses() {
  command -v ddcutil >/dev/null 2>&1 || return 1
  local sig cached_sig="" cached_buses=""
  sig="$(active_monitors_sig)"

  if [ -r "$DDC_BUS_CACHE" ]; then
    IFS='|' read -r cached_sig cached_buses < "$DDC_BUS_CACHE" || true
    if [ "$cached_sig" = "$sig" ] && [ -n "$cached_buses" ]; then
      printf '%s\n' "$cached_buses"
      return 0
    fi
  fi

  local buses
  buses="$(timeout 5 ddcutil detect --brief 2>/dev/null | awk '/\/dev\/i2c-[0-9]+/ { sub(/.*\/dev\/i2c-/, ""); sub(/[^0-9].*/, ""); if ($0 != "") print $0 }' | sort -nu | tr '\n' ' ' | sed 's/[[:space:]]*$//')"
  if [ -n "$buses" ]; then
    printf '%s|%s\n' "$sig" "$buses" > "${DDC_BUS_CACHE}.tmp.$$" && mv -f "${DDC_BUS_CACHE}.tmp.$$" "$DDC_BUS_CACHE"
    printf '%s\n' "$buses"
    return 0
  fi
  return 1
}

apply_brightness_hw() {
  local val="$1"
  local buses bus pids=() applied=false

  if buses="$(get_ddc_buses)"; then
    for bus in $buses; do
      timeout 3 ddcutil setvcp 10 "$val" --bus "$bus" --noverify --sleep-multiplier 0.1 </dev/null >/dev/null 2>&1 &
      pids+=("$!")
    done
    for pid in "${pids[@]}"; do
      if wait "$pid" 2>/dev/null; then
        applied=true
      fi
    done
  fi

  if [ "$applied" != true ] && command -v brightnessctl >/dev/null 2>&1; then
    timeout 1.5 brightnessctl set "${val}%" </dev/null >/dev/null 2>&1 || true
  fi
}

apply_nightlight_hw() {
  local lvl="$1"
  pkill -x hyprsunset 2>/dev/null || true
  pkill -x wlsunset 2>/dev/null || true

  if [ "$lvl" -le 0 ]; then
    return 0
  fi

  local kelvin=$(( 6500 - (lvl * 31) ))
  [ "$kelvin" -lt 2500 ] && kelvin=2500
  [ "$kelvin" -gt 6500 ] && kelvin=6500

  # hyprsunset applies CTM color temperature globally across all active Wayland monitors
  if command -v hyprsunset >/dev/null 2>&1; then
    spawn_detached hyprsunset -t "$kelvin"
  elif command -v wlsunset >/dev/null 2>&1; then
    spawn_detached wlsunset -T "$((kelvin + 100))" -t "$kelvin"
  else
    notify_low "Night Light" "Night Light" "hyprsunset is not installed."
  fi
}

detect_huion_tablet_name() {
  local name=""
  name="$(timeout 1.5 hyprctl -j devices 2>/dev/null | jq -r '
    (.tablets // []) | map(.name // empty) |
    map(select(test("huion|kamvas|gs1331|stylus|pen"; "i")))[0] //
    (.tablets // [])[0].name // empty
  ' 2>/dev/null || true)"
  [ -n "$name" ] && printf '%s' "$name" || printf 'huion-huion-tablet_gs1331-pen'
}

apply_tablet_output() {
  local out="$1"
  local dev
  dev="$(detect_huion_tablet_name)"
  timeout 1.5 hyprctl --batch "keyword input:tablet:output ${out};keyword device[${dev}]:output ${out}" </dev/null >/dev/null 2>&1
}

apply_tablet_rotation() {
  local deg="$1" trans=0 lh="false" dev
  if [ "$deg" = "180" ]; then
    trans=2
    lh="true"
  fi
  dev="$(detect_huion_tablet_name)"
  timeout 1.5 hyprctl --batch "\
    keyword input:tablet:transform ${trans};\
    keyword input:tablet:left_handed ${lh};\
    keyword device[${dev}]:transform ${trans};\
    keyword device[${dev}]:left_handed ${lh}" </dev/null >/dev/null 2>&1
}

map_huion_to_hdmi() {
  apply_tablet_output "HDMI-A-1"
}

reload_waybar_async() {
  spawn_detached "$EWW_CFG/scripts/settings-ctl.sh" launch-bar
}

graceful_ui_shutdown() {
  trap '' HUP PIPE
  pkill -TERM -f "[a]udio-listen\.sh" 2>/dev/null || true
  pkill -TERM -f "[m]edia-listen\.sh" 2>/dev/null || true
  pkill -TERM -f "[p]actl subscribe" 2>/dev/null || true
  timeout 1.5 eww -c "$EWW_CFG" kill </dev/null >/dev/null 2>&1 || true
  pkill -TERM -x ".eww-wrapped" 2>/dev/null || true
}

# === Command Dispatch ===
case "${1:-}" in
  set-page)
    page="${2:-home}"
    case "$page" in home|bt|huion|share) ;; *) page="home" ;; esac
    printf '%s\n' "$page" > "$CONTROL_PAGE_FILE"
    timeout 2 eww -c "$EWW_CFG" update "control_page=${page}" </dev/null >/dev/null 2>&1 || true
    case "$page" in
      bt)
        poll_bt_async
        ;;
      share)
        rm -f "$PHONE_CACHE_FILE"
        poll_control_async
        ;;
      huion)
        poll_control_async
        ;;
    esac
    ;;

  ddc-refresh)
    rm -f "$DDC_BUS_CACHE"
    get_ddc_buses || true
    ;;

  gamemode-toggle)
    # Instant Hyprland keyword toggle (never triggers a heavy `hyprctl reload`)
    if [ ! -f "$GAMEMODE_FILE" ]; then
      touch "$GAMEMODE_FILE"
      timeout 1.5 hyprctl --batch "\
        keyword animations:enabled 0;\
        keyword decoration:shadow:enabled 0;\
        keyword decoration:blur:enabled 0;\
        keyword general:gaps_in 0;\
        keyword general:gaps_out 0;\
        keyword decoration:rounding 0" </dev/null >/dev/null 2>&1 || true
      command -v dunstctl >/dev/null 2>&1 && timeout 1.5 dunstctl set-paused true </dev/null >/dev/null 2>&1 || true
    else
      rm -f "$GAMEMODE_FILE"
      saved_r=14
      if [ -r "$SETTINGS_FILE" ]; then
        saved_r="$(jq -r '.border_radius // 14' "$SETTINGS_FILE" 2>/dev/null || echo 14)"
        case "$saved_r" in ''|*[!0-9]*) saved_r=14 ;; esac
      fi
      timeout 1.5 hyprctl --batch "\
        keyword animations:enabled 1;\
        keyword decoration:shadow:enabled 1;\
        keyword decoration:blur:enabled 1;\
        keyword general:gaps_in 7;\
        keyword general:gaps_out 15;\
        keyword decoration:rounding ${saved_r}" </dev/null >/dev/null 2>&1 || true
      command -v dunstctl >/dev/null 2>&1 && timeout 1.5 dunstctl set-paused false </dev/null >/dev/null 2>&1 || true
      notify_low "Game Mode" "Game Mode" "Off (Hyprland FX & notifications restored)"
    fi
    poll_control_async
    poll_notif_async
    ;;

  wifi-toggle)
    if command -v nmcli >/dev/null 2>&1; then
      if [ "$(timeout 1.5 nmcli radio wifi 2>/dev/null | head -n 1 || true)" = "enabled" ]; then
        timeout 2 nmcli radio wifi off </dev/null >/dev/null 2>&1 || true
      else
        timeout 2 nmcli radio wifi on </dev/null >/dev/null 2>&1 || true
      fi
    fi
    poll_control_async
    ;;

  keep-awake-toggle)
    if [ -f "$KEEPAWAKE_FILE" ]; then
      rm -f "$KEEPAWAKE_FILE"
      if command -v hypridle >/dev/null 2>&1 && ! pgrep -x hypridle >/dev/null 2>&1; then
        [ -f "$HOME/.config/hypr/hypridle.conf" ] && spawn_detached hypridle
      fi
      notify_low "Caffeine" "Caffeine" "Disabled (idle behavior restored)"
    else
      touch "$KEEPAWAKE_FILE"
      pkill -x hypridle 2>/dev/null || true
      notify_low "Caffeine" "Caffeine" "Enabled (screen will stay awake)"
    fi
    poll_control_async
    ;;

  brightness-set)
    val="$(printf '%.0f' "${2:-100}" 2>/dev/null || echo 100)"
    case "$val" in ''|*[!0-9]*) val=100 ;; esac
    [ "$val" -gt 100 ] && val=100
    [ "$val" -lt 10 ] && val=10
    pending="/tmp/arzon-wl-brightness.pending"
    printf '%s\n' "$val" > "$pending"
    printf '%s\n' "$val" > "$BRIGHTNESS_VAL_FILE"
    if [ "${3:-}" = "--no-osd" ]; then
      printf '0\n' > "$BRIGHTNESS_OSD_FLAG"
    else
      printf '1\n' > "$BRIGHTNESS_OSD_FLAG"
    fi
    # Never poll Eww or spawn OSD per-tick during slider drags; delegate to coalesced worker
    spawn_detached "$0" _brightness-worker
    ;;

  _brightness-worker)
    pending="/tmp/arzon-wl-brightness.pending"
    lock="/tmp/arzon-wl-brightness.lock"
    if command -v flock >/dev/null 2>&1; then
      exec 9>"$lock"
      flock -n 9 || exit 0
    fi
    last=""
    # Coalesce initial GTK3 slider burst before touching I2C
    sleep 0.14
    while true; do
      cur="$(cat "$pending" 2>/dev/null || true)"
      case "$cur" in ''|*[!0-9]*) break ;; esac
      if [ "$cur" != "$last" ]; then
        printf '%s\n' "$cur" > "$BRIGHTNESS_VAL_FILE"
        apply_brightness_hw "$cur"
        osd_wanted="0"
        [ -r "$BRIGHTNESS_OSD_FLAG" ] && IFS= read -r osd_wanted < "$BRIGHTNESS_OSD_FLAG"
        [ "$osd_wanted" = "1" ] && spawn_detached "$SCRIPT_DIR/osd.sh" brightness "$cur"
        last="$cur"
      fi
      sleep 0.16
      cur="$(cat "$pending" 2>/dev/null || true)"
      [ "$cur" = "$last" ] && break
    done
    poll_control_async
    exec 9>&- 2>/dev/null || true
    ;;

  color-picker)
    "$EWW_CFG/scripts/popup-toggle.sh" close </dev/null >/dev/null 2>&1 || true
    if ! command -v hyprpicker >/dev/null 2>&1; then
      notify_low "Color Picker" "Color Picker" "hyprpicker not installed."
      exit 0
    fi
    sleep 0.2
    hex="$(timeout 30 hyprpicker -a </dev/null 2>/dev/null | tr -d '[:space:]' || true)"
    if [ -n "$hex" ]; then
      command -v wl-copy >/dev/null 2>&1 && printf '%s' "$hex" | wl-copy 2>/dev/null || true
      notify_low "Color Picker" "Color Copied" "${hex} copied to clipboard"
    fi
    ;;

  nightlight-toggle)
    cur=0
    [ -r "$NIGHTLIGHT_FILE" ] && IFS= read -r cur < "$NIGHTLIGHT_FILE"
    case "$cur" in ''|*[!0-9]*) cur=0 ;; esac
    if [ "$cur" -gt 0 ]; then
      printf '%s\n' "$cur" > "$NIGHTLIGHT_LAST_FILE"
      printf '0\n' > "$NIGHTLIGHT_FILE"
      target=0
    else
      target=45
      if [ -r "$NIGHTLIGHT_LAST_FILE" ]; then
        IFS= read -r target < "$NIGHTLIGHT_LAST_FILE"
        case "$target" in ''|*[!0-9]*) target=45 ;; esac
        [ "$target" -lt 10 ] && target=45
      fi
      printf '%s\n' "$target" > "$NIGHTLIGHT_FILE"
    fi
    printf '%s\n' "$target" > /tmp/arzon-wl-nightlight.pending
    poll_control_async
    spawn_detached "$0" _nightlight-worker
    ;;

  nightlight-set)
    val="$(printf '%.0f' "${2:-0}" 2>/dev/null || echo 0)"
    case "$val" in ''|*[!0-9]*) val=0 ;; esac
    [ "$val" -gt 100 ] && val=100
    [ "$val" -lt 0 ] && val=0
    printf '%s\n' "$val" > "$NIGHTLIGHT_FILE"
    [ "$val" -gt 0 ] && printf '%s\n' "$val" > "$NIGHTLIGHT_LAST_FILE"
    printf '%s\n' "$val" > /tmp/arzon-wl-nightlight.pending
    # Defer Eww poll until drag settles so GTK3 scale never jumps backwards
    spawn_detached "$0" _nightlight-worker
    ;;

  _nightlight-worker)
    pending="/tmp/arzon-wl-nightlight.pending"
    lock="/tmp/arzon-wl-nightlight.lock"
    if command -v flock >/dev/null 2>&1; then
      exec 9>"$lock"
      flock -n 9 || exit 0
    fi
    last=""
    sleep 0.14
    while true; do
      cur="$(cat "$pending" 2>/dev/null || true)"
      case "$cur" in ''|*[!0-9]*) break ;; esac
      if [ "$cur" != "$last" ]; then
        apply_nightlight_hw "$cur"
        last="$cur"
      fi
      sleep 0.16
      cur="$(cat "$pending" 2>/dev/null || true)"
      [ "$cur" = "$last" ] && break
    done
    poll_control_async
    exec 9>&- 2>/dev/null || true
    ;;

  huion-toggle)
    hdmi_state="$(timeout 1.5 hyprctl -j monitors all 2>/dev/null | jq -r 'map(select(.name == "HDMI-A-1"))[0] | if . == null then "missing" elif .disabled == true then "disabled" else "active" end' 2>/dev/null || echo "missing")"
    if [ "$hdmi_state" = "active" ]; then
      # Ensure DP-2 stays enabled before disabling HDMI-A-1
      timeout 2 hyprctl keyword monitor "DP-2,1920x1080@179.96,0x0,1" </dev/null >/dev/null 2>&1 || true
      # Close HDMI-A-1 backdrop BEFORE removing wl_output so GTK3 layer-shell never hangs
      timeout 1.5 eww -c "$EWW_CFG" close arzon-backdrop-HDMI-A-1 </dev/null >/dev/null 2>&1 || true
      sleep 0.06
      timeout 2 hyprctl keyword monitor "HDMI-A-1,disable" </dev/null >/dev/null 2>&1 || true
      apply_tablet_output "DP-2" || true
      printf 'disabled\n' > "$HUION_STATE_FILE"
      printf 'single\n' > "$HUION_DISPLAY_MODE_FILE"
      printf 'DP-2\n' > "$HUION_TABLET_OUT_FILE"
      printf 'false\n' > "$HUION_MAPPED_FILE"
      rm -f "$DRAWING_MODE_FILE" "$DDC_BUS_CACHE"
      "$EWW_CFG/scripts/settings-ctl.sh" sync-hypr </dev/null >/dev/null 2>&1 || true
      reload_waybar_async
      notify_low "Huion Mode" "Huion Mode" "HDMI-A-1 disabled · Stylus moved to DP-2"
    elif [ "$hdmi_state" = "disabled" ]; then
      timeout 2 hyprctl --batch "\
        keyword monitor DP-2,1920x1080@179.96,0x0,1;\
        keyword monitor HDMI-A-1,1920x1080@60,1920x0,1" </dev/null >/dev/null 2>&1 || true
      printf 'active\n' > "$HUION_STATE_FILE"
      printf 'extend\n' > "$HUION_DISPLAY_MODE_FILE"
      rm -f "$DDC_BUS_CACHE"
      sleep 0.25
      if map_huion_to_hdmi; then
        printf 'true\n' > "$HUION_MAPPED_FILE"
        printf 'HDMI-A-1\n' > "$HUION_TABLET_OUT_FILE"
      fi
      "$EWW_CFG/scripts/settings-ctl.sh" sync-hypr </dev/null >/dev/null 2>&1 || true
      reload_waybar_async
      notify_low "Huion Mode" "Huion Mode" "HDMI-A-1 active · Kamvas 13 mapped to HDMI-A-1"
    else
      notify_low "Huion Mode" "Huion Mode" "HDMI-A-1 cable disconnected"
    fi
    poll_control_async
    ;;

  huion-map)
    if timeout 1.5 hyprctl -j monitors 2>/dev/null | jq -e 'any(.[]; .name == "HDMI-A-1" and (.disabled | not))' >/dev/null 2>&1; then
      if map_huion_to_hdmi; then
        printf 'true\n' > "$HUION_MAPPED_FILE"
        printf 'HDMI-A-1\n' > "$HUION_TABLET_OUT_FILE"
        "$EWW_CFG/scripts/settings-ctl.sh" sync-hypr </dev/null >/dev/null 2>&1 || true
        notify_low "Huion Mode" "Huion Mode" "Tablet input mapped exclusively to HDMI-A-1"
      else
        notify_low "Huion Mode" "Huion Mode" "Failed to map tablet to HDMI-A-1"
      fi
    else
      notify_low "Huion Mode" "Huion Mode" "Enable HDMI-A-1 display first"
    fi
    poll_control_async
    ;;

  huion-toggle-output)
    cur_out="$(timeout 1.5 hyprctl -j getoption input:tablet:output 2>/dev/null | jq -r '.str // ""' 2>/dev/null || true)"
    if [ "$cur_out" = "HDMI-A-1" ]; then
      if timeout 1.5 hyprctl -j monitors 2>/dev/null | jq -e 'any(.[]; .name == "DP-2" and (.disabled | not))' >/dev/null 2>&1; then
        next_out="DP-2"
      else
        next_out="HDMI-A-1"
        notify_low "Huion Stylus" "DP-2 Inactive" "Keeping stylus mapped to HDMI-A-1"
      fi
    else
      if timeout 1.5 hyprctl -j monitors 2>/dev/null | jq -e 'any(.[]; .name == "HDMI-A-1" and (.disabled | not))' >/dev/null 2>&1; then
        next_out="HDMI-A-1"
      else
        next_out="DP-2"
        notify_low "Huion Stylus" "HDMI-A-1 Inactive" "Keeping stylus mapped to DP-2"
      fi
    fi
    apply_tablet_output "$next_out" || true
    printf '%s\n' "$next_out" > "$HUION_TABLET_OUT_FILE"
    if [ "$next_out" = "HDMI-A-1" ]; then
      printf 'true\n' > "$HUION_MAPPED_FILE"
    else
      printf 'false\n' > "$HUION_MAPPED_FILE"
    fi
    "$EWW_CFG/scripts/settings-ctl.sh" sync-hypr </dev/null >/dev/null 2>&1 || true
    if command -v notify-send >/dev/null 2>&1; then
      spawn_detached timeout 2 notify-send -u low -t 2000 -a "Huion Stylus" \
        -h "string:x-dunst-stack-tag:arzon-stylus" \
        -h "boolean:transient:true" \
        "Stylus Mapped" "Active output: ${next_out}"
    fi
    poll_control_async
    ;;

  huion-rotation)
    req="${2:-toggle}"
    if [ "$req" = "toggle" ]; then
      cur_rot="0"
      [ -r "$HUION_ROTATION_FILE" ] && IFS= read -r cur_rot < "$HUION_ROTATION_FILE" || cur_rot="0"
      [ "$cur_rot" = "180" ] && req="0" || req="180"
    fi
    case "$req" in 180) deg="180" ;; *) deg="0" ;; esac
    apply_tablet_rotation "$deg" || true
    printf '%s\n' "$deg" > "$HUION_ROTATION_FILE"
    "$EWW_CFG/scripts/settings-ctl.sh" sync-hypr </dev/null >/dev/null 2>&1 || true
    if [ "$deg" = "180" ]; then
      notify_low "Huion Orientation" "Tablet Rotated 180°" "Left-handed mode active"
    else
      notify_low "Huion Orientation" "Tablet Orientation 0°" "Normal right-handed mode active"
    fi
    poll_control_async
    ;;

  drawing-mode-toggle)
    if [ ! -f "$DRAWING_MODE_FILE" ]; then
      hdmi_state="$(timeout 1.5 hyprctl -j monitors all 2>/dev/null | jq -r 'map(select(.name == "HDMI-A-1"))[0] | if . == null then "missing" elif .disabled == true then "disabled" else "active" end' 2>/dev/null || echo "missing")"
      if [ "$hdmi_state" = "missing" ]; then
        notify_low "Drawing Mode" "Drawing Mode" "HDMI-A-1 cable disconnected"
        poll_control_async
        exit 0
      fi
      prev_dnd="false"
      command -v dunstctl >/dev/null 2>&1 && [ "$(timeout 1.5 dunstctl is-paused 2>/dev/null || echo false)" = "true" ] && prev_dnd="true"
      prev_tablet="$(timeout 1.5 hyprctl -j getoption input:tablet:output 2>/dev/null | jq -r '.str // ""' 2>/dev/null || true)"
      {
        printf 'prev_hdmi=%s\n' "$hdmi_state"
        printf 'prev_dnd=%s\n' "$prev_dnd"
        printf 'prev_tablet=%s\n' "$prev_tablet"
      } > "$DRAWING_MODE_FILE"

      need_bar_reload=false
      if [ "$hdmi_state" = "disabled" ]; then
        timeout 2 hyprctl --batch "\
          keyword monitor DP-2,1920x1080@179.96,0x0,1;\
          keyword monitor HDMI-A-1,1920x1080@60,1920x0,1" </dev/null >/dev/null 2>&1 || true
        printf 'active\n' > "$HUION_STATE_FILE"
        printf 'extend\n' > "$HUION_DISPLAY_MODE_FILE"
        rm -f "$DDC_BUS_CACHE"
        need_bar_reload=true
        sleep 0.25
      fi
      if map_huion_to_hdmi; then
        printf 'true\n' > "$HUION_MAPPED_FILE"
        printf 'HDMI-A-1\n' > "$HUION_TABLET_OUT_FILE"
      fi
      "$EWW_CFG/scripts/settings-ctl.sh" sync-hypr </dev/null >/dev/null 2>&1 || true
      [ "$need_bar_reload" = true ] && reload_waybar_async
      notify_low "Drawing Mode" "Drawing Mode Active" "HDMI-A-1 enabled · Stylus locked · DND on"
      sleep 0.12
      command -v dunstctl >/dev/null 2>&1 && timeout 1.5 dunstctl set-paused true </dev/null >/dev/null 2>&1 || true
    else
      prev_hdmi="active"
      prev_dnd="false"
      prev_tablet=""
      while IFS='=' read -r k v; do
        case "$k" in
          prev_hdmi)   prev_hdmi="$v" ;;
          prev_dnd)    prev_dnd="$v" ;;
          prev_tablet) prev_tablet="$v" ;;
        esac
      done < "$DRAWING_MODE_FILE"
      rm -f "$DRAWING_MODE_FILE"

      if [ "$prev_dnd" != "true" ] && command -v dunstctl >/dev/null 2>&1; then
        timeout 1.5 dunstctl set-paused false </dev/null >/dev/null 2>&1 || true
      fi

      need_bar_reload=false
      if [ "$prev_hdmi" = "disabled" ]; then
        # Close HDMI-A-1 backdrop BEFORE disabling wl_output so GTK3 layer-shell never hangs
        timeout 1.5 eww -c "$EWW_CFG" close arzon-backdrop-HDMI-A-1 </dev/null >/dev/null 2>&1 || true
        sleep 0.06
        timeout 2 hyprctl keyword monitor "HDMI-A-1,disable" </dev/null >/dev/null 2>&1 || true
        printf 'disabled\n' > "$HUION_STATE_FILE"
        printf 'single\n' > "$HUION_DISPLAY_MODE_FILE"
        rm -f "$DDC_BUS_CACHE"
        need_bar_reload=true
      fi

      restore_tab="${prev_tablet:-DP-2}"
      [ "$restore_tab" = "[[EMPTY]]" ] && restore_tab="DP-2"
      [ "$prev_hdmi" = "disabled" ] && restore_tab="DP-2"
      apply_tablet_output "$restore_tab" || true
      printf '%s\n' "$restore_tab" > "$HUION_TABLET_OUT_FILE"
      [ "$restore_tab" = "HDMI-A-1" ] && printf 'true\n' > "$HUION_MAPPED_FILE" || printf 'false\n' > "$HUION_MAPPED_FILE"

      "$EWW_CFG/scripts/settings-ctl.sh" sync-hypr </dev/null >/dev/null 2>&1 || true
      [ "$need_bar_reload" = true ] && reload_waybar_async
      notify_low "Drawing Mode" "Drawing Mode Off" "Previous display, stylus (${restore_tab}) & DND restored"
    fi
    poll_control_async
    poll_notif_async
    ;;

  display-mode|dual-display|autorandr-dual)
    mode="${2:-extend}"
    [ "$1" = "dual-display" ] || [ "$1" = "autorandr-dual" ] && mode="extend"
    case "$mode" in
      mirror)
        timeout 2 hyprctl --batch "\
          keyword monitor DP-2,1920x1080@179.96,0x0,1;\
          keyword monitor HDMI-A-1,1920x1080@60,auto,1,mirror,DP-2" </dev/null >/dev/null 2>&1 || true
        printf 'active\n' > "$HUION_STATE_FILE"
        printf 'mirror\n' > "$HUION_DISPLAY_MODE_FILE"
        rm -f "$DDC_BUS_CACHE"
        sleep 0.2
        apply_tablet_output "DP-2" || true
        printf 'false\n' > "$HUION_MAPPED_FILE"
        printf 'DP-2\n' > "$HUION_TABLET_OUT_FILE"
        "$EWW_CFG/scripts/settings-ctl.sh" sync-hypr </dev/null >/dev/null 2>&1 || true
        reload_waybar_async
        notify_low "Displays" "Mirror Mode" "HDMI-A-1 mirroring DP-2"
        ;;
      huion-only)
        hdmi_exists="$(timeout 1.5 hyprctl -j monitors all 2>/dev/null | jq -r 'any(.[]; .name == "HDMI-A-1")' 2>/dev/null || echo false)"
        if [ "$hdmi_exists" != "true" ]; then
          notify_low "Displays" "Huion Only" "HDMI-A-1 is not connected"
          poll_control_async
          exit 0
        fi
        timeout 2 hyprctl keyword monitor "HDMI-A-1,1920x1080@60,0x0,1" </dev/null >/dev/null 2>&1 || true
        sleep 0.12
        # Close DP-2 backdrop BEFORE disabling wl_output so GTK3 layer-shell never hangs
        timeout 1.5 eww -c "$EWW_CFG" close arzon-backdrop-DP-2 </dev/null >/dev/null 2>&1 || true
        sleep 0.06
        timeout 2 hyprctl keyword monitor "DP-2,disable" </dev/null >/dev/null 2>&1 || true
        printf 'active\n' > "$HUION_STATE_FILE"
        printf 'huion-only\n' > "$HUION_DISPLAY_MODE_FILE"
        rm -f "$DDC_BUS_CACHE"
        sleep 0.2
        if map_huion_to_hdmi; then
          printf 'true\n' > "$HUION_MAPPED_FILE"
          printf 'HDMI-A-1\n' > "$HUION_TABLET_OUT_FILE"
        fi
        "$EWW_CFG/scripts/settings-ctl.sh" sync-hypr </dev/null >/dev/null 2>&1 || true
        reload_waybar_async
        notify_low "Displays" "Huion Only" "HDMI-A-1 active · DP-2 disabled"
        ;;
      *)
        timeout 2 hyprctl --batch "\
          keyword monitor DP-2,1920x1080@179.96,0x0,1;\
          keyword monitor HDMI-A-1,1920x1080@60,1920x0,1" </dev/null >/dev/null 2>&1 || true
        printf 'active\n' > "$HUION_STATE_FILE"
        printf 'extend\n' > "$HUION_DISPLAY_MODE_FILE"
        rm -f "$DDC_BUS_CACHE"
        sleep 0.2
        if map_huion_to_hdmi; then
          printf 'true\n' > "$HUION_MAPPED_FILE"
          printf 'HDMI-A-1\n' > "$HUION_TABLET_OUT_FILE"
        fi
        "$EWW_CFG/scripts/settings-ctl.sh" sync-hypr </dev/null >/dev/null 2>&1 || true
        reload_waybar_async
        notify_low "Displays" "Extended Layout" "DP-2 (left) + HDMI-A-1 (right)"
        ;;
    esac
    poll_control_async
    ;;

  dnd-toggle)
    if command -v dunstctl >/dev/null 2>&1; then
      timeout 1.5 dunstctl set-paused toggle </dev/null >/dev/null 2>&1 || true
    fi
    poll_control_async
    poll_notif_async
    ;;

  send-to-phone)
    "$EWW_CFG/scripts/popup-toggle.sh" close </dev/null >/dev/null 2>&1 || true
    spawn_detached "$X11_SCRIPTS/kdeconnect-share.sh"
    ;;

  open-dropzone)
    "$EWW_CFG/scripts/popup-toggle.sh" close </dev/null >/dev/null 2>&1 || true
    spawn_detached "$SCRIPT_DIR/phone-dropzone-launch.sh"
    ;;

  send-copied-files)
    raw_uris="$(timeout 2 wl-paste -t text/uri-list 2>/dev/null || true)"
    if [ -z "$raw_uris" ]; then
      notify_low "Share to Phone" "No Copied Files" "Copy one or more files in your file manager first."
      exit 0
    fi
    dev_id="$(timeout 2 kdeconnect-cli -a --id-only 2>/dev/null | head -n 1 | tr -d '[:space:]' || true)"
    dev_name="$(timeout 2 kdeconnect-cli -a --name-only 2>/dev/null | head -n 1 || echo "Phone")"
    if [ -z "$dev_id" ]; then
      notify_low "Share to Phone" "No Phone Connected" "Connect your phone in KDE Connect first."
      exit 0
    fi
    mapfile -t decoded_files < <(
      arzon-python-gtk3 -c '
import os, sys, urllib.parse
for line in sys.stdin.read().splitlines():
    s = line.strip()
    if not s or s.startswith("#"):
        continue
    if s.startswith("file://"):
        p = urllib.parse.unquote(urllib.parse.urlparse(s).path)
        if os.path.exists(p):
            print(p)
    elif os.path.exists(s):
        print(s)
' <<< "$raw_uris"
    )
    if [ "${#decoded_files[@]}" -eq 0 ]; then
      notify_low "Share to Phone" "No Valid Files" "Clipboard does not contain existing local files."
      exit 0
    fi
    sent=0
    for fpath in "${decoded_files[@]}"; do
      if timeout 15 kdeconnect-cli -d "$dev_id" --share "$fpath" </dev/null >/dev/null 2>&1; then
        sent=$((sent + 1))
      fi
    done
    if [ "$sent" -gt 0 ]; then
      lbl="$(basename "${decoded_files[0]}")"
      [ "$sent" -gt 1 ] && lbl="${sent} files"
      notify_low "KDE Connect" "Sent to ${dev_name}" "$lbl"
    else
      notify_low "KDE Connect" "Send Failed" "Could not transfer copied files."
    fi
    ;;

  next-sink)
    if command -v flock >/dev/null 2>&1; then
      exec 9>"/tmp/arzon-wl-sink-switch.lock"
      flock -n 9 || exit 0
    fi
    cur_sink="$(timeout 2 pactl get-default-sink 2>/dev/null || true)"
    sinks_json="$(timeout 2 pactl -f json list sinks 2>/dev/null || echo '[]')"
    next_info="$(printf '%s' "$sinks_json" | jq -r --arg cur "$cur_sink" '
      if (length == 0) then ""
      else
        (map(.name) | index($cur) // -1) as $i |
        .[($i + 1) % length] | "\(.name)\t\(.description // .name)"
      end
    ' 2>/dev/null || true)"
    next_sink="${next_info%%$'\t'*}"
    next_desc="${next_info#*$'\t'}"
    if [ -n "$next_sink" ] && [ "$next_sink" != "$cur_sink" ]; then
      timeout 2 pactl set-default-sink "$next_sink" >/dev/null 2>&1 || true
      for sid in $(timeout 2 pactl -f json list sink-inputs 2>/dev/null | jq -r '.[].index' 2>/dev/null || true); do
        timeout 2 pactl move-sink-input "$sid" "$next_sink" >/dev/null 2>&1 || true
      done
      if command -v notify-send >/dev/null 2>&1; then
        spawn_detached timeout 2 notify-send -u low -t 2000 -a "Audio Output" \
          -h "string:x-dunst-stack-tag:arzon-audio-sink" \
          -h "boolean:transient:true" \
          "Audio Output" "${next_desc:-$next_sink}"
      fi
    elif [ -n "$next_desc" ]; then
      notify_low "Audio Output" "Audio Output" "Only one output active: ${next_desc}"
    fi
    exec 9>&- 2>/dev/null || true
    ;;

  replay-toggle)
    spawn_detached "$SCRIPT_DIR/replay-ctl.sh" toggle
    ;;

  replay-save)
    spawn_detached "$SCRIPT_DIR/replay-ctl.sh" save
    ;;

  rec-toggle)
    spawn_detached "$SCRIPT_DIR/replay-ctl.sh" rec-toggle
    ;;

  screenshot)
    spawn_detached "$EWW_CFG/scripts/popup-toggle.sh" arzon-screenshot
    ;;

  themes)
    spawn_detached "$EWW_CFG/scripts/popup-toggle.sh" arzon-themes
    ;;

  wallpaper)
    "$EWW_CFG/scripts/popup-toggle.sh" close </dev/null >/dev/null 2>&1 || true
    spawn_detached "$EWW_CFG/scripts/wallpaper-picker.sh"
    ;;

  net-config)
    "$EWW_CFG/scripts/popup-toggle.sh" close </dev/null >/dev/null 2>&1 || true
    if command -v nm-connection-editor >/dev/null 2>&1; then
      spawn_detached nm-connection-editor
    else
      spawn_detached alacritty -e nmtui
    fi
    ;;

  reload-bar)
    "$EWW_CFG/scripts/popup-toggle.sh" close </dev/null >/dev/null 2>&1 || true
    spawn_detached "$EWW_CFG/scripts/settings-ctl.sh" launch-bar
    ;;

  power)
    "$EWW_CFG/scripts/popup-toggle.sh" close </dev/null >/dev/null 2>&1 || true
    case "${2:-}" in
      lock)
        sleep 0.2
        if command -v hyprlock >/dev/null 2>&1; then
          spawn_detached hyprlock
        else
          notify_low "Session" "Lock Screen" "hyprlock is not installed."
        fi
        ;;
      suspend)  systemctl suspend ;;
      logout)   graceful_ui_shutdown; timeout 2 hyprctl dispatch exit </dev/null >/dev/null 2>&1 || true ;;
      reboot)   graceful_ui_shutdown; systemctl reboot ;;
      shutdown) graceful_ui_shutdown; systemctl poweroff ;;
    esac
    ;;
esac
