#!/usr/bin/env bash
# Non-blocking Wayland/Hyprland hardware & session controller for Arzon Quickshell.
# - Applies DDC/CI brightness to all compatible monitors (DP-2 + HDMI-A-1) in parallel
#   using cached I2C bus numbers (--bus N --noverify --sleep-multiplier 0.1).
# - Coalesces rapid brightness & night light slider drags via singleton flock workers.
set -u
export LC_NUMERIC=C
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
BRIGHTNESS_VAL_FILE="/tmp/arzon-brightness.val"
DDC_BUS_CACHE="/tmp/arzon-wl-ddc-buses.cache"
NIGHTLIGHT_FILE="$STATE_DIR/nightlight"
NIGHTLIGHT_LAST_FILE="$STATE_DIR/nightlight-last"

mkdir -p "$STATE_DIR"

write_atomic() {
  local target="$1" val="$2" tmp
  tmp="${target}.tmp.$$"
  if printf '%s\n' "$val" > "$tmp" 2>/dev/null; then
    mv -f "$tmp" "$target" 2>/dev/null || rm -f "$tmp"
  else
    rm -f "$tmp"
  fi
}

spawn_detached() {
  if command -v setsid >/dev/null 2>&1; then
    setsid -f "$@" </dev/null >/dev/null 2>&1 7>&- 8>&- 9>&-
  else
    nohup "$@" </dev/null >/dev/null 2>&1 7>&- 8>&- 9>&- &
  fi
}

notify_low() {
  local app="$1" title="$2" body="$3"
  command -v notify-send >/dev/null 2>&1 && \
    spawn_detached timeout 2 notify-send -u low -a "$app" "$title" "$body"
}

active_monitors_sig() {
  if command -v hyprctl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
    local s
    s="$(timeout 1 hyprctl -j monitors 2>/dev/null | jq -r '[.[] | select(.disabled != true) | .name] | sort | join(",")' 2>/dev/null || true)"
    [ -n "$s" ] && { printf '%s\n' "$s"; return 0; }
  fi
  printf 'default\n'
}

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

  if command -v hyprsunset >/dev/null 2>&1; then
    spawn_detached hyprsunset -t "$kelvin"
  elif command -v wlsunset >/dev/null 2>&1; then
    spawn_detached wlsunset -T "$((kelvin + 100))" -t "$kelvin"
  else
    notify_low "Night Light" "Night Light" "hyprsunset is not installed."
  fi
}

graceful_ui_shutdown() {
  trap '' HUP PIPE
  pkill -TERM -x quickshell 2>/dev/null || pkill -TERM -x ".quickshell-wra" 2>/dev/null || true
}

case "${1:-}" in
  ddc-refresh)
    rm -f "$DDC_BUS_CACHE"
    get_ddc_buses || true
    ;;

  wifi-toggle)
    if command -v nmcli >/dev/null 2>&1; then
      if [ "$(timeout 1.5 nmcli radio wifi 2>/dev/null | head -n 1 || true)" = "enabled" ]; then
        timeout 2 nmcli radio wifi off </dev/null >/dev/null 2>&1 || true
      else
        timeout 2 nmcli radio wifi on </dev/null >/dev/null 2>&1 || true
      fi
    fi
    ;;

  brightness-set)
    val="$(printf '%.0f' "${2:-100}" 2>/dev/null || echo 100)"
    case "$val" in ''|*[!0-9]*) val=100 ;; esac
    [ "$val" -gt 100 ] && val=100
    [ "$val" -lt 10 ] && val=10
    pending="/tmp/arzon-wl-brightness.pending"
    write_atomic "$pending" "$val"
    write_atomic "$BRIGHTNESS_VAL_FILE" "$val"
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
    sleep 0.14
    while true; do
      cur="$(cat "$pending" 2>/dev/null || true)"
      case "$cur" in ''|*[!0-9]*) break ;; esac
      if [ "$cur" != "$last" ]; then
        write_atomic "$BRIGHTNESS_VAL_FILE" "$cur"
        apply_brightness_hw "$cur"
        last="$cur"
      fi
      sleep 0.16
      cur="$(cat "$pending" 2>/dev/null || true)"
      [ "$cur" = "$last" ] && break
    done
    exec 9>&- 2>/dev/null || true
    ;;

  color-picker)
    if ! command -v hyprpicker >/dev/null 2>&1; then
      notify_low "Color Picker" "Color Picker" "hyprpicker not installed."
      exit 0
    fi
    sleep 0.2
    hex="$(timeout 30 hyprpicker -a </dev/null 2>/dev/null | tr -d '[:space:]' || true)"
    if [ -n "$hex" ]; then
      command -v wl-copy >/dev/null 2>&1 && printf '%s' "$hex" | wl-copy >/dev/null 2>&1 || true
      notify_low "Color Picker" "Color Copied" "${hex} copied to clipboard"
    fi
    ;;

  nightlight-toggle)
    cur=0
    [ -r "$NIGHTLIGHT_FILE" ] && IFS= read -r cur < "$NIGHTLIGHT_FILE"
    case "$cur" in ''|*[!0-9]*) cur=0 ;; esac
    if [ "$cur" -gt 0 ]; then
      write_atomic "$NIGHTLIGHT_LAST_FILE" "$cur"
      write_atomic "$NIGHTLIGHT_FILE" "0"
      target=0
    else
      target=45
      if [ -r "$NIGHTLIGHT_LAST_FILE" ]; then
        IFS= read -r target < "$NIGHTLIGHT_LAST_FILE"
        case "$target" in ''|*[!0-9]*) target=45 ;; esac
        [ "$target" -lt 10 ] && target=45
      fi
      write_atomic "$NIGHTLIGHT_FILE" "$target"
    fi
    write_atomic /tmp/arzon-wl-nightlight.pending "$target"
    spawn_detached "$0" _nightlight-worker
    ;;

  nightlight-set)
    val="$(printf '%.0f' "${2:-0}" 2>/dev/null || echo 0)"
    case "$val" in ''|*[!0-9]*) val=0 ;; esac
    [ "$val" -gt 100 ] && val=100
    [ "$val" -lt 0 ] && val=0
    write_atomic "$NIGHTLIGHT_FILE" "$val"
    [ "$val" -gt 0 ] && write_atomic "$NIGHTLIGHT_LAST_FILE" "$val"
    write_atomic /tmp/arzon-wl-nightlight.pending "$val"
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
    exec 9>&- 2>/dev/null || true
    ;;

  net-config)
    if command -v nm-connection-editor >/dev/null 2>&1; then
      spawn_detached nm-connection-editor
    else
      spawn_detached alacritty -e nmtui
    fi
    ;;

  power)
    case "${2:-}" in
      lock)
        sleep 0.15
        if command -v quickshell >/dev/null 2>&1 && timeout 2 quickshell ipc -p "$HOME/.config/quickshell" call lock lock >/dev/null 2>&1; then
          exit 0
        elif command -v hyprlock >/dev/null 2>&1; then
          spawn_detached hyprlock
        else
          notify_low "Session" "Lock Screen" "Lock screen is unavailable."
        fi
        ;;
      suspend)  systemctl suspend ;;
      logout)   graceful_ui_shutdown; timeout 2 hyprctl dispatch exit </dev/null >/dev/null 2>&1 || true ;;
      reboot)   graceful_ui_shutdown; systemctl reboot ;;
      shutdown) graceful_ui_shutdown; systemctl poweroff ;;
    esac
    ;;
esac
