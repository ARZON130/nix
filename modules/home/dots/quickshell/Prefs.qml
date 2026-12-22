pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string homeDir: Quickshell.env("HOME")
    readonly property string statePath: homeDir + "/.local/state/arzon/qs-prefs.json"
    property bool loaded: false

    // Defaults map for individual reset buttons in Hub Settings
    readonly property var defaults: ({
        barStyle: "islands",
        barPosition: "top",
        barHeight: 36,
        barTopMargin: 8,
        barSideMargin: 14,
        blurAmount: 0.22,
        cornerRadius: 14,
        fontFamily: "Iosevka Nerd Font",
        clock24h: true,
        clockSeconds: true,
        weatherCity: "Sao Luis, MA",
        weatherLat: -2.5307,
        weatherLon: -44.3068,
        launcherMode: "classic",
        dynamicFolders: true,
        cavaEnabled: true,
        cavaBars: 32,
        widgetsEnabled: false,
        widgetClock: true,
        widgetWeather: true,
        widgetCalendar: false,
        widgetMedia: true,
        widgetCava: true,
        screenshotCopy: true,
        screenshotSave: true
    })

    // Bar appearance & layout
    property string barStyle: "islands"       // "islands" | "capsule" | "full"
    property string barPosition: "top"        // "top" | "bottom"
    property int barHeight: 36
    property int barTopMargin: 8
    property int barSideMargin: 14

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

    // Launcher / Drawer mode ("classic" -> Rofi / standalone, "dock-drawer" -> unified bottom drawer)
    property string launcherMode: "classic"
    property string wallpaperDir: homeDir + "/Pictures/Wallpapers"

    // Dynamic Nautilus folder icon tinting
    property bool dynamicFolders: true

    // Audio visualizer (Cava) & Desktop Widgets
    property bool cavaEnabled: true
    property int cavaBars: 32
    property bool widgetsEnabled: false
    property bool widgetClock: true
    property bool widgetWeather: true
    property bool widgetCalendar: false
    property bool widgetMedia: true
    property bool widgetCava: true
    property var widgetPositions: ({
        clock:    { x: 40,  y: 76  },
        weather:  { x: 40,  y: 204 },
        media:    { x: 40,  y: 356 },
        cava:     { x: 40,  y: 492 },
        calendar: { x: 344, y: 76  }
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

    function widgetPos(id) {
        const p = root.widgetPositions && root.widgetPositions[id];
        if (p && typeof p.x === "number" && typeof p.y === "number")
            return p;
        return { x: 40, y: 80 };
    }

    function setWidgetPos(id, nx, ny) {
        const next = {};
        for (const k in root.widgetPositions)
            next[k] = root.widgetPositions[k];
        next[id] = { x: Math.max(8, Math.round(nx)), y: Math.max(48, Math.round(ny)) };
        root.widgetPositions = next;
        saveDebounce.restart();
    }

    function resetWidgetPositions() {
        root.widgetPositions = {
            clock:    { x: 40,  y: 76  },
            weather:  { x: 40,  y: 204 },
            media:    { x: 40,  y: 356 },
            cava:     { x: 40,  y: 492 },
            calendar: { x: 344, y: 76  }
        };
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
            dynamicFolders: root.dynamicFolders,
            cavaEnabled: root.cavaEnabled,
            cavaBars: root.cavaBars,
            widgetsEnabled: root.widgetsEnabled,
            widgetClock: root.widgetClock,
            widgetWeather: root.widgetWeather,
            widgetCalendar: root.widgetCalendar,
            widgetMedia: root.widgetMedia,
            widgetCava: root.widgetCava,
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
        if (typeof obj.dynamicFolders === "boolean")
            root.dynamicFolders = obj.dynamicFolders;
        if (typeof obj.cavaEnabled === "boolean")
            root.cavaEnabled = obj.cavaEnabled;
        if (typeof obj.cavaBars === "number")
            root.cavaBars = Math.max(12, Math.min(64, Math.round(obj.cavaBars)));
        if (typeof obj.widgetsEnabled === "boolean")
            root.widgetsEnabled = obj.widgetsEnabled;
        if (typeof obj.widgetClock === "boolean")
            root.widgetClock = obj.widgetClock;
        if (typeof obj.widgetWeather === "boolean")
            root.widgetWeather = obj.widgetWeather;
        if (typeof obj.widgetCalendar === "boolean")
            root.widgetCalendar = obj.widgetCalendar;
        if (typeof obj.widgetMedia === "boolean")
            root.widgetMedia = obj.widgetMedia;
        if (typeof obj.widgetCava === "boolean")
            root.widgetCava = obj.widgetCava;
        if (obj.widgetPositions && typeof obj.widgetPositions === "object")
            root.widgetPositions = obj.widgetPositions;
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
