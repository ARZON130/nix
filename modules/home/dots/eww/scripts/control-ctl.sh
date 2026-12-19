#!/usr/bin/env bash
# System actions triggered by the Control Center and Session & Power menu.
set -u
export LC_NUMERIC=C
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

EWW_CFG="$HOME/.config/eww"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
GAMEMODE_FILE="/tmp/arzon-gamemode-active"
KEEPAWAKE_FILE="/tmp/arzon-keep-awake"
BRIGHTNESS_VAL_FILE="/tmp/arzon-brightness.val"
NIGHTLIGHT_FILE="$STATE_DIR/nightlight"
NIGHTLIGHT_LAST_FILE="$STATE_DIR/nightlight-last"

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

restore_wallpaper() {
  if [ -f "$HOME/.config/nitrogen/bg-saved.cfg" ]; then
    spawn_detached nitrogen --restore
  elif [ -x "$HOME/.fehbg" ]; then
    spawn_detached "$HOME/.fehbg"
  fi
}

apply_brightness() {
  local val="$1"
  local applied=false
  if command -v ddcutil >/dev/null 2>&1; then
    if timeout 3 ddcutil setvcp 10 "$val" --display 1 >/dev/null 2>&1; then
      applied=true
    fi
  fi
  if [ "$applied" != true ]; then
    local br
    br="$(awk -v v="$val" 'BEGIN {
      b = 0.25 + ((v - 10) / 90.0) * 0.75
      if (b < 0.25) b = 0.25
      if (b > 1.00) b = 1.00
      printf "%.2f", b
    }')"
    timeout 3 xrandr --output DP-2 --brightness "$br" >/dev/null 2>&1 || true
  fi
}

apply_gamma() {
  local lvl="$1"
  local g b
  g="$(awk -v l="$lvl" 'BEGIN { printf "%.3f", 1.0 - (l * 0.0022) }')"
  b="$(awk -v l="$lvl" 'BEGIN { printf "%.3f", 1.0 - (l * 0.0044) }')"
  timeout 2 xrandr --output DP-2 --gamma "1.000:${g}:${b}" 2>/dev/null || true
  if timeout 2 bspc query -M --names 2>/dev/null | grep -qx "HDMI-1"; then
    timeout 2 xrandr --output HDMI-1 --gamma "1.000:${g}:${b}" 2>/dev/null || true
  fi
}

# Lock Huion Kamvas 13 stylus/tablet pointers exclusively to HDMI-1
map_huion_to_hdmi1() {
  local mapped=0 id

  if command -v xsetwacom >/dev/null 2>&1; then
    while IFS= read -r id; do
      [ -z "$id" ] && continue
      if timeout 2 xsetwacom set "$id" MapToOutput HDMI-1 >/dev/null 2>&1; then
        mapped=$((mapped + 1))
      fi
    done < <(timeout 2 xsetwacom --list devices 2>/dev/null | grep -iE 'huion|kamvas|gs1331|stylus|eraser|pen|pad' | sed -n 's/.*id:[[:space:]]*\([0-9]\+\).*/\1/p')
  fi

  if command -v xinput >/dev/null 2>&1; then
    while IFS= read -r id; do
      [ -z "$id" ] && continue
      if timeout 2 xinput map-to-output "$id" HDMI-1 >/dev/null 2>&1; then
        mapped=$((mapped + 1))
      fi
    done < <(timeout 2 xinput list 2>/dev/null | grep -iE 'huion|kamvas|gs1331' | grep 'slave  pointer' | sed -n 's/.*id=\([0-9]\+\).*/\1/p')
  fi

  return $(( mapped > 0 ? 0 : 1 ))
}

graceful_ui_shutdown() {
  # Shield this script from HUP/PIPE when terminating its parent Eww daemon
  trap '' HUP PIPE
  pkill -TERM -f "[x]input test-xi2" 2>/dev/null || true
  pkill -TERM -f "[a]udio-listen\.sh" 2>/dev/null || true
  pkill -TERM -f "[p]actl subscribe" 2>/dev/null || true
  timeout 2 eww -c "$EWW_CFG" kill >/dev/null 2>&1 || true
  pkill -TERM -x ".eww-wrapped" 2>/dev/null || true
  pkill -TERM -f "[e]ww -c" 2>/dev/null || true
}

# === Command Dispatch ===
case "${1:-}" in
  gamemode-toggle)
    # Idempotent Game Mode: ON = stop Picom + DND on + disable blanking; OFF = restore all cleanly
    if [ ! -f "$GAMEMODE_FILE" ] && pgrep -x picom >/dev/null 2>&1; then
      touch "$GAMEMODE_FILE"
      "$EWW_CFG/scripts/settings-ctl.sh" stop-picom >/dev/null 2>&1 || true
      command -v dunstctl >/dev/null 2>&1 && timeout 2 dunstctl set-paused true >/dev/null 2>&1 || true
      command -v xset >/dev/null 2>&1 && xset s off -dpms 2>/dev/null || true
    else
      rm -f "$GAMEMODE_FILE"
      "$EWW_CFG/scripts/settings-ctl.sh" ensure-picom >/dev/null 2>&1 || true
      command -v dunstctl >/dev/null 2>&1 && timeout 2 dunstctl set-paused false >/dev/null 2>&1 || true
      if [ ! -f "$KEEPAWAKE_FILE" ]; then
        command -v xset >/dev/null 2>&1 && xset s on +dpms 2>/dev/null || true
      fi
      notify-send -u low -a "Game Mode" "Game Mode" "Off (Normal — Picom & notifications restored)" 2>/dev/null || true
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
      if [ ! -f "$GAMEMODE_FILE" ]; then
        command -v xset >/dev/null 2>&1 && timeout 2 xset s on +dpms 2>/dev/null || true
      fi
      notify-send -u low -a "Caffeine" "Caffeine" "Disabled (DPMS restored)" 2>/dev/null || true
    else
      touch "$KEEPAWAKE_FILE"
      command -v xset >/dev/null 2>&1 && timeout 2 xset s off -dpms 2>/dev/null || true
      notify-send -u low -a "Caffeine" "Caffeine" "Enabled (screen will stay awake)" 2>/dev/null || true
    fi
    poll_control
    ;;

  brightness-set)
    val="$(printf '%.0f' "${2:-100}" 2>/dev/null || echo 100)"
    case "$val" in ''|*[!0-9]*) val=100 ;; esac
    [ "$val" -gt 100 ] && val=100
    [ "$val" -lt 10 ] && val=10
    pending="/tmp/arzon-brightness.pending"
    lock="/tmp/arzon-brightness.lock"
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
    if ! command -v xcolor >/dev/null 2>&1; then
      notify-send -u normal -a "Color Picker" "Color Picker" "xcolor not installed yet (run nixos-rebuild switch)" 2>/dev/null || true
      exit 0
    fi
    sleep 0.2
    hex="$(timeout 30 xcolor 2>/dev/null | tr -d '[:space:]' || true)"
    if [ -n "$hex" ]; then
      if command -v xclip >/dev/null 2>&1; then
        printf '%s' "$hex" | xclip -selection clipboard 2>/dev/null || true
        printf '%s' "$hex" | xclip -selection primary 2>/dev/null || true
      fi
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
      apply_gamma 0
    else
      target=45
      if [ -r "$NIGHTLIGHT_LAST_FILE" ]; then
        IFS= read -r target < "$NIGHTLIGHT_LAST_FILE"
        case "$target" in ''|*[!0-9]*) target=45 ;; esac
        [ "$target" -lt 10 ] && target=45
      fi
      printf '%s\n' "$target" > "$NIGHTLIGHT_FILE"
      apply_gamma "$target"
    fi
    poll_control
    ;;

  nightlight-set)
    val="$(printf '%.0f' "${2:-0}" 2>/dev/null || echo 0)"
    case "$val" in ''|*[!0-9]*) val=0 ;; esac
    [ "$val" -gt 100 ] && val=100
    [ "$val" -lt 0 ] && val=0
    pending="/tmp/arzon-nightlight.pending"
    lock="/tmp/arzon-nightlight.lock"
    printf '%s\n' "$val" > "$pending"
    if command -v flock >/dev/null 2>&1; then
      exec 9>"$lock"
      flock -n 9 || exit 0
    fi
    last=""
    # Coalesce rapid slider drags before calling xrandr
    sleep 0.07
    while true; do
      cur="$(cat "$pending" 2>/dev/null || true)"
      case "$cur" in ''|*[!0-9]*) break ;; esac
      if [ "$cur" != "$last" ]; then
        printf '%s\n' "$cur" > "$NIGHTLIGHT_FILE"
        [ "$cur" -gt 0 ] && printf '%s\n' "$cur" > "$NIGHTLIGHT_LAST_FILE"
        apply_gamma "$cur"
        last="$cur"
      fi
      sleep 0.08
      cur="$(cat "$pending" 2>/dev/null || true)"
      [ "$cur" = "$last" ] && break
    done
    exec 9>&- 2>/dev/null || true
    poll_control
    ;;

  huion-toggle)
    if timeout 2 xrandr --query 2>/dev/null | grep -Eq '^HDMI-1 connected.*[0-9]+x[0-9]+\+[0-9]+\+[0-9]+'; then
      timeout 3 xrandr --output HDMI-1 --off 2>/dev/null || true
      sleep 0.3
      "$EWW_CFG/scripts/settings-ctl.sh" launch-bar >/dev/null 2>&1 || true
      notify-send -u low "Huion Mode" "HDMI-1 disabled" 2>/dev/null || true
    elif timeout 2 xrandr --query 2>/dev/null | grep -q "^HDMI-1 connected"; then
      timeout 3 xrandr --output DP-2 --primary --mode 1920x1080 --rate 179.96 --pos 0x0 --output HDMI-1 --auto --right-of DP-2 2>/dev/null || true
      sleep 0.3
      timeout 2 bspc monitor HDMI-1 -d 2 2>/dev/null || true
      restore_wallpaper
      if map_huion_to_hdmi1; then
        notify-send -u low "Huion Mode" "HDMI-1 active · Kamvas 13 mapped to HDMI-1" 2>/dev/null || true
      else
        notify-send -u low "Huion Mode" "HDMI-1 active (Kamvas 13 tablet not detected)" 2>/dev/null || true
      fi
      "$EWW_CFG/scripts/settings-ctl.sh" launch-bar >/dev/null 2>&1 || true
    else
      notify-send -u low "Huion Mode" "HDMI-1 cable disconnected" 2>/dev/null || true
    fi
    sleep 0.25
    poll_control
    ;;

  huion-map)
    if ! timeout 2 xrandr --listmonitors 2>/dev/null | grep -q "HDMI-1"; then
      notify-send -u low "Huion Mode" "Enable HDMI-1 display first" 2>/dev/null || true
    elif map_huion_to_hdmi1; then
      notify-send -u low "Huion Mode" "Kamvas 13 stylus mapped exclusively to HDMI-1" 2>/dev/null || true
    else
      notify-send -u low "Huion Mode" "No Huion/Wacom device detected" 2>/dev/null || true
    fi
    sleep 0.2
    poll_control
    ;;

  autorandr-dual)
    if timeout 3 autorandr --load dual >/dev/null 2>&1 || timeout 3 autorandr --change >/dev/null 2>&1; then
      restore_wallpaper
      sleep 0.3
      timeout 2 xrandr --listmonitors 2>/dev/null | grep -q "HDMI-1" && map_huion_to_hdmi1 || true
      "$EWW_CFG/scripts/settings-ctl.sh" launch-bar >/dev/null 2>&1 || true
      notify-send -u low "Displays" "Autorandr profile applied" 2>/dev/null || true
    fi
    sleep 0.25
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
    spawn_detached "$EWW_CFG/scripts/kdeconnect-share.sh"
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
    spawn_detached "$HOME/.config/bspwm/autostart"
    ;;

  power)
    "$EWW_CFG/scripts/popup-toggle.sh" close
    case "${2:-}" in
      # Always lock via i3lock (PAM enabled in configuration.nix)
      lock)     sleep 0.25; spawn_detached i3lock -c 12141a ;;
      suspend)  systemctl suspend ;;
      logout)   bspc quit ;;
      reboot)   graceful_ui_shutdown; systemctl reboot ;;
      shutdown) graceful_ui_shutdown; systemctl poweroff ;;
    esac
    ;;
esac
