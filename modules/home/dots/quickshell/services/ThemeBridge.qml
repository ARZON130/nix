pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import ".."

// Bridges live wallpaper/theme changes -> Matugen M3 JSON -> Theme.qml + gtk-overlay + Hyprlock + Nautilus folders.
// Automatically detects active wallpaper on startup and watches settings.json, theme.scss & awww/swww changes.
Singleton {
    id: root

    readonly property string homeDir: Quickshell.env("HOME")
    readonly property string applyScript: Quickshell.shellPath("scripts/apply-palette.sh")
    readonly property string settingsPath: homeDir + "/.local/state/arzon/settings.json"
    readonly property string themeScssPath: homeDir + "/.local/state/arzon/theme.scss"

    property bool busy: false
    property string lastWallpaper: ""
    property string _pendingWallpaper: ""

    function applyWallpaper(wallPath) {
        const clean = (wallPath && String(wallPath).trim() !== "") ? String(wallPath).trim() : "";
        if (syncProc.running) {
            root._pendingWallpaper = clean;
            return;
        }
        const args = [root.applyScript];
        if (clean !== "") {
            root.lastWallpaper = clean;
            args.push("--wallpaper", clean);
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

    function syncFromJson() {
        if (syncProc.running)
            return;
        syncProc.command = [root.applyScript, "--json", "--no-folders"];
        root.busy = true;
        syncProc.running = true;
    }

    function checkActiveWallpaper(forceSync) {
        if (detectProc.running || syncProc.running)
            return;
        detectProc.forceOnMatch = !!forceSync;
        detectProc.running = true;
    }

    Process {
        id: syncProc
        running: false
        onExited: {
            root.busy = false;
            if (root._pendingWallpaper !== "") {
                const next = root._pendingWallpaper;
                root._pendingWallpaper = "";
                root.applyWallpaper(next);
            }
        }
    }

    // Detects active wallpaper from awww -> swww -> settings.json + whether Rofi colors are stale
    Process {
        id: detectProc
        property bool forceOnMatch: false
        command: [
            "sh", "-c",
            "w=''; " +
            "if command -v awww >/dev/null 2>&1; then w=$(timeout 1.5 awww query 2>/dev/null | sed -n 's/.*image:[[:space:]]*//p' | head -n1 | tr -d '\\r' || true); fi; " +
            "if [ -z \"$w\" ] && command -v swww >/dev/null 2>&1; then w=$(timeout 1.5 swww query 2>/dev/null | sed -n 's/.*image:[[:space:]]*//p' | head -n1 | tr -d '\\r' || true); fi; " +
            "if [ -z \"$w\" ] && [ -s \"$HOME/.local/state/arzon/settings.json\" ]; then w=$(jq -r '.wallpaper_source // \"\"' \"$HOME/.local/state/arzon/settings.json\" 2>/dev/null || true); fi; " +
            "rofi_stale=0; " +
            "rc=\"$HOME/.config/rofi/colors.rasi\"; mj=\"$HOME/.cache/arzon/matugen.json\"; " +
            "if [ ! -s \"$rc\" ] || ! grep -q 'apply-palette.sh' \"$rc\" 2>/dev/null || ( [ -s \"$mj\" ] && [ \"$mj\" -nt \"$rc\" ] ); then rofi_stale=1; fi; " +
            "printf '%s\\t%s' \"$w\" \"$rofi_stale\""
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.trim().split("\t");
                const detected = (parts[0] || "").trim();
                const rofiStale = (parts[1] || "0").trim() === "1";
                if (!detected) {
                    if (rofiStale)
                        root.syncFromJson();
                    return;
                }
                const stale = (Theme.sourceWallpaper !== detected) || (root.lastWallpaper !== detected);
                if (stale || detectProc.forceOnMatch) {
                    root.applyWallpaper(detected);
                } else if (rofiStale) {
                    root.syncFromJson();
                }
            }
        }
    }

    // Debounce external theme/wallpaper edits (e.g. wallpaper-picker.sh or settings-ctl.sh)
    Timer {
        id: externalSyncDebounce
        interval: 280
        repeat: false
        onTriggered: root.checkActiveWallpaper(true)
    }

    // Low-frequency fallback wallpaper watcher (paused during fullscreen/Game Mode/LockScreen; instant sync via FileView & WallpaperService)
    Timer {
        id: wallpaperWatchTimer
        interval: 30000
        repeat: true
        running: !HyprService.activeFullscreen && !HardwareService.gameMode && !HyprService.screenLocked
        onTriggered: root.checkActiveWallpaper(false)
    }

    FileView {
        id: settingsWatch
        path: root.settingsPath
        watchChanges: true
        printErrors: false
        onFileChanged: externalSyncDebounce.restart()
    }

    FileView {
        id: themeScssWatch
        path: root.themeScssPath
        watchChanges: true
        printErrors: false
        onFileChanged: externalSyncDebounce.restart()
    }

    Component.onCompleted: {
        // Immediate startup check: sync palette if matugen.json is missing or from a different wallpaper
        startupTimer.start();
    }

    Timer {
        id: startupTimer
        interval: 150
        repeat: false
        onTriggered: root.checkActiveWallpaper(false)
    }
}
