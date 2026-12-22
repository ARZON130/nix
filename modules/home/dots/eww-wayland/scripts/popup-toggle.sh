#!/usr/bin/env bash
# Fast Wayland/Hyprland popup manager for Arzon Eww (gtk-layer-shell).
# - Strict singleton .eww-wrapped daemon guard (never leaves orphaned backdrops).
# - Single-call `hyprctl --batch "j/monitors;j/cursorpos"` + 1 `jq` pass for geometry.
# - Single-call `eww open-many` for multi-monitor backdrops (DP-2 + HDMI-A-1).
# - Single-call `eww close-all` on close with detached poll teardown.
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

POPUP_LOCK="/tmp/arzon-wl-popup.lock"
DAEMON_LOCK="/tmp/arzon-wl-eww-daemon.lock"
OPEN_WIN_FILE="/tmp/arzon-open-win"
CONTROL_PAGE_FILE="/tmp/arzon-control-page"
COOLDOWN_FILE="/tmp/arzon-wl-popup.ts"
COOLDOWN_MS=100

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
  rm -f "$OPEN_WIN_FILE" "$CONTROL_PAGE_FILE"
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

# === Hyprland Batched Monitor & Cursor Positioning ===
popup_width() {
  case "$1" in
    arzon-audio)      echo 380 ;;
    arzon-media)      echo 420 ;;
    arzon-cal)        echo 320 ;;
    arzon-sys)        echo 360 ;;
    arzon-notif)      echo 380 ;;
    arzon-screenshot) echo 380 ;;
    arzon-themes)     echo 420 ;;
    arzon-control)    echo 360 ;;
    arzon-power)      echo 270 ;;
    arzon-settings)   echo 780 ;;
    *)                echo 360 ;;
  esac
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

open_backdrops_fast() {
  local active_mons="$1" fallback_mon="$2" fallback_id="$3"
  local many_args=() extra_mons=() m

  for m in $active_mons; do
    case "$m" in
      DP-2|HDMI-A-1) many_args+=("arzon-backdrop-${m}") ;;
      *)             extra_mons+=("$m") ;;
    esac
  done

  local opened=0
  if [ "${#many_args[@]}" -gt 0 ]; then
    if eww_ipc open-many "${many_args[@]}" >/dev/null 2>&1; then
      opened="${#many_args[@]}"
    fi
  fi

  for m in "${extra_mons[@]}"; do
    if eww_ipc open arzon-backdrop --id "arzon-backdrop-${m}" --screen "$m" >/dev/null 2>&1; then
      opened=$((opened + 1))
    fi
  done

  if [ "$opened" -eq 0 ]; then
    eww_ipc open arzon-backdrop --screen "$fallback_mon" >/dev/null 2>&1 || \
      eww_ipc open arzon-backdrop --screen "$fallback_id" >/dev/null 2>&1 || true
  fi
}

open_positioned() {
  local win="$1" hint="${2:-}"
  local active_mons="DP-2"
  local f_id="0" f_name="DP-2" f_x="0" f_y="0" f_w="1920" f_h="1080"
  local c_id="0" c_name="DP-2" c_x="0" c_y="0" c_w="1920" c_h="1080"
  local cx="-1" cy="-1"

  # Single IPC batch for both monitors and cursor position (~12 ms total)
  local hbatch
  hbatch="$(timeout 1.5 hyprctl --batch "j/monitors;j/cursorpos" 2>/dev/null || true)"
  if [ -n "$hbatch" ]; then
    eval "$(
      printf '%s' "$hbatch" | jq -rs '
        (.[0] // []) as $mons |
        (.[1] // {}) as $cur |
        ($cur.x // -1 | floor) as $cx |
        ($cur.y // -1 | floor) as $cy |
        ([$mons[] | select(.disabled != true) | .name] | join(" ")) as $amons |
        ($mons | map(select(.focused == true))[0] // $mons[0] // {id:0,name:"DP-2",x:0,y:0,width:1920,height:1080}) as $f |
        (if ($cx >= 0 and $cy >= 0) then
          ($mons | map(select(.disabled != true and $cx >= .x and $cx < (.x + .width) and $cy >= .y and $cy < (.y + .height)))[0] // $f)
         else $f end) as $c |
        "active_mons=" + ($amons | @sh),
        "f_id=" + ($f.id | tostring),
        "f_name=" + ($f.name | @sh),
        "f_x=" + ($f.x | tostring),
        "f_y=" + ($f.y | tostring),
        "f_w=" + ($f.width | tostring),
        "f_h=" + ($f.height | tostring),
        "c_id=" + ($c.id | tostring),
        "c_name=" + ($c.name | @sh),
        "c_x=" + ($c.x | tostring),
        "c_y=" + ($c.y | tostring),
        "c_w=" + ($c.width | tostring),
        "c_h=" + ($c.height | tostring),
        "cx=" + ($cx | tostring),
        "cy=" + ($cy | tostring)
      ' 2>/dev/null || true
    )"
  fi
  [ -z "$active_mons" ] && active_mons="$f_name"

  if [ "$win" = "arzon-settings" ]; then
    open_backdrops_fast "$active_mons" "$f_name" "$f_id"
    eww_ipc open "$win" --screen "$f_name" --anchor "center" --pos "0x0" >/dev/null 2>&1 || \
      eww_ipc open "$win" --screen "$f_id" --anchor "center" --pos "0x0" >/dev/null 2>&1
    return $?
  fi

  local win_w margin=15 local_px=15 max_x zone="" y_off=8 bar_pos="top" anchor_v="top"
  win_w="$(popup_width "$win")"
  if [ -r "$SETTINGS_FILE" ]; then
    bar_pos="$(jq -r '.bar_position // "top"' "$SETTINGS_FILE" 2>/dev/null || echo top)"
  fi
  [ "$bar_pos" = "bottom" ] && anchor_v="bottom"

  # Cursor-anchored positioning when triggered from Waybar on either DP-2 or HDMI-A-1
  local near_bar=false
  if [ "$cx" -ge 0 ] 2>/dev/null && [ "$cy" -ge 0 ] 2>/dev/null; then
    if [ "$bar_pos" = "top" ] && [ "$cy" -ge "$c_y" ] && [ "$cy" -le $(( c_y + 72 )) ]; then
      near_bar=true
    elif [ "$bar_pos" = "bottom" ] && [ "$cy" -ge $(( c_y + c_h - 72 )) ] && [ "$cy" -le $(( c_y + c_h )) ]; then
      near_bar=true
    fi
  fi
  if [ "$near_bar" = true ]; then
    local local_click_x=$(( cx - c_x ))
    local_px=$(( local_click_x - (win_w / 2) ))
    max_x=$(( c_w - win_w - margin ))
    [ "$local_px" -lt "$margin" ] && local_px="$margin"
    [ "$local_px" -gt "$max_x" ] && local_px="$max_x"
    open_backdrops_fast "$active_mons" "$c_name" "$c_id"
    eww_ipc open "$win" --screen "$c_name" --anchor "${anchor_v} left" --pos "${local_px}x${y_off}" >/dev/null 2>&1 || \
      eww_ipc open "$win" --screen "$c_id" --anchor "${anchor_v} left" --pos "${local_px}x${y_off}" >/dev/null 2>&1
    return $?
  fi

  # Keyboard-triggered positioning on currently focused monitor (DP-2 or HDMI-A-1)
  max_x=$(( f_w - win_w - margin ))
  case "$win" in
    arzon-sys)
      zone="$(get_sys_default_zone "$hint")"
      case "$zone" in
        left)   local_px=180 ;;
        center) local_px=$(( (f_w - win_w) / 2 )) ;;
        *)      local_px=$(( f_w - win_w - 220 )) ;;
      esac
      ;;
    arzon-media)
      zone="$(get_module_zone "media" "right")"
      case "$zone" in
        left)   local_px=220 ;;
        right)  local_px=$(( f_w - win_w - 260 )) ;;
        *)      local_px=$(( (f_w - win_w) / 2 )) ;;
      esac
      ;;
    arzon-cal|arzon-screenshot|arzon-themes)
      local_px=$(( (f_w - win_w) / 2 ))
      ;;
    arzon-audio)
      local_px=$(( f_w - win_w - 140 ))
      ;;
    arzon-notif|arzon-control|arzon-power)
      local_px=$(( f_w - win_w - margin ))
      ;;
    *)
      local_px="$margin"
      ;;
  esac

  [ "$local_px" -lt "$margin" ] && local_px="$margin"
  [ "$local_px" -gt "$max_x" ] && local_px="$max_x"

  open_backdrops_fast "$active_mons" "$f_name" "$f_id"
  eww_ipc open "$win" --screen "$f_name" --anchor "${anchor_v} left" --pos "${local_px}x${y_off}" >/dev/null 2>&1 || \
    eww_ipc open "$win" --screen "$f_id" --anchor "${anchor_v} left" --pos "${local_px}x${y_off}" >/dev/null 2>&1
}

apply_target_vars() {
  local win="$1" sub="$2"
  local p_ctrl=false p_gpu=false p_bt=false p_set=false p_notif=false
  case "$win" in
    # arzon-control does not read settings_data; skip poll_settings to save forks on open
    arzon-control)  p_ctrl=true; p_bt=true ;;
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
    local cp="${sub:-home}"
    case "$cp" in home|bt|huion|share) ;; *) cp="home" ;; esac
    printf '%s\n' "$cp" > "$CONTROL_PAGE_FILE"
    update_args+=("control_page=${cp}")
  elif [ "$win" = "arzon-media" ]; then
    local music_json music_st
    music_json="$("$EWW_CFG/scripts/media-ctl.sh" get 2>/dev/null 7>&- 8>&- 9>&- || echo '{"busy":false,"shuffle_on":false,"status_msg":"","synced_at":"","library_count":0,"shown_count":0,"favorites_count":0,"windowed":false,"window_start":0,"window_end":0,"has_prev":false,"has_next":false,"window_label":"","active_pos":0,"active_track":{"id":"","title":"","artist":"","art":"","fav":false},"search_results":[],"library_items":[]}')"
    music_st="$(printf '%s' "$music_json" | jq -r '.status_msg // ""' 2>/dev/null || true)"
    update_args+=("music_data=${music_json}" "music_status=${music_st}")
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

disable_all_polls_async() {
  spawn_detached timeout 2 eww -c "$EWW_CFG" update \
    poll_control=false poll_gpu=false poll_bt=false poll_settings=false poll_notif=false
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

# Strict singleton check: heal immediately if 0 or >1 .eww-wrapped daemons exist
if [ "$(eww_daemon_count)" -ne 1 ]; then
  ensure_eww_daemon true || exit 1
  [ "$TARGET" = "close" ] && exit 0
fi

# Fast close path: 1 single IPC call (`close-all`) + detached poll teardown
if [ "$TARGET" = "close" ]; then
  rm -f "$OPEN_WIN_FILE" "$CONTROL_PAGE_FILE"
  eww_ipc close-all >/dev/null 2>&1 || true
  disable_all_polls_async
  exit 0
fi

# Check whether TARGET is already open (fast path via OPEN_WIN_FILE avoids active-windows round-trip)
cur_open=""
[ -r "$OPEN_WIN_FILE" ] && IFS= read -r cur_open < "$OPEN_WIN_FILE"

if [ "$cur_open" = "$TARGET" ]; then
  rm -f "$OPEN_WIN_FILE" "$CONTROL_PAGE_FILE"
  eww_ipc close-all >/dev/null 2>&1 || true
  disable_all_polls_async
  exit 0
fi

# If another popup is open, close it cleanly in 1 IPC call before opening TARGET
if [ -n "$cur_open" ]; then
  eww_ipc close-all >/dev/null 2>&1 || true
fi

printf '%s\n' "$TARGET" > "$OPEN_WIN_FILE"

if ! apply_target_vars "$TARGET" "$SUBPAGE" || ! open_positioned "$TARGET" "$SUBPAGE"; then
  if ensure_eww_daemon true; then
    printf '%s\n' "$TARGET" > "$OPEN_WIN_FILE"
    apply_target_vars "$TARGET" "$SUBPAGE" || true
    if open_positioned "$TARGET" "$SUBPAGE"; then
      exit 0
    fi
  fi
  rm -f "$OPEN_WIN_FILE" "$CONTROL_PAGE_FILE"
  disable_all_polls_async
  exit 1
fi
