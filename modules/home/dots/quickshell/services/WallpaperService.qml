pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import ".."

// Scans ~/Pictures/Wallpapers via scripts/wp-thumbs.sh (disk-backed 480px WebP thumbnails
// warmed lazily at nice -n 19 outside Game Mode/fullscreen), tracks favorites in Prefs.qml,
// and applies wallpapers cleanly via awww + ThemeBridge.
Singleton {
    id: root

    readonly property string thumbScript: Quickshell.shellPath("scripts/wp-thumbs.sh")

    property var wallpapers: []
    property bool scanning: false
    property bool warmingThumbs: false
    property bool _needsWarm: false
    property string activePath: Theme.sourceWallpaper
    property string _pendingLiveImg: ""
    property string _pendingLivePalette: ""

    readonly property bool warmAllowed: !HardwareService.gameMode
        && !HyprService.activeFullscreen
        && !HyprService.screenLocked

    readonly property int favoriteCount: {
        const favs = Prefs.favoriteWallpapers || [];
        const list = root.wallpapers || [];
        if (favs.length === 0 || list.length === 0)
            return 0;
        let c = 0;
        for (let i = 0; i < list.length; i++) {
            if (list[i] && favs.indexOf(list[i].path) !== -1)
                c++;
        }
        return c;
    }

    function thumbFor(path) {
        const clean = String(path || "").trim();
        if (!clean)
            return "";
        const list = root.wallpapers || [];
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].path === clean)
                return (list[i].thumb && list[i].thumb !== "") ? list[i].thumb : clean;
        }
        return clean;
    }

    function isFavorite(path) {
        return Prefs.isFavoriteWallpaper(path);
    }

    function toggleFavorite(path) {
        return Prefs.toggleFavoriteWallpaper(path);
    }

    onWarmAllowedChanged: {
        if (root.warmAllowed && root._needsWarm)
            root.warmMissingThumbs();
    }

    Connections {
        target: Theme
        function onRecoloured() {
            if (Theme.sourceWallpaper !== "")
                root.activePath = Theme.sourceWallpaper;
        }
    }

    // 200ms debounce for live wallpaper image switching while browsing
    Timer {
        id: liveImgDebounce
        interval: 200
        repeat: false
        onTriggered: {
            const p = root._pendingLiveImg;
            root._pendingLiveImg = "";
            if (p !== "")
                root.applyImageOnly(p);
        }
    }

    // 600ms debounce for matugen palette extraction (prevents burst re-extraction on fast scroll)
    Timer {
        id: livePaletteDebounce
        interval: 600
        repeat: false
        onTriggered: {
            const p = root._pendingLivePalette;
            root._pendingLivePalette = "";
            if (p !== "" && Prefs.colorMode === "wallpaper")
                ThemeBridge.applyWallpaper(p);
        }
    }

    function refresh() {
        if (scanProc.running)
            return;
        root.scanning = true;
        scanProc.command = [root.thumbScript, "scan", Prefs.wallpaperDir];
        scanProc.running = true;
    }

    function warmMissingThumbs() {
        if (warmProc.running)
            return;
        if (!root.warmAllowed) {
            root._needsWarm = true;
            return;
        }
        root._needsWarm = false;
        root.warmingThumbs = true;
        warmProc.command = [root.thumbScript, "warm", Prefs.wallpaperDir];
        warmProc.running = true;
    }

    function applyImageOnly(imgPath) {
        const clean = (imgPath || "").trim();
        if (!clean)
            return;
        const tr = (Prefs.wallpaperTransition === "wipe" || Prefs.wallpaperTransition === "grow"
                 || Prefs.wallpaperTransition === "fade" || Prefs.wallpaperTransition === "center")
                 ? Prefs.wallpaperTransition : "grow";
        root.activePath = clean;
        Quickshell.execDetached([
            "sh", "-c",
            "if command -v awww >/dev/null 2>&1; then awww img \"$1\" --transition-type \"$2\" --transition-duration 0.45; " +
            "elif command -v swww >/dev/null 2>&1; then swww img \"$1\" --transition-type \"$2\" --transition-duration 0.45; fi",
            "arzon-wp-apply", clean, tr
        ]);
    }

    function previewLive(imgPath) {
        const clean = (imgPath || "").trim();
        if (!clean || clean === root.activePath)
            return;
        root._pendingLiveImg = clean;
        liveImgDebounce.restart();
        if (Prefs.colorMode === "wallpaper") {
            root._pendingLivePalette = clean;
            livePaletteDebounce.restart();
        } else {
            livePaletteDebounce.stop();
            root._pendingLivePalette = "";
        }
    }

    function commitLive() {
        if (liveImgDebounce.running) {
            liveImgDebounce.stop();
            const p = root._pendingLiveImg;
            root._pendingLiveImg = "";
            if (p !== "")
                root.applyImageOnly(p);
        }
        if (livePaletteDebounce.running) {
            livePaletteDebounce.stop();
            const pp = root._pendingLivePalette;
            root._pendingLivePalette = "";
            if (pp !== "" && Prefs.colorMode === "wallpaper")
                ThemeBridge.applyWallpaper(pp);
        }
    }

    function apply(imgPath) {
        const clean = (imgPath || "").trim();
        if (!clean)
            return;
        liveImgDebounce.stop();
        livePaletteDebounce.stop();
        root._pendingLiveImg = "";
        root._pendingLivePalette = "";
        root.applyImageOnly(clean);
        ThemeBridge.applyWallpaper(clean);
    }

    Component.onDestruction: {
        liveImgDebounce.stop();
        livePaletteDebounce.stop();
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
                    if (Array.isArray(arr)) {
                        root.wallpapers = arr;
                        let missing = false;
                        for (let i = 0; i < arr.length; i++) {
                            if (arr[i] && (!arr[i].thumb || arr[i].thumb === "")) {
                                missing = true;
                                break;
                            }
                        }
                        if (missing)
                            root.warmMissingThumbs();
                    }
                } catch (e) {
                }
            }
        }
    }

    Process {
        id: warmProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.warmingThumbs = false;
                const aborted = text.indexOf("ABORTED=gamemode") !== -1;
                if (aborted)
                    root._needsWarm = true;
                const m = text.match(/GENERATED=(\d+)/);
                const gen = m ? parseInt(m[1], 10) : 0;
                if (gen > 0)
                    root.refresh();
            }
        }
    }

    Component.onCompleted: root.refresh()
}
