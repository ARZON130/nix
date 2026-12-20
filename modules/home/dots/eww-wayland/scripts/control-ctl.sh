#!/usr/bin/env bash
# Wayland/Hyprland system actions for the Control Center and Session & Power menu.
set -u
export LC_NUMERIC=C
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EWW_CFG="${ARZON_EWW_WL_CFG:-$HOME/.config/eww-wayland}"
[ -d "$EWW_CFG" ] || EWW_CFG="$(cd "$SCRIPT_DIR/.." && pwd)"
X11_SCRIPTS="$HOME/.config/eww/scripts"

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
GAMEMODE_FILE="/tmp/arzon-gamemode-active"
KEEPAWAKE_FILE="/tmp/arzon-keep-awake"
BRIGHTNESS_VAL_FILE="/tmp/arzon-brightness.val"
NIGHTLIGHT_FILE="$STATE_DIR/nightlight"
NIGHTLIGHT_LAST_FILE="$STATE_DIR/nightlight-last"
HUION_STATE_FILE="$STATE_DIR/huion-enabled"
HUION_MAPPED_FILE="$STATE_DIR/huion-mapped"

mkdir -p "$STATE_DIR"

# === Helpers ===
spawn_detached() {
  if command -v setsid >/dev/null 2>&1; then
    setsid -f "$@" </dev/null >/dev/null 2>&1 8>&- 9>&-
  else
    nohup "$@" </dev/null >/dev/null 2>&1 8>&- 9>&- &
  fi
}

poll_control() {
  timeout 2 eww -c "$EWW_CFG" poll control_data >/dev/null 2>&1 || true
}

apply_brightness() {
  local val="$1"
  local applied=false
  if command -v ddcutil >/dev/null 2>&1; then
    if timeout 3 ddcutil setvcp 10 "$val" --display 1 >/dev/null 2>&1; then
      applied=true
    fi
  fi
  if [ "$applied" != true ] && command -v brightnessctl >/dev/null 2>&1; then
    timeout 2 brightnessctl set "${val}%" >/dev/null 2>&1 || true
  fi
}

apply_nightlight() {
  local lvl="$1"
  # Stop any previous nightlight daemon cleanly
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
    notify-send -u low -a "Night Light" "Night Light" "Run nixos-rebuild switch to install hyprsunset." 2>/dev/null || true
  fi
}

map_huion_to_hdmi() {
  timeout 2 hyprctl keyword input:tablet:output HDMI-A-1 >/dev/null 2>&1
}

graceful_ui_shutdown() {
  trap '' HUP PIPE
  pkill -TERM -f "[a]udio-listen\.sh" 2>/dev/null || true
  pkill -TERM -f "[m]edia-listen\.sh" 2>/dev/null || true
  pkill -TERM -f "[p]actl subscribe" 2>/dev/null || true
  timeout 2 eww -c "$EWW_CFG" kill >/dev/null 2>&1 || true
  pkill -TERM -x ".eww-wrapped" 2>/dev/null || true
}

# === Command Dispatch ===
case "${1:-}" in
  gamemode-toggle)
    if [ ! -f "$GAMEMODE_FILE" ]; then
      touch "$GAMEMODE_FILE"
      timeout 2 hyprctl --batch "\
        keyword animations:enabled 0;\
        keyword decoration:shadow:enabled 0;\
        keyword decoration:blur:enabled 0;\
        keyword general:gaps_in 0;\
        keyword general:gaps_out 0;\
        keyword decoration:rounding 0" >/dev/null 2>&1 || true
      command -v dunstctl >/dev/null 2>&1 && timeout 2 dunstctl set-paused true >/dev/null 2>&1 || true
    else
      rm -f "$GAMEMODE_FILE"
      timeout 2 hyprctl reload >/dev/null 2>&1 || true
      command -v dunstctl >/dev/null 2>&1 && timeout 2 dunstctl set-paused false >/dev/null 2>&1 || true
      notify-send -u low -a "Game Mode" "Game Mode" "Off (Hyprland FX & notifications restored)" 2>/dev/null || true
    fi
    sleep 0.15
    poll_control
    timeout 2 eww -c "$EWW_CFG" poll notif_data >/dev/null 2>&1 || true
    ;;

  wifi-toggle)
    if command -v nmcli >/dev/null 2>&1; then
      if [ "$(timeout 2 nmcli radio wifi 2>/dev/null | head -n 1 || true)" = "enabled" ]; then
        timeout 3 nmcli radio wifi off >/dev/null 2>&1 || true
      else
        timeout 3 nmcli radio wifi on >/dev/null 2>&1 || true
      fi
    fi
    sleep 0.2
    poll_control
    ;;

  keep-awake-toggle)
    if [ -f "$KEEPAWAKE_FILE" ]; then
      rm -f "$KEEPAWAKE_FILE"
      if command -v hypridle >/dev/null 2>&1 && ! pgrep -x hypridle >/dev/null 2>&1; then
        [ -f "$HOME/.config/hypr/hypridle.conf" ] && spawn_detached hypridle
      fi
      notify-send -u low -a "Caffeine" "Caffeine" "Disabled (idle behavior restored)" 2>/dev/null || true
    else
      touch "$KEEPAWAKE_FILE"
      pkill -x hypridle 2>/dev/null || true
      notify-send -u low -a "Caffeine" "Caffeine" "Enabled (screen will stay awake)" 2>/dev/null || true
    fi
    poll_control
    ;;

  brightness-set)
    val="$(printf '%.0f' "${2:-100}" 2>/dev/null || echo 100)"
    case "$val" in ''|*[!0-9]*) val=100 ;; esac
    [ "$val" -gt 100 ] && val=100
    [ "$val" -lt 10 ] && val=10
    pending="/tmp/arzon-wl-brightness.pending"
    lock="/tmp/arzon-wl-brightness.lock"
    printf '%s\n' "$val" > "$pending"
    printf '%s\n' "$val" > "$BRIGHTNESS_VAL_FILE"
    if command -v flock >/dev/null 2>&1; then
      exec 9>"$lock"
      flock -n 9 || exit 0
    fi
    last=""
    while true; do
      sleep 0.30
      cur="$(cat "$pending" 2>/dev/null || true)"
      case "$cur" in ''|*[!0-9]*) break ;; esac
      if [ "$cur" != "$last" ]; then
        printf '%s\n' "$cur" > "$BRIGHTNESS_VAL_FILE"
        apply_brightness "$cur"
        last="$cur"
      fi
      sleep 0.08
      cur="$(cat "$pending" 2>/dev/null || true)"
      [ "$cur" = "$last" ] && break
    done
    exec 9>&- 2>/dev/null || true
    poll_control
    ;;

  color-picker)
    "$EWW_CFG/scripts/popup-toggle.sh" close >/dev/null 2>&1 || true
    if ! command -v hyprpicker >/dev/null 2>&1; then
      notify-send -u normal -a "Color Picker" "Color Picker" "hyprpicker not installed yet (run nixos-rebuild switch)" 2>/dev/null || true
      exit 0
    fi
    sleep 0.2
    hex="$(timeout 30 hyprpicker -a 2>/dev/null | tr -d '[:space:]' || true)"
    if [ -n "$hex" ]; then
      command -v wl-copy >/dev/null 2>&1 && printf '%s' "$hex" | wl-copy 2>/dev/null || true
      notify-send -u low -a "Color Picker" "Color Copied" "${hex} copied to clipboard" 2>/dev/null || true
    fi
    ;;

  nightlight-toggle)
    cur=0
    [ -r "$NIGHTLIGHT_FILE" ] && IFS= read -r cur < "$NIGHTLIGHT_FILE"
    case "$cur" in ''|*[!0-9]*) cur=0 ;; esac
    if [ "$cur" -gt 0 ]; then
      printf '%s\n' "$cur" > "$NIGHTLIGHT_LAST_FILE"
      printf '0\n' > "$NIGHTLIGHT_FILE"
      apply_nightlight 0
    else
      target=45
      if [ -r "$NIGHTLIGHT_LAST_FILE" ]; then
        IFS= read -r target < "$NIGHTLIGHT_LAST_FILE"
        case "$target" in ''|*[!0-9]*) target=45 ;; esac
        [ "$target" -lt 10 ] && target=45
      fi
      printf '%s\n' "$target" > "$NIGHTLIGHT_FILE"
      apply_nightlight "$target"
    fi
    poll_control
    ;;

  nightlight-set)
    val="$(printf '%.0f' "${2:-0}" 2>/dev/null || echo 0)"
    case "$val" in ''|*[!0-9]*) val=0 ;; esac
    [ "$val" -gt 100 ] && val=100
    [ "$val" -lt 0 ] && val=0
    pending="/tmp/arzon-wl-nightlight.pending"
    lock="/tmp/arzon-wl-nightlight.lock"
    printf '%s\n' "$val" > "$pending"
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
        printf '%s\n' "$cur" > "$NIGHTLIGHT_FILE"
        [ "$cur" -gt 0 ] && printf '%s\n' "$cur" > "$NIGHTLIGHT_LAST_FILE"
        apply_nightlight "$cur"
        last="$cur"
      fi
      sleep 0.10
      cur="$(cat "$pending" 2>/dev/null || true)"
      [ "$cur" = "$last" ] && break
    done
    exec 9>&- 2>/dev/null || true
    poll_control
    ;;

  huion-toggle)
    hdmi_state="$(timeout 2 hyprctl -j monitors all 2>/dev/null | jq -r 'map(select(.name == "HDMI-A-1"))[0] | if . == null then "missing" elif .disabled == true then "disabled" else "active" end' 2>/dev/null || echo "missing")"
    if [ "$hdmi_state" = "active" ]; then
      timeout 2 hyprctl keyword monitor "HDMI-A-1,disable" >/dev/null 2>&1 || true
      printf 'disabled\n' > "$HUION_STATE_FILE"
      "$EWW_CFG/scripts/settings-ctl.sh" sync-hypr >/dev/null 2>&1 || true
      notify-send -u low "Huion Mode" "HDMI-A-1 disabled" 2>/dev/null || true
    elif [ "$hdmi_state" = "disabled" ]; then
      timeout 2 hyprctl keyword monitor "HDMI-A-1,preferred,auto-right,1" >/dev/null 2>&1 || true
      printf 'active\n' > "$HUION_STATE_FILE"
      sleep 0.25
      if map_huion_to_hdmi; then
        printf 'true\n' > "$HUION_MAPPED_FILE"
      fi
      "$EWW_CFG/scripts/settings-ctl.sh" sync-hypr >/dev/null 2>&1 || true
      notify-send -u low "Huion Mode" "HDMI-A-1 active · Kamvas 13 mapped to HDMI-A-1" 2>/dev/null || true
    else
      notify-send -u low "Huion Mode" "HDMI-A-1 cable disconnected" 2>/dev/null || true
    fi
    sleep 0.2
    poll_control
    ;;

  huion-map)
    if timeout 2 hyprctl -j monitors 2>/dev/null | jq -e 'any(.[]; .name == "HDMI-A-1" and (.disabled | not))' >/dev/null 2>&1; then
      if map_huion_to_hdmi; then
        printf 'true\n' > "$HUION_MAPPED_FILE"
        "$EWW_CFG/scripts/settings-ctl.sh" sync-hypr >/dev/null 2>&1 || true
        notify-send -u low "Huion Mode" "Tablet input mapped exclusively to HDMI-A-1" 2>/dev/null || true
      else
        notify-send -u low "Huion Mode" "Failed to map tablet to HDMI-A-1" 2>/dev/null || true
      fi
    else
      notify-send -u low "Huion Mode" "Enable HDMI-A-1 display first" 2>/dev/null || true
    fi
    sleep 0.15
    poll_control
    ;;

  autorandr-dual)
    timeout 2 hyprctl keyword monitor "DP-2,highrr,0x0,1" >/dev/null 2>&1 || true
    timeout 2 hyprctl keyword monitor "HDMI-A-1,preferred,auto-right,1" >/dev/null 2>&1 || true
    printf 'active\n' > "$HUION_STATE_FILE"
    sleep 0.2
    if map_huion_to_hdmi; then
      printf 'true\n' > "$HUION_MAPPED_FILE"
    fi
    "$EWW_CFG/scripts/settings-ctl.sh" sync-hypr >/dev/null 2>&1 || true
    notify-send -u low "Displays" "Dual display layout applied (DP-2 + HDMI-A-1)" 2>/dev/null || true
    poll_control
    ;;

  dnd-toggle)
    if command -v dunstctl >/dev/null 2>&1; then
      timeout 2 dunstctl set-paused toggle >/dev/null 2>&1 || true
    fi
    poll_control
    timeout 2 eww -c "$EWW_CFG" poll notif_data >/dev/null 2>&1 || true
    ;;

  send-to-phone)
    "$EWW_CFG/scripts/popup-toggle.sh" close
    spawn_detached "$X11_SCRIPTS/kdeconnect-share.sh"
    ;;

  screenshot)
    spawn_detached "$EWW_CFG/scripts/popup-toggle.sh" arzon-screenshot
    ;;

  themes)
    spawn_detached "$EWW_CFG/scripts/popup-toggle.sh" arzon-themes
    ;;

  wallpaper)
    "$EWW_CFG/scripts/popup-toggle.sh" close
    spawn_detached "$EWW_CFG/scripts/wallpaper-picker.sh"
    ;;

  net-config)
    "$EWW_CFG/scripts/popup-toggle.sh" close
    if command -v nm-connection-editor >/dev/null 2>&1; then
      spawn_detached nm-connection-editor
    else
      spawn_detached alacritty -e nmtui
    fi
    ;;

  reload-bar)
    "$EWW_CFG/scripts/popup-toggle.sh" close
    "$EWW_CFG/scripts/settings-ctl.sh" launch-bar >/dev/null 2>&1 || true
    ;;

  power)
    "$EWW_CFG/scripts/popup-toggle.sh" close
    case "${2:-}" in
      lock)
        sleep 0.2
        if command -v hyprlock >/dev/null 2>&1; then
          spawn_detached hyprlock
        else
          notify-send -u normal -a "Session" "Lock Screen" "hyprlock not installed yet (run nixos-rebuild switch)" 2>/dev/null || true
        fi
        ;;
      suspend)  systemctl suspend ;;
      logout)   graceful_ui_shutdown; timeout 2 hyprctl dispatch exit >/dev/null 2>&1 || true ;;
      reboot)   graceful_ui_shutdown; systemctl reboot ;;
      shutdown) graceful_ui_shutdown; systemctl poweroff ;;
    esac
    ;;
esac
