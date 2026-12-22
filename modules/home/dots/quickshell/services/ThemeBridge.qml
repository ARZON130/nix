pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import ".."

// Bridges wallpaper/theme selection -> Matugen M3 JSON -> Theme.qml + gtk-overlay + Hyprlock + Nautilus folders.
Singleton {
    id: root

    readonly property string applyScript: Quickshell.shellPath("scripts/apply-palette.sh")
    property bool busy: false
    property string lastWallpaper: ""

    function applyWallpaper(wallPath) {
        const args = [root.applyScript];
        if (wallPath && String(wallPath).trim() !== "") {
            root.lastWallpaper = String(wallPath).trim();
            args.push("--wallpaper", root.lastWallpaper);
        }
        if (!Prefs.dynamicFolders)
            args.push("--no-folders");
        syncProc.command = args;
        root.busy = true;
        syncProc.running = true;
    }

    function syncCurrent() {
        root.applyWallpaper("");
    }

    Process {
        id: syncProc
        running: false
        onExited: root.busy = false
    }
}
