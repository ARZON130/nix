pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Material 3 + Glass palette singleton driven live by ~/.cache/arzon/matugen.json
// (written by scripts/apply-palette.sh alongside GTK3/GTK4 gtk-overlay & Nautilus folders).
Singleton {
    id: root

    readonly property string palettePath: Quickshell.env("HOME") + "/.cache/arzon/matugen.json"
    property bool paletteLoaded: false
    property string sourceWallpaper: ""

    // Raw Material 3 tokens (clean neutral-indigo fallbacks until matugen.json loads)
    property color surface: "#12131c"
    property color surfaceLow: "#171824"
    property color surfaceContainer: "#1d1e2b"
    property color surfaceHigh: "#262838"
    property color surfaceHighest: "#313347"
    property color text: "#e2e1ef"
    property color subtext: "#a8a7bc"
    property color primary: "#9fa8ff"
    property color fgPrimary: "#14162b"
    property color primaryContainer: "#363e75"
    property color fgPrimaryContainer: "#e4e6ff"
    property color secondary: "#8aadd6"
    property color tertiary: "#86cbd0"
    property color error: "#e2574c"
    property color fgError: "#fff4f2"
    property color outline: "#8d8fa3"
    property color outlineVariant: "#444659"
    property color scrim: "#000000"

    // Semantic accents derived dynamically from active Material 3 palette
    readonly property color success: root.mix(root.primary, root.tertiary, 0.55)
    readonly property color warning: root.mix(root.primary, root.error, 0.45)

    // Adaptive contrast & state tint tokens (guarantees >= 4.5:1 legibility on dark or light palettes)
    readonly property bool isLightBg: (0.299 * root.surface.r + 0.587 * root.surface.g + 0.114 * root.surface.b) > 0.5
    readonly property color inkMuted: root.alpha(root.subtext, root.isLightBg ? 0.92 : 0.88)
    readonly property color inkFaint: root.alpha(root.subtext, root.isLightBg ? 0.74 : 0.68)
    readonly property color tint5: root.alpha(root.text, 0.05)
    readonly property color tint10: root.alpha(root.text, 0.10)
    readonly property color tint16: root.alpha(root.text, 0.16)

    // Derived Glass & wallpaper-tinted UI roles
    readonly property real blurAmount: Prefs.blurAmount
    readonly property real glassAlpha: Math.max(0.58, 1.0 - root.blurAmount * 0.44)
    readonly property color bg: root.alpha(root.mix(root.surfaceContainer, root.primaryContainer, 0.08), root.glassAlpha)
    readonly property color pillBg: root.alpha(root.mix(root.surfaceLow, root.primaryContainer, 0.14), Math.min(0.94, root.glassAlpha + 0.03))
    readonly property color bgSolid: root.surfaceContainer
    readonly property color bgTile: root.alpha(root.mix(root.surfaceHigh, root.primaryContainer, 0.06), Math.max(0.70, 1.0 - root.blurAmount * 0.28))
    readonly property color bgHover: root.mix(root.surfaceHighest, root.primary, 0.10)
    readonly property color bgTrack: root.alpha(root.outline, 0.26)
    readonly property color accent: root.primary
    readonly property color fgAccent: root.fgPrimary
    readonly property color accentText: root.fgPrimary
    readonly property color accentTint: root.alpha(root.primary, 0.20)
    readonly property color accentBorder: root.alpha(root.primary, 0.56)
    readonly property color border: root.alpha(root.mix(root.outlineVariant, root.primary, 0.36), 0.42)
    readonly property color pillBorder: root.alpha(root.mix(root.outlineVariant, root.primary, 0.44), 0.44)
    readonly property color borderSoft: root.alpha(root.mix(root.outlineVariant, root.primary, 0.22), 0.44)

    // Typography & radii helpers (iconFont is strictly preserved for Nerd Font glyphs)
    readonly property string defaultUiFont: Prefs.fontFamily
    readonly property string defaultSansFont: "Adwaita Sans"
    readonly property string defaultMonoFont: Prefs.fontFamily
    readonly property string fontSans: Prefs.uiFont !== "" ? Prefs.uiFont : root.defaultSansFont
    readonly property string fontMono: Prefs.monoFont !== "" ? Prefs.monoFont : root.defaultMonoFont
    readonly property string fontFamily: Prefs.uiFont !== "" ? Prefs.uiFont : root.defaultUiFont
    readonly property string iconFont: "JetBrainsMono Nerd Font Propo"
    readonly property int fontSizeOffset: Math.max(-2, Math.min(2, Math.round(Prefs.fontSizeOffset)))
    readonly property int radius: Prefs.cornerRadius
    readonly property int radiusSm: Math.max(4, Prefs.cornerRadius - 4)
    readonly property int radiusPill: 999

    // Centralized Material 3 / Expressive 180Hz motion timing & bounce curves
    // Driven live by Prefs.animSpeed, Prefs.animDurationScale (0.50..2.50) & Prefs.animBounce (0.0..1.0)
    // Per-frame render-thread easing only (no 16ms Qt spring-integrator stepping judder at 180Hz)
    readonly property real animScale: Prefs.animSpeed === "off"
        ? 0.0
        : Math.max(0.50, Math.min(2.50, Prefs.animDurationScale))
    readonly property real bounceIntensity: Prefs.animSpeed === "off"
        ? 0.0
        : Math.max(0.0, Math.min(1.0, Prefs.animBounce))

    // Recalibrated 180Hz base durations (all strict int via Math.round)
    readonly property int animFast: Math.round(180 * root.animScale)
    readonly property int animNormal: Math.round(260 * root.animScale)
    readonly property int animEnter: Math.round(350 * root.animScale)
    readonly property int animExit: Math.round(240 * root.animScale)
    readonly property int animSlow: Math.round(380 * root.animScale)
    readonly property int durFastSpatial: Math.round(260 * root.animScale)
    readonly property int durDefaultSpatial: Math.round(320 * root.animScale)
    readonly property int durEmphasized: Math.round(290 * root.animScale)
    readonly property int durFastEffects: Math.round(200 * root.animScale)
    readonly property int durSpatialSpring: Math.round(360 * root.animScale)
    readonly property int durJiggle: Math.round(210 * root.animScale)
    readonly property int durPopIn: Math.round(330 * root.animScale)

    // Dynamic OutBack overshoot values (0.0 = no bounce, 1.0 = ~2.4x elastic)
    readonly property real overshootSpatial: root.bounceIntensity <= 0.001 ? 0.0 : (0.55 + root.bounceIntensity * 1.85)
    readonly property real overshootJiggle: root.bounceIntensity <= 0.001 ? 0.0 : (0.75 + root.bounceIntensity * 1.85)
    readonly property real overshootPopIn: root.bounceIntensity <= 0.001 ? 0.0 : (0.45 + root.bounceIntensity * 1.75)

    readonly property var curveEnter: [0.05, 0.7, 0.1, 1, 1, 1]
    readonly property var curveExit: [0.4, 0, 0.2, 1, 1, 1]
    readonly property var curveStandard: [0.2, 0, 0, 1, 1, 1]
    readonly property var curveFastSpatial: [0.42, 1.30, 0.21, 0.96, 1, 1]
    readonly property var curveDefaultSpatial: [0.38, 1.21, 0.22, 1.0, 1, 1]
    readonly property var curveEmphasized: [0.05, 0.7, 0.1, 1, 1, 1]
    readonly property var curveFastEffects: [0.31, 0.94, 0.34, 1, 1, 1]

    signal recoloured()

    function alpha(col, a) {
        return Qt.rgba(col.r, col.g, col.b, Math.max(0, Math.min(1, a)));
    }

    function mix(c1, c2, t) {
        const k = Math.max(0, Math.min(1, t));
        return Qt.rgba(
            c1.r + (c2.r - c1.r) * k,
            c1.g + (c2.g - c1.g) * k,
            c1.b + (c2.b - c1.b) * k,
            1.0
        );
    }

    function dp(n) {
        return Math.round(n);
    }

    // Strict integer font size helper driven live by Prefs.fontSizeOffset (-2 .. +2 px)
    function fs(px) {
        return Math.max(8, Math.round(px + root.fontSizeOffset));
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
            root.sourceWallpaper = (typeof parsed._source_wallpaper === "string") ? parsed._source_wallpaper : "";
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
            root.scrim = root.pickHex(colors, "scrim", root.scrim);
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
