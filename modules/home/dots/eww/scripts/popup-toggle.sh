#!/usr/bin/env bash
# Toggles Arzon Eww popups with cursor-aware placement, strict singleton Eww daemon
# handling on NixOS (.eww-wrapped), :run-while defpoll gating, 120ms burst debounce,
# non-blocking flock concurrency protection, and automatic daemon self-healing on timeout.
set -u
export LC_NUMERIC=C
export LC_TIME=en_US.UTF-8
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

# === Configuration & Lock Paths ===
EWW_CFG="$HOME/.config/eww"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
TAB_FILE="$STATE_DIR/settings-tab"
SIDEBAR_FILE="$STATE_DIR/settings-sidebar"

TARGET="${1:-close}"
case "$TARGET" in
  arzon-sysmon) TARGET="arzon-sys" ;;
  arzon-clock)  TARGET="arzon-cal" ;;
esac
SUBPAGE=""
REQ_GEN=""
if [ "${2:-}" = "--gen" ]; then
  REQ_GEN="${3:-}"
else
  SUBPAGE="${2:-}"
  if [ "${3:-}" = "--gen" ]; then
    REQ_GEN="${4:-}"
  fi
fi

SETTINGS_FILE="$STATE_DIR/settings.json"

POPUPS=("arzon-audio" "arzon-media" "arzon-cal" "arzon-sys" "arzon-notif" "arzon-screenshot" "arzon-themes" "arzon-control" "arzon-power" "arzon-settings")

POPUP_LOCK="/tmp/arzon-popup.lock"
DAEMON_LOCK="/tmp/arzon-eww-daemon.lock"
CLICKOUT_PID="/tmp/arzon-clickout.pid"
XINPUT_PID="/tmp/arzon-xinput.pid"
GEN_FILE="/tmp/arzon-popup.gen"
OPEN_WIN_FILE="/tmp/arzon-open-win"
COOLDOWN_FILE="/tmp/arzon-popup.ts"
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
  timeout 2 eww -c "$EWW_CFG" "$@" 7>&- 8>&- 9>&-
}

read_gen() {
  local g=0
  [ -r "$GEN_FILE" ] && IFS= read -r g < "$GEN_FILE"
  case "$g" in ''|*[!0-9]*) g=0 ;; esac
  printf '%s' "$g"
}

bump_gen() {
  local g
  g="$(read_gen)"
  g=$(( g + 1 ))
  printf '%s\n' "$g" > "$GEN_FILE"
  printf '%s' "$g"
}

stop_clickout_watch() {
  local xpid="" cpid=""
  if [ -r "$XINPUT_PID" ]; then
    IFS= read -r xpid < "$XINPUT_PID" || true
    if [ -n "$xpid" ] && kill -0 "$xpid" 2>/dev/null; then
      kill -TERM "$xpid" 2>/dev/null || true
    fi
    rm -f "$XINPUT_PID"
  fi
  if [ -r "$CLICKOUT_PID" ]; then
    IFS= read -r cpid < "$CLICKOUT_PID" || true
    if [ -n "$cpid" ] && kill -0 "$cpid" 2>/dev/null; then
      pkill -TERM -P "$cpid" 2>/dev/null || true
      kill -TERM "$cpid" 2>/dev/null || true
    fi
    rm -f "$CLICKOUT_PID"
  fi
  pkill -TERM -f "[x]input test-xi2" 2>/dev/null || true

  # Wait briefly so singleton clickout lock is released before next popup opens
  if [ -n "$cpid" ] || [ -n "$xpid" ]; then
    for _ in 1 2 3 4 5 6 7 8; do
      local alive=0
      [ -n "$cpid" ] && kill -0 "$cpid" 2>/dev/null && alive=1
      [ -n "$xpid" ] && kill -0 "$xpid" 2>/dev/null && alive=1
      [ "$alive" -eq 0 ] && break
      sleep 0.02
    done
    [ -n "$cpid" ] && kill -0 "$cpid" 2>/dev/null && kill -9 "$cpid" 2>/dev/null || true
    [ -n "$xpid" ] && kill -0 "$xpid" 2>/dev/null && kill -9 "$xpid" 2>/dev/null || true
  fi
  pkill -9 -f "[x]input test-xi2" 2>/dev/null || true
}

start_clickout_watch() {
  local gen="$1"
  if [ -x "$EWW_CFG/scripts/click-outside-watch.sh" ]; then
    spawn_detached "$EWW_CFG/scripts/click-outside-watch.sh" "$gen"
  fi
}

kill_eww_and_helpers() {
  stop_clickout_watch
  pkill -TERM -f "[a]udio-listen\.sh" 2>/dev/null || true
  pkill -TERM -f "[m]edia-listen\.sh" 2>/dev/null || true
  pkill -TERM -f "[p]actl subscribe" 2>/dev/null || true

  # NixOS: process comm is '.eww-wrapped' (never use pkill -x eww)
  eww_ipc kill >/dev/null 2>&1 || true
  pkill -TERM -x ".eww-wrapped" 2>/dev/null || true
  pkill -TERM -f "[e]ww -c" 2>/dev/null || true
  for _ in $(seq 1 20); do
    pgrep -x ".eww-wrapped" >/dev/null 2>&1 || break
    sleep 0.1
  done
  if pgrep -x ".eww-wrapped" >/dev/null 2>&1; then
    pkill -9 -x ".eww-wrapped" 2>/dev/null || true
    pkill -9 -f "[e]ww -c" 2>/dev/null || true
    sleep 0.1
  fi

  pkill -9 -f "[a]udio-listen\.sh" 2>/dev/null || true
  pkill -9 -f "[m]edia-listen\.sh" 2>/dev/null || true
  pkill -9 -f "[p]actl subscribe" 2>/dev/null || true
  pkill -9 -f "[x]input test-xi2" 2>/dev/null || true
  rm -f "$OPEN_WIN_FILE" /tmp/arzon-audio-listen.pid /tmp/arzon-audio-pactl.pid /tmp/arzon-media-listen.pid
}

# === Singleton Eww Daemon (NixOS .eww-wrapped) with Auto-Heal ===
ensure_eww_daemon() {
  local force_restart="${1:-false}"
  exec 8>"$DAEMON_LOCK"
  flock -w 3 8 || return 1

  local daemon_count=0
  daemon_count="$(pgrep -xc ".eww-wrapped" 2>/dev/null || true)"
  [ -z "$daemon_count" ] && daemon_count=0

  if [ "$force_restart" != "true" ] && [ "$daemon_count" -eq 1 ] && eww_ipc ping >/dev/null 2>&1; then
    exec 8>&-
    return 0
  fi

  kill_eww_and_helpers

  if [ ! -s "$STATE_DIR/settings.json" ] || [ ! -s "$STATE_DIR/theme.scss" ]; then
    "$EWW_CFG/scripts/settings-ctl.sh" init >/dev/null 2>&1 7>&- 8>&- 9>&- || true
  fi
  spawn_detached eww -c "$EWW_CFG" daemon

  for _ in $(seq 1 30); do
    if eww_ipc ping >/dev/null 2>&1; then
      exec 8>&-
      return 0
    fi
    sleep 0.1
  done

  exec 8>&-
  return 1
}

# === Cursor & Monitor Positioning ===
get_cursor_pos() {
  if command -v xdotool >/dev/null 2>&1; then
    local X="" Y=""
    eval "$(timeout 0.4 xdotool getmouselocation --shell 2>/dev/null | grep -E '^(X|Y)=')" 2>/dev/null || true
    if [ -n "$X" ] && [ -n "$Y" ]; then
      printf '%s %s' "$X" "$Y"
      return 0
    fi
  fi

  local py="" lib="" p
  for p in /nix/store/*-python3-3.*/bin/python3; do
    if [ -x "$p" ]; then py="$p"; break; fi
  done
  for p in /nix/store/*-libX11-*/lib/libX11.so.6 /nix/store/*-libx11-*/lib/libX11.so.6; do
    if [ -r "$p" ]; then lib="$p"; break; fi
  done
  [ -n "$py" ] && [ -n "$lib" ] || return 1

  timeout 0.4 "$py" - "$lib" 2>/dev/null <<'PY'
import ctypes, sys
try:
    x11 = ctypes.CDLL(sys.argv[1])
    x11.XOpenDisplay.argtypes = [ctypes.c_char_p]
    x11.XOpenDisplay.restype = ctypes.c_void_p
    x11.XDefaultRootWindow.argtypes = [ctypes.c_void_p]
    x11.XDefaultRootWindow.restype = ctypes.c_ulong
    x11.XQueryPointer.argtypes = [
        ctypes.c_void_p, ctypes.c_ulong,
        ctypes.POINTER(ctypes.c_ulong), ctypes.POINTER(ctypes.c_ulong),
        ctypes.POINTER(ctypes.c_int), ctypes.POINTER(ctypes.c_int),
        ctypes.POINTER(ctypes.c_int), ctypes.POINTER(ctypes.c_int),
        ctypes.POINTER(ctypes.c_uint),
    ]
    x11.XQueryPointer.restype = ctypes.c_int
    x11.XCloseDisplay.argtypes = [ctypes.c_void_p]
    dpy = x11.XOpenDisplay(None)
    if not dpy:
        sys.exit(1)
    root = x11.XDefaultRootWindow(dpy)
    r, c = ctypes.c_ulong(), ctypes.c_ulong()
    rx, ry, wx, wy = ctypes.c_int(), ctypes.c_int(), ctypes.c_int(), ctypes.c_int()
    m = ctypes.c_uint()
    ok = x11.XQueryPointer(dpy, root, ctypes.byref(r), ctypes.byref(c), ctypes.byref(rx), ctypes.byref(ry), ctypes.byref(wx), ctypes.byref(wy), ctypes.byref(m))
    x11.XCloseDisplay(dpy)
    if ok:
        print(rx.value, ry.value)
    else:
        sys.exit(1)
except Exception:
    sys.exit(1)
PY
}

get_active_monitor() {
  local mon=""
  mon="$(timeout 2 bspc query -M -m focused --names 2>/dev/null | head -n 1 || true)"
  case "$mon" in
    DP-2|HDMI-1)
      printf '%s' "$mon"
      return 0
      ;;
  esac
  printf '%s' "DP-2"
}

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

get_monitor_geom_for_point() {
  local px="$1" py="$2"
  local m_name="DP-2" m_x=0 m_y=0 m_w=1920 m_h=1080
  if command -v xrandr >/dev/null 2>&1; then
    local line
    line="$(timeout 2 xrandr --listmonitors 2>/dev/null | awk -v x="$px" -v y="$py" '
      NR > 1 {
        geom = $3; name = $4
        split(geom, a, "+")
        ox = a[2] + 0; oy = a[3] + 0
        split(a[1], b, "x")
        sub(/\/.*/, "", b[1]); sub(/\/.*/, "", b[2])
        mw = b[1] + 0; mh = b[2] + 0
        if (first == "") first = name " " ox " " oy " " mw " " mh
        if (x >= ox && x < ox + mw && y >= oy && y < oy + mh) {
          found = name " " ox " " oy " " mw " " mh
        }
      }
      END { print (found != "" ? found : first) }
    ')"
    if [ -n "$line" ]; then
      read -r m_name m_x m_y m_w m_h <<< "$line"
    fi
  fi
  printf '%s %s %s %s %s' "$m_name" "$m_x" "$m_y" "$m_w" "$m_h"
}

get_monitor_geom_by_name() {
  local target_mon="$1"
  local m_name="DP-2" m_x=0 m_y=0 m_w=1920 m_h=1080
  if command -v xrandr >/dev/null 2>&1; then
    local line
    line="$(timeout 2 xrandr --listmonitors 2>/dev/null | awk -v tm="$target_mon" '
      NR > 1 {
        geom = $3; name = $4
        split(geom, a, "+")
        ox = a[2] + 0; oy = a[3] + 0
        split(a[1], b, "x")
        sub(/\/.*/, "", b[1]); sub(/\/.*/, "", b[2])
        mw = b[1] + 0; mh = b[2] + 0
        if (first == "") first = name " " ox " " oy " " mw " " mh
        if (name == tm) found = name " " ox " " oy " " mw " " mh
      }
      END { print (found != "" ? found : first) }
    ')"
    if [ -n "$line" ]; then
      read -r m_name m_x m_y m_w m_h <<< "$line"
    fi
  fi
  printf '%s %s %s %s %s' "$m_name" "$m_x" "$m_y" "$m_w" "$m_h"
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
  if [ -r "$SETTINGS_FILE" ]; then
    local first_mod=""
    first_mod="$(jq -r '
      if (.show_cpu // true) then "cpu"
      elif (.show_memory // true) then "memory"
      elif (.show_disk // true) then "disk"
      else "cpu" end
    ' "$SETTINGS_FILE" 2>/dev/null || echo "cpu")"
    get_module_zone "$first_mod" "right"
    return 0
  fi
  printf '%s' "right"
}

enforce_x11_window_pos() {
  local win="$1" abs_x="$2" abs_y="$3"
  command -v xdotool >/dev/null 2>&1 || return 0
  local wid="" cur_x="" cur_y=""
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    wid="$(timeout 1 xdotool search --onlyvisible --name "^Eww - ${win}$" 2>/dev/null | tail -n 1 || true)"
    [ -z "$wid" ] && wid="$(timeout 1 xdotool search --name "^Eww - ${win}$" 2>/dev/null | tail -n 1 || true)"
    if [ -n "$wid" ]; then
      eval "$(timeout 1 xdotool getwindowgeometry --shell "$wid" 2>/dev/null | grep -E '^(X|Y)=')" 2>/dev/null || true
      cur_x="${X:-}"
      cur_y="${Y:-}"
      if [ "$cur_x" != "$abs_x" ] || [ "$cur_y" != "$abs_y" ]; then
        timeout 1 xdotool windowmove --sync "$wid" "$abs_x" "$abs_y" >/dev/null 2>&1 || true
      fi
      return 0
    fi
    sleep 0.02
  done
}

open_positioned() {
  local win="$1" hint="${2:-}"

  if [ "$win" = "arzon-settings" ]; then
    local active_mon
    active_mon="$(get_active_monitor)"
    eww_ipc open "$win" --screen "$active_mon" --anchor "center" --pos "0x0" >/dev/null 2>&1
    return $?
  fi

  local win_w cx="" cy="" screen="DP-2" mon_x=0 mon_y=0 mon_w=1920 mon_h=1080
  local margin=12 local_px=15 max_x abs_x abs_y zone=""
  win_w="$(popup_width "$win")"

  if read -r cx cy < <(get_cursor_pos); then
    read -r screen mon_x mon_y mon_w mon_h < <(get_monitor_geom_for_point "$cx" "$cy")
    # When clicked on the top Polybar strip, center popup directly beneath the cursor X
    if [ "$cy" -ge "$mon_y" ] 2>/dev/null && [ "$cy" -le $(( mon_y + 80 )) ] 2>/dev/null; then
      local local_click_x=$(( cx - mon_x ))
      local_px=$(( local_click_x - (win_w / 2) ))
      max_x=$(( mon_w - win_w - margin ))
      [ "$local_px" -lt "$margin" ] && local_px="$margin"
      [ "$local_px" -gt "$max_x" ] && local_px="$max_x"
      abs_x=$(( mon_x + local_px ))
      abs_y=$(( mon_y + 52 ))
      eww_ipc open "$win" --screen "$screen" --anchor "top left" --pos "${local_px}x52" >/dev/null 2>&1 || return $?
      enforce_x11_window_pos "$win" "$abs_x" "$abs_y"
      return 0
    fi
  fi

  # Hotkey launch (pointer away from Polybar): place automatically by module zone in settings.json
  screen="$(get_active_monitor)"
  read -r screen mon_x mon_y mon_w mon_h < <(get_monitor_geom_by_name "$screen")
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
      zone="$(get_module_zone "media" "center")"
      case "$zone" in
        left)   local_px=220 ;;
        right)  local_px=$(( mon_w - win_w - 220 )) ;;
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
  abs_x=$(( mon_x + local_px ))
  abs_y=$(( mon_y + 52 ))

  eww_ipc open "$win" --screen "$screen" --anchor "top left" --pos "${local_px}x52" >/dev/null 2>&1 || return $?
  enforce_x11_window_pos "$win" "$abs_x" "$abs_y"
  return 0
}

apply_target_vars() {
  local win="$1" sub="$2"
  local p_ctrl=false p_gpu=false p_bt=false p_set=false p_notif=false
  case "$win" in
    arzon-control)
      p_ctrl=true; p_bt=true; p_set=true
      ;;
    arzon-settings)
      p_set=true; p_ctrl=true; p_bt=true
      ;;
    arzon-sys)
      p_gpu=true
      ;;
    arzon-notif)
      p_notif=true
      ;;
    arzon-power)
      p_ctrl=true
      ;;
    arzon-cal)
      p_set=true
      ;;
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
    [ -d "$STATE_DIR" ] || mkdir -p "$STATE_DIR"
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
# Non-blocking flock drops overlapping clicks during an active transition instead of queueing lag.
exec 9>"$POPUP_LOCK"
if [ "$TARGET" = "ensure-daemon" ]; then
  flock -w 2 9 || exit 0
  ensure_eww_daemon false
  exit $?
fi

flock -n 9 || exit 0

# Generation guard for passive click-outside watcher close requests
if [ "$TARGET" = "close" ] && [ -n "$REQ_GEN" ]; then
  cur_gen="$(read_gen)"
  if [ "$REQ_GEN" != "$cur_gen" ]; then
    exit 0
  fi
fi

# 120ms burst debounce for rapid popup toggle clicks (never delays explicit close)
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

# Single IPC query checks daemon health and fetches currently open windows together.
# If daemon times out or hangs, auto-heal by resetting .eww-wrapped + listeners cleanly.
active_out=""
if ! active_out="$(eww_ipc active-windows 2>/dev/null)"; then
  ensure_eww_daemon true || exit 1
  active_out="$(eww_ipc active-windows 2>/dev/null || true)"
fi

open_popups=()
target_is_open=false
if [ -n "$active_out" ]; then
  while IFS= read -r line; do
    win_name="${line%%:*}"
    for p in "${POPUPS[@]}"; do
      if [ "$win_name" = "$p" ]; then
        open_popups+=("$p")
        [ "$p" = "$TARGET" ] && target_is_open=true
        break
      fi
    done
  done <<< "$active_out"
fi

close_open_popups() {
  if [ "${#open_popups[@]}" -gt 0 ]; then
    eww_ipc close "${open_popups[@]}" >/dev/null 2>&1 || true
  fi
}

if [ "$TARGET" = "close" ] || [ "$target_is_open" = true ]; then
  bump_gen >/dev/null
  stop_clickout_watch
  rm -f "$OPEN_WIN_FILE"
  disable_all_polls
  close_open_popups
  exit 0
fi

# Open or switch to TARGET
new_gen="$(bump_gen)"
stop_clickout_watch
close_open_popups
printf '%s\n' "$TARGET" > "$OPEN_WIN_FILE"

if ! apply_target_vars "$TARGET" "$SUBPAGE" || ! open_positioned "$TARGET" "$SUBPAGE"; then
  # Auto-heal if Eww daemon froze mid-transition: clean restart and open requested popup
  if ensure_eww_daemon true; then
    printf '%s\n' "$TARGET" > "$OPEN_WIN_FILE"
    apply_target_vars "$TARGET" "$SUBPAGE" || true
    if open_positioned "$TARGET" "$SUBPAGE"; then
      start_clickout_watch "$new_gen"
      exit 0
    fi
  fi
  rm -f "$OPEN_WIN_FILE"
  disable_all_polls
  exit 1
fi

start_clickout_watch "$new_gen"
