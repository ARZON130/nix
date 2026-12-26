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
    property string _pendingPreset: ""

    function applyPreset(presetId) {
        const pid = String(presetId || Prefs.colorPreset || "tokyo-night").trim();
        if (!pid)
            return;
        Theme.applyPreset(pid);
        if (syncProc.running) {
            root._pendingPreset = pid;
            root._pendingWallpaper = "";
            return;
        }
        const args = [root.applyScript, "--preset", pid];
        if (!Prefs.dynamicFolders)
            args.push("--no-folders");
        syncProc.command = args;
        root.busy = true;
        syncProc.running = true;
    }

    function selectPreset(presetId) {
        const pid = String(presetId || "tokyo-night").trim();
        Prefs.set("colorPreset", pid);
        Prefs.set("colorMode", "preset");
        root.applyPreset(pid);
    }

    function setColorMode(mode) {
        const next = (mode === "preset") ? "preset" : "wallpaper";
        Prefs.set("colorMode", next);
        if (next === "preset") {
            root.applyPreset(Prefs.colorPreset);
        } else {
            const wp = WallpaperService.activePath || root.lastWallpaper || Theme.sourceWallpaper || "";
            root._runWallpaperSync(wp);
        }
    }

    function _runWallpaperSync(wallPath) {
        const clean = (wallPath && String(wallPath).trim() !== "") ? String(wallPath).trim() : "";
        if (syncProc.running) {
            root._pendingWallpaper = clean;
            root._pendingPreset = "";
            return;
        }
        const args = [root.applyScript, "--force-wallpaper"];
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

    function applyWallpaper(wallPath) {
        const clean = (wallPath && String(wallPath).trim() !== "") ? String(wallPath).trim() : "";
        if (clean !== "")
            root.lastWallpaper = clean;
        // In Fixed Scheme mode, changing wallpaper NEVER overwrites the active color preset
        if (Prefs.colorMode === "preset")
            return;
        root._runWallpaperSync(clean);
    }

    function syncCurrent() {
        if (Prefs.colorMode === "preset") {
            root.applyPreset(Prefs.colorPreset);
            return;
        }
        root._runWallpaperSync(WallpaperService.activePath || root.lastWallpaper || "");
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
            if (root._pendingPreset !== "") {
                const np = root._pendingPreset;
                root._pendingPreset = "";
                root.applyPreset(np);
            } else if (root._pendingWallpaper !== "") {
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
            "rc=\"$HOME/.local/state/arzon/rofi-colors.rasi\"; mj=\"$HOME/.cache/arzon/matugen.json\"; " +
            "if [ ! -s \"$rc\" ] || ! grep -q 'apply-palette.sh' \"$rc\" 2>/dev/null || ( [ -s \"$mj\" ] && [ \"$mj\" -nt \"$rc\" ] ); then rofi_stale=1; fi; " +
            "printf '%s\\t%s' \"$w\" \"$rofi_stale\""
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.trim().split("\t");
                const detected = (parts[0] || "").trim();
                const rofiStale = (parts[1] || "0").trim() === "1";
                if (!detected) {
                    if (Prefs.colorMode === "preset") {
                        if (rofiStale)
                            root.applyPreset(Prefs.colorPreset);
                    } else if (rofiStale) {
                        root.syncFromJson();
                    }
                    return;
                }
                if (Prefs.colorMode === "preset") {
                    root.lastWallpaper = detected;
                    if (WallpaperService.activePath === "")
                        WallpaperService.activePath = detected;
                    if (rofiStale || detectProc.forceOnMatch)
                        root.applyPreset(Prefs.colorPreset);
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

    // Low-frequency fallback wallpaper watcher (FileView inotify handles instant sync; 0% CPU in preset/fullscreen/Game Mode/LockScreen)
    Timer {
        id: wallpaperWatchTimer
        interval: 120000
        repeat: true
        running: Prefs.colorMode === "wallpaper" && !HyprService.activeFullscreen && !HardwareService.gameMode && !HyprService.screenLocked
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
