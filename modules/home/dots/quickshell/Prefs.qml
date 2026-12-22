pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string statePath: Quickshell.env("HOME") + "/.local/state/arzon/qs-prefs.json"
    property bool loaded: false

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

    // Clock & Weather (Phase 2 Clock popup: Today + Calendar)
    property bool clock24h: true
    property bool clockSeconds: true
    property string weatherCity: "Sao Luis, MA"
    property real weatherLat: -2.5307
    property real weatherLon: -44.3068

    // Launcher / Drawer mode (Phase 3/4 Hub toggle)
    property string launcherMode: "classic"   // "classic" | "dock-drawer"

    // Dynamic Nautilus folder icon tinting
    property bool dynamicFolders: true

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
            dynamicFolders: root.dynamicFolders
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
        if (typeof obj.dynamicFolders === "boolean")
            root.dynamicFolders = obj.dynamicFolders;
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
