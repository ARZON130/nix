pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string homeDir: Quickshell.env("HOME")
    readonly property string statePath: homeDir + "/.local/state/arzon/qs-prefs.json"
    readonly property string snapshotPath: homeDir + "/.config/arzon/qs-prefs.snapshot.json"
    property bool loaded: false
    property bool hasSnapshot: false
    property string snapshotSavedAt: ""
    property string _snapshotPayload: ""
    property double _lastSelfSaveMs: 0
    // Runtime-only flag (not persisted): disables widget geometry easing during live drag/resize
    property bool widgetInteracting: false

    // Defaults map for individual reset buttons in Hub Settings
    readonly property var defaults: ({
        barStyle: "islands",
        barPosition: "top",
        barAutoHideMode: "off",
        barPopupJoin: true,
        barHeight: 36,
        barTopMargin: 8,
        barSideMargin: 14,
        barLogoMode: "icon",
        barLogoIcon: "",
        barLogoImagePath: "",
        showBarLogo: true,
        workspaceCount: 6,
        barWorkspaceStyle: "numbers",
        overviewBackend: "quickshell",
        showBarActiveWindow: true,
        showBarMedia: true,
        showBarNotif: true,
        showBarChrono: true,
        showTray: true,
        trayCompactPile: false,
        showPrivacy: true,
        mediaLayout: "card",
        musicRecapSync: true,
        blurAmount: 0.22,
        cornerRadius: 14,
        hyprGapsIn: 7,
        hyprGapsOut: 15,
        hyprBorderSize: 2,
        animSpeed: "smooth",
        animDurationScale: 1.35,
        animBounce: 0.55,
        lockBlur: 72,
        lockShowMedia: true,
        fontFamily: "JetBrainsMono Nerd Font",
        uiFont: "",
        monoFont: "",
        fontSizeOffset: 0,
        clock24h: true,
        clockSeconds: true,
        clockDateFormat: "ddd_dm",
        pomoAutoDnd: true,
        pomoFocusMin: 25,
        pomoBreakMin: 5,
        weatherUnit: "c",
        weatherCity: "",
        weatherLocation: "",
        weatherLat: 0.0,
        weatherLon: 0.0,
        weatherHideLocation: false,
        weatherAutoHideOnRec: true,
        launcherMode: "command-palette",
        launcherStyle: "morph",
        dockPillMode: "smart",
        dockShortcutBadges: true,
        dockLaunchOnWorkspace: true,
        dropZoneX: -1,
        dropZoneY: -1,
        colorMode: "wallpaper",
        colorPreset: "tokyo-night",
        wallpaperViewMode: "carousel",
        wallpaperCarouselStyle: "slices",
        wallpaperSortMode: "hue",
        wallpaperTransition: "grow",
        wallpaperLiveReload: true,
        dynamicFolders: true,
        notifMode: "popups",
        notifSound: "default",
        notifCornerBadge: false,
        notifToastDurationSec: 6,
        soundNotif: true,
        soundRec: true,
        soundScreenshot: true,
        soundMic: true,
        soundBluetooth: true,
        soundCapsLock: true,
        masterBoost: false,
        cavaEnabled: true,
        cavaBars: 32,
        widgetsEnabled: false,
        widgetClock: true,
        widgetAnalogClock: false,
        widgetClockRings: false,
        widgetShape: false,
        widgetShapeKind: "ring",
        widgetWeather: false,
        widgetMedia: true,
        widgetCava: true,
        widgetCalendar: false,
        widgetSystem: false,
        widgetNotes: false,
        widgetNotesText: "",
        screenshotCopy: true,
        screenshotSave: true,
        screenshotDelay: 0,
        recFps: 60,
        recAudioSystem: true,
        recAudioMic: false,
        kdeBindTarget: "dropzone",
        kdeSilentTransfer: true,
        phoneShareBackend: "kdeconnect",
        taildropDefaultPeer: "",
        autoPauseFullscreen: true
    })

    readonly property var defaultDockPinnedIds: [
        "steam",
        "",
        "vesktop",
        "firefox",
        "alacritty",
        "org.gnome.nautilus",
        "org.kde.kdeconnect.app",
        "",
        ""
    ]

    readonly property var defaultCcTiles: [
        { id: "network",    enabled: true },
        { id: "bluetooth",  enabled: true },
        { id: "rec",        enabled: true },
        { id: "nightlight", enabled: true },
        { id: "dnd",        enabled: true },
        { id: "huion",      enabled: true },
        { id: "tailscale",  enabled: true },
        { id: "awake",      enabled: false },
        { id: "gamemode",   enabled: false }
    ]

    readonly property var defaultWidgetGeoms: ({
        clock:       { x: 32,   y: 72,  w: 296, h: 112, minW: 196, minH: 88,  maxW: 520, maxH: 240 },
        analogClock: { x: 344,  y: 284, w: 196, h: 196, minW: 140, minH: 140, maxW: 360, maxH: 360 },
        clockRings:  { x: 344,  y: 72,  w: 196, h: 196, minW: 144, minH: 144, maxW: 360, maxH: 360 },
        shape:       { x: 556,  y: 72,  w: 140, h: 140, minW: 96,  minH: 96,  maxW: 320, maxH: 320 },
        weather:     { x: 32,   y: 200, w: 280, h: 136, minW: 210, minH: 108, maxW: 480, maxH: 260 },
        media:       { x: 32,   y: 200, w: 296, h: 148, minW: 268, minH: 138, maxW: 520, maxH: 260 },
        cava:        { x: 32,   y: 364, w: 296, h: 100, minW: 200, minH: 76,  maxW: 640, maxH: 240 },
        calendar:    { x: 1568, y: 228, w: 320, h: 236, minW: 236, minH: 214, maxW: 440, maxH: 400 },
        system:      { x: 1568, y: 72,  w: 320, h: 140, minW: 248, minH: 116, maxW: 520, maxH: 220 },
        notes:       { x: 1568, y: 480, w: 320, h: 184, minW: 204, minH: 124, maxW: 520, maxH: 420 }
    })

    // Bar appearance & layout
    property string barStyle: "islands"       // "islands" | "capsule" | "full"
    property string barPosition: "top"        // "top" | "bottom"
    property string barAutoHideMode: "off"    // "off" | "smart" | "always"
    property bool barPopupJoin: true          // Concave BarFlare join between bar/pill and open popups
    property int barHeight: 36
    property int barTopMargin: 8
    property int barSideMargin: 14
    property string barLogoMode: "icon"       // "icon" | "image"
    property string barLogoIcon: ""
    property string barLogoImagePath: ""
    property bool showBarLogo: true
    property int workspaceCount: 6            // 1..10 fixed workspaces shown on bar
    property string barWorkspaceStyle: "numbers" // "numbers" | "dots" | "kanji" | "roman" | "icons"
    property string overviewBackend: "quickshell" // "quickshell" | "hyprspace"
    property bool showBarActiveWindow: true
    property bool showBarMedia: true
    property bool showBarNotif: true
    property bool showBarChrono: true
    property bool showTray: true
    property bool trayCompactPile: false
    property bool showPrivacy: true
    property string mediaLayout: "card"       // "card" | "vinyl" | "mini"
    property bool musicRecapSync: true        // Mark mpv YouTube Music tracks watched in YT History after ~30s

    // Glass, typography, Hyprland window geometry & lock screen
    property real blurAmount: 0.22            // 0.0 (opaque) .. 1.0 (heavy glass)
    property int cornerRadius: 14
    property int hyprGapsIn: 7
    property int hyprGapsOut: 15
    property int hyprBorderSize: 2
    property string animSpeed: "smooth"       // "smooth" | "fast" | "off"
    property real animDurationScale: 1.35     // 0.50 .. 2.50 global duration multiplier
    property real animBounce: 0.55            // 0.0 .. 1.0 global overshoot/jiggle intensity
    property int lockBlur: 72                 // 0..100 lock screen blur & dim intensity
    property bool lockShowMedia: true
    property string fontFamily: "JetBrainsMono Nerd Font"
    property string uiFont: ""                // "" = System Default (Theme default UI/Sans)
    property string monoFont: ""              // "" = System Default (Theme default Mono)
    property int fontSizeOffset: 0            // -2 .. +2 px global integer font offset

    // Clock & Weather (Clock popup: Today, Calendar, Pomodoro, Timers, Stopwatch, World)
    property bool clock24h: true
    property bool clockSeconds: true
    property string clockDateFormat: "ddd_dm" // "ddd_dm" | "d_mmm" | "dmy"
    property bool pomoAutoDnd: true
    property int pomoFocusMin: 25
    property int pomoBreakMin: 5
    property string weatherUnit: "c"          // "c" | "f"
    property string weatherCity: ""           // Legacy local city label (saved in qs-prefs.json only)
    property string weatherLocation: ""       // Local city name or "lat, lon" (saved in qs-prefs.json only)
    property real weatherLat: 0.0
    property real weatherLon: 0.0
    property bool weatherHideLocation: false  // Hide city/region name across UI (shows neutral label)
    property bool weatherAutoHideOnRec: true  // Auto-hide weather location while screen recording is active

    // Launcher / Dock Pill / Wallpaper Picker
    property string launcherMode: "command-palette"   // "command-palette" | "dock-drawer" | "rofi"
    property string launcherStyle: "morph"            // "morph" | "centered"
    property string dockPillMode: "smart"             // "smart" | "always"
    property bool dockShortcutBadges: true            // Discreet 1-9 shortcut badges on pinned dock icons
    property bool dockLaunchOnWorkspace: true         // Switch to workspace N before launching unopened slot N app
    property var dockPinnedIds: [                     // 9 configurable slots (1..9); "" = empty/reserved slot
        "steam",
        "",
        "vesktop",
        "firefox",
        "alacritty",
        "org.gnome.nautilus",
        "org.kde.kdeconnect.app",
        "",
        ""
    ]
    property int dropZoneX: -1                        // -1 = centered
    property int dropZoneY: -1                        // -1 = centered
    // Color scheme mode & Wallpaper Picker
    property string colorMode: "wallpaper"            // "wallpaper" | "preset"
    property string colorPreset: "tokyo-night"        // "tokyo-night" | "catppuccin-mocha" | "kanagawa" | "rose-pine" | "gruvbox-dark" | "nord" | "oled-mono"
    property string wallpaperDir: homeDir + "/Pictures/Wallpapers"
    property string wallpaperViewMode: "carousel"   // "carousel" | "grid" | "list"
    property string wallpaperCarouselStyle: "slices" // "slices" | "cards"
    property string wallpaperSortMode: "hue"        // "hue" | "recent" | "res" | "name"
    property string wallpaperTransition: "grow"     // "wipe" | "grow" | "fade" | "center"
    property bool wallpaperLiveReload: true         // Live-apply wallpapers while browsing the picker
    property var favoriteWallpapers: []             // Persisted list of favorited wallpaper absolute paths
    property var pinnedClipboard: []                // Persisted list of pinned clipboard items ({ key, preview, isImage })

    // Dynamic Nautilus folder icon tinting
    property bool dynamicFolders: true

    // Notifications & Sounds
    property string notifMode: "popups"             // "popups" | "panel" | "dnd"
    property string notifSound: "default"           // "default" | "chime" | "glint" | "pulse" | "tap" | "none"
    property bool notifCornerBadge: false           // Show small app icon badge on notification thumbnails
    property int notifToastDurationSec: 6           // 2..15 seconds toast auto-dismiss duration
    property bool soundNotif: true
    property bool soundRec: true
    property bool soundScreenshot: true
    property bool soundMic: true
    property bool soundBluetooth: true
    property bool soundCapsLock: true

    // Customizable Control Center Quick Tiles (ordered list of { id, enabled })
    property var ccTiles: [
        { id: "network",    enabled: true },
        { id: "bluetooth",  enabled: true },
        { id: "rec",        enabled: true },
        { id: "nightlight", enabled: true },
        { id: "dnd",        enabled: true },
        { id: "huion",      enabled: true },
        { id: "tailscale",  enabled: true },
        { id: "awake",      enabled: false },
        { id: "gamemode",   enabled: false }
    ]

    // Per-device / per-app independent 150% audio boost
    property bool masterBoost: false
    property var appBoostMap: ({})                  // { "<appKey>": true }

    // Audio visualizer (Cava) & Desktop Widgets
    property bool cavaEnabled: true
    property int cavaBars: 32
    property bool widgetsEnabled: false
    property bool widgetClock: true
    property bool widgetAnalogClock: false
    property bool widgetClockRings: false
    property bool widgetShape: false
    property string widgetShapeKind: "ring"         // "dot" | "ring" | "diamond" | "square"
    property bool widgetWeather: false
    property bool widgetMedia: true
    property bool widgetCava: true
    property bool widgetCalendar: false
    property bool widgetSystem: false
    property bool widgetNotes: false
    property string widgetNotesText: ""
    property var widgetPositions: ({
        clock:       { x: 32,   y: 72,  w: 296, h: 112 },
        analogClock: { x: 344,  y: 284, w: 196, h: 196 },
        clockRings:  { x: 344,  y: 72,  w: 196, h: 196 },
        shape:       { x: 556,  y: 72,  w: 140, h: 140 },
        weather:     { x: 32,   y: 200, w: 280, h: 136 },
        media:       { x: 32,   y: 200, w: 296, h: 148 },
        cava:        { x: 32,   y: 364, w: 296, h: 100 },
        calendar:    { x: 1568, y: 228, w: 320, h: 236 },
        system:      { x: 1568, y: 72,  w: 320, h: 140 },
        notes:       { x: 1568, y: 480, w: 320, h: 184 }
    })

    // Screenshot & Screen Recording preferences
    property string screenshotDir: homeDir + "/Pictures/Screenshots"
    property bool screenshotCopy: true
    property bool screenshotSave: true
    property int screenshotDelay: 0                 // 0 | 3 | 5 seconds
    property int recFps: 60                         // 30 | 60
    property bool recAudioSystem: true
    property bool recAudioMic: false
    property string recDir: homeDir + "/Videos/Recordings"

    // KDE Connect / Taildrop Phone Share & Gaming/Performance
    property string kdeBindTarget: "dropzone"       // "dropzone" | "controlcenter"
    property bool kdeSilentTransfer: true           // Discreet background file transfers without progress popups/paths
    property string phoneShareBackend: "kdeconnect" // "kdeconnect" | "taildrop"
    property string taildropDefaultPeer: ""         // Optional preferred Tailscale peer name for Taildrop
    property bool autoPauseFullscreen: true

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

    function resetWidgetPositions(screenW, screenH) {
        root.applyWidgetPreset("default", screenW, screenH, false);
    }

    function _clampedWidgetRect(id, x, y, w, h, sw, sh) {
        const b = root.widgetBounds(id);
        const cw = Math.max(b.minW, Math.min(b.maxW, Math.round(w)));
        const ch = Math.max(b.minH, Math.min(b.maxH, Math.round(h)));
        const maxX = Math.max(8, Math.round(sw) - cw - 8);
        const maxY = Math.max(48, Math.round(sh) - ch - 8);
        return {
            x: Math.max(8, Math.min(maxX, Math.round(x))),
            y: Math.max(48, Math.min(maxY, Math.round(y))),
            w: cw,
            h: ch
        };
    }

    // Collision-free, screen-adaptive desktop widget presets ("default" | "compact" | "studio" | "focus").
    // Never includes the retired Weather widget and guarantees every active & inactive widget occupies
    // a non-overlapping rectangle clamped safely within (screenW, screenH).
    function applyWidgetPreset(presetId, screenW, screenH, applyToggles) {
        const sw = (typeof screenW === "number" && screenW >= 800) ? Math.round(screenW) : 1920;
        const sh = (typeof screenH === "number" && screenH >= 600) ? Math.round(screenH) : 1080;
        const topY = root.barBottom ? 24 : (root.barHeight + root.effectiveTopMargin + 22);
        const padX = 28;
        const gap = 16;
        const mode = String(presetId || "default").toLowerCase();
        const doToggles = (applyToggles !== false);
        const next = {};

        function put(id, x, y, w, h) {
            next[id] = root._clampedWidgetRect(id, x, y, w, h, sw, sh);
        }

        if (mode === "compact") {
            const lw = 272;
            const rw = 276;
            const lx = padX;
            const rx = Math.max(lx + lw + gap, sw - padX - rw);
            const cx = Math.min(rx - 244 - gap, lx + lw + gap);

            put("media",       lx, topY,       lw, 138);
            put("cava",        lx, topY + 154, lw, 84);
            put("calendar",    lx, topY + 254, lw, 220);

            put("system",      rx, topY,       rw, 122);
            put("notes",       rx, topY + 138, rw, 168);
            put("clockRings",  rx + Math.round((rw - 168) / 2), topY + 322, 168, 168);

            put("clock",       cx, topY,       240, 96);
            put("analogClock", cx, topY + 112, 168, 168);
            put("shape",       cx, topY + 296, 120, 120);

            if (doToggles) {
                root.widgetClock = false;
                root.widgetAnalogClock = false;
                root.widgetClockRings = true;
                root.widgetShape = false;
                root.widgetWeather = false;
                root.widgetMedia = true;
                root.widgetCava = true;
                root.widgetCalendar = true;
                root.widgetSystem = true;
                root.widgetNotes = true;
            }
        } else if (mode === "studio") {
            const lw = Math.min(344, Math.max(280, Math.round(sw * 0.19)));
            const rw = Math.min(316, Math.max(264, Math.round(sw * 0.17)));
            const lx = padX;
            const rx = Math.max(lx + lw + gap, sw - padX - rw);
            const cx = Math.min(rx - 260 - gap, lx + lw + gap);

            put("media",       lx, topY,       lw, 158);
            put("cava",        lx, topY + 174, lw, 118);
            put("system",      lx, topY + 308, lw, 144);

            put("clockRings",  rx + Math.round((rw - 204) / 2), topY, 204, 204);
            put("notes",       rx, topY + 220, rw, 232);

            put("calendar",    cx, topY,       260, 224);
            put("clock",       cx, topY + 240, 260, 108);
            put("analogClock", cx, topY + 364, 176, 176);
            put("shape",       cx + 276, topY, 132, 132);

            if (doToggles) {
                root.widgetClock = false;
                root.widgetAnalogClock = false;
                root.widgetClockRings = true;
                root.widgetShape = false;
                root.widgetWeather = false;
                root.widgetMedia = true;
                root.widgetCava = true;
                root.widgetCalendar = false;
                root.widgetSystem = true;
                root.widgetNotes = true;
            }
        } else if (mode === "focus") {
            const lw = 296;
            const rw = 304;
            const lx = padX;
            const rx = Math.max(lx + lw + gap, sw - padX - rw);
            const cx = Math.min(rx - 288 - gap, lx + lw + gap);

            put("clock",       lx, topY,       lw, 116);
            put("calendar",    lx, topY + 132, lw, 236);

            put("notes",       rx, topY,       rw, 240);
            put("system",      rx, topY + 256, rw, 138);

            put("media",       cx, topY,       288, 142);
            put("cava",        cx, topY + 158, 288, 96);
            put("clockRings",  cx, topY + 270, 184, 184);
            put("analogClock", cx + 200, topY + 270, 184, 184);
            put("shape",       cx + 304, topY, 132, 132);

            if (doToggles) {
                root.widgetClock = true;
                root.widgetAnalogClock = false;
                root.widgetClockRings = false;
                root.widgetShape = false;
                root.widgetWeather = false;
                root.widgetMedia = false;
                root.widgetCava = false;
                root.widgetCalendar = true;
                root.widgetSystem = false;
                root.widgetNotes = true;
            }
        } else {
            // "default"
            const lw = 296;
            const rw = 316;
            const lx = padX;
            const rx = Math.max(lx + lw + gap, sw - padX - rw);
            const cx = Math.min(rx - 212 - gap, lx + lw + gap);
            const notesH = (sh >= 820) ? 176 : 136;

            put("clock",       lx, topY,       lw, 112);
            put("media",       lx, topY + 128, lw, 148);
            put("cava",        lx, topY + 292, lw, 98);

            put("system",      rx, topY,       rw, 140);
            put("calendar",    rx, topY + 156, rw, 232);
            put("notes",       rx, topY + 404, rw, notesH);

            put("clockRings",  cx, topY,       196, 196);
            put("analogClock", cx, topY + 212, 196, 196);
            put("shape",       cx + 212, topY, 136, 136);

            if (doToggles) {
                root.widgetClock = true;
                root.widgetAnalogClock = false;
                root.widgetClockRings = false;
                root.widgetShape = false;
                root.widgetWeather = false;
                root.widgetMedia = true;
                root.widgetCava = true;
                root.widgetCalendar = true;
                root.widgetSystem = true;
                root.widgetNotes = false;
            }
        }

        // Preserve legacy key shape in widgetPositions cleanly without rendering it
        next["weather"] = root._clampedWidgetRect("weather", padX, topY + 128, 280, 136, sw, sh);
        root.widgetPositions = next;
        saveDebounce.restart();
    }

    function _normalizeCcTiles(raw) {
        const defaultsMap = {};
        for (let i = 0; i < root.defaultCcTiles.length; i++)
            defaultsMap[root.defaultCcTiles[i].id] = root.defaultCcTiles[i].enabled;

        const out = [];
        const seen = {};
        if (Array.isArray(raw)) {
            for (let i = 0; i < raw.length; i++) {
                const it = raw[i];
                if (!it || typeof it !== "object")
                    continue;
                const tid = String(it.id || "");
                if (defaultsMap[tid] === undefined || seen[tid])
                    continue;
                seen[tid] = true;
                out.push({ id: tid, enabled: typeof it.enabled === "boolean" ? it.enabled : defaultsMap[tid] });
            }
        }
        for (let i = 0; i < root.defaultCcTiles.length; i++) {
            const def = root.defaultCcTiles[i];
            if (!seen[def.id])
                out.push({ id: def.id, enabled: def.enabled });
        }
        return out;
    }

    function enabledCcTiles() {
        const out = [];
        for (let i = 0; i < root.ccTiles.length; i++) {
            const it = root.ccTiles[i];
            if (it && it.enabled)
                out.push(it.id);
        }
        return out;
    }

    function toggleCcTile(tileId) {
        const next = root.ccTiles.map((it) => {
            if (!it || it.id !== tileId)
                return it;
            return { id: it.id, enabled: !it.enabled };
        });
        root.ccTiles = next;
        saveDebounce.restart();
    }

    function moveCcTile(tileId, delta) {
        const idx = root.ccTiles.findIndex((it) => it && it.id === tileId);
        const target = idx + delta;
        if (idx < 0 || target < 0 || target >= root.ccTiles.length)
            return;
        const next = root.ccTiles.slice();
        const tmp = next[idx];
        next[idx] = next[target];
        next[target] = tmp;
        root.ccTiles = next;
        saveDebounce.restart();
    }

    function applyCcTileOrder(activeIds) {
        const cur = root._normalizeCcTiles(root.ccTiles);
        const known = {};
        for (let i = 0; i < cur.length; i++)
            known[cur[i].id] = true;
        const seen = {};
        const next = [];
        if (Array.isArray(activeIds)) {
            for (let j = 0; j < activeIds.length; j++) {
                const id = String(activeIds[j] || "").trim();
                if (id && known[id] && !seen[id]) {
                    seen[id] = true;
                    next.push({ id: id, enabled: true });
                }
            }
        }
        for (let k = 0; k < cur.length; k++) {
            const it = cur[k];
            if (!seen[it.id]) {
                seen[it.id] = true;
                next.push({ id: it.id, enabled: false });
            }
        }
        root.ccTiles = next;
        saveDebounce.restart();
    }

    function resetCcTiles() {
        root.ccTiles = root._normalizeCcTiles([]);
        saveDebounce.restart();
    }

    function resetFonts() {
        root.uiFont = "";
        root.monoFont = "";
        root.fontSizeOffset = 0;
        saveDebounce.restart();
    }

    function _normalizeDockPinnedIds(raw) {
        const out = [];
        if (Array.isArray(raw)) {
            for (let i = 0; i < 9; i++) {
                if (i < raw.length && typeof raw[i] === "string")
                    out.push(raw[i].trim());
                else
                    out.push("");
            }
            return out;
        }
        return root.defaultDockPinnedIds.slice();
    }

    function setDockSlot(index, value) {
        const idx = Math.round(index);
        if (idx < 0 || idx >= 9)
            return;
        const next = root._normalizeDockPinnedIds(root.dockPinnedIds);
        next[idx] = String(value || "").trim();
        root.dockPinnedIds = next;
        saveDebounce.restart();
    }

    function swapDockSlots(idxA, idxB) {
        const a = Math.round(idxA);
        const b = Math.round(idxB);
        if (a < 0 || a >= 9 || b < 0 || b >= 9 || a === b)
            return;
        const next = root._normalizeDockPinnedIds(root.dockPinnedIds);
        const tmp = next[a];
        next[a] = next[b];
        next[b] = tmp;
        root.dockPinnedIds = next;
        saveDebounce.restart();
    }

    function clearDockSlot(index) {
        root.setDockSlot(index, "");
    }

    function resetDockSlots() {
        root.dockPinnedIds = root.defaultDockPinnedIds.slice();
        saveDebounce.restart();
    }

    function _normalizeFavoriteWallpapers(raw) {
        const out = [];
        const seen = {};
        if (!Array.isArray(raw))
            return out;
        for (let i = 0; i < raw.length; i++) {
            const p = typeof raw[i] === "string" ? raw[i].trim() : "";
            if (p !== "" && !seen[p]) {
                seen[p] = true;
                out.push(p);
            }
        }
        return out;
    }

    function isFavoriteWallpaper(path) {
        const p = String(path || "").trim();
        if (!p || !Array.isArray(root.favoriteWallpapers))
            return false;
        return root.favoriteWallpapers.indexOf(p) !== -1;
    }

    function toggleFavoriteWallpaper(path) {
        const p = String(path || "").trim();
        if (!p)
            return false;
        const cur = root._normalizeFavoriteWallpapers(root.favoriteWallpapers);
        const idx = cur.indexOf(p);
        let added = false;
        if (idx >= 0) {
            cur.splice(idx, 1);
        } else {
            cur.push(p);
            added = true;
        }
        root.favoriteWallpapers = cur;
        saveDebounce.restart();
        return added;
    }

    function _normalizePinnedClipboard(raw) {
        const out = [];
        const seen = {};
        if (!Array.isArray(raw))
            return out;
        for (let i = 0; i < raw.length; i++) {
            const it = raw[i];
            if (!it || typeof it !== "object")
                continue;
            const k = typeof it.key === "string" ? it.key.trim() : "";
            const prev = typeof it.preview === "string" ? it.preview.slice(0, 4096) : "";
            if (!k || seen[k])
                continue;
            seen[k] = true;
            out.push({ key: k, preview: prev, isImage: !!it.isImage });
            if (out.length >= 40)
                break;
        }
        return out;
    }

    function isPinnedClipboard(key) {
        const k = String(key || "").trim();
        if (!k || !Array.isArray(root.pinnedClipboard))
            return false;
        for (let i = 0; i < root.pinnedClipboard.length; i++) {
            if (root.pinnedClipboard[i] && root.pinnedClipboard[i].key === k)
                return true;
        }
        return false;
    }

    function togglePinnedClipboard(item) {
        if (!item || !item.key)
            return false;
        const k = String(item.key).trim();
        const cur = root._normalizePinnedClipboard(root.pinnedClipboard);
        let idx = -1;
        for (let i = 0; i < cur.length; i++) {
            if (cur[i].key === k) {
                idx = i;
                break;
            }
        }
        let added = false;
        if (idx >= 0) {
            cur.splice(idx, 1);
        } else {
            cur.unshift({
                key: k,
                preview: String(item.preview || "").slice(0, 4096),
                isImage: !!item.isImage
            });
            if (cur.length > 40)
                cur.length = 40;
            added = true;
        }
        root.pinnedClipboard = cur;
        saveDebounce.restart();
        return added;
    }

    function unpinClipboardKey(key) {
        const k = String(key || "").trim();
        if (!k)
            return;
        const cur = root._normalizePinnedClipboard(root.pinnedClipboard);
        const next = cur.filter((it) => it && it.key !== k);
        if (next.length !== cur.length) {
            root.pinnedClipboard = next;
            saveDebounce.restart();
        }
    }

    function clearPinnedClipboard() {
        if (!Array.isArray(root.pinnedClipboard) || root.pinnedClipboard.length === 0)
            return;
        root.pinnedClipboard = [];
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

    function _applyHyprVisualKeywords() {
        Quickshell.execDetached(["hyprctl", "keyword", "decoration:rounding", String(root.cornerRadius)]);
        Quickshell.execDetached(["hyprctl", "keyword", "general:gaps_in", String(root.hyprGapsIn)]);
        Quickshell.execDetached(["hyprctl", "keyword", "general:gaps_out", String(root.hyprGapsOut)]);
        Quickshell.execDetached(["hyprctl", "keyword", "general:border_size", String(root.hyprBorderSize)]);
        Quickshell.execDetached(["hyprctl", "keyword", "animations:enabled", root.animSpeed === "off" ? "0" : "1"]);
    }

    function saveSnapshot() {
        const now = new Date();
        const pad = (n) => (n < 10 ? "0" : "") + n;
        const stamp = now.getFullYear() + "-" + pad(now.getMonth() + 1) + "-" + pad(now.getDate())
                    + " " + pad(now.getHours()) + ":" + pad(now.getMinutes());
        let obj = {};
        try {
            obj = JSON.parse(root.toJsonString());
        } catch (e) {
            obj = {};
        }
        obj._snapshotSavedAt = stamp;
        const payload = JSON.stringify(obj, null, 2) + "\n";
        root._snapshotPayload = payload;
        root.snapshotSavedAt = stamp;
        root.hasSnapshot = true;
        Quickshell.execDetached([
            "sh", "-c",
            "mkdir -p \"$(dirname \"$1\")\" && tmp=\"$1.tmp.$$\" && printf '%s' \"$2\" > \"$tmp\" && mv -f \"$tmp\" \"$1\"",
            "arzon-qs-snapshot", root.snapshotPath, payload
        ]);
    }

    function restoreSnapshot() {
        const raw = root._snapshotPayload || snapshotFile.text();
        if (!raw || raw.trim() === "")
            return false;
        try {
            const parsed = JSON.parse(raw);
            root.applyParsed(parsed);
            root._applyHyprVisualKeywords();
            saveDebounce.restart();
            return true;
        } catch (e) {
            return false;
        }
    }

    function resetAll() {
        root.saveSnapshot();
        for (const k in root.defaults) {
            if (root[k] !== undefined)
                root[k] = root.defaults[k];
        }
        root.screenshotDir = root.homeDir + "/Pictures/Screenshots";
        root.recDir = root.homeDir + "/Videos/Recordings";
        root.wallpaperDir = root.homeDir + "/Pictures/Wallpapers";
        root.appBoostMap = ({});
        root.resetCcTiles();
        root.resetDockSlots();
        root.favoriteWallpapers = [];
        root.pinnedClipboard = [];
        root.resetWidgetPositions();
        root._applyHyprVisualKeywords();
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
            barAutoHideMode: root.barAutoHideMode,
            barPopupJoin: root.barPopupJoin,
            barHeight: root.barHeight,
            barTopMargin: root.barTopMargin,
            barSideMargin: root.barSideMargin,
            barLogoMode: root.barLogoMode,
            barLogoIcon: root.barLogoIcon,
            barLogoImagePath: root.barLogoImagePath,
            showBarLogo: root.showBarLogo,
            workspaceCount: root.workspaceCount,
            barWorkspaceStyle: root.barWorkspaceStyle,
            overviewBackend: root.overviewBackend,
            showBarActiveWindow: root.showBarActiveWindow,
            showBarMedia: root.showBarMedia,
            showBarNotif: root.showBarNotif,
            showBarChrono: root.showBarChrono,
            showTray: root.showTray,
            trayCompactPile: root.trayCompactPile,
            showPrivacy: root.showPrivacy,
            mediaLayout: root.mediaLayout,
            musicRecapSync: root.musicRecapSync,
            blurAmount: root.blurAmount,
            cornerRadius: root.cornerRadius,
            hyprGapsIn: root.hyprGapsIn,
            hyprGapsOut: root.hyprGapsOut,
            hyprBorderSize: root.hyprBorderSize,
            animSpeed: root.animSpeed,
            animDurationScale: root.animDurationScale,
            animBounce: root.animBounce,
            lockBlur: root.lockBlur,
            lockShowMedia: root.lockShowMedia,
            fontFamily: root.fontFamily,
            uiFont: root.uiFont,
            monoFont: root.monoFont,
            fontSizeOffset: root.fontSizeOffset,
            clock24h: root.clock24h,
            clockSeconds: root.clockSeconds,
            clockDateFormat: root.clockDateFormat,
            pomoAutoDnd: root.pomoAutoDnd,
            pomoFocusMin: root.pomoFocusMin,
            pomoBreakMin: root.pomoBreakMin,
            weatherUnit: root.weatherUnit,
            weatherCity: root.weatherCity,
            weatherLocation: root.weatherLocation,
            weatherLat: root.weatherLat,
            weatherLon: root.weatherLon,
            weatherHideLocation: root.weatherHideLocation,
            weatherAutoHideOnRec: root.weatherAutoHideOnRec,
            launcherMode: root.launcherMode,
            launcherStyle: root.launcherStyle,
            dockPillMode: root.dockPillMode,
            dockShortcutBadges: root.dockShortcutBadges,
            dockLaunchOnWorkspace: root.dockLaunchOnWorkspace,
            dockPinnedIds: root.dockPinnedIds,
            dropZoneX: root.dropZoneX,
            dropZoneY: root.dropZoneY,
            colorMode: root.colorMode,
            colorPreset: root.colorPreset,
            wallpaperDir: root.wallpaperDir,
            wallpaperViewMode: root.wallpaperViewMode,
            wallpaperCarouselStyle: root.wallpaperCarouselStyle,
            wallpaperSortMode: root.wallpaperSortMode,
            wallpaperTransition: root.wallpaperTransition,
            wallpaperLiveReload: root.wallpaperLiveReload,
            favoriteWallpapers: root.favoriteWallpapers,
            pinnedClipboard: root.pinnedClipboard,
            dynamicFolders: root.dynamicFolders,
            notifMode: root.notifMode,
            notifSound: root.notifSound,
            notifCornerBadge: root.notifCornerBadge,
            notifToastDurationSec: root.notifToastDurationSec,
            soundNotif: root.soundNotif,
            soundRec: root.soundRec,
            soundScreenshot: root.soundScreenshot,
            soundMic: root.soundMic,
            soundBluetooth: root.soundBluetooth,
            soundCapsLock: root.soundCapsLock,
            ccTiles: root.ccTiles,
            masterBoost: root.masterBoost,
            appBoostMap: root.appBoostMap,
            cavaEnabled: root.cavaEnabled,
            cavaBars: root.cavaBars,
            widgetsEnabled: root.widgetsEnabled,
            widgetClock: root.widgetClock,
            widgetAnalogClock: root.widgetAnalogClock,
            widgetClockRings: root.widgetClockRings,
            widgetShape: root.widgetShape,
            widgetShapeKind: root.widgetShapeKind,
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
            screenshotSave: root.screenshotSave,
            screenshotDelay: root.screenshotDelay,
            recFps: root.recFps,
            recAudioSystem: root.recAudioSystem,
            recAudioMic: root.recAudioMic,
            recDir: root.recDir,
            kdeBindTarget: root.kdeBindTarget,
            kdeSilentTransfer: root.kdeSilentTransfer,
            phoneShareBackend: root.phoneShareBackend,
            taildropDefaultPeer: root.taildropDefaultPeer,
            autoPauseFullscreen: root.autoPauseFullscreen
        }, null, 2) + "\n";
    }

    function applyParsed(obj) {
        if (!obj || typeof obj !== "object")
            return;
        if (obj.barStyle === "islands" || obj.barStyle === "capsule" || obj.barStyle === "full")
            root.barStyle = obj.barStyle;
        if (obj.barPosition === "top" || obj.barPosition === "bottom")
            root.barPosition = obj.barPosition;
        if (obj.barAutoHideMode === "off" || obj.barAutoHideMode === "smart" || obj.barAutoHideMode === "always")
            root.barAutoHideMode = obj.barAutoHideMode;
        if (typeof obj.barPopupJoin === "boolean")
            root.barPopupJoin = obj.barPopupJoin;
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
        if (typeof obj.showBarLogo === "boolean")
            root.showBarLogo = obj.showBarLogo;
        if (typeof obj.workspaceCount === "number")
            root.workspaceCount = Math.max(1, Math.min(10, Math.round(obj.workspaceCount)));
        if (obj.barWorkspaceStyle === "numbers" || obj.barWorkspaceStyle === "dots"
            || obj.barWorkspaceStyle === "kanji" || obj.barWorkspaceStyle === "roman"
            || obj.barWorkspaceStyle === "icons")
            root.barWorkspaceStyle = obj.barWorkspaceStyle;
        if (obj.overviewBackend === "quickshell" || obj.overviewBackend === "hyprspace")
            root.overviewBackend = obj.overviewBackend;
        if (typeof obj.showBarActiveWindow === "boolean")
            root.showBarActiveWindow = obj.showBarActiveWindow;
        if (typeof obj.showBarMedia === "boolean")
            root.showBarMedia = obj.showBarMedia;
        if (typeof obj.showBarNotif === "boolean")
            root.showBarNotif = obj.showBarNotif;
        if (typeof obj.showBarChrono === "boolean")
            root.showBarChrono = obj.showBarChrono;
        if (typeof obj.showTray === "boolean")
            root.showTray = obj.showTray;
        if (typeof obj.trayCompactPile === "boolean")
            root.trayCompactPile = obj.trayCompactPile;
        if (typeof obj.showPrivacy === "boolean")
            root.showPrivacy = obj.showPrivacy;
        if (obj.mediaLayout === "card" || obj.mediaLayout === "vinyl" || obj.mediaLayout === "mini")
            root.mediaLayout = obj.mediaLayout;
        if (typeof obj.musicRecapSync === "boolean")
            root.musicRecapSync = obj.musicRecapSync;
        if (typeof obj.blurAmount === "number")
            root.blurAmount = Math.max(0, Math.min(1, obj.blurAmount));
        if (typeof obj.cornerRadius === "number")
            root.cornerRadius = Math.max(0, Math.min(22, Math.round(obj.cornerRadius)));
        if (typeof obj.hyprGapsIn === "number")
            root.hyprGapsIn = Math.max(0, Math.min(24, Math.round(obj.hyprGapsIn)));
        if (typeof obj.hyprGapsOut === "number")
            root.hyprGapsOut = Math.max(0, Math.min(40, Math.round(obj.hyprGapsOut)));
        if (typeof obj.hyprBorderSize === "number")
            root.hyprBorderSize = Math.max(0, Math.min(6, Math.round(obj.hyprBorderSize)));
        if (obj.animSpeed === "smooth" || obj.animSpeed === "fast" || obj.animSpeed === "off")
            root.animSpeed = obj.animSpeed;
        if (typeof obj.animDurationScale === "number")
            root.animDurationScale = Math.round(Math.max(0.50, Math.min(2.50, obj.animDurationScale)) * 100) / 100;
        if (typeof obj.animBounce === "number")
            root.animBounce = Math.round(Math.max(0.0, Math.min(1.0, obj.animBounce)) * 100) / 100;
        if (typeof obj.lockBlur === "number")
            root.lockBlur = Math.max(0, Math.min(100, Math.round(obj.lockBlur)));
        if (typeof obj.lockShowMedia === "boolean")
            root.lockShowMedia = obj.lockShowMedia;
        if (typeof obj.fontFamily === "string" && obj.fontFamily.trim() !== "")
            root.fontFamily = obj.fontFamily.trim();
        if (typeof obj.uiFont === "string")
            root.uiFont = obj.uiFont.trim();
        if (typeof obj.monoFont === "string")
            root.monoFont = obj.monoFont.trim();
        if (typeof obj.fontSizeOffset === "number")
            root.fontSizeOffset = Math.max(-2, Math.min(2, Math.round(obj.fontSizeOffset)));
        if (typeof obj.clock24h === "boolean")
            root.clock24h = obj.clock24h;
        if (typeof obj.clockSeconds === "boolean")
            root.clockSeconds = obj.clockSeconds;
        if (obj.clockDateFormat === "ddd_dm" || obj.clockDateFormat === "d_mmm" || obj.clockDateFormat === "dmy")
            root.clockDateFormat = obj.clockDateFormat;
        if (typeof obj.pomoAutoDnd === "boolean")
            root.pomoAutoDnd = obj.pomoAutoDnd;
        if (typeof obj.pomoFocusMin === "number")
            root.pomoFocusMin = Math.max(5, Math.min(90, Math.round(obj.pomoFocusMin)));
        if (typeof obj.pomoBreakMin === "number")
            root.pomoBreakMin = Math.max(1, Math.min(30, Math.round(obj.pomoBreakMin)));
        if (obj.weatherUnit === "c" || obj.weatherUnit === "f")
            root.weatherUnit = obj.weatherUnit;
        if (typeof obj.weatherCity === "string")
            root.weatherCity = obj.weatherCity.trim();
        if (typeof obj.weatherLocation === "string")
            root.weatherLocation = obj.weatherLocation.trim();
        if (typeof obj.weatherLat === "number")
            root.weatherLat = obj.weatherLat;
        if (typeof obj.weatherLon === "number")
            root.weatherLon = obj.weatherLon;
        if (typeof obj.weatherHideLocation === "boolean")
            root.weatherHideLocation = obj.weatherHideLocation;
        if (typeof obj.weatherAutoHideOnRec === "boolean")
            root.weatherAutoHideOnRec = obj.weatherAutoHideOnRec;
        if (obj.launcherMode === "command-palette" || obj.launcherMode === "rofi")
            root.launcherMode = obj.launcherMode;
        else if (obj.launcherMode === "dock-drawer")
            root.launcherMode = "command-palette";
        else if (obj.launcherMode === "classic")
            root.launcherMode = "rofi";
        if (obj.launcherStyle === "morph" || obj.launcherStyle === "centered")
            root.launcherStyle = obj.launcherStyle;
        if (obj.dockPillMode !== undefined)
            root.dockPillMode = (obj.dockPillMode === "always") ? "always" : "smart";
        else if (obj.dockMode !== undefined)
            root.dockPillMode = (obj.dockMode === "always") ? "always" : "smart";
        if (typeof obj.dockShortcutBadges === "boolean")
            root.dockShortcutBadges = obj.dockShortcutBadges;
        if (typeof obj.dockLaunchOnWorkspace === "boolean")
            root.dockLaunchOnWorkspace = obj.dockLaunchOnWorkspace;
        if (Array.isArray(obj.dockPinnedIds))
            root.dockPinnedIds = root._normalizeDockPinnedIds(obj.dockPinnedIds);
        if (typeof obj.dropZoneX === "number")
            root.dropZoneX = Math.round(obj.dropZoneX);
        if (typeof obj.dropZoneY === "number")
            root.dropZoneY = Math.round(obj.dropZoneY);
        if (obj.colorMode === "wallpaper" || obj.colorMode === "preset")
            root.colorMode = obj.colorMode;
        if (obj.colorPreset === "tokyo-night" || obj.colorPreset === "catppuccin-mocha"
            || obj.colorPreset === "kanagawa" || obj.colorPreset === "rose-pine"
            || obj.colorPreset === "gruvbox-dark" || obj.colorPreset === "nord"
            || obj.colorPreset === "oled-mono")
            root.colorPreset = obj.colorPreset;
        if (typeof obj.wallpaperDir === "string" && obj.wallpaperDir.trim() !== "")
            root.wallpaperDir = obj.wallpaperDir.trim();
        if (obj.wallpaperViewMode === "carousel" || obj.wallpaperViewMode === "grid" || obj.wallpaperViewMode === "list")
            root.wallpaperViewMode = obj.wallpaperViewMode;
        if (obj.wallpaperCarouselStyle === "slices" || obj.wallpaperCarouselStyle === "cards")
            root.wallpaperCarouselStyle = obj.wallpaperCarouselStyle;
        if (obj.wallpaperSortMode === "hue" || obj.wallpaperSortMode === "recent" || obj.wallpaperSortMode === "res" || obj.wallpaperSortMode === "name")
            root.wallpaperSortMode = obj.wallpaperSortMode;
        if (obj.wallpaperTransition === "wipe" || obj.wallpaperTransition === "grow" || obj.wallpaperTransition === "fade" || obj.wallpaperTransition === "center")
            root.wallpaperTransition = obj.wallpaperTransition;
        if (typeof obj.wallpaperLiveReload === "boolean")
            root.wallpaperLiveReload = obj.wallpaperLiveReload;
        if (Array.isArray(obj.favoriteWallpapers))
            root.favoriteWallpapers = root._normalizeFavoriteWallpapers(obj.favoriteWallpapers);
        if (Array.isArray(obj.pinnedClipboard))
            root.pinnedClipboard = root._normalizePinnedClipboard(obj.pinnedClipboard);
        if (typeof obj.dynamicFolders === "boolean")
            root.dynamicFolders = obj.dynamicFolders;
        if (obj.notifMode === "popups" || obj.notifMode === "panel" || obj.notifMode === "dnd")
            root.notifMode = obj.notifMode;
        if (obj.notifSound === "default" || obj.notifSound === "chime" || obj.notifSound === "glint" || obj.notifSound === "pulse" || obj.notifSound === "tap" || obj.notifSound === "none")
            root.notifSound = obj.notifSound;
        if (typeof obj.notifCornerBadge === "boolean")
            root.notifCornerBadge = obj.notifCornerBadge;
        if (typeof obj.notifToastDurationSec === "number")
            root.notifToastDurationSec = Math.max(2, Math.min(15, Math.round(obj.notifToastDurationSec)));
        if (typeof obj.soundNotif === "boolean")
            root.soundNotif = obj.soundNotif;
        if (typeof obj.soundRec === "boolean")
            root.soundRec = obj.soundRec;
        if (typeof obj.soundScreenshot === "boolean")
            root.soundScreenshot = obj.soundScreenshot;
        if (typeof obj.soundMic === "boolean")
            root.soundMic = obj.soundMic;
        if (typeof obj.soundBluetooth === "boolean")
            root.soundBluetooth = obj.soundBluetooth;
        if (typeof obj.soundCapsLock === "boolean")
            root.soundCapsLock = obj.soundCapsLock;
        if (Array.isArray(obj.ccTiles))
            root.ccTiles = root._normalizeCcTiles(obj.ccTiles);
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
        if (typeof obj.widgetClockRings === "boolean")
            root.widgetClockRings = obj.widgetClockRings;
        if (typeof obj.widgetShape === "boolean")
            root.widgetShape = obj.widgetShape;
        if (obj.widgetShapeKind === "dot" || obj.widgetShapeKind === "ring" || obj.widgetShapeKind === "diamond" || obj.widgetShapeKind === "square")
            root.widgetShapeKind = obj.widgetShapeKind;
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
        if (obj.screenshotDelay === 0 || obj.screenshotDelay === 3 || obj.screenshotDelay === 5)
            root.screenshotDelay = obj.screenshotDelay;
        if (obj.recFps === 30 || obj.recFps === 60)
            root.recFps = obj.recFps;
        if (typeof obj.recAudioSystem === "boolean")
            root.recAudioSystem = obj.recAudioSystem;
        if (typeof obj.recAudioMic === "boolean")
            root.recAudioMic = obj.recAudioMic;
        if (typeof obj.recDir === "string" && obj.recDir.trim() !== "")
            root.recDir = obj.recDir.trim();
        if (obj.kdeBindTarget === "dropzone" || obj.kdeBindTarget === "controlcenter")
            root.kdeBindTarget = obj.kdeBindTarget;
        if (typeof obj.kdeSilentTransfer === "boolean")
            root.kdeSilentTransfer = obj.kdeSilentTransfer;
        if (obj.phoneShareBackend === "kdeconnect" || obj.phoneShareBackend === "taildrop")
            root.phoneShareBackend = obj.phoneShareBackend;
        if (typeof obj.taildropDefaultPeer === "string")
            root.taildropDefaultPeer = obj.taildropDefaultPeer.trim();
        if (typeof obj.autoPauseFullscreen === "boolean")
            root.autoPauseFullscreen = obj.autoPauseFullscreen;
    }

    Timer {
        id: saveDebounce
        interval: 200
        repeat: false
        onTriggered: {
            root._lastSelfSaveMs = Date.now();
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
        onFileChanged: {
            if (saveDebounce.running || (Date.now() - root._lastSelfSaveMs) < 900)
                return;
            prefsFile.reload();
        }
    }

    FileView {
        id: snapshotFile
        path: root.snapshotPath
        watchChanges: true
        printErrors: false
        onLoaded: {
            const raw = snapshotFile.text();
            if (raw && raw.trim() !== "") {
                root._snapshotPayload = raw;
                root.hasSnapshot = true;
                try {
                    const obj = JSON.parse(raw);
                    if (typeof obj._snapshotSavedAt === "string")
                        root.snapshotSavedAt = obj._snapshotSavedAt;
                } catch (e) {
                }
            } else {
                root.hasSnapshot = false;
            }
        }
        onLoadFailed: root.hasSnapshot = false
        onFileChanged: snapshotFile.reload()
    }
}
