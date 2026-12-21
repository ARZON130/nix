#!/usr/bin/env bash
# Singleton launcher for floating KDE Connect Phone Drop Zone (GTK3).
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOCK_FILE="/tmp/arzon-wl-dropzone.lock"
LOG_FILE="/tmp/arzon-phone-dropzone.log"
DROPZONE_PY="$SCRIPT_DIR/phone-dropzone.py"

exec 9>"$LOCK_FILE"
if ! flock -n 9; then
  if command -v hyprctl >/dev/null 2>&1; then
    addr="$(timeout 1 hyprctl -j clients 2>/dev/null | jq -r 'map(select(.class == "ArzonPhoneDropZone" or .initialClass == "ArzonPhoneDropZone"))[0].address // empty' 2>/dev/null || true)"
    [ -n "$addr" ] && timeout 1 hyprctl dispatch focuswindow "address:${addr}" >/dev/null 2>&1 || true
  fi
  exit 0
fi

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

if command -v arzon-python-gtk3 >/dev/null 2>&1; then
  arzon-python-gtk3 "$DROPZONE_PY" >> "$LOG_FILE" 2>&1
  exit $?
fi

notify-send -u normal -a "Phone Drop Zone" "Phone Drop Zone" "arzon-python-gtk3 not found." 2>/dev/null || true
exit 1
