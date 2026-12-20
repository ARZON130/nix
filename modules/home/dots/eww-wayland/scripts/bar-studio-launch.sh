#!/usr/bin/env bash
# Wayland/Hyprland singleton launcher for Arzon Bar Studio (reuses ~/.config/eww/scripts/bar-studio.py).
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOCK_FILE="/tmp/arzon-wl-bar-studio.lock"
LOG_FILE="/tmp/arzon-bar-studio.log"
STUDIO_PY="$SCRIPT_DIR/bar-studio.py"

exec 9>"$LOCK_FILE"
if ! flock -n 9; then
  if command -v hyprctl >/dev/null 2>&1; then
    addr="$(timeout 1 hyprctl -j clients 2>/dev/null | jq -r 'map(select(.class == "ArzonBarStudio" or .initialClass == "ArzonBarStudio"))[0].address // empty' 2>/dev/null || true)"
    [ -n "$addr" ] && timeout 1 hyprctl dispatch focuswindow "address:${addr}" >/dev/null 2>&1 || true
  fi
  exit 0
fi

# Build complete GI_TYPELIB_PATH covering lib/out outputs on NixOS
EXTRA_GI=""
add_gi_dir() {
  local d="$1"
  [ -d "$d" ] || return 0
  case ":${EXTRA_GI}:" in *":${d}:"*) return 0 ;; esac
  if compgen -G "$d/*.typelib" >/dev/null 2>&1; then
    EXTRA_GI="${EXTRA_GI:+${EXTRA_GI}:}${d}"
  fi
}

add_gi_dir "/run/current-system/sw/lib/girepository-1.0"
add_gi_dir "/etc/profiles/per-user/$USER/lib/girepository-1.0"
for g in \
  /nix/store/*-gtk+3-*/lib/girepository-1.0 \
  /nix/store/*-pango-*/lib/girepository-1.0 \
  /nix/store/*-glib-*/lib/girepository-1.0 \
  /nix/store/*-gdk-pixbuf-*/lib/girepository-1.0 \
  /nix/store/*-harfbuzz-*/lib/girepository-1.0 \
  /nix/store/*-at-spi2-core-*/lib/girepository-1.0 \
  /nix/store/*-gobject-introspection-*/lib/girepository-1.0; do
  add_gi_dir "$g"
done
[ -n "$EXTRA_GI" ] && export GI_TYPELIB_PATH="${EXTRA_GI}${GI_TYPELIB_PATH:+:${GI_TYPELIB_PATH}}"

run_studio() {
  local rc=0
  "$@" "$STUDIO_PY" || rc=$?
  if [ "$rc" -ne 0 ]; then
    printf '[%s] bar-studio exited with code %s (cmd: %s)\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$rc" "$1" >> "$LOG_FILE"
    notify-send -u normal -a "Arzon Bar Studio" "Bar Studio Error" "Startup failed (see /tmp/arzon-bar-studio.log)" 2>/dev/null || true
  fi
  return "$rc"
}

if command -v arzon-python-gtk3 >/dev/null 2>&1; then
  run_studio arzon-python-gtk3
  exit $?
fi

printf '[%s] Missing arzon-python-gtk3\n' "$(date '+%Y-%m-%d %H:%M:%S')" >> "$LOG_FILE"
notify-send -u normal -a "Arzon Bar Studio" "Arzon Bar Studio" "arzon-python-gtk3 not found." 2>/dev/null || true
exit 1
