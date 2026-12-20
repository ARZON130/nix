#!/usr/bin/env bash
# Non-blocking Wayland/Hyprland system actions for Control Center & Power menu.
# All slow hardware/daemon operations (ddcutil I2C, hyprsunset, nmcli, hyprctl)
# run with strict timeouts, closed FDs, and flock coalescing so Eww never stalls.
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
NIGHTLIGHT_FILE="$STATE_DIR/nightlight"
NIGHTLIGHT_LAST_FILE="$STATE_DIR/nightlight-last"
HUION_STATE_FILE="$STATE_DIR/huion-enabled"
HUION_MAPPED_FILE="$STATE_DIR/huion-mapped"
HUION_TABLET_OUT_FILE="$STATE_DIR/huion-tablet-output"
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
  rm -f /tmp/arzon-wl-cache-control.json
  spawn_detached timeout 2 eww -c "$EWW_CFG" poll control_data
}

poll_notif_async() {
  spawn_detached timeout 2 eww -c "$EWW_CFG" poll notif_data
}

notify_low() {
  local app="$1" title="$2" body="$3"
  command -v notify-send >/dev/null 2>&1 && \
    spawn_detached timeout 2 notify-send -u low -a "$app" "$title" "$body"
}

apply_brightness_hw() {
  local val="$1"
  local applied=false
  if command -v ddcutil >/dev/null 2>&1; then
    if timeout 3 ddcutil setvcp 10 "$val" --display 1 --noverify --sleep-multiplier 0.1 </dev/null >/dev/null 2>&1; then
      applied=true
    fi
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

  if command -v hyprsunset >/dev/null 2>&1; then
    spawn_detached hyprsunset -t "$kelvin"
  elif command -v wlsunset >/dev/null 2>&1; then
    spawn_detached wlsunset -T "$((kelvin + 100))" -t "$kelvin"
  else
    notify_low "Night Light" "Night Light" "hyprsunset is not installed."
  fi
}

map_huion_to_hdmi() {
  timeout 1.5 hyprctl keyword input:tablet:output HDMI-A-1 </dev/null >/dev/null 2>&1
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
    poll_control_async
    [ "${3:-}" != "--no-osd" ] && spawn_detached "$SCRIPT_DIR/osd.sh" brightness "$val"
    # Run I2C ddcutil strictly in a detached singleton worker with last-write coalescing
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
    while true; do
      sleep 0.25
      cur="$(cat "$pending" 2>/dev/null || true)"
      case "$cur" in ''|*[!0-9]*) break ;; esac
      if [ "$cur" != "$last" ]; then
        printf '%s\n' "$cur" > "$BRIGHTNESS_VAL_FILE"
        apply_brightness_hw "$cur"
        last="$cur"
      fi
      sleep 0.12
      cur="$(cat "$pending" 2>/dev/null || true)"
      [ "$cur" = "$last" ] && break
    done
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
    poll_control_async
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
    sleep 0.12
    while true; do
      cur="$(cat "$pending" 2>/dev/null || true)"
      case "$cur" in ''|*[!0-9]*) break ;; esac
      if [ "$cur" != "$last" ]; then
        apply_nightlight_hw "$cur"
        last="$cur"
      fi
      sleep 0.12
      cur="$(cat "$pending" 2>/dev/null || true)"
      [ "$cur" = "$last" ] && break
    done
    exec 9>&- 2>/dev/null || true
    ;;

  huion-toggle)
    hdmi_state="$(timeout 1.5 hyprctl -j monitors all 2>/dev/null | jq -r 'map(select(.name == "HDMI-A-1"))[0] | if . == null then "missing" elif .disabled == true then "disabled" else "active" end' 2>/dev/null || echo "missing")"
    if [ "$hdmi_state" = "active" ]; then
      # Close HDMI-A-1 backdrop BEFORE removing wl_output so GTK3 layer-shell never hangs
      timeout 1.5 eww -c "$EWW_CFG" close arzon-backdrop-HDMI-A-1 </dev/null >/dev/null 2>&1 || true
      sleep 0.05
      timeout 2 hyprctl keyword monitor "HDMI-A-1,disable" </dev/null >/dev/null 2>&1 || true
      printf 'disabled\n' > "$HUION_STATE_FILE"
      rm -f "$DRAWING_MODE_FILE"
      spawn_detached "$EWW_CFG/scripts/settings-ctl.sh" sync-hypr
      notify_low "Huion Mode" "Huion Mode" "HDMI-A-1 disabled"
    elif [ "$hdmi_state" = "disabled" ]; then
      timeout 2 hyprctl keyword monitor "HDMI-A-1,1920x1080@60,auto-right,1" </dev/null >/dev/null 2>&1 || true
      printf 'active\n' > "$HUION_STATE_FILE"
      sleep 0.2
      if map_huion_to_hdmi; then
        printf 'true\n' > "$HUION_MAPPED_FILE"
        printf 'HDMI-A-1\n' > "$HUION_TABLET_OUT_FILE"
      fi
      spawn_detached "$EWW_CFG/scripts/settings-ctl.sh" sync-hypr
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
        spawn_detached "$EWW_CFG/scripts/settings-ctl.sh" sync-hypr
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
      next_out="DP-2"
    else
      if timeout 1.5 hyprctl -j monitors 2>/dev/null | jq -e 'any(.[]; .name == "HDMI-A-1" and (.disabled | not))' >/dev/null 2>&1; then
        next_out="HDMI-A-1"
      else
        next_out="DP-2"
        notify_low "Huion Stylus" "HDMI-A-1 Inactive" "Keeping stylus mapped to DP-2"
      fi
    fi
    timeout 1.5 hyprctl keyword input:tablet:output "$next_out" </dev/null >/dev/null 2>&1 || true
    printf '%s\n' "$next_out" > "$HUION_TABLET_OUT_FILE"
    if [ "$next_out" = "HDMI-A-1" ]; then
      printf 'true\n' > "$HUION_MAPPED_FILE"
    else
      printf 'false\n' > "$HUION_MAPPED_FILE"
    fi
    spawn_detached "$EWW_CFG/scripts/settings-ctl.sh" sync-hypr
    if command -v notify-send >/dev/null 2>&1; then
      spawn_detached timeout 2 notify-send -u low -t 2000 -a "Huion Stylus" \
        -h "string:x-dunst-stack-tag:arzon-stylus" \
        -h "boolean:transient:true" \
        "Stylus Mapped" "Active output: ${next_out}"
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

      if [ "$hdmi_state" = "disabled" ]; then
        timeout 2 hyprctl keyword monitor "HDMI-A-1,1920x1080@60,auto-right,1" </dev/null >/dev/null 2>&1 || true
        printf 'active\n' > "$HUION_STATE_FILE"
        sleep 0.2
      fi
      if map_huion_to_hdmi; then
        printf 'true\n' > "$HUION_MAPPED_FILE"
        printf 'HDMI-A-1\n' > "$HUION_TABLET_OUT_FILE"
      fi
      spawn_detached "$EWW_CFG/scripts/settings-ctl.sh" sync-hypr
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

      if [ "$prev_hdmi" = "disabled" ]; then
        # Close HDMI-A-1 backdrop BEFORE disabling wl_output so GTK3 layer-shell never hangs
        timeout 1.5 eww -c "$EWW_CFG" close arzon-backdrop-HDMI-A-1 </dev/null >/dev/null 2>&1 || true
        sleep 0.05
        timeout 2 hyprctl keyword monitor "HDMI-A-1,disable" </dev/null >/dev/null 2>&1 || true
        printf 'disabled\n' > "$HUION_STATE_FILE"
      fi

      restore_tab="${prev_tablet:-DP-2}"
      [ "$prev_hdmi" = "disabled" ] && restore_tab="DP-2"
      timeout 1.5 hyprctl keyword input:tablet:output "$restore_tab" </dev/null >/dev/null 2>&1 || true
      printf '%s\n' "$restore_tab" > "$HUION_TABLET_OUT_FILE"
      [ "$restore_tab" = "HDMI-A-1" ] && printf 'true\n' > "$HUION_MAPPED_FILE" || printf 'false\n' > "$HUION_MAPPED_FILE"

      spawn_detached "$EWW_CFG/scripts/settings-ctl.sh" sync-hypr
      notify_low "Drawing Mode" "Drawing Mode Off" "Previous display, stylus (${restore_tab}) & DND restored"
    fi
    poll_control_async
    poll_notif_async
    ;;

  dual-display|autorandr-dual)
    timeout 2 hyprctl --batch "\
      keyword monitor DP-2,1920x1080@179.96,0x0,1;\
      keyword monitor HDMI-A-1,1920x1080@60,auto-right,1" </dev/null >/dev/null 2>&1 || true
    printf 'active\n' > "$HUION_STATE_FILE"
    sleep 0.15
    if map_huion_to_hdmi; then
      printf 'true\n' > "$HUION_MAPPED_FILE"
      printf 'HDMI-A-1\n' > "$HUION_TABLET_OUT_FILE"
    fi
    spawn_detached "$EWW_CFG/scripts/settings-ctl.sh" sync-hypr
    notify_low "Displays" "Displays" "Dual display layout applied (DP-2 + HDMI-A-1)"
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
