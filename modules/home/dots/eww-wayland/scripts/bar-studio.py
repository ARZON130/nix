#!/usr/bin/env python3
"""Bar Studio: Floating GTK3 drag-and-drop Waybar layout editor.

Reads live palette variables from ~/.local/state/arzon/theme.scss, unlocks ALL
Waybar modules (core, telemetry, system, and extras), adds unlimited reusable
Spacer and Divider blocks (with S/M/L width controls and delete button) plus a
global Module Spacing slider, lets the user drag and drop any module freely
across Left, Center, Right, and Hidden/Disabled zones, and reloads both Waybar
bars (DP-2 + HDMI-A-1) live.
"""

import json
import os
import re
import subprocess
import tempfile

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, GLib, Gtk  # noqa: E402

STATE_DIR = os.path.join(
    os.environ.get("XDG_STATE_HOME", os.path.expanduser("~/.local/state")),
    "arzon",
)
SETTINGS_FILE = os.path.join(STATE_DIR, "settings.json")
THEME_SCSS = os.path.join(STATE_DIR, "theme.scss")
SETTINGS_CTL = os.path.expanduser("~/.config/eww-wayland/scripts/settings-ctl.sh")

MODULES = {
    "launcher": {
        "title": "Launcher",
        "subtitle": "Rofi app menu",
        "icon": "\uf313",
        "color_var": "$arzon-accent",
        "default_zone": "left",
    },
    "workspaces": {
        "title": "Workspaces",
        "subtitle": "Hyprland workspaces",
        "icon": "\U000f03a0",
        "color_var": "$arzon-accent",
        "default_zone": "left",
    },
    "window": {
        "title": "Active Window",
        "subtitle": "Focused app class",
        "icon": "\U000f05af",
        "color_var": "$arzon-muted",
        "default_zone": "left",
    },
    "clock": {
        "title": "Clock",
        "subtitle": "Time & calendar",
        "icon": "\U000f0954",
        "color_var": "$arzon-accent",
        "default_zone": "center",
    },
    "media": {
        "title": "MPRIS Media",
        "subtitle": "Active player",
        "icon": "\U000f0388",
        "color_var": "$arzon-accent",
        "default_zone": "right",
    },
    "cpu": {
        "title": "CPU",
        "subtitle": "Processor load",
        "icon": "\uf4bc",
        "color_var": "$arzon-blue",
        "default_zone": "left",
    },
    "memory": {
        "title": "Memory",
        "subtitle": "RAM usage",
        "icon": "\U000f035b",
        "color_var": "$arzon-green",
        "default_zone": "left",
    },
    "disk": {
        "title": "Root Disk",
        "subtitle": "Partition /",
        "icon": "\U000f02ca",
        "color_var": "$arzon-purple",
        "default_zone": "right",
    },
    "gpu": {
        "title": "GPU",
        "subtitle": "AMD load & temp",
        "icon": "\U000f08ae",
        "color_var": "$arzon-accent",
        "default_zone": "hidden",
    },
    "temperature": {
        "title": "Temperature",
        "subtitle": "CPU thermal sensor",
        "icon": "\U000f050f",
        "color_var": "$arzon-alert",
        "default_zone": "hidden",
    },
    "network": {
        "title": "Network",
        "subtitle": "Wi-Fi / Ethernet",
        "icon": "\U000f05a9",
        "color_var": "$arzon-blue",
        "default_zone": "hidden",
    },
    "bluetooth": {
        "title": "Bluetooth",
        "subtitle": "Adapter & devices",
        "icon": "\U000f00af",
        "color_var": "$arzon-cyan",
        "default_zone": "hidden",
    },
    "brightness": {
        "title": "Brightness",
        "subtitle": "DDC/CI monitor level",
        "icon": "\U000f00e0",
        "color_var": "$arzon-accent",
        "default_zone": "hidden",
    },
    "volume": {
        "title": "Volume",
        "subtitle": "PipeWire audio",
        "icon": "\U000f057e",
        "color_var": "$arzon-cyan",
        "default_zone": "right",
    },
    "tray": {
        "title": "System Tray",
        "subtitle": "Background app icons",
        "icon": "\U000f056e",
        "color_var": "$arzon-muted",
        "default_zone": "hidden",
    },
    "notif": {
        "title": "Notifications",
        "subtitle": "Dunst bell & history",
        "icon": "\U000f009a",
        "color_var": "$arzon-fg",
        "default_zone": "right",
    },
    "control": {
        "title": "Control Center",
        "subtitle": "Quick settings",
        "icon": "\U000f056e",
        "color_var": "$arzon-accent",
        "default_zone": "right",
    },
    "power": {
        "title": "Power",
        "subtitle": "Session & power menu",
        "icon": "\u23fb",
        "color_var": "$arzon-alert",
        "default_zone": "right",
    },
}

ALL_KEYS = list(MODULES.keys())

DEFAULT_LAYOUT = {
    "left": ["launcher", "workspaces", "window", "cpu", "memory"],
    "center": ["clock"],
    "right": ["media", "disk", "volume", "notif", "control", "power"],
    "hidden": ["tray", "gpu", "temperature", "network", "bluetooth", "brightness"],
}

SPACER_RE = re.compile(r"^(spacer|divider)#([0-9]+)$")
SIZE_LABELS = {"s": "S (10px)", "m": "M (24px)", "l": "L (48px)"}
DND_TARGET = Gtk.TargetEntry.new("text/plain", Gtk.TargetFlags.SAME_APP, 0)


def is_dynamic_block(key):
    return bool(SPACER_RE.match(key))


def is_valid_key(key):
    return key in MODULES or is_dynamic_block(key)


def parse_theme_scss():
    tokens = {
        "$arzon-bg": "rgba(10, 10, 11, 0.94)",
        "$arzon-surface": "rgba(22, 21, 22, 0.92)",
        "$arzon-surface-hover": "rgba(38, 36, 36, 0.96)",
        "$arzon-border": "rgba(215, 207, 197, 0.20)",
        "$arzon-border-soft": "rgba(215, 207, 197, 0.12)",
        "$arzon-fg": "#d7cfc5",
        "$arzon-muted": "#9b948b",
        "$arzon-accent": "#ded6cc",
        "$arzon-accent-fg": "#111111",
        "$arzon-accent-tint": "rgba(222, 214, 204, 0.18)",
        "$arzon-accent-border": "rgba(222, 214, 204, 0.55)",
        "$arzon-blue": "#88a9d4",
        "$arzon-cyan": "#8dc4c7",
        "$arzon-green": "#98b88a",
        "$arzon-purple": "#b39cd0",
        "$arzon-alert": "#e2342a",
        "$arzon-font": '"JetBrainsMono Nerd Font"',
        "$arzon-radius": "12px",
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


def load_settings():
    data = {}
    try:
        with open(SETTINGS_FILE, "r", encoding="utf-8") as fh:
            loaded = json.load(fh)
            if isinstance(loaded, dict):
                data = loaded
    except (OSError, ValueError):
        pass
    return data


def save_settings_atomic(data):
    os.makedirs(STATE_DIR, exist_ok=True)
    fd, tmp_path = tempfile.mkstemp(prefix="settings.json.tmp.", dir=STATE_DIR)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            json.dump(data, fh, separators=(",", ":"))
            fh.write("\n")
        os.replace(tmp_path, SETTINGS_FILE)
        return True
    except OSError:
        try:
            os.unlink(tmp_path)
        except OSError:
            pass
        return False


def build_css(t):
    icon_rules = "\n".join(
        f".mod-icon.{key} {{ color: {t.get(meta['color_var'], t['$arzon-fg'])}; }}"
        for key, meta in MODULES.items()
    )
    return f"""
    window.studio-win {{
      background-color: {t["$arzon-bg"]};
      color: {t["$arzon-fg"]};
      font-family: {t["$arzon-font"]}, "JetBrainsMono Nerd Font", monospace;
    }}
    .studio-root {{
      padding: 16px 20px 14px 20px;
    }}
    .studio-title {{
      font-size: 16px;
      font-weight: 700;
      color: {t["$arzon-fg"]};
    }}
    .studio-sub {{
      font-size: 11px;
      color: {t["$arzon-muted"]};
    }}
    .studio-kicker {{
      font-size: 10px;
      font-weight: 700;
      letter-spacing: 1px;
      color: {t["$arzon-muted"]};
    }}
    .toolbar-panel {{
      background-color: {t["$arzon-surface"]};
      border: 1px solid {t["$arzon-border"]};
      border-radius: {t["$arzon-tile-radius"]};
      padding: 9px 12px;
    }}
    .spacing-label {{
      font-size: 11px;
      font-weight: 700;
      color: {t["$arzon-fg"]};
    }}
    .spacing-val {{
      font-size: 11px;
      font-weight: 700;
      color: {t["$arzon-accent"]};
      min-width: 36px;
    }}
    scale.studio-scale trough {{
      min-height: 6px;
      border-radius: 999px;
      background-color: {t["$arzon-bg"]};
      border: 1px solid {t["$arzon-border-soft"]};
    }}
    scale.studio-scale highlight {{
      border-radius: 999px;
      background-color: {t["$arzon-accent"]};
    }}
    scale.studio-scale slider {{
      min-width: 14px;
      min-height: 14px;
      border-radius: 999px;
      background-color: {t["$arzon-fg"]};
      border: 1px solid {t["$arzon-accent"]};
    }}
    .bar-preview-shell {{
      background-color: {t["$arzon-surface"]};
      border: 1px solid {t["$arzon-border"]};
      border-radius: {t["$arzon-radius"]};
      padding: 12px;
    }}
    .zone-frame {{
      background-color: {t["$arzon-bg"]};
      border: 1px solid {t["$arzon-border-soft"]};
      border-radius: {t["$arzon-tile-radius"]};
      padding: 10px;
      min-height: 290px;
    }}
    .zone-frame.drag-hover {{
      border: 2px solid {t["$arzon-accent"]};
      background-color: {t["$arzon-accent-tint"]};
    }}
    .hidden-frame {{
      background-color: {t["$arzon-surface"]};
      border: 1px dashed {t["$arzon-border"]};
      border-radius: {t["$arzon-tile-radius"]};
      padding: 10px 12px;
      min-height: 86px;
    }}
    .hidden-frame.drag-hover {{
      border: 2px solid {t["$arzon-accent"]};
      background-color: {t["$arzon-accent-tint"]};
    }}
    .zone-header {{
      font-size: 10.5px;
      font-weight: 700;
      letter-spacing: 0.9px;
      color: {t["$arzon-accent"]};
    }}
    .zone-count {{
      font-size: 10px;
      font-weight: 600;
      color: {t["$arzon-muted"]};
    }}
    scrolledwindow {{
      background-color: transparent;
      border: none;
    }}
    viewport {{
      background-color: transparent;
    }}
    .mod-card {{
      background-color: {t["$arzon-surface"]};
      border: 1px solid {t["$arzon-border"]};
      border-radius: {t["$arzon-inner-radius"]};
      padding: 7px 10px;
    }}
    .mod-card.spacer-card {{
      border-style: dashed;
      border-color: {t["$arzon-accent-border"]};
    }}
    .mod-card:hover {{
      background-color: {t["$arzon-surface-hover"]};
      border-color: {t["$arzon-accent-border"]};
    }}
    .mod-card.compact {{
      padding: 6px 9px;
    }}
    .mod-grip {{
      font-size: 11px;
      color: {t["$arzon-muted"]};
    }}
    .mod-icon {{
      font-family: "JetBrainsMono Nerd Font", monospace;
      font-size: 13.5px;
    }}
    .mod-icon.spacer {{ color: {t["$arzon-muted"]}; }}
    .mod-icon.divider {{ color: {t["$arzon-accent"]}; }}
    {icon_rules}
    .mod-title {{
      font-size: 11px;
      font-weight: 700;
      color: {t["$arzon-fg"]};
    }}
    .mod-sub {{
      font-size: 9.5px;
      color: {t["$arzon-muted"]};
    }}
    .empty-hint {{
      font-size: 10.5px;
      color: {t["$arzon-muted"]};
      padding: 14px 6px;
    }}
    button.mini-chip {{
      background-image: none;
      background-color: {t["$arzon-bg"]};
      border: 1px solid {t["$arzon-border"]};
      border-radius: 5px;
      padding: 1px 6px;
      min-height: 20px;
      min-width: 22px;
      color: {t["$arzon-muted"]};
      font-size: 9.5px;
      font-weight: 700;
    }}
    button.mini-chip:hover {{
      border-color: {t["$arzon-accent"]};
      color: {t["$arzon-fg"]};
    }}
    button.mini-chip.active {{
      background-color: {t["$arzon-accent"]};
      border-color: {t["$arzon-accent"]};
      color: {t["$arzon-accent-fg"]};
    }}
    button.mini-chip.active label {{
      color: {t["$arzon-accent-fg"]};
    }}
    button.mini-del {{
      background-image: none;
      background-color: transparent;
      border: 1px solid transparent;
      border-radius: 5px;
      padding: 1px 5px;
      min-height: 20px;
      min-width: 20px;
      color: {t["$arzon-muted"]};
      font-size: 12px;
      font-weight: 700;
    }}
    button.mini-del:hover {{
      background-color: rgba(226, 52, 42, 0.22);
      border-color: {t["$arzon-alert"]};
      color: {t["$arzon-alert"]};
    }}
    button.studio-btn {{
      background-image: none;
      background-color: {t["$arzon-surface"]};
      border: 1px solid {t["$arzon-border"]};
      border-radius: {t["$arzon-inner-radius"]};
      padding: 6px 12px;
      color: {t["$arzon-fg"]};
      font-size: 11px;
      font-weight: 600;
    }}
    button.studio-btn:hover {{
      background-color: {t["$arzon-surface-hover"]};
      border-color: {t["$arzon-accent-border"]};
    }}
    button.studio-btn.primary {{
      background-image: none;
      background-color: {t["$arzon-accent"]};
      border-color: {t["$arzon-accent"]};
      color: {t["$arzon-accent-fg"]};
      font-weight: 700;
    }}
    button.studio-btn.primary label {{
      color: {t["$arzon-accent-fg"]};
      font-weight: 700;
    }}
    button.studio-btn.primary:hover {{
      background-color: {t["$arzon-fg"]};
      border-color: {t["$arzon-fg"]};
      color: {t["$arzon-accent-fg"]};
    }}
    .status-text {{
      font-size: 10.5px;
      color: {t["$arzon-muted"]};
    }}
    """


class BarStudioWindow(Gtk.Window):
    def __init__(self):
        super().__init__(title="Bar Studio")
        self.set_wmclass("ArzonBarStudio", "ArzonBarStudio")
        self.set_role("arzon-bar-studio")
        self.set_type_hint(Gdk.WindowTypeHint.DIALOG)
        self.set_position(Gtk.WindowPosition.CENTER)
        self.set_default_size(980, 680)
        self.set_resizable(True)
        self.get_style_context().add_class("studio-win")

        self.theme = parse_theme_scss()
        self._apply_css()

        self.zone_lists = {"left": [], "center": [], "right": [], "hidden": []}
        self.bar_spacers = {}
        self.module_spacing = 4
        self.zone_frames = {}
        self.zone_boxes = {}
        self.zone_counts = {}
        self.dragging_key = None
        self._spacing_timer = None
        self._syncing_slider = False

        self._load_state()
        self._build_ui()
        self._render_all_zones()

        self.connect("destroy", Gtk.main_quit)
        self.connect("key-press-event", self._on_key_press)

    def _apply_css(self):
        provider = Gtk.CssProvider()
        provider.load_from_data(build_css(self.theme).encode("utf-8"))
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(),
            provider,
            Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION,
        )

    def _load_state(self):
        s = load_settings()
        try:
            sp = int(s.get("module_spacing", 4))
        except (TypeError, ValueError):
            sp = 4
        self.module_spacing = max(2, min(20, sp))

        raw_spacers = s.get("bar_spacers")
        self.bar_spacers = {}
        if isinstance(raw_spacers, dict):
            for k, meta in raw_spacers.items():
                m = SPACER_RE.match(str(k))
                if not m:
                    continue
                kind = m.group(1)
                sz = meta.get("size", "m") if isinstance(meta, dict) else "m"
                if sz not in ("s", "m", "l"):
                    sz = "m"
                self.bar_spacers[k] = {"kind": kind, "size": sz}

        layout = s.get("bar_layout")
        if isinstance(layout, dict):
            seen = set()
            self.zone_lists = {"left": [], "center": [], "right": [], "hidden": []}
            for z in ("left", "center", "right", "hidden"):
                raw = layout.get(z, [])
                if not isinstance(raw, list):
                    continue
                for k in raw:
                    if not isinstance(k, str) or k in seen:
                        continue
                    if k in MODULES:
                        self.zone_lists[z].append(k)
                        seen.add(k)
                    elif is_dynamic_block(k):
                        self.zone_lists[z].append(k)
                        seen.add(k)
                        if k not in self.bar_spacers:
                            kind = SPACER_RE.match(k).group(1)
                            self.bar_spacers[k] = {"kind": kind, "size": "m"}
            for k in ALL_KEYS:
                if k not in seen:
                    default_z = MODULES[k]["default_zone"]
                    self.zone_lists[default_z].append(k)
                    seen.add(k)
            # Prune unreferenced spacer metadata
            self.bar_spacers = {k: v for k, v in self.bar_spacers.items() if k in seen}
            return

        self.zone_lists = {z: list(mods) for z, mods in DEFAULT_LAYOUT.items()}

    def _next_dynamic_id(self, kind):
        used = set()
        for lst in self.zone_lists.values():
            for k in lst:
                m = SPACER_RE.match(k)
                if m and m.group(1) == kind:
                    used.add(int(m.group(2)))
        n = 1
        while n in used:
            n += 1
        return f"{kind}#{n}"

    def _block_display_meta(self, key):
        if key in MODULES:
            return MODULES[key]
        m = SPACER_RE.match(key)
        kind = m.group(1) if m else "spacer"
        num = m.group(2) if m else "1"
        sz = self.bar_spacers.get(key, {}).get("size", "m")
        if kind == "divider":
            return {
                "title": f"Divider #{num}",
                "subtitle": f"Separator │ · {SIZE_LABELS.get(sz, 'M')}",
                "icon": "│",
                "kind": "divider",
                "size": sz,
            }
        return {
            "title": f"Spacer #{num}",
            "subtitle": f"Empty gap · {SIZE_LABELS.get(sz, 'M')}",
            "icon": "󰡎",
            "kind": "spacer",
            "size": sz,
        }

    def _persist_and_reload(self, status_msg, apply_key="bar_layout"):
        s = load_settings()
        s["bar_layout"] = {
            "left": list(self.zone_lists["left"]),
            "center": list(self.zone_lists["center"]),
            "right": list(self.zone_lists["right"]),
            "hidden": list(self.zone_lists["hidden"]),
        }
        s["bar_spacers"] = dict(self.bar_spacers)
        s["module_spacing"] = int(self.module_spacing)

        # Keep legacy keys synchronized for backward compatibility
        zones = s.get("telemetry_zones") if isinstance(s.get("telemetry_zones"), dict) else {}
        tel_order = []
        toggle_map = {
            "cpu": "show_cpu",
            "memory": "show_memory",
            "disk": "show_disk",
            "media": "show_media",
        }
        for z in ("left", "center", "right", "hidden"):
            for k in self.zone_lists[z]:
                if k in toggle_map:
                    tel_order.append(k)
                    if z == "hidden":
                        s[toggle_map[k]] = False
                        if zones.get(k) not in ("left", "center", "right"):
                            zones[k] = MODULES[k]["default_zone"]
                    else:
                        s[toggle_map[k]] = True
                        zones[k] = z
        for k in ("cpu", "memory", "disk", "media"):
            if k not in tel_order:
                tel_order.append(k)
        s["telemetry_zones"] = zones
        s["telemetry_order"] = tel_order
        s["show_tray"] = "tray" not in self.zone_lists["hidden"]

        if save_settings_atomic(s):
            self.status_lbl.set_text(status_msg)
            self._trigger_reload(apply_key)
        else:
            self.status_lbl.set_text("Failed to save settings.json")

    def _trigger_reload(self, apply_key="bar_layout"):
        if not os.path.exists(SETTINGS_CTL):
            return
        try:
            subprocess.Popen(
                [SETTINGS_CTL, "apply-key", apply_key],
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                start_new_session=True,
                close_fds=True,
            )
        except OSError:
            pass

    def _build_ui(self):
        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=11)
        root.get_style_context().add_class("studio-root")
        self.add(root)

        # Header
        hdr = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        title_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        title_lbl = Gtk.Label(label="Bar Studio", xalign=0.0)
        title_lbl.get_style_context().add_class("studio-title")
        sub_lbl = Gtk.Label(
            label="Drag & drop ANY module or spacer across Left, Center, Right, or Hidden — applies live to DP-2 & HDMI-A-1",
            xalign=0.0,
        )
        sub_lbl.get_style_context().add_class("studio-sub")
        title_box.pack_start(title_lbl, False, False, 0)
        title_box.pack_start(sub_lbl, False, False, 0)
        hdr.pack_start(title_box, True, True, 0)

        reset_btn = Gtk.Button(label="Reset Layout")
        reset_btn.get_style_context().add_class("studio-btn")
        reset_btn.connect("clicked", self._on_reset)
        hdr.pack_end(reset_btn, False, False, 0)

        done_btn = Gtk.Button(label="Done")
        done_btn.get_style_context().add_class("studio-btn")
        done_btn.get_style_context().add_class("primary")
        done_btn.connect("clicked", lambda *_: self.close())
        hdr.pack_end(done_btn, False, False, 0)
        root.pack_start(hdr, False, False, 0)

        # Toolbar: + Add Spacer, + Add Divider, and global Module Spacing slider
        toolbar = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        toolbar.get_style_context().add_class("toolbar-panel")

        add_spacer_btn = Gtk.Button(label="+ Add Spacer")
        add_spacer_btn.set_tooltip_text("Insert a reusable empty space block (drag anywhere & pick S / M / L)")
        add_spacer_btn.get_style_context().add_class("studio-btn")
        add_spacer_btn.connect("clicked", lambda *_: self._on_add_block("spacer"))
        toolbar.pack_start(add_spacer_btn, False, False, 0)

        add_divider_btn = Gtk.Button(label="+ Add Divider")
        add_divider_btn.set_tooltip_text("Insert a subtle vertical separator │ (drag anywhere & pick S / M / L)")
        add_divider_btn.get_style_context().add_class("studio-btn")
        add_divider_btn.connect("clicked", lambda *_: self._on_add_block("divider"))
        toolbar.pack_start(add_divider_btn, False, False, 0)

        sep = Gtk.Separator(orientation=Gtk.Orientation.VERTICAL)
        toolbar.pack_start(sep, False, False, 4)

        sp_lbl = Gtk.Label(label="Module Spacing", xalign=0.0)
        sp_lbl.get_style_context().add_class("spacing-label")
        toolbar.pack_start(sp_lbl, False, False, 0)

        adj = Gtk.Adjustment(value=self.module_spacing, lower=2, upper=20, step_increment=1, page_increment=2)
        self.spacing_scale = Gtk.Scale(orientation=Gtk.Orientation.HORIZONTAL, adjustment=adj)
        self.spacing_scale.set_draw_value(False)
        self.spacing_scale.set_digits(0)
        self.spacing_scale.set_hexpand(True)
        self.spacing_scale.get_style_context().add_class("studio-scale")
        self.spacing_scale.connect("value-changed", self._on_spacing_changed)
        toolbar.pack_start(self.spacing_scale, True, True, 0)

        self.spacing_val_lbl = Gtk.Label(label=f"{self.module_spacing}px", xalign=1.0)
        self.spacing_val_lbl.get_style_context().add_class("spacing-val")
        toolbar.pack_end(self.spacing_val_lbl, False, False, 0)

        root.pack_start(toolbar, False, False, 0)

        # Waybar 3-zone container
        kicker_bar = Gtk.Label(label="WAYBAR ZONES (LIVE PREVIEW)", xalign=0.0)
        kicker_bar.get_style_context().add_class("studio-kicker")
        root.pack_start(kicker_bar, False, False, 0)

        bar_shell = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        bar_shell.set_homogeneous(True)
        bar_shell.get_style_context().add_class("bar-preview-shell")
        root.pack_start(bar_shell, True, True, 0)

        for zkey, ztitle in (("left", "LEFT"), ("center", "CENTER"), ("right", "RIGHT")):
            frame = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
            frame.get_style_context().add_class("zone-frame")

            zhdr = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
            zlbl = Gtk.Label(label=ztitle, xalign=0.0)
            zlbl.get_style_context().add_class("zone-header")
            zcnt = Gtk.Label(label="0", xalign=1.0)
            zcnt.get_style_context().add_class("zone-count")
            zhdr.pack_start(zlbl, True, True, 0)
            zhdr.pack_end(zcnt, False, False, 0)
            frame.pack_start(zhdr, False, False, 0)

            scroll = Gtk.ScrolledWindow()
            scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
            scroll.set_vexpand(True)
            scroll.set_propagate_natural_height(False)

            drop_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
            drop_box.set_vexpand(True)
            scroll.add(drop_box)
            frame.pack_start(scroll, True, True, 0)

            self._setup_drop_target(frame, zkey, horizontal=False)
            self.zone_frames[zkey] = frame
            self.zone_boxes[zkey] = drop_box
            self.zone_counts[zkey] = zcnt
            bar_shell.pack_start(frame, True, True, 0)

        # Hidden / Disabled dock
        hidden_hdr = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
        kicker_hidden = Gtk.Label(label="HIDDEN / DISABLED MODULES", xalign=0.0)
        kicker_hidden.get_style_context().add_class("studio-kicker")
        hidden_cnt = Gtk.Label(label="0", xalign=1.0)
        hidden_cnt.get_style_context().add_class("zone-count")
        hidden_hdr.pack_start(kicker_hidden, True, True, 0)
        hidden_hdr.pack_end(hidden_cnt, False, False, 0)
        root.pack_start(hidden_hdr, False, False, 0)
        self.zone_counts["hidden"] = hidden_cnt

        hidden_frame = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        hidden_frame.get_style_context().add_class("hidden-frame")

        hidden_scroll = Gtk.ScrolledWindow()
        hidden_scroll.set_policy(Gtk.PolicyType.AUTOMATIC, Gtk.PolicyType.NEVER)
        hidden_scroll.set_min_content_height(64)

        hidden_box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        hidden_scroll.add(hidden_box)
        hidden_frame.pack_start(hidden_scroll, True, True, 0)

        self._setup_drop_target(hidden_frame, "hidden", horizontal=True)
        self.zone_frames["hidden"] = hidden_frame
        self.zone_boxes["hidden"] = hidden_box
        root.pack_start(hidden_frame, False, False, 0)

        # Footer status
        footer = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        self.status_lbl = Gtk.Label(
            label="All modules unlocked · Add unlimited Spacers/Dividers or adjust Module Spacing · Esc to close",
            xalign=0.0,
        )
        self.status_lbl.get_style_context().add_class("status-text")
        footer.pack_start(self.status_lbl, True, True, 0)
        root.pack_end(footer, False, False, 0)

    def _setup_drop_target(self, widget, zone_name, horizontal=False):
        widget.drag_dest_set(
            Gtk.DestDefaults.ALL,
            [DND_TARGET],
            Gdk.DragAction.MOVE,
        )
        widget.connect("drag-motion", self._on_drag_motion, zone_name)
        widget.connect("drag-leave", self._on_drag_leave, zone_name)
        widget.connect("drag-data-received", self._on_drag_data_received, zone_name, horizontal)

    def _make_module_card(self, mod_key, compact=False):
        dyn = is_dynamic_block(mod_key)
        meta = self._block_display_meta(mod_key)

        ebox = Gtk.EventBox()
        ebox.set_visible_window(False)
        ebox.mod_key = mod_key

        card = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=7)
        card.get_style_context().add_class("mod-card")
        if compact:
            card.get_style_context().add_class("compact")
        if dyn:
            card.get_style_context().add_class("spacer-card")

        grip = Gtk.Label(label="⋮⋮")
        grip.get_style_context().add_class("mod-grip")
        card.pack_start(grip, False, False, 0)

        icon = Gtk.Label(label=meta["icon"])
        icon.get_style_context().add_class("mod-icon")
        icon.get_style_context().add_class(meta.get("kind", mod_key))
        card.pack_start(icon, False, False, 0)

        txt_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=1)
        t_lbl = Gtk.Label(label=meta["title"], xalign=0.0)
        t_lbl.get_style_context().add_class("mod-title")
        txt_box.pack_start(t_lbl, False, False, 0)
        if not compact:
            s_lbl = Gtk.Label(label=meta["subtitle"], xalign=0.0)
            s_lbl.get_style_context().add_class("mod-sub")
            txt_box.pack_start(s_lbl, False, False, 0)
        card.pack_start(txt_box, True, True, 0)

        if dyn:
            cur_sz = meta.get("size", "m")
            ctrl_box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=3)
            ctrl_box.set_valign(Gtk.Align.CENTER)
            for sz_code in ("s", "m", "l"):
                b = Gtk.Button(label=sz_code.upper())
                b.set_tooltip_text(f"Width: {SIZE_LABELS[sz_code]}")
                b.get_style_context().add_class("mini-chip")
                if sz_code == cur_sz:
                    b.get_style_context().add_class("active")
                b.connect("clicked", self._on_set_block_size, mod_key, sz_code)
                ctrl_box.pack_start(b, False, False, 0)

            del_btn = Gtk.Button(label="×")
            del_btn.set_tooltip_text("Remove this spacer/divider")
            del_btn.get_style_context().add_class("mini-del")
            del_btn.connect("clicked", self._on_delete_block, mod_key)
            ctrl_box.pack_start(del_btn, False, False, 0)
            card.pack_end(ctrl_box, False, False, 0)

        ebox.add(card)
        ebox.set_tooltip_text(f"{meta['title']} — {meta['subtitle']}")

        ebox.drag_source_set(
            Gdk.ModifierType.BUTTON1_MASK,
            [DND_TARGET],
            Gdk.DragAction.MOVE,
        )
        ebox.connect("drag-begin", self._on_drag_begin, mod_key)
        ebox.connect("drag-data-get", self._on_drag_data_get, mod_key)
        ebox.connect("drag-end", self._on_drag_end)
        ebox.connect("realize", self._set_grab_cursor)
        return ebox

    def _set_grab_cursor(self, widget):
        win = widget.get_window()
        if win is not None:
            cursor = Gdk.Cursor.new_from_name(widget.get_display(), "grab")
            if cursor is not None:
                win.set_cursor(cursor)

    def _render_all_zones(self):
        for zone_name, box in self.zone_boxes.items():
            for child in box.get_children():
                box.remove(child)
            items = self.zone_lists[zone_name]
            self.zone_counts[zone_name].set_text(str(len(items)))
            if not items:
                hint_txt = (
                    "Drop modules here to disable them"
                    if zone_name == "hidden"
                    else "Drop any module or spacer here"
                )
                hint = Gtk.Label(label=hint_txt, xalign=0.5)
                hint.get_style_context().add_class("empty-hint")
                box.pack_start(hint, True, True, 0)
            else:
                compact = zone_name == "hidden"
                for k in items:
                    card = self._make_module_card(k, compact=compact)
                    box.pack_start(card, False, False, 0)
            box.show_all()

    def _on_add_block(self, kind):
        new_key = self._next_dynamic_id(kind)
        self.bar_spacers[new_key] = {"kind": kind, "size": "m"}
        self.zone_lists["center"].append(new_key)
        self._render_all_zones()
        label = "Spacer" if kind == "spacer" else "Divider"
        self._persist_and_reload(
            f"Added {label} ({new_key}) to Center — drag it anywhere · Waybar reloaded"
        )

    def _on_set_block_size(self, _btn, mod_key, sz_code):
        if mod_key not in self.bar_spacers:
            return
        self.bar_spacers[mod_key]["size"] = sz_code
        self._render_all_zones()
        self._persist_and_reload(
            f"Resized {mod_key} -> {SIZE_LABELS[sz_code]} · Waybar reloaded"
        )

    def _on_delete_block(self, _btn, mod_key):
        for lst in self.zone_lists.values():
            if mod_key in lst:
                lst.remove(mod_key)
        self.bar_spacers.pop(mod_key, None)
        self._render_all_zones()
        self._persist_and_reload(f"Removed {mod_key} · Waybar reloaded")

    def _on_spacing_changed(self, scale):
        if self._syncing_slider:
            return
        val = int(round(scale.get_value()))
        val = max(2, min(20, val))
        self.module_spacing = val
        self.spacing_val_lbl.set_text(f"{val}px")
        if self._spacing_timer is not None:
            GLib.source_remove(self._spacing_timer)
        self._spacing_timer = GLib.timeout_add(220, self._commit_spacing)

    def _commit_spacing(self):
        self._spacing_timer = None
        self._persist_and_reload(
            f"Module Spacing set to {self.module_spacing}px · Waybar reloaded",
            apply_key="module_spacing",
        )
        return False

    def _on_drag_begin(self, _widget, _context, mod_key):
        self.dragging_key = mod_key
        title = self._block_display_meta(mod_key)["title"]
        self.status_lbl.set_text(
            f"Dragging {title} — drop into Left, Center, Right, or Hidden"
        )

    def _on_drag_data_get(self, _widget, _context, selection_data, _info, _time, mod_key):
        selection_data.set_text(mod_key, -1)

    def _on_drag_end(self, _widget, _context):
        self.dragging_key = None
        for frame in self.zone_frames.values():
            frame.get_style_context().remove_class("drag-hover")

    def _on_drag_motion(self, _widget, context, _x, _y, time, zone_name):
        for name, frame in self.zone_frames.items():
            ctx = frame.get_style_context()
            if name == zone_name:
                ctx.add_class("drag-hover")
            else:
                ctx.remove_class("drag-hover")
        Gdk.drag_status(context, Gdk.DragAction.MOVE, time)
        return True

    def _on_drag_leave(self, _widget, _context, _time, zone_name):
        frame = self.zone_frames.get(zone_name)
        if frame is not None:
            frame.get_style_context().remove_class("drag-hover")

    def _compute_drop_index(self, zone_name, x, y, horizontal, dragged_key):
        drop_box = self.zone_boxes[zone_name]
        frame = self.zone_frames[zone_name]
        children = [
            c for c in drop_box.get_children()
            if is_valid_key(getattr(c, "mod_key", "") or "")
            and getattr(c, "mod_key", None) != dragged_key
        ]
        if not children:
            return 0

        idx = len(children)
        for i, child in enumerate(children):
            alloc = child.get_allocation()
            translated = child.translate_coordinates(frame, 0, 0)
            if translated is None:
                continue
            cx, cy = translated
            if horizontal:
                mid = cx + alloc.width / 2.0
                if x < mid:
                    return i
            else:
                mid = cy + alloc.height / 2.0
                if y < mid:
                    return i
        return idx

    def _on_drag_data_received(self, _widget, context, x, y, selection_data, _info, time, zone_name, horizontal):
        mod_key = (selection_data.get_text() or "").strip()
        if not is_valid_key(mod_key):
            Gtk.drag_finish(context, False, False, time)
            return

        insert_idx = self._compute_drop_index(zone_name, x, y, horizontal, mod_key)
        for lst in self.zone_lists.values():
            if mod_key in lst:
                lst.remove(mod_key)

        target_list = self.zone_lists[zone_name]
        insert_idx = max(0, min(insert_idx, len(target_list)))
        target_list.insert(insert_idx, mod_key)

        frame = self.zone_frames.get(zone_name)
        if frame is not None:
            frame.get_style_context().remove_class("drag-hover")

        self._render_all_zones()
        title = self._block_display_meta(mod_key)["title"]
        label_zone = "Hidden" if zone_name == "hidden" else zone_name.capitalize()
        self._persist_and_reload(
            f"Moved {title} -> {label_zone} · Waybar reloaded"
        )
        Gtk.drag_finish(context, True, False, time)

    def _on_reset(self, _btn):
        self.zone_lists = {z: list(mods) for z, mods in DEFAULT_LAYOUT.items()}
        self.bar_spacers = {}
        self.module_spacing = 4
        self._syncing_slider = True
        self.spacing_scale.set_value(4)
        self.spacing_val_lbl.set_text("4px")
        self._syncing_slider = False
        self._render_all_zones()
        self._persist_and_reload("Reset Waybar layout, spacers & spacing to defaults · Waybar reloaded")

    def _on_key_press(self, _widget, event):
        if event.keyval == Gdk.KEY_Escape:
            self.close()
            return True
        return False


def main():
    win = BarStudioWindow()
    win.show_all()
    Gtk.main()


if __name__ == "__main__":
    main()
