#!/usr/bin/env bash
# Wayland/Hyprland popup manager for Arzon Eww (gtk-layer-shell).
# Enforces a strict singleton .eww-wrapped daemon (preventing rogue daemons that
# hijack the IPC socket and leave backdrops stuck), handles focused-monitor &
# cursor-aware placement, :run-while defpoll gating, and multi-monitor backdrop.
set -u
export LC_NUMERIC=C
export LC_TIME=en_US.UTF-8
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

# === Configuration & Lock Paths ===
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EWW_CFG="${ARZON_EWW_WL_CFG:-$HOME/.config/eww-wayland}"
[ -d "$EWW_CFG" ] || EWW_CFG="$(cd "$SCRIPT_DIR/.." && pwd)"

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
SETTINGS_FILE="$STATE_DIR/settings.json"
TAB_FILE="$STATE_DIR/settings-tab"
SIDEBAR_FILE="$STATE_DIR/settings-sidebar"

TARGET="${1:-close}"
case "$TARGET" in
  arzon-sysmon) TARGET="arzon-sys" ;;
  arzon-clock)  TARGET="arzon-cal" ;;
esac
SUBPAGE="${2:-}"

POPUPS=("arzon-audio" "arzon-media" "arzon-cal" "arzon-sys" "arzon-notif" "arzon-screenshot" "arzon-themes" "arzon-control" "arzon-power" "arzon-settings")

POPUP_LOCK="/tmp/arzon-wl-popup.lock"
DAEMON_LOCK="/tmp/arzon-wl-eww-daemon.lock"
OPEN_WIN_FILE="/tmp/arzon-open-win"
COOLDOWN_FILE="/tmp/arzon-wl-popup.ts"
COOLDOWN_MS=120

# === Process & IPC Helpers ===
spawn_detached() {
  if command -v setsid >/dev/null 2>&1; then
    setsid -f "$@" </dev/null >/dev/null 2>&1 7>&- 8>&- 9>&-
  else
    nohup "$@" </dev/null >/dev/null 2>&1 7>&- 8>&- 9>&- &
  fi
}

eww_ipc() {
  timeout 3 eww -c "$EWW_CFG" "$@" </dev/null 7>&- 8>&- 9>&-
}

eww_daemon_count() {
  local cnt
  cnt="$(pgrep -xc ".eww-wrapped" 2>/dev/null || true)"
  case "$cnt" in ''|*[!0-9]*) cnt=0 ;; esac
  printf '%s' "$cnt"
}

kill_eww_and_helpers() {
  timeout 1.5 eww -c "$EWW_CFG" kill </dev/null >/dev/null 2>&1 7>&- 8>&- 9>&- || true
  pkill -TERM -x ".eww-wrapped" 2>/dev/null || true
  for _ in $(seq 1 15); do
    [ "$(eww_daemon_count)" -eq 0 ] && break
    sleep 0.08
  done
  if [ "$(eww_daemon_count)" -gt 0 ]; then
    pkill -9 -x ".eww-wrapped" 2>/dev/null || true
    sleep 0.08
  fi
  rm -f "$OPEN_WIN_FILE"
}

ensure_eww_daemon() {
  local force_restart="${1:-false}"
  exec 8>"$DAEMON_LOCK"
  flock -w 3 8 || return 1

  local cnt
  cnt="$(eww_daemon_count)"
  if [ "$force_restart" != "true" ] && [ "$cnt" -eq 1 ] && eww_ipc ping >/dev/null 2>&1; then
    exec 8>&-
    return 0
  fi

  kill_eww_and_helpers

  if [ ! -s "$STATE_DIR/settings.json" ] || [ ! -s "$STATE_DIR/theme.scss" ]; then
    "$EWW_CFG/scripts/settings-ctl.sh" init </dev/null >/dev/null 2>&1 7>&- 8>&- 9>&- || true
  fi

  spawn_detached eww -c "$EWW_CFG" daemon

  for _ in $(seq 1 30); do
    if [ "$(eww_daemon_count)" -eq 1 ] && eww_ipc ping >/dev/null 2>&1; then
      exec 8>&-
      return 0
    fi
    sleep 0.1
  done

  exec 8>&-
  return 1
}

# === Hyprland Monitor & Cursor Positioning ===
popup_width() {
  case "$1" in
    arzon-audio)      echo 380 ;;
    arzon-media)      echo 360 ;;
    arzon-cal)        echo 320 ;;
    arzon-sys)        echo 360 ;;
    arzon-notif)      echo 380 ;;
    arzon-screenshot) echo 360 ;;
    arzon-themes)     echo 420 ;;
    arzon-control)    echo 360 ;;
    arzon-power)      echo 270 ;;
    arzon-settings)   echo 780 ;;
    *)                echo 360 ;;
  esac
}

get_monitors_json() {
  timeout 1.5 hyprctl -j monitors 2>/dev/null || echo '[]'
}

get_focused_monitor_info() {
  local mjson="$1"
  printf '%s' "$mjson" | jq -r '
    (map(select(.focused == true))[0] // .[0] // {id:0,name:"DP-2",x:0,y:0,width:1920,height:1080}) |
    "\(.id) \(.name) \(.x) \(.y) \(.width) \(.height)"
  ' 2>/dev/null || echo "0 DP-2 0 0 1920 1080"
}

get_monitor_for_point() {
  local mjson="$1" px="$2" py="$3"
  printf '%s' "$mjson" | jq -r --argjson x "$px" --argjson y "$py" '
    (map(select($x >= .x and $x < (.x + .width) and $y >= .y and $y < (.y + .height)))[0]
      // map(select(.focused == true))[0]
      // .[0]
      // {id:0,name:"DP-2",x:0,y:0,width:1920,height:1080}) |
    "\(.id) \(.name) \(.x) \(.y) \(.width) \(.height)"
  ' 2>/dev/null || echo "0 DP-2 0 0 1920 1080"
}

get_cursor_pos() {
  local cjson
  cjson="$(timeout 0.6 hyprctl -j cursorpos 2>/dev/null || true)"
  if [ -n "$cjson" ] && printf '%s' "$cjson" | jq -e '.x != null and .y != null' >/dev/null 2>&1; then
    printf '%s' "$cjson" | jq -r '"\(.x | floor) \(.y | floor)"'
    return 0
  fi
  return 1
}

get_module_zone() {
  local mod_key="$1" default_zone="$2" z=""
  if [ -r "$SETTINGS_FILE" ]; then
    z="$(jq -r --arg k "$mod_key" '.telemetry_zones[$k] // ""' "$SETTINGS_FILE" 2>/dev/null || true)"
  fi
  case "$z" in
    left|center|right) printf '%s' "$z" ;;
    *) printf '%s' "$default_zone" ;;
  esac
}

get_sys_default_zone() {
  local hint="${1:-}"
  case "$hint" in
    left|center|right) printf '%s' "$hint"; return 0 ;;
    cpu|memory|disk)   get_module_zone "$hint" "right"; return 0 ;;
  esac
  printf '%s' "left"
}

open_backdrops() {
  local mjson="$1" fallback_mon="$2" fallback_id="$3"
  local opened=0 m
  while IFS= read -r m; do
    [ -z "$m" ] && continue
    if eww_ipc open arzon-backdrop --id "arzon-backdrop-${m}" --screen "$m" >/dev/null 2>&1; then
      opened=$((opened + 1))
    fi
  done < <(printf '%s' "$mjson" | jq -r '.[] | select(.disabled != true) | .name // empty' 2>/dev/null)

  if [ "$opened" -eq 0 ]; then
    eww_ipc open arzon-backdrop --screen "$fallback_mon" >/dev/null 2>&1 || \
      eww_ipc open arzon-backdrop --screen "$fallback_id" >/dev/null 2>&1 || true
  fi
}

open_positioned() {
  local win="$1" hint="${2:-}"
  local mjson mon_id mon_name mon_x mon_y mon_w mon_h
  mjson="$(get_monitors_json)"

  if [ "$win" = "arzon-settings" ]; then
    read -r mon_id mon_name mon_x mon_y mon_w mon_h < <(get_focused_monitor_info "$mjson")
    open_backdrops "$mjson" "$mon_name" "$mon_id"
    eww_ipc open "$win" --screen "$mon_name" --anchor "center" --pos "0x0" >/dev/null 2>&1 || \
      eww_ipc open "$win" --screen "$mon_id" --anchor "center" --pos "0x0" >/dev/null 2>&1
    return $?
  fi

  local win_w cx="" cy="" margin=15 local_px=15 max_x zone="" y_off=8
  win_w="$(popup_width "$win")"

  if read -r cx cy < <(get_cursor_pos); then
    read -r mon_id mon_name mon_x mon_y mon_w mon_h < <(get_monitor_for_point "$mjson" "$cx" "$cy")
    if [ "$cy" -ge "$mon_y" ] 2>/dev/null && [ "$cy" -le $(( mon_y + 72 )) ] 2>/dev/null; then
      local local_click_x=$(( cx - mon_x ))
      local_px=$(( local_click_x - (win_w / 2) ))
      max_x=$(( mon_w - win_w - margin ))
      [ "$local_px" -lt "$margin" ] && local_px="$margin"
      [ "$local_px" -gt "$max_x" ] && local_px="$max_x"
      open_backdrops "$mjson" "$mon_name" "$mon_id"
      eww_ipc open "$win" --screen "$mon_name" --anchor "top left" --pos "${local_px}x${y_off}" >/dev/null 2>&1 || \
        eww_ipc open "$win" --screen "$mon_id" --anchor "top left" --pos "${local_px}x${y_off}" >/dev/null 2>&1
      return $?
    fi
  fi

  read -r mon_id mon_name mon_x mon_y mon_w mon_h < <(get_focused_monitor_info "$mjson")
  max_x=$(( mon_w - win_w - margin ))

  case "$win" in
    arzon-sys)
      zone="$(get_sys_default_zone "$hint")"
      case "$zone" in
        left)   local_px=180 ;;
        center) local_px=$(( (mon_w - win_w) / 2 )) ;;
        *)      local_px=$(( mon_w - win_w - 220 )) ;;
      esac
      ;;
    arzon-media)
      zone="$(get_module_zone "media" "right")"
      case "$zone" in
        left)   local_px=220 ;;
        right)  local_px=$(( mon_w - win_w - 260 )) ;;
        *)      local_px=$(( (mon_w - win_w) / 2 )) ;;
      esac
      ;;
    arzon-cal|arzon-screenshot|arzon-themes)
      local_px=$(( (mon_w - win_w) / 2 ))
      ;;
    arzon-audio)
      local_px=$(( mon_w - win_w - 140 ))
      ;;
    arzon-notif|arzon-control|arzon-power)
      local_px=$(( mon_w - win_w - margin ))
      ;;
    *)
      local_px="$margin"
      ;;
  esac

  [ "$local_px" -lt "$margin" ] && local_px="$margin"
  [ "$local_px" -gt "$max_x" ] && local_px="$max_x"

  open_backdrops "$mjson" "$mon_name" "$mon_id"
  eww_ipc open "$win" --screen "$mon_name" --anchor "top left" --pos "${local_px}x${y_off}" >/dev/null 2>&1 || \
    eww_ipc open "$win" --screen "$mon_id" --anchor "top left" --pos "${local_px}x${y_off}" >/dev/null 2>&1
}

apply_target_vars() {
  local win="$1" sub="$2"
  local p_ctrl=false p_gpu=false p_bt=false p_set=false p_notif=false
  case "$win" in
    arzon-control)  p_ctrl=true; p_bt=true; p_set=true ;;
    arzon-settings) p_set=true; p_ctrl=true; p_bt=true ;;
    arzon-sys)      p_gpu=true ;;
    arzon-notif)    p_notif=true ;;
    arzon-power)    p_ctrl=true ;;
    arzon-cal)      p_set=true ;;
  esac

  local update_args=(
    "poll_control=${p_ctrl}"
    "poll_gpu=${p_gpu}"
    "poll_bt=${p_bt}"
    "poll_settings=${p_set}"
    "poll_notif=${p_notif}"
  )

  if [ "$win" = "arzon-control" ]; then
    update_args+=("control_page=${sub:-home}")
  elif [ "$win" = "arzon-themes" ]; then
    local themes_json
    themes_json="$("$EWW_CFG/scripts/themes-ctl.sh" list "" 2>/dev/null 7>&- 8>&- 9>&- || echo '{"total_count":0,"shown_count":0,"current":"","items":[]}')"
    update_args+=("theme_query=" "themes_data=${themes_json}")
  elif [ "$win" = "arzon-settings" ]; then
    local saved_tab="$sub" saved_sb=""
    if [ -z "$saved_tab" ] && [ -r "$TAB_FILE" ]; then
      IFS= read -r saved_tab < "$TAB_FILE"
    fi
    case "$saved_tab" in
      bar|appearance|clock|cursor|hardware) ;;
      *) saved_tab="bar" ;;
    esac
    mkdir -p "$STATE_DIR"
    printf '%s\n' "$saved_tab" > "$TAB_FILE"
    update_args+=("settings_tab=${saved_tab}")
    if [ -r "$SIDEBAR_FILE" ]; then
      IFS= read -r saved_sb < "$SIDEBAR_FILE"
      case "$saved_sb" in
        true|false) update_args+=("settings_sidebar_expanded=${saved_sb}") ;;
      esac
    fi
  fi

  eww_ipc update "${update_args[@]}" >/dev/null 2>&1
}

disable_all_polls() {
  eww_ipc update poll_control=false poll_gpu=false poll_bt=false poll_settings=false poll_notif=false >/dev/null 2>&1 || true
}

# === Concurrency Lock & Toggle Flow ===
exec 9>"$POPUP_LOCK"
if [ "$TARGET" = "ensure-daemon" ]; then
  flock -w 2 9 || exit 0
  ensure_eww_daemon false
  exit $?
fi

flock -n 9 || exit 0

if [ "$TARGET" != "close" ]; then
  now_ms="$(date +%s%3N 2>/dev/null || echo 0)"
  last_ms=0
  [ -r "$COOLDOWN_FILE" ] && IFS= read -r last_ms < "$COOLDOWN_FILE"
  case "$now_ms" in ''|*[!0-9]*) now_ms=0 ;; esac
  case "$last_ms" in ''|*[!0-9]*) last_ms=0 ;; esac
  if [ "$now_ms" -gt 0 ] && [ "$last_ms" -gt 0 ] && [ $(( now_ms - last_ms )) -lt "$COOLDOWN_MS" ]; then
    exit 0
  fi
  printf '%s\n' "$now_ms" > "$COOLDOWN_FILE"
fi

# Strict singleton check: if multiple rogue .eww-wrapped daemons exist, heal immediately
# so orphaned backdrops can NEVER lock input on screen.
if [ "$(eww_daemon_count)" -ne 1 ]; then
  ensure_eww_daemon true || exit 1
  if [ "$TARGET" = "close" ]; then
    exit 0
  fi
fi

active_out=""
if ! active_out="$(eww_ipc active-windows 2>/dev/null)"; then
  ensure_eww_daemon true || exit 1
  [ "$TARGET" = "close" ] && exit 0
  active_out="$(eww_ipc active-windows 2>/dev/null || true)"
fi

open_windows=()
target_is_open=false
if [ -n "$active_out" ]; then
  while IFS= read -r line; do
    win_name="${line%%:*}"
    case "$win_name" in
      arzon-backdrop*)
        open_windows+=("$win_name")
        continue
        ;;
    esac
    for p in "${POPUPS[@]}"; do
      if [ "$win_name" = "$p" ]; then
        open_windows+=("$p")
        [ "$p" = "$TARGET" ] && target_is_open=true
        break
      fi
    done
  done <<< "$active_out"
fi

close_open_windows() {
  if [ "${#open_windows[@]}" -gt 0 ]; then
    eww_ipc close "${open_windows[@]}" >/dev/null 2>&1 || true
  fi
}

if [ "$TARGET" = "close" ] || [ "$target_is_open" = true ]; then
  rm -f "$OPEN_WIN_FILE"
  disable_all_polls
  close_open_windows
  exit 0
fi

# Open or switch to TARGET
close_open_windows
printf '%s\n' "$TARGET" > "$OPEN_WIN_FILE"

if ! apply_target_vars "$TARGET" "$SUBPAGE" || ! open_positioned "$TARGET" "$SUBPAGE"; then
  if ensure_eww_daemon true; then
    printf '%s\n' "$TARGET" > "$OPEN_WIN_FILE"
    apply_target_vars "$TARGET" "$SUBPAGE" || true
    if open_positioned "$TARGET" "$SUBPAGE"; then
      exit 0
    fi
  fi
  rm -f "$OPEN_WIN_FILE"
  disable_all_polls
  exit 1
fi

# Post-open rogue guard: if eww open ever spawned a duplicate daemon, reset cleanly
if [ "$(eww_daemon_count)" -gt 1 ]; then
  ensure_eww_daemon true || true
fi
