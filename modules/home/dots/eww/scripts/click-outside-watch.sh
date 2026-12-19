#!/usr/bin/env bash
# Passive click-outside watcher for Eww popups using XInput2 raw pointer events.
# Avoids fullscreen closer windows or X11 pointer/keyboard grabs so clicks never jam.
# Strictly singleton via non-blocking flock, verifies active Eww popups with timeout 1,
# and explicitly terminates its xinput test-xi2 child via trap on exit.
set -u
export LC_NUMERIC=C
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

# === Configuration ===
EWW_CFG="$HOME/.config/eww"
LOCK_FILE="/tmp/arzon-clickout.lock"
PID_FILE="/tmp/arzon-clickout.pid"
XINPUT_PID_FILE="/tmp/arzon-xinput.pid"
GEN_FILE="/tmp/arzon-popup.gen"
BAR_HEIGHT=48
GRACE_MS=180

MY_GEN="${1:-}"
if [ -z "$MY_GEN" ] && [ -r "$GEN_FILE" ]; then
  IFS= read -r MY_GEN < "$GEN_FILE"
fi

command -v xinput >/dev/null 2>&1 || exit 0

# === Strict Singleton Lock ===
if command -v flock >/dev/null 2>&1; then
  exec 9>"$LOCK_FILE"
  flock -n 9 || exit 0
fi

PY_PID=""

cleanup() {
  trap - EXIT TERM INT HUP PIPE
  local xpid=""
  if [ -r "$XINPUT_PID_FILE" ]; then
    IFS= read -r xpid < "$XINPUT_PID_FILE" || true
    if [ -n "$xpid" ]; then
      kill -TERM "$xpid" 2>/dev/null || true
      kill -9 "$xpid" 2>/dev/null || true
    fi
    rm -f "$XINPUT_PID_FILE" 2>/dev/null || true
  fi
  if [ -n "${PY_PID:-}" ]; then
    pkill -TERM -P "$PY_PID" 2>/dev/null || true
    kill -TERM "$PY_PID" 2>/dev/null || true
    kill -9 "$PY_PID" 2>/dev/null || true
  fi
  pkill -TERM -P "$$" 2>/dev/null || true
  if [ -r "$PID_FILE" ] && [ "$(cat "$PID_FILE" 2>/dev/null || true)" = "$$" ]; then
    rm -f "$PID_FILE" 2>/dev/null || true
  fi
  exec 9>&- 2>/dev/null || true
}

trap 'cleanup' EXIT
trap 'cleanup; exit 0' TERM INT HUP PIPE

printf '%s\n' "$$" > "$PID_FILE"

# Abort immediately if generation already moved on or no arzon-* popup is active
if [ -n "$MY_GEN" ] && [ -r "$GEN_FILE" ]; then
  cur_gen=""
  IFS= read -r cur_gen < "$GEN_FILE" || true
  [ "$cur_gen" != "$MY_GEN" ] && exit 0
fi

if ! timeout 1 eww -c "$EWW_CFG" active-windows 2>/dev/null 9>&- | grep -q '^arzon-'; then
  exit 0
fi

# === Locate Python & libX11 from Nix Store ===
PY_BIN=""
LIBX11=""
for p in /nix/store/*-python3-3.*/bin/python3; do
  if [ -x "$p" ]; then PY_BIN="$p"; break; fi
done
for p in /nix/store/*-libX11-*/lib/libX11.so.6 /nix/store/*-libx11-*/lib/libX11.so.6; do
  if [ -r "$p" ]; then LIBX11="$p"; break; fi
done
[ -n "$PY_BIN" ] && [ -n "$LIBX11" ] || exit 0

# Run Python watcher with lock FD 9 closed so xinput/child spawns never inherit the lock
"$PY_BIN" - "$LIBX11" "$BAR_HEIGHT" "$GRACE_MS" "$MY_GEN" "$GEN_FILE" "$XINPUT_PID_FILE" "$EWW_CFG" "$EWW_CFG/scripts/popup-toggle.sh" 9>&- <<'PY' &
import atexit
import ctypes
import os
import select
import shutil
import signal
import subprocess
import sys
import time

lib_path = sys.argv[1]
bar_h = int(sys.argv[2])
grace_s = int(sys.argv[3]) / 1000.0
my_gen = sys.argv[4].strip()
gen_file = sys.argv[5]
xinput_pid_file = sys.argv[6]
eww_cfg = sys.argv[7]
popup_toggle = sys.argv[8]

xinput_proc = None
dpy = None


def read_file_str(path):
    try:
        with open(path, "r", encoding="utf-8") as fh:
            return fh.read().strip()
    except OSError:
        return ""


def write_pid(path, pid):
    try:
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(f"{pid}\n")
    except OSError:
        pass


def remove_pid_if_matches(path, pid):
    if read_file_str(path) == str(pid):
        try:
            os.unlink(path)
        except OSError:
            pass


def has_active_arzon_window():
    try:
        res = subprocess.run(
            ["timeout", "1", "eww", "-c", eww_cfg, "active-windows"],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=1.5,
            close_fds=True,
        )
        if res.returncode != 0:
            return False
        for ln in res.stdout.splitlines():
            if ln.startswith("arzon-"):
                return True
        return False
    except Exception:
        return False


def cleanup(*_args):
    global xinput_proc, dpy
    if xinput_proc is not None:
        xp = xinput_proc
        xinput_proc = None
        try:
            if xp.poll() is None:
                xp.terminate()
                try:
                    xp.wait(timeout=0.15)
                except subprocess.TimeoutExpired:
                    xp.kill()
        except Exception:
            pass
        remove_pid_if_matches(xinput_pid_file, xp.pid)
    if dpy is not None:
        d = dpy
        dpy = None
        try:
            x11.XCloseDisplay(d)
        except Exception:
            pass


def handle_signal(_signum, _frame):
    cleanup()
    os._exit(0)


signal.signal(signal.SIGTERM, handle_signal)
signal.signal(signal.SIGINT, handle_signal)
signal.signal(signal.SIGHUP, handle_signal)
atexit.register(cleanup)

if my_gen and read_file_str(gen_file) != my_gen:
    sys.exit(0)


class XWindowAttributes(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_int),
        ("y", ctypes.c_int),
        ("width", ctypes.c_int),
        ("height", ctypes.c_int),
        ("border_width", ctypes.c_int),
        ("depth", ctypes.c_int),
        ("visual", ctypes.c_void_p),
        ("root", ctypes.c_ulong),
        ("c_class", ctypes.c_int),
        ("bit_gravity", ctypes.c_int),
        ("win_gravity", ctypes.c_int),
        ("backing_store", ctypes.c_int),
        ("backing_planes", ctypes.c_ulong),
        ("backing_pixel", ctypes.c_ulong),
        ("save_under", ctypes.c_int),
        ("colormap", ctypes.c_ulong),
        ("map_installed", ctypes.c_int),
        ("map_state", ctypes.c_int),
        ("all_event_masks", ctypes.c_long),
        ("your_event_mask", ctypes.c_long),
        ("do_not_propagate_mask", ctypes.c_long),
        ("override_redirect", ctypes.c_int),
        ("screen", ctypes.c_void_p),
    ]


x11 = ctypes.CDLL(lib_path)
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
x11.XQueryTree.argtypes = [
    ctypes.c_void_p, ctypes.c_ulong,
    ctypes.POINTER(ctypes.c_ulong), ctypes.POINTER(ctypes.c_ulong),
    ctypes.POINTER(ctypes.POINTER(ctypes.c_ulong)), ctypes.POINTER(ctypes.c_uint),
]
x11.XQueryTree.restype = ctypes.c_int
x11.XGetWindowAttributes.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.POINTER(XWindowAttributes)]
x11.XGetWindowAttributes.restype = ctypes.c_int
x11.XFetchName.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.POINTER(ctypes.c_char_p)]
x11.XFetchName.restype = ctypes.c_int
x11.XTranslateCoordinates.argtypes = [
    ctypes.c_void_p, ctypes.c_ulong, ctypes.c_ulong,
    ctypes.c_int, ctypes.c_int,
    ctypes.POINTER(ctypes.c_int), ctypes.POINTER(ctypes.c_int),
    ctypes.POINTER(ctypes.c_ulong),
]
x11.XTranslateCoordinates.restype = ctypes.c_int
x11.XFree.argtypes = [ctypes.c_void_p]
x11.XCloseDisplay.argtypes = [ctypes.c_void_p]

# Ignore BadWindow X11 errors if a cached popup window closes asynchronously
ERR_HANDLER = ctypes.CFUNCTYPE(ctypes.c_int, ctypes.c_void_p, ctypes.c_void_p)
_err_cb = ERR_HANDLER(lambda _d, _e: 0)
x11.XSetErrorHandler.argtypes = [ERR_HANDLER]
x11.XSetErrorHandler(_err_cb)

dpy = x11.XOpenDisplay(None)
if not dpy:
    sys.exit(0)
root = x11.XDefaultRootWindow(dpy)


def get_window_rect(wid):
    attr = XWindowAttributes()
    if not x11.XGetWindowAttributes(dpy, wid, ctypes.byref(attr)):
        return None
    if attr.map_state != 2 or attr.width <= 0 or attr.height <= 0:
        return None
    tx, ty = ctypes.c_int(0), ctypes.c_int(0)
    child_ret = ctypes.c_ulong()
    if x11.XTranslateCoordinates(dpy, wid, root, 0, 0, ctypes.byref(tx), ctypes.byref(ty), ctypes.byref(child_ret)):
        x0, y0 = tx.value, ty.value
    else:
        x0, y0 = attr.x, attr.y
    return (x0, y0, x0 + attr.width, y0 + attr.height)


def scan_arzon_popups():
    """Find viewable Eww - arzon-* top-level windows once and return [(wid, rect), ...]."""
    root_out, parent_out = ctypes.c_ulong(), ctypes.c_ulong()
    children = ctypes.POINTER(ctypes.c_ulong)()
    nchildren = ctypes.c_uint(0)
    found = []
    if x11.XQueryTree(dpy, root, ctypes.byref(root_out), ctypes.byref(parent_out),
                      ctypes.byref(children), ctypes.byref(nchildren)):
        for i in range(nchildren.value):
            wid = children[i]
            attr = XWindowAttributes()
            if not x11.XGetWindowAttributes(dpy, wid, ctypes.byref(attr)):
                continue
            if attr.map_state != 2:
                continue
            name_ptr = ctypes.c_char_p()
            title = ""
            if x11.XFetchName(dpy, wid, ctypes.byref(name_ptr)) and name_ptr.value:
                try:
                    title = name_ptr.value.decode("utf-8", errors="ignore")
                finally:
                    x11.XFree(name_ptr)
            if not title.startswith("Eww - arzon-"):
                continue
            rect = get_window_rect(wid)
            if rect:
                found.append((wid, rect))
        if children:
            x11.XFree(children)
    return found


def query_pointer():
    r_ret, c_ret = ctypes.c_ulong(), ctypes.c_ulong()
    cx, cy, wx, wy = ctypes.c_int(), ctypes.c_int(), ctypes.c_int(), ctypes.c_int()
    mask = ctypes.c_uint()
    if x11.XQueryPointer(dpy, root, ctypes.byref(r_ret), ctypes.byref(c_ret),
                         ctypes.byref(cx), ctypes.byref(cy), ctypes.byref(wx), ctypes.byref(wy), ctypes.byref(mask)):
        return cx.value, cy.value
    return None


# Start passive XInput2 raw pointer stream (no X11 grab)
stdbuf_bin = shutil.which("stdbuf")
cmd = [stdbuf_bin, "-oL", "xinput", "test-xi2", "--root"] if stdbuf_bin else ["xinput", "test-xi2", "--root"]
xinput_proc = subprocess.Popen(
    cmd,
    stdin=subprocess.DEVNULL,
    stdout=subprocess.PIPE,
    stderr=subprocess.DEVNULL,
    text=True,
    bufsize=1,
    close_fds=True,
)
write_pid(xinput_pid_file, xinput_proc.pid)

# Cache popup window ID and initial geometry right after it maps
cached_popups = []
for _ in range(12):
    if my_gen and read_file_str(gen_file) != my_gen:
        sys.exit(0)
    cached_popups = scan_arzon_popups()
    if cached_popups:
        break
    time.sleep(0.02)

start_t = time.monotonic()
last_click_t = 0.0
in_raw_press = False
xinput_fd = xinput_proc.stdout.fileno()

while True:
    ready, _, _ = select.select([xinput_fd], [], [], 2.0)
    if not ready:
        # Watchdog tick: exit cleanly if generation changed or no arzon-* popup remains open
        if my_gen and read_file_str(gen_file) != my_gen:
            sys.exit(0)
        if not has_active_arzon_window():
            sys.exit(0)
        continue

    line = xinput_proc.stdout.readline()
    if not line:
        break

    if "(RawButtonPress)" in line:
        in_raw_press = True
        continue
    if line.startswith("EVENT type "):
        in_raw_press = False
        continue
    if in_raw_press and ("detail: 1" in line or "detail: 2" in line or "detail: 3" in line):
        in_raw_press = False
        now = time.monotonic()
        if (now - start_t) < grace_s or (now - last_click_t) < 0.06:
            continue
        last_click_t = now

        # Generation check: never close a newer popup
        if my_gen and read_file_str(gen_file) != my_gen:
            sys.exit(0)

        pos = query_pointer()
        if pos is None:
            continue
        px, py = pos

        # Ignore clicks on top Polybar strip so bar toggles never race
        if py <= bar_h:
            continue

        # Fast path: refresh geometry of cached window ID(s) via XGetWindowAttributes (~0.05ms)
        live_popups = []
        for wid, _old_rect in cached_popups:
            rect = get_window_rect(wid)
            if rect:
                live_popups.append((wid, rect))

        # Re-scan only if cached window vanished or wasn't mapped yet at startup
        if not live_popups:
            live_popups = scan_arzon_popups()
        cached_popups = live_popups

        if not cached_popups:
            if not has_active_arzon_window():
                sys.exit(0)
            continue

        inside = any(x0 <= px <= x1 and y0 <= py <= y1 for _wid, (x0, y0, x1, y1) in cached_popups)
        if not inside:
            if my_gen and read_file_str(gen_file) != my_gen:
                sys.exit(0)
            if not has_active_arzon_window():
                sys.exit(0)
            close_cmd = [popup_toggle, "close"]
            if my_gen:
                close_cmd.extend(["--gen", my_gen])
            subprocess.Popen(
                close_cmd,
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                start_new_session=True,
                close_fds=True,
            )
            sys.exit(0)
PY
PY_PID=$!
wait "$PY_PID" 2>/dev/null || true
