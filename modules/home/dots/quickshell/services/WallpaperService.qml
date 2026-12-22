pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import ".."

// Scans ~/Pictures/Wallpapers and applies wallpapers cleanly via awww + apply-palette.sh
// (NEVER calls eww-wayland/scripts/settings-ctl.sh so legacy Waybar is never relaunched).
Singleton {
    id: root

    property var wallpapers: []
    property bool scanning: false
    property string activePath: Theme.sourceWallpaper

    Connections {
        target: Theme
        function onRecoloured() {
            if (Theme.sourceWallpaper !== "")
                root.activePath = Theme.sourceWallpaper;
        }
    }

    function refresh() {
        if (scanProc.running)
            return;
        root.scanning = true;
        scanProc.command = [
            "sh", "-c",
            "dir=\"$1\"; [ -d \"$dir\" ] || { printf '[]\\n'; exit 0; }; " +
            "find \"$dir\" -maxdepth 2 -type f \\( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.webp' -o -iname '*.avif' -o -iname '*.bmp' \\) | LC_ALL=C sort | " +
            "jq -R -s 'split(\"\\n\") | map(select(length > 0)) | map({path: ., name: (split(\"/\") | last | sub(\"\\\\.[^.]+$\"; \"\"))})'",
            "arzon-wp-scan", Prefs.wallpaperDir
        ];
        scanProc.running = true;
    }

    function apply(imgPath) {
        const clean = (imgPath || "").trim();
        if (!clean)
            return;
        root.activePath = clean;
        const applyScript = ThemeBridge.applyScript;
        Quickshell.execDetached([
            "sh", "-c",
            "if command -v awww >/dev/null 2>&1; then awww img \"$1\" --transition-type grow --transition-duration 0.6; " +
            "elif command -v swww >/dev/null 2>&1; then swww img \"$1\" --transition-type grow --transition-duration 0.6; fi; " +
            "\"$2\" \"$1\"",
            "arzon-wp-apply", clean, applyScript
        ]);
    }

    Process {
        id: scanProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.scanning = false;
                const raw = text.trim();
                if (!raw)
                    return;
                try {
                    const arr = JSON.parse(raw);
                    if (Array.isArray(arr))
                        root.wallpapers = arr;
                } catch (e) {
                }
            }
        }
    }

    Component.onCompleted: root.refresh()
}
