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
    property string keybindCategory: "all"
    property var recentCaptures: []      // [{ path, name }]
    property string captureFeedback: ""
    property string copiedTokenId: ""
    property var healthChecks: []        // [{ name, kind, ok, detail }]
    property bool healthChecking: false
    property bool polkitRegistered: false
    property string snapshotFeedback: ""
    property string lastUpdateText: "Never"
    property string lastUpdateSummary: ""
    property string lastUpdateStatus: ""
    property var updateTargets: []       // [{ name, detail, ok }]
    property bool updateTargetsLoaded: false
    readonly property string lastUpdatePath: Quickshell.env("HOME") + "/.local/state/arzon/last-update.json"
    readonly property string updaterScript: Quickshell.shellPath("scripts/app-updater.sh")
    property var uiFontList: []
    property var monoFontList: []
    property bool fontsLoaded: false
    property bool fontsLoading: false
    property string uiFontSearch: ""
    property string monoFontSearch: ""

    property bool _shown: false
    property bool _revealed: false
    property bool kbNavActive: false
    readonly property bool reducedMotion: Theme.animScale <= 0.001 || HardwareService.gameMode

    // Collapsible sections (collapsed by default to keep the Hub calm and scannable)
    property bool fontsExpanded: false
    property bool motionLabExpanded: false
    property bool dockSlotsExpanded: false
    property bool ccLayoutExpanded: false
    property bool soundEventsExpanded: false
    property bool healthCheckExpanded: false

    signal openDrawer(string mode)
    signal openKeybindsOverlayRequested()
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
            keywords: "color colors palette preset scheme fixed tokyo night catppuccin mocha kanagawa rose pine gruvbox nord oled mono wallpaper live reload carousel slices skewed cards glass blur transparency radius corner gaps inner outer border lock screen media pill nautilus folders icon matugen theme font fonts typography typeface mono monospace size scale"
        },
        {
            id: "motion",
            group: "LOOK & FEEL",
            icon: "󱐋",
            label: "Motion & Launcher",
            keywords: "motion animation speed duration jiggle bounce overshoot spring snappy expressive slow playground test launcher experience bottom morph centered palette rofi dock pill visibility smart hover edge auto hide always visible slots workspace steam vesktop firefox alacritty nautilus kdeconnect custom keyboard shortcut badges overview hyprspace backend"
        },
        {
            id: "bar",
            group: "LOOK & FEEL",
            icon: "󰕮",
            label: "Top Bar",
            keywords: "bar islands capsule full top bottom auto hide smart visibility height margin workspaces workspace style numbers dots kanji roman icons launcher logo icon image modules active window media pill notif tray systray compact pile privacy mic camera screen clock seconds concave flare popup join control center tiles reorder hide network bluetooth tailscale vpn taildrop night light dnd huion awake game mode"
        },
        {
            id: "widgets",
            group: "WORKFLOW",
            icon: "󰐰",
            label: "Widgets & Clock",
            keywords: "desktop widgets cava spectrum visualizer edit mode layout reset positions clock 24h date format pomodoro timer stopwatch world chrono dnd"
        },
        {
            id: "capture",
            group: "SYSTEM",
            icon: "󰹑",
            label: "Capture & Notifications",
            keywords: "screenshot capture freeze annotate instant print copy save delay recent captures rec recording fps 30 60 system audio microphone notifications toast duration badge thumbnail icon sounds theme test notify tone chime glint pulse tap bluetooth capslock preview"
        },
        {
            id: "devices",
            group: "SYSTEM",
            icon: "󰏫",
            label: "Devices & Performance",
            keywords: "huion kamvas drawing tablet extend mirror huion only rotation pen kde connect tailscale vpn taildrop phone share backend silent transfer performance fullscreen auto pause updates update apps system vesktop flatpak deadlock mod manager flake nixos health check doctor maintenance snapshot restore config folder reset"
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

    readonly property bool clockPreviewLive: win.open && win.page === "widgets"
    readonly property date clockPreviewDate: (win.clockPreviewLive && Prefs.clockSeconds) ? ClockService.secondDate : ClockService.date

    function pad2(n) {
        return n < 10 ? ("0" + n) : String(n);
    }

    function formatClockPreview(dt) {
        const d = dt || new Date();
        const h24 = d.getHours();
        const m = win.pad2(d.getMinutes());
        const s = win.pad2(d.getSeconds());
        if (Prefs.clock24h)
            return Prefs.clockSeconds ? (win.pad2(h24) + ":" + m + ":" + s) : (win.pad2(h24) + ":" + m);
        const h12 = h24 % 12 === 0 ? 12 : h24 % 12;
        const ampm = h24 >= 12 ? "PM" : "AM";
        return (Prefs.clockSeconds ? (win.pad2(h12) + ":" + m + ":" + s) : (win.pad2(h12) + ":" + m)) + " " + ampm;
    }

    function formatDatePreview(dt) {
        const d = dt || new Date();
        const days = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
        const months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
        if (Prefs.clockDateFormat === "d_mmm")
            return d.getDate() + " " + months[d.getMonth()];
        if (Prefs.clockDateFormat === "dmy")
            return win.pad2(d.getDate()) + "/" + win.pad2(d.getMonth() + 1) + "/" + d.getFullYear();
        return days[d.getDay()] + " " + win.pad2(d.getDate()) + "/" + win.pad2(d.getMonth() + 1);
    }

    function _syncClockPreviewPrecision() {
        ClockService.setSecondPrecision("hub-widgets", win.open && win.page === "widgets" && Prefs.clockSeconds);
    }

    function colorToHex(col) {
        const c = Qt.color(col);
        const h = (v) => {
            const n = Math.max(0, Math.min(255, Math.round(v * 255)));
            return (n < 16 ? "0" : "") + n.toString(16).toUpperCase();
        };
        return "#" + h(c.r) + h(c.g) + h(c.b);
    }

    function copyPaletteToken(tokenId, col) {
        const hex = win.colorToHex(col);
        Quickshell.execDetached([
            "sh", "-c",
            "printf '%s' \"$1\" | wl-copy >/dev/null 2>&1",
            "arzon-copy-hex", hex
        ]);
        win.copiedTokenId = String(tokenId || "");
        copiedTokenTimer.restart();
    }

    function previewWsGlyph(idx) {
        const st = Prefs.barWorkspaceStyle || "numbers";
        if (st === "kanji")
            return ["一", "二", "三", "四"][idx] || String(idx + 1);
        if (st === "roman")
            return ["I", "II", "III", "IV"][idx] || String(idx + 1);
        if (st === "icons")
            return ["", "󰈹", "󰨞", "󰎈"][idx] || "󰣆";
        return String(idx + 1);
    }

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

    function reloadKeybinds() {
        KeybindsService.refresh();
    }

    readonly property var filteredKeybinds: KeybindsService.filterFlat(win.keybindFilter, win.keybindCategory)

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
                KdeConnectService.refresh(false);
                win.runHealthCheck();
                lastUpdateView.reload();
                if (!win.updateTargetsLoaded)
                    win.refreshUpdateTargets();
            } else if (win.page === "capture") {
                win.refreshRecentCaptures();
            } else if (win.page === "keybinds") {
                KeybindsService.ensureLoaded();
            }
            win._syncClockPreviewPrecision();
        } else {
            openTimer.stop();
            dockSlotsEditor.cancelDrag();
            ccLayoutEditor.cancelDrag();
            win._revealed = false;
            win._syncClockPreviewPrecision();
            if (win._shown) {
                if (win.reducedMotion)
                    win._shown = false;
                else
                    closeTimer.restart();
            }
        }
    }

    Connections {
        target: Prefs
        function onClockSecondsChanged() {
            win._syncClockPreviewPrecision();
        }
    }

    Component.onCompleted: {
        if (win.open)
            win._syncOpenState();
    }

    Component.onDestruction: {
        ClockService.setSecondPrecision("hub-widgets", false);
        openTimer.stop();
        closeTimer.stop();
        captureFeedbackTimer.stop();
        snapshotFeedbackTimer.stop();
        copiedTokenTimer.stop();
        if (healthProc.running)
            healthProc.running = false;
        if (updateTargetsProc.running)
            updateTargetsProc.running = false;
        if (recentCapturesProc.running)
            recentCapturesProc.running = false;
        if (fontListProc.running)
            fontListProc.running = false;
    }

    onOpenChanged: win._syncOpenState()

    onPageChanged: {
        dockSlotsEditor.cancelDrag();
        ccLayoutEditor.cancelDrag();
        win._syncClockPreviewPrecision();
        if (!win.open)
            return;
        contentFlick.contentY = 0;
        if (win.page === "appearance") {
            win.loadFonts(false);
        } else if (win.page === "devices") {
            HardwareService.refreshControl();
            KdeConnectService.refresh(false);
            win.runHealthCheck();
            lastUpdateView.reload();
            if (!win.updateTargetsLoaded)
                win.refreshUpdateTargets();
        } else if (win.page === "capture") {
            win.refreshRecentCaptures();
        } else if (win.page === "keybinds") {
            KeybindsService.ensureLoaded();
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

    function _parseLastUpdate(rawText) {
        const raw = String(rawText || "").trim();
        if (!raw) {
            win.lastUpdateText = "Never";
            win.lastUpdateSummary = "";
            win.lastUpdateStatus = "";
            return;
        }
        try {
            const obj = JSON.parse(raw);
            const ts = String(obj.timestamp || "").trim();
            const mode = String(obj.mode || "").trim();
            const st = String(obj.status || "").trim();
            win.lastUpdateStatus = st;
            win.lastUpdateSummary = String(obj.summary || "").trim();
            if (ts !== "") {
                const modeLbl = mode === "system" ? "Full System" : (mode === "apps" ? "Apps" : mode);
                win.lastUpdateText = modeLbl !== "" ? (ts + " · " + modeLbl) : ts;
            } else {
                win.lastUpdateText = "Never";
            }
        } catch (e) {
            win.lastUpdateText = "Never";
            win.lastUpdateSummary = "";
            win.lastUpdateStatus = "";
        }
    }

    function refreshUpdateTargets() {
        if (updateTargetsProc.running)
            return;
        updateTargetsProc.running = true;
    }

    function launchUpdater(mode) {
        const m = (mode === "system") ? "system" : "apps";
        Quickshell.execDetached([
            "alacritty",
            "--class", "ArzonUpdater",
            "-T", "Arzon Updater",
            "-e", win.updaterScript, m
        ]);
    }

    // Kernel inotify watcher on ~/.local/state/arzon/last-update.json (0% CPU in idle)
    FileView {
        id: lastUpdateView
        path: win.lastUpdatePath
        watchChanges: true
        printErrors: false
        onLoaded: win._parseLastUpdate(lastUpdateView.text())
        onFileChanged: {
            lastUpdateView.reload();
            win.refreshUpdateTargets();
        }
        onLoadFailed: win._parseLastUpdate("")
    }

    // On-demand one-shot detector for installed Nix apps, Mod Managers & Flatpaks (zero polling)
    Process {
        id: updateTargetsProc
        command: [
            "sh", "-c",
            "vesk_ver='Missing'; vesk_ok='0'; " +
            "if command -v vesktop >/dev/null 2>&1; then " +
            "  vesk_ok='1'; " +
            "  v=$(readlink -f \"$(command -v vesktop)\" 2>/dev/null | sed -n 's|.*/[a-z0-9]\\{32\\}-vesktop-\\([^/]*\\)/.*|\\1|p'); " +
            "  vesk_ver=\"${v:-Installed}\"; " +
            "fi; " +
            "dmm_ver='Missing'; dmm_ok='0'; " +
            "if command -v deadlock-mod-manager >/dev/null 2>&1; then " +
            "  dmm_ok='1'; " +
            "  v=$(readlink -f \"$(command -v deadlock-mod-manager)\" 2>/dev/null | sed -n 's|.*/[a-z0-9]\\{32\\}-deadlock-mod-manager-\\([^/]*\\)/.*|\\1|p'); " +
            "  dmm_ver=\"${v:-Installed}\"; " +
            "fi; " +
            "fp_cnt=0; fp_ok='0'; fp_det='Not installed'; " +
            "if command -v flatpak >/dev/null 2>&1; then " +
            "  fp_cnt=$(flatpak list --app --columns=application 2>/dev/null | sed '/^$/d' | wc -l || echo 0); " +
            "  fp_ok='1'; " +
            "  fp_det=\"${fp_cnt} user app$([ \"$fp_cnt\" -eq 1 ] && echo '' || echo 's')\"; " +
            "fi; " +
            "jq -cn " +
            "  --arg vv \"$vesk_ver\" --argjson vo \"$vesk_ok\" " +
            "  --arg dv \"$dmm_ver\" --argjson do \"$dmm_ok\" " +
            "  --arg fd \"$fp_det\" --argjson fo \"$fp_ok\" " +
            "  '[{name:\"Nix Apps · Vesktop\",detail:$vv,ok:($vo==1)},{name:\"Deadlock Mod Mgr\",detail:$dv,ok:($do==1)},{name:\"Flatpak Apps\",detail:$fd,ok:($fo==1)}]'"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                win.updateTargetsLoaded = true;
                const raw = text.trim();
                if (!raw)
                    return;
                try {
                    const arr = JSON.parse(raw);
                    if (Array.isArray(arr))
                        win.updateTargets = arr;
                } catch (e) {
                }
            }
        }
    }

    Timer {
        id: copiedTokenTimer
        interval: 1200
        repeat: false
        onTriggered: win.copiedTokenId = ""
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
                const isSymbolOrIconFont = (name) => {
                    const low = String(name || "").toLowerCase();
                    return /(font\s*awesome|7\s*brands|7\s*free|symbols\s*nerd|\bsymbols?\b|emoji|icomoon|^feather$|^material$|material-design-iconic|^waffle$|dingbat|wingding|webding|weather\s*icons|codicon|devicons|octicons|powerline|dejavu\s*math|^unifont$)/i.test(low);
                };
                const parseLines = (chunk, filterIcons) => {
                    const out = [];
                    const seen = {};
                    const lines = String(chunk || "").split(/\r?\n/);
                    for (let i = 0; i < lines.length; i++) {
                        const s = lines[i].trim();
                        if (!s)
                            continue;
                        if (filterIcons && isSymbolOrIconFont(s))
                            continue;
                        const k = s.toLowerCase();
                        if (!seen[k]) {
                            seen[k] = true;
                            out.push(s);
                        }
                    }
                    return out;
                };
                win.uiFontList = parseLines(parts[0], true);
                win.monoFontList = parts.length > 1 ? parseLines(parts[1], true) : [];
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

    component ModuleChip: Rectangle {
        id: mchip
        property string icon: ""
        property string label: ""
        property bool active: false
        signal toggled()

        implicitHeight: 38
        Layout.fillWidth: true
        radius: Theme.radiusSm
        color: mchip.active
            ? Theme.alpha(Theme.accentTint, 0.72)
            : (mchipMa.containsMouse ? Theme.bgHover : Theme.alpha(Theme.surfaceLow, 0.78))
        border.width: 1
        border.color: mchip.active
            ? Theme.accentBorder
            : (mchipMa.containsMouse ? Theme.alpha(Theme.accentBorder, 0.55) : Theme.borderSoft)
        scale: mchipMa.pressed ? 0.97 : 1.0

        Behavior on color { ColorAnimation { duration: win.reducedMotion ? 0 : Theme.animFast } }
        Behavior on border.color { ColorAnimation { duration: win.reducedMotion ? 0 : Theme.animFast } }
        Behavior on scale { enabled: !win.reducedMotion; Anim { type: Anim.Jiggle } }

        Row {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            spacing: 8

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 24
                height: 24
                radius: 7
                color: mchip.active ? Theme.accent : Theme.alpha(Theme.surfaceHighest, 0.65)

                Behavior on color { ColorAnimation { duration: win.reducedMotion ? 0 : Theme.animFast } }

                Icon {
                    anchors.centerIn: parent
                    text: mchip.icon
                    size: 13
                    color: mchip.active ? Theme.fgAccent : Theme.subtext
                }
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(40, parent.width - 54)
                text: mchip.label
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fs(12)
                font.weight: mchip.active ? Font.Bold : Font.Medium
                color: mchip.active ? Theme.accent : Theme.text
                elide: Text.ElideRight
            }

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 7
                height: 7
                radius: 4
                color: mchip.active ? Theme.accent : Theme.alpha(Theme.outline, 0.45)
            }
        }

        MouseArea {
            id: mchipMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: mchip.toggled()
        }
    }

    component RowDivider: Rectangle {
        width: parent.width
        height: 1
        color: Theme.alpha(Theme.borderSoft, 0.36)
    }

    component CollapsibleHeader: Item {
        id: chead
        property string icon: ""
        property string title: ""
        property string summary: ""
        property bool expanded: false
        property bool topDivider: true
        signal toggled()

        width: parent.width
        height: topDivider ? 48 : 40

        Rectangle {
            visible: chead.topDivider
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 1
            color: Theme.alpha(Theme.borderSoft, 0.38)
        }

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.topMargin: chead.topDivider ? 6 : 0
            anchors.bottom: parent.bottom
            radius: Theme.radiusSm
            color: cheadMa.containsMouse
                ? Theme.alpha(Theme.accentTint, 0.44)
                : (chead.expanded ? Theme.alpha(Theme.surfaceHigh, 0.40) : "transparent")
            border.width: 1
            border.color: cheadMa.containsMouse
                ? Theme.alpha(Theme.accentBorder, 0.72)
                : (chead.expanded ? Theme.alpha(Theme.borderSoft, 0.55) : "transparent")

            Behavior on color { ColorAnimation { duration: win.reducedMotion ? 0 : Theme.animFast } }
            Behavior on border.color { ColorAnimation { duration: win.reducedMotion ? 0 : Theme.animFast } }

            Row {
                anchors.left: parent.left
                anchors.leftMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                Icon {
                    visible: chead.icon !== ""
                    anchors.verticalCenter: parent.verticalCenter
                    text: chead.icon
                    size: 14
                    color: (chead.expanded || cheadMa.containsMouse) ? Theme.accent : Theme.subtext
                    Behavior on color { ColorAnimation { duration: win.reducedMotion ? 0 : Theme.animFast } }
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: chead.title
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fs(12)
                    font.weight: Font.DemiBold
                    color: Theme.text
                }
            }

            Row {
                anchors.right: parent.right
                anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10

                Text {
                    visible: chead.summary !== ""
                    anchors.verticalCenter: parent.verticalCenter
                    text: chead.summary
                    font.family: Theme.fontMono
                    font.pixelSize: Theme.fs(10)
                    color: (chead.expanded || cheadMa.containsMouse) ? Theme.accent : Theme.subtext
                    elide: Text.ElideRight
                    Behavior on color { ColorAnimation { duration: win.reducedMotion ? 0 : Theme.animFast } }
                }

                // Prominent 28x28 circular tonal accent chevron button (rotates 90° smoothly when expanded)
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 28
                    height: 28
                    radius: 14
                    color: chead.expanded
                        ? Theme.accent
                        : (cheadMa.containsMouse ? Theme.alpha(Theme.accent, 0.28) : Theme.accentTint)
                    border.width: 1
                    border.color: chead.expanded ? Theme.accent : Theme.accentBorder

                    Behavior on color { ColorAnimation { duration: win.reducedMotion ? 0 : Theme.animFast } }
                    Behavior on border.color { ColorAnimation { duration: win.reducedMotion ? 0 : Theme.animFast } }

                    Icon {
                        anchors.centerIn: parent
                        text: "󰅂"
                        size: 15
                        color: chead.expanded ? Theme.fgAccent : Theme.accent
                        rotation: chead.expanded ? 90 : 0

                        Behavior on rotation {
                            enabled: !win.reducedMotion
                            NumberAnimation { duration: Theme.durFastEffects; easing.type: Easing.OutCubic }
                        }
                        Behavior on color { ColorAnimation { duration: win.reducedMotion ? 0 : Theme.animFast } }
                    }
                }
            }

            MouseArea {
                id: cheadMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: chead.toggled()
            }
        }
    }

    component ToggleRow: Item {
        id: trow
        property string title: ""
        property string desc: ""
        property string prefKey: ""
        property bool checked: false
        property bool divider: false
        signal toggled()

        width: parent.width
        height: Math.max(32, labelCol.implicitHeight) + (trow.divider ? 10 : 0)

        Rectangle {
            visible: trow.divider
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 1
            color: Theme.alpha(Theme.borderSoft, 0.36)
        }

        Item {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.topMargin: trow.divider ? 10 : 0
            anchors.bottom: parent.bottom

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
                                        const q = text.trim().toLowerCase();
                                        if (win.filteredNav.length > 0 && win.filteredNav.every((x) => x.id !== win.page))
                                            win.page = win.filteredNav[0].id;
                                        if (q !== "") {
                                            if (q.indexOf("font") !== -1 || q.indexOf("mono") !== -1 || q.indexOf("typeface") !== -1 || q.indexOf("typography") !== -1)
                                                win.fontsExpanded = true;
                                            if (q.indexOf("morph") !== -1 || q.indexOf("playground") !== -1 || q.indexOf("test") !== -1)
                                                win.motionLabExpanded = true;
                                            if (q.indexOf("slot") !== -1 || q.indexOf("steam") !== -1 || q.indexOf("vesktop") !== -1 || q.indexOf("alacritty") !== -1)
                                                win.dockSlotsExpanded = true;
                                            if (q.indexOf("control center") !== -1 || q.indexOf("tile") !== -1 || q.indexOf("reorder") !== -1)
                                                win.ccLayoutExpanded = true;
                                            if (q.indexOf("sound") !== -1 || q.indexOf("caps") !== -1 || q.indexOf("mic") !== -1 || q.indexOf("shot") !== -1 || q.indexOf("bluetooth") !== -1 || q.indexOf("tone") !== -1 || q.indexOf("chime") !== -1)
                                                win.soundEventsExpanded = true;
                                            if (q.indexOf("health") !== -1 || q.indexOf("doctor") !== -1 || q.indexOf("check") !== -1 || q.indexOf("daemon") !== -1 || q.indexOf("snapshot") !== -1 || q.indexOf("maintenance") !== -1 || q.indexOf("reset") !== -1) {
                                                win.healthCheckExpanded = true;
                                                if (!win.healthChecks || win.healthChecks.length === 0)
                                                    win.runHealthCheck();
                                            }
                                        }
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

                                // Single gliding tonal active tab highlight pill
                                Rectangle {
                                    id: activeNavPill
                                    readonly property Item activeWrap: (navFlick.activeNavIdx >= 0 && navRepeater.count > navFlick.activeNavIdx)
                                        ? navRepeater.itemAt(navFlick.activeNavIdx) : null
                                    visible: activeWrap !== null
                                    x: 0
                                    y: activeWrap ? (activeWrap.y + activeWrap.btnOffsetY) : 0
                                    width: parent.width
                                    height: 38
                                    radius: Theme.radiusPill
                                    color: Theme.alpha(Theme.accentTint, 0.85)
                                    border.width: win.kbNavActive ? 2 : 1
                                    border.color: win.kbNavActive ? Theme.accent : Theme.alpha(Theme.accentBorder, 0.65)
                                    z: 0

                                    Behavior on y {
                                        enabled: !win.reducedMotion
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
                                                leftPadding: 10
                                                text: navWrap.modelData.group
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 10
                                                font.weight: Font.Bold
                                                color: Theme.inkFaint
                                            }

                                            Rectangle {
                                                id: navBtn
                                                width: parent.width
                                                height: 38
                                                radius: Theme.radiusPill
                                                color: (!navWrap.isActive && navMa.containsMouse) ? Theme.alpha(Theme.surfaceHigh, 0.55) : "transparent"
                                                scale: navMa.pressed ? 0.98 : 1.0

                                                Behavior on color { ColorAnimation { duration: win.reducedMotion ? 0 : Theme.animFast } }
                                                Behavior on scale { enabled: !win.reducedMotion; Anim { type: Anim.Jiggle } }

                                                Row {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 8
                                                    anchors.rightMargin: 10
                                                    spacing: 10

                                                    Rectangle {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        width: 24
                                                        height: 24
                                                        radius: 12
                                                        color: navWrap.isActive
                                                            ? Theme.accent
                                                            : (navMa.containsMouse ? Theme.alpha(Theme.surfaceHighest, 0.85) : Theme.alpha(Theme.surfaceContainer, 0.85))

                                                        Behavior on color { ColorAnimation { duration: win.reducedMotion ? 0 : Theme.animFast } }

                                                        Icon {
                                                            anchors.centerIn: parent
                                                            text: navWrap.modelData.icon
                                                            size: 13
                                                            color: navWrap.isActive ? Theme.fgAccent : Theme.subtext
                                                            Behavior on color { ColorAnimation { duration: win.reducedMotion ? 0 : Theme.animFast } }
                                                        }
                                                    }

                                                    Text {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        width: parent.width - 36
                                                        text: navWrap.modelData.label
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: Theme.fs(12)
                                                        font.weight: navWrap.isActive ? Font.Bold : Font.Medium
                                                        color: navWrap.isActive ? Theme.accent : Theme.text
                                                        elide: Text.ElideRight
                                                        Behavior on color { ColorAnimation { duration: win.reducedMotion ? 0 : Theme.animFast } }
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
                    interactive: !dockSlotsEditor.dragging && !ccLayoutEditor.dragging
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    Connections {
                        target: win
                        function onPageChanged() {
                            contentFlick.contentY = 0;
                            if (win.open && !win.reducedMotion)
                                hubTabAnim.restart();
                            else {
                                hubTabAnim.stop();
                                contentWrap.y = 18;
                                contentWrap.opacity = 1.0;
                            }
                        }
                    }

                    ParallelAnimation {
                        id: hubTabAnim
                        NumberAnimation {
                            target: contentWrap
                            property: "y"
                            from: 28
                            to: 18
                            duration: Theme.durFastSpatial
                            easing.type: Easing.OutCubic
                        }
                        NumberAnimation {
                            target: contentWrap
                            property: "opacity"
                            from: 0.0
                            to: 1.0
                            duration: Theme.durFastEffects
                            easing.type: Easing.OutCubic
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
                                subtitle: "Material 3 palette, wallpaper hero, window glass, lock screen & typography"
                            }

                            // Card 1: Hero Wallpaper & Material 3 Palette Banner + Color Scheme
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 12

                                    // Hero Wallpaper Banner (4 rounded corners) + 5 Dark Tonal Palette Chips
                                    Column {
                                        width: parent.width
                                        spacing: 10

                                        Rectangle {
                                            id: heroWallpaperBanner
                                            width: parent.width
                                            height: 142
                                            radius: 14
                                            color: Theme.surfaceLow
                                            border.width: 1
                                            border.color: Theme.alpha(Theme.accentBorder, 0.72)
                                            clip: true

                                            RoundedArt {
                                                anchors.fill: parent
                                                anchors.margins: 1
                                                radius: 13
                                                borderWidth: 0
                                                color: Theme.surfaceLow
                                                cacheImage: false
                                                fallbackIcon: "󰸉"
                                                iconSize: 28
                                                maxSourceWidth: 760
                                                maxSourceHeight: 320
                                                source: (win.open && win.page === "appearance" && WallpaperService.activePath !== "")
                                                    ? ("file://" + WallpaperService.activePath) : ""
                                            }

                                            // Subtle top-right scrim only for button legibility over bright wallpapers
                                            Rectangle {
                                                anchors.top: parent.top
                                                anchors.right: parent.right
                                                anchors.margins: 1
                                                width: Math.min(parent.width - 2, Math.ceil(heroActionsWrap.width) + 64)
                                                height: 64
                                                topRightRadius: 13
                                                gradient: Gradient {
                                                    GradientStop { position: 0.0; color: Theme.alpha(Theme.scrim, 0.44) }
                                                    GradientStop { position: 1.0; color: Theme.alpha(Theme.scrim, 0.0) }
                                                }
                                            }

                                            // Top-right action pill (natural implicitWidth — never truncates labels)
                                            Rectangle {
                                                id: heroActionsWrap
                                                anchors.top: parent.top
                                                anchors.right: parent.right
                                                anchors.margins: 10
                                                width: Math.ceil(heroActionsRow.implicitWidth) + 10
                                                height: 36
                                                radius: Theme.radiusPill
                                                color: Theme.alpha(Theme.surface, 0.76)
                                                border.width: 1
                                                border.color: Theme.alpha(Theme.text, 0.16)

                                                Row {
                                                    id: heroActionsRow
                                                    anchors.centerIn: parent
                                                    spacing: 6

                                                    Chip {
                                                        icon: "󰸉"
                                                        label: "Wallpaper Picker"
                                                        active: true
                                                        chipHeight: 28
                                                        padX: 11
                                                        fontSize: 11
                                                        onClicked: {
                                                            win.open = false;
                                                            win.openDrawer("wallpapers");
                                                        }
                                                    }

                                                    Chip {
                                                        icon: "󰑐"
                                                        label: ThemeBridge.busy ? "Syncing..." : "Re-sync"
                                                        chipHeight: 28
                                                        padX: 11
                                                        fontSize: 11
                                                        onClicked: ThemeBridge.syncCurrent()
                                                    }
                                                }
                                            }
                                        }

                                        // 5 Compact Dark Tonal Palette Chips (click any chip to copy #HEX)
                                        RowLayout {
                                            id: heroColorStrip
                                            width: parent.width
                                            spacing: 8

                                            Repeater {
                                                model: [
                                                    { id: "bg",  lbl: "Bg",  c: Theme.surface },
                                                    { id: "pri", lbl: "Pri", c: Theme.primary },
                                                    { id: "sec", lbl: "Sec", c: Theme.secondary },
                                                    { id: "ter", lbl: "Ter", c: Theme.tertiary },
                                                    { id: "err", lbl: "Err", c: Theme.error }
                                                ]

                                                Rectangle {
                                                    id: swatchBlock
                                                    required property var modelData
                                                    readonly property bool isCopied: win.copiedTokenId === modelData.id

                                                    Layout.fillWidth: true
                                                    Layout.minimumWidth: 0
                                                    implicitHeight: 38
                                                    radius: 10
                                                    color: swatchMa.pressed
                                                        ? Theme.alpha(Theme.surfaceHighest, 0.85)
                                                        : (swatchMa.containsMouse
                                                            ? Theme.mix(Theme.surfaceHigh, modelData.c, 0.14)
                                                            : Theme.alpha(Theme.surfaceLow, 0.90))
                                                    border.width: 1
                                                    border.color: swatchBlock.isCopied
                                                        ? modelData.c
                                                        : (swatchMa.containsMouse
                                                            ? Theme.alpha(modelData.c, 0.72)
                                                            : Theme.alpha(Theme.borderSoft, 0.85))
                                                    scale: swatchMa.pressed ? 0.98 : 1.0

                                                    Behavior on color { ColorAnimation { duration: win.reducedMotion ? 0 : Theme.animFast } }
                                                    Behavior on border.color { ColorAnimation { duration: win.reducedMotion ? 0 : Theme.animFast } }
                                                    Behavior on scale { enabled: !win.reducedMotion; Anim { type: Anim.Jiggle } }

                                                    Row {
                                                        anchors.fill: parent
                                                        anchors.leftMargin: 9
                                                        anchors.rightMargin: 8
                                                        spacing: 8

                                                        Rectangle {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            width: 14
                                                            height: 14
                                                            radius: 5
                                                            color: swatchBlock.modelData.c
                                                            border.width: 1
                                                            border.color: Theme.alpha(Theme.text, 0.24)
                                                        }

                                                        Column {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            width: Math.max(24, parent.width - 22)
                                                            spacing: 0

                                                            Text {
                                                                width: parent.width
                                                                text: swatchBlock.isCopied ? "Copied" : swatchBlock.modelData.lbl
                                                                font.family: Theme.fontFamily
                                                                font.pixelSize: Theme.fs(11)
                                                                font.weight: Font.Bold
                                                                color: swatchBlock.isCopied ? Theme.accent : Theme.text
                                                                elide: Text.ElideRight
                                                            }

                                                            Text {
                                                                width: parent.width
                                                                text: win.colorToHex(swatchBlock.modelData.c)
                                                                font.family: Theme.fontMono
                                                                font.pixelSize: 9
                                                                color: Theme.subtext
                                                                elide: Text.ElideRight
                                                            }
                                                        }
                                                    }

                                                    MouseArea {
                                                        id: swatchMa
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: win.copyPaletteToken(swatchBlock.modelData.id, swatchBlock.modelData.c)
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // Color Scheme Mode: Wallpaper Dynamic vs Fixed Scheme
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

                                    // Curated Fixed Color Presets — shown strictly when Fixed Scheme is active
                                    Flow {
                                        visible: Prefs.colorMode === "preset"
                                        width: parent.width
                                        spacing: 8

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
                                                    enabled: !win.reducedMotion
                                                    NumberAnimation {
                                                        duration: Math.round(140 * Theme.animScale)
                                                        easing.type: Easing.OutCubic
                                                    }
                                                }
                                                Behavior on border.color { ColorAnimation { duration: win.reducedMotion ? 0 : 140 } }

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

                                    // Carousel visual style: Skewed Slices vs Classic Cards
                                    Column {
                                        width: parent.width
                                        spacing: 6

                                        Row {
                                            width: parent.width
                                            spacing: 8

                                            Text {
                                                text: "Carousel Style"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: Theme.fs(12)
                                                font.weight: Font.DemiBold
                                                color: Theme.text
                                            }

                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: Prefs.wallpaperCarouselStyle === "slices"
                                                    ? "Expanding parallelogram slices"
                                                    : "Classic rounded cards"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: Theme.fs(11)
                                                color: Theme.subtext
                                            }
                                        }

                                        Tabs {
                                            width: parent.width
                                            height: 30
                                            currentId: Prefs.wallpaperCarouselStyle
                                            tabs: [
                                                { id: "slices", label: "Skewed Slices" },
                                                { id: "cards",  label: "Classic Cards" }
                                            ]
                                            onSelected: (cs) => Prefs.set("wallpaperCarouselStyle", cs)
                                        }
                                    }

                                    ToggleRow {
                                        divider: true
                                        title: "Live-Apply on Wallpaper Browse"
                                        desc: "Previews wallpapers automatically while navigating the picker (480ms debounce)"
                                        prefKey: "wallpaperLiveReload"
                                        checked: Prefs.wallpaperLiveReload
                                        onToggled: Prefs.set("wallpaperLiveReload", !Prefs.wallpaperLiveReload)
                                    }
                                }
                            }

                            // Card 2: Window & Glass Style (Live Interactive Glass Preview + 2-column geometry grid)
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 12

                                    SectionTitle { icon: "󰖯"; title: "WINDOW & GLASS STYLE" }

                                    // Live Window & Glass Preview reflecting transparency, radius, border & gaps
                                    Rectangle {
                                        id: glassPreviewBox
                                        width: parent.width
                                        height: 112
                                        radius: Theme.radiusSm
                                        color: Theme.surfaceLow
                                        border.width: 1
                                        border.color: Theme.borderSoft
                                        clip: true

                                        Rectangle {
                                            anchors.fill: parent
                                            gradient: Gradient {
                                                orientation: Gradient.Horizontal
                                                GradientStop { position: 0.0; color: Theme.alpha(Theme.primary, 0.34) }
                                                GradientStop { position: 0.5; color: Theme.alpha(Theme.secondary, 0.24) }
                                                GradientStop { position: 1.0; color: Theme.alpha(Theme.tertiary, 0.34) }
                                            }
                                        }

                                        Rectangle {
                                            x: 24
                                            y: -16
                                            width: 96
                                            height: 96
                                            radius: 48
                                            color: Theme.alpha(Theme.primary, 0.28)
                                        }
                                        Rectangle {
                                            anchors.right: parent.right
                                            anchors.bottom: parent.bottom
                                            anchors.rightMargin: 28
                                            anchors.bottomMargin: -22
                                            width: 110
                                            height: 110
                                            radius: 55
                                            color: Theme.alpha(Theme.tertiary, 0.26)
                                        }

                                        readonly property int previewPad: Math.max(6, Math.min(22, Math.round(Prefs.hyprGapsOut * 0.55)))
                                        readonly property int previewGap: Math.max(2, Math.min(18, Math.round(Prefs.hyprGapsIn * 0.75)))
                                        readonly property int previewRad: Math.max(0, Math.min(18, Math.round(Prefs.cornerRadius * 0.85)))
                                        readonly property int previewBorder: Math.max(0, Math.min(4, Prefs.hyprBorderSize))

                                        Row {
                                            anchors.fill: parent
                                            anchors.margins: glassPreviewBox.previewPad
                                            spacing: glassPreviewBox.previewGap

                                            readonly property int leftW: Math.max(80, Math.round((width - spacing) * 0.58))
                                            readonly property int rightW: Math.max(60, width - spacing - leftW)

                                            Rectangle {
                                                width: parent.leftW
                                                height: parent.height
                                                radius: glassPreviewBox.previewRad
                                                color: Theme.bg
                                                border.width: glassPreviewBox.previewBorder
                                                border.color: Theme.accent
                                                clip: true

                                                Row {
                                                    anchors.top: parent.top
                                                    anchors.left: parent.left
                                                    anchors.margins: 8
                                                    spacing: 5
                                                    Rectangle { width: 7; height: 7; radius: 4; color: Theme.error }
                                                    Rectangle { width: 7; height: 7; radius: 4; color: Theme.warning }
                                                    Rectangle { width: 7; height: 7; radius: 4; color: Theme.success }
                                                }

                                                Text {
                                                    anchors.top: parent.top
                                                    anchors.right: parent.right
                                                    anchors.margins: 7
                                                    text: Math.round(Prefs.blurAmount * 100) + "% glass · " + Prefs.cornerRadius + "px"
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 9
                                                    font.weight: Font.Bold
                                                    color: Theme.accent
                                                }

                                                Column {
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.bottom: parent.bottom
                                                    anchors.margins: 9
                                                    spacing: 5
                                                    Rectangle { width: Math.round(parent.width * 0.54); height: 6; radius: 3; color: Theme.alpha(Theme.text, 0.55) }
                                                    Rectangle { width: Math.round(parent.width * 0.82); height: 5; radius: 3; color: Theme.alpha(Theme.subtext, 0.35) }
                                                }
                                            }

                                            Rectangle {
                                                width: parent.rightW
                                                height: parent.height
                                                radius: glassPreviewBox.previewRad
                                                color: Theme.alpha(Theme.surfaceContainer, Math.max(0.55, Theme.glassAlpha - 0.04))
                                                border.width: glassPreviewBox.previewBorder
                                                border.color: Theme.borderSoft
                                                clip: true

                                                Text {
                                                    anchors.centerIn: parent
                                                    text: Prefs.hyprGapsIn + " / " + Prefs.hyprGapsOut + "px\n" + Prefs.hyprBorderSize + "px border"
                                                    horizontalAlignment: Text.AlignHCenter
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 9
                                                    color: Theme.subtext
                                                }
                                            }
                                        }
                                    }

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

                            // Card 3: Lock Screen (moved from Motion & Launcher)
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
                                            icon: "󰌾"
                                            title: "LOCK SCREEN"
                                        }

                                        Chip {
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            icon: "󰌾"
                                            label: "Test Lock Screen"
                                            active: true
                                            chipHeight: 24
                                            padX: 10
                                            fontSize: 11
                                            onClicked: {
                                                win.open = false;
                                                win.testLockScreen();
                                            }
                                        }
                                    }

                                    SliderRow {
                                        title: "Lock Screen Blur & Dim"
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
                                        divider: true
                                        title: "Show Media Pill on Lock Screen"
                                        desc: "Displays active Now Playing controls below the password card"
                                        prefKey: "lockShowMedia"
                                        checked: Prefs.lockShowMedia
                                        onToggled: Prefs.set("lockShowMedia", !Prefs.lockShowMedia)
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

                                    // Live Preview Strip (clean soft surface without heavy inner border)
                                    Rectangle {
                                        width: parent.width
                                        implicitHeight: typoPreviewCol.implicitHeight + 20
                                        height: implicitHeight
                                        radius: Theme.radiusSm
                                        color: Theme.alpha(Theme.surfaceLow, 0.65)

                                        Column {
                                            id: typoPreviewCol
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            anchors.margins: 12
                                            spacing: 6

                                            Text {
                                                width: parent.width
                                                text: "The quick brown fox jumps over the lazy dog"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: Theme.fs(15)
                                                font.weight: Font.Bold
                                                color: Theme.text
                                                elide: Text.ElideRight
                                            }

                                            Item {
                                                width: parent.width
                                                height: Math.max(20, monoSampleTxt.implicitHeight)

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
                                            height: 24

                                            Text {
                                                anchors.left: parent.left
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "Font Size Offset"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: Theme.fs(13)
                                                font.weight: Font.DemiBold
                                                color: Theme.text
                                            }

                                            Chip {
                                                anchors.right: parent.right
                                                anchors.verticalCenter: parent.verticalCenter
                                                visible: Prefs.fontSizeOffset !== 0
                                                icon: "󰑐"
                                                iconSize: 12
                                                chipHeight: 24
                                                padX: 6
                                                onClicked: Prefs.set("fontSizeOffset", 0)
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

                                    // Collapsible 2-Column Searchable Font Pickers (collapsed by default)
                                    CollapsibleHeader {
                                        icon: "󰛖"
                                        title: "Font Families"
                                        summary: (Prefs.uiFont !== "" ? Prefs.uiFont : "Default UI") + " · " + (Prefs.monoFont !== "" ? Prefs.monoFont : "Default Mono")
                                        expanded: win.fontsExpanded
                                        onToggled: win.fontsExpanded = !win.fontsExpanded
                                    }

                                    // 2-Column Searchable Font Pickers (UI Font | Monospace Font)
                                    Row {
                                        visible: win.fontsExpanded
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
                                subtitle: "180Hz spatial animation tuning, launcher, dock slots & workspace overview"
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

                                    // 2-column motion tuning sliders
                                    GridLayout {
                                        width: parent.width
                                        columns: 2
                                        columnSpacing: 16
                                        rowSpacing: 10

                                        Item {
                                            Layout.fillWidth: true
                                            implicitHeight: durSlider.implicitHeight
                                            SliderRow {
                                                id: durSlider
                                                title: "Animation Duration"
                                                desc: "Global timing multiplier"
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
                                        }

                                        Item {
                                            Layout.fillWidth: true
                                            implicitHeight: bounceSlider.implicitHeight
                                            SliderRow {
                                                id: bounceSlider
                                                title: "Jiggle / Bounce"
                                                desc: "~" + Theme.durSpatialSpring + "ms · " + Math.round(Theme.overshootSpatial * 100) / 100 + " overshoot"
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
                                        }
                                    }

                                    // Collapsible Interactive Motion Playground ("Click to Morph")
                                    CollapsibleHeader {
                                        icon: "󱐋"
                                        title: "Motion Playground (Click to Morph)"
                                        summary: Prefs.animSpeed === "off"
                                            ? "Animations Off"
                                            : (Prefs.animDurationScale.toFixed(2) + "x · Bounce " + Math.round(Prefs.animBounce * 100) + "%")
                                        expanded: win.motionLabExpanded
                                        onToggled: win.motionLabExpanded = !win.motionLabExpanded
                                    }

                                    // Interactive Live Motion Tester — animates strictly when Hub is open & Motion tab visible
                                    Rectangle {
                                        id: animPreviewStage
                                        visible: win.motionLabExpanded
                                        width: parent.width
                                        height: 126
                                        radius: Theme.radiusSm
                                        color: Theme.surfaceLow
                                        border.width: 1
                                        border.color: previewMa.containsMouse ? Theme.accentBorder : Theme.borderSoft
                                        clip: true

                                        readonly property bool playgroundLive: win.open && win.page === "motion" && win.motionLabExpanded && !win.reducedMotion
                                        property bool morphed: false

                                        onPlaygroundLiveChanged: {
                                            if (!playgroundLive) {
                                                testReopenTimer.stop();
                                                testResetTimer.stop();
                                                animPreviewStage.morphed = false;
                                            }
                                        }

                                        function triggerTest() {
                                            if (!animPreviewStage.playgroundLive) {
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
                                                if (!animPreviewStage.playgroundLive)
                                                    return;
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
                                            text: "MOTION LAB · " + (win.reducedMotion
                                                ? "REDUCED"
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

                                            Behavior on width { enabled: animPreviewStage.playgroundLive; Anim { type: animPreviewStage.morphed ? Anim.SpatialSpring : Anim.FastEffects; duration: animPreviewStage.morphed ? Theme.durSpatialSpring : Theme.animExit } }
                                            Behavior on height { enabled: animPreviewStage.playgroundLive; Anim { type: animPreviewStage.morphed ? Anim.SpatialSpring : Anim.FastEffects; duration: animPreviewStage.morphed ? Theme.durSpatialSpring : Theme.animExit } }
                                            Behavior on radius { enabled: animPreviewStage.playgroundLive; Anim { type: animPreviewStage.morphed ? Anim.SpatialSpring : Anim.FastEffects; duration: animPreviewStage.morphed ? Theme.durSpatialSpring : Theme.animExit } }
                                            Behavior on anchors.bottomMargin { enabled: animPreviewStage.playgroundLive; Anim { type: animPreviewStage.morphed ? Anim.SpatialSpring : Anim.FastEffects; duration: animPreviewStage.morphed ? Theme.durSpatialSpring : Theme.animExit } }
                                            Behavior on scale { enabled: animPreviewStage.playgroundLive; Anim { type: Anim.Jiggle } }
                                            Behavior on color { enabled: animPreviewStage.playgroundLive; ColorAnimation { duration: Theme.animFast } }

                                            Text {
                                                anchors.centerIn: parent
                                                visible: opacity > 0.01
                                                opacity: animPreviewStage.morphed ? 0.0 : 1.0
                                                text: "Click to morph"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 11
                                                font.weight: Font.Bold
                                                color: Theme.accent
                                                Behavior on opacity { enabled: animPreviewStage.playgroundLive; Anim { type: Anim.FastEffects } }
                                            }

                                            Item {
                                                anchors.fill: parent
                                                opacity: animPreviewStage.morphed ? 1.0 : 0.0
                                                visible: opacity > 0.01
                                                Behavior on opacity { enabled: animPreviewStage.playgroundLive; Anim { type: Anim.FastEffects } }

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
                                                    Rectangle { width: Math.round(parent.width * 0.62); height: 7; radius: 4; color: Theme.alpha(Theme.text, 0.55) }
                                                    Rectangle { width: Math.round(parent.width * 0.86); height: 6; radius: 3; color: Theme.alpha(Theme.subtext, 0.35) }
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

                            // Card 2: Launcher & Dock (unified Launcher Experience + collapsed Dock App Slots)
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
                                            font.pixelSize: Theme.fs(12)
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
                                            font.pixelSize: Theme.fs(12)
                                            font.weight: Font.DemiBold
                                            color: Theme.text
                                        }

                                        Tabs {
                                            width: parent.width
                                            height: 30
                                            currentId: Prefs.dockPillMode
                                            tabs: [
                                                { id: "smart",  label: "Smart (Hover Edge)", icon: "󰈉" },
                                                { id: "always", label: "Always Visible",     icon: "󰈈" }
                                            ]
                                            onSelected: (m) => Prefs.set("dockPillMode", m)
                                        }

                                        ToggleRow {
                                            divider: true
                                            title: "Dock Shortcut Badges (1–9)"
                                            prefKey: "dockShortcutBadges"
                                            checked: Prefs.dockShortcutBadges
                                            onToggled: Prefs.set("dockShortcutBadges", !Prefs.dockShortcutBadges)
                                        }
                                    }

                                    ToggleRow {
                                        divider: true
                                        title: "Open App on Matching Workspace"
                                        desc: "Switch to workspace N before launching an unopened app"
                                        prefKey: "dockLaunchOnWorkspace"
                                        checked: Prefs.dockLaunchOnWorkspace
                                        onToggled: Prefs.set("dockLaunchOnWorkspace", !Prefs.dockLaunchOnWorkspace)
                                    }

                                    // Collapsed-by-default Workspace & Dock App Slots (1–9) accordion
                                    CollapsibleHeader {
                                        icon: "󰀻"
                                        title: "Workspace & Dock App Slots (1–9)"
                                        summary: dockSlotsEditor.activeSlotCount + " / 9 slots"
                                        expanded: win.dockSlotsExpanded
                                        onToggled: win.dockSlotsExpanded = !win.dockSlotsExpanded
                                    }

                                    DockSlotsEditor {
                                        id: dockSlotsEditor
                                        visible: win.dockSlotsExpanded
                                        width: parent.width
                                    }
                                }
                            }

                            // Card 3: Workspace Overview & Backend (moved here from Top Bar)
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
                                            title: "WORKSPACE OVERVIEW"
                                        }

                                        Row {
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: 6

                                            Chip {
                                                visible: !Prefs.isDefault("overviewBackend")
                                                icon: "󰑐"
                                                chipHeight: 24
                                                padX: 7
                                                onClicked: Prefs.resetKey("overviewBackend")
                                            }

                                            Chip {
                                                icon: "󰕰"
                                                label: "Open Overview"
                                                active: true
                                                chipHeight: 24
                                                padX: 10
                                                fontSize: 11
                                                onClicked: {
                                                    win.open = false;
                                                    win.openOverview();
                                                }
                                            }
                                        }
                                    }

                                    Text {
                                        width: parent.width
                                        text: "Controls Super + Shift + Tab and the bar Workspaces pill. Super + Alt + Tab always toggles Hyprspace directly."
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fs(11)
                                        color: Theme.subtext
                                        wrapMode: Text.WordWrap
                                    }

                                    Tabs {
                                        width: parent.width
                                        height: 32
                                        currentId: Prefs.overviewBackend
                                        tabs: [
                                            { id: "quickshell", label: "Quickshell Native", icon: "󰕰" },
                                            { id: "hyprspace",  label: "Hyprspace Plugin",  icon: "󰖯" }
                                        ]
                                        onSelected: (id) => Prefs.set("overviewBackend", id)
                                    }

                                    Row {
                                        width: parent.width
                                        spacing: 8

                                        Icon {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: HyprService.hyprspaceLoaded ? "󰄬" : "󰀦"
                                            size: 13
                                            color: HyprService.hyprspaceLoaded ? Theme.accent : Theme.subtext
                                        }

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: Math.max(40, parent.width - 22)
                                            text: HyprService.hyprspaceLoaded
                                                ? "Hyprspace active · Theme synced (paused in Game Mode)"
                                                : "Hyprspace not loaded · Falling back to Quickshell"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fs(11)
                                            color: HyprService.hyprspaceLoaded ? Theme.inkMuted : Theme.subtext
                                            elide: Text.ElideRight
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
                                subtitle: "Live bar preview, layout geometry, clickable modules & launcher logo"
                            }

                            // Hero Live Visual Bar Preview Card
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 11

                                    SectionTitle {
                                        icon: "󰍹"
                                        title: "LIVE PREVIEW (" + Prefs.barStyle.toUpperCase() + " · " + Prefs.barPosition.toUpperCase() + ")"
                                    }

                                    Rectangle {
                                        width: parent.width
                                        height: 92
                                        radius: Theme.radiusSm
                                        color: Theme.surfaceLow
                                        border.width: 1
                                        border.color: Theme.borderSoft
                                        clip: true

                                        Rectangle {
                                            anchors.fill: parent
                                            gradient: Gradient {
                                                orientation: Gradient.Horizontal
                                                GradientStop { position: 0.0; color: Theme.alpha(Theme.primaryContainer, 0.28) }
                                                GradientStop { position: 0.5; color: Theme.alpha(Theme.surfaceLow, 0.35) }
                                                GradientStop { position: 1.0; color: Theme.alpha(Theme.tertiary, 0.18) }
                                            }
                                        }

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

                                            // Left zone: optional Launcher Logo pill + Workspaces + Active Window
                                            Row {
                                                anchors.left: parent.left
                                                anchors.leftMargin: Prefs.barFull ? 8 : 0
                                                anchors.verticalCenter: parent.verticalCenter
                                                spacing: 5

                                                Rectangle {
                                                    visible: Prefs.showBarLogo
                                                    width: 22
                                                    height: 22
                                                    radius: Prefs.barFull ? 0 : (Prefs.barCapsule ? 8 : 11)
                                                    color: Prefs.barFull ? "transparent" : Theme.pillBg
                                                    border.width: Prefs.barFull ? 0 : 1
                                                    border.color: Theme.accentBorder

                                                    Icon {
                                                        anchors.centerIn: parent
                                                        text: (Prefs.barLogoMode === "image" && Prefs.barLogoImagePath !== "")
                                                            ? "󰋩"
                                                            : (Prefs.barLogoIcon || "")
                                                        size: 11
                                                        color: Theme.accent
                                                    }
                                                }

                                                // Live styled Workspaces pill preview (reflects barWorkspaceStyle, zero 2x2 overview button)
                                                Rectangle {
                                                    width: Math.ceil(previewWsRow.implicitWidth) + 12
                                                    height: 22
                                                    radius: Prefs.barFull ? 0 : (Prefs.barCapsule ? 8 : 11)
                                                    color: Prefs.barFull ? "transparent" : Theme.pillBg
                                                    border.width: Prefs.barFull ? 0 : 1
                                                    border.color: Theme.pillBorder

                                                    Row {
                                                        id: previewWsRow
                                                        anchors.centerIn: parent
                                                        spacing: 4

                                                        Repeater {
                                                            model: 4

                                                            Item {
                                                                required property int index
                                                                readonly property bool isAct: index === 0
                                                                readonly property bool isDots: Prefs.barWorkspaceStyle === "dots"
                                                                readonly property bool isIcons: Prefs.barWorkspaceStyle === "icons"
                                                                width: isDots ? (isAct ? 18 : 8) : (isAct ? 20 : 15)
                                                                height: 16

                                                                Rectangle {
                                                                    visible: parent.isDots
                                                                    anchors.centerIn: parent
                                                                    width: parent.isAct ? 16 : (parent.index === 1 ? 6 : 5)
                                                                    height: parent.isAct ? 6 : width
                                                                    radius: Math.round(height / 2)
                                                                    color: parent.isAct ? Theme.accent : (parent.index === 1 ? Theme.secondary : Theme.alpha(Theme.text, 0.34))
                                                                }

                                                                Rectangle {
                                                                    visible: !parent.isDots && parent.isAct
                                                                    anchors.fill: parent
                                                                    radius: 8
                                                                    color: Theme.accent
                                                                }

                                                                Text {
                                                                    visible: !parent.isDots
                                                                    anchors.centerIn: parent
                                                                    text: win.previewWsGlyph(parent.index)
                                                                    font.family: parent.isIcons ? Theme.iconFont : ((Prefs.barWorkspaceStyle === "kanji" || Prefs.barWorkspaceStyle === "roman") ? Theme.fontSans : Theme.fontMono)
                                                                    font.pixelSize: 9
                                                                    font.weight: parent.isAct ? Font.Bold : Font.Medium
                                                                    color: parent.isAct ? Theme.fgAccent : (parent.index === 1 ? Theme.text : Theme.alpha(Theme.text, 0.62))
                                                                }
                                                            }
                                                        }
                                                    }
                                                }

                                                // Active Window pill preview (shown when enabled)
                                                Rectangle {
                                                    visible: Prefs.showBarActiveWindow
                                                    width: 48
                                                    height: 22
                                                    radius: Prefs.barFull ? 0 : (Prefs.barCapsule ? 8 : 11)
                                                    color: Prefs.barFull ? "transparent" : Theme.pillBg
                                                    border.width: Prefs.barFull ? 0 : 1
                                                    border.color: Theme.pillBorder

                                                    Rectangle {
                                                        anchors.centerIn: parent
                                                        width: 30
                                                        height: 7
                                                        radius: 4
                                                        color: Theme.alpha(Theme.text, 0.48)
                                                    }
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
                                                anchors.rightMargin: Prefs.barFull ? 8 : 0
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: 56 + (Prefs.showBarMedia ? 24 : 0) + (Prefs.showPrivacy ? 14 : 0) + (Prefs.showTray ? 18 : 0) + (Prefs.showBarNotif ? 18 : 0)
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

                                    Column {
                                        width: parent.width
                                        spacing: 6

                                        Text {
                                            text: "Bar Visibility"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fs(12)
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
                                        visible: Prefs.barFull
                                        divider: true
                                        title: "Popup Concave Join"
                                        desc: "Join popups seamlessly with curved BarFlare wings in Full bar style"
                                        prefKey: "barPopupJoin"
                                        checked: Prefs.barPopupJoin
                                        onToggled: Prefs.set("barPopupJoin", !Prefs.barPopupJoin)
                                    }
                                }
                            }

                            // Card 2: Bar Modules as Clickable Material 3 Chip Grid
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 10

                                    SectionTitle { icon: "󰜬"; title: "BAR MODULES" }

                                    GridLayout {
                                        width: parent.width
                                        columns: 3
                                        columnSpacing: 8
                                        rowSpacing: 8

                                        ModuleChip {
                                            icon: Prefs.barLogoIcon || ""
                                            label: "Launcher Logo"
                                            active: Prefs.showBarLogo
                                            onToggled: Prefs.set("showBarLogo", !Prefs.showBarLogo)
                                        }

                                        ModuleChip {
                                            icon: "󰖯"
                                            label: "Active Window"
                                            active: Prefs.showBarActiveWindow
                                            onToggled: Prefs.set("showBarActiveWindow", !Prefs.showBarActiveWindow)
                                        }

                                        ModuleChip {
                                            icon: "󰎈"
                                            label: "Media Pill"
                                            active: Prefs.showBarMedia
                                            onToggled: Prefs.set("showBarMedia", !Prefs.showBarMedia)
                                        }

                                        ModuleChip {
                                            icon: "󰂚"
                                            label: "Notifications"
                                            active: Prefs.showBarNotif
                                            onToggled: Prefs.set("showBarNotif", !Prefs.showBarNotif)
                                        }

                                        ModuleChip {
                                            icon: "󰏗"
                                            label: "System Tray"
                                            active: Prefs.showTray
                                            onToggled: Prefs.set("showTray", !Prefs.showTray)
                                        }

                                        ModuleChip {
                                            icon: "󰍬"
                                            label: "Privacy"
                                            active: Prefs.showPrivacy
                                            onToggled: Prefs.set("showPrivacy", !Prefs.showPrivacy)
                                        }

                                        ModuleChip {
                                            icon: "󰥔"
                                            label: "Clock Seconds"
                                            active: Prefs.clockSeconds
                                            onToggled: Prefs.set("clockSeconds", !Prefs.clockSeconds)
                                        }
                                    }

                                    ToggleRow {
                                        visible: Prefs.showTray
                                        divider: true
                                        title: "Compact Tray Pile"
                                        desc: "Stack 3+ tray icons into an expandable pile"
                                        prefKey: "trayCompactPile"
                                        checked: Prefs.trayCompactPile
                                        onToggled: Prefs.set("trayCompactPile", !Prefs.trayCompactPile)
                                    }
                                }
                            }

                            // Card 3: Bar Launcher Logo (visible strictly when Launcher Logo module is ON)
                            Card {
                                visible: Prefs.showBarLogo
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
                                            icon: Prefs.barLogoIcon || ""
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
                                                    active: Prefs.barLogoMode === "icon" && Prefs.barLogoIcon === modelData.glyph
                                                    chipHeight: 30
                                                    padX: 6
                                                    fontSize: 11
                                                    onClicked: {
                                                        Prefs.set("barLogoMode", "icon");
                                                        Prefs.set("barLogoIcon", modelData.glyph);
                                                    }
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
                                                        if (text.trim() !== "") {
                                                            Prefs.set("barLogoMode", "icon");
                                                            Prefs.set("barLogoIcon", text.trim());
                                                        }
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
                                                    if (glyphInput.text.trim() !== "") {
                                                        Prefs.set("barLogoMode", "icon");
                                                        Prefs.set("barLogoIcon", glyphInput.text.trim());
                                                    }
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
                                                source: (win.open && win.page === "bar" && Prefs.barLogoImagePath !== "") ? ("file://" + Prefs.barLogoImagePath) : ""
                                                sourceSize.width: 64
                                                sourceSize.height: 64
                                                fillMode: Image.PreserveAspectCrop
                                                asynchronous: true
                                                cache: false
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
                                                onAccepted: {
                                                    Prefs.set("barLogoImagePath", text.trim());
                                                    if (text.trim() !== "")
                                                        Prefs.set("barLogoMode", "image");
                                                }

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

                            // Card 4: Bar Geometry (2-column grid + conditional Edge Margin + Fixed Workspaces)
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 12

                                    SectionTitle { icon: "󰩭"; title: "BAR GEOMETRY & WORKSPACES" }

                                    GridLayout {
                                        width: parent.width
                                        columns: 2
                                        columnSpacing: 16
                                        rowSpacing: 12

                                        Item {
                                            Layout.fillWidth: true
                                            implicitHeight: barHeightSlider.implicitHeight
                                            SliderRow {
                                                id: barHeightSlider
                                                title: "Bar Height"
                                                prefKey: "barHeight"
                                                from: 28
                                                to: 48
                                                stepSize: 1
                                                value: Prefs.barHeight
                                                valueText: Prefs.barHeight + "px"
                                                onMoved: (v) => Prefs.set("barHeight", Math.round(v))
                                            }
                                        }

                                        Item {
                                            Layout.fillWidth: true
                                            implicitHeight: barSideSlider.implicitHeight
                                            SliderRow {
                                                id: barSideSlider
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

                                        // Hidden automatically in Full bar mode
                                        Item {
                                            visible: !Prefs.barFull
                                            Layout.fillWidth: true
                                            Layout.columnSpan: 2
                                            implicitHeight: barEdgeSlider.implicitHeight
                                            SliderRow {
                                                id: barEdgeSlider
                                                title: "Edge Margin (Islands)"
                                                prefKey: "barTopMargin"
                                                from: 0
                                                to: 20
                                                stepSize: 1
                                                value: Prefs.barTopMargin
                                                valueText: Prefs.barTopMargin + "px"
                                                onMoved: (v) => Prefs.set("barTopMargin", Math.round(v))
                                            }
                                        }
                                    }

                                    RowDivider {}

                                    // Workspace Style Selector (Numbers | Dots | Kanji | Roman | Icons)
                                    Column {
                                        width: parent.width
                                        spacing: 8

                                        Item {
                                            width: parent.width
                                            height: 22

                                            Text {
                                                anchors.left: parent.left
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "Workspace Style"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: Theme.fs(12)
                                                font.weight: Font.DemiBold
                                                color: Theme.text
                                            }

                                            Chip {
                                                visible: !Prefs.isDefault("barWorkspaceStyle")
                                                anchors.right: parent.right
                                                anchors.verticalCenter: parent.verticalCenter
                                                icon: "󰑐"
                                                chipHeight: 22
                                                padX: 6
                                                onClicked: Prefs.resetKey("barWorkspaceStyle")
                                            }
                                        }

                                        Tabs {
                                            width: parent.width
                                            height: 30
                                            currentId: Prefs.barWorkspaceStyle
                                            tabs: [
                                                { id: "numbers", label: "Numbers" },
                                                { id: "dots",    label: "Dots" },
                                                { id: "kanji",   label: "Kanji" },
                                                { id: "roman",   label: "Roman" },
                                                { id: "icons",   label: "Icons" }
                                            ]
                                            onSelected: (ws) => Prefs.set("barWorkspaceStyle", ws)
                                        }
                                    }

                                    RowDivider {}

                                    Column {
                                        width: parent.width
                                        spacing: 8

                                        Item {
                                            width: parent.width
                                            height: 22

                                            Text {
                                                anchors.left: parent.left
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "Fixed Workspaces Shown (1.." + Prefs.workspaceCount + ")"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: Theme.fs(12)
                                                font.weight: Font.DemiBold
                                                color: Theme.text
                                            }

                                            Chip {
                                                visible: !Prefs.isDefault("workspaceCount")
                                                anchors.right: parent.right
                                                anchors.verticalCenter: parent.verticalCenter
                                                icon: "󰑐"
                                                chipHeight: 22
                                                padX: 6
                                                onClicked: Prefs.resetKey("workspaceCount")
                                            }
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
                            }

                            // Card 5: Collapsible Control Center Layout Accordion (collapsed by default)
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 10

                                Column {
                                    width: parent.width
                                    spacing: 10

                                    CollapsibleHeader {
                                        topDivider: false
                                        icon: "󰕮"
                                        title: "Control Center Layout"
                                        summary: ccLayoutEditor.activeTileIds.length + " / 9 tiles"
                                        expanded: win.ccLayoutExpanded
                                        onToggled: win.ccLayoutExpanded = !win.ccLayoutExpanded
                                    }

                                    ControlCenterLayoutEditor {
                                        id: ccLayoutEditor
                                        visible: win.ccLayoutExpanded
                                        width: parent.width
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
                                subtitle: "Live clock & Cava hero preview, time suite & floating desktop widgets"
                            }

                            // Hero Card: Live Clock, Date & Cava Spectrum Preview (active strictly while this tab is open)
                            Card {
                                width: parent.width
                                padX: 16
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 10

                                    Rectangle {
                                        width: parent.width
                                        height: 112
                                        radius: Theme.radiusSm
                                        color: Theme.surfaceLow
                                        border.width: 1
                                        border.color: Theme.borderSoft
                                        clip: true

                                        Rectangle {
                                            anchors.fill: parent
                                            gradient: Gradient {
                                                orientation: Gradient.Horizontal
                                                GradientStop { position: 0.0; color: Theme.alpha(Theme.primaryContainer, 0.36) }
                                                GradientStop { position: 0.55; color: Theme.alpha(Theme.surfaceLow, 0.45) }
                                                GradientStop { position: 1.0; color: Theme.alpha(Theme.tertiary, 0.22) }
                                            }
                                        }

                                        // Background Cava wave (runs strictly while Hub is open, Widgets tab active, Cava enabled & !reducedMotion)
                                        CavaBars {
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.bottom: parent.bottom
                                            anchors.leftMargin: 12
                                            anchors.rightMargin: 12
                                            anchors.bottomMargin: 6
                                            height: 54
                                            opacity: 0.85
                                            demandId: "hub-cava-preview"
                                            barCount: Prefs.cavaBars
                                            activeDemand: win.open && win.page === "widgets" && Prefs.cavaEnabled && !win.reducedMotion
                                        }

                                        // Foreground live clock & date readout
                                        Column {
                                            anchors.left: parent.left
                                            anchors.top: parent.top
                                            anchors.margins: 14
                                            spacing: 2

                                            Text {
                                                text: win.formatClockPreview(win.clockPreviewDate)
                                                font.family: Theme.fontMono
                                                font.pixelSize: Theme.fs(26)
                                                font.weight: Font.Bold
                                                color: Theme.text
                                            }

                                            Text {
                                                text: win.formatDatePreview(win.clockPreviewDate)
                                                font.family: Theme.fontFamily
                                                font.pixelSize: Theme.fs(12)
                                                font.weight: Font.Medium
                                                color: Theme.accent
                                            }
                                        }

                                        Rectangle {
                                            anchors.top: parent.top
                                            anchors.right: parent.right
                                            anchors.margins: 12
                                            height: 22
                                            width: cavaStatTxt.implicitWidth + 14
                                            radius: Theme.radiusPill
                                            color: Theme.alpha(Theme.surface, 0.80)
                                            border.width: 1
                                            border.color: Prefs.cavaEnabled ? Theme.accentBorder : Theme.borderSoft

                                            Text {
                                                id: cavaStatTxt
                                                anchors.centerIn: parent
                                                text: Prefs.cavaEnabled ? ("Cava · " + Prefs.cavaBars + " bars") : "Cava Off"
                                                font.family: Theme.fontMono
                                                font.pixelSize: 10
                                                font.weight: Font.Bold
                                                color: Prefs.cavaEnabled ? Theme.tertiary : Theme.subtext
                                            }
                                        }
                                    }
                                }
                            }

                            // Card: Clock, Date & Time Suite
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 12

                                    SectionTitle { icon: "󰥔"; title: "CLOCK, DATE & TIME SUITE" }

                                    ToggleRow {
                                        title: "24-Hour Clock Format"
                                        desc: "Disabling switches bar, lock screen and widgets to 12-hour AM / PM"
                                        prefKey: "clock24h"
                                        checked: Prefs.clock24h
                                        onToggled: Prefs.set("clock24h", !Prefs.clock24h)
                                    }

                                    Column {
                                        width: parent.width
                                        spacing: 6

                                        Text {
                                            text: "Bar Date Format"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fs(12)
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

                                    ToggleRow {
                                        divider: true
                                        title: "Show Active Timer Chip on Bar"
                                        desc: "Appears beside the clock only while Pomodoro, Timer or Stopwatch is running"
                                        prefKey: "showBarChrono"
                                        checked: Prefs.showBarChrono
                                        onToggled: Prefs.set("showBarChrono", !Prefs.showBarChrono)
                                    }

                                    ToggleRow {
                                        divider: true
                                        title: "Pomodoro Auto Do Not Disturb"
                                        desc: "Automatically silences notifications during Focus and restores your previous mode"
                                        prefKey: "pomoAutoDnd"
                                        checked: Prefs.pomoAutoDnd
                                        onToggled: Prefs.set("pomoAutoDnd", !Prefs.pomoAutoDnd)
                                    }

                                    RowDivider {}

                                    Row {
                                        width: parent.width
                                        spacing: 12

                                        Column {
                                            width: Math.floor((parent.width - 12) / 2)
                                            spacing: 6

                                            Text {
                                                text: "Pomodoro Focus (min)"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: Theme.fs(12)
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
                                                font.pixelSize: Theme.fs(12)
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
                                }
                            }

                            // Card: Desktop Widgets & Cava (streamlined — individual widgets managed live in Edit Widgets)
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 12

                                    SectionTitle { icon: "󰐰"; title: "DESKTOP WIDGETS & CAVA" }

                                    ToggleRow {
                                        title: "Show Floating Desktop Widgets"
                                        desc: "Renders on desktop layer and auto-hides behind fullscreen apps"
                                        prefKey: "widgetsEnabled"
                                        checked: Prefs.widgetsEnabled
                                        onToggled: Prefs.set("widgetsEnabled", !Prefs.widgetsEnabled)
                                    }

                                    ToggleRow {
                                        divider: true
                                        title: "Disable Cava Engine"
                                        desc: "Completely disables on-demand audio spectrum bars across Hub and widgets"
                                        prefKey: "cavaEnabled"
                                        checked: !Prefs.cavaEnabled
                                        onToggled: Prefs.set("cavaEnabled", !Prefs.cavaEnabled)
                                    }

                                    SliderRow {
                                        visible: Prefs.cavaEnabled
                                        title: "Cava Bar Count"
                                        prefKey: "cavaBars"
                                        from: 12
                                        to: 64
                                        stepSize: 2
                                        value: Prefs.cavaBars
                                        valueText: Prefs.cavaBars + " bars"
                                        onMoved: (v) => Prefs.set("cavaBars", Math.round(v))
                                    }

                                    RowDivider {}

                                    Row {
                                        spacing: 8

                                        Chip {
                                            icon: "󰏫"
                                            label: "Edit Widget Layout"
                                            active: true
                                            chipHeight: 32
                                            padX: 14
                                            fontSize: 12
                                            onClicked: {
                                                win.open = false;
                                                win.openEditMode();
                                            }
                                        }

                                        Chip {
                                            icon: "󰑐"
                                            label: "Reset Positions"
                                            chipHeight: 32
                                            padX: 12
                                            fontSize: 12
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
                                subtitle: "Screenshots, recent gallery, screen recording, toast duration & alert sounds"
                            }

                            // Card 1: Screenshots & Recent Captures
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
                                            icon: "󰹑"
                                            title: "SCREENSHOTS"
                                        }

                                        Row {
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: 6

                                            Chip {
                                                icon: "󰹑"
                                                label: "Area + Annotate"
                                                active: true
                                                chipHeight: 24
                                                padX: 9
                                                fontSize: 11
                                                onClicked: {
                                                    win.open = false;
                                                    win.openShotOverlay();
                                                }
                                            }

                                            Chip {
                                                icon: "󰊓"
                                                label: "Instant Print"
                                                chipHeight: 24
                                                padX: 9
                                                fontSize: 11
                                                onClicked: {
                                                    win.open = false;
                                                    win.runInstantShot();
                                                }
                                            }
                                        }
                                    }

                                    // 2-column short screenshot toggles
                                    GridLayout {
                                        width: parent.width
                                        columns: 2
                                        columnSpacing: 16
                                        rowSpacing: 8

                                        Item {
                                            Layout.fillWidth: true
                                            implicitHeight: shotCopyToggle.implicitHeight
                                            ToggleRow {
                                                id: shotCopyToggle
                                                title: "Copy to Clipboard"
                                                desc: "Auto-copy via wl-copy"
                                                prefKey: "screenshotCopy"
                                                checked: Prefs.screenshotCopy
                                                onToggled: Prefs.set("screenshotCopy", !Prefs.screenshotCopy)
                                            }
                                        }

                                        Item {
                                            Layout.fillWidth: true
                                            implicitHeight: shotSaveToggle.implicitHeight
                                            ToggleRow {
                                                id: shotSaveToggle
                                                title: "Save PNG"
                                                desc: "Write timestamped file"
                                                prefKey: "screenshotSave"
                                                checked: Prefs.screenshotSave
                                                onToggled: Prefs.set("screenshotSave", !Prefs.screenshotSave)
                                            }
                                        }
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
                                                font.pixelSize: Theme.fs(12)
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
                                                font.pixelSize: Theme.fs(12)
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

                                    // Recent Captures strip (last 4 PNGs: left-click copies, right-click opens; cacheImage: false)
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

                                                    Behavior on border.color { ColorAnimation { duration: win.reducedMotion ? 0 : Theme.animFast } }

                                                    RoundedArt {
                                                        anchors.fill: parent
                                                        anchors.margins: 1
                                                        radius: Math.max(0, Theme.radiusSm - 1)
                                                        borderWidth: 0
                                                        color: Theme.surfaceLow
                                                        cacheImage: false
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
                                                font.pixelSize: Theme.fs(12)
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
                                                font.pixelSize: Theme.fs(12)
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

                                    // 2-column friendly audio capture toggles
                                    GridLayout {
                                        width: parent.width
                                        columns: 2
                                        columnSpacing: 16
                                        rowSpacing: 8

                                        Item {
                                            Layout.fillWidth: true
                                            implicitHeight: recSysAudioRow.implicitHeight
                                            ToggleRow {
                                                id: recSysAudioRow
                                                title: "System Audio"
                                                desc: AudioService.activeOutputName
                                                prefKey: "recAudioSystem"
                                                checked: Prefs.recAudioSystem
                                                onToggled: Prefs.set("recAudioSystem", !Prefs.recAudioSystem)
                                            }
                                        }

                                        Item {
                                            Layout.fillWidth: true
                                            implicitHeight: recMicAudioRow.implicitHeight
                                            ToggleRow {
                                                id: recMicAudioRow
                                                title: "Microphone"
                                                desc: AudioService.activeInputName
                                                prefKey: "recAudioMic"
                                                checked: Prefs.recAudioMic
                                                onToggled: Prefs.set("recAudioMic", !Prefs.recAudioMic)
                                            }
                                        }
                                    }
                                }
                            }

                            // Card 3: Notifications & Sounds (Notification Mode removed — lives in NotifPanel)
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 12

                                    SectionTitle { icon: "󰂚"; title: "NOTIFICATIONS & SOUNDS" }

                                    GridLayout {
                                        width: parent.width
                                        columns: 2
                                        columnSpacing: 16
                                        rowSpacing: 8

                                        Item {
                                            Layout.fillWidth: true
                                            implicitHeight: notifBadgeToggle.implicitHeight
                                            ToggleRow {
                                                id: notifBadgeToggle
                                                title: "Notification App Badge"
                                                desc: "Small app icon on thumbnails"
                                                prefKey: "notifCornerBadge"
                                                checked: Prefs.notifCornerBadge
                                                onToggled: Prefs.set("notifCornerBadge", !Prefs.notifCornerBadge)
                                            }
                                        }

                                        Item {
                                            Layout.fillWidth: true
                                            implicitHeight: notifSoundToggle.implicitHeight
                                            ToggleRow {
                                                id: notifSoundToggle
                                                title: "Notification Sounds"
                                                desc: "Muted in DND & Game Mode"
                                                prefKey: "soundNotif"
                                                checked: Prefs.soundNotif
                                                onToggled: Prefs.set("soundNotif", !Prefs.soundNotif)
                                            }
                                        }
                                    }

                                    SliderRow {
                                        title: "Toast Duration"
                                        desc: "Default auto-dismiss timeout for incoming popup notifications"
                                        prefKey: "notifToastDurationSec"
                                        from: 2
                                        to: 15
                                        stepSize: 1
                                        value: Prefs.notifToastDurationSec
                                        valueText: Prefs.notifToastDurationSec + "s"
                                        onMoved: (v) => Prefs.set("notifToastDurationSec", Math.round(v))
                                    }

                                    // Sound Theme Selector + Live Preview
                                    Column {
                                        width: parent.width
                                        spacing: 6

                                        Item {
                                            width: parent.width
                                            height: 24

                                            Text {
                                                anchors.left: parent.left
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "Sound Theme"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: Theme.fs(12)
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

                                    // Collapsible Granular Per-Event Sound Effects
                                    CollapsibleHeader {
                                        icon: "󰕾"
                                        title: "Event Sound Effects"
                                        summary: {
                                            const activeCount = (Prefs.soundRec ? 1 : 0) + (Prefs.soundScreenshot ? 1 : 0)
                                                + (Prefs.soundMic ? 1 : 0) + (Prefs.soundBluetooth ? 1 : 0) + (Prefs.soundCapsLock ? 1 : 0);
                                            return activeCount + " / 5 active";
                                        }
                                        expanded: win.soundEventsExpanded
                                        onToggled: win.soundEventsExpanded = !win.soundEventsExpanded
                                    }

                                    Column {
                                        visible: win.soundEventsExpanded
                                        width: parent.width
                                        spacing: 10

                                        ToggleRow {
                                            title: "Screen Recording"
                                            prefKey: "soundRec"
                                            checked: Prefs.soundRec
                                            onToggled: Prefs.set("soundRec", !Prefs.soundRec)
                                        }

                                        ToggleRow {
                                            divider: true
                                            title: "Screenshot Capture"
                                            prefKey: "soundScreenshot"
                                            checked: Prefs.soundScreenshot
                                            onToggled: Prefs.set("soundScreenshot", !Prefs.soundScreenshot)
                                        }

                                        ToggleRow {
                                            divider: true
                                            title: "Microphone Mute / Unmute"
                                            prefKey: "soundMic"
                                            checked: Prefs.soundMic
                                            onToggled: Prefs.set("soundMic", !Prefs.soundMic)
                                        }

                                        ToggleRow {
                                            divider: true
                                            title: "Bluetooth Connect / Disconnect"
                                            prefKey: "soundBluetooth"
                                            checked: Prefs.soundBluetooth
                                            onToggled: Prefs.set("soundBluetooth", !Prefs.soundBluetooth)
                                        }

                                        ToggleRow {
                                            divider: true
                                            title: "Caps Lock Toggle"
                                            prefKey: "soundCapsLock"
                                            checked: Prefs.soundCapsLock
                                            onToggled: Prefs.set("soundCapsLock", !Prefs.soundCapsLock)
                                        }

                                        RowDivider {}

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
                        }

                        // ==============================================================
                        // TAB 5: DEVICES & PERFORMANCE (SYSTEM)
                        // ==============================================================
                        Column {
                            visible: win.page === "devices"
                            width: parent.width
                            spacing: 12

                            PageHeader {
                                icon: "󰏫"
                                title: "Devices & Performance"
                                subtitle: "Huion Kamvas 13 canvas mapping, KDE Connect, app updates & system health"
                            }

                            // Hero Card 1: Huion Kamvas 13 with Interactive Geometric Display & Area Diagram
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
                                            icon: "󰏫"
                                            title: "HUION KAMVAS 13"
                                        }

                                        Rectangle {
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            height: 22
                                            width: huionModeBadge.implicitWidth + 14
                                            radius: Theme.radiusPill
                                            color: HardwareService.drawingMode ? Theme.accentTint : Theme.alpha(Theme.surfaceHighest, 0.7)
                                            border.width: 1
                                            border.color: HardwareService.drawingMode ? Theme.accentBorder : Theme.borderSoft

                                            Text {
                                                id: huionModeBadge
                                                anchors.centerIn: parent
                                                text: (HardwareService.drawingMode ? "Drawing Mode · " : "")
                                                    + (HardwareService.huionDisplayMode === "mirror" ? "Mirror"
                                                        : (HardwareService.huionDisplayMode === "huion-only" ? "Huion Only" : "Extend"))
                                                    + " · " + HardwareService.huionRotation + "°"
                                                font.family: Theme.fontMono
                                                font.pixelSize: 10
                                                font.weight: Font.Bold
                                                color: HardwareService.drawingMode ? Theme.accent : Theme.subtext
                                            }
                                        }
                                    }

                                    // Interactive Geometric Display & Active Stylus Canvas Illustration
                                    Rectangle {
                                        id: huionStage
                                        width: parent.width
                                        height: 122
                                        radius: Theme.radiusSm
                                        color: Theme.surfaceLow
                                        border.width: 1
                                        border.color: Theme.borderSoft
                                        clip: true

                                        readonly property bool isMirror: HardwareService.huionDisplayMode === "mirror"
                                        readonly property bool isHuionOnly: HardwareService.huionDisplayMode === "huion-only"
                                        readonly property bool isFlipped: HardwareService.huionRotation === "180"

                                        Rectangle {
                                            anchors.fill: parent
                                            gradient: Gradient {
                                                orientation: Gradient.Horizontal
                                                GradientStop { position: 0.0; color: Theme.alpha(Theme.primaryContainer, 0.24) }
                                                GradientStop { position: 0.5; color: Theme.alpha(Theme.surfaceLow, 0.35) }
                                                GradientStop { position: 1.0; color: Theme.alpha(Theme.tertiary, 0.22) }
                                            }
                                        }

                                        // Centered dual-display geometric schematic
                                        Item {
                                            anchors.centerIn: parent
                                            width: 316
                                            height: 88

                                            // Primary Monitor (DP-2 · 180Hz)
                                            Rectangle {
                                                id: dp2Box
                                                x: huionStage.isMirror ? 78 : 10
                                                y: huionStage.isMirror ? 4 : 8
                                                width: 152
                                                height: 72
                                                radius: 8
                                                color: huionStage.isHuionOnly
                                                    ? Theme.alpha(Theme.surfaceContainer, 0.35)
                                                    : Theme.alpha(Theme.surfaceContainer, 0.90)
                                                border.width: huionStage.isMirror ? 2 : 1
                                                border.color: huionStage.isHuionOnly
                                                    ? Theme.alpha(Theme.borderSoft, 0.45)
                                                    : (huionStage.isMirror ? Theme.accent : Theme.borderSoft)
                                                opacity: huionStage.isHuionOnly ? 0.38 : 1.0

                                                Behavior on x { enabled: !win.reducedMotion; Anim { type: Anim.FastSpatial } }
                                                Behavior on opacity { enabled: !win.reducedMotion; Anim { type: Anim.FastEffects } }

                                                Column {
                                                    anchors.centerIn: parent
                                                    spacing: 2

                                                    Icon {
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        text: huionStage.isHuionOnly ? "󰶐" : "󰍹"
                                                        size: 16
                                                        color: huionStage.isHuionOnly ? Theme.subtext : Theme.secondary
                                                    }

                                                    Text {
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        text: "DP-2 · 180Hz"
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: 10
                                                        font.weight: Font.Bold
                                                        color: Theme.text
                                                    }

                                                    Text {
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        text: huionStage.isHuionOnly ? "Disabled" : (huionStage.isMirror ? "Mirrored" : "Primary")
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 9
                                                        color: Theme.subtext
                                                    }
                                                }
                                            }

                                            // Huion Kamvas 13 Tablet Display (HDMI-A-1) with active stylus frame
                                            Rectangle {
                                                id: kamvasBox
                                                x: huionStage.isHuionOnly ? 86 : (huionStage.isMirror ? 94 : 174)
                                                y: huionStage.isMirror ? 14 : 14
                                                width: 132
                                                height: 66
                                                radius: 9
                                                color: Theme.alpha(Theme.accentTint, 0.62)
                                                border.width: 2
                                                border.color: Theme.accent

                                                Behavior on x { enabled: !win.reducedMotion; Anim { type: Anim.FastSpatial } }

                                                // Express keys side strip (switches left <-> right on 180° rotation)
                                                Column {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    x: huionStage.isFlipped ? (parent.width - 10) : 5
                                                    spacing: 4

                                                    Behavior on x { enabled: !win.reducedMotion; Anim { type: Anim.FastSpatial } }

                                                    Repeater {
                                                        model: 4
                                                        Rectangle {
                                                            width: 4
                                                            height: 8
                                                            radius: 2
                                                            color: Theme.alpha(Theme.accent, 0.72)
                                                        }
                                                    }
                                                }

                                                // Active stylus area indicator
                                                Rectangle {
                                                    anchors.centerIn: parent
                                                    anchors.horizontalCenterOffset: huionStage.isFlipped ? -4 : 4
                                                    width: 96
                                                    height: 48
                                                    radius: 5
                                                    color: Theme.alpha(Theme.surface, 0.55)
                                                    border.width: 1
                                                    border.color: Theme.alpha(Theme.accent, 0.60)

                                                    Column {
                                                        anchors.centerIn: parent
                                                        spacing: 1

                                                        Icon {
                                                            anchors.horizontalCenter: parent.horizontalCenter
                                                            text: "󰏫"
                                                            size: 14
                                                            color: Theme.accent
                                                        }

                                                        Text {
                                                            anchors.horizontalCenter: parent.horizontalCenter
                                                            text: "Kamvas 13"
                                                            font.family: Theme.fontMono
                                                            font.pixelSize: 10
                                                            font.weight: Font.Bold
                                                            color: Theme.text
                                                        }

                                                        Text {
                                                            anchors.horizontalCenter: parent.horizontalCenter
                                                            text: huionStage.isFlipped ? "180° Left-Hand" : "0° Active Area"
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 9
                                                            color: Theme.accent
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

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

                            // Card 2: KDE Connect & Phone Share Preferences (no duplicate Control Center action buttons)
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
                                            title: "KDE CONNECT & PHONE SHARE"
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
                                            font.pixelSize: Theme.fs(12)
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
                                        divider: true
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
                                }
                            }

                            // Card 3: Performance (Game Mode & Keep Awake live in Control Center)
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 14

                                Column {
                                    width: parent.width
                                    spacing: 10

                                    SectionTitle { icon: "󰊗"; title: "PERFORMANCE" }

                                    ToggleRow {
                                        title: "Auto-pause in Fullscreen"
                                        desc: "Suspends Cava spectrum and heavy telemetry polling whenever a fullscreen app runs"
                                        prefKey: "autoPauseFullscreen"
                                        checked: Prefs.autoPauseFullscreen
                                        onToggled: Prefs.set("autoPauseFullscreen", !Prefs.autoPauseFullscreen)
                                    }
                                }
                            }

                            // Card 4: App & System Updates (1-click interactive Alacritty updater; 0% idle CPU)
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 12

                                Column {
                                    width: parent.width
                                    spacing: 10

                                    Item {
                                        width: parent.width
                                        height: 22

                                        SectionTitle {
                                            anchors.left: parent.left
                                            anchors.verticalCenter: parent.verticalCenter
                                            icon: "󰚰"
                                            title: "APP & SYSTEM UPDATES"
                                        }

                                        Text {
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "Last updated: " + win.lastUpdateText
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            font.weight: Font.Medium
                                            color: win.lastUpdateStatus === "error"
                                                ? Theme.error
                                                : (win.lastUpdateStatus === "ok" ? Theme.success : Theme.subtext)
                                        }
                                    }

                                    Text {
                                        visible: win.lastUpdateSummary !== ""
                                        width: parent.width
                                        text: win.lastUpdateSummary
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        color: win.lastUpdateStatus === "error" ? Theme.error : Theme.subtext
                                        wrapMode: Text.WordWrap
                                    }

                                    Grid {
                                        visible: win.updateTargets.length > 0
                                        width: parent.width
                                        columns: 3
                                        columnSpacing: 8
                                        rowSpacing: 8

                                        readonly property int cellW: Math.floor((width - 16) / 3)

                                        Repeater {
                                            model: win.updateTargets

                                            Rectangle {
                                                required property var modelData
                                                width: parent.cellW
                                                height: 44
                                                radius: Theme.radiusSm
                                                color: Theme.alpha(Theme.surfaceLow, 0.72)
                                                border.width: 1
                                                border.color: modelData.ok ? Theme.alpha(Theme.accent, 0.32) : Theme.alpha(Theme.outline, 0.25)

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
                                                            color: modelData.ok ? Theme.accent : Theme.subtext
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
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: 10
                                                        color: Theme.subtext
                                                        elide: Text.ElideRight
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    RowDivider {}

                                    Flow {
                                        width: parent.width
                                        spacing: 8

                                        Chip {
                                            icon: "󰏗"
                                            label: "Update Apps"
                                            active: true
                                            onClicked: win.launchUpdater("apps")
                                        }

                                        Chip {
                                            icon: ""
                                            label: "Full System Update"
                                            onClicked: win.launchUpdater("system")
                                        }
                                    }

                                    Text {
                                        width: parent.width
                                        text: "Update Apps refreshes Vesktop, Deadlock Mod Manager, Nix user packages & Flatpaks without sudo. Full System Update refreshes all flake inputs, NixOS, Home Manager & Flatpaks."
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        color: Theme.subtext
                                        wrapMode: Text.WordWrap
                                    }
                                }
                            }

                            // Card 5: Collapsible System Health Check & Maintenance (collapsed by default)
                            Card {
                                width: parent.width
                                padX: 14
                                padY: 10

                                Column {
                                    width: parent.width
                                    spacing: 10

                                    CollapsibleHeader {
                                        topDivider: false
                                        icon: "󰓅"
                                        title: "System Health & Maintenance"
                                        summary: {
                                            if (win.healthChecking)
                                                return "Checking...";
                                            const list = win.healthChecks || [];
                                            if (list.length === 0)
                                                return "Click to inspect";
                                            let okCount = 0;
                                            for (let i = 0; i < list.length; i++) {
                                                if (list[i] && list[i].ok)
                                                    okCount += 1;
                                            }
                                            return okCount === list.length
                                                ? ("All " + list.length + " healthy")
                                                : (okCount + " / " + list.length + " healthy");
                                        }
                                        expanded: win.healthCheckExpanded
                                        onToggled: {
                                            win.healthCheckExpanded = !win.healthCheckExpanded;
                                            if (win.healthCheckExpanded && (!win.healthChecks || win.healthChecks.length === 0))
                                                win.runHealthCheck();
                                        }
                                    }

                                    Column {
                                        visible: win.healthCheckExpanded
                                        width: parent.width
                                        spacing: 10

                                        RowDivider {}

                                        Item {
                                            width: parent.width
                                            height: 24

                                            Text {
                                                anchors.left: parent.left
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "Essential daemons & binaries"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: Theme.fs(11)
                                                color: Theme.subtext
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
                                                    color: Theme.alpha(Theme.surfaceLow, 0.72)
                                                    border.width: 1
                                                    border.color: modelData.ok ? Theme.alpha(Theme.success, 0.38) : Theme.alpha(Theme.error, 0.50)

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

                                        RowDivider {}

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
                                height: 40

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

                                    Column {
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 1

                                        Text {
                                            text: "Keybinds"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fs(18)
                                            font.weight: Font.Bold
                                            color: Theme.text
                                        }

                                        Text {
                                            text: KeybindsService.loading
                                                ? "Loading shortcuts..."
                                                : (win.filteredKeybinds.length + " shortcuts"
                                                    + (win.keybindFilter === "" && win.keybindCategory === "all" && KeybindsService.rawCount > KeybindsService.collapsedCount
                                                        ? (" · " + KeybindsService.rawCount + " bindings")
                                                        : ""))
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fs(11)
                                            color: Theme.subtext
                                        }
                                    }
                                }

                                Row {
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 6

                                    Chip {
                                        icon: "󰊓"
                                        label: "Cheat Sheet"
                                        active: true
                                        chipHeight: 26
                                        padX: 10
                                        fontSize: 11
                                        onClicked: win.openKeybindsOverlayRequested()
                                    }

                                    Chip {
                                        icon: "󰏫"
                                        label: "hyprland.conf"
                                        chipHeight: 26
                                        padX: 9
                                        fontSize: 11
                                        onClicked: win.openHyprlandConf()
                                    }

                                    Chip {
                                        icon: "󰑐"
                                        chipHeight: 26
                                        padX: 8
                                        fontSize: 11
                                        onClicked: win.reloadKeybinds()
                                    }
                                }
                            }

                            // Instant keybind filter with clear button
                            Rectangle {
                                width: parent.width
                                height: 36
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
                                        width: parent.width - (win.keybindFilter !== "" ? 44 : 26)
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fs(12)
                                        color: Theme.text
                                        selectionColor: Theme.accent
                                        selectedTextColor: Theme.fgAccent
                                        clip: true
                                        text: win.keybindFilter
                                        onTextChanged: win.keybindFilter = text

                                        Text {
                                            visible: kbSearch.text === ""
                                            text: "Search shortcuts, keys (Super, Print, <1–0>), or actions..."
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fs(12)
                                            color: Theme.subtext
                                        }
                                    }

                                    Icon {
                                        visible: win.keybindFilter !== ""
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "󰅖"
                                        size: 13
                                        color: Theme.subtext

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: win.keybindFilter = ""
                                        }
                                    }
                                }
                            }

                            // Category filter chips
                            Flow {
                                width: parent.width
                                spacing: 6

                                Chip {
                                    label: "All"
                                    active: win.keybindCategory === "all"
                                    chipHeight: 26
                                    fontSize: 10
                                    padX: 10
                                    onClicked: win.keybindCategory = "all"
                                }

                                Repeater {
                                    model: KeybindsService.categories

                                    Chip {
                                        required property var modelData
                                        label: modelData.name
                                        active: win.keybindCategory === modelData.name
                                        chipHeight: 26
                                        fontSize: 10
                                        padX: 10
                                        onClicked: win.keybindCategory = modelData.name
                                    }
                                }
                            }

                            // Grouped keybinds list with high-contrast tactile KeyCaps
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
                                            topPadding: kbItem.index === 0 ? 4 : 12
                                            leftPadding: 2
                                            text: kbItem.modelData.category.toUpperCase()
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 10
                                            font.weight: Font.Bold
                                            color: Theme.accent
                                        }

                                        Rectangle {
                                            width: parent.width
                                            height: 42
                                            radius: Theme.radiusSm
                                            color: kbRowHover.hovered ? Theme.alpha(Theme.surfaceHigh, 0.85) : Theme.alpha(Theme.surfaceContainer, 0.82)
                                            border.width: 1
                                            border.color: kbRowHover.hovered ? Theme.accentBorder : Theme.borderSoft

                                            Behavior on color { ColorAnimation { duration: win.reducedMotion ? 0 : Theme.animFast } }
                                            Behavior on border.color { ColorAnimation { duration: win.reducedMotion ? 0 : Theme.animFast } }

                                            HoverHandler {
                                                id: kbRowHover
                                            }

                                            Item {
                                                anchors.fill: parent
                                                anchors.leftMargin: 13
                                                anchors.rightMargin: 11

                                                Text {
                                                    anchors.left: parent.left
                                                    anchors.right: keyRow.left
                                                    anchors.rightMargin: 12
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: kbItem.modelData.desc
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: Theme.fs(12)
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

                                                        Row {
                                                            required property string modelData
                                                            required property int index
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            spacing: 4

                                                            Text {
                                                                visible: index > 0
                                                                anchors.verticalCenter: parent.verticalCenter
                                                                text: "+"
                                                                font.family: Theme.fontMono
                                                                font.pixelSize: 10
                                                                font.weight: Font.Bold
                                                                color: Theme.inkMuted
                                                            }

                                                            KeyCap {
                                                                anchors.verticalCenter: parent.verticalCenter
                                                                label: modelData
                                                                pixelSize: 11
                                                                padX: 8
                                                                padY: 2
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
