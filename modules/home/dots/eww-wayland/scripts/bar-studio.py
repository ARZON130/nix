#!/usr/bin/env python3
"""Wayland wrapper for Arzon Bar Studio.

Reuses ~/.config/eww/scripts/bar-studio.py without duplicating UI code while
routing settings reloads to ~/.config/eww-wayland/scripts/settings-ctl.sh.
"""

import importlib.util
import os
import sys

SHARED_STUDIO = os.path.expanduser("~/.config/eww/scripts/bar-studio.py")
WAYLAND_SETTINGS_CTL = os.path.expanduser(
    "~/.config/eww-wayland/scripts/settings-ctl.sh"
)


def main():
    spec = importlib.util.spec_from_file_location("arzon_bar_studio_shared", SHARED_STUDIO)
    if spec is None or spec.loader is None:
        sys.stderr.write(f"Could not load shared Bar Studio at {SHARED_STUDIO}\n")
        sys.exit(1)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    mod.SETTINGS_CTL = WAYLAND_SETTINGS_CTL
    mod.main()


if __name__ == "__main__":
    main()
