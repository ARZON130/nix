import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import ".."
import "../ui"
import "../services"
import "../widgets"

// Arzon Settings Hub — Centered floating modal (~1080x700, responsive on smaller displays)
// with fixed categorized sidebar, global live search, 6 dense balanced tabs, and
// right-aligned per-option reset controls.
PanelWindow {
    id: win

    property bool open: false
    property string page: "appearance"   // "appearance" | "motion" | "bar" | "widgets" | "capture" | "devices" | "keybinds"
    property string searchQuery: ""
    property string keybindFilter: ""
    property var parsedKeybinds: []
    property var recentCaptures: []      // [{ path, name }]
    property string captureFeedback: ""
    property var healthChecks: []        // [{ name, kind, ok, detail }]
    property bool healthChecking: false
    property bool polkitRegistered: false
    property string snapshotFeedback: ""
    property var uiFontList: []
    property var monoFontList: []
    property bool fontsLoaded: false
    property bool fontsLoading: false
    property string uiFontSearch: ""
    property string monoFontSearch: ""

    property bool _shown: false
    property bool _revealed: false
    property bool kbNavActive: false
    property int editingDockSlot: -1

    readonly property var dockSlotAppOptions: [
        { id: "",                       label: "Empty (Reserved)", icon: "󰇘" },
        { id: "steam",                  label: "Steam",            icon: "󰓓" },
        { id: "vesktop",                label: "Vesktop",          icon: "󰙯" },
        { id: "firefox",                label: "Firefox",          icon: "󰈹" },
        { id: "alacritty",              label: "Alacritty",        icon: "" },
        { id: "org.gnome.nautilus",     label: "Files (Nautilus)", icon: "󰉋" },
        { id: "org.kde.kdeconnect.app", label: "KDE Connect",      icon: "󰄜" }
    ]

    function dockSlotMeta(rawVal) {
        const s = String(rawVal || "").trim();
        if (!s)
            return { icon: "󰇘", label: "Empty (Reserved)", isEmpty: true, isCustom: false, customText: "" };
        for (let i = 0; i < win.dockSlotAppOptions.length; i++) {
            if (win.dockSlotAppOptions[i].id === s)
                return { icon: win.dockSlotAppOptions[i].icon, label: win.dockSlotAppOptions[i].label, isEmpty: false, isCustom: false, customText: "" };
        }
        if (s.indexOf("custom:") === 0) {
            const payload = s.slice(7);
            const sep = payload.indexOf("|");
            const cls = (sep >= 0 ? payload.slice(0, sep) : payload).trim();
            const cmd = (sep >= 0 ? payload.slice(sep + 1) : payload).trim();
            return { icon: "󰏫", label: "Custom · " + (cls || cmd), isEmpty: false, isCustom: true, customText: cls + " | " + cmd };
        }
        return { icon: "󰣆", label: s, isEmpty: false, isCustom: true, customText: s + " | " + s };
    }

    signal openDrawer(string mode)
    signal openOverview()
    signal openEditMode()
    signal openShotOverlay()
    signal runInstantShot()
    signal openAudioMixer()
    signal openMediaPlayer()
    signal openDropZone()
    signal testLockScreen()

    readonly property var targetScreenObj: {
        const list = Quickshell.screens || [];
        const focused = HyprService.focusedMonitorName;
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].name === focused)
                return list[i];
        }
        return list.length > 0 ? list[0] : null;
    }

    readonly property int screenW: (win.targetScreenObj && win.targetScreenObj.width > 0)
        ? Math.round(win.targetScreenObj.width) : 1920
    readonly property int screenH: (win.targetScreenObj && win.targetScreenObj.height > 0)
        ? Math.round(win.targetScreenObj.height) : 1080

    readonly property int modalW: Math.min(1080, Math.max(760, win.screenW - 64))
    readonly property int modalH: Math.min(700, Math.max(520, win.screenH - 84))
    readonly property int shadowPad: 16
    readonly property int winW: win.modalW + win.shadowPad * 2
    readonly property int winH: win.modalH + win.shadowPad * 2

    readonly property var barLogoPresets: [
        { glyph: "", label: "NixOS" },
        { glyph: "󰣇", label: "Arch" },
        { glyph: "", label: "Linux" },
        { glyph: "", label: "Term" },
        { glyph: "✦", label: "Star" },
        { glyph: "◆", label: "Diamond" },
        { glyph: "󰊠", label: "Ghost" },
        { glyph: "󰌽", label: "Spark" },
        { glyph: "󰀻", label: "Grid" },
        { glyph: "󰣆", label: "Swirl" }
    ]

    readonly property var navItems: [
        {
            id: "appearance",
            group: "LOOK & FEEL",
            icon: "󰏘",
            label: "Appearance & Theme",
            keywords: "color colors palette preset scheme fixed tokyo night catppuccin mocha kanagawa rose pine gruvbox nord oled mono wallpaper live reload transition wipe grow fade center carousel grid glass blur transparency radius corner gaps inner outer border nautilus folders icon matugen theme font fonts typography typeface mono monospace size scale"
        },
        {
            id: "motion",
            group: "LOOK & FEEL",
            icon: "󱐋",
            label: "Motion & Launcher",
            keywords: "motion animation speed duration jiggle bounce overshoot spring snappy expressive slow test launcher experience bottom morph centered palette rofi dock pill visibility smart hover edge auto hide always visible slots workspace steam vesktop firefox alacritty nautilus kdeconnect huion custom keyboard shortcut badges lock screen blur media pill overview"
        },
        {
            id: "bar",
            group: "LOOK & FEEL",
            icon: "󰕮",
            label: "Top Bar",
            keywords: "bar islands capsule full top bottom auto hide smart visibility height margin workspaces logo icon image modules active window media pill notif tray systray compact pile privacy mic camera screen clock seconds concave flare popup join control center tiles reorder hide network bluetooth tailscale vpn taildrop night light dnd huion awake game mode"
        },
        {
            id: "widgets",
            group: "WORKFLOW",
            icon: "󰐰",
            label: "Widgets & Clock",
            keywords: "desktop widgets cava spectrum visualizer edit mode clock 24h date format weather location city privacy hide recording open meteo celsius fahrenheit analog rings shape dot diamond square media calendar system notes resize pomodoro timer stopwatch world chrono dnd lyrics vinyl mini layout"
        },
        {
            id: "capture",
            group: "SYSTEM",
            icon: "󰹑",
            label: "Capture & Notifications",
            keywords: "screenshot capture freeze annotate instant print copy save delay recent captures rec recording fps 30 60 system audio microphone notifications popups panel dnd sounds test notify tone chime glint pulse tap bluetooth capslock preview"
        },
        {
            id: "devices",
            group: "SYSTEM",
            icon: "󰕾",
            label: "Devices & Performance",
            keywords: "audio boost 150 sinks output mixer music huion kamvas drawing tablet extend mirror rotation pen kde connect tailscale vpn taildrop phone share backend drop zone clipboard ring silent transfer privacy game mode performance fullscreen auto pause keep awake health check doctor maintenance snapshot restore config folder reset"
        },
        {
            id: "keybinds",
            group: "SYSTEM",
            icon: "󰌌",
            label: "Keybinds",
            keywords: "keybinds shortcuts hotkeys super hyprland conf nvim kitty keys lock kdeconnect dropzone"
        }
    ]

    readonly property var filteredNav: {
        const q = win.searchQuery.trim().toLowerCase();
        if (!q)
            return win.navItems;
        return win.navItems.filter((it) => {
            return it.label.toLowerCase().indexOf(q) !== -1 || it.keywords.indexOf(q) !== -1;
        });
    }

    readonly property var filteredUiFonts: {
        const q = win.uiFontSearch.trim().toLowerCase();
        const out = [{ label: "System Default", value: "" }];
        const list = win.uiFontList || [];
        for (let i = 0; i < list.length; i++) {
            const name = String(list[i] || "");
            if (!name)
                continue;
            if (!q || name.toLowerCase().indexOf(q) !== -1)
                out.push({ label: name, value: name });
        }
        return out;
    }

    readonly property var filteredMonoFonts: {
        const q = win.monoFontSearch.trim().toLowerCase();
        const out = [{ label: "System Default", value: "" }];
        const list = win.monoFontList || [];
        for (let i = 0; i < list.length; i++) {
            const name = String(list[i] || "");
            if (!name)
                continue;
            if (!q || name.toLowerCase().indexOf(q) !== -1)
                out.push({ label: name, value: name });
        }
        return out;
    }

    readonly property bool hasCustomFonts: Prefs.uiFont !== "" || Prefs.monoFont !== "" || Prefs.fontSizeOffset !== 0

    // Unified Launcher Experience mapping (100% backwards-compatible with Prefs.launcherMode & launcherStyle)
    readonly property string activeLauncherExperience: {
        if (Prefs.launcherMode === "rofi")
            return "rofi";
        if (Prefs.launcherStyle === "centered")
            return "centered";
        return "morph";
    }

    function applyLauncherExperience(expId) {
        if (expId === "rofi") {
            Prefs.set("launcherMode", "rofi");
            Prefs.set("launcherStyle", "centered");
        } else if (expId === "centered") {
            Prefs.set("launcherStyle", "centered");
            Prefs.set("launcherMode", "command-palette");
        } else {
            Prefs.set("launcherStyle", "morph");
            Prefs.set("launcherMode", "command-palette");
            if (Prefs.wallpaperViewMode === "list")
                Prefs.set("wallpaperViewMode", "carousel");
        }
    }

    readonly property string activeMotionPreset: {
        if (Prefs.animSpeed === "off")
            return "off";
        if (Math.abs(Prefs.animDurationScale - 0.75) < 0.04 && Math.abs(Prefs.animBounce - 0.25) < 0.04)
            return "snappy";
        if (Math.abs(Prefs.animDurationScale - 1.35) < 0.04 && Math.abs(Prefs.animBounce - 0.55) < 0.04)
            return "expressive";
        if (Math.abs(Prefs.animDurationScale - 1.90) < 0.04 && Math.abs(Prefs.animBounce - 0.85) < 0.04)
            return "slow";
        return "";
    }

    function applyMotionPreset(presetId) {
        if (presetId === "off") {
            win.applyHyprAnimSpeed("off");
        } else if (presetId === "snappy") {
            Prefs.set("animDurationScale", 0.75);
            Prefs.set("animBounce", 0.25);
            win.applyHyprAnimSpeed("fast");
        } else if (presetId === "expressive") {
            Prefs.set("animDurationScale", 1.35);
            Prefs.set("animBounce", 0.55);
            win.applyHyprAnimSpeed("smooth");
        } else if (presetId === "slow") {
            Prefs.set("animDurationScale", 1.90);
            Prefs.set("animBounce", 0.85);
            win.applyHyprAnimSpeed("smooth");
        }
    }

    function applyHyprAnimSpeed(mode) {
        Prefs.set("animSpeed", mode);
        if (mode === "off") {
            Quickshell.execDetached(["hyprctl", "keyword", "animations:enabled", "0"]);
        } else if (mode === "fast") {
            Quickshell.execDetached(["hyprctl", "keyword", "animations:enabled", "1"]);
            Quickshell.execDetached(["hyprctl", "keyword", "animation", "windowsIn, 1, 1.6, arzonOvershoot, popin 92%"]);
            Quickshell.execDetached(["hyprctl", "keyword", "animation", "windowsOut, 1, 1.2, arzonExit, popin 94%"]);
            Quickshell.execDetached(["hyprctl", "keyword", "animation", "windowsMove, 1, 1.7, arzonSnappy, slide"]);
            Quickshell.execDetached(["hyprctl", "keyword", "animation", "fadeIn, 1, 1.3, arzonOut"]);
            Quickshell.execDetached(["hyprctl", "keyword", "animation", "fadeOut, 1, 1.1, arzonExit"]);
            Quickshell.execDetached(["hyprctl", "keyword", "animation", "workspaces, 1, 1.7, arzonSnappy, slide"]);
            Quickshell.execDetached(["hyprctl", "keyword", "animation", "layersIn, 1, 1.3, arzonOut, fade"]);
            Quickshell.execDetached(["hyprctl", "keyword", "animation", "layersOut, 1, 1.0, arzonExit, fade"]);
        } else {
            Quickshell.execDetached(["hyprctl", "keyword", "animations:enabled", "1"]);
            Quickshell.execDetached(["hyprctl", "keyword", "animation", "windowsIn, 1, 2.4, arzonOvershoot, popin 92%"]);
            Quickshell.execDetached(["hyprctl", "keyword", "animation", "windowsOut, 1, 1.8, arzonExit, popin 94%"]);
            Quickshell.execDetached(["hyprctl", "keyword", "animation", "windowsMove, 1, 2.6, arzonSnappy, slide"]);
            Quickshell.execDetached(["hyprctl", "keyword", "animation", "fadeIn, 1, 2.0, arzonOut"]);
            Quickshell.execDetached(["hyprctl", "keyword", "animation", "fadeOut, 1, 1.6, arzonExit"]);
            Quickshell.execDetached(["hyprctl", "keyword", "animation", "workspaces, 1, 2.6, arzonSnappy, slide"]);
            Quickshell.execDetached(["hyprctl", "keyword", "animation", "layersIn, 1, 2.0, arzonOut, fade"]);
            Quickshell.execDetached(["hyprctl", "keyword", "animation", "layersOut, 1, 1.5, arzonExit, fade"]);
        }
    }

    function reloadShell() {
        Quickshell.execDetached([
            "sh", "-c",
            "d=\"$HOME/.config/hypr/scripts\"; [ -d \"$d\" ] || d=\"$HOME/arzon130/modules/home/dots/hypr/scripts\"; exec \"$d/shell-ipc.sh\" reload"
        ]);
    }

    function openConfigFolder() {
        win.open = false;
        Quickshell.execDetached([
            "sh", "-c",
            "d=\"$HOME/arzon130/modules/home/dots/quickshell\"; [ -d \"$d\" ] || d=\"$HOME/.config/quickshell\"; exec xdg-open \"$d\""
        ]);
    }

    function openHyprlandConf() {
        win.open = false;
        Quickshell.execDetached([
            "sh", "-c",
            "f=\"$HOME/.config/hypr/hyprland.conf\"; [ -f \"$f\" ] || f=\"$HOME/arzon130/modules/home/dots/hypr/hyprland.conf\"; " +
            "if command -v kitty >/dev/null 2>&1; then exec kitty -e nvim \"$f\"; " +
            "elif command -v alacritty >/dev/null 2>&1; then exec alacritty -e nvim \"$f\"; " +
            "else exec xdg-open \"$f\"; fi"
        ]);
    }

    function pickBarLogoImage() {
        if (logoPickerProc.running)
            return;
        logoPickerProc.running = true;
    }

    function refreshRecentCaptures() {
        if (recentCapturesProc.running)
            return;
        recentCapturesProc.command = [
            "sh", "-c",
            "dir=\"$1\"; [ -d \"$dir\" ] || { printf '[]\\n'; exit 0; }; " +
            "ls -1t \"$dir\"/*.png 2>/dev/null | head -n 4 | " +
            "jq -R -s 'split(\"\\n\") | map(select(length > 0)) | map({path: ., name: (split(\"/\") | last)})'",
            "arzon-recent-shots", Prefs.screenshotDir
        ];
        recentCapturesProc.running = true;
    }

    function copyCaptureToClipboard(path, name) {
        if (!path)
            return;
        Quickshell.execDetached([
            "sh", "-c",
            "f=\"$1\"; n=\"$2\"; " +
            "if [ -r \"$f\" ] && command -v wl-copy >/dev/null 2>&1; then " +
            "  wl-copy < \"$f\"; " +
            "  command -v notify-send >/dev/null 2>&1 && notify-send -u low -a Screenshot 'Copied to clipboard' \"$n\" || true; " +
            "fi",
            "arzon-copy-shot", path, name || "Screenshot"
        ]);
        win.captureFeedback = "Copied " + (name || "image") + " to clipboard";
        captureFeedbackTimer.restart();
    }

    function openCaptureFile(path) {
        if (!path)
            return;
        Quickshell.execDetached(["xdg-open", path]);
    }

    function ccTileMeta(tileId) {
        switch (tileId) {
        case "network":    return { icon: "󰤨", label: "Wi-Fi / Network", desc: "Connection status and Network subpage" };
        case "bluetooth":  return { icon: "󰂯", label: "Bluetooth", desc: "Adapter toggle and device pairing subpage" };
        case "rec":        return { icon: "󰑋", label: "Screen Recording", desc: "Start or stop AMD GPU screen recording" };
        case "nightlight": return { icon: "󰖔", label: "Night Light", desc: "Warm color temperature filter (hyprsunset)" };
        case "dnd":        return { icon: "󰂛", label: "Do Not Disturb", desc: "Silence notification popups and tones" };
        case "huion":      return { icon: "󰏫", label: "Huion / Drawing Mode", desc: "Toggle Drawing Mode and tablet settings" };
        case "tailscale":  return { icon: "󰖂", label: "Tailscale VPN", desc: "Toggle Tailscale VPN and open Taildrop peers subpage" };
        case "awake":      return { icon: "󰅶", label: "Keep Awake", desc: "Inhibit idle screen lock and DPMS" };
        case "gamemode":   return { icon: "󰊗", label: "Game Mode", desc: "Pause animations and visual effects for 180Hz" };
        default:           return { icon: "󰕮", label: String(tileId || ""), desc: "" };
        }
    }

    function reloadKeybinds() {
        hyprConfFile.reload();
        if (hyprConfFile.text() === "")
            hyprFallbackFile.reload();
    }

    function friendlyKeyToken(tok) {
        const t = String(tok || "").trim();
        if (t === "$mod" || t === "SUPER") return "SUPER";
        if (t === "SHIFT") return "SHIFT";
        if (t === "CTRL" || t === "CONTROL") return "CTRL";
        if (t === "ALT") return "ALT";
        if (t === "code:49") return "'";
        if (t === "code:34") return "´";
        if (t === "code:48") return "~";
        if (t === "bracketleft") return "[";
        if (t === "bracketright") return "]";
        if (t === "space") return "SPACE";
        if (t === "Return") return "ENTER";
        if (t === "BackSpace") return "BACKSPACE";
        if (t === "Escape") return "ESC";
        if (t === "mouse:272") return "LMB";
        if (t === "mouse:273") return "RMB";
        if (t === "XF86AudioRaiseVolume") return "VOL+";
        if (t === "XF86AudioLowerVolume") return "VOL-";
        if (t === "XF86AudioMute") return "MUTE";
        if (t === "XF86AudioMicMute") return "MIC MUTE";
        if (t === "XF86MonBrightnessUp") return "BRI+";
        if (t === "XF86MonBrightnessDown") return "BRI-";
        if (t === "XF86AudioPlay") return "PLAY";
        if (t === "XF86AudioNext") return "NEXT";
        if (t === "XF86AudioPrev") return "PREV";
        return t.toUpperCase();
    }

    function describeBind(dispatcher, arg, sectionHint) {
        const d = String(dispatcher || "").trim();
        const a = String(arg || "").trim();
        const low = a.toLowerCase();

        if (d === "exec") {
            if (low.indexOf("shellipc launcher") !== -1) return { cat: "Quickshell & UI", desc: "Open App Launcher" };
            if (low.indexOf("shellipc wallpaper") !== -1) return { cat: "Quickshell & UI", desc: "Toggle Wallpaper Picker" };
            if (low.indexOf("shellipc settings") !== -1) return { cat: "Quickshell & UI", desc: "Toggle Arzon Settings Hub" };
            if (low.indexOf("shellipc control") !== -1) return { cat: "Quickshell & UI", desc: "Toggle Control Center" };
            if (low.indexOf("shellipc bluetooth") !== -1) return { cat: "Quickshell & UI", desc: "Open Bluetooth Panel" };
            if (low.indexOf("shellipc notif-act") !== -1) return { cat: "Quickshell & UI", desc: "Act on / Dismiss Latest Notification" };
            if (low.indexOf("shellipc notif-clear") !== -1) return { cat: "Quickshell & UI", desc: "Clear All Notifications" };
            if (low.indexOf("shellipc notif-dnd") !== -1) return { cat: "Quickshell & UI", desc: "Toggle Do Not Disturb" };
            if (low.indexOf("shellipc osd-vol-up") !== -1) return { cat: "Media & Audio", desc: "Volume Up (Native OSD)" };
            if (low.indexOf("shellipc osd-vol-down") !== -1) return { cat: "Media & Audio", desc: "Volume Down (Native OSD)" };
            if (low.indexOf("shellipc osd-vol-mute") !== -1) return { cat: "Media & Audio", desc: "Toggle Audio Mute (Native OSD)" };
            if (low.indexOf("shellipc osd-mic-mute") !== -1) return { cat: "Media & Audio", desc: "Toggle Microphone Mute (Native OSD)" };
            if (low.indexOf("shellipc osd-bright-up") !== -1) return { cat: "Media & Audio", desc: "Brightness Up (Native OSD)" };
            if (low.indexOf("shellipc osd-bright-down") !== -1) return { cat: "Media & Audio", desc: "Brightness Down (Native OSD)" };
            if (low.indexOf("shellipc osd-caps") !== -1) return { cat: "Quickshell & UI", desc: "Caps Lock OSD Indicator" };
            if (low.indexOf("shellipc osd-num") !== -1) return { cat: "Quickshell & UI", desc: "Num Lock OSD Indicator" };
            if (low.indexOf("shellipc audio-cycle") !== -1) return { cat: "Media & Audio", desc: "Cycle Audio Output Device" };
            if (low.indexOf("windowpop") !== -1 || low.indexOf("window-pop") !== -1) return { cat: "Windows & Layout", desc: "Pop Window Out (Float & Pin)" };
            if (low.indexOf("shellipc themes") !== -1) return { cat: "Quickshell & UI", desc: "Open Theme Settings" };
            if (low.indexOf("shellipc power") !== -1) return { cat: "Lock & System", desc: "Toggle Power & Session Menu" };
            if (low.indexOf("shellipc lock") !== -1) return { cat: "Lock & System", desc: "Lock Screen (Quickshell PAM)" };
            if (low.indexOf("shellipc overview") !== -1) return { cat: "Quickshell & UI", desc: "Toggle Workspace Overview" };
            if (low.indexOf("shellipc edit") !== -1) return { cat: "Quickshell & UI", desc: "Toggle Desktop Widget Editor" };
            if (low.indexOf("shellipc close") !== -1) return { cat: "Quickshell & UI", desc: "Close Active Shell Popup" };
            if (low.indexOf("shellipc reload") !== -1) return { cat: "Lock & System", desc: "Restart Shell Daemon" };
            if (low.indexOf("shellipc dropzone") !== -1) return { cat: "KDE Connect & Huion", desc: "Toggle Phone Drop Zone" };
            if (low.indexOf("shellipc kdeconnect") !== -1) return { cat: "KDE Connect & Huion", desc: "KDE Connect (Drop Zone / Control Center)" };
            if (low.indexOf("kdeconnect-share") !== -1) return { cat: "KDE Connect & Huion", desc: "Quick Share File(s) to Phone" };
            if (low.indexOf("huion") !== -1) return { cat: "KDE Connect & Huion", desc: "Toggle Huion Stylus Output" };
            if (low.indexOf("screenshot-smart") !== -1) return { cat: "Screenshots & Recording", desc: "Frozen Area Screenshot & Annotate" };
            if (low.indexOf("screenshot-instant") !== -1) return { cat: "Screenshots & Recording", desc: "Instant Fullscreen Screenshot" };
            if (low.indexOf("screenshot-menu") !== -1) return { cat: "Screenshots & Recording", desc: "Open Screenshot Overlay" };
            if (low.indexOf("pin-tracing") !== -1) return { cat: "Screenshots & Recording", desc: "Toggle Pin Tracing (Click-Through)" };
            if (low.indexOf("pin-hide") !== -1) return { cat: "Screenshots & Recording", desc: "Hide / Show All Reference Pins" };
            if (low.indexOf("pin-close") !== -1) return { cat: "Screenshots & Recording", desc: "Close All Reference Pins" };
            if (low.indexOf("active-window") !== -1) return { cat: "Screenshots & Recording", desc: "Capture Active Window" };
            if (low.indexOf("pick-window") !== -1) return { cat: "Screenshots & Recording", desc: "Pick Window to Capture" };
            if (low.indexOf("annotate") !== -1) return { cat: "Screenshots & Recording", desc: "Area Capture into Annotator" };
            if (low.indexOf("delay") !== -1) return { cat: "Screenshots & Recording", desc: "3s Delayed Fullscreen Capture" };
            if (low.indexOf("qsshot all") !== -1 || low.indexOf("screenshot.sh all") !== -1) return { cat: "Screenshots & Recording", desc: "Capture All Monitors Combined" };
            if (low.indexOf("replay") !== -1) return { cat: "Screenshots & Recording", desc: "Toggle Screen Recording" };
            if (low.indexOf("cwdlaunch terminal") !== -1 || low.indexOf("cwd-launch.sh terminal") !== -1) return { cat: "Applications", desc: "Open Terminal (Inherit Active CWD)" };
            if (low.indexOf("cwdlaunch files") !== -1 || low.indexOf("cwd-launch.sh files") !== -1) return { cat: "Applications", desc: "Open Files in Active CWD (Nautilus)" };
            if (low.indexOf("winopacity opaque") !== -1 || low.indexOf("window-opacity-toggle.sh opaque") !== -1) return { cat: "Windows & Layout", desc: "Toggle Forced Solid Opaque Window" };
            if (low.indexOf("winopacity") !== -1 || low.indexOf("window-opacity-toggle") !== -1) return { cat: "Windows & Layout", desc: "Toggle Focused Window Translucency" };
            if (low.indexOf("docklaunch") !== -1 || low.indexOf("dock-launch") !== -1) {
                const dm = low.match(/([1-9])\s*$/);
                return { cat: "Applications", desc: "Dock Pinned App #" + (dm ? dm[1] : "") + " (Launch or Focus)" };
            }
            if (low.indexOf("launchfocus --new") !== -1 && low.indexOf("firefox") !== -1) return { cat: "Applications", desc: "Open New Firefox Window" };
            if (low.indexOf("launchfocus") !== -1 && low.indexOf("firefox") !== -1) return { cat: "Applications", desc: "Launch or Focus Firefox" };
            if (low.indexOf("launchfocus") !== -1 && low.indexOf("nautilus") !== -1) return { cat: "Applications", desc: "Launch or Focus Files (Nautilus)" };
            if (low.indexOf("launchfocus --new") !== -1 && low.indexOf("steam") !== -1) return { cat: "Applications", desc: "Force Launch Steam" };
            if (low.indexOf("launchfocus") !== -1 && low.indexOf("steam") !== -1) return { cat: "Applications", desc: "Launch or Focus Steam" };
            if (low.indexOf("alacritty") !== -1) return { cat: "Applications", desc: "Open Fresh Terminal (Home)" };
            if (low.indexOf("scratch") !== -1) return { cat: "Applications", desc: "Toggle Terminal Scratchpad" };
            if (low.indexOf("qsclip") !== -1 || low.indexOf("clipboard-picker") !== -1) return { cat: "Applications", desc: "Open Clipboard History" };
            if (low.indexOf("firefox") !== -1) return { cat: "Applications", desc: "Launch Firefox Browser" };
            if (low.indexOf("nautilus") !== -1) return { cat: "Applications", desc: "Launch Files (Nautilus)" };
            if (low.indexOf("whatsapp") !== -1) return { cat: "Applications", desc: "Open WhatsApp Web" };
            if (low.indexOf("steam") !== -1) return { cat: "Applications", desc: "Launch Steam" };
            if (low.indexOf("notify-send") !== -1 && low.indexOf("passthrough") === -1) return { cat: "Quickshell & UI", desc: "Send Test Notification" };
            if (low.indexOf("passthrough") !== -1) return { cat: "Lock & System", desc: "Toggle VM Keybind Passthrough" };
            if (low.indexOf("hyprctl reload") !== -1) return { cat: "Lock & System", desc: "Reload Hyprland Config" };
            if (low.indexOf("vol-up") !== -1) return { cat: "Media & Audio", desc: "Volume Up" };
            if (low.indexOf("vol-down") !== -1) return { cat: "Media & Audio", desc: "Volume Down" };
            if (low.indexOf("vol-mute") !== -1) return { cat: "Media & Audio", desc: "Toggle Audio Mute" };
            if (low.indexOf("mic-mute") !== -1) return { cat: "Media & Audio", desc: "Toggle Microphone Mute" };
            if (low.indexOf("bright-up") !== -1) return { cat: "Media & Audio", desc: "Brightness Up" };
            if (low.indexOf("bright-down") !== -1) return { cat: "Media & Audio", desc: "Brightness Down" };
            if (low.indexOf("play-pause") !== -1) return { cat: "Media & Audio", desc: "Media Play / Pause" };
            if (low.indexOf("playerctl next") !== -1) return { cat: "Media & Audio", desc: "Next Media Track" };
            if (low.indexOf("playerctl previous") !== -1) return { cat: "Media & Audio", desc: "Previous Media Track" };
            return { cat: sectionHint || "Applications", desc: a };
        }
        if (d === "killactive") return { cat: "Windows & Layout", desc: "Close Active Window" };
        if (d === "forcekillactive") return { cat: "Windows & Layout", desc: "Force Kill Active Window" };
        if (d === "fullscreen") return { cat: "Windows & Layout", desc: a === "1" ? "Maximize Window (Keep Bar)" : "Toggle True Fullscreen" };
        if (d === "togglefloating") return { cat: "Windows & Layout", desc: "Toggle Floating Window" };
        if (d === "settiled") return { cat: "Windows & Layout", desc: "Tile Active Window" };
        if (d === "pseudo") return { cat: "Windows & Layout", desc: "Toggle Pseudo-Tiling" };
        if (d === "pin") return { cat: "Windows & Layout", desc: "Pin Floating Window Across Workspaces" };
        if (d === "layoutmsg") {
            if (a === "swapsplit") return { cat: "Windows & Layout", desc: "Swap Split Panes" };
            if (a === "togglesplit") return { cat: "Windows & Layout", desc: "Toggle Split Orientation" };
            if (a.indexOf("preselect") === 0) return { cat: "Windows & Layout", desc: "Preselect Split Direction (" + a.replace("preselect ", "").toUpperCase() + ")" };
            return { cat: "Windows & Layout", desc: "Layout: " + a };
        }
        if (d === "movefocus") return { cat: "Windows & Layout", desc: "Move Focus (" + a.toUpperCase() + ")" };
        if (d === "swapwindow") return { cat: "Windows & Layout", desc: "Swap Window (" + a.toUpperCase() + ")" };
        if (d === "cyclenext") return { cat: "Windows & Layout", desc: a === "prev" ? "Focus Previous Window" : "Focus Next Window" };
        if (d === "focuscurrentorlast") return { cat: "Windows & Layout", desc: "Switch to Last Focused Window" };
        if (d === "resizeactive") return { cat: "Windows & Layout", desc: "Resize Active Window (" + a + ")" };
        if (d === "moveactive") return { cat: "Windows & Layout", desc: "Move Floating Window (" + a + ")" };
        if (d === "movewindow") return { cat: "Windows & Layout", desc: "Drag to Move Window" };
        if (d === "resizewindow") return { cat: "Windows & Layout", desc: "Drag to Resize Window" };
        if (d === "workspace") {
            if (a === "m-1") return { cat: "Workspaces", desc: "Previous Workspace on Monitor" };
            if (a === "m+1") return { cat: "Workspaces", desc: "Next Workspace on Monitor" };
            if (a === "previous") return { cat: "Workspaces", desc: "Return to Previous Workspace" };
            return { cat: "Workspaces", desc: "Switch to Workspace " + a };
        }
        if (d === "movetoworkspace") return { cat: "Workspaces", desc: "Move Window to Workspace " + a };
        if (d === "movetoworkspacesilent") return { cat: "Workspaces", desc: "Move Window Silently to Workspace " + a };
        if (d === "exit") return { cat: "Lock & System", desc: "Exit Hyprland Session" };
        if (d === "submap") return { cat: "Lock & System", desc: "Submap: " + a };
        return { cat: sectionHint || "Lock & System", desc: d + (a ? (" " + a) : "") };
    }

    function parseHyprlandConf(rawText) {
        if (!rawText) {
            win.parsedKeybinds = [];
            return;
        }
        const lines = rawText.split(/\r?\n/);
        const items = [];
        const seen = {};
        let sectionHint = "Quickshell & UI";

        for (let i = 0; i < lines.length; i++) {
            const line = lines[i].trim();
            if (!line) continue;
            if (line.indexOf("# ---") === 0) {
                if (line.indexOf("Workspace") !== -1) sectionHint = "Workspaces";
                else if (line.indexOf("Screenshot") !== -1 || line.indexOf("Recording") !== -1) sectionHint = "Screenshots & Recording";
                else if (line.indexOf("Audio") !== -1 || line.indexOf("Media") !== -1) sectionHint = "Media & Audio";
                else if (line.indexOf("Window") !== -1 || line.indexOf("Focus") !== -1 || line.indexOf("Resize") !== -1 || line.indexOf("Preselection") !== -1) sectionHint = "Windows & Layout";
                else if (line.indexOf("Application") !== -1) sectionHint = "Applications";
                else if (line.indexOf("Session") !== -1) sectionHint = "Lock & System";
                else sectionHint = "Quickshell & UI";
                continue;
            }
            if (line.indexOf("#") === 0) continue;
            const m = /^bind[elmrno]*\s*=\s*(.+)$/.exec(line);
            if (!m) continue;
            const parts = m[1].split(",");
            if (parts.length < 3) continue;

            const modsRaw = parts[0].trim();
            const keyRaw = parts[1].trim();
            const dispatcher = parts[2].trim();
            const arg = parts.slice(3).join(",").trim();

            if (dispatcher === "submap")
                continue;

            const keys = [];
            if (modsRaw !== "") {
                const mToks = modsRaw.split(/\s+/);
                for (let j = 0; j < mToks.length; j++) {
                    if (mToks[j]) keys.push(win.friendlyKeyToken(mToks[j]));
                }
            }
            if (keyRaw !== "")
                keys.push(win.friendlyKeyToken(keyRaw));

            const info = win.describeBind(dispatcher, arg, sectionHint);
            const sig = keys.join("+") + "|" + info.desc;
            if (seen[sig]) continue;
            seen[sig] = true;

            items.push({
                category: info.cat,
                keys: keys,
                keysText: keys.join(" + "),
                desc: info.desc
            });
        }

        const order = [
            "Quickshell & UI",
            "KDE Connect & Huion",
            "Lock & System",
            "Screenshots & Recording",
            "Applications",
            "Media & Audio",
            "Windows & Layout",
            "Workspaces"
        ];
        items.sort((a, b) => {
            const ia = order.indexOf(a.category);
            const ib = order.indexOf(b.category);
            if (ia !== ib) return (ia === -1 ? 99 : ia) - (ib === -1 ? 99 : ib);
            return 0;
        });
        win.parsedKeybinds = items;
    }

    readonly property var filteredKeybinds: {
        const q = win.keybindFilter.trim().toLowerCase();
        if (!q)
            return win.parsedKeybinds;
        return win.parsedKeybinds.filter((it) => {
            return it.keysText.toLowerCase().indexOf(q) !== -1
                || it.desc.toLowerCase().indexOf(q) !== -1
                || it.category.toLowerCase().indexOf(q) !== -1;
        });
    }

    function runHealthCheck() {
        if (healthProc.running)
            return;
        win.healthChecking = true;
        healthProc.running = true;
    }

    function loadFonts(force) {
        if (fontListProc.running)
            return;
        if (win.fontsLoaded && !force)
            return;
        win.fontsLoading = true;
        fontListProc.running = true;
    }

    function stepNavTab(delta) {
        const list = win.filteredNav || [];
        if (list.length <= 0)
            return;
        let idx = -1;
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].id === win.page) {
                idx = i;
                break;
            }
        }
        const next = idx < 0 ? 0 : ((idx + delta + list.length) % list.length);
        win.page = list[next].id;
    }

    function handleHubEscape() {
        if (hubSearch.activeFocus) {
            if (hubSearch.text !== "") {
                hubSearch.text = "";
                win.searchQuery = "";
                return;
            }
            hubKeyScope.forceActiveFocus();
            return;
        }
        if (win.activeFocusItem && win.activeFocusItem !== hubKeyScope
            && typeof win.activeFocusItem.selectAll === "function") {
            hubKeyScope.forceActiveFocus();
            return;
        }
        if (win.searchQuery !== "") {
            win.searchQuery = "";
            hubSearch.text = "";
            return;
        }
        win.open = false;
    }

    function _syncOpenState() {
        if (win.open) {
            closeTimer.stop();
            win.kbNavActive = false;
            if (!win._shown) {
                win._revealed = false;
                win._shown = true;
                openTimer.restart();
            } else {
                win._revealed = true;
            }
            Qt.callLater(function() {
                if (win.open)
                    hubKeyScope.forceActiveFocus();
            });
            if (win.page === "appearance") {
                win.loadFonts(false);
            } else if (win.page === "devices") {
                HardwareService.refreshControl();
                AudioService.refresh();
                KdeConnectService.refresh(false);
                win.runHealthCheck();
            } else if (win.page === "capture") {
                win.refreshRecentCaptures();
            } else if (win.page === "keybinds") {
                win.reloadKeybinds();
            }
        } else {
            openTimer.stop();
            win._revealed = false;
            if (win._shown) {
                if (Prefs.animSpeed === "off")
                    win._shown = false;
                else
                    closeTimer.restart();
            }
        }
    }

    Component.onCompleted: {
        if (win.open)
            win._syncOpenState();
    }

    Component.onDestruction: {
        openTimer.stop();
        closeTimer.stop();
        captureFeedbackTimer.stop();
        snapshotFeedbackTimer.stop();
        if (healthProc.running)
            healthProc.running = false;
        if (recentCapturesProc.running)
            recentCapturesProc.running = false;
        if (fontListProc.running)
            fontListProc.running = false;
    }

    onOpenChanged: win._syncOpenState()

    onPageChanged: {
        if (!win.open)
            return;
        contentFlick.contentY = 0;
        if (win.page === "appearance") {
            win.loadFonts(false);
        } else if (win.page === "devices") {
            HardwareService.refreshControl();
            AudioService.refresh();
            KdeConnectService.refresh(false);
            win.runHealthCheck();
        } else if (win.page === "capture") {
            win.refreshRecentCaptures();
        } else if (win.page === "keybinds") {
            win.reloadKeybinds();
        }
    }

    Timer {
        id: openTimer
        interval: 16
        repeat: false
        onTriggered: {
            if (win.open)
                win._revealed = true;
        }
    }

    Timer {
        id: closeTimer
        interval: Math.max(20, Theme.animExit + 20)
        repeat: false
        onTriggered: {
            if (!win.open)
                win._shown = false;
        }
    }

    Timer {
        id: captureFeedbackTimer
        interval: 2600
        repeat: false
        onTriggered: win.captureFeedback = ""
    }

    Timer {
        id: snapshotFeedbackTimer
        interval: 3000
        repeat: false
        onTriggered: win.snapshotFeedback = ""
    }

    Process {
        id: healthProc
        command: [
            "sh", "-c",
            "check_proc() { " +
            "  n=\"$1\"; pat=\"$2\"; " +
            "  if pgrep -f \"$pat\" >/dev/null 2>&1; then printf '%s\\tservice\\t1\\tRunning\\n' \"$n\"; " +
            "  elif command -v \"$n\" >/dev/null 2>&1; then printf '%s\\tservice\\t0\\tStopped\\n' \"$n\"; " +
            "  else printf '%s\\tservice\\t0\\tMissing\\n' \"$n\"; fi; " +
            "}; " +
            "check_bin() { " +
            "  n=\"$1\"; " +
            "  if command -v \"$n\" >/dev/null 2>&1; then printf '%s\\tbinary\\t1\\tInstalled\\n' \"$n\"; " +
            "  else printf '%s\\tbinary\\t0\\tMissing\\n' \"$n\"; fi; " +
            "}; " +
            "{ " +
            "  check_proc 'awww-daemon' '(^|/)awww-daemon'; " +
            "  check_proc 'kdeconnectd' '(^|/)kdeconnectd'; " +
            "  check_bin 'gpu-screen-recorder'; " +
            "  check_bin 'cava'; " +
            "  check_bin 'wl-paste'; " +
            "  check_bin 'matugen'; " +
            "  check_bin 'grim'; " +
            "} | jq -R -s 'split(\"\\n\") | map(select(length > 0)) | map(split(\"\\t\") | {name: .[0], kind: .[1], ok: (.[2] == \"1\"), detail: .[3]})'"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                win.healthChecking = false;
                const nativeRows = [
                    { name: "Notifications (Native)", kind: "native", ok: NotificationService.serverActive, detail: "Built-in" },
                    { name: "Polkit Agent (Native)",  kind: "native", ok: win.polkitRegistered, detail: win.polkitRegistered ? "Registered" : "Standby" },
                    { name: "IdleMonitor (Native)",   kind: "native", ok: IdleService.active, detail: IdleService.stayAwake ? "Paused" : "Active" }
                ];
                const raw = text.trim();
                if (!raw) {
                    win.healthChecks = nativeRows;
                    return;
                }
                try {
                    const arr = JSON.parse(raw);
                    win.healthChecks = Array.isArray(arr) ? nativeRows.concat(arr) : nativeRows;
                } catch (e) {
                    win.healthChecks = nativeRows;
                }
            }
        }
    }

    Process {
        id: logoPickerProc
        command: [
            "sh", "-c",
            "command -v zenity >/dev/null 2>&1 || exit 0; " +
            "zenity --file-selection --title='Select Top Bar Logo Image' --file-filter='Images | *.png *.svg *.webp *.jpg *.jpeg' 2>/dev/null || true"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const picked = text.trim();
                if (picked !== "") {
                    Prefs.set("barLogoImagePath", picked);
                    Prefs.set("barLogoMode", "image");
                }
            }
        }
    }

    Process {
        id: fontListProc
        command: [
            "sh", "-c",
            "if command -v fc-list >/dev/null 2>&1; then " +
            "  fc-list --format='%{family[0]}\\n' 2>/dev/null | sed '/^[[:space:]]*$/d' | sort -u; " +
            "  printf '___ARZON_MONO___\\n'; " +
            "  fc-list :mono --format='%{family[0]}\\n' 2>/dev/null | sed '/^[[:space:]]*$/d' | sort -u; " +
            "fi"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                win.fontsLoading = false;
                win.fontsLoaded = true;
                const raw = text || "";
                const parts = raw.split("___ARZON_MONO___");
                const parseLines = (chunk) => {
                    const out = [];
                    const seen = {};
                    const lines = String(chunk || "").split(/\r?\n/);
                    for (let i = 0; i < lines.length; i++) {
                        const s = lines[i].trim();
                        if (s && !seen[s]) {
                            seen[s] = true;
                            out.push(s);
                        }
                    }
                    return out;
                };
                win.uiFontList = parseLines(parts[0]);
                win.monoFontList = parts.length > 1 ? parseLines(parts[1]) : [];
            }
        }
    }

    Process {
        id: recentCapturesProc
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = text.trim();
                if (!raw) {
                    win.recentCaptures = [];
                    return;
                }
                try {
                    const arr = JSON.parse(raw);
                    win.recentCaptures = Array.isArray(arr) ? arr : [];
                } catch (e) {
                    win.recentCaptures = [];
                }
            }
        }
    }

    FileView {
        id: hyprConfFile
        path: Quickshell.env("HOME") + "/.config/hypr/hyprland.conf"
        watchChanges: false
        printErrors: false
        onLoaded: win.parseHyprlandConf(hyprConfFile.text())
        onLoadFailed: hyprFallbackFile.reload()
    }

    FileView {
        id: hyprFallbackFile
        path: Quickshell.env("HOME") + "/arzon130/modules/home/dots/hypr/hyprland.conf"
        watchChanges: false
        printErrors: false
        onLoaded: {
            if (win.parsedKeybinds.length === 0)
                win.parseHyprlandConf(hyprFallbackFile.text());
        }
    }

    Binding {
        target: win
        property: "screen"
        value: win.targetScreenObj
        when: win.targetScreenObj !== null
    }

    // Hide temporarily while native zenity picker runs so dialog never opens behind the modal
    visible: win._shown && !logoPickerProc.running
    color: "transparent"

    WlrLayershell.namespace: "arzon-qs-hub"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: win.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    anchors {
        top: true
        left: true
    }

    margins {
        left: Math.max(8, Math.round((win.screenW - win.winW) / 2))
        top: Math.max(Prefs.barHeight + 12, Math.round((win.screenH - win.winH) / 2))
    }

    implicitWidth: win.winW
    implicitHeight: win.winH

    Shortcut {
        sequence: "Escape"
        enabled: win.open
        onActivated: win.handleHubEscape()
    }

    Shortcut {
        sequence: "Ctrl+F"
        enabled: win.open
        onActivated: {
            hubSearch.forceActiveFocus();
            hubSearch.selectAll();
        }
    }

    Item {
        id: hubKeyScope
        focus: win.open
        Keys.onPressed: (ev) => {
            if (!win.open)
                return;
            if (ev.key === Qt.Key_Slash) {
                hubSearch.forceActiveFocus();
                hubSearch.selectAll();
                ev.accepted = true;
            } else if (ev.key === Qt.Key_Escape) {
                win.handleHubEscape();
                ev.accepted = true;
            } else if (ev.key === Qt.Key_Tab || ev.key === Qt.Key_Down || ev.key === Qt.Key_J) {
                win.kbNavActive = true;
                win.stepNavTab(1);
                ev.accepted = true;
            } else if (ev.key === Qt.Key_Backtab || ev.key === Qt.Key_Up || ev.key === Qt.Key_K) {
                win.kbNavActive = true;
                win.stepNavTab(-1);
                ev.accepted = true;
            }
        }
    }

    HoverHandler {
        enabled: win.open && win.kbNavActive
        onPointChanged: win.kbNavActive = false
    }

    // Clicking outside the modal frame inside shadow overhang closes the Hub
    MouseArea {
        anchors.fill: parent
        enabled: win.open
        onClicked: win.open = false
    }

    // === SHARED SETTING COMPONENTS (FIXED RIGHT-ALIGNED RESET COLUMN) ===
    // Every ToggleRow and SliderRow reserves an identical 54px control column on the right
    // and a 26px reset column immediately to its left, so all ↺ buttons line up vertically.
    component PageHeader: Item {
        id: ph
        property string icon: ""
        property string title: ""
        property string subtitle: ""
        width: parent.width
        height: ph.subtitle !== "" ? 40 : 30

        Row {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: 10

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 30
                height: 30
                radius: Theme.radiusSm
                color: Theme.accentTint
                border.width: 1
                border.color: Theme.accentBorder

                Icon {
                    anchors.centerIn: parent
                    text: ph.icon
                    size: 15
                    color: Theme.accent
                }
            }

            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 1

                Text {
                    text: ph.title
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fs(18)
                    font.weight: Font.Bold
                    color: Theme.text
                }

                Text {
                    visible: ph.subtitle !== ""
                    text: ph.subtitle
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fs(11)
                    color: Theme.subtext
                }
            }
        }
    }

    component SectionTitle: Row {
        id: st
        property string icon: ""
        property string title: ""
        spacing: 7

        Icon {
            visible: st.icon !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: st.icon
            size: 13
            color: Theme.accent
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: st.title
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fs(11)
            font.weight: Font.Bold
            color: Theme.accent
        }
    }

    component WidgetToggleTile: Rectangle {
        id: wtile
        property string title: ""
        property string desc: ""
        property string prefKey: ""
        property bool checked: false
        signal toggled()

        implicitHeight: 58
        Layout.fillWidth: true
        radius: Theme.radiusSm
        color: wtile.checked ? Theme.alpha(Theme.accentTint, 0.55) : Theme.alpha(Theme.surfaceLow, 0.72)
        border.width: 1
        border.color: wtile.checked ? Theme.accentBorder : Theme.borderSoft

        Behavior on color { ColorAnimation { duration: Theme.animFast } }
        Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

        Item {
            anchors.fill: parent
            anchors.leftMargin: 11
            anchors.rightMargin: 10

            Column {
                anchors.left: parent.left
                anchors.right: wtReset.left
                anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                Text {
                    width: parent.width
                    text: wtile.title
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fs(12)
                    font.weight: Font.DemiBold
                    color: Theme.text
                    elide: Text.ElideRight
                }

                Text {
                    visible: wtile.desc !== ""
                    width: parent.width
                    text: wtile.desc
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fs(10)
                    color: Theme.subtext
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
            }

            Item {
                id: wtReset
                anchors.right: wtSwitch.left
                anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                width: 24
                height: 24

                Chip {
                    anchors.centerIn: parent
                    visible: wtile.prefKey !== "" && !Prefs.isDefault(wtile.prefKey)
                    icon: "󰑐"
                    iconSize: 11
                    chipHeight: 22
                    padX: 5
                    onClicked: Prefs.resetKey(wtile.prefKey)
                }
            }

            Switch {
                id: wtSwitch
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                checked: wtile.checked
                onToggled: wtile.toggled()
            }
        }
    }

    component ToggleRow: Item {
        id: trow
        property string title: ""
        property string desc: ""
        property string prefKey: ""
        property bool checked: false
        signal toggled()

        width: parent.width
        height: Math.max(30, labelCol.implicitHeight)

        Column {
            id: labelCol
            anchors.left: parent.left
            anchors.right: resetSlot.left
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2

            Text {
                width: parent.width
                text: trow.title
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fs(13)
                font.weight: Font.DemiBold
                color: Theme.text
                elide: Text.ElideRight
            }

            Text {
                visible: trow.desc !== ""
                width: parent.width
                text: trow.desc
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fs(11)
                color: Theme.subtext
                wrapMode: Text.WordWrap
            }
        }

        // Fixed reset column aligned identically across every row in the Hub
        Item {
            id: resetSlot
            anchors.right: ctrlSlot.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            width: 26
            height: 24

            Chip {
                anchors.centerIn: parent
                visible: trow.prefKey !== "" && !Prefs.isDefault(trow.prefKey)
                icon: "󰑐"
                iconSize: 12
                chipHeight: 24
                padX: 6
                onClicked: Prefs.resetKey(trow.prefKey)
            }
        }

        Item {
            id: ctrlSlot
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 54
            height: 26

            Switch {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                checked: trow.checked
                onToggled: trow.toggled()
            }
        }
    }

    component SliderRow: Column {
        id: srow
        property string title: ""
        property string desc: ""
        property string prefKey: ""
        property real from: 0
        property real to: 100
        property real stepSize: 1
        property real value: 0
        property string valueText: ""
        signal moved(real v)
        signal resetClicked()

        width: parent.width
        spacing: 6

        Item {
            width: parent.width
            height: Math.max(24, sLabelCol.implicitHeight)

            Column {
                id: sLabelCol
                anchors.left: parent.left
                anchors.right: sResetSlot.left
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                spacing: 1

                Text {
                    width: parent.width
                    text: srow.title
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fs(13)
                    font.weight: Font.DemiBold
                    color: Theme.text
                    elide: Text.ElideRight
                }

                Text {
                    visible: srow.desc !== ""
                    width: parent.width
                    text: srow.desc
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fs(11)
                    color: Theme.subtext
                    wrapMode: Text.WordWrap
                }
            }

            // Fixed reset column aligned with ToggleRow
            Item {
                id: sResetSlot
                anchors.right: sValTxt.left
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                width: 26
                height: 24

                Chip {
                    anchors.centerIn: parent
                    visible: srow.prefKey !== "" && !Prefs.isDefault(srow.prefKey)
                    icon: "󰑐"
                    iconSize: 12
                    chipHeight: 24
                    padX: 6
                    onClicked: {
                        Prefs.resetKey(srow.prefKey);
                        srow.resetClicked();
                    }
                }
            }

            Text {
                id: sValTxt
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: 54
                horizontalAlignment: Text.AlignRight
                text: srow.valueText !== "" ? srow.valueText : String(Math.round(srow.value))
                font.family: Theme.fontMono
                font.pixelSize: Theme.fs(12)
                font.weight: Font.Bold
                color: Theme.accent
            }
        }

        Slider {
            width: parent.width
            from: srow.from
            to: srow.to
            stepSize: srow.stepSize
            value: srow.value
            onMoved: (v) => srow.moved(v)
            onCommitted: (v) => srow.moved(v)
        }
    }

    // === ANIMATED MODAL STAGE ===
    Item {
        id: stage
        anchors.centerIn: parent
        width: win.modalW
        height: win.modalH
        opacity: win._revealed ? 1.0 : 0.0
        scale: win._revealed ? 1.0 : 0.94

        Behavior on opacity {
            Anim { type: Anim.FastEffects }
        }
        Behavior on scale {
            Anim { type: win._revealed ? Anim.PopIn : Anim.FastEffects }
        }

        // Two-tier soft drop shadow
        Rectangle {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 5
            width: parent.width + 14
            height: parent.height + 12
            radius: Theme.radius + 10
            color: Theme.alpha(Theme.scrim, 0.24)
        }
        Rectangle {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 2
            width: parent.width + 5
            height: parent.height + 4
            radius: Theme.radius + 6
            color: Theme.alpha(Theme.scrim, 0.30)
        }

        Rectangle {
            anchors.fill: parent
            radius: Theme.radius + 4
            color: Theme.bgSolid
            border.width: 0
            clip: true

            // Crisp top-layer 1px border drawn above children so sidebar corners never paint over rim
            Rectangle {
                anchors.fill: parent
                radius: Theme.radius + 4
                color: "transparent"
                border.width: 1
                border.color: Theme.pillBorder
                z: 10
            }

            // Swallow clicks inside the modal so backdrop MouseArea does not close it
            MouseArea {
                anchors.fill: parent
            }

            // Subtle specular rim along top edge
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 18
                anchors.rightMargin: 18
                y: 1
                height: 1
                color: Theme.alpha(Theme.text, 0.09)
                z: 4
            }

            Row {
                anchors.fill: parent
                anchors.margins: 1

                // === FIXED LEFT CATEGORIZED SIDEBAR (matches inner Hub rounded corners cleanly) ===
                Rectangle {
                    width: 244
                    height: parent.height
                    topLeftRadius: Math.max(0, Theme.radius + 3)
                    bottomLeftRadius: Math.max(0, Theme.radius + 3)
                    topRightRadius: 0
                    bottomRightRadius: 0
                    color: Theme.surfaceLow
                    clip: true

                    Column {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 10

                        // Brand header
                        Row {
                            width: parent.width
                            spacing: 10

                            Rectangle {
                                width: 34
                                height: 34
                                radius: 10
                                color: Theme.accentTint
                                border.width: 1
                                border.color: Theme.accentBorder

                                Icon {
                                    anchors.centerIn: parent
                                    text: ""
                                    size: 18
                                    color: Theme.accent
                                }
                            }

                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 0

                                Text {
                                    text: "Arzon Hub"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fs(15)
                                    font.weight: Font.Bold
                                    color: Theme.text
                                }

                                Text {
                                    text: "Quickshell · Hyprland"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fs(10)
                                    color: Theme.subtext
                                }
                            }
                        }

                        // Global live search box
                        Rectangle {
                            width: parent.width
                            height: 32
                            radius: Theme.radiusPill
                            color: Theme.surfaceContainer
                            border.width: 1
                            border.color: hubSearch.activeFocus ? Theme.accent : Theme.borderSoft

                            Row {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 8
                                spacing: 6

                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "󰍉"
                                    size: 13
                                    color: Theme.subtext
                                }

                                TextInput {
                                    id: hubSearch
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - 24
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    color: Theme.text
                                    selectionColor: Theme.accent
                                    selectedTextColor: Theme.fgAccent
                                    clip: true
                                    text: win.searchQuery
                                    onTextChanged: {
                                        win.searchQuery = text;
                                        if (win.filteredNav.length > 0 && win.filteredNav.every((x) => x.id !== win.page))
                                            win.page = win.filteredNav[0].id;
                                    }
                                    Keys.onPressed: (ev) => {
                                        if (ev.key === Qt.Key_Escape) {
                                            win.handleHubEscape();
                                            ev.accepted = true;
                                        } else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) {
                                            hubKeyScope.forceActiveFocus();
                                            ev.accepted = true;
                                        } else if (ev.key === Qt.Key_Down || ev.key === Qt.Key_Tab) {
                                            win.kbNavActive = true;
                                            win.stepNavTab(1);
                                            ev.accepted = true;
                                        } else if (ev.key === Qt.Key_Up || ev.key === Qt.Key_Backtab) {
                                            win.kbNavActive = true;
                                            win.stepNavTab(-1);
                                            ev.accepted = true;
                                        }
                                    }

                                    Text {
                                        visible: hubSearch.text === ""
                                        text: "Search settings... (/)"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 12
                                        color: Theme.subtext
                                    }
                                }
                            }
                        }

                        // Categorized 6-tab navigation list with spring-gliding active indicator
                        Flickable {
                            id: navFlick
                            width: parent.width
                            height: parent.height - 128
                            contentWidth: width
                            contentHeight: navStage.height
                            clip: true

                            readonly property int activeNavIdx: {
                                const list = win.filteredNav || [];
                                for (let i = 0; i < list.length; i++) {
                                    if (list[i] && list[i].id === win.page)
                                        return i;
                                }
                                return -1;
                            }

                            Item {
                                id: navStage
                                width: navFlick.width
                                height: navCol.implicitHeight

                                // Single spring-gliding active tab highlight pill
                                Rectangle {
                                    id: activeNavPill
                                    readonly property Item activeWrap: (navFlick.activeNavIdx >= 0 && navRepeater.count > navFlick.activeNavIdx)
                                        ? navRepeater.itemAt(navFlick.activeNavIdx) : null
                                    visible: activeWrap !== null
                                    x: 0
                                    y: activeWrap ? (activeWrap.y + activeWrap.btnOffsetY) : 0
                                    width: parent.width
                                    height: 36
                                    radius: Theme.radiusSm
                                    color: Theme.accentTint
                                    border.width: win.kbNavActive ? 2 : 1
                                    border.color: win.kbNavActive ? Theme.accent : Theme.accentBorder
                                    z: 0

                                    // Left accent bar inside gliding highlight
                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.leftMargin: 3
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 3
                                        height: 18
                                        radius: 2
                                        color: Theme.accent
                                    }

                                    Behavior on y {
                                        Anim { type: Anim.SpatialSpring }
                                    }
                                }

                                Column {
                                    id: navCol
                                    width: parent.width
                                    spacing: 4
                                    z: 1

                                    Repeater {
                                        id: navRepeater
                                        model: win.filteredNav

                                        Column {
                                            id: navWrap
                                            required property var modelData
                                            required property int index
                                            width: navCol.width
                                            spacing: 4

                                            readonly property bool showGroup: index === 0 || win.filteredNav[index - 1].group !== modelData.group
                                            readonly property bool isActive: win.page === modelData.id
                                            readonly property real btnOffsetY: navBtn.y

                                            Text {
                                                visible: navWrap.showGroup
                                                topPadding: navWrap.index === 0 ? 4 : 12
                                                leftPadding: 8
                                                text: navWrap.modelData.group
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 10
                                                font.weight: Font.Bold
                                                color: Theme.subtext
                                            }

                                            Rectangle {
                                                id: navBtn
                                                width: parent.width
                                                height: 36
                                                radius: Theme.radiusSm
                                                color: (!navWrap.isActive && navMa.containsMouse) ? Theme.bgHover : "transparent"
                                                scale: navMa.pressed ? 0.97 : (navMa.containsMouse && !navWrap.isActive ? 1.02 : 1.0)

                                                Behavior on color { ColorAnimation { duration: Theme.animFast } }
                                                Behavior on scale { Anim { type: Anim.Jiggle } }

                                                Row {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 12
                                                    anchors.rightMargin: 10
                                                    spacing: 10

                                                    Icon {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        text: navWrap.modelData.icon
                                                        size: 14
                                                        color: navWrap.isActive ? Theme.accent : Theme.subtext
                                                        Behavior on color { ColorAnimation { duration: Theme.animFast } }
                                                    }

                                                    Text {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        width: parent.width - 26
                                                        text: navWrap.modelData.label
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: Theme.fs(12)
                                                        font.weight: navWrap.isActive ? Font.Bold : Font.Medium
                                                        color: navWrap.isActive ? Theme.accent : Theme.text
                                                        elide: Text.ElideRight
                                                        Behavior on color { ColorAnimation { duration: Theme.animFast } }
                                                    }
                                                }

                                                MouseArea {
                                                    id: navMa
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: win.page = navWrap.modelData.id
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Sidebar footer: discreet Reload Shell next to Close Hub
                        Row {
                            width: parent.width
                            spacing: 6

                            readonly property int btnW: Math.floor((width - 6) / 2)

                            Chip {
                                width: parent.btnW
                                icon: "󰑐"
                                label: "Reload Shell"
                                fontSize: 11
                                chipHeight: 30
                                padX: 6
                                onClicked: win.reloadShell()
                            }

                            Chip {
                                width: parent.btnW
                                icon: "󰅖"
                                label: "Close Hub"
                                fontSize: 11
                                chipHeight: 30
                                padX: 6
                                onClicked: win.open = false
                            }
                        }
                    }
                }

                // Vertical divider
                Rectangle {
                    width: 1
                    height: parent.height
                    color: Theme.borderSoft
                }

                // === RIGHT SCROLLABLE CONTENT PANE ===
                Flickable {
                    id: contentFlick
                    width: parent.width - 245
                    height: parent.height
                    contentWidth: width
                    contentHeight: contentWrap.implicitHeight + 36
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    Connections {
                        target: win
                        function onPageChanged() {
                            contentFlick.contentY = 0;
                            if (win.open && Prefs.animSpeed !== "off")
                                hubTabAnim.restart();
                        }
                    }

                    ParallelAnimation {
                        id: hubTabAnim
                        NumberAnimation {
                            target: contentWrap
                            property: "y"
                            from: 34
                            to: 18
                            duration: Theme.durSpatialSpring
                            easing.type: Theme.bounceIntensity > 0.001 ? Easing.OutBack : Easing.OutCubic
                            easing.overshoot: Theme.overshootSpatial
                        }
                        NumberAnimation {
                            target: contentWrap
                            property: "opacity"
                            from: 0.35
                            to: 1.0
                            duration: Theme.durFastEffects
                            easing.type: Easing.OutCubic
                        }
                        NumberAnimation {
                            target: contentWrap
                            property: "scale"
                            from: 0.985
                            to: 1.0
                            duration: Theme.durPopIn
                            easing.type: Theme.bounceIntensity > 0.001 ? Easing.OutBack : Easing.OutCubic
                            easing.overshoot: Theme.overshootPopIn
                        }
                    }

                    Column {
                        id: contentWrap
                        x: 22
                        y: 18
                        width: parent.width - 44
                        spacing: 14
                        transformOrigin: Item.Top

                        // ==============================================================
                        // TAB 1: APPEARANCE & THEME (LOOK & FEEL)
                        // ==============================================================
                        Column {
                            visible: win.page === "appearance"
                            width: parent.width
                            spacing: 12

                            PageHeader {
                                icon: "󰏘"
                                title: "Appearance & Theme"
                                subtitle: "Material 3 palette, wallpaper transitions, window glass & Hyprland geometry"
                            }

                            // Card 1: Wallpaper & Material 3 Palette
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 12

                                    SectionTitle { icon: "󰸉"; title: "WALLPAPER & COLOR SCHEME" }

                                    // Color Scheme Mode: Wallpaper Dynamic vs Fixed Scheme
                                    Column {
                                        width: parent.width
                                        spacing: 6

                                        Item {
                                            width: parent.width
                                            height: 18

                                            Text {
                                                anchors.left: parent.left
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "Color Scheme Mode"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: Theme.fs(12)
                                                font.weight: Font.DemiBold
                                                color: Theme.text
                                            }

                                            Text {
                                                anchors.right: parent.right
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: Prefs.colorMode === "preset"
                                                    ? ("Locked preset · " + Theme.findPreset(Prefs.colorPreset).label)
                                                    : "Dynamic Material 3 from active wallpaper"
                                                font.family: Theme.fontMono
                                                font.pixelSize: Theme.fs(10)
                                                color: Theme.accent
                                            }
                                        }

                                        Tabs {
                                            width: parent.width
                                            height: 32
                                            currentId: Prefs.colorMode
                                            tabs: [
                                                { id: "wallpaper", label: "Wallpaper Dynamic", icon: "󰸉" },
                                                { id: "preset",    label: "Fixed Scheme",      icon: "󰏘" }
                                            ]
                                            onSelected: (m) => ThemeBridge.setColorMode(m)
                                        }
                                    }

                                    // Curated Fixed Color Presets (compact swatch cards; 1-click activates Fixed Scheme)
                                    Flow {
                                        width: parent.width
                                        spacing: 8
                                        opacity: Prefs.colorMode === "preset" ? 1.0 : 0.82

                                        readonly property int cardW: Math.floor((width - 24) / 4)

                                        Repeater {
                                            model: Theme.colorPresets

                                            Rectangle {
                                                id: presetCard
                                                required property var modelData
                                                readonly property bool isActive: Prefs.colorMode === "preset" && Prefs.colorPreset === modelData.id

                                                width: Math.max(120, parent.cardW)
                                                height: 58
                                                radius: Theme.radiusSm
                                                color: modelData.surfaceContainer
                                                border.width: presetCard.isActive ? 2 : 1
                                                border.color: presetCard.isActive
                                                    ? modelData.primary
                                                    : (presetMa.containsMouse ? Theme.accentBorder : Theme.borderSoft)
                                                scale: presetMa.pressed ? 0.96 : (presetMa.containsMouse ? 1.02 : 1.0)

                                                Behavior on scale {
                                                    NumberAnimation {
                                                        duration: Prefs.animSpeed === "off" ? 0 : Math.round(140 * Theme.animScale)
                                                        easing.type: Easing.OutCubic
                                                    }
                                                }
                                                Behavior on border.color { ColorAnimation { duration: 140 } }

                                                Column {
                                                    anchors.fill: parent
                                                    anchors.margins: 8
                                                    spacing: 7

                                                    Item {
                                                        width: parent.width
                                                        height: 15

                                                        Text {
                                                            anchors.left: parent.left
                                                            anchors.right: presetCheck.visible ? presetCheck.left : parent.right
                                                            anchors.rightMargin: presetCheck.visible ? 4 : 0
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            text: presetCard.modelData.label
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: Theme.fs(11)
                                                            font.weight: presetCard.isActive ? Font.Bold : Font.DemiBold
                                                            color: presetCard.modelData.text
                                                            elide: Text.ElideRight
                                                        }

                                                        Icon {
                                                            id: presetCheck
                                                            visible: presetCard.isActive
                                                            anchors.right: parent.right
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            text: "󰄬"
                                                            size: 12
                                                            color: presetCard.modelData.primary
                                                        }
                                                    }

                                                    Row {
                                                        spacing: 5

                                                        Repeater {
                                                            model: [
                                                                presetCard.modelData.surface,
                                                                presetCard.modelData.primary,
                                                                presetCard.modelData.secondary,
                                                                presetCard.modelData.tertiary,
                                                                presetCard.modelData.error
                                                            ]
                                                            Rectangle {
                                                                required property color modelData
                                                                width: 14
                                                                height: 14
                                                                radius: 7
                                                                color: modelData
                                                                border.width: 1
                                                                border.color: Theme.alpha(presetCard.modelData.text, 0.24)
                                                            }
                                                        }
                                                    }
                                                }

                                                MouseArea {
                                                    id: presetMa
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: ThemeBridge.selectPreset(presetCard.modelData.id)
                                                }
                                            }
                                        }
                                    }

                                    Row {
                                        width: parent.width
                                        spacing: 14

                                        RoundedArt {
                                            width: 184
                                            height: 104
                                            radius: Theme.radiusSm
                                            color: Theme.surfaceLow
                                            borderColor: Theme.accentBorder
                                            fallbackIcon: "󰸉"
                                            iconSize: 22
                                            maxSourceWidth: 400
                                            maxSourceHeight: 240
                                            source: (win.open && WallpaperService.activePath !== "") ? ("file://" + WallpaperService.activePath) : ""
                                        }

                                        Column {
                                            width: parent.width - 198
                                            spacing: 10

                                            // Live Material 3 swatches
                                            Row {
                                                spacing: 10
                                                Repeater {
                                                    model: [
                                                        { c: Theme.surface,   lbl: "Bg" },
                                                        { c: Theme.primary,   lbl: "Pri" },
                                                        { c: Theme.secondary, lbl: "Sec" },
                                                        { c: Theme.tertiary,  lbl: "Ter" },
                                                        { c: Theme.error,     lbl: "Err" }
                                                    ]
                                                    Column {
                                                        required property var modelData
                                                        spacing: 3
                                                        Rectangle {
                                                            anchors.horizontalCenter: parent.horizontalCenter
                                                            width: 26
                                                            height: 26
                                                            radius: 13
                                                            color: modelData.c
                                                            border.width: 1
                                                            border.color: Theme.borderSoft
                                                        }
                                                        Text {
                                                            anchors.horizontalCenter: parent.horizontalCenter
                                                            text: modelData.lbl
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 9
                                                            color: Theme.subtext
                                                        }
                                                    }
                                                }
                                            }

                                            Row {
                                                spacing: 8

                                                Chip {
                                                    icon: "󰸉"
                                                    label: "Wallpaper Picker"
                                                    active: true
                                                    onClicked: {
                                                        win.open = false;
                                                        win.openDrawer("wallpapers");
                                                    }
                                                }

                                                Chip {
                                                    icon: "󰑐"
                                                    label: ThemeBridge.busy ? "Syncing..." : "Re-sync Palette"
                                                    onClicked: ThemeBridge.syncCurrent()
                                                }
                                            }
                                        }
                                    }

                                    // awww Transition & Default Picker Mode in 2 balanced columns
                                    Row {
                                        width: parent.width
                                        spacing: 12

                                        readonly property int halfW: Math.floor((width - 12) / 2)

                                        Column {
                                            width: parent.halfW
                                            spacing: 6

                                            Text {
                                                text: "awww Transition"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                font.weight: Font.DemiBold
                                                color: Theme.text
                                            }

                                            Tabs {
                                                width: parent.width
                                                height: 30
                                                currentId: Prefs.wallpaperTransition
                                                tabs: [
                                                    { id: "wipe",   label: "Wipe" },
                                                    { id: "grow",   label: "Grow" },
                                                    { id: "fade",   label: "Fade" },
                                                    { id: "center", label: "Center" }
                                                ]
                                                onSelected: (tr) => Prefs.set("wallpaperTransition", tr)
                                            }
                                        }

                                        Column {
                                            width: parent.halfW
                                            spacing: 6

                                            Text {
                                                text: "Default Picker Mode"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                font.weight: Font.DemiBold
                                                color: Theme.text
                                            }

                                            Tabs {
                                                width: parent.width
                                                height: 30
                                                currentId: (win.activeLauncherExperience === "morph" && Prefs.wallpaperViewMode === "list")
                                                    ? "carousel" : Prefs.wallpaperViewMode
                                                tabs: win.activeLauncherExperience === "morph"
                                                    ? [
                                                        { id: "carousel", label: "Carousel" },
                                                        { id: "grid",     label: "Grid" }
                                                    ]
                                                    : [
                                                        { id: "carousel", label: "Carousel" },
                                                        { id: "grid",     label: "Grid" },
                                                        { id: "list",     label: "List" }
                                                    ]
                                                onSelected: (vm) => Prefs.set("wallpaperViewMode", vm)
                                            }
                                        }
                                    }

                                    ToggleRow {
                                        title: "Live-Apply on Wallpaper Browse"
                                        desc: "Previews wallpapers automatically while navigating the picker (200ms debounce)"
                                        prefKey: "wallpaperLiveReload"
                                        checked: Prefs.wallpaperLiveReload
                                        onToggled: Prefs.set("wallpaperLiveReload", !Prefs.wallpaperLiveReload)
                                    }
                                }
                            }

                            // Card 2: Window & Glass Style (full-width Blur + compact 2x2 Hyprland geometry grid)
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 12

                                    SectionTitle { icon: "󰖯"; title: "WINDOW & GLASS STYLE" }

                                    SliderRow {
                                        title: "Glass Transparency & Blur"
                                        desc: "Controls surface translucency across Quickshell glass layers"
                                        prefKey: "blurAmount"
                                        from: 0
                                        to: 100
                                        stepSize: 1
                                        value: Math.round(Prefs.blurAmount * 100)
                                        valueText: Math.round(Prefs.blurAmount * 100) + "%"
                                        onMoved: (v) => Prefs.set("blurAmount", Math.round(v) / 100.0)
                                    }

                                    GridLayout {
                                        width: parent.width
                                        columns: 2
                                        columnSpacing: 16
                                        rowSpacing: 12

                                        Item {
                                            Layout.fillWidth: true
                                            implicitHeight: radiusSlider.implicitHeight
                                            SliderRow {
                                                id: radiusSlider
                                                title: "Corner Radius"
                                                desc: "Surface & Hyprland rounding"
                                                prefKey: "cornerRadius"
                                                from: 0
                                                to: 22
                                                stepSize: 1
                                                value: Prefs.cornerRadius
                                                valueText: Prefs.cornerRadius + "px"
                                                onMoved: (v) => {
                                                    const r = Math.round(v);
                                                    Prefs.set("cornerRadius", r);
                                                    Quickshell.execDetached(["hyprctl", "keyword", "decoration:rounding", String(r)]);
                                                }
                                                onResetClicked: Quickshell.execDetached(["hyprctl", "keyword", "decoration:rounding", String(Prefs.cornerRadius)])
                                            }
                                        }

                                        Item {
                                            Layout.fillWidth: true
                                            implicitHeight: gapsInSlider.implicitHeight
                                            SliderRow {
                                                id: gapsInSlider
                                                title: "Inner Gaps"
                                                desc: "Hyprland gaps_in spacing"
                                                prefKey: "hyprGapsIn"
                                                from: 0
                                                to: 24
                                                stepSize: 1
                                                value: Prefs.hyprGapsIn
                                                valueText: Prefs.hyprGapsIn + "px"
                                                onMoved: (v) => {
                                                    const g = Math.round(v);
                                                    Prefs.set("hyprGapsIn", g);
                                                    Quickshell.execDetached(["hyprctl", "keyword", "general:gaps_in", String(g)]);
                                                }
                                                onResetClicked: Quickshell.execDetached(["hyprctl", "keyword", "general:gaps_in", String(Prefs.hyprGapsIn)])
                                            }
                                        }

                                        Item {
                                            Layout.fillWidth: true
                                            implicitHeight: gapsOutSlider.implicitHeight
                                            SliderRow {
                                                id: gapsOutSlider
                                                title: "Outer Gaps"
                                                desc: "Hyprland gaps_out margins"
                                                prefKey: "hyprGapsOut"
                                                from: 0
                                                to: 40
                                                stepSize: 1
                                                value: Prefs.hyprGapsOut
                                                valueText: Prefs.hyprGapsOut + "px"
                                                onMoved: (v) => {
                                                    const g = Math.round(v);
                                                    Prefs.set("hyprGapsOut", g);
                                                    Quickshell.execDetached(["hyprctl", "keyword", "general:gaps_out", String(g)]);
                                                }
                                                onResetClicked: Quickshell.execDetached(["hyprctl", "keyword", "general:gaps_out", String(Prefs.hyprGapsOut)])
                                            }
                                        }

                                        Item {
                                            Layout.fillWidth: true
                                            implicitHeight: borderSlider.implicitHeight
                                            SliderRow {
                                                id: borderSlider
                                                title: "Border Size"
                                                desc: "Hyprland border_size width"
                                                prefKey: "hyprBorderSize"
                                                from: 0
                                                to: 6
                                                stepSize: 1
                                                value: Prefs.hyprBorderSize
                                                valueText: Prefs.hyprBorderSize + "px"
                                                onMoved: (v) => {
                                                    const b = Math.round(v);
                                                    Prefs.set("hyprBorderSize", b);
                                                    Quickshell.execDetached(["hyprctl", "keyword", "general:border_size", String(b)]);
                                                }
                                                onResetClicked: Quickshell.execDetached(["hyprctl", "keyword", "general:border_size", String(Prefs.hyprBorderSize)])
                                            }
                                        }
                                    }
                                }
                            }

                            // Card 3: Typography (Live UI Font, Monospace Font & Global Size Offset)
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 12

                                    Item {
                                        width: parent.width
                                        height: 26

                                        SectionTitle {
                                            anchors.left: parent.left
                                            anchors.verticalCenter: parent.verticalCenter
                                            icon: "󰛖"
                                            title: "TYPOGRAPHY"
                                        }

                                        Row {
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: 6

                                            Chip {
                                                icon: "󰑐"
                                                label: win.fontsLoading ? "Scanning..." : "Refresh"
                                                fontSize: 11
                                                iconSize: 12
                                                chipHeight: 24
                                                padX: 8
                                                onClicked: win.loadFonts(true)
                                            }

                                            Chip {
                                                icon: "󰁯"
                                                label: "Reset Fonts"
                                                active: win.hasCustomFonts
                                                fontSize: 11
                                                iconSize: 12
                                                chipHeight: 24
                                                padX: 8
                                                onClicked: Prefs.resetFonts()
                                            }
                                        }
                                    }

                                    // Live Preview Card (Heading, Body, Monospace Telemetry & Protected Icons)
                                    Rectangle {
                                        width: parent.width
                                        implicitHeight: typoPreviewCol.implicitHeight + 22
                                        height: implicitHeight
                                        radius: Theme.radiusSm
                                        color: Theme.alpha(Theme.surfaceLow, 0.82)
                                        border.width: 1
                                        border.color: Theme.borderSoft

                                        Column {
                                            id: typoPreviewCol
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            anchors.margins: 12
                                            spacing: 6

                                            Row {
                                                width: parent.width
                                                spacing: 8

                                                Text {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: "LIVE PREVIEW"
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: Theme.fs(10)
                                                    font.weight: Font.Bold
                                                    color: Theme.accent
                                                }

                                                Text {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    width: Math.max(80, parent.width - 96)
                                                    text: "UI: " + Theme.fontFamily + "  ·  Mono: " + Theme.fontMono + "  ·  Offset: " + (Prefs.fontSizeOffset > 0 ? ("+" + Prefs.fontSizeOffset) : String(Prefs.fontSizeOffset)) + "px"
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: Theme.fs(10)
                                                    color: Theme.subtext
                                                    elide: Text.ElideRight
                                                    horizontalAlignment: Text.AlignRight
                                                }
                                            }

                                            Text {
                                                width: parent.width
                                                text: "The quick brown fox jumps over the lazy dog"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: Theme.fs(15)
                                                font.weight: Font.Bold
                                                color: Theme.text
                                                elide: Text.ElideRight
                                            }

                                            Text {
                                                width: parent.width
                                                text: "Crisp shell typography across top bar pills, popups, notifications, and settings."
                                                font.family: Theme.fontSans
                                                font.pixelSize: Theme.fs(12)
                                                color: Theme.inkMuted
                                                wrapMode: Text.WordWrap
                                            }

                                            Item {
                                                width: parent.width
                                                height: Math.max(22, monoSampleTxt.implicitHeight)

                                                Text {
                                                    id: monoSampleTxt
                                                    anchors.left: parent.left
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: "19:45:02 · 180Hz · #9FA8FF · 60 FPS"
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: Theme.fs(12)
                                                    font.weight: Font.DemiBold
                                                    color: Theme.secondary
                                                }

                                                Row {
                                                    anchors.right: parent.right
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    spacing: 8

                                                    Icon { anchors.verticalCenter: parent.verticalCenter; text: "󰏘"; size: 14; color: Theme.accent }
                                                    Icon { anchors.verticalCenter: parent.verticalCenter; text: "󰥔"; size: 14; color: Theme.text }
                                                    Icon { anchors.verticalCenter: parent.verticalCenter; text: "󰕾"; size: 14; color: Theme.tertiary }
                                                    Icon { anchors.verticalCenter: parent.verticalCenter; text: "󰤨"; size: 14; color: Theme.success }
                                                    Icon { anchors.verticalCenter: parent.verticalCenter; text: "󰂯"; size: 14; color: Theme.secondary }
                                                    Icon { anchors.verticalCenter: parent.verticalCenter; text: "󰹑"; size: 14; color: Theme.warning }
                                                    Icon { anchors.verticalCenter: parent.verticalCenter; text: "󰌾"; size: 14; color: Theme.subtext }
                                                }
                                            }
                                        }
                                    }

                                    // Global Font Size Offset (-2 .. +2 px)
                                    Column {
                                        width: parent.width
                                        spacing: 6

                                        Item {
                                            width: parent.width
                                            height: Math.max(24, offsetLblCol.implicitHeight)

                                            Column {
                                                id: offsetLblCol
                                                anchors.left: parent.left
                                                anchors.right: offsetResetSlot.left
                                                anchors.rightMargin: 8
                                                anchors.verticalCenter: parent.verticalCenter
                                                spacing: 1

                                                Text {
                                                    width: parent.width
                                                    text: "Font Size Offset"
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: Theme.fs(13)
                                                    font.weight: Font.DemiBold
                                                    color: Theme.text
                                                }

                                                Text {
                                                    width: parent.width
                                                    text: "Global strict-integer text adjustment across bar, popups, notifications & Hub"
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: Theme.fs(11)
                                                    color: Theme.subtext
                                                    elide: Text.ElideRight
                                                }
                                            }

                                            Item {
                                                id: offsetResetSlot
                                                anchors.right: parent.right
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: 26
                                                height: 24

                                                Chip {
                                                    anchors.centerIn: parent
                                                    visible: Prefs.fontSizeOffset !== 0
                                                    icon: "󰑐"
                                                    iconSize: 12
                                                    chipHeight: 24
                                                    padX: 6
                                                    onClicked: Prefs.set("fontSizeOffset", 0)
                                                }
                                            }
                                        }

                                        Tabs {
                                            width: parent.width
                                            height: 30
                                            currentId: String(Prefs.fontSizeOffset)
                                            tabs: [
                                                { id: "-2", label: "-2 px" },
                                                { id: "-1", label: "-1 px" },
                                                { id: "0",  label: "0 px" },
                                                { id: "1",  label: "+1 px" },
                                                { id: "2",  label: "+2 px" }
                                            ]
                                            onSelected: (v) => Prefs.set("fontSizeOffset", parseInt(v, 10))
                                        }
                                    }

                                    // 2-Column Searchable Font Pickers (UI Font | Monospace Font)
                                    Row {
                                        width: parent.width
                                        spacing: 12

                                        readonly property int colW: Math.floor((width - 12) / 2)

                                        // Column A: UI Font Picker
                                        Column {
                                            width: parent.colW
                                            spacing: 6

                                            Item {
                                                width: parent.width
                                                height: 20

                                                Text {
                                                    anchors.left: parent.left
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: "UI Font"
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: Theme.fs(12)
                                                    font.weight: Font.Bold
                                                    color: Theme.text
                                                }

                                                Text {
                                                    anchors.right: parent.right
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    width: Math.max(60, parent.width - 74)
                                                    horizontalAlignment: Text.AlignRight
                                                    text: Prefs.uiFont !== "" ? Prefs.uiFont : "System Default"
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: Theme.fs(10)
                                                    color: Prefs.uiFont !== "" ? Theme.accent : Theme.subtext
                                                    elide: Text.ElideRight
                                                }
                                            }

                                            // UI Font Search Input
                                            Rectangle {
                                                width: parent.width
                                                height: 30
                                                radius: Theme.radiusPill
                                                color: Theme.surfaceContainer
                                                border.width: 1
                                                border.color: uiFontSearchInput.activeFocus ? Theme.accent : Theme.borderSoft

                                                Row {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 10
                                                    anchors.rightMargin: 8
                                                    spacing: 6

                                                    Icon {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        text: "󰍉"
                                                        size: 12
                                                        color: Theme.subtext
                                                    }

                                                    TextInput {
                                                        id: uiFontSearchInput
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        width: parent.width - (win.uiFontSearch !== "" ? 38 : 20)
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: Theme.fs(11)
                                                        color: Theme.text
                                                        selectionColor: Theme.accent
                                                        selectedTextColor: Theme.fgAccent
                                                        clip: true
                                                        text: win.uiFontSearch
                                                        onTextChanged: win.uiFontSearch = text

                                                        Text {
                                                            visible: uiFontSearchInput.text === ""
                                                            text: "Filter UI fonts (" + win.uiFontList.length + ")..."
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: Theme.fs(11)
                                                            color: Theme.subtext
                                                        }
                                                    }

                                                    Icon {
                                                        visible: win.uiFontSearch !== ""
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        text: "󰅖"
                                                        size: 12
                                                        color: Theme.subtext

                                                        MouseArea {
                                                            anchors.fill: parent
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: win.uiFontSearch = ""
                                                        }
                                                    }
                                                }
                                            }

                                            // UI Font Scrollable List
                                            Rectangle {
                                                width: parent.width
                                                height: 184
                                                radius: Theme.radiusSm
                                                color: Theme.alpha(Theme.surfaceLow, 0.72)
                                                border.width: 1
                                                border.color: Theme.borderSoft
                                                clip: true

                                                ListView {
                                                    id: uiFontListView
                                                    anchors.fill: parent
                                                    anchors.margins: 4
                                                    spacing: 3
                                                    clip: true
                                                    boundsBehavior: Flickable.StopAtBounds
                                                    model: win.filteredUiFonts

                                                    delegate: Rectangle {
                                                        id: uiFontRow
                                                        required property var modelData
                                                        readonly property bool selected: Prefs.uiFont === uiFontRow.modelData.value

                                                        width: uiFontListView.width
                                                        height: 28
                                                        radius: Theme.radiusSm
                                                        color: uiFontRow.selected
                                                            ? Theme.accentTint
                                                            : (uiRowMa.containsMouse ? Theme.bgHover : "transparent")
                                                        border.width: uiFontRow.selected ? 1 : 0
                                                        border.color: Theme.accentBorder

                                                        Row {
                                                            anchors.fill: parent
                                                            anchors.leftMargin: 9
                                                            anchors.rightMargin: 8
                                                            spacing: 6

                                                            Text {
                                                                anchors.verticalCenter: parent.verticalCenter
                                                                width: parent.width - 20
                                                                text: uiFontRow.modelData.label
                                                                font.family: uiFontRow.modelData.value !== "" ? uiFontRow.modelData.value : Theme.defaultUiFont
                                                                font.pixelSize: Theme.fs(12)
                                                                font.weight: uiFontRow.selected ? Font.Bold : Font.Normal
                                                                color: uiFontRow.selected ? Theme.accent : Theme.text
                                                                elide: Text.ElideRight
                                                            }

                                                            Icon {
                                                                visible: uiFontRow.selected
                                                                anchors.verticalCenter: parent.verticalCenter
                                                                text: "󰄬"
                                                                size: 13
                                                                color: Theme.accent
                                                            }
                                                        }

                                                        MouseArea {
                                                            id: uiRowMa
                                                            anchors.fill: parent
                                                            hoverEnabled: true
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: Prefs.set("uiFont", uiFontRow.modelData.value)
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        // Column B: Monospace Font Picker
                                        Column {
                                            width: parent.colW
                                            spacing: 6

                                            Item {
                                                width: parent.width
                                                height: 20

                                                Text {
                                                    anchors.left: parent.left
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: "Monospace Font"
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: Theme.fs(12)
                                                    font.weight: Font.Bold
                                                    color: Theme.text
                                                }

                                                Text {
                                                    anchors.right: parent.right
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    width: Math.max(60, parent.width - 118)
                                                    horizontalAlignment: Text.AlignRight
                                                    text: Prefs.monoFont !== "" ? Prefs.monoFont : "System Default"
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: Theme.fs(10)
                                                    color: Prefs.monoFont !== "" ? Theme.accent : Theme.subtext
                                                    elide: Text.ElideRight
                                                }
                                            }

                                            // Monospace Font Search Input
                                            Rectangle {
                                                width: parent.width
                                                height: 30
                                                radius: Theme.radiusPill
                                                color: Theme.surfaceContainer
                                                border.width: 1
                                                border.color: monoFontSearchInput.activeFocus ? Theme.accent : Theme.borderSoft

                                                Row {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 10
                                                    anchors.rightMargin: 8
                                                    spacing: 6

                                                    Icon {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        text: "󰍉"
                                                        size: 12
                                                        color: Theme.subtext
                                                    }

                                                    TextInput {
                                                        id: monoFontSearchInput
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        width: parent.width - (win.monoFontSearch !== "" ? 38 : 20)
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: Theme.fs(11)
                                                        color: Theme.text
                                                        selectionColor: Theme.accent
                                                        selectedTextColor: Theme.fgAccent
                                                        clip: true
                                                        text: win.monoFontSearch
                                                        onTextChanged: win.monoFontSearch = text

                                                        Text {
                                                            visible: monoFontSearchInput.text === ""
                                                            text: "Filter mono fonts (" + win.monoFontList.length + ")..."
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: Theme.fs(11)
                                                            color: Theme.subtext
                                                        }
                                                    }

                                                    Icon {
                                                        visible: win.monoFontSearch !== ""
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        text: "󰅖"
                                                        size: 12
                                                        color: Theme.subtext

                                                        MouseArea {
                                                            anchors.fill: parent
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: win.monoFontSearch = ""
                                                        }
                                                    }
                                                }
                                            }

                                            // Monospace Font Scrollable List
                                            Rectangle {
                                                width: parent.width
                                                height: 184
                                                radius: Theme.radiusSm
                                                color: Theme.alpha(Theme.surfaceLow, 0.72)
                                                border.width: 1
                                                border.color: Theme.borderSoft
                                                clip: true

                                                ListView {
                                                    id: monoFontListView
                                                    anchors.fill: parent
                                                    anchors.margins: 4
                                                    spacing: 3
                                                    clip: true
                                                    boundsBehavior: Flickable.StopAtBounds
                                                    model: win.filteredMonoFonts

                                                    delegate: Rectangle {
                                                        id: monoFontRow
                                                        required property var modelData
                                                        readonly property bool selected: Prefs.monoFont === monoFontRow.modelData.value

                                                        width: monoFontListView.width
                                                        height: 28
                                                        radius: Theme.radiusSm
                                                        color: monoFontRow.selected
                                                            ? Theme.accentTint
                                                            : (monoRowMa.containsMouse ? Theme.bgHover : "transparent")
                                                        border.width: monoFontRow.selected ? 1 : 0
                                                        border.color: Theme.accentBorder

                                                        Row {
                                                            anchors.fill: parent
                                                            anchors.leftMargin: 9
                                                            anchors.rightMargin: 8
                                                            spacing: 6

                                                            Text {
                                                                anchors.verticalCenter: parent.verticalCenter
                                                                width: parent.width - 20
                                                                text: monoFontRow.modelData.label
                                                                font.family: monoFontRow.modelData.value !== "" ? monoFontRow.modelData.value : Theme.defaultMonoFont
                                                                font.pixelSize: Theme.fs(12)
                                                                font.weight: monoFontRow.selected ? Font.Bold : Font.Normal
                                                                color: monoFontRow.selected ? Theme.accent : Theme.text
                                                                elide: Text.ElideRight
                                                            }

                                                            Icon {
                                                                visible: monoFontRow.selected
                                                                anchors.verticalCenter: parent.verticalCenter
                                                                text: "󰄬"
                                                                size: 13
                                                                color: Theme.accent
                                                            }
                                                        }

                                                        MouseArea {
                                                            id: monoRowMa
                                                            anchors.fill: parent
                                                            hoverEnabled: true
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: Prefs.set("monoFont", monoFontRow.modelData.value)
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Card 4: Icon & Folder Theme
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 10

                                    SectionTitle { icon: "󰉋"; title: "ICON & FOLDER THEME" }

                                    ToggleRow {
                                        title: "Dynamic Nautilus Folder Icons"
                                        desc: "Recolors Papirus-Dark folder SVGs to match the active wallpaper accent"
                                        prefKey: "dynamicFolders"
                                        checked: Prefs.dynamicFolders
                                        onToggled: {
                                            Prefs.set("dynamicFolders", !Prefs.dynamicFolders);
                                            ThemeBridge.syncCurrent();
                                        }
                                    }
                                }
                            }
                        }

                        // ==============================================================
                        // TAB 1B: MOTION & LAUNCHER (LOOK & FEEL)
                        // ==============================================================
                        Column {
                            visible: win.page === "motion"
                            width: parent.width
                            spacing: 12

                            PageHeader {
                                icon: "󱐋"
                                title: "Motion & Launcher"
                                subtitle: "180Hz spatial animation tuning, unified launcher experience, and lock screen"
                            }

                            // Card 1: Motion & Animations
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 12

                                    SectionTitle { icon: "󱐋"; title: "MOTION & ANIMATIONS" }

                                    Column {
                                        width: parent.width
                                        spacing: 8

                                        Column {
                                            width: parent.width
                                            spacing: 1

                                            Text {
                                                text: "Motion Presets"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 13
                                                font.weight: Font.DemiBold
                                                color: Theme.text
                                            }

                                            Text {
                                                text: "180Hz per-frame spatial easing & bounce presets"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 11
                                                color: Theme.subtext
                                            }
                                        }

                                        Tabs {
                                            width: parent.width
                                            height: 32
                                            currentId: win.activeMotionPreset
                                            tabs: [
                                                { id: "off",        label: "Off" },
                                                { id: "snappy",     label: "Snappy" },
                                                { id: "expressive", label: "Expressive" },
                                                { id: "slow",       label: "Slow & Bouncy" }
                                            ]
                                            onSelected: (p) => win.applyMotionPreset(p)
                                        }
                                    }

                                    // Slider 1: Animation Duration Multiplier (0.50x - 2.50x)
                                    SliderRow {
                                        title: "Animation Duration"
                                        desc: "Global timing multiplier (higher = slower and more visible)"
                                        prefKey: "animDurationScale"
                                        from: 0.50
                                        to: 2.50
                                        stepSize: 0.05
                                        value: Prefs.animDurationScale
                                        valueText: Prefs.animSpeed === "off"
                                            ? "Off"
                                            : (Prefs.animDurationScale.toFixed(2) + "x")
                                        onMoved: (v) => {
                                            const rounded = Math.round(v * 20) / 20;
                                            Prefs.set("animDurationScale", rounded);
                                            if (Prefs.animSpeed === "off")
                                                win.applyHyprAnimSpeed("smooth");
                                        }
                                    }

                                    // Slider 2: Jiggle / Bounce Intensity (0% - 100%)
                                    SliderRow {
                                        title: "Jiggle / Bounce Intensity"
                                        desc: "Elastic overshoot strength (~" + Theme.durSpatialSpring + "ms morph · " + Math.round(Theme.overshootSpatial * 100) / 100 + " overshoot)"
                                        prefKey: "animBounce"
                                        from: 0.0
                                        to: 1.0
                                        stepSize: 0.05
                                        value: Prefs.animBounce
                                        valueText: Math.round(Prefs.animBounce * 100) + "%"
                                        onMoved: (v) => {
                                            const rounded = Math.round(v * 20) / 20;
                                            Prefs.set("animBounce", rounded);
                                            if (Prefs.animSpeed === "off")
                                                win.applyHyprAnimSpeed("smooth");
                                        }
                                    }

                                    // Interactive Live Motion Tester ("Test Motion" — pill-to-card morph + jiggle)
                                    Rectangle {
                                        id: animPreviewStage
                                        width: parent.width
                                        height: 126
                                        radius: Theme.radiusSm
                                        color: Theme.surfaceLow
                                        border.width: 1
                                        border.color: previewMa.containsMouse ? Theme.accentBorder : Theme.borderSoft
                                        clip: true

                                        property bool morphed: false

                                        function triggerTest() {
                                            if (Prefs.animSpeed === "off") {
                                                animPreviewStage.morphed = !animPreviewStage.morphed;
                                                return;
                                            }
                                            testResetTimer.stop();
                                            if (animPreviewStage.morphed) {
                                                animPreviewStage.morphed = false;
                                                testReopenTimer.restart();
                                            } else {
                                                animPreviewStage.morphed = true;
                                                testResetTimer.restart();
                                            }
                                        }

                                        Timer {
                                            id: testReopenTimer
                                            interval: Math.max(40, Theme.animExit + 40)
                                            repeat: false
                                            onTriggered: {
                                                animPreviewStage.morphed = true;
                                                testResetTimer.restart();
                                            }
                                        }

                                        Timer {
                                            id: testResetTimer
                                            interval: Math.max(550, Theme.durSpatialSpring + 520)
                                            repeat: false
                                            onTriggered: animPreviewStage.morphed = false
                                        }

                                        Rectangle {
                                            anchors.fill: parent
                                            gradient: Gradient {
                                                orientation: Gradient.Horizontal
                                                GradientStop { position: 0.0; color: Theme.alpha(Theme.primaryContainer, 0.34) }
                                                GradientStop { position: 0.5; color: Theme.alpha(Theme.surfaceLow, 0.65) }
                                                GradientStop { position: 1.0; color: Theme.alpha(Theme.tertiary, 0.20) }
                                            }
                                        }

                                        Text {
                                            anchors.top: parent.top
                                            anchors.left: parent.left
                                            anchors.margins: 10
                                            text: "MOTION LAB · " + (Prefs.animSpeed === "off"
                                                ? "OFF"
                                                : (Prefs.animDurationScale.toFixed(2) + "x (" + Theme.durSpatialSpring + "ms) · Bounce " + Math.round(Prefs.animBounce * 100) + "%"))
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 10
                                            font.weight: Font.Bold
                                            color: Theme.accent
                                        }

                                        Chip {
                                            id: testMotionBtn
                                            anchors.top: parent.top
                                            anchors.right: parent.right
                                            anchors.margins: 7
                                            icon: "󰐊"
                                            label: "Test Motion"
                                            active: true
                                            chipHeight: 24
                                            fontSize: 10
                                            padX: 10
                                            z: 3
                                            onClicked: animPreviewStage.triggerTest()
                                        }

                                        // Interactive morphing pill <-> rounded card preview
                                        Rectangle {
                                            id: miniWin
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            anchors.bottom: parent.bottom
                                            anchors.bottomMargin: animPreviewStage.morphed ? 10 : 28
                                            width: animPreviewStage.morphed ? 286 : 124
                                            height: animPreviewStage.morphed ? 76 : 30
                                            radius: animPreviewStage.morphed ? Math.min(20, Prefs.cornerRadius + 2) : 15
                                            color: animPreviewStage.morphed ? Theme.bg : Theme.accentTint
                                            border.width: Math.max(1, Prefs.hyprBorderSize)
                                            border.color: Theme.accentBorder
                                            scale: animPreviewStage.morphed ? 1.0 : (previewMa.containsMouse ? 1.04 : 1.0)
                                            clip: true

                                            Behavior on width { Anim { type: animPreviewStage.morphed ? Anim.SpatialSpring : Anim.FastEffects; duration: animPreviewStage.morphed ? Theme.durSpatialSpring : Theme.animExit } }
                                            Behavior on height { Anim { type: animPreviewStage.morphed ? Anim.SpatialSpring : Anim.FastEffects; duration: animPreviewStage.morphed ? Theme.durSpatialSpring : Theme.animExit } }
                                            Behavior on radius { Anim { type: animPreviewStage.morphed ? Anim.SpatialSpring : Anim.FastEffects; duration: animPreviewStage.morphed ? Theme.durSpatialSpring : Theme.animExit } }
                                            Behavior on anchors.bottomMargin { Anim { type: animPreviewStage.morphed ? Anim.SpatialSpring : Anim.FastEffects; duration: animPreviewStage.morphed ? Theme.durSpatialSpring : Theme.animExit } }
                                            Behavior on scale { Anim { type: Anim.Jiggle } }
                                            Behavior on color { ColorAnimation { duration: Theme.animFast } }

                                            Text {
                                                anchors.centerIn: parent
                                                visible: opacity > 0.01
                                                opacity: animPreviewStage.morphed ? 0.0 : 1.0
                                                text: "Click to morph"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 11
                                                font.weight: Font.Bold
                                                color: Theme.accent
                                                Behavior on opacity { Anim { type: Anim.FastEffects } }
                                            }

                                            Item {
                                                anchors.fill: parent
                                                opacity: animPreviewStage.morphed ? 1.0 : 0.0
                                                visible: opacity > 0.01
                                                Behavior on opacity { Anim { type: Anim.FastEffects } }

                                                Row {
                                                    anchors.top: parent.top
                                                    anchors.left: parent.left
                                                    anchors.margins: 10
                                                    spacing: 5
                                                    Rectangle { width: 7; height: 7; radius: 4; color: Theme.error }
                                                    Rectangle { width: 7; height: 7; radius: 4; color: Theme.warning }
                                                    Rectangle { width: 7; height: 7; radius: 4; color: Theme.success }
                                                }

                                                Text {
                                                    anchors.top: parent.top
                                                    anchors.right: parent.right
                                                    anchors.margins: 9
                                                    text: Prefs.cornerRadius + "px · " + Math.round(Prefs.blurAmount * 100) + "% glass"
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 9
                                                    color: Theme.subtext
                                                }

                                                Column {
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.bottom: parent.bottom
                                                    anchors.margins: 10
                                                    spacing: 5
                                                    Rectangle { width: parent.width * 0.62; height: 7; radius: 4; color: Theme.alpha(Theme.text, 0.55) }
                                                    Rectangle { width: parent.width * 0.86; height: 6; radius: 3; color: Theme.alpha(Theme.subtext, 0.35) }
                                                }
                                            }
                                        }

                                        MouseArea {
                                            id: previewMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: animPreviewStage.triggerTest()
                                        }
                                    }
                                }
                            }

                            // Card 2: Launcher & Dock (unified Launcher Experience + conditional Dock Pill Mode)
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 12

                                    SectionTitle { icon: "󰀻"; title: "LAUNCHER & DOCK" }

                                    Column {
                                        width: parent.width
                                        spacing: 6

                                        Text {
                                            text: "Launcher Experience (Super + Space & Bar Logo)"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            color: Theme.text
                                        }

                                        Tabs {
                                            width: parent.width
                                            height: 32
                                            currentId: win.activeLauncherExperience
                                            tabs: [
                                                { id: "morph",    label: "Bottom Morph",     icon: "󰘔" },
                                                { id: "centered", label: "Centered Palette", icon: "󰍉" },
                                                { id: "rofi",     label: "Classic Rofi",     icon: "󰀜" }
                                            ]
                                            onSelected: (e) => win.applyLauncherExperience(e)
                                        }
                                    }

                                    Column {
                                        visible: win.activeLauncherExperience === "morph"
                                        width: parent.width
                                        spacing: 6

                                        Text {
                                            text: "Dock Visibility"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            color: Theme.text
                                        }

                                        Text {
                                            width: parent.width
                                            text: Prefs.dockPillMode === "always"
                                                ? "Keeps the dock pill pinned at the bottom of the desktop"
                                                : "Auto-hides and slides up when the cursor approaches the bottom edge"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            color: Theme.inkMuted
                                            wrapMode: Text.WordWrap
                                        }

                                        Tabs {
                                            width: parent.width
                                            height: 32
                                            currentId: Prefs.dockPillMode
                                            tabs: [
                                                { id: "smart",  label: "Smart (Hover Edge)", icon: "󰈉" },
                                                { id: "always", label: "Always Visible",     icon: "󰈈" }
                                            ]
                                            onSelected: (m) => Prefs.set("dockPillMode", m)
                                        }

                                        ToggleRow {
                                            title: "Dock Shortcut Badges (1–9)"
                                            desc: "Show discreet 1–9 key badges on pinned dock icons for Super + Alt + 1..9"
                                            prefKey: "dockShortcutBadges"
                                            checked: Prefs.dockShortcutBadges
                                            onToggled: Prefs.set("dockShortcutBadges", !Prefs.dockShortcutBadges)
                                        }
                                    }

                                    // Workspace-aligned Dock App Slots (1-9)
                                    Column {
                                        width: parent.width
                                        spacing: 8

                                        ToggleRow {
                                            title: "Open App on Matching Workspace"
                                            desc: "Switch to workspace N before launching an unopened app from slot N"
                                            prefKey: "dockLaunchOnWorkspace"
                                            checked: Prefs.dockLaunchOnWorkspace
                                            onToggled: Prefs.set("dockLaunchOnWorkspace", !Prefs.dockLaunchOnWorkspace)
                                        }

                                        Item {
                                            width: parent.width
                                            height: 26

                                            Text {
                                                anchors.left: parent.left
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "Workspace & Dock App Slots (1–9)"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: Theme.fs(12)
                                                font.weight: Font.Bold
                                                color: Theme.text
                                            }

                                            Chip {
                                                anchors.right: parent.right
                                                anchors.verticalCenter: parent.verticalCenter
                                                icon: "󰑐"
                                                label: "Reset Default Slots"
                                                fontSize: 10
                                                iconSize: 11
                                                chipHeight: 24
                                                padX: 8
                                                onClicked: {
                                                    Prefs.resetDockSlots();
                                                    win.editingDockSlot = -1;
                                                }
                                            }
                                        }

                                        Column {
                                            width: parent.width
                                            spacing: 5

                                            Repeater {
                                                model: 9

                                                Rectangle {
                                                    id: slotBox
                                                    required property int index
                                                    readonly property string slotVal: (Prefs.dockPinnedIds && Prefs.dockPinnedIds.length > index)
                                                        ? String(Prefs.dockPinnedIds[index] || "") : ""
                                                    readonly property var meta: win.dockSlotMeta(slotBox.slotVal)
                                                    readonly property bool expanded: win.editingDockSlot === index

                                                    width: parent.width
                                                    height: slotCol.implicitHeight + 10
                                                    radius: Theme.radiusSm
                                                    color: slotBox.expanded
                                                        ? Theme.alpha(Theme.surfaceContainer, 0.92)
                                                        : Theme.alpha(Theme.surfaceLow, 0.72)
                                                    border.width: 1
                                                    border.color: slotBox.expanded ? Theme.accentBorder : Theme.borderSoft

                                                    Column {
                                                        id: slotCol
                                                        anchors.left: parent.left
                                                        anchors.right: parent.right
                                                        anchors.top: parent.top
                                                        anchors.margins: 5
                                                        spacing: 8

                                                        Item {
                                                            width: parent.width
                                                            height: 28

                                                            // Keybind badge: Super + Alt + N
                                                            Rectangle {
                                                                id: keyBadge
                                                                anchors.left: parent.left
                                                                anchors.verticalCenter: parent.verticalCenter
                                                                width: 104
                                                                height: 24
                                                                radius: Theme.radiusSm
                                                                color: slotBox.meta.isEmpty ? Theme.alpha(Theme.surfaceHighest, 0.45) : Theme.accentTint
                                                                border.width: 1
                                                                border.color: slotBox.meta.isEmpty ? Theme.borderSoft : Theme.accentBorder

                                                                Text {
                                                                    anchors.centerIn: parent
                                                                    text: "Super + Alt + " + (slotBox.index + 1)
                                                                    font.family: Theme.fontMono
                                                                    font.pixelSize: 10
                                                                    font.weight: Font.Bold
                                                                    color: slotBox.meta.isEmpty ? Theme.subtext : Theme.accent
                                                                }
                                                            }

                                                            // App selector trigger
                                                            Rectangle {
                                                                anchors.left: keyBadge.right
                                                                anchors.leftMargin: 8
                                                                anchors.right: slotActions.left
                                                                anchors.rightMargin: 8
                                                                anchors.verticalCenter: parent.verticalCenter
                                                                height: 26
                                                                radius: Theme.radiusSm
                                                                color: slotSelMa.containsMouse ? Theme.bgHover : Theme.alpha(Theme.surfaceHigh, 0.55)
                                                                border.width: 1
                                                                border.color: slotBox.expanded ? Theme.accent : Theme.borderSoft

                                                                Row {
                                                                    anchors.fill: parent
                                                                    anchors.leftMargin: 8
                                                                    anchors.rightMargin: 8
                                                                    spacing: 7

                                                                    Icon {
                                                                        anchors.verticalCenter: parent.verticalCenter
                                                                        text: slotBox.meta.icon
                                                                        size: 13
                                                                        color: slotBox.meta.isEmpty ? Theme.subtext : Theme.accent
                                                                    }

                                                                    Text {
                                                                        anchors.verticalCenter: parent.verticalCenter
                                                                        width: parent.width - 36
                                                                        text: slotBox.meta.label
                                                                        font.family: Theme.fontFamily
                                                                        font.pixelSize: Theme.fs(11)
                                                                        font.weight: slotBox.meta.isEmpty ? Font.Normal : Font.DemiBold
                                                                        color: slotBox.meta.isEmpty ? Theme.subtext : Theme.text
                                                                        elide: Text.ElideRight
                                                                    }

                                                                    Icon {
                                                                        anchors.verticalCenter: parent.verticalCenter
                                                                        text: slotBox.expanded ? "󰅃" : "󰅀"
                                                                        size: 12
                                                                        color: Theme.subtext
                                                                    }
                                                                }

                                                                MouseArea {
                                                                    id: slotSelMa
                                                                    anchors.fill: parent
                                                                    hoverEnabled: true
                                                                    cursorShape: Qt.PointingHandCursor
                                                                    onClicked: win.editingDockSlot = slotBox.expanded ? -1 : slotBox.index
                                                                }
                                                            }

                                                            // Move Up / Move Down / Clear buttons
                                                            Row {
                                                                id: slotActions
                                                                anchors.right: parent.right
                                                                anchors.verticalCenter: parent.verticalCenter
                                                                spacing: 4

                                                                Chip {
                                                                    icon: "󰅃"
                                                                    iconSize: 11
                                                                    chipHeight: 24
                                                                    padX: 6
                                                                    opacity: slotBox.index > 0 ? 1.0 : 0.35
                                                                    onClicked: {
                                                                        if (slotBox.index > 0) {
                                                                            Prefs.swapDockSlots(slotBox.index, slotBox.index - 1);
                                                                            if (win.editingDockSlot === slotBox.index)
                                                                                win.editingDockSlot = slotBox.index - 1;
                                                                        }
                                                                    }
                                                                }

                                                                Chip {
                                                                    icon: "󰅀"
                                                                    iconSize: 11
                                                                    chipHeight: 24
                                                                    padX: 6
                                                                    opacity: slotBox.index < 8 ? 1.0 : 0.35
                                                                    onClicked: {
                                                                        if (slotBox.index < 8) {
                                                                            Prefs.swapDockSlots(slotBox.index, slotBox.index + 1);
                                                                            if (win.editingDockSlot === slotBox.index)
                                                                                win.editingDockSlot = slotBox.index + 1;
                                                                        }
                                                                    }
                                                                }

                                                                Chip {
                                                                    icon: "󰅖"
                                                                    iconSize: 11
                                                                    chipHeight: 24
                                                                    padX: 6
                                                                    danger: !slotBox.meta.isEmpty
                                                                    opacity: slotBox.meta.isEmpty ? 0.35 : 1.0
                                                                    onClicked: {
                                                                        if (!slotBox.meta.isEmpty)
                                                                            Prefs.clearDockSlot(slotBox.index);
                                                                    }
                                                                }
                                                            }
                                                        }

                                                        // Expandable inline selector: Known apps + Custom (class | command)
                                                        Column {
                                                            visible: slotBox.expanded
                                                            width: parent.width
                                                            spacing: 7
                                                            leftPadding: 4
                                                            rightPadding: 4
                                                            bottomPadding: 2

                                                            Flow {
                                                                width: parent.width - 8
                                                                spacing: 6

                                                                Repeater {
                                                                    model: win.dockSlotAppOptions

                                                                    Chip {
                                                                        required property var modelData
                                                                        icon: modelData.icon
                                                                        label: modelData.label
                                                                        active: slotBox.slotVal === modelData.id
                                                                        fontSize: 10
                                                                        iconSize: 11
                                                                        chipHeight: 24
                                                                        padX: 8
                                                                        onClicked: {
                                                                            Prefs.setDockSlot(slotBox.index, modelData.id);
                                                                            win.editingDockSlot = -1;
                                                                        }
                                                                    }
                                                                }
                                                            }

                                                            Row {
                                                                width: parent.width - 8
                                                                spacing: 6

                                                                Rectangle {
                                                                    width: parent.width - 74
                                                                    height: 28
                                                                    radius: Theme.radiusSm
                                                                    color: Theme.surfaceLow
                                                                    border.width: 1
                                                                    border.color: customSlotInput.activeFocus ? Theme.accent : Theme.borderSoft

                                                                    TextInput {
                                                                        id: customSlotInput
                                                                        anchors.fill: parent
                                                                        anchors.leftMargin: 8
                                                                        anchors.rightMargin: 8
                                                                        verticalAlignment: Text.AlignVCenter
                                                                        font.family: Theme.fontMono
                                                                        font.pixelSize: 11
                                                                        color: Theme.text
                                                                        clip: true
                                                                        text: slotBox.meta.isCustom ? slotBox.meta.customText : ""

                                                                        Text {
                                                                            visible: customSlotInput.text === ""
                                                                            anchors.verticalCenter: parent.verticalCenter
                                                                            text: "Custom: class | command (e.g. krita | krita)"
                                                                            font.family: Theme.fontMono
                                                                            font.pixelSize: 10
                                                                            color: Theme.subtext
                                                                            elide: Text.ElideRight
                                                                            width: parent.width
                                                                        }
                                                                    }
                                                                }

                                                                Chip {
                                                                    width: 68
                                                                    icon: "󰄬"
                                                                    label: "Set"
                                                                    active: customSlotInput.text.trim() !== ""
                                                                    fontSize: 10
                                                                    iconSize: 11
                                                                    chipHeight: 28
                                                                    padX: 8
                                                                    onClicked: {
                                                                        const raw = customSlotInput.text.trim();
                                                                        if (!raw)
                                                                            return;
                                                                        const val = raw.indexOf("custom:") === 0 ? raw : ("custom:" + raw);
                                                                        Prefs.setDockSlot(slotBox.index, val);
                                                                        win.editingDockSlot = -1;
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    Row {
                                        spacing: 8

                                        Chip {
                                            icon: "󰕰"
                                            label: "Workspace Overview"
                                            onClicked: {
                                                win.open = false;
                                                win.openOverview();
                                            }
                                        }
                                    }
                                }
                            }

                            // Card 3: Lock Screen
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 12

                                    SectionTitle { icon: "󰌾"; title: "LOCK SCREEN" }

                                    SliderRow {
                                        title: "Lock Screen Blur & Dim Intensity"
                                        desc: "Adjusts background wallpaper blur and scrim opacity while locked"
                                        prefKey: "lockBlur"
                                        from: 0
                                        to: 100
                                        stepSize: 2
                                        value: Prefs.lockBlur
                                        valueText: Prefs.lockBlur + "%"
                                        onMoved: (v) => Prefs.set("lockBlur", Math.round(v))
                                    }

                                    ToggleRow {
                                        title: "Show Media Pill on Lock Screen"
                                        desc: "Displays active Now Playing controls below the password card"
                                        prefKey: "lockShowMedia"
                                        checked: Prefs.lockShowMedia
                                        onToggled: Prefs.set("lockShowMedia", !Prefs.lockShowMedia)
                                    }

                                    Row {
                                        spacing: 8

                                        Chip {
                                            icon: "󰌾"
                                            label: "Test Lock Screen"
                                            active: true
                                            onClicked: {
                                                win.open = false;
                                                win.testLockScreen();
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // ==============================================================
                        // TAB 2: TOP BAR (LOOK & FEEL)
                        // ==============================================================
                        Column {
                            visible: win.page === "bar"
                            width: parent.width
                            spacing: 12

                            PageHeader {
                                icon: "󰕮"
                                title: "Top Bar"
                                subtitle: "Layout geometry, bar modules, fixed workspaces and launcher logo"
                            }

                            // Live Visual Bar Preview Card
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 10

                                    SectionTitle {
                                        icon: "󰍹"
                                        title: "LIVE PREVIEW (" + Prefs.barStyle.toUpperCase() + " · " + Prefs.barPosition.toUpperCase() + ")"
                                    }

                                    Rectangle {
                                        width: parent.width
                                        height: 88
                                        radius: Theme.radiusSm
                                        color: Theme.surfaceLow
                                        border.width: 1
                                        border.color: Theme.borderSoft
                                        clip: true

                                        Rectangle {
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.top: Prefs.barBottom ? undefined : parent.top
                                            anchors.bottom: Prefs.barBottom ? parent.bottom : undefined
                                            anchors.margins: Prefs.barFull ? 0 : (Prefs.barCapsule ? 0 : 8)
                                            anchors.leftMargin: Prefs.barFull ? 0 : 12
                                            anchors.rightMargin: Prefs.barFull ? 0 : 12
                                            height: 28
                                            color: Prefs.barFull ? Theme.pillBg : "transparent"

                                            // Left island
                                            Rectangle {
                                                anchors.left: parent.left
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: Prefs.showBarActiveWindow ? 124 : 84
                                                height: 22
                                                radius: Prefs.barFull ? 0 : (Prefs.barCapsule ? 8 : 11)
                                                color: Prefs.barFull ? "transparent" : Theme.pillBg
                                                border.width: Prefs.barFull ? 0 : 1
                                                border.color: Theme.pillBorder

                                                Row {
                                                    anchors.centerIn: parent
                                                    spacing: 6
                                                    Rectangle { width: 10; height: 10; radius: 5; color: Theme.accent }
                                                    Rectangle { width: 22; height: 10; radius: 5; color: Theme.accent }
                                                    Rectangle { width: 10; height: 10; radius: 5; color: Theme.secondary }
                                                    Rectangle { visible: Prefs.showBarActiveWindow; width: 34; height: 8; radius: 4; color: Theme.alpha(Theme.text, 0.45) }
                                                }
                                            }

                                            // Center clock island
                                            Rectangle {
                                                anchors.centerIn: parent
                                                width: Prefs.clockSeconds ? 104 : 88
                                                height: 22
                                                radius: Prefs.barFull ? 0 : (Prefs.barCapsule ? 8 : 11)
                                                color: Prefs.barFull ? "transparent" : Theme.pillBg
                                                border.width: Prefs.barFull ? 0 : 1
                                                border.color: Theme.pillBorder

                                                Row {
                                                    anchors.centerIn: parent
                                                    spacing: 5
                                                    Rectangle { width: 8; height: 8; radius: 4; color: Theme.accent }
                                                    Rectangle { width: Prefs.clockSeconds ? 48 : 34; height: 8; radius: 4; color: Theme.text }
                                                    Rectangle { width: 18; height: 8; radius: 4; color: Theme.secondary }
                                                }
                                            }

                                            // Right status island
                                            Rectangle {
                                                anchors.right: parent.right
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: 66 + (Prefs.showBarMedia ? 24 : 0) + (Prefs.showPrivacy ? 14 : 0) + (Prefs.showTray ? 18 : 0) + (Prefs.showBarNotif ? 18 : 0)
                                                height: 22
                                                radius: Prefs.barFull ? 0 : (Prefs.barCapsule ? 8 : 11)
                                                color: Prefs.barFull ? "transparent" : Theme.pillBg
                                                border.width: Prefs.barFull ? 0 : 1
                                                border.color: Theme.pillBorder

                                                Row {
                                                    anchors.centerIn: parent
                                                    spacing: 6
                                                    Rectangle { visible: Prefs.showBarMedia; width: 14; height: 10; radius: 5; color: Theme.tertiary }
                                                    Rectangle { visible: Prefs.showPrivacy; width: 8; height: 8; radius: 4; color: Theme.warning; anchors.verticalCenter: parent.verticalCenter }
                                                    Rectangle { visible: Prefs.showTray; width: 12; height: 10; radius: 5; color: Theme.alpha(Theme.text, 0.55) }
                                                    Rectangle { visible: Prefs.showBarNotif; width: 10; height: 10; radius: 5; color: Theme.secondary }
                                                    Rectangle { width: 10; height: 10; radius: 5; color: Theme.accent }
                                                    Rectangle { width: 10; height: 10; radius: 5; color: Theme.error }
                                                }
                                            }
                                        }
                                    }

                                    Row {
                                        width: parent.width
                                        spacing: 10

                                        Tabs {
                                            width: parent.width - 210
                                            currentId: Prefs.barStyle
                                            tabs: [
                                                { id: "islands", label: "Islands",  icon: "󰖯" },
                                                { id: "capsule", label: "Capsule",  icon: "󰘔" },
                                                { id: "full",    label: "Full Bar", icon: "󰕮" }
                                            ]
                                            onSelected: (st) => Prefs.set("barStyle", st)
                                        }

                                        Tabs {
                                            width: 200
                                            currentId: Prefs.barPosition
                                            tabs: [
                                                { id: "top",    label: "Top",    icon: "󰁝" },
                                                { id: "bottom", label: "Bottom", icon: "󰁅" }
                                            ]
                                            onSelected: (pos) => Prefs.set("barPosition", pos)
                                        }
                                    }

                                    // Bar Visibility / Auto-hide selector ("off" default keeps classic always-visible bar)
                                    Column {
                                        width: parent.width
                                        spacing: 6

                                        Text {
                                            text: "Bar Visibility"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 12
                                            font.weight: Font.DemiBold
                                            color: Theme.text
                                        }

                                        Tabs {
                                            width: parent.width
                                            height: 30
                                            currentId: Prefs.barAutoHideMode
                                            tabs: [
                                                { id: "off",    label: "Always Visible",  icon: "󰈈" },
                                                { id: "smart",  label: "Smart Auto-hide", icon: "󰘔" },
                                                { id: "always", label: "Auto-hide",       icon: "󰈉" }
                                            ]
                                            onSelected: (m) => Prefs.set("barAutoHideMode", m)
                                        }
                                    }

                                    ToggleRow {
                                        title: "Popup Concave Join"
                                        desc: "Join popups seamlessly with curved BarFlare wings in Full bar style"
                                        prefKey: "barPopupJoin"
                                        checked: Prefs.barPopupJoin
                                        onToggled: Prefs.set("barPopupJoin", !Prefs.barPopupJoin)
                                    }
                                }
                            }

                            // Bar Geometry Sliders
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 12

                                    SectionTitle { icon: "󰩭"; title: "BAR GEOMETRY" }

                                    SliderRow {
                                        title: "Bar Height"
                                        prefKey: "barHeight"
                                        from: 28
                                        to: 48
                                        stepSize: 1
                                        value: Prefs.barHeight
                                        valueText: Prefs.barHeight + "px"
                                        onMoved: (v) => Prefs.set("barHeight", Math.round(v))
                                    }

                                    SliderRow {
                                        title: "Edge Margin (Islands)"
                                        prefKey: "barTopMargin"
                                        from: 0
                                        to: 20
                                        stepSize: 1
                                        value: Prefs.barTopMargin
                                        valueText: Prefs.barTopMargin + "px"
                                        onMoved: (v) => Prefs.set("barTopMargin", Math.round(v))
                                    }

                                    SliderRow {
                                        title: "Side Margin"
                                        prefKey: "barSideMargin"
                                        from: 0
                                        to: 32
                                        stepSize: 1
                                        value: Prefs.barSideMargin
                                        valueText: Prefs.barSideMargin + "px"
                                        onMoved: (v) => Prefs.set("barSideMargin", Math.round(v))
                                    }
                                }
                            }

                            // Compact Bar Modules Card
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 11

                                    SectionTitle { icon: "󰜬"; title: "BAR MODULES" }

                                    ToggleRow {
                                        title: "Active Window"
                                        desc: "Show focused application title pill in the left zone"
                                        prefKey: "showBarActiveWindow"
                                        checked: Prefs.showBarActiveWindow
                                        onToggled: Prefs.set("showBarActiveWindow", !Prefs.showBarActiveWindow)
                                    }

                                    ToggleRow {
                                        title: "Media Pill"
                                        desc: "Show Now Playing pill and wheel track controls in the right zone"
                                        prefKey: "showBarMedia"
                                        checked: Prefs.showBarMedia
                                        onToggled: Prefs.set("showBarMedia", !Prefs.showBarMedia)
                                    }

                                    ToggleRow {
                                        title: "Notif Pill"
                                        desc: "Show notification bell, unread counter and DND indicator"
                                        prefKey: "showBarNotif"
                                        checked: Prefs.showBarNotif
                                        onToggled: Prefs.set("showBarNotif", !Prefs.showBarNotif)
                                    }

                                    ToggleRow {
                                        title: "System Tray"
                                        desc: "Show running background app icons with inline Material 3 right-click menus"
                                        prefKey: "showTray"
                                        checked: Prefs.showTray
                                        onToggled: Prefs.set("showTray", !Prefs.showTray)
                                    }

                                    ToggleRow {
                                        visible: Prefs.showTray
                                        title: "Compact Tray Pile"
                                        desc: "Stack 3+ tray icons into an expandable overlapped pile to keep the bar clean"
                                        prefKey: "trayCompactPile"
                                        checked: Prefs.trayCompactPile
                                        onToggled: Prefs.set("trayCompactPile", !Prefs.trayCompactPile)
                                    }

                                    ToggleRow {
                                        title: "Privacy Indicator"
                                        desc: "Show a live pill whenever an app accesses your microphone, camera or screen"
                                        prefKey: "showPrivacy"
                                        checked: Prefs.showPrivacy
                                        onToggled: Prefs.set("showPrivacy", !Prefs.showPrivacy)
                                    }

                                    ToggleRow {
                                        title: "Clock Seconds"
                                        desc: "Display live seconds inside the center clock pill"
                                        prefKey: "clockSeconds"
                                        checked: Prefs.clockSeconds
                                        onToggled: Prefs.set("clockSeconds", !Prefs.clockSeconds)
                                    }
                                }
                            }

                            // Customizable Control Center Quick Tiles Card
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 10

                                    Item {
                                        width: parent.width
                                        height: 24

                                        SectionTitle {
                                            anchors.left: parent.left
                                            anchors.verticalCenter: parent.verticalCenter
                                            icon: "󰕮"
                                            title: "CONTROL CENTER TILES"
                                        }

                                        Chip {
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            icon: "󰑐"
                                            label: "Reset Default"
                                            fontSize: 10
                                            chipHeight: 24
                                            padX: 8
                                            onClicked: Prefs.resetCcTiles()
                                        }
                                    }

                                    Text {
                                        width: parent.width
                                        text: "Show, hide, or reorder quick toggle tiles inside the Control Center grid."
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        color: Theme.subtext
                                        wrapMode: Text.WordWrap
                                    }

                                    Column {
                                        width: parent.width
                                        spacing: 6

                                        Repeater {
                                            model: Prefs.ccTiles

                                            Rectangle {
                                                required property var modelData
                                                required property int index
                                                readonly property var meta: win.ccTileMeta(modelData.id)

                                                width: parent.width
                                                height: 44
                                                radius: Theme.radiusSm
                                                color: Theme.alpha(Theme.surfaceLow, modelData.enabled ? 0.80 : 0.42)
                                                border.width: 1
                                                border.color: modelData.enabled ? Theme.borderSoft : "transparent"

                                                Item {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 10
                                                    anchors.rightMargin: 10

                                                    Row {
                                                        anchors.left: parent.left
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        spacing: 9
                                                        width: parent.width - 134

                                                        Icon {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            text: meta.icon
                                                            size: 14
                                                            color: modelData.enabled ? Theme.accent : Theme.inkFaint
                                                        }

                                                        Column {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            width: parent.width - 26
                                                            spacing: 1

                                                            Text {
                                                                width: parent.width
                                                                text: meta.label
                                                                font.family: Theme.fontFamily
                                                                font.pixelSize: 12
                                                                font.weight: Font.DemiBold
                                                                color: modelData.enabled ? Theme.text : Theme.subtext
                                                                elide: Text.ElideRight
                                                            }

                                                            Text {
                                                                width: parent.width
                                                                text: meta.desc
                                                                font.family: Theme.fontFamily
                                                                font.pixelSize: 10
                                                                color: Theme.subtext
                                                                elide: Text.ElideRight
                                                            }
                                                        }
                                                    }

                                                    Row {
                                                        anchors.right: parent.right
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        spacing: 5

                                                        Chip {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            icon: "󰁝"
                                                            iconSize: 11
                                                            chipHeight: 24
                                                            padX: 6
                                                            opacity: index > 0 ? 1.0 : 0.35
                                                            onClicked: {
                                                                if (index > 0)
                                                                    Prefs.moveCcTile(modelData.id, -1);
                                                            }
                                                        }

                                                        Chip {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            icon: "󰁅"
                                                            iconSize: 11
                                                            chipHeight: 24
                                                            padX: 6
                                                            opacity: index < Prefs.ccTiles.length - 1 ? 1.0 : 0.35
                                                            onClicked: {
                                                                if (index < Prefs.ccTiles.length - 1)
                                                                    Prefs.moveCcTile(modelData.id, 1);
                                                            }
                                                        }

                                                        Switch {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            checked: !!modelData.enabled
                                                            onToggled: Prefs.toggleCcTile(modelData.id)
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Fixed Workspaces Card (1..10)
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 10

                                    Item {
                                        width: parent.width
                                        height: 24

                                        SectionTitle {
                                            anchors.left: parent.left
                                            anchors.verticalCenter: parent.verticalCenter
                                            icon: "󰕰"
                                            title: "FIXED WORKSPACES SHOWN (1.." + Prefs.workspaceCount + ")"
                                        }

                                        Chip {
                                            visible: !Prefs.isDefault("workspaceCount")
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            icon: "󰑐"
                                            chipHeight: 24
                                            padX: 7
                                            onClicked: Prefs.resetKey("workspaceCount")
                                        }
                                    }

                                    Text {
                                        width: parent.width
                                        text: "Workspaces above this limit still appear automatically whenever active or occupied."
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        color: Theme.subtext
                                        wrapMode: Text.WordWrap
                                    }

                                    Row {
                                        width: parent.width
                                        spacing: 6

                                        Repeater {
                                            model: 10

                                            Chip {
                                                required property int index
                                                readonly property int num: index + 1
                                                width: Math.floor((parent.width - 54) / 10)
                                                label: String(num)
                                                active: Prefs.workspaceCount === num
                                                chipHeight: 28
                                                padX: 4
                                                fontSize: 12
                                                onClicked: Prefs.set("workspaceCount", num)
                                            }
                                        }
                                    }
                                }
                            }

                            // Bar Launcher Logo Card
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 11

                                    Item {
                                        width: parent.width
                                        height: 26

                                        SectionTitle {
                                            anchors.left: parent.left
                                            anchors.verticalCenter: parent.verticalCenter
                                            icon: ""
                                            title: "BAR LAUNCHER LOGO"
                                        }

                                        Chip {
                                            visible: !Prefs.isDefault("barLogoMode") || !Prefs.isDefault("barLogoIcon") || !Prefs.isDefault("barLogoImagePath")
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            icon: "󰑐"
                                            label: "Reset"
                                            fontSize: 11
                                            chipHeight: 24
                                            padX: 8
                                            onClicked: {
                                                Prefs.resetKey("barLogoMode");
                                                Prefs.resetKey("barLogoIcon");
                                                Prefs.resetKey("barLogoImagePath");
                                            }
                                        }
                                    }

                                    Tabs {
                                        width: 280
                                        height: 30
                                        currentId: Prefs.barLogoMode
                                        tabs: [
                                            { id: "icon",  label: "Icon / Glyph",  icon: "" },
                                            { id: "image", label: "Custom Image",  icon: "󰋩" }
                                        ]
                                        onSelected: (m) => Prefs.set("barLogoMode", m)
                                    }

                                    Column {
                                        visible: Prefs.barLogoMode === "icon"
                                        width: parent.width
                                        spacing: 10

                                        Grid {
                                            width: parent.width
                                            columns: 5
                                            columnSpacing: 6
                                            rowSpacing: 6

                                            readonly property int cellW: Math.floor((width - 24) / 5)

                                            Repeater {
                                                model: win.barLogoPresets

                                                Chip {
                                                    required property var modelData
                                                    width: parent.cellW
                                                    icon: modelData.glyph
                                                    label: modelData.label
                                                    active: Prefs.barLogoIcon === modelData.glyph
                                                    chipHeight: 30
                                                    padX: 6
                                                    fontSize: 11
                                                    onClicked: Prefs.set("barLogoIcon", modelData.glyph)
                                                }
                                            }
                                        }

                                        Row {
                                            width: parent.width
                                            spacing: 8

                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "Custom glyph:"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 11
                                                color: Theme.subtext
                                            }

                                            Rectangle {
                                                width: 140
                                                height: 30
                                                radius: Theme.radiusSm
                                                color: Theme.surfaceLow
                                                border.width: 1
                                                border.color: glyphInput.activeFocus ? Theme.accent : Theme.borderSoft

                                                TextInput {
                                                    id: glyphInput
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 10
                                                    anchors.rightMargin: 10
                                                    verticalAlignment: Text.AlignVCenter
                                                    font.family: Theme.iconFont
                                                    font.pixelSize: 14
                                                    color: Theme.text
                                                    text: Prefs.barLogoIcon
                                                    onAccepted: {
                                                        if (text.trim() !== "")
                                                            Prefs.set("barLogoIcon", text.trim());
                                                    }
                                                }
                                            }

                                            Chip {
                                                anchors.verticalCenter: parent.verticalCenter
                                                icon: "󰄬"
                                                label: "Apply"
                                                active: true
                                                chipHeight: 28
                                                padX: 10
                                                fontSize: 11
                                                onClicked: {
                                                    if (glyphInput.text.trim() !== "")
                                                        Prefs.set("barLogoIcon", glyphInput.text.trim());
                                                }
                                            }
                                        }
                                    }

                                    Row {
                                        visible: Prefs.barLogoMode === "image"
                                        width: parent.width
                                        spacing: 10

                                        Rectangle {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: 34
                                            height: 34
                                            radius: 8
                                            color: Theme.surfaceLow
                                            border.width: 1
                                            border.color: Theme.accentBorder
                                            clip: true

                                            Image {
                                                id: hubLogoPreview
                                                anchors.fill: parent
                                                anchors.margins: 4
                                                source: (win.open && Prefs.barLogoImagePath !== "") ? ("file://" + Prefs.barLogoImagePath) : ""
                                                sourceSize.width: 64
                                                sourceSize.height: 64
                                                fillMode: Image.PreserveAspectCrop
                                                asynchronous: true
                                            }

                                            Icon {
                                                visible: hubLogoPreview.status !== Image.Ready
                                                anchors.centerIn: parent
                                                text: "󰋩"
                                                size: 16
                                                color: Theme.subtext
                                            }
                                        }

                                        Rectangle {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: parent.width - 156
                                            height: 32
                                            radius: Theme.radiusSm
                                            color: Theme.surfaceLow
                                            border.width: 1
                                            border.color: logoPathInput.activeFocus ? Theme.accent : Theme.borderSoft

                                            TextInput {
                                                id: logoPathInput
                                                anchors.fill: parent
                                                anchors.leftMargin: 10
                                                anchors.rightMargin: 10
                                                verticalAlignment: Text.AlignVCenter
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 11
                                                color: Theme.text
                                                clip: true
                                                text: Prefs.barLogoImagePath
                                                onAccepted: Prefs.set("barLogoImagePath", text.trim())

                                                Text {
                                                    visible: logoPathInput.text === ""
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: "/path/to/logo.png or .svg"
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 11
                                                    color: Theme.subtext
                                                }
                                            }
                                        }

                                        Chip {
                                            anchors.verticalCenter: parent.verticalCenter
                                            icon: "󰉋"
                                            label: "Browse"
                                            active: true
                                            chipHeight: 30
                                            padX: 10
                                            fontSize: 11
                                            onClicked: win.pickBarLogoImage()
                                        }
                                    }
                                }
                            }
                        }

                        // ==============================================================
                        // TAB 3: WIDGETS & CLOCK (WORKFLOW)
                        // ==============================================================
                        Column {
                            visible: win.page === "widgets"
                            width: parent.width
                            spacing: 12

                            PageHeader {
                                icon: "󰐰"
                                title: "Widgets & Clock"
                                subtitle: "Live Cava visualizer, Open-Meteo weather, clock formatting and desktop widgets"
                            }

                            // Top 2-column side-by-side live previews: Cava Spectrum + Weather Preview
                            Row {
                                width: parent.width
                                spacing: 10

                                readonly property int colW: Math.floor((width - 10) / 2)

                                // Left: Live Cava Spectrum
                                Card {
                                    width: parent.colW
                                    height: 128
                                    padX: 13
                                    padY: 12

                                    Column {
                                        width: parent.width
                                        spacing: 8

                                        Item {
                                            width: parent.width
                                            height: 22

                                            SectionTitle {
                                                anchors.left: parent.left
                                                anchors.verticalCenter: parent.verticalCenter
                                                icon: "󰎈"
                                                title: "LIVE CAVA SPECTRUM"
                                            }

                                            Text {
                                                anchors.right: parent.right
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: Prefs.cavaEnabled ? (Prefs.cavaBars + " bars") : "Off"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 10
                                                font.weight: Font.Bold
                                                color: Prefs.cavaEnabled ? Theme.tertiary : Theme.subtext
                                            }
                                        }

                                        CavaBars {
                                            width: parent.width
                                            height: 70
                                            demandId: "hub-cava-preview"
                                            barCount: Prefs.cavaBars
                                            activeDemand: win.open && win.page === "widgets" && Prefs.cavaEnabled
                                        }
                                    }
                                }

                                // Right: Live Weather Preview
                                Card {
                                    width: parent.colW
                                    height: 128
                                    padX: 13
                                    padY: 12

                                    Column {
                                        width: parent.width
                                        spacing: 7

                                        Item {
                                            width: parent.width
                                            height: 22

                                            SectionTitle {
                                                anchors.left: parent.left
                                                anchors.verticalCenter: parent.verticalCenter
                                                icon: "󰖕"
                                                title: "LIVE WEATHER PREVIEW"
                                            }

                                            Chip {
                                                anchors.right: parent.right
                                                anchors.verticalCenter: parent.verticalCenter
                                                icon: "󰑐"
                                                chipHeight: 22
                                                padX: 6
                                                onClicked: WeatherService.refreshWeather()
                                            }
                                        }

                                        Row {
                                            width: parent.width
                                            spacing: 10

                                            Icon {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: WeatherService.icon
                                                size: 30
                                                color: Theme.accent
                                            }

                                            Column {
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: parent.width - 118
                                                spacing: 1

                                                Text {
                                                    text: WeatherService.loaded ? WeatherService.formatTemp(WeatherService.tempC) : (Prefs.weatherUnit === "f" ? "--°F" : "--°C")
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 20
                                                    font.weight: Font.Bold
                                                    color: Theme.text
                                                }

                                                Text {
                                                    width: parent.width
                                                    text: WeatherService.conditionSubtitle
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 10
                                                    color: Theme.subtext
                                                    elide: Text.ElideRight
                                                }
                                            }

                                            Column {
                                                anchors.verticalCenter: parent.verticalCenter
                                                spacing: 2

                                                Text {
                                                    horizontalAlignment: Text.AlignRight
                                                    text: WeatherService.loaded ? ("↑" + WeatherService.tempNum(WeatherService.todayHigh) + "° ↓" + WeatherService.tempNum(WeatherService.todayLow) + "°") : ""
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 10
                                                    font.weight: Font.Bold
                                                    color: Theme.text
                                                }

                                                Text {
                                                    horizontalAlignment: Text.AlignRight
                                                    text: WeatherService.loaded ? ("󰖎 " + WeatherService.humidity + "%") : ""
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 10
                                                    color: Theme.subtext
                                                }
                                            }
                                        }

                                        // Short 3-day forecast strip
                                        Row {
                                            visible: WeatherService.forecast.length > 0
                                            width: parent.width
                                            spacing: 6

                                            Repeater {
                                                model: WeatherService.forecast

                                                Rectangle {
                                                    required property var modelData
                                                    width: Math.floor((parent.width - 12) / 3)
                                                    height: 24
                                                    radius: 6
                                                    color: Theme.alpha(Theme.surfaceLow, 0.85)
                                                    border.width: 1
                                                    border.color: Theme.borderSoft

                                                    Row {
                                                        anchors.centerIn: parent
                                                        spacing: 4

                                                        Text {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            text: modelData.day
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 9
                                                            font.weight: Font.Bold
                                                            color: Theme.subtext
                                                        }

                                                        Icon {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            text: modelData.icon
                                                            size: 11
                                                            color: Theme.accent
                                                        }

                                                        Text {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            text: WeatherService.tempNum(modelData.high) + "°/" + WeatherService.tempNum(modelData.low) + "°"
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 9
                                                            color: Theme.text
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Card: Clock & Weather Settings
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 12

                                    SectionTitle { icon: "󰥔"; title: "CLOCK & WEATHER" }

                                    ToggleRow {
                                        title: "24-Hour Clock Format"
                                        desc: "Disabling switches bar, lock screen and widgets to 12-hour AM / PM"
                                        prefKey: "clock24h"
                                        checked: Prefs.clock24h
                                        onToggled: Prefs.set("clock24h", !Prefs.clock24h)
                                    }

                                    // Temperature Unit + Bar Date Format side by side
                                    Row {
                                        width: parent.width
                                        spacing: 12

                                        Column {
                                            width: 170
                                            spacing: 6

                                            Text {
                                                text: "Temperature Unit"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                font.weight: Font.DemiBold
                                                color: Theme.text
                                            }

                                            Tabs {
                                                width: parent.width
                                                height: 30
                                                currentId: Prefs.weatherUnit
                                                tabs: [
                                                    { id: "c", label: "°C" },
                                                    { id: "f", label: "°F" }
                                                ]
                                                onSelected: (u) => Prefs.set("weatherUnit", u)
                                            }
                                        }

                                        Column {
                                            width: parent.width - 182
                                            spacing: 6

                                            Text {
                                                text: "Bar Date Format"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                font.weight: Font.DemiBold
                                                color: Theme.text
                                            }

                                            Tabs {
                                                width: parent.width
                                                height: 30
                                                currentId: Prefs.clockDateFormat
                                                tabs: [
                                                    { id: "ddd_dm", label: "Wed 23/12" },
                                                    { id: "d_mmm",  label: "23 Dec" },
                                                    { id: "dmy",    label: "23/12/2026" }
                                                ]
                                                onSelected: (f) => Prefs.set("clockDateFormat", f)
                                            }
                                        }
                                    }

                                    ToggleRow {
                                        title: "Hide Weather Location"
                                        desc: "Masks city and region names across Clock, desktop widgets, and dashboard"
                                        prefKey: "weatherHideLocation"
                                        checked: Prefs.weatherHideLocation
                                        onToggled: Prefs.set("weatherHideLocation", !Prefs.weatherHideLocation)
                                    }

                                    ToggleRow {
                                        title: "Auto-Hide Location While Recording"
                                        desc: "Automatically hides weather location whenever screen recording is active"
                                        prefKey: "weatherAutoHideOnRec"
                                        checked: Prefs.weatherAutoHideOnRec
                                        onToggled: Prefs.set("weatherAutoHideOnRec", !Prefs.weatherAutoHideOnRec)
                                    }

                                    Text {
                                        text: "Weather Location (saved locally only · city name or lat, lon)"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fs(12)
                                        font.weight: Font.DemiBold
                                        color: Theme.text
                                    }

                                    Rectangle {
                                        width: parent.width
                                        height: 32
                                        radius: Theme.radiusSm
                                        color: Theme.surfaceLow
                                        border.width: 1
                                        border.color: locationInput.activeFocus ? Theme.accent : Theme.borderSoft

                                        TextInput {
                                            id: locationInput
                                            anchors.fill: parent
                                            anchors.leftMargin: 10
                                            anchors.rightMargin: 10
                                            verticalAlignment: Text.AlignVCenter
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fs(12)
                                            color: Theme.text
                                            clip: true
                                            text: Prefs.weatherLocation

                                            Text {
                                                visible: locationInput.text === ""
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: (Math.abs(Prefs.weatherLat) > 0.0001 || Math.abs(Prefs.weatherLon) > 0.0001)
                                                    ? "Local coordinates active · type city or lat, lon to override"
                                                    : "Auto-detect at runtime · or enter City / lat, lon"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: Theme.fs(11)
                                                color: Theme.subtext
                                            }
                                        }
                                    }

                                    Row {
                                        spacing: 8

                                        Chip {
                                            icon: "󰄬"
                                            label: "Save & Refresh"
                                            active: true
                                            onClicked: {
                                                const loc = locationInput.text.trim();
                                                Prefs.set("weatherLocation", loc);
                                                if (loc !== "")
                                                    Prefs.set("weatherCity", "");
                                                WeatherService.refreshWeather();
                                            }
                                        }

                                        Chip {
                                            icon: "󰑐"
                                            label: "Clear Location"
                                            onClicked: {
                                                Prefs.set("weatherLocation", "");
                                                Prefs.set("weatherCity", "");
                                                Prefs.set("weatherLat", 0.0);
                                                Prefs.set("weatherLon", 0.0);
                                                locationInput.text = "";
                                                WeatherService.refreshWeather();
                                            }
                                        }
                                    }
                                }
                            }

                            // Card: Time Suite (Pomodoro / Timers) & Media Player Layout
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 11

                                    SectionTitle { icon: "󱎬"; title: "TIME SUITE & MEDIA PLAYER" }

                                    ToggleRow {
                                        title: "Show Active Timer Chip on Bar"
                                        desc: "Appears beside the clock only while Pomodoro, Timer or Stopwatch is running"
                                        prefKey: "showBarChrono"
                                        checked: Prefs.showBarChrono
                                        onToggled: Prefs.set("showBarChrono", !Prefs.showBarChrono)
                                    }

                                    ToggleRow {
                                        title: "Pomodoro Auto Do Not Disturb"
                                        desc: "Automatically silences notifications during Focus and restores your previous mode"
                                        prefKey: "pomoAutoDnd"
                                        checked: Prefs.pomoAutoDnd
                                        onToggled: Prefs.set("pomoAutoDnd", !Prefs.pomoAutoDnd)
                                    }

                                    Row {
                                        width: parent.width
                                        spacing: 12

                                        Column {
                                            width: Math.floor((parent.width - 12) / 2)
                                            spacing: 6

                                            Text {
                                                text: "Pomodoro Focus (min)"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                font.weight: Font.DemiBold
                                                color: Theme.text
                                            }

                                            Row {
                                                spacing: 6
                                                Chip { icon: "󰍴"; chipHeight: 26; padX: 8; onClicked: Prefs.set("pomoFocusMin", Math.max(5, Prefs.pomoFocusMin - 5)) }
                                                Text {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    width: 52
                                                    horizontalAlignment: Text.AlignHCenter
                                                    text: Prefs.pomoFocusMin + " min"
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 12
                                                    font.weight: Font.Bold
                                                    color: Theme.accent
                                                }
                                                Chip { icon: "󰐕"; chipHeight: 26; padX: 8; onClicked: Prefs.set("pomoFocusMin", Math.min(90, Prefs.pomoFocusMin + 5)) }
                                            }
                                        }

                                        Column {
                                            width: Math.floor((parent.width - 12) / 2)
                                            spacing: 6

                                            Text {
                                                text: "Short Break (min)"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                font.weight: Font.DemiBold
                                                color: Theme.text
                                            }

                                            Row {
                                                spacing: 6
                                                Chip { icon: "󰍴"; chipHeight: 26; padX: 8; onClicked: Prefs.set("pomoBreakMin", Math.max(1, Prefs.pomoBreakMin - 1)) }
                                                Text {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    width: 52
                                                    horizontalAlignment: Text.AlignHCenter
                                                    text: Prefs.pomoBreakMin + " min"
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 12
                                                    font.weight: Font.Bold
                                                    color: Theme.text
                                                }
                                                Chip { icon: "󰐕"; chipHeight: 26; padX: 8; onClicked: Prefs.set("pomoBreakMin", Math.min(30, Prefs.pomoBreakMin + 1)) }
                                            }
                                        }
                                    }

                                    Column {
                                        width: parent.width
                                        spacing: 6

                                        Text {
                                            text: "Media Player Popup Layout"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 12
                                            font.weight: Font.DemiBold
                                            color: Theme.text
                                        }

                                        Tabs {
                                            width: parent.width
                                            height: 30
                                            currentId: Prefs.mediaLayout
                                            tabs: [
                                                { id: "card",  label: "Card",  icon: "󰐰" },
                                                { id: "vinyl", label: "Vinyl", icon: "󰀥" },
                                                { id: "mini",  label: "Mini",  icon: "󰘖" }
                                            ]
                                            onSelected: (m) => Prefs.set("mediaLayout", m)
                                        }
                                    }
                                }
                            }

                            // Card: Desktop Widgets & Cava
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 11

                                    SectionTitle { icon: "󰐰"; title: "DESKTOP WIDGETS & CAVA" }

                                    ToggleRow {
                                        title: "Show Floating Desktop Widgets"
                                        desc: "Renders on desktop layer and auto-hides behind fullscreen apps"
                                        prefKey: "widgetsEnabled"
                                        checked: Prefs.widgetsEnabled
                                        onToggled: Prefs.set("widgetsEnabled", !Prefs.widgetsEnabled)
                                    }

                                    // Compact 2-column grid for all 10 desktop widget toggles
                                    GridLayout {
                                        width: parent.width
                                        columns: 2
                                        columnSpacing: 12
                                        rowSpacing: 10

                                        WidgetToggleTile {
                                            title: "Digital Clock"
                                            desc: "Clean digital time & date card"
                                            prefKey: "widgetClock"
                                            checked: Prefs.widgetClock
                                            onToggled: Prefs.set("widgetClock", !Prefs.widgetClock)
                                        }

                                        WidgetToggleTile {
                                            title: "Analog Clock"
                                            desc: "Rounded dial with smooth hands"
                                            prefKey: "widgetAnalogClock"
                                            checked: Prefs.widgetAnalogClock
                                            onToggled: Prefs.set("widgetAnalogClock", !Prefs.widgetAnalogClock)
                                        }

                                        WidgetToggleTile {
                                            title: "Clock Rings"
                                            desc: "Concentric Material 3 time arcs"
                                            prefKey: "widgetClockRings"
                                            checked: Prefs.widgetClockRings
                                            onToggled: Prefs.set("widgetClockRings", !Prefs.widgetClockRings)
                                        }

                                        WidgetToggleTile {
                                            title: "Accent Shape"
                                            desc: "Minimalist geometric accent mark"
                                            prefKey: "widgetShape"
                                            checked: Prefs.widgetShape
                                            onToggled: Prefs.set("widgetShape", !Prefs.widgetShape)
                                        }

                                        WidgetToggleTile {
                                            title: "Weather"
                                            desc: "Local forecast & current conditions"
                                            prefKey: "widgetWeather"
                                            checked: Prefs.widgetWeather
                                            onToggled: Prefs.set("widgetWeather", !Prefs.widgetWeather)
                                        }

                                        WidgetToggleTile {
                                            title: "Media Player"
                                            desc: "Cover art, controls & live wave"
                                            prefKey: "widgetMedia"
                                            checked: Prefs.widgetMedia
                                            onToggled: Prefs.set("widgetMedia", !Prefs.widgetMedia)
                                        }

                                        WidgetToggleTile {
                                            title: "Cava Spectrum"
                                            desc: "Live reactive audio bars"
                                            prefKey: "widgetCava"
                                            checked: Prefs.widgetCava
                                            onToggled: Prefs.set("widgetCava", !Prefs.widgetCava)
                                        }

                                        WidgetToggleTile {
                                            title: "Calendar"
                                            desc: "Compact monthly calendar card"
                                            prefKey: "widgetCalendar"
                                            checked: Prefs.widgetCalendar
                                            onToggled: Prefs.set("widgetCalendar", !Prefs.widgetCalendar)
                                        }

                                        WidgetToggleTile {
                                            title: "System Monitor"
                                            desc: "CPU, RAM, Disk & GPU gauges"
                                            prefKey: "widgetSystem"
                                            checked: Prefs.widgetSystem
                                            onToggled: Prefs.set("widgetSystem", !Prefs.widgetSystem)
                                        }

                                        WidgetToggleTile {
                                            title: "Quick Notes"
                                            desc: "Persistent desktop scratchpad"
                                            prefKey: "widgetNotes"
                                            checked: Prefs.widgetNotes
                                            onToggled: Prefs.set("widgetNotes", !Prefs.widgetNotes)
                                        }
                                    }

                                    Row {
                                        visible: Prefs.widgetShape
                                        width: parent.width
                                        spacing: 8

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "Shape form:"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            color: Theme.subtext
                                        }

                                        Tabs {
                                            width: 320
                                            height: 28
                                            currentId: Prefs.widgetShapeKind
                                            tabs: [
                                                { id: "dot",     label: "Dot" },
                                                { id: "ring",    label: "Ring" },
                                                { id: "diamond", label: "Diamond" },
                                                { id: "square",  label: "Square" }
                                            ]
                                            onSelected: (k) => Prefs.set("widgetShapeKind", k)
                                        }
                                    }

                                    ToggleRow {
                                        title: "Enable Cava Engine"
                                        desc: "Runs cava on-demand only while audio visualizers are visible"
                                        prefKey: "cavaEnabled"
                                        checked: Prefs.cavaEnabled
                                        onToggled: Prefs.set("cavaEnabled", !Prefs.cavaEnabled)
                                    }

                                    SliderRow {
                                        title: "Cava Bar Count"
                                        prefKey: "cavaBars"
                                        from: 12
                                        to: 64
                                        stepSize: 2
                                        value: Prefs.cavaBars
                                        valueText: Prefs.cavaBars + " bars"
                                        onMoved: (v) => Prefs.set("cavaBars", Math.round(v))
                                    }

                                    Row {
                                        spacing: 8

                                        Chip {
                                            icon: "󰏫"
                                            label: "Edit Widget Layout"
                                            active: true
                                            onClicked: {
                                                win.open = false;
                                                win.openEditMode();
                                            }
                                        }

                                        Chip {
                                            icon: "󰑐"
                                            label: "Reset Positions & Sizes"
                                            onClicked: Prefs.resetWidgetPositions()
                                        }
                                    }
                                }
                            }
                        }

                        // ==============================================================
                        // TAB 4: CAPTURE & NOTIFICATIONS (SYSTEM)
                        // ==============================================================
                        Column {
                            visible: win.page === "capture"
                            width: parent.width
                            spacing: 12

                            PageHeader {
                                icon: "󰹑"
                                title: "Capture & Notifications"
                                subtitle: "Screenshots, recent gallery, screen recording and alert sounds"
                            }

                            // Card 1: Screenshots & Recent Captures
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 12

                                    SectionTitle { icon: "󰹑"; title: "SCREENSHOTS" }

                                    ToggleRow {
                                        title: "Copy to Clipboard"
                                        desc: "Copies captured PNG automatically via wl-copy"
                                        prefKey: "screenshotCopy"
                                        checked: Prefs.screenshotCopy
                                        onToggled: Prefs.set("screenshotCopy", !Prefs.screenshotCopy)
                                    }

                                    ToggleRow {
                                        title: "Save PNG"
                                        desc: "Saves timestamped PNG captures into the output folder"
                                        prefKey: "screenshotSave"
                                        checked: Prefs.screenshotSave
                                        onToggled: Prefs.set("screenshotSave", !Prefs.screenshotSave)
                                    }

                                    // Output folder + Delay row
                                    Row {
                                        width: parent.width
                                        spacing: 10

                                        Column {
                                            width: parent.width - 210
                                            spacing: 5

                                            Text {
                                                text: "Output Folder"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                font.weight: Font.DemiBold
                                                color: Theme.text
                                            }

                                            Row {
                                                width: parent.width
                                                spacing: 6

                                                Rectangle {
                                                    width: parent.width - 70
                                                    height: 30
                                                    radius: Theme.radiusSm
                                                    color: Theme.surfaceLow
                                                    border.width: 1
                                                    border.color: shotDirInput.activeFocus ? Theme.accent : Theme.borderSoft

                                                    TextInput {
                                                        id: shotDirInput
                                                        anchors.fill: parent
                                                        anchors.leftMargin: 9
                                                        anchors.rightMargin: 9
                                                        verticalAlignment: Text.AlignVCenter
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 11
                                                        color: Theme.text
                                                        clip: true
                                                        text: Prefs.screenshotDir
                                                        onAccepted: {
                                                            if (text.trim() !== "") {
                                                                Prefs.set("screenshotDir", text.trim());
                                                                win.refreshRecentCaptures();
                                                            }
                                                        }
                                                    }
                                                }

                                                Chip {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    label: "Save"
                                                    active: shotDirInput.text.trim() !== Prefs.screenshotDir
                                                    chipHeight: 30
                                                    padX: 10
                                                    fontSize: 11
                                                    onClicked: {
                                                        if (shotDirInput.text.trim() !== "") {
                                                            Prefs.set("screenshotDir", shotDirInput.text.trim());
                                                            win.refreshRecentCaptures();
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        Column {
                                            width: 200
                                            spacing: 5

                                            Text {
                                                text: "Capture Delay"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                font.weight: Font.DemiBold
                                                color: Theme.text
                                            }

                                            Tabs {
                                                width: parent.width
                                                height: 30
                                                currentId: String(Prefs.screenshotDelay)
                                                tabs: [
                                                    { id: "0", label: "0s" },
                                                    { id: "3", label: "3s" },
                                                    { id: "5", label: "5s" }
                                                ]
                                                onSelected: (d) => Prefs.set("screenshotDelay", parseInt(d, 10) || 0)
                                            }
                                        }
                                    }

                                    Row {
                                        spacing: 8

                                        Chip {
                                            icon: "󰹑"
                                            label: "Frozen Area + Annotate"
                                            active: true
                                            onClicked: {
                                                win.open = false;
                                                win.openShotOverlay();
                                            }
                                        }

                                        Chip {
                                            icon: "󰊓"
                                            label: "Instant Fullscreen Print"
                                            onClicked: {
                                                win.open = false;
                                                win.runInstantShot();
                                            }
                                        }
                                    }

                                    // Recent Captures strip (last 4 PNGs: left-click copies, right-click opens)
                                    Column {
                                        width: parent.width
                                        spacing: 7

                                        Item {
                                            width: parent.width
                                            height: 22

                                            Text {
                                                anchors.left: parent.left
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: win.captureFeedback !== ""
                                                    ? win.captureFeedback
                                                    : "RECENT CAPTURES (Click to copy · Right-click to open)"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 10
                                                font.weight: Font.Bold
                                                color: win.captureFeedback !== "" ? Theme.success : Theme.subtext
                                            }

                                            Chip {
                                                anchors.right: parent.right
                                                anchors.verticalCenter: parent.verticalCenter
                                                icon: "󰑐"
                                                chipHeight: 22
                                                padX: 6
                                                onClicked: win.refreshRecentCaptures()
                                            }
                                        }

                                        Text {
                                            visible: win.recentCaptures.length === 0
                                            width: parent.width
                                            text: "No PNG screenshots found in " + Prefs.screenshotDir
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            color: Theme.subtext
                                        }

                                        Row {
                                            visible: win.recentCaptures.length > 0
                                            width: parent.width
                                            spacing: 8

                                            readonly property int thumbW: Math.floor((width - 24) / 4)

                                            Repeater {
                                                model: win.page === "capture" ? win.recentCaptures : []

                                                Rectangle {
                                                    id: capThumb
                                                    required property var modelData
                                                    width: parent.thumbW
                                                    height: 86
                                                    radius: Theme.radiusSm
                                                    color: Theme.surfaceLow
                                                    border.width: 1
                                                    border.color: thumbMa.containsMouse ? Theme.accent : Theme.borderSoft
                                                    clip: true

                                                    Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

                                                    RoundedArt {
                                                        anchors.fill: parent
                                                        anchors.margins: 1
                                                        radius: Math.max(0, Theme.radiusSm - 1)
                                                        borderWidth: 0
                                                        color: Theme.surfaceLow
                                                        fallbackIcon: "󰹑"
                                                        iconSize: 18
                                                        maxSourceWidth: 240
                                                        maxSourceHeight: 140
                                                        source: "file://" + capThumb.modelData.path
                                                    }

                                                    Rectangle {
                                                        anchors.left: parent.left
                                                        anchors.right: parent.right
                                                        anchors.bottom: parent.bottom
                                                        anchors.leftMargin: 1
                                                        anchors.rightMargin: 1
                                                        anchors.bottomMargin: 1
                                                        height: 20
                                                        bottomLeftRadius: Math.max(0, Theme.radiusSm - 1)
                                                        bottomRightRadius: Math.max(0, Theme.radiusSm - 1)
                                                        color: Theme.alpha(Theme.scrim, 0.72)

                                                        Text {
                                                            anchors.fill: parent
                                                            anchors.leftMargin: 6
                                                            anchors.rightMargin: 6
                                                            verticalAlignment: Text.AlignVCenter
                                                            text: capThumb.modelData.name
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 9
                                                            color: Theme.text
                                                            elide: Text.ElideMiddle
                                                        }
                                                    }

                                                    MouseArea {
                                                        id: thumbMa
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: (mouse) => {
                                                            if (mouse.button === Qt.RightButton)
                                                                win.openCaptureFile(capThumb.modelData.path);
                                                            else
                                                                win.copyCaptureToClipboard(capThumb.modelData.path, capThumb.modelData.name);
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Card 2: Screen Recording (Rec)
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 12

                                    Item {
                                        width: parent.width
                                        height: 24

                                        SectionTitle {
                                            anchors.left: parent.left
                                            anchors.verticalCenter: parent.verticalCenter
                                            icon: "󰑋"
                                            title: "SCREEN RECORDING (REC)"
                                        }

                                        Chip {
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            icon: HardwareService.recOn ? "󰻃" : "󰑋"
                                            label: HardwareService.recOn ? ("Stop · " + HardwareService.recElapsed) : "Start Rec"
                                            active: HardwareService.recOn
                                            danger: HardwareService.recOn
                                            chipHeight: 24
                                            padX: 9
                                            fontSize: 11
                                            onClicked: HardwareService.toggleRecording()
                                        }
                                    }

                                    Row {
                                        width: parent.width
                                        spacing: 10

                                        Column {
                                            width: 170
                                            spacing: 5

                                            Text {
                                                text: "Frame Rate"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                font.weight: Font.DemiBold
                                                color: Theme.text
                                            }

                                            Tabs {
                                                width: parent.width
                                                height: 30
                                                currentId: String(Prefs.recFps)
                                                tabs: [
                                                    { id: "30", label: "30 FPS" },
                                                    { id: "60", label: "60 FPS" }
                                                ]
                                                onSelected: (f) => Prefs.set("recFps", parseInt(f, 10) || 60)
                                            }
                                        }

                                        Column {
                                            width: parent.width - 180
                                            spacing: 5

                                            Text {
                                                text: "Recording Output Folder"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                font.weight: Font.DemiBold
                                                color: Theme.text
                                            }

                                            Row {
                                                width: parent.width
                                                spacing: 6

                                                Rectangle {
                                                    width: parent.width - 70
                                                    height: 30
                                                    radius: Theme.radiusSm
                                                    color: Theme.surfaceLow
                                                    border.width: 1
                                                    border.color: recDirInput.activeFocus ? Theme.accent : Theme.borderSoft

                                                    TextInput {
                                                        id: recDirInput
                                                        anchors.fill: parent
                                                        anchors.leftMargin: 9
                                                        anchors.rightMargin: 9
                                                        verticalAlignment: Text.AlignVCenter
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 11
                                                        color: Theme.text
                                                        clip: true
                                                        text: Prefs.recDir
                                                        onAccepted: {
                                                            if (text.trim() !== "")
                                                                Prefs.set("recDir", text.trim());
                                                        }
                                                    }
                                                }

                                                Chip {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    label: "Save"
                                                    active: recDirInput.text.trim() !== Prefs.recDir
                                                    chipHeight: 30
                                                    padX: 10
                                                    fontSize: 11
                                                    onClicked: {
                                                        if (recDirInput.text.trim() !== "")
                                                            Prefs.set("recDir", recDirInput.text.trim());
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    ToggleRow {
                                        title: "System Audio"
                                        desc: "Captures desktop PipeWire audio (default_output) in MP4 recordings"
                                        prefKey: "recAudioSystem"
                                        checked: Prefs.recAudioSystem
                                        onToggled: Prefs.set("recAudioSystem", !Prefs.recAudioSystem)
                                    }

                                    ToggleRow {
                                        title: "Microphone"
                                        desc: "Mixes default microphone input (default_input) into recordings"
                                        prefKey: "recAudioMic"
                                        checked: Prefs.recAudioMic
                                        onToggled: Prefs.set("recAudioMic", !Prefs.recAudioMic)
                                    }
                                }
                            }

                            // Card 3: Notifications & Sounds
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 12

                                    SectionTitle { icon: "󰂚"; title: "NOTIFICATIONS & SOUNDS" }

                                    Column {
                                        width: parent.width
                                        spacing: 6

                                        Text {
                                            text: "Notification Mode"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 12
                                            font.weight: Font.DemiBold
                                            color: Theme.text
                                        }

                                        Tabs {
                                            width: parent.width
                                            height: 30
                                            currentId: Prefs.notifMode
                                            tabs: [
                                                { id: "popups", label: "Popups",     icon: "󰂚" },
                                                { id: "panel",  label: "Panel Only", icon: "󰂞" },
                                                { id: "dnd",    label: "DND",        icon: "󰂛" }
                                            ]
                                            onSelected: (m) => HardwareService.setNotifMode(m)
                                        }
                                    }

                                    ToggleRow {
                                        title: "Notification Sounds"
                                        desc: "Plays the selected tone for incoming notifications (muted in DND & Game Mode)"
                                        prefKey: "soundNotif"
                                        checked: Prefs.soundNotif
                                        onToggled: Prefs.set("soundNotif", !Prefs.soundNotif)
                                    }

                                    // Notification Tone Selector + Live Preview
                                    Column {
                                        width: parent.width
                                        spacing: 6

                                        Item {
                                            width: parent.width
                                            height: 24

                                            Text {
                                                anchors.left: parent.left
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "Notification Tone"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                font.weight: Font.DemiBold
                                                color: Theme.text
                                            }

                                            Chip {
                                                anchors.right: parent.right
                                                anchors.verticalCenter: parent.verticalCenter
                                                icon: "󰕾"
                                                label: "Preview"
                                                fontSize: 10
                                                chipHeight: 24
                                                padX: 8
                                                onClicked: SoundService.preview("notify")
                                            }
                                        }

                                        Flow {
                                            width: parent.width
                                            spacing: 6

                                            Repeater {
                                                model: SoundService.notifSoundOptions

                                                Chip {
                                                    required property var modelData
                                                    label: modelData.label
                                                    active: Prefs.notifSound === modelData.id
                                                    fontSize: 11
                                                    chipHeight: 26
                                                    padX: 10
                                                    onClicked: {
                                                        Prefs.set("notifSound", modelData.id);
                                                        if (modelData.id !== "none")
                                                            SoundService.preview(modelData.id);
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    ToggleRow {
                                        title: "Screen Recording Sounds"
                                        desc: "Plays distinct tones when screen recording starts and stops"
                                        prefKey: "soundRec"
                                        checked: Prefs.soundRec
                                        onToggled: Prefs.set("soundRec", !Prefs.soundRec)
                                    }

                                    ToggleRow {
                                        title: "Screenshot Capture Sound"
                                        desc: "Subtle shutter click when saving or copying a screenshot"
                                        prefKey: "soundScreenshot"
                                        checked: Prefs.soundScreenshot
                                        onToggled: Prefs.set("soundScreenshot", !Prefs.soundScreenshot)
                                    }

                                    ToggleRow {
                                        title: "Microphone Mute / Unmute"
                                        desc: "Subtle feedback tone when toggling microphone mute"
                                        prefKey: "soundMic"
                                        checked: Prefs.soundMic
                                        onToggled: Prefs.set("soundMic", !Prefs.soundMic)
                                    }

                                    ToggleRow {
                                        title: "Bluetooth Connect / Disconnect"
                                        desc: "Subtle chime when a Bluetooth device connects or disconnects"
                                        prefKey: "soundBluetooth"
                                        checked: Prefs.soundBluetooth
                                        onToggled: Prefs.set("soundBluetooth", !Prefs.soundBluetooth)
                                    }

                                    ToggleRow {
                                        title: "Caps Lock Toggle"
                                        desc: "Event-driven soft click on Caps Lock key press (zero polling)"
                                        prefKey: "soundCapsLock"
                                        checked: Prefs.soundCapsLock
                                        onToggled: Prefs.set("soundCapsLock", !Prefs.soundCapsLock)
                                    }

                                    Row {
                                        spacing: 8
                                        Chip { icon: "󰂚"; label: "Preview Tone"; onClicked: SoundService.preview("notify") }
                                        Chip { icon: "󰹑"; label: "Test Shot";    onClicked: SoundService.preview("screenshot") }
                                        Chip { icon: "󰍬"; label: "Test Mic";     onClicked: SoundService.preview("mic") }
                                        Chip { icon: "󰑋"; label: "Test Rec";     onClicked: SoundService.preview("rec-start") }
                                    }
                                }
                            }
                        }

                        // ==============================================================
                        // TAB 5: DEVICES & PERFORMANCE (SYSTEM)
                        // ==============================================================
                        Column {
                            visible: win.page === "devices"
                            width: parent.width
                            spacing: 12

                            PageHeader {
                                icon: "󰕾"
                                title: "Devices & Performance"
                                subtitle: "Audio outputs, Huion Kamvas 13, KDE Connect and gaming optimizations"
                            }

                            // Card 1: Audio
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 12

                                    SectionTitle { icon: "󰕾"; title: "AUDIO" }

                                    ToggleRow {
                                        title: "Master Output Boost (150%)"
                                        desc: "Allows master output volume above 100% (per-app toggles live in Audio Mixer)"
                                        prefKey: "masterBoost"
                                        checked: AudioService.masterBoostEnabled
                                        onToggled: AudioService.toggleMasterBoost()
                                    }

                                    Column {
                                        width: parent.width
                                        spacing: 6

                                        Item {
                                            width: parent.width
                                            height: 22

                                            Text {
                                                anchors.left: parent.left
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "Default Output Device"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                font.weight: Font.DemiBold
                                                color: Theme.text
                                            }

                                            Chip {
                                                anchors.right: parent.right
                                                anchors.verticalCenter: parent.verticalCenter
                                                icon: "󰑐"
                                                chipHeight: 22
                                                padX: 6
                                                onClicked: AudioService.refresh()
                                            }
                                        }

                                        Flow {
                                            width: parent.width
                                            spacing: 6

                                            Repeater {
                                                model: AudioService.sinks

                                                Chip {
                                                    required property var modelData
                                                    icon: modelData.active ? "󰕾" : "󰖀"
                                                    label: modelData.desc || modelData.name
                                                    active: !!modelData.active
                                                    chipHeight: 28
                                                    padX: 10
                                                    fontSize: 11
                                                    onClicked: AudioService.setSink(modelData.name)
                                                }
                                            }
                                        }
                                    }

                                    Row {
                                        spacing: 8
                                        Chip {
                                            icon: "󰕾"
                                            label: "Open Audio Mixer"
                                            onClicked: {
                                                win.open = false;
                                                win.openAudioMixer();
                                            }
                                        }
                                        Chip {
                                            icon: "󰎈"
                                            label: "Open My Music"
                                            onClicked: {
                                                win.open = false;
                                                win.openMediaPlayer();
                                            }
                                        }
                                    }
                                }
                            }

                            // Card 2: Huion Kamvas 13
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 11

                                    SectionTitle { icon: "󰏫"; title: "HUION KAMVAS 13" }

                                    ToggleRow {
                                        title: "Drawing Mode"
                                        desc: "Enables tablet display, maps stylus area and activates DND"
                                        checked: HardwareService.drawingMode
                                        onToggled: HardwareService.toggleDrawingMode()
                                    }

                                    Flow {
                                        width: parent.width
                                        spacing: 6

                                        Chip { label: "Extend";     active: HardwareService.huionDisplayMode === "extend";     onClicked: HardwareService.setDisplayMode("extend") }
                                        Chip { label: "Mirror";     active: HardwareService.huionDisplayMode === "mirror";     onClicked: HardwareService.setDisplayMode("mirror") }
                                        Chip { label: "Huion Only"; active: HardwareService.huionDisplayMode === "huion-only"; onClicked: HardwareService.setDisplayMode("huion-only") }
                                        Chip { label: "0°";         active: HardwareService.huionRotation === "0";             onClicked: HardwareService.setHuionRotation("0") }
                                        Chip { label: "180°";       active: HardwareService.huionRotation === "180";           onClicked: HardwareService.setHuionRotation("180") }
                                        Chip { icon: "󰏫"; label: "Map Pen"; onClicked: HardwareService.mapHuion() }
                                    }
                                }
                            }

                            // Card 3: KDE Connect
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 12

                                    Item {
                                        width: parent.width
                                        height: 24

                                        SectionTitle {
                                            anchors.left: parent.left
                                            anchors.verticalCenter: parent.verticalCenter
                                            icon: "󰄜"
                                            title: "KDE CONNECT"
                                        }

                                        Row {
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: 8

                                            Rectangle {
                                                anchors.verticalCenter: parent.verticalCenter
                                                height: 22
                                                width: kdcHubBadge.implicitWidth + 14
                                                radius: Theme.radiusPill
                                                color: KdeConnectService.onlineCount > 0 ? Theme.accentTint : Theme.alpha(Theme.surfaceHighest, 0.7)
                                                border.width: 1
                                                border.color: KdeConnectService.onlineCount > 0 ? Theme.accentBorder : Theme.borderSoft

                                                Text {
                                                    id: kdcHubBadge
                                                    anchors.centerIn: parent
                                                    text: KdeConnectService.onlineCount > 0
                                                        ? ("Connected · " + KdeConnectService.activeDeviceName)
                                                        : "Disconnected · No device"
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 10
                                                    font.weight: Font.Bold
                                                    color: KdeConnectService.onlineCount > 0 ? Theme.accent : Theme.subtext
                                                }
                                            }

                                            Chip {
                                                anchors.verticalCenter: parent.verticalCenter
                                                icon: "󰑐"
                                                chipHeight: 22
                                                padX: 6
                                                onClicked: KdeConnectService.refresh(true)
                                            }
                                        }
                                    }

                                    Column {
                                        width: parent.width
                                        spacing: 6

                                        Text {
                                            text: "Super + Ctrl + P Shortcut Target"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 12
                                            font.weight: Font.DemiBold
                                            color: Theme.text
                                        }

                                        Tabs {
                                            width: parent.width
                                            height: 30
                                            currentId: Prefs.kdeBindTarget
                                            tabs: [
                                                { id: "dropzone",      label: "Phone Drop Zone", icon: "󰕒" },
                                                { id: "controlcenter", label: "Control Center",  icon: "󰕮" }
                                            ]
                                            onSelected: (t) => Prefs.set("kdeBindTarget", t)
                                        }
                                    }

                                    ToggleRow {
                                        title: "Silent File Transfers"
                                        desc: "Suppresses KDE Connect transfer progress popups and hides local file paths"
                                        prefKey: "kdeSilentTransfer"
                                        checked: Prefs.kdeSilentTransfer
                                        onToggled: Prefs.set("kdeSilentTransfer", !Prefs.kdeSilentTransfer)
                                    }

                                    Column {
                                        width: parent.width
                                        spacing: 6

                                        Text {
                                            text: "Phone Share Backend (Screenshots, Nautilus & Super + Shift + P)"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fs(12)
                                            font.weight: Font.DemiBold
                                            color: Theme.text
                                        }

                                        Tabs {
                                            width: parent.width
                                            height: 30
                                            currentId: Prefs.phoneShareBackend
                                            tabs: [
                                                { id: "kdeconnect", label: "KDE Connect", icon: "󰄜" },
                                                { id: "taildrop",   label: "Taildrop",    icon: "󰖂" }
                                            ]
                                            onSelected: (b) => {
                                                Prefs.set("phoneShareBackend", b);
                                                if (b === "taildrop")
                                                    TailscaleService.refresh();
                                            }
                                        }
                                    }

                                    Column {
                                        visible: Prefs.phoneShareBackend === "taildrop"
                                        width: parent.width
                                        spacing: 6

                                        Text {
                                            text: "Default Taildrop Peer (optional · leave blank for first online peer)"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fs(11)
                                            color: Theme.subtext
                                        }

                                        Row {
                                            width: parent.width
                                            spacing: 8

                                            Rectangle {
                                                width: parent.width - 78
                                                height: 30
                                                radius: Theme.radiusSm
                                                color: Theme.surfaceLow
                                                border.width: 1
                                                border.color: tdPeerInput.activeFocus ? Theme.accent : Theme.borderSoft

                                                TextInput {
                                                    id: tdPeerInput
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 9
                                                    anchors.rightMargin: 9
                                                    verticalAlignment: Text.AlignVCenter
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 11
                                                    color: Theme.text
                                                    clip: true
                                                    text: Prefs.taildropDefaultPeer

                                                    Text {
                                                        visible: tdPeerInput.text === ""
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        text: TailscaleService.firstOnlinePeerTarget !== ""
                                                            ? ("Auto (" + TailscaleService.firstOnlinePeerTarget + ")")
                                                            : "e.g. phone-hostname"
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: 11
                                                        color: Theme.subtext
                                                    }
                                                }
                                            }

                                            Chip {
                                                width: 70
                                                icon: "󰄬"
                                                label: "Save"
                                                active: true
                                                fontSize: 11
                                                chipHeight: 30
                                                padX: 8
                                                onClicked: Prefs.set("taildropDefaultPeer", tdPeerInput.text.trim())
                                            }
                                        }

                                        Flow {
                                            visible: TailscaleService.peers.length > 0
                                            width: parent.width
                                            spacing: 6

                                            Repeater {
                                                model: TailscaleService.peers

                                                Chip {
                                                    required property var modelData
                                                    icon: (modelData.os === "android" || modelData.os === "ios") ? "󰄜" : "󰌢"
                                                    label: modelData.target || modelData.name
                                                    active: Prefs.taildropDefaultPeer === modelData.target
                                                    fontSize: 10
                                                    iconSize: 11
                                                    chipHeight: 24
                                                    padX: 8
                                                    onClicked: {
                                                        Prefs.set("taildropDefaultPeer", modelData.target);
                                                        tdPeerInput.text = modelData.target;
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    Row {
                                        spacing: 8

                                        Chip {
                                            icon: "󰕒"
                                            label: "Open Drop Zone"
                                            active: true
                                            onClicked: win.openDropZone()
                                        }

                                        Chip {
                                            icon: "󰉋"
                                            label: "Send File(s)"
                                            onClicked: {
                                                win.open = false;
                                                KdeConnectService.sendFiles("", "");
                                            }
                                        }

                                        Chip {
                                            icon: "󰅌"
                                            label: "Send Clipboard"
                                            onClicked: KdeConnectService.sendClipboard("", "")
                                        }

                                        Chip {
                                            icon: "󰀠"
                                            label: "Ring Phone"
                                            onClicked: KdeConnectService.ringDevice("", "")
                                        }
                                    }
                                }
                            }

                            // Card 4: Gaming & Performance
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 12

                                    SectionTitle { icon: "󰊗"; title: "GAMING & PERFORMANCE" }

                                    ToggleRow {
                                        title: "Game Mode"
                                        desc: "Disables Hyprland blur, shadows, gaps and animations live for minimal latency"
                                        checked: HardwareService.gameMode
                                        onToggled: HardwareService.toggleGameMode()
                                    }

                                    ToggleRow {
                                        title: "Auto-pause in Fullscreen"
                                        desc: "Suspends Cava spectrum and heavy telemetry polling whenever a fullscreen app runs"
                                        prefKey: "autoPauseFullscreen"
                                        checked: Prefs.autoPauseFullscreen
                                        onToggled: Prefs.set("autoPauseFullscreen", !Prefs.autoPauseFullscreen)
                                    }

                                    ToggleRow {
                                        title: "Keep Awake"
                                        desc: "Temporarily pauses native Wayland idle lock (10m) and display DPMS sleep (15m)"
                                        checked: IdleService.stayAwake
                                        onToggled: IdleService.toggleStayAwake(true)
                                    }
                                }
                            }

                            // Card 5: System Health Check (on-demand verification of essential daemons & binaries)
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 10

                                    Item {
                                        width: parent.width
                                        height: 24

                                        SectionTitle {
                                            anchors.left: parent.left
                                            anchors.verticalCenter: parent.verticalCenter
                                            icon: "󰓅"
                                            title: "SYSTEM HEALTH CHECK"
                                        }

                                        Chip {
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            icon: "󰑐"
                                            label: win.healthChecking ? "Checking..." : "Re-check"
                                            active: win.healthChecking
                                            chipHeight: 24
                                            padX: 9
                                            fontSize: 11
                                            onClicked: win.runHealthCheck()
                                        }
                                    }

                                    Grid {
                                        width: parent.width
                                        columns: 4
                                        columnSpacing: 8
                                        rowSpacing: 8

                                        readonly property int cellW: Math.floor((width - 24) / 4)

                                        Repeater {
                                            model: win.healthChecks

                                            Rectangle {
                                                required property var modelData
                                                width: parent.cellW
                                                height: 44
                                                radius: Theme.radiusSm
                                                color: Theme.alpha(Theme.surfaceLow, 0.85)
                                                border.width: 1
                                                border.color: modelData.ok ? Theme.alpha(Theme.success, 0.45) : Theme.alpha(Theme.error, 0.55)

                                                Column {
                                                    anchors.centerIn: parent
                                                    width: parent.width - 14
                                                    spacing: 2

                                                    Row {
                                                        width: parent.width
                                                        spacing: 5

                                                        Rectangle {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            width: 7
                                                            height: 7
                                                            radius: 4
                                                            color: modelData.ok ? Theme.success : Theme.error
                                                        }

                                                        Text {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            width: parent.width - 12
                                                            text: modelData.name
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 11
                                                            font.weight: Font.Bold
                                                            color: Theme.text
                                                            elide: Text.ElideRight
                                                        }
                                                    }

                                                    Text {
                                                        width: parent.width
                                                        text: modelData.detail
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 10
                                                        font.weight: Font.Medium
                                                        color: modelData.ok ? Theme.success : Theme.error
                                                        elide: Text.ElideRight
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Card 6: Maintenance & System (config folder, snapshots, full reset)
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 10

                                    SectionTitle { icon: "󰒓"; title: "MAINTENANCE & SYSTEM" }

                                    Flow {
                                        width: parent.width
                                        spacing: 8

                                        Chip {
                                            icon: "󰆓"
                                            label: "Save Snapshot"
                                            onClicked: {
                                                Prefs.saveSnapshot();
                                                win.snapshotFeedback = "Snapshot saved";
                                                snapshotFeedbackTimer.restart();
                                            }
                                        }

                                        Chip {
                                            icon: "󰕌"
                                            label: "Restore Previous Look"
                                            active: Prefs.hasSnapshot
                                            onClicked: {
                                                if (Prefs.restoreSnapshot()) {
                                                    win.snapshotFeedback = "Previous look restored";
                                                    snapshotFeedbackTimer.restart();
                                                }
                                            }
                                        }

                                        Chip {
                                            icon: "󰉋"
                                            label: "Open Config Folder"
                                            onClicked: win.openConfigFolder()
                                        }

                                        Chip {
                                            icon: "󰑐"
                                            label: "Reset All Preferences"
                                            danger: true
                                            onClicked: {
                                                Prefs.resetAll();
                                                win.snapshotFeedback = "Reset complete (previous look snapshotted)";
                                                snapshotFeedbackTimer.restart();
                                            }
                                        }
                                    }

                                    Text {
                                        visible: win.snapshotFeedback !== "" || Prefs.hasSnapshot
                                        text: win.snapshotFeedback !== ""
                                            ? win.snapshotFeedback
                                            : ("Saved snapshot: " + (Prefs.snapshotSavedAt || "Available") + " · ~/.config/arzon/qs-prefs.snapshot.json")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        color: win.snapshotFeedback !== "" ? Theme.success : Theme.subtext
                                    }
                                }
                            }
                        }

                        // ==============================================================
                        // TAB 6: KEYBINDS (SYSTEM)
                        // ==============================================================
                        Column {
                            visible: win.page === "keybinds"
                            width: parent.width
                            spacing: 12

                            Item {
                                width: parent.width
                                height: 34

                                Row {
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 10

                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 30
                                        height: 30
                                        radius: Theme.radiusSm
                                        color: Theme.accentTint
                                        border.width: 1
                                        border.color: Theme.accentBorder

                                        Icon {
                                            anchors.centerIn: parent
                                            text: "󰌌"
                                            size: 15
                                            color: Theme.accent
                                        }
                                    }

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "Keybinds"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 18
                                        font.weight: Font.Bold
                                        color: Theme.text
                                    }
                                }

                                Row {
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 8

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: win.filteredKeybinds.length + " shortcuts"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        color: Theme.subtext
                                    }

                                    Chip {
                                        icon: "󰏫"
                                        label: "Open hyprland.conf"
                                        active: true
                                        chipHeight: 26
                                        padX: 10
                                        fontSize: 11
                                        onClicked: win.openHyprlandConf()
                                    }

                                    Chip {
                                        icon: "󰑐"
                                        label: "Reload"
                                        chipHeight: 26
                                        padX: 9
                                        fontSize: 11
                                        onClicked: win.reloadKeybinds()
                                    }
                                }
                            }

                            // Instant keybind filter
                            Rectangle {
                                width: parent.width
                                height: 34
                                radius: Theme.radiusPill
                                color: Theme.surfaceLow
                                border.width: 1
                                border.color: kbSearch.activeFocus ? Theme.accent : Theme.borderSoft

                                Row {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 10
                                    spacing: 8

                                    Icon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "󰍉"
                                        size: 14
                                        color: Theme.accent
                                    }

                                    TextInput {
                                        id: kbSearch
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - 26
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 12
                                        color: Theme.text
                                        selectionColor: Theme.accent
                                        selectedTextColor: Theme.fgAccent
                                        clip: true
                                        text: win.keybindFilter
                                        onTextChanged: win.keybindFilter = text

                                        Text {
                                            visible: kbSearch.text === ""
                                            text: "Filter by key (SUPER, PRINT, K) or action (lock, screenshot, dropzone)..."
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 12
                                            color: Theme.subtext
                                        }
                                    }
                                }
                            }

                            // Grouped keybinds list
                            Column {
                                width: parent.width
                                spacing: 6

                                Repeater {
                                    model: win.page === "keybinds" ? win.filteredKeybinds : []

                                    Column {
                                        id: kbItem
                                        required property var modelData
                                        required property int index
                                        width: parent.width
                                        spacing: 6

                                        readonly property bool showHeader: index === 0 || win.filteredKeybinds[index - 1].category !== modelData.category

                                        Text {
                                            visible: kbItem.showHeader
                                            topPadding: kbItem.index === 0 ? 2 : 10
                                            text: kbItem.modelData.category.toUpperCase()
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 10
                                            font.weight: Font.Bold
                                            color: Theme.accent
                                        }

                                        Rectangle {
                                            width: parent.width
                                            height: 38
                                            radius: Theme.radiusSm
                                            color: Theme.bgTile
                                            border.width: 1
                                            border.color: Theme.borderSoft

                                            Item {
                                                anchors.fill: parent
                                                anchors.leftMargin: 12
                                                anchors.rightMargin: 10

                                                Text {
                                                    anchors.left: parent.left
                                                    anchors.right: keyRow.left
                                                    anchors.rightMargin: 12
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: kbItem.modelData.desc
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 12
                                                    font.weight: Font.Medium
                                                    color: Theme.text
                                                    elide: Text.ElideRight
                                                }

                                                Row {
                                                    id: keyRow
                                                    anchors.right: parent.right
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    spacing: 4

                                                    Repeater {
                                                        model: kbItem.modelData.keys

                                                        Rectangle {
                                                            required property string modelData
                                                            height: 22
                                                            width: Math.max(24, keyTxt.implicitWidth + 12)
                                                            radius: 6
                                                            color: Theme.alpha(Theme.primaryContainer, 0.45)
                                                            border.width: 1
                                                            border.color: Theme.accentBorder

                                                            Text {
                                                                id: keyTxt
                                                                anchors.centerIn: parent
                                                                text: modelData
                                                                font.family: Theme.fontFamily
                                                                font.pixelSize: 10
                                                                font.weight: Font.Bold
                                                                color: Theme.accent
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
