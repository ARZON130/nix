#!/usr/bin/env bash
# Singleton launcher for Arzon Bar Studio (GTK3 Drag & Drop Polybar layout editor).
# Ensures valid GI_TYPELIB_PATH for GTK3/Pango/GLib on NixOS 26.05 (even before rebuild),
# focuses an existing instance on duplicate clicks, and logs startup failures.
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

LOCK_FILE="/tmp/arzon-bar-studio.lock"
LOG_FILE="/tmp/arzon-bar-studio.log"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STUDIO_PY="$SCRIPT_DIR/bar-studio.py"

exec 9>"$LOCK_FILE"
if ! flock -n 9; then
  if command -v xdotool >/dev/null 2>&1; then
    wid="$(timeout 1 xdotool search --class "ArzonBarStudio" 2>/dev/null | tail -n 1 || true)"
    [ -n "$wid" ] && timeout 1 xdotool windowactivate "$wid" >/dev/null 2>&1 || true
  fi
  exit 0
fi

# Ensure floating centered bspwm rule is active even before next login
if command -v bspc >/dev/null 2>&1; then
  timeout 2 bspc rule -l 2>/dev/null | grep -q "ArzonBarStudio" || \
    timeout 2 bspc rule -a ArzonBarStudio state=floating center=on focus=on 2>/dev/null || true
fi

# Build complete GI_TYPELIB_PATH covering lib/out outputs (prevents Pango/GLib -bin mismatch)
EXTRA_GI=""
add_gi_dir() {
  local d="$1"
  [ -d "$d" ] || return 0
  case ":${EXTRA_GI}:" in
    *":${d}:"*) return 0 ;;
  esac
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

if [ -n "$EXTRA_GI" ]; then
  export GI_TYPELIB_PATH="${EXTRA_GI}${GI_TYPELIB_PATH:+:${GI_TYPELIB_PATH}}"
fi

run_studio() {
  local rc=0
  "$@" "$STUDIO_PY" || rc=$?
  if [ "$rc" -ne 0 ]; then
    printf '[%s] bar-studio exited with code %s (cmd: %s)\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$rc" "$1" >> "$LOG_FILE"
    command -v notify-send >/dev/null 2>&1 && \
      timeout 2 notify-send -u normal -a "Arzon Bar Studio" "Bar Studio Error" "Startup failed (see /tmp/arzon-bar-studio.log)" 2>/dev/null || true
  fi
  return "$rc"
}

if command -v arzon-python-gtk3 >/dev/null 2>&1; then
  run_studio arzon-python-gtk3
  exit $?
fi

# Fallback: locate Python 3 + PyGObject3 from /nix/store
PY_BIN=""
PY_SITE=""

for p in /nix/store/*-python3-3.13.*-env/bin/python3 /nix/store/*-python3-3.13.*/bin/python3 /nix/store/*-python3-3.*/bin/python3; do
  if [ -x "$p" ]; then
    if "$p" -c "import gi" >/dev/null 2>&1; then
      PY_BIN="$p"
      break
    fi
  fi
done

if [ -n "$PY_BIN" ] && [ -n "${GI_TYPELIB_PATH:-}" ]; then
  run_studio "$PY_BIN"
  exit $?
fi

for p in /nix/store/*-python3-3.13.*/bin/python3 /nix/store/*-python3-3.*/bin/python3; do
  if [ -x "$p" ]; then PY_BIN="$p"; break; fi
done

for d in /nix/store/*-python3.13-pygobject-*/lib/python3.13/site-packages /nix/store/*-python3.*-pygobject-*/lib/python3.*/site-packages; do
  if [ -d "$d/gi" ]; then PY_SITE="$d"; break; fi
done

if [ -n "$PY_BIN" ] && [ -n "$PY_SITE" ] && [ -n "${GI_TYPELIB_PATH:-}" ]; then
  export PYTHONPATH="${PY_SITE}${PYTHONPATH:+:${PYTHONPATH}}"
  run_studio "$PY_BIN"
  exit $?
fi

printf '[%s] Missing Python3/PyGObject3/GTK3 typelibs\n' "$(date '+%Y-%m-%d %H:%M:%S')" >> "$LOG_FILE"
command -v notify-send >/dev/null 2>&1 && \
  timeout 2 notify-send -u normal -a "Arzon Bar Studio" "Arzon Bar Studio" "Run nixos-rebuild switch to install arzon-python-gtk3 (Python3 + GTK3)." 2>/dev/null || true
exit 1
