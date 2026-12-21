#!/usr/bin/env python3
"""Phone Drop Zone: Floating pinned GTK3 drag-and-drop sender for KDE Connect.

Accepts dropped files (text/uri-list) and text/URLs (text/plain / UTF8_STRING)
and sends them immediately to the connected phone via kdeconnect-cli, using
live Arzon theme colors from ~/.local/state/arzon/theme.scss.
"""

import os
import re
import subprocess
import threading
import urllib.parse

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, GLib, Gtk  # noqa: E402

STATE_DIR = os.path.join(
    os.environ.get("XDG_STATE_HOME", os.path.expanduser("~/.local/state")),
    "arzon",
)
THEME_SCSS = os.path.join(STATE_DIR, "theme.scss")

TARGET_URI = 1
TARGET_TEXT = 2
DROP_TARGETS = [
    Gtk.TargetEntry.new("text/uri-list", 0, TARGET_URI),
    Gtk.TargetEntry.new("UTF8_STRING", 0, TARGET_TEXT),
    Gtk.TargetEntry.new("text/plain", 0, TARGET_TEXT),
]


def parse_theme_scss():
    tokens = {
        "$arzon-bg": "rgba(10, 10, 11, 0.94)",
        "$arzon-surface": "rgba(22, 21, 22, 0.92)",
        "$arzon-surface-hover": "rgba(38, 36, 36, 0.96)",
        "$arzon-border": "rgba(215, 207, 197, 0.22)",
        "$arzon-border-soft": "rgba(215, 207, 197, 0.12)",
        "$arzon-fg": "#d7cfc5",
        "$arzon-muted": "#9b948b",
        "$arzon-accent": "#ded6cc",
        "$arzon-accent-fg": "#111111",
        "$arzon-accent-tint": "rgba(222, 214, 204, 0.18)",
        "$arzon-accent-border": "rgba(222, 214, 204, 0.55)",
        "$arzon-green": "#98b88a",
        "$arzon-alert": "#e2342a",
        "$arzon-font": '"JetBrainsMono Nerd Font"',
        "$arzon-radius": "14px",
        "$arzon-tile-radius": "10px",
        "$arzon-inner-radius": "8px",
    }
    try:
        with open(THEME_SCSS, "r", encoding="utf-8") as fh:
            raw = fh.read()
        for key, val in re.findall(r"(\$[\w-]+)\s*:\s*([^;]+);", raw):
            tokens[key.strip()] = val.strip()
    except OSError:
        pass
    return tokens


def build_css(t):
    return f"""
    window.drop-win {{
      background-color: {t["$arzon-bg"]};
      color: {t["$arzon-fg"]};
      font-family: {t["$arzon-font"]}, "JetBrainsMono Nerd Font", monospace;
    }}
    .drop-root {{
      padding: 14px 16px;
      border: 1px solid {t["$arzon-border"]};
    }}
    .drop-title {{
      font-size: 13px;
      font-weight: 700;
      color: {t["$arzon-fg"]};
    }}
    .drop-sub {{
      font-size: 10px;
      color: {t["$arzon-muted"]};
    }}
    .drop-area {{
      background-color: {t["$arzon-surface"]};
      border: 2px dashed {t["$arzon-border"]};
      border-radius: {t["$arzon-tile-radius"]};
      padding: 18px 14px;
    }}
    .drop-area.drag-hover {{
      border-color: {t["$arzon-accent"]};
      background-color: {t["$arzon-accent-tint"]};
    }}
    .drop-icon {{
      font-family: "JetBrainsMono Nerd Font", monospace;
      font-size: 26px;
      color: {t["$arzon-accent"]};
    }}
    .drop-hint {{
      font-size: 11.5px;
      font-weight: 700;
      color: {t["$arzon-fg"]};
    }}
    .drop-status {{
      font-size: 10px;
      color: {t["$arzon-muted"]};
    }}
    .drop-status.ok {{
      color: {t["$arzon-green"]};
      font-weight: 700;
    }}
    .drop-status.err {{
      color: {t["$arzon-alert"]};
      font-weight: 700;
    }}
    button.drop-btn {{
      background-image: none;
      background-color: {t["$arzon-surface"]};
      border: 1px solid {t["$arzon-border"]};
      border-radius: {t["$arzon-inner-radius"]};
      padding: 5px 10px;
      color: {t["$arzon-fg"]};
      font-size: 10.5px;
      font-weight: 600;
    }}
    button.drop-btn:hover {{
      background-color: {t["$arzon-surface-hover"]};
      border-color: {t["$arzon-accent-border"]};
    }}
    button.drop-close {{
      background-image: none;
      background-color: {t["$arzon-surface"]};
      border: 1px solid {t["$arzon-border-soft"]};
      border-radius: {t["$arzon-inner-radius"]};
      min-width: 24px;
      min-height: 24px;
      padding: 0 6px;
      color: {t["$arzon-muted"]};
      font-size: 13px;
      font-weight: 700;
    }}
    button.drop-close:hover {{
      background-color: rgba(226, 52, 42, 0.22);
      border-color: {t["$arzon-alert"]};
      color: {t["$arzon-alert"]};
    }}
    """


def get_connected_device():
    try:
        dev_id = subprocess.check_output(
            ["kdeconnect-cli", "-a", "--id-only"],
            stderr=subprocess.DEVNULL,
            timeout=2,
            text=True,
        ).strip().splitlines()
        if not dev_id:
            return None, None
        dev_name = subprocess.check_output(
            ["kdeconnect-cli", "-a", "--name-only"],
            stderr=subprocess.DEVNULL,
            timeout=2,
            text=True,
        ).strip().splitlines()
        return dev_id[0].strip(), (dev_name[0].strip() if dev_name else "Phone")
    except (OSError, subprocess.SubprocessError):
        return None, None


def notify(title, body, urgency="low"):
    try:
        subprocess.Popen(
            ["notify-send", "-u", urgency, "-a", "KDE Connect", title, body],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
    except OSError:
        pass


def decode_uri_list(raw):
    paths = []
    for line in raw.splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("file://"):
            parsed = urllib.parse.urlparse(line)
            path = urllib.parse.unquote(parsed.path)
            if os.path.exists(path):
                paths.append(path)
        elif os.path.exists(line):
            paths.append(line)
    return paths


class PhoneDropZoneWindow(Gtk.Window):
    def __init__(self):
        super().__init__(title="Phone Drop Zone")
        self.set_wmclass("ArzonPhoneDropZone", "ArzonPhoneDropZone")
        self.set_role("arzon-phone-dropzone")
        self.set_default_size(320, 220)
        self.set_resizable(False)
        self.set_keep_above(True)
        self.set_accept_focus(True)
        self.get_style_context().add_class("drop-win")

        self.theme = parse_theme_scss()
        provider = Gtk.CssProvider()
        provider.load_from_data(build_css(self.theme).encode("utf-8"))
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(),
            provider,
            Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION,
        )

        self._build_ui()
        self._refresh_device()

        self.connect("destroy", Gtk.main_quit)
        self.connect("key-press-event", self._on_key_press)

    def _build_ui(self):
        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        root.get_style_context().add_class("drop-root")
        self.add(root)

        hdr = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        tbox = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=1)
        title = Gtk.Label(label="󰄜  Phone Drop Zone", xalign=0.0)
        title.get_style_context().add_class("drop-title")
        self.dev_lbl = Gtk.Label(label="Checking KDE Connect...", xalign=0.0)
        self.dev_lbl.get_style_context().add_class("drop-sub")
        tbox.pack_start(title, False, False, 0)
        tbox.pack_start(self.dev_lbl, False, False, 0)
        hdr.pack_start(tbox, True, True, 0)

        close_btn = Gtk.Button(label="×")
        close_btn.get_style_context().add_class("drop-close")
        close_btn.connect("clicked", lambda *_: self.close())
        hdr.pack_end(close_btn, False, False, 0)
        root.pack_start(hdr, False, False, 0)

        # Drag-and-drop target area
        self.drop_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        self.drop_box.get_style_context().add_class("drop-area")
        self.drop_box.set_vexpand(True)
        self.drop_box.set_valign(Gtk.Align.FILL)

        icon = Gtk.Label(label="󰕒")
        icon.get_style_context().add_class("drop-icon")
        hint = Gtk.Label(label="Drop files, links, or text here")
        hint.get_style_context().add_class("drop-hint")
        self.status_lbl = Gtk.Label(label="Ready · Esc or × to close")
        self.status_lbl.set_ellipsize(3)  # PANGO_ELLIPSIZE_END
        self.status_lbl.get_style_context().add_class("drop-status")

        self.drop_box.pack_start(icon, True, False, 0)
        self.drop_box.pack_start(hint, False, False, 0)
        self.drop_box.pack_start(self.status_lbl, False, False, 0)

        self.drop_box.drag_dest_set(
            Gtk.DestDefaults.ALL,
            DROP_TARGETS,
            Gdk.DragAction.COPY | Gdk.DragAction.MOVE,
        )
        self.drop_box.connect("drag-motion", self._on_drag_motion)
        self.drop_box.connect("drag-leave", self._on_drag_leave)
        self.drop_box.connect("drag-data-received", self._on_drag_data_received)
        root.pack_start(self.drop_box, True, True, 0)

        # Bottom quick button: Send Copied Files
        actions = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        clip_btn = Gtk.Button(label="󰆏  Send Copied Files")
        clip_btn.get_style_context().add_class("drop-btn")
        clip_btn.connect("clicked", self._on_send_copied)
        actions.pack_start(clip_btn, True, True, 0)
        root.pack_end(actions, False, False, 0)

    def _set_status(self, text, state=""):
        ctx = self.status_lbl.get_style_context()
        ctx.remove_class("ok")
        ctx.remove_class("err")
        if state in ("ok", "err"):
            ctx.add_class(state)
        self.status_lbl.set_text(text)

    def _refresh_device(self):
        def worker():
            dev_id, dev_name = get_connected_device()
            if dev_id:
                GLib.idle_add(self.dev_lbl.set_text, f"Connected · {dev_name}")
            else:
                GLib.idle_add(self.dev_lbl.set_text, "No phone connected")

        threading.Thread(target=worker, daemon=True).start()

    def _on_drag_motion(self, _widget, context, _x, _y, time):
        self.drop_box.get_style_context().add_class("drag-hover")
        Gdk.drag_status(context, Gdk.DragAction.COPY, time)
        return True

    def _on_drag_leave(self, _widget, _context, _time):
        self.drop_box.get_style_context().remove_class("drag-hover")

    def _on_drag_data_received(self, _widget, context, _x, _y, data, info, time):
        self.drop_box.get_style_context().remove_class("drag-hover")
        if info == TARGET_URI:
            raw = data.get_data().decode("utf-8", errors="ignore")
            paths = decode_uri_list(raw)
            if paths:
                self._send_files_async(paths)
                Gtk.drag_finish(context, True, False, time)
                return
        text = (data.get_text() or "").strip()
        if text:
            paths = decode_uri_list(text)
            if paths:
                self._send_files_async(paths)
            else:
                self._send_text_async(text)
            Gtk.drag_finish(context, True, False, time)
            return
        Gtk.drag_finish(context, False, False, time)

    def _on_send_copied(self, _btn):
        def worker():
            try:
                raw = subprocess.check_output(
                    ["wl-paste", "-t", "text/uri-list"],
                    stderr=subprocess.DEVNULL,
                    timeout=2,
                    text=True,
                )
            except (OSError, subprocess.SubprocessError):
                raw = ""
            paths = decode_uri_list(raw)
            if not paths:
                GLib.idle_add(self._set_status, "No copied files in clipboard", "err")
                notify("Share to Phone", "No copied files found in clipboard.")
                return
            self._send_files_worker(paths)

        self._set_status("Checking clipboard...")
        threading.Thread(target=worker, daemon=True).start()

    def _send_files_async(self, paths):
        self._set_status(f"Sending {len(paths)} file(s)...")
        threading.Thread(target=self._send_files_worker, args=(paths,), daemon=True).start()

    def _send_files_worker(self, paths):
        dev_id, dev_name = get_connected_device()
        if not dev_id:
            GLib.idle_add(self.dev_lbl.set_text, "No phone connected")
            GLib.idle_add(self._set_status, "No phone connected", "err")
            notify("Share to Phone", "No connected KDE Connect device found.", "normal")
            return
        GLib.idle_add(self.dev_lbl.set_text, f"Connected · {dev_name}")
        sent = 0
        for p in paths:
            try:
                subprocess.run(
                    ["kdeconnect-cli", "-d", dev_id, "--share", p],
                    stdin=subprocess.DEVNULL,
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    timeout=15,
                    check=True,
                )
                sent += 1
            except (OSError, subprocess.SubprocessError):
                pass
        if sent > 0:
            label = os.path.basename(paths[0]) if sent == 1 else f"{sent} files"
            GLib.idle_add(self._set_status, f"Sent {label} to {dev_name}", "ok")
            notify("Sent to Phone", f"{label} → {dev_name}")
        else:
            GLib.idle_add(self._set_status, "Failed to send files", "err")
            notify("Share to Phone", "Failed to send dropped files.", "normal")

    def _send_text_async(self, text):
        self._set_status("Sending text/URL...")

        def worker():
            dev_id, dev_name = get_connected_device()
            if not dev_id:
                GLib.idle_add(self.dev_lbl.set_text, "No phone connected")
                GLib.idle_add(self._set_status, "No phone connected", "err")
                notify("Share to Phone", "No connected KDE Connect device found.", "normal")
                return
            GLib.idle_add(self.dev_lbl.set_text, f"Connected · {dev_name}")
            try:
                subprocess.run(
                    ["kdeconnect-cli", "-d", dev_id, "--share-text", text],
                    stdin=subprocess.DEVNULL,
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    timeout=10,
                    check=True,
                )
                preview = text if len(text) <= 28 else text[:27] + "…"
                GLib.idle_add(self._set_status, f"Sent text to {dev_name}", "ok")
                notify("Sent to Phone", f"{preview} → {dev_name}")
            except (OSError, subprocess.SubprocessError):
                GLib.idle_add(self._set_status, "Failed to send text", "err")
                notify("Share to Phone", "Failed to send text to phone.", "normal")

        threading.Thread(target=worker, daemon=True).start()

    def _on_key_press(self, _widget, event):
        if event.keyval == Gdk.KEY_Escape:
            self.close()
            return True
        return False


def main():
    win = PhoneDropZoneWindow()
    win.show_all()
    Gtk.main()


if __name__ == "__main__":
    main()
