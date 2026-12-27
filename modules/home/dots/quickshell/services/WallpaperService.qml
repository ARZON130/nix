pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import ".."

// Scans ~/Pictures/Wallpapers via scripts/wp-thumbs.sh (disk-backed 480px WebP thumbnails
// + hue/saturation/mtime metadata warmed lazily at nice -n 19 outside Game Mode/fullscreen),
// tracks favorites in Prefs.qml, provides color/orientation/sort helpers, and applies
// wallpapers cleanly via awww + ThemeBridge.
Singleton {
    id: root

    readonly property string thumbScript: Quickshell.shellPath("scripts/wp-thumbs.sh")

    // 13 color filter buckets matching skwd-wall (12x30° HSL slices + neutral/mono = 99)
    readonly property var colorBuckets: [
        { bucket: 0,  label: "Red",     color: "#df3636" },
        { bucket: 1,  label: "Orange",  color: "#e28b32" },
        { bucket: 2,  label: "Yellow",  color: "#e0df32" },
        { bucket: 3,  label: "Lime",    color: "#86dc2f" },
        { bucket: 4,  label: "Green",   color: "#29cc48" },
        { bucket: 5,  label: "Mint",    color: "#24cc8a" },
        { bucket: 6,  label: "Cyan",    color: "#23d0d0" },
        { bucket: 7,  label: "Azure",   color: "#328ae2" },
        { bucket: 8,  label: "Blue",    color: "#4a56e8" },
        { bucket: 9,  label: "Purple",  color: "#9442e5" },
        { bucket: 10, label: "Magenta", color: "#dd3ce0" },
        { bucket: 11, label: "Pink",    color: "#e2398e" },
        { bucket: 99, label: "Mono",    color: "#8a8a94" }
    ]

    readonly property var sortModes: [
        { id: "hue",    label: "Color",  icon: "󰏘" },
        { id: "recent", label: "Recent", icon: "󰥔" },
        { id: "res",    label: "Res",    icon: "󰩨" },
        { id: "name",   label: "A–Z",    icon: "󰒽" }
    ]

    readonly property var orientModes: [
        { id: "all",  label: "All",  icon: "󰋩" },
        { id: "wide", label: "Wide", icon: "󰍹" },
        { id: "tall", label: "Tall", icon: "󰏲" }
    ]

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

    function colorLabel(bucket) {
        const b = Math.round(Number(bucket));
        if (b === -1)
            return "All";
        for (let i = 0; i < root.colorBuckets.length; i++) {
            if (root.colorBuckets[i].bucket === b)
                return root.colorBuckets[i].label;
        }
        return "All";
    }

    function cycleColorFilter(current, delta) {
        const order = [-1, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 99];
        const cur = Math.round(Number(current));
        const idx = order.indexOf(cur);
        const step = delta < 0 ? -1 : 1;
        if (idx === -1)
            return step < 0 ? 99 : 0;
        return order[(idx + step + order.length) % order.length];
    }

    function sortInfo(mode) {
        const m = String(mode || "hue");
        for (let i = 0; i < root.sortModes.length; i++) {
            if (root.sortModes[i].id === m)
                return root.sortModes[i];
        }
        return root.sortModes[0];
    }

    function cycleSortMode(current, delta) {
        const m = String(current || "hue");
        let idx = 0;
        for (let i = 0; i < root.sortModes.length; i++) {
            if (root.sortModes[i].id === m) {
                idx = i;
                break;
            }
        }
        const step = delta < 0 ? -1 : 1;
        return root.sortModes[(idx + step + root.sortModes.length) % root.sortModes.length].id;
    }

    function orientInfo(mode) {
        const m = String(mode || "all");
        for (let i = 0; i < root.orientModes.length; i++) {
            if (root.orientModes[i].id === m)
                return root.orientModes[i];
        }
        return root.orientModes[0];
    }

    function cycleOrientMode(current) {
        const m = String(current || "all");
        let idx = 0;
        for (let i = 0; i < root.orientModes.length; i++) {
            if (root.orientModes[i].id === m) {
                idx = i;
                break;
            }
        }
        return root.orientModes[(idx + 1) % root.orientModes.length].id;
    }

    function _normalizeEntry(raw) {
        if (!raw || typeof raw !== "object")
            return null;
        let w = (typeof raw.width === "number" && isFinite(raw.width)) ? Math.max(0, Math.round(raw.width)) : 0;
        let h = (typeof raw.height === "number" && isFinite(raw.height)) ? Math.max(0, Math.round(raw.height)) : 0;
        const dimsStr = String(raw.dims || "");
        if ((w <= 0 || h <= 0) && dimsStr !== "") {
            const parts = dimsStr.split(/[x×X]/);
            if (parts.length === 2) {
                const pw = parseInt(parts[0], 10);
                const ph = parseInt(parts[1], 10);
                if (!isNaN(pw) && pw > 0 && !isNaN(ph) && ph > 0) {
                    w = pw;
                    h = ph;
                }
            }
        }
        const rawHue = (typeof raw.hue === "number" && isFinite(raw.hue)) ? Math.round(raw.hue) : -1;
        const hue = (rawHue === 99 || (rawHue >= 0 && rawHue <= 11)) ? rawHue : -1;
        const sat = (typeof raw.sat === "number" && isFinite(raw.sat)) ? Math.max(0, Math.min(100, Math.round(raw.sat))) : 0;
        const mtime = (typeof raw.mtime === "number" && isFinite(raw.mtime)) ? Math.max(0, Math.round(raw.mtime)) : 0;
        return {
            path: String(raw.path || ""),
            name: String(raw.name || ""),
            ext: String(raw.ext || ""),
            dims: dimsStr,
            width: w,
            height: h,
            thumb: String(raw.thumb || ""),
            hue: hue,
            sat: sat,
            mtime: mtime
        };
    }

    function filterAndSort(items, opts) {
        const list = Array.isArray(items) ? items : [];
        const cfg = opts || {};
        const favs = Array.isArray(cfg.favorites) ? cfg.favorites : (Prefs.favoriteWallpapers || []);
        const favOnly = !!cfg.favoritesOnly;
        const q = String(cfg.query || "").trim().toLowerCase();
        const colorFilter = (typeof cfg.colorFilter === "number" && isFinite(cfg.colorFilter))
            ? Math.round(cfg.colorFilter) : -1;
        const orient = String(cfg.orientFilter || "all");
        const sortMode = String(cfg.sortMode || Prefs.wallpaperSortMode || "hue");

        const out = [];
        for (let i = 0; i < list.length; i++) {
            const w = list[i];
            if (!w || !w.path)
                continue;
            if (favOnly && favs.indexOf(w.path) === -1)
                continue;
            if (colorFilter !== -1 && w.hue !== colorFilter)
                continue;
            if (orient === "wide" && !(w.width > 0 && w.width >= w.height))
                continue;
            if (orient === "tall" && !(w.height > 0 && w.height > w.width))
                continue;
            if (q && String(w.name || "").toLowerCase().indexOf(q) === -1)
                continue;
            out.push(w);
        }

        if (sortMode === "recent") {
            out.sort((a, b) => (b.mtime - a.mtime) || a.name.localeCompare(b.name));
        } else if (sortMode === "res") {
            out.sort((a, b) => {
                const areaDiff = (b.width * b.height) - (a.width * a.height);
                if (areaDiff !== 0)
                    return areaDiff;
                if (b.width !== a.width)
                    return b.width - a.width;
                if (b.mtime !== a.mtime)
                    return b.mtime - a.mtime;
                return a.name.localeCompare(b.name);
            });
        } else if (sortMode === "name") {
            out.sort((a, b) => a.name.localeCompare(b.name));
        } else {
            // "hue": 0..11 chromatic wheel -> 99 mono -> -1 unknown; tie-break by sat desc then name
            out.sort((a, b) => {
                const ra = (a.hue >= 0 && a.hue <= 11) ? a.hue : (a.hue === 99 ? 100 : 200);
                const rb = (b.hue >= 0 && b.hue <= 11) ? b.hue : (b.hue === 99 ? 100 : 200);
                if (ra !== rb)
                    return ra - rb;
                if (b.sat !== a.sat)
                    return b.sat - a.sat;
                return a.name.localeCompare(b.name);
            });
        }

        return out;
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

    // 480ms debounce for live wallpaper image switching while browsing (prevents overlapping diagonal transitions)
    Timer {
        id: liveImgDebounce
        interval: 480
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

    readonly property var awwwTransitions: ["wipe", "grow", "fade", "center", "outer", "wave"]
    property string _lastTransition: ""

    function pickRandomTransition() {
        const pool = root.awwwTransitions;
        if (!pool || pool.length === 0)
            return "grow";
        let idx = Math.floor(Math.random() * pool.length);
        let choice = pool[idx];
        if (pool.length > 1 && choice === root._lastTransition) {
            idx = (idx + 1 + Math.floor(Math.random() * (pool.length - 1))) % pool.length;
            choice = pool[idx];
        }
        root._lastTransition = choice;
        return choice;
    }

    function applyImageOnly(imgPath) {
        const clean = (imgPath || "").trim();
        if (!clean)
            return;
        const tr = root.pickRandomTransition();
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
        if (!clean)
            return;
        if (clean === root.activePath) {
            liveImgDebounce.stop();
            livePaletteDebounce.stop();
            root._pendingLiveImg = "";
            root._pendingLivePalette = "";
            return;
        }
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
                        const normalized = [];
                        let missing = false;
                        for (let i = 0; i < arr.length; i++) {
                            const entry = root._normalizeEntry(arr[i]);
                            if (!entry || !entry.path)
                                continue;
                            normalized.push(entry);
                            if (!entry.thumb || entry.hue === -1)
                                missing = true;
                        }
                        root.wallpapers = normalized;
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
