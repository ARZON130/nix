pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string homeDir: Quickshell.env("HOME")
    readonly property string statePath: homeDir + "/.local/state/arzon/qs-prefs.json"
    property bool loaded: false
    // Runtime-only flag (not persisted): disables widget geometry easing during live drag/resize
    property bool widgetInteracting: false

    // Defaults map for individual reset buttons in Hub Settings
    readonly property var defaults: ({
        barStyle: "islands",
        barPosition: "top",
        barHeight: 36,
        barTopMargin: 8,
        barSideMargin: 14,
        barLogoMode: "icon",
        barLogoIcon: "",
        barLogoImagePath: "",
        workspaceCount: 6,
        blurAmount: 0.22,
        cornerRadius: 14,
        fontFamily: "Iosevka Nerd Font",
        clock24h: true,
        clockSeconds: true,
        weatherCity: "Sao Luis, MA",
        weatherLat: -2.5307,
        weatherLon: -44.3068,
        launcherMode: "classic",
        wallpaperViewMode: "carousel",
        dynamicFolders: true,
        notifMode: "popups",
        soundNotif: true,
        soundRec: true,
        masterBoost: false,
        cavaEnabled: true,
        cavaBars: 32,
        widgetsEnabled: false,
        widgetClock: true,
        widgetAnalogClock: false,
        widgetWeather: true,
        widgetMedia: true,
        widgetCava: true,
        widgetCalendar: false,
        widgetSystem: false,
        widgetNotes: false,
        widgetNotesText: "",
        screenshotCopy: true,
        screenshotSave: true
    })

    readonly property var defaultWidgetGeoms: ({
        clock:       { x: 40,  y: 76,  w: 280, h: 112, minW: 190, minH: 84,  maxW: 520, maxH: 240 },
        analogClock: { x: 344, y: 76,  w: 196, h: 196, minW: 140, minH: 140, maxW: 360, maxH: 360 },
        weather:     { x: 40,  y: 204, w: 280, h: 136, minW: 210, minH: 108, maxW: 480, maxH: 260 },
        media:       { x: 40,  y: 356, w: 300, h: 144, minW: 240, minH: 118, maxW: 520, maxH: 240 },
        cava:        { x: 40,  y: 516, w: 300, h: 100, minW: 200, minH: 72,  maxW: 640, maxH: 240 },
        calendar:    { x: 344, y: 288, w: 256, h: 224, minW: 216, minH: 196, maxW: 420, maxH: 380 },
        system:      { x: 616, y: 76,  w: 312, h: 138, minW: 244, minH: 112, maxW: 520, maxH: 220 },
        notes:       { x: 616, y: 230, w: 280, h: 196, minW: 200, minH: 120, maxW: 520, maxH: 420 }
    })

    // Bar appearance & layout
    property string barStyle: "islands"       // "islands" | "capsule" | "full"
    property string barPosition: "top"        // "top" | "bottom"
    property int barHeight: 36
    property int barTopMargin: 8
    property int barSideMargin: 14
    property string barLogoMode: "icon"       // "icon" | "image"
    property string barLogoIcon: ""
    property string barLogoImagePath: ""
    property int workspaceCount: 6            // 1..10 fixed workspaces shown on bar

    // Glass, typography & shape
    property real blurAmount: 0.22            // 0.0 (opaque) .. 1.0 (heavy glass)
    property int cornerRadius: 14
    property string fontFamily: "Iosevka Nerd Font"

    // Clock & Weather (Clock popup: Today + Calendar)
    property bool clock24h: true
    property bool clockSeconds: true
    property string weatherCity: "Sao Luis, MA"
    property real weatherLat: -2.5307
    property real weatherLon: -44.3068

    // Launcher / Wallpaper Picker
    property string launcherMode: "classic"
    property string wallpaperDir: homeDir + "/Pictures/Wallpapers"
    property string wallpaperViewMode: "carousel"   // "carousel" | "grid" | "list"

    // Dynamic Nautilus folder icon tinting
    property bool dynamicFolders: true

    // Notifications & Sounds
    property string notifMode: "popups"             // "popups" | "panel" | "dnd"
    property bool soundNotif: true
    property bool soundRec: true

    // Per-device / per-app independent 150% audio boost
    property bool masterBoost: false
    property var appBoostMap: ({})                  // { "<appKey>": true }

    // Audio visualizer (Cava) & Desktop Widgets
    property bool cavaEnabled: true
    property int cavaBars: 32
    property bool widgetsEnabled: false
    property bool widgetClock: true
    property bool widgetAnalogClock: false
    property bool widgetWeather: true
    property bool widgetMedia: true
    property bool widgetCava: true
    property bool widgetCalendar: false
    property bool widgetSystem: false
    property bool widgetNotes: false
    property string widgetNotesText: ""
    property var widgetPositions: ({
        clock:       { x: 40,  y: 76,  w: 280, h: 112 },
        analogClock: { x: 344, y: 76,  w: 196, h: 196 },
        weather:     { x: 40,  y: 204, w: 280, h: 136 },
        media:       { x: 40,  y: 356, w: 300, h: 144 },
        cava:        { x: 40,  y: 516, w: 300, h: 100 },
        calendar:    { x: 344, y: 288, w: 256, h: 224 },
        system:      { x: 616, y: 76,  w: 312, h: 138 },
        notes:       { x: 616, y: 230, w: 280, h: 196 }
    })

    // Screenshot preferences
    property string screenshotDir: homeDir + "/Pictures/Screenshots"
    property bool screenshotCopy: true
    property bool screenshotSave: true

    readonly property bool barIslands: root.barStyle === "islands"
    readonly property bool barCapsule: root.barStyle === "capsule"
    readonly property bool barFull: root.barStyle === "full"
    readonly property bool barBottom: root.barPosition === "bottom"
    readonly property int effectiveTopMargin: (root.barCapsule || root.barFull) ? 0 : root.barTopMargin
    readonly property int effectiveSideMargin: root.barFull ? 0 : root.barSideMargin

    function set(key, value) {
        if (root[key] === undefined || root[key] === value)
            return;
        root[key] = value;
        saveDebounce.restart();
    }

    function resetKey(key) {
        if (root.defaults[key] === undefined)
            return;
        root.set(key, root.defaults[key]);
    }

    function isDefault(key) {
        if (root.defaults[key] === undefined)
            return true;
        if (typeof root[key] === "number" && typeof root.defaults[key] === "number")
            return Math.abs(root[key] - root.defaults[key]) < 0.005;
        return root[key] === root.defaults[key];
    }

    function widgetBounds(id) {
        const d = root.defaultWidgetGeoms[id];
        if (d)
            return d;
        return { x: 40, y: 80, w: 280, h: 120, minW: 180, minH: 80, maxW: 520, maxH: 360 };
    }

    function widgetGeom(id) {
        const b = root.widgetBounds(id);
        const p = root.widgetPositions && root.widgetPositions[id];
        const x = (p && typeof p.x === "number") ? Math.round(p.x) : b.x;
        const y = (p && typeof p.y === "number") ? Math.round(p.y) : b.y;
        const w = (p && typeof p.w === "number") ? Math.max(b.minW, Math.min(b.maxW, Math.round(p.w))) : b.w;
        const h = (p && typeof p.h === "number") ? Math.max(b.minH, Math.min(b.maxH, Math.round(p.h))) : b.h;
        return { x: x, y: y, w: w, h: h };
    }

    function widgetPos(id) {
        return root.widgetGeom(id);
    }

    function setWidgetPos(id, nx, ny) {
        const cur = root.widgetGeom(id);
        root.setWidgetGeom(id, nx, ny, cur.w, cur.h);
    }

    function setWidgetGeom(id, nx, ny, nw, nh) {
        const b = root.widgetBounds(id);
        const next = {};
        for (const k in root.widgetPositions)
            next[k] = root.widgetPositions[k];
        next[id] = {
            x: Math.max(8, Math.round(nx)),
            y: Math.max(48, Math.round(ny)),
            w: Math.max(b.minW, Math.min(b.maxW, Math.round(nw))),
            h: Math.max(b.minH, Math.min(b.maxH, Math.round(nh)))
        };
        root.widgetPositions = next;
        saveDebounce.restart();
    }

    function resetWidgetPositions() {
        const next = {};
        for (const k in root.defaultWidgetGeoms) {
            const d = root.defaultWidgetGeoms[k];
            next[k] = { x: d.x, y: d.y, w: d.w, h: d.h };
        }
        root.widgetPositions = next;
        saveDebounce.restart();
    }

    function setAppBoost(appKey, enabled) {
        const k = String(appKey || "").trim().toLowerCase();
        if (!k)
            return;
        const cur = !!(root.appBoostMap && root.appBoostMap[k]);
        if (cur === !!enabled)
            return;
        const next = {};
        for (const existing in root.appBoostMap) {
            if (root.appBoostMap[existing])
                next[existing] = true;
        }
        if (enabled)
            next[k] = true;
        else
            delete next[k];
        root.appBoostMap = next;
        saveDebounce.restart();
    }

    function cycleBarStyle() {
        const order = ["islands", "capsule", "full"];
        const idx = order.indexOf(root.barStyle);
        root.set("barStyle", order[(idx + 1) % order.length]);
    }

    function toJsonString() {
        return JSON.stringify({
            barStyle: root.barStyle,
            barPosition: root.barPosition,
            barHeight: root.barHeight,
            barTopMargin: root.barTopMargin,
            barSideMargin: root.barSideMargin,
            barLogoMode: root.barLogoMode,
            barLogoIcon: root.barLogoIcon,
            barLogoImagePath: root.barLogoImagePath,
            workspaceCount: root.workspaceCount,
            blurAmount: root.blurAmount,
            cornerRadius: root.cornerRadius,
            fontFamily: root.fontFamily,
            clock24h: root.clock24h,
            clockSeconds: root.clockSeconds,
            weatherCity: root.weatherCity,
            weatherLat: root.weatherLat,
            weatherLon: root.weatherLon,
            launcherMode: root.launcherMode,
            wallpaperDir: root.wallpaperDir,
            wallpaperViewMode: root.wallpaperViewMode,
            dynamicFolders: root.dynamicFolders,
            notifMode: root.notifMode,
            soundNotif: root.soundNotif,
            soundRec: root.soundRec,
            masterBoost: root.masterBoost,
            appBoostMap: root.appBoostMap,
            cavaEnabled: root.cavaEnabled,
            cavaBars: root.cavaBars,
            widgetsEnabled: root.widgetsEnabled,
            widgetClock: root.widgetClock,
            widgetAnalogClock: root.widgetAnalogClock,
            widgetWeather: root.widgetWeather,
            widgetCalendar: root.widgetCalendar,
            widgetMedia: root.widgetMedia,
            widgetCava: root.widgetCava,
            widgetSystem: root.widgetSystem,
            widgetNotes: root.widgetNotes,
            widgetNotesText: root.widgetNotesText,
            widgetPositions: root.widgetPositions,
            screenshotDir: root.screenshotDir,
            screenshotCopy: root.screenshotCopy,
            screenshotSave: root.screenshotSave
        }, null, 2) + "\n";
    }

    function applyParsed(obj) {
        if (!obj || typeof obj !== "object")
            return;
        if (obj.barStyle === "islands" || obj.barStyle === "capsule" || obj.barStyle === "full")
            root.barStyle = obj.barStyle;
        if (obj.barPosition === "top" || obj.barPosition === "bottom")
            root.barPosition = obj.barPosition;
        if (typeof obj.barHeight === "number")
            root.barHeight = Math.max(28, Math.min(48, Math.round(obj.barHeight)));
        if (typeof obj.barTopMargin === "number")
            root.barTopMargin = Math.max(0, Math.min(20, Math.round(obj.barTopMargin)));
        if (typeof obj.barSideMargin === "number")
            root.barSideMargin = Math.max(0, Math.min(32, Math.round(obj.barSideMargin)));
        if (obj.barLogoMode === "icon" || obj.barLogoMode === "image")
            root.barLogoMode = obj.barLogoMode;
        if (typeof obj.barLogoIcon === "string" && obj.barLogoIcon.trim() !== "")
            root.barLogoIcon = obj.barLogoIcon;
        if (typeof obj.barLogoImagePath === "string")
            root.barLogoImagePath = obj.barLogoImagePath.trim();
        if (typeof obj.workspaceCount === "number")
            root.workspaceCount = Math.max(1, Math.min(10, Math.round(obj.workspaceCount)));
        if (typeof obj.blurAmount === "number")
            root.blurAmount = Math.max(0, Math.min(1, obj.blurAmount));
        if (typeof obj.cornerRadius === "number")
            root.cornerRadius = Math.max(0, Math.min(22, Math.round(obj.cornerRadius)));
        if (typeof obj.fontFamily === "string" && obj.fontFamily.trim() !== "")
            root.fontFamily = obj.fontFamily.trim();
        if (typeof obj.clock24h === "boolean")
            root.clock24h = obj.clock24h;
        if (typeof obj.clockSeconds === "boolean")
            root.clockSeconds = obj.clockSeconds;
        if (typeof obj.weatherCity === "string" && obj.weatherCity.trim() !== "")
            root.weatherCity = obj.weatherCity.trim();
        if (typeof obj.weatherLat === "number")
            root.weatherLat = obj.weatherLat;
        if (typeof obj.weatherLon === "number")
            root.weatherLon = obj.weatherLon;
        if (obj.launcherMode === "classic" || obj.launcherMode === "dock-drawer")
            root.launcherMode = obj.launcherMode;
        if (typeof obj.wallpaperDir === "string" && obj.wallpaperDir.trim() !== "")
            root.wallpaperDir = obj.wallpaperDir.trim();
        if (obj.wallpaperViewMode === "carousel" || obj.wallpaperViewMode === "grid" || obj.wallpaperViewMode === "list")
            root.wallpaperViewMode = obj.wallpaperViewMode;
        if (typeof obj.dynamicFolders === "boolean")
            root.dynamicFolders = obj.dynamicFolders;
        if (obj.notifMode === "popups" || obj.notifMode === "panel" || obj.notifMode === "dnd")
            root.notifMode = obj.notifMode;
        if (typeof obj.soundNotif === "boolean")
            root.soundNotif = obj.soundNotif;
        if (typeof obj.soundRec === "boolean")
            root.soundRec = obj.soundRec;
        if (typeof obj.masterBoost === "boolean")
            root.masterBoost = obj.masterBoost;
        if (obj.appBoostMap && typeof obj.appBoostMap === "object") {
            const cleanBoost = {};
            for (const bk in obj.appBoostMap) {
                if (obj.appBoostMap[bk] === true)
                    cleanBoost[String(bk).toLowerCase()] = true;
            }
            root.appBoostMap = cleanBoost;
        }
        if (typeof obj.cavaEnabled === "boolean")
            root.cavaEnabled = obj.cavaEnabled;
        if (typeof obj.cavaBars === "number")
            root.cavaBars = Math.max(12, Math.min(64, Math.round(obj.cavaBars)));
        if (typeof obj.widgetsEnabled === "boolean")
            root.widgetsEnabled = obj.widgetsEnabled;
        if (typeof obj.widgetClock === "boolean")
            root.widgetClock = obj.widgetClock;
        if (typeof obj.widgetAnalogClock === "boolean")
            root.widgetAnalogClock = obj.widgetAnalogClock;
        if (typeof obj.widgetWeather === "boolean")
            root.widgetWeather = obj.widgetWeather;
        if (typeof obj.widgetCalendar === "boolean")
            root.widgetCalendar = obj.widgetCalendar;
        if (typeof obj.widgetMedia === "boolean")
            root.widgetMedia = obj.widgetMedia;
        if (typeof obj.widgetCava === "boolean")
            root.widgetCava = obj.widgetCava;
        if (typeof obj.widgetSystem === "boolean")
            root.widgetSystem = obj.widgetSystem;
        if (typeof obj.widgetNotes === "boolean")
            root.widgetNotes = obj.widgetNotes;
        if (typeof obj.widgetNotesText === "string")
            root.widgetNotesText = obj.widgetNotesText;
        if (obj.widgetPositions && typeof obj.widgetPositions === "object") {
            const merged = {};
            for (const k in root.defaultWidgetGeoms) {
                const d = root.defaultWidgetGeoms[k];
                const saved = obj.widgetPositions[k];
                if (saved && typeof saved === "object") {
                    merged[k] = {
                        x: typeof saved.x === "number" ? Math.round(saved.x) : d.x,
                        y: typeof saved.y === "number" ? Math.round(saved.y) : d.y,
                        w: typeof saved.w === "number" ? Math.max(d.minW, Math.min(d.maxW, Math.round(saved.w))) : d.w,
                        h: typeof saved.h === "number" ? Math.max(d.minH, Math.min(d.maxH, Math.round(saved.h))) : d.h
                    };
                } else {
                    merged[k] = { x: d.x, y: d.y, w: d.w, h: d.h };
                }
            }
            root.widgetPositions = merged;
        }
        if (typeof obj.screenshotDir === "string" && obj.screenshotDir.trim() !== "")
            root.screenshotDir = obj.screenshotDir.trim();
        if (typeof obj.screenshotCopy === "boolean")
            root.screenshotCopy = obj.screenshotCopy;
        if (typeof obj.screenshotSave === "boolean")
            root.screenshotSave = obj.screenshotSave;
    }

    Timer {
        id: saveDebounce
        interval: 200
        repeat: false
        onTriggered: {
            const payload = root.toJsonString();
            Quickshell.execDetached([
                "sh", "-c",
                "mkdir -p \"$(dirname \"$1\")\" && tmp=\"$1.tmp.$$\" && printf '%s' \"$2\" > \"$tmp\" && mv -f \"$tmp\" \"$1\"",
                "arzon-qs-prefs", root.statePath, payload
            ]);
        }
    }

    FileView {
        id: prefsFile
        path: root.statePath
        watchChanges: true
        printErrors: false
        onLoaded: {
            try {
                root.applyParsed(JSON.parse(prefsFile.text()));
            } catch (e) {
            }
            root.loaded = true;
        }
        onLoadFailed: {
            root.loaded = true;
            saveDebounce.restart();
        }
        onFileChanged: prefsFile.reload()
    }
}
