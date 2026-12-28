#!/usr/bin/env bash
# Hyprland shell launcher & IPC router for Arzon Quickshell.
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

QS_CFG="$HOME/.config/quickshell"
[ -d "$QS_CFG" ] || QS_CFG="$HOME/arzon130/modules/home/dots/quickshell"
QS_SCRIPTS="$QS_CFG/scripts"

qs_call() {
  local target="$1" method="$2"
  shift 2 || true
  if command -v quickshell >/dev/null 2>&1; then
    timeout 2 quickshell ipc -p "$QS_CFG" call "$target" "$method" "$@" >/dev/null 2>&1
    return $?
  fi
  return 1
}

spawn_detached() {
  if command -v setsid >/dev/null 2>&1; then
    setsid -f "$@" </dev/null >/dev/null 2>&1
  else
    nohup "$@" </dev/null >/dev/null 2>&1 &
  fi
}

cmd="${1:-}"
shift || true

case "$cmd" in
  start)
    STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
    CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/arzon"
    if [ -x "$QS_SCRIPTS/apply-palette.sh" ] && {
      [ ! -s "$CACHE_DIR/matugen.json" ] ||
      [ ! -s "$STATE_DIR/alacritty-theme.toml" ] ||
      [ ! -s "$STATE_DIR/hyprlock-colors.conf" ] ||
      [ ! -s "$STATE_DIR/rofi-colors.rasi" ];
    }; then
      spawn_detached "$QS_SCRIPTS/apply-palette.sh" --no-folders
    fi
    if command -v quickshell >/dev/null 2>&1; then
      spawn_detached quickshell -p "$QS_CFG"
    fi
    ;;

  close)
    qs_call shell closeAll || true
    ;;

  settings|hub)
    qs_call hub toggle || true
    ;;

  control)
    qs_call controlcentre toggle || true
    ;;

  audio|mixer)
    qs_call audio toggle || true
    ;;

  audio-cycle)
    if qs_call audio cycle; then
      exit 0
    fi
    exec "$QS_SCRIPTS/audio-ctl.sh" next-sink
    ;;

  media|music)
    qs_call media toggle || true
    ;;

  clock|calendar)
    qs_call clock toggle || true
    ;;

  notif|notifications)
    qs_call notif toggle || true
    ;;

  notif-act)
    qs_call notif act || true
    ;;

  notif-clear)
    qs_call notif clear || true
    ;;

  notif-dnd)
    qs_call notif toggleDnd || true
    ;;

  osd-vol-up)
    qs_call osd volUp || true
    ;;

  osd-vol-down)
    qs_call osd volDown || true
    ;;

  osd-vol-mute)
    qs_call osd volMute || true
    ;;

  osd-mic-mute)
    qs_call osd micMute || true
    ;;

  osd-bright-up)
    qs_call osd brightUp || true
    ;;

  osd-bright-down)
    qs_call osd brightDown || true
    ;;

  osd-caps)
    qs_call osd caps || true
    ;;

  osd-num)
    qs_call osd numlock || true
    ;;

  stay-awake)
    qs_call idle toggleStayAwake || true
    ;;

  bluetooth)
    qs_call controlcentre openPage bluetooth || true
    ;;

  power)
    qs_call power toggle || true
    ;;

  themes)
    qs_call hub openPage appearance || true
    ;;

  workspaces|overview)
    qs_call workspaces toggle || true
    ;;

  hyprspace)
    if qs_call workspaces toggleHyprspace; then
      exit 0
    fi
    if command -v hyprctl >/dev/null 2>&1; then
      hyprctl dispatch overview:toggle >/dev/null 2>&1 || true
    fi
    ;;

  bar-style)
    qs_call bar cycleStyle || true
    ;;

  wallpaper)
    qs_call wallpaper toggle || true
    ;;

  clipboard)
    if qs_call clipboard toggle; then
      exit 0
    fi
    exec "$QS_SCRIPTS/clipboard-picker.sh"
    ;;

  keybinds|cheatsheet)
    qs_call keybinds toggle || true
    ;;

  windows|switcher)
    qs_call windows toggle || true
    ;;

  colorpicker|pick)
    if qs_call colorpicker pick; then
      exit 0
    fi
    if command -v hyprpicker >/dev/null 2>&1; then
      exec hyprpicker -a
    fi
    ;;

  launcher)
    if qs_call launcher toggle; then
      exit 0
    fi
    exec rofi -show drun -theme "$HOME/.config/rofi/launcher.rasi"
    ;;

  screenshot-menu|shot)
    qs_call shot open || true
    ;;

  screenshot-smart)
    if qs_call shot open; then
      exit 0
    fi
    exec "$QS_SCRIPTS/screenshot.sh" smart
    ;;

  screenshot-instant)
    if qs_call shot instant; then
      exit 0
    fi
    exec "$QS_SCRIPTS/screenshot.sh" screen
    ;;

  pin-tracing)
    qs_call pin toggleTracing || true
    ;;

  pin-hide)
    qs_call pin toggleHide || true
    ;;

  pin-close)
    qs_call pin closeAll || true
    ;;

  edit|edit-widgets)
    qs_call edit toggle || true
    ;;

  huion)
    exec "$QS_SCRIPTS/huion-ctl.sh" "$@"
    ;;

  dropzone)
    qs_call kdeconnect dropzone || true
    ;;

  kdeconnect|send-file)
    if qs_call kdeconnect toggle; then
      exit 0
    fi
    exec "$QS_SCRIPTS/kdeconnect-share.sh" "$@"
    ;;

  lock)
    if qs_call lock lock; then
      exit 0
    fi
    exec hyprlock
    ;;

  reload)
    pkill -x quickshell 2>/dev/null || pkill -x ".quickshell-wra" 2>/dev/null || true
    sleep 0.2
    if command -v quickshell >/dev/null 2>&1; then
      spawn_detached quickshell -p "$QS_CFG"
    fi
    ;;
esac
