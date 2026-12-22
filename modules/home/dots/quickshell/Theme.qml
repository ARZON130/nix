pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Material 3 + Glass palette singleton driven by ~/.cache/arzon/matugen.json
// (written by scripts/apply-palette.sh alongside GTK3/GTK4 gtk-overlay & Nautilus folders).
Singleton {
    id: root

    readonly property string palettePath: Quickshell.env("HOME") + "/.cache/arzon/matugen.json"
    property bool paletteLoaded: false

    // Raw Material 3 tokens (Editorial dark fallbacks before first matugen load)
    property color surface: "#121113"
    property color surfaceLow: "#18171a"
    property color surfaceContainer: "#1d1b1f"
    property color surfaceHigh: "#27252a"
    property color surfaceHighest: "#322f36"
    property color text: "#e6e1e5"
    property color subtext: "#a69fa8"
    property color primary: "#d7c3d5"
    property color fgPrimary: "#1d181d"
    property color primaryContainer: "#4a3c4a"
    property color fgPrimaryContainer: "#f4dff2"
    property color secondary: "#88a9d4"
    property color tertiary: "#8dc4c7"
    property color error: "#e2574c"
    property color fgError: "#fff4f2"
    property color success: "#98b88a"
    property color warning: "#e6b450"
    property color outline: "#908a94"
    property color outlineVariant: "#48444c"

    // Derived Glass & UI roles
    readonly property real blurAmount: Prefs.blurAmount
    readonly property color bg: root.alpha(root.surfaceContainer, Math.max(0.56, 1.0 - root.blurAmount * 0.48))
    readonly property color bgSolid: root.surfaceContainer
    readonly property color bgTile: root.alpha(root.surfaceHigh, Math.max(0.68, 1.0 - root.blurAmount * 0.30))
    readonly property color bgHover: root.surfaceHighest
    readonly property color bgTrack: root.alpha(root.outline, 0.24)
    readonly property color accent: root.primary
    readonly property color fgAccent: root.fgPrimary
    readonly property color accentTint: root.alpha(root.primary, 0.18)
    readonly property color accentBorder: root.alpha(root.primary, 0.52)
    readonly property color border: root.alpha(root.outline, 0.24)
    readonly property color borderSoft: root.alpha(root.outlineVariant, 0.45)

    // Typography & radii helpers
    readonly property string fontFamily: Prefs.fontFamily
    readonly property string iconFont: "JetBrainsMono Nerd Font Propo"
    readonly property int radius: Prefs.cornerRadius
    readonly property int radiusSm: Math.max(4, Prefs.cornerRadius - 4)
    readonly property int radiusPill: 999

    signal recoloured()

    function alpha(col, a) {
        return Qt.rgba(col.r, col.g, col.b, Math.max(0, Math.min(1, a)));
    }

    function dp(n) {
        return Math.round(n);
    }

    function pickHex(map, key, fallback) {
        if (!map || typeof map !== "object")
            return fallback;
        const entry = map[key];
        if (typeof entry === "string" && entry.length >= 4)
            return entry;
        if (entry && typeof entry === "object") {
            if (typeof entry.dark === "string")
                return entry.dark;
            if (entry.dark && typeof entry.dark === "object" && typeof entry.dark.color === "string")
                return entry.dark.color;
            if (typeof entry.default === "string")
                return entry.default;
            if (entry.default && typeof entry.default === "object" && typeof entry.default.color === "string")
                return entry.default.color;
            if (typeof entry.color === "string")
                return entry.color;
        }
        return fallback;
    }

    function applyMatugenJson(text) {
        try {
            const parsed = JSON.parse(text);
            const colors = (parsed.colors && parsed.colors.dark) ? parsed.colors.dark
                         : (parsed.colors ? parsed.colors : parsed);
            root.surface = root.pickHex(colors, "surface", root.surface);
            root.surfaceLow = root.pickHex(colors, "surface_container_low", root.surfaceLow);
            root.surfaceContainer = root.pickHex(colors, "surface_container", root.surfaceContainer);
            root.surfaceHigh = root.pickHex(colors, "surface_container_high", root.surfaceHigh);
            root.surfaceHighest = root.pickHex(colors, "surface_container_highest", root.surfaceHighest);
            root.text = root.pickHex(colors, "on_surface", root.text);
            root.subtext = root.pickHex(colors, "on_surface_variant", root.subtext);
            root.primary = root.pickHex(colors, "primary", root.primary);
            root.fgPrimary = root.pickHex(colors, "on_primary", root.fgPrimary);
            root.primaryContainer = root.pickHex(colors, "primary_container", root.primaryContainer);
            root.fgPrimaryContainer = root.pickHex(colors, "on_primary_container", root.fgPrimaryContainer);
            root.secondary = root.pickHex(colors, "secondary", root.secondary);
            root.tertiary = root.pickHex(colors, "tertiary", root.tertiary);
            root.error = root.pickHex(colors, "error", root.error);
            root.fgError = root.pickHex(colors, "on_error", root.fgError);
            root.outline = root.pickHex(colors, "outline", root.outline);
            root.outlineVariant = root.pickHex(colors, "outline_variant", root.outlineVariant);
            root.paletteLoaded = true;
            root.recoloured();
        } catch (e) {
        }
    }

    FileView {
        id: paletteFile
        path: root.palettePath
        watchChanges: true
        printErrors: false
        onLoaded: root.applyMatugenJson(paletteFile.text())
        onFileChanged: paletteFile.reload()
    }
}
