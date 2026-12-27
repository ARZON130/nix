import QtQuick
import Quickshell
import Quickshell.Io
import "."
import "./bar"
import "./panels"
import "./dock"
import "./launcher"
import "./overview"
import "./widgets"
import "./edit"
import "./shot"
import "./hub"
import "./lock"
import "./services"

// Main Quickshell scene body loaded via module import from thin root shell.qml
// so Qt caches compiled QML bytecode/shaders on disk. Heavy overlays mount lazily
// on first use and unload after a 45s grace period while closed.
Scope {
    id: root

    property bool barEnabled: true
    // Single active overlay/popup coordination:
    // "" | "control" | "audio" | "media" | "clock" | "notif" | "power" | "dropzone" | "palette" | "drawer" | "overview" | "edit"
    property string activePanel: ""
    property var lastAnchorScreen: null

    // Hub & ShotOverlay state (owned here so LazyLoader can tear them down after grace idle)
    property bool hubOpen: false
    property string hubPage: "appearance"
    property string shotPendingAction: ""   // "" | "begin" | "instant"
    property bool pendingClipboardOpen: false
    property string _pendingShotFinal: ""
    property bool _pendingShotCopy: false
    property string _pendingInstantFinal: ""
    property bool _pendingInstantCopy: false
    property var _panelAnchors: ({})
    property string _ccPage: "main"
    property string _clockTab: "today"
    property var _trayItem: null
    property string _trayName: "App"
    property string _trayIcon: ""

    readonly property bool dropzoneOpen: root.activePanel === "dropzone"
    readonly property bool paletteOpen: root.activePanel === "palette"
    readonly property bool useMorphExperience: Prefs.launcherMode !== "rofi" && Prefs.launcherStyle === "morph"
    readonly property bool morphPaletteOpen: root.paletteOpen && root.useMorphExperience
    readonly property bool morphWallpaperOpen: root.activePanel === "wallpaper" && root.useMorphExperience
    readonly property string morphMode: root.morphPaletteOpen ? "launcher"
        : (root.morphWallpaperOpen ? "wallpaper" : "dock")
    readonly property bool centeredPaletteOpen: root.paletteOpen && Prefs.launcherMode !== "rofi" && Prefs.launcherStyle === "centered"
    readonly property bool drawerOpen: root.activePanel === "drawer"
    readonly property bool overviewOpen: root.activePanel === "overview"
    readonly property bool editOpen: root.activePanel === "edit"
    readonly property bool keybindsOpen: root.activePanel === "keybinds"
    readonly property bool windowSwitcherOpen: root.activePanel === "windows"

    Connections {
        target: Prefs
        function onLauncherModeChanged() {
            if (root.activePanel === "drawer" || root.activePanel === "palette" || root.activePanel === "wallpaper")
                root.activePanel = "";
        }
        function onLauncherStyleChanged() {
            if (root.activePanel === "drawer" || root.activePanel === "palette" || root.activePanel === "wallpaper")
                root.activePanel = "";
        }
    }

    onDropzoneOpenChanged: {
        if (root.dropzoneOpen)
            dropzoneHold.stop();
        else if (dropzoneLoader.active)
            dropzoneHold.restart();
    }

    onCenteredPaletteOpenChanged: {
        if (root.centeredPaletteOpen)
            paletteHold.stop();
        else if (paletteLoader.active)
            paletteHold.restart();
    }

    onDrawerOpenChanged: {
        if (root.drawerOpen)
            drawerHold.stop();
        else if (drawerLoader.active)
            drawerHold.restart();
    }

    onOverviewOpenChanged: {
        if (root.overviewOpen)
            overviewHold.stop();
        else if (overviewLoader.active)
            overviewHold.restart();
    }

    onEditOpenChanged: {
        if (root.editOpen)
            editHold.stop();
        else if (editLoader.active)
            editHold.restart();
    }

    onHubOpenChanged: {
        if (root.hubOpen) {
            hubHold.stop();
            if (HyprService.hyprspaceOpen)
                HyprService.closeHyprspace();
            if (root.activePanel !== "")
                root.closeAllPanels();
        } else if (hubLoader.active) {
            hubHold.restart();
        }
    }

    function findBar(preferredScreen) {
        const list = bars.instances;
        if (!list || list.length === 0)
            return null;
        if (preferredScreen) {
            for (let i = 0; i < list.length; i++) {
                if (list[i].targetScreen === preferredScreen)
                    return list[i];
            }
        }
        return list[0];
    }

    function applyAnchor(panelName, anchor) {
        let a = anchor;
        if (!a || a.x === undefined || a.x < 0) {
            const b = root.findBar(root.lastAnchorScreen);
            if (b && typeof b.anchorFor === "function")
                a = b.anchorFor(panelName);
        }
        if (!a)
            return;
        if (a.screen)
            root.lastAnchorScreen = a.screen;

        const norm = {
            screen: a.screen || null,
            x: (typeof a.x === "number") ? Math.round(a.x) : -1,
            width: (typeof a.width === "number") ? Math.round(a.width) : 0,
            height: (typeof a.height === "number") ? Math.round(a.height) : Prefs.barHeight,
            screenWidth: (typeof a.screenWidth === "number" && a.screenWidth > 0) ? Math.round(a.screenWidth) : 1920
        };
        const nextAnchors = {};
        for (const k in root._panelAnchors)
            nextAnchors[k] = root._panelAnchors[k];
        nextAnchors[panelName] = norm;
        root._panelAnchors = nextAnchors;

        const target = panelName === "privacy" ? privacyPopup : null;
        if (!target)
            return;
        target.targetScreen = norm.screen;
        target.anchorX = norm.x;
        target.anchorWidth = norm.width;
        target.anchorHeight = norm.height;
        target.screenWidth = norm.screenWidth;
    }

    function handleShotExport(tmpPath, finalDir, finalPath, doCopy, doSave) {
        if (doSave) {
            if (shotExportProc.running)
                shotExportProc.running = false;
            root._pendingShotFinal = finalPath;
            root._pendingShotCopy = !!doCopy;
            shotExportProc.command = [
                "sh", "-c",
                "tmp=\"$1\"; dir=\"$2\"; dst=\"$3\"; " +
                "mkdir -p \"$dir\" && cp -f \"$tmp\" \"$dst\" && rm -f \"$tmp\" && [ -s \"$dst\" ]",
                "arzon-shot-save", tmpPath, finalDir, finalPath
            ];
            shotExportProc.running = true;
        } else {
            Quickshell.execDetached([
                "sh", "-c",
                "tmp=\"$1\"; cp_f=\"$2\"; " +
                "if [ \"$cp_f\" = '1' ] && command -v wl-copy >/dev/null 2>&1; then wl-copy -t image/png < \"$tmp\" >/dev/null 2>&1 || true; fi; " +
                "rm -f \"$tmp\"",
                "arzon-shot-copy", tmpPath, doCopy ? "1" : "0"
            ]);
            if (doCopy) {
                NotificationService.pushLocalNotification({
                    appName: "Screenshot",
                    summary: "Screenshot Copied",
                    body: "Image copied to clipboard",
                    durationMs: 4000,
                    playSound: false
                });
            }
        }
    }

    function handleInstantCapture(monitorName, finalDir, finalPath, doCopy, doSave) {
        if (doSave) {
            if (shotInstantProc.running)
                shotInstantProc.running = false;
            root._pendingInstantFinal = finalPath;
            root._pendingInstantCopy = !!doCopy;
            shotInstantProc.command = [
                "sh", "-c",
                "mon=\"$1\"; dir=\"$2\"; dst=\"$3\"; " +
                "tmp=\"/tmp/arzon-shot-instant-$$.png\"; " +
                "(if [ -n \"$mon\" ]; then grim -o \"$mon\" \"$tmp\"; else grim \"$tmp\"; fi) && " +
                "mkdir -p \"$dir\" && cp -f \"$tmp\" \"$dst\" && rm -f \"$tmp\" && [ -s \"$dst\" ]",
                "arzon-shot-instant-save", monitorName, finalDir, finalPath
            ];
            shotInstantProc.running = true;
        } else {
            Quickshell.execDetached([
                "sh", "-c",
                "mon=\"$1\"; cp_f=\"$2\"; " +
                "tmp=\"/tmp/arzon-shot-instant-$$.png\"; " +
                "(if [ -n \"$mon\" ]; then grim -o \"$mon\" \"$tmp\"; else grim \"$tmp\"; fi) && " +
                "if [ \"$cp_f\" = '1' ] && command -v wl-copy >/dev/null 2>&1; then wl-copy -t image/png < \"$tmp\" >/dev/null 2>&1 || true; fi; " +
                "rm -f \"$tmp\"",
                "arzon-shot-instant-copy", monitorName, doCopy ? "1" : "0"
            ]);
            if (doCopy) {
                NotificationService.pushLocalNotification({
                    appName: "Screenshot",
                    summary: "Screenshot Copied",
                    body: "Image copied to clipboard",
                    durationMs: 4000,
                    playSound: false
                });
            }
        }
    }

    function togglePanel(name, anchor) {
        if (HyprService.hyprspaceOpen)
            HyprService.closeHyprspace();
        if (shotLoader.item && shotLoader.item.open)
            shotLoader.item.closeOverlay();
        if (root.activePanel === name) {
            root.activePanel = "";
            return;
        }
        root.hubOpen = false;
        root.applyAnchor(name, anchor);
        root.activePanel = name;
    }

    function openPanel(name, anchor) {
        if (HyprService.hyprspaceOpen)
            HyprService.closeHyprspace();
        if (shotLoader.item && shotLoader.item.open)
            shotLoader.item.closeOverlay();
        root.hubOpen = false;
        root.applyAnchor(name, anchor);
        root.activePanel = name;
    }

    function closePanel(name) {
        if (root.activePanel === name)
            root.activePanel = "";
    }

    function closeAllPanels() {
        root.activePanel = "";
        if (shotLoader.item && shotLoader.item.open)
            shotLoader.item.closeOverlay();
        if (HyprService.hyprspaceOpen)
            HyprService.closeHyprspace();
    }

    function toggleOverview() {
        if (HardwareService.gameMode || HyprService.screenLocked)
            return;
        if (Prefs.overviewBackend === "hyprspace" && HyprService.hyprspaceLoaded) {
            root.toggleHyprspace();
            return;
        }
        if (HyprService.hyprspaceOpen)
            HyprService.closeHyprspace();
        root.togglePanel("overview");
    }

    function openOverview() {
        if (HardwareService.gameMode || HyprService.screenLocked)
            return;
        if (Prefs.overviewBackend === "hyprspace" && HyprService.hyprspaceLoaded) {
            root.openHyprspace();
            return;
        }
        if (HyprService.hyprspaceOpen)
            HyprService.closeHyprspace();
        root.openPanel("overview");
    }

    function toggleHyprspace() {
        if (HyprService.hyprspaceOpen) {
            HyprService.closeHyprspace();
            return;
        }
        root.openHyprspace();
    }

    function openHyprspace() {
        if (HardwareService.gameMode || HyprService.screenLocked)
            return;
        if (!HyprService.hyprspaceLoaded) {
            // Graceful automatic fallback when Hyprspace plugin is not loaded
            root.togglePanel("overview");
            return;
        }
        root.hubOpen = false;
        root.activePanel = "";
        if (shotLoader.item && shotLoader.item.open)
            shotLoader.item.closeOverlay();
        HyprService.openHyprspace();
    }

    function requestShot(action) {
        if (action === "begin")
            root.closeAllPanels();
        else if (HyprService.hyprspaceOpen)
            HyprService.closeHyprspace();
        if (shotLoader.item) {
            shotHold.restart();
            if (action === "instant")
                shotLoader.item.instantFullscreen();
            else
                shotLoader.item.begin();
            return;
        }
        root.shotPendingAction = action;
        shotHold.restart();
    }

    function triggerLock() {
        root.closeAllPanels();
        root.hubOpen = false;
        const b = root.findBar(root.lastAnchorScreen);
        const anchor = (b && typeof b.anchorFor === "function") ? b.anchorFor("clock") : null;
        lockScreen.beginLock(anchor);
    }

    function openWallpaperPicker(toggle) {
        if (HyprService.hyprspaceOpen)
            HyprService.closeHyprspace();
        if (shotLoader.item && shotLoader.item.open)
            shotLoader.item.closeOverlay();
        if (root.useMorphExperience) {
            if (toggle && root.activePanel === "wallpaper") {
                root.activePanel = "";
                return;
            }
            root.hubOpen = false;
            root.activePanel = "wallpaper";
            return;
        }
        if (toggle && root.activePanel === "drawer") {
            root.activePanel = "";
            return;
        }
        root.hubOpen = false;
        root.activePanel = "drawer";
    }

    function openDrawerMode(mode) {
        if (mode === "wallpapers") {
            root.openWallpaperPicker(true);
            return;
        }
        root.triggerLauncher();
    }

    function triggerLauncher() {
        if (Prefs.launcherMode === "rofi") {
            root.closeAllPanels();
            Quickshell.execDetached(["rofi", "-show", "drun", "-theme", Quickshell.env("HOME") + "/.config/rofi/launcher.rasi"]);
            return;
        }
        if (root.activePanel === "drawer")
            root.activePanel = "";
        root.togglePanel("palette");
    }

    function openClipboard(toggle) {
        if (HyprService.hyprspaceOpen)
            HyprService.closeHyprspace();
        if (shotLoader.item && shotLoader.item.open)
            shotLoader.item.closeOverlay();
        if (root.useMorphExperience) {
            if (toggle && root.activePanel === "palette" && morphDockLauncher.clipboardModeActive) {
                root.activePanel = "";
                return;
            }
            root.hubOpen = false;
            root.activePanel = "palette";
            morphDockLauncher.openClipboard();
            return;
        }
        if (toggle && root.activePanel === "palette" && paletteLoader.item && paletteLoader.item.clipboardModeActive) {
            root.activePanel = "";
            return;
        }
        root.hubOpen = false;
        root.pendingClipboardOpen = true;
        root.activePanel = "palette";
        if (paletteLoader.item) {
            root.pendingClipboardOpen = false;
            paletteLoader.item.openClipboard();
        }
    }

    function triggerColorPicker() {
        root.closeAllPanels();
        colorPickDelayTimer.restart();
    }

    function executePaletteAction(actionId) {
        switch (actionId) {
        case "lock":
            root.triggerLock();
            break;
        case "shot-region":
            root.requestShot("begin");
            break;
        case "shot-full":
            root.requestShot("instant");
            break;
        case "rec-toggle":
            HardwareService.toggleRecording();
            break;
        case "dropzone":
            root.openPanel("dropzone");
            break;
        case "wallpapers":
            root.openWallpaperPicker(false);
            break;
        case "clipboard":
            root.openClipboard(false);
            break;
        case "color-picker":
            root.triggerColorPicker();
            break;
        case "keybinds":
            root.openPanel("keybinds");
            break;
        case "audio-mixer":
            root.openPanel("audio");
            break;
        case "windows":
            root.openPanel("windows");
            break;
        case "hub":
            root.closeAllPanels();
            root.hubOpen = true;
            break;
        case "edit-widgets":
            root.openPanel("edit");
            break;
        case "toggle-dnd":
            HardwareService.toggleDnd();
            break;
        case "toggle-game":
            HardwareService.toggleGameMode();
            break;
        case "reload-shell":
            Quickshell.execDetached([
                "sh", "-c",
                "d=\"$HOME/.config/hypr/scripts\"; [ -d \"$d\" ] || d=\"$HOME/arzon130/modules/home/dots/hypr/scripts\"; exec \"$d/shell-ipc.sh\" reload"
            ]);
            break;
        case "suspend":
            Quickshell.execDetached(["systemctl", "suspend"]);
            break;
        case "reboot":
            Quickshell.execDetached(["systemctl", "reboot"]);
            break;
        case "poweroff":
            Quickshell.execDetached(["systemctl", "poweroff"]);
            break;
        }
    }

    // Eagerly initialize lightweight core singletons
    Component.onCompleted: {
        void Prefs.loaded;
        void Theme.paletteLoaded;
        void ClockService.dayKey;
        void ChronoService.ticking;
        void HyprService.activeWorkspaceId;
        void ThemeBridge.busy;
        void AudioService.masterVolumePct;
        void MediaService.hasPlayer;
        void KdeConnectService.available;
        void SoundService.soundsDir;
        void NotificationService.serverActive;
        void OsdService.open;
        void PrivacyService.anyActive;
        void IdleService.active;
        void HardwareService.dndPaused;
        void WeatherService.loaded;
        void WallpaperService.scanning;
        void CavaService.active;
    }

    // === 12-second Grace Teardown Timers for Heavy Overlays ===
    Timer { id: dropzoneHold; interval: 12000; repeat: false }
    Timer { id: paletteHold;  interval: 12000; repeat: false }
    Timer { id: drawerHold;   interval: 12000; repeat: false }
    Timer { id: overviewHold; interval: 12000; repeat: false }
    Timer { id: editHold;     interval: 12000; repeat: false }
    Timer { id: shotHold;     interval: 12000; repeat: false }
    Timer { id: hubHold;      interval: 12000; repeat: false }

    // One-shot Color Picker (waits 140ms so popups finish unmapping before sampling pixels)
    Timer {
        id: colorPickDelayTimer
        interval: 140
        repeat: false
        onTriggered: {
            if (colorPickProc.running)
                return;
            colorPickProc.command = ["hyprpicker", "-a"];
            colorPickProc.running = true;
        }
    }

    Process {
        id: colorPickProc
        stdout: StdioCollector {
            onStreamFinished: {
                const m = /#[0-9a-fA-F]{6}\b/.exec(text.trim());
                if (m)
                    OsdService.showColor(m[0].toUpperCase());
            }
        }
    }

    // Shell-owned screenshot save processes (survive ShotOverlay teardown and never block on wl-copy)
    Process {
        id: shotExportProc
        onExited: (code) => {
            const fp = root._pendingShotFinal;
            const cp = root._pendingShotCopy;
            root._pendingShotFinal = "";
            root._pendingShotCopy = false;
            if (code === 0 && fp !== "") {
                if (cp) {
                    Quickshell.execDetached([
                        "sh", "-c",
                        "command -v wl-copy >/dev/null 2>&1 && wl-copy -t image/png < \"$1\" >/dev/null 2>&1 || true",
                        "arzon-shot-wlcopy", fp
                    ]);
                }
                NotificationService.pushScreenshotNotification(fp, cp);
            }
        }
    }

    Process {
        id: shotInstantProc
        onExited: (code) => {
            const fp = root._pendingInstantFinal;
            const cp = root._pendingInstantCopy;
            root._pendingInstantFinal = "";
            root._pendingInstantCopy = false;
            if (code === 0 && fp !== "") {
                if (cp) {
                    Quickshell.execDetached([
                        "sh", "-c",
                        "command -v wl-copy >/dev/null 2>&1 && wl-copy -t image/png < \"$1\" >/dev/null 2>&1 || true",
                        "arzon-shot-wlcopy", fp
                    ]);
                }
                NotificationService.pushScreenshotNotification(fp, cp);
            }
        }
    }

    // Per-monitor top/bottom bars + desktop widget layers (DP-2 + HDMI-A-1)
    Variants {
        id: bars
        model: Quickshell.screens

        BarWindow {
            required property var modelData
            targetScreen: modelData
            barVisible: root.barEnabled
            activePanel: root.activePanel
            pinCount: pinManager.count
            pinTracing: pinManager.anyTracing
            pinsHidden: pinManager.hidden

            onLauncherRequested: root.triggerLauncher()
            onOverviewRequested: root.toggleOverview()
            onClockRequested: (anchor) => root.togglePanel("clock", anchor)
            onChronoTabRequested: (tabId, anchor) => {
                root._clockTab = tabId;
                root.openPanel("clock", anchor);
            }
            onMediaRequested: (anchor) => root.togglePanel("media", anchor)
            onPrivacyRequested: (anchor) => root.togglePanel("privacy", anchor)
            onTrayMenuRequested: (trayItem, itemName, itemIcon, anchor) => {
                if (root.activePanel === "tray" && root._trayItem === trayItem) {
                    root.activePanel = "";
                    return;
                }
                root._trayItem = trayItem || null;
                root._trayName = (itemName && String(itemName).trim() !== "") ? String(itemName).trim() : "App";
                root._trayIcon = String(itemIcon || "");
                root.openPanel("tray", anchor);
            }
            onNotifRequested: (anchor) => root.togglePanel("notif", anchor)
            onAudioRequested: (anchor) => root.togglePanel("audio", anchor)
            onControlRequested: (anchor) => root.togglePanel("control", anchor)
            onSettingsRequested: {
                root.closeAllPanels();
                root.hubOpen = !root.hubOpen;
            }
            onPowerRequested: (anchor) => root.togglePanel("power", anchor)
            onPinToggleTracingRequested: pinManager.toggleTracing()
            onPinToggleHideRequested: pinManager.toggleHide()
            onPinCloseAllRequested: pinManager.closeAll()
        }
    }

    Variants {
        id: desktopWidgets
        model: Quickshell.screens

        WidgetLayer {
            required property var modelData
            targetScreen: modelData
            editMode: root.activePanel === "edit"
        }
    }

    // === On-Demand Popups (Lucid pill->panel morph; torn down right after exit morph to keep RAM/VRAM at baseline) ===
    LazyLoader {
        id: controlCenterLoader
        property bool keepAlive: false
        active: root.activePanel === "control" || keepAlive

        ControlCenter {
            open: root.activePanel === "control"
            page: root._ccPage
            targetScreen: root._panelAnchors.control ? root._panelAnchors.control.screen : null
            anchorX: root._panelAnchors.control ? root._panelAnchors.control.x : -1
            anchorWidth: root._panelAnchors.control ? root._panelAnchors.control.width : 0
            anchorHeight: root._panelAnchors.control ? root._panelAnchors.control.height : Prefs.barHeight
            screenWidth: root._panelAnchors.control ? root._panelAnchors.control.screenWidth : 1920
            onMorphVisibleChanged: controlCenterLoader.keepAlive = morphVisible
            onPageChanged: {
                if (root._ccPage !== page)
                    root._ccPage = page;
            }
            onCloseRequested: root.closePanel("control")
            onOpenAudioMixer: root.openPanel("audio")
            onOpenMediaPlayer: root.openPanel("media")
            onOpenPowerMenu: root.openPanel("power")
            onOpenDropZone: root.openPanel("dropzone")
            onOpenEditMode: root.openPanel("edit")
            onPickColorRequested: root.triggerColorPicker()
            onOpenSettingsHub: {
                root.closeAllPanels();
                root.hubOpen = true;
            }
            Component.onDestruction: {
                controlCenterLoader.keepAlive = false;
                root._ccPage = "main";
            }
        }
    }

    LazyLoader {
        id: audioMixerLoader
        property bool keepAlive: false
        active: root.activePanel === "audio" || keepAlive

        AudioMixerPanel {
            open: root.activePanel === "audio"
            targetScreen: root._panelAnchors.audio ? root._panelAnchors.audio.screen : null
            anchorX: root._panelAnchors.audio ? root._panelAnchors.audio.x : -1
            anchorWidth: root._panelAnchors.audio ? root._panelAnchors.audio.width : 0
            anchorHeight: root._panelAnchors.audio ? root._panelAnchors.audio.height : Prefs.barHeight
            screenWidth: root._panelAnchors.audio ? root._panelAnchors.audio.screenWidth : 1920
            onMorphVisibleChanged: audioMixerLoader.keepAlive = morphVisible
            Component.onDestruction: audioMixerLoader.keepAlive = false
            onCloseRequested: root.closePanel("audio")
        }
    }

    LazyLoader {
        id: mediaPlayerLoader
        property bool keepAlive: false
        active: root.activePanel === "media" || keepAlive

        MediaPlayerPanel {
            open: root.activePanel === "media"
            targetScreen: root._panelAnchors.media ? root._panelAnchors.media.screen : null
            anchorX: root._panelAnchors.media ? root._panelAnchors.media.x : -1
            anchorWidth: root._panelAnchors.media ? root._panelAnchors.media.width : 0
            anchorHeight: root._panelAnchors.media ? root._panelAnchors.media.height : Prefs.barHeight
            screenWidth: root._panelAnchors.media ? root._panelAnchors.media.screenWidth : 1920
            onMorphVisibleChanged: mediaPlayerLoader.keepAlive = morphVisible
            Component.onDestruction: mediaPlayerLoader.keepAlive = false
            onCloseRequested: root.closePanel("media")
        }
    }

    LazyLoader {
        id: clockPanelLoader
        property bool keepAlive: false
        active: root.activePanel === "clock" || keepAlive

        ClockPanel {
            open: root.activePanel === "clock"
            activeTab: root._clockTab
            targetScreen: root._panelAnchors.clock ? root._panelAnchors.clock.screen : null
            anchorX: root._panelAnchors.clock ? root._panelAnchors.clock.x : -1
            anchorWidth: root._panelAnchors.clock ? root._panelAnchors.clock.width : 0
            anchorHeight: root._panelAnchors.clock ? root._panelAnchors.clock.height : Prefs.barHeight
            screenWidth: root._panelAnchors.clock ? root._panelAnchors.clock.screenWidth : 1920
            onMorphVisibleChanged: clockPanelLoader.keepAlive = morphVisible
            Component.onDestruction: clockPanelLoader.keepAlive = false
            onActiveTabChanged: {
                if (root._clockTab !== activeTab)
                    root._clockTab = activeTab;
            }
            onCloseRequested: root.closePanel("clock")
        }
    }

    LazyLoader {
        id: notifPanelLoader
        property bool keepAlive: false
        active: root.activePanel === "notif" || keepAlive

        NotifPanel {
            open: root.activePanel === "notif"
            targetScreen: root._panelAnchors.notif ? root._panelAnchors.notif.screen : null
            anchorX: root._panelAnchors.notif ? root._panelAnchors.notif.x : -1
            anchorWidth: root._panelAnchors.notif ? root._panelAnchors.notif.width : 0
            anchorHeight: root._panelAnchors.notif ? root._panelAnchors.notif.height : Prefs.barHeight
            screenWidth: root._panelAnchors.notif ? root._panelAnchors.notif.screenWidth : 1920
            onMorphVisibleChanged: notifPanelLoader.keepAlive = morphVisible
            Component.onDestruction: notifPanelLoader.keepAlive = false
            onCloseRequested: root.closePanel("notif")
        }
    }

    LazyLoader {
        id: trayMenuLoader
        property bool keepAlive: false
        active: root.activePanel === "tray" || keepAlive

        TrayMenuPopup {
            open: root.activePanel === "tray"
            trayItem: root._trayItem
            itemName: root._trayName
            itemIcon: root._trayIcon
            targetScreen: root._panelAnchors.tray ? root._panelAnchors.tray.screen : null
            anchorX: root._panelAnchors.tray ? root._panelAnchors.tray.x : -1
            anchorWidth: root._panelAnchors.tray ? root._panelAnchors.tray.width : 0
            anchorHeight: root._panelAnchors.tray ? root._panelAnchors.tray.height : Prefs.barHeight
            screenWidth: root._panelAnchors.tray ? root._panelAnchors.tray.screenWidth : 1920
            onMorphVisibleChanged: trayMenuLoader.keepAlive = morphVisible
            onCloseRequested: root.closePanel("tray")
            Component.onDestruction: {
                trayMenuLoader.keepAlive = false;
                if (root.activePanel !== "tray")
                    root._trayItem = null;
            }
        }
    }

    PrivacyPopup {
        id: privacyPopup
        open: root.activePanel === "privacy"
        onCloseRequested: root.closePanel("privacy")
    }

    LazyLoader {
        id: powerPanelLoader
        property bool keepAlive: false
        active: root.activePanel === "power" || keepAlive

        PowerPanel {
            open: root.activePanel === "power"
            targetScreen: root._panelAnchors.power ? root._panelAnchors.power.screen : null
            anchorX: root._panelAnchors.power ? root._panelAnchors.power.x : -1
            anchorWidth: root._panelAnchors.power ? root._panelAnchors.power.width : 0
            anchorHeight: root._panelAnchors.power ? root._panelAnchors.power.height : Prefs.barHeight
            screenWidth: root._panelAnchors.power ? root._panelAnchors.power.screenWidth : 1920
            onMorphVisibleChanged: powerPanelLoader.keepAlive = morphVisible
            Component.onDestruction: powerPanelLoader.keepAlive = false
            onCloseRequested: root.closePanel("power")
            onLockRequested: root.triggerLock()
            onReloadShellRequested: root.executePaletteAction("reload-shell")
        }
    }

    // === Bottom-Center Unified Morphing Dock, Launcher & Wallpaper Picker (180Hz fullscreen safe) ===
    MorphDockLauncher {
        id: morphDockLauncher
        activeExperience: root.useMorphExperience
        mode: root.morphMode
        onOpenLauncherRequested: root.openPanel("palette")
        onOpenWallpaperRequested: root.openWallpaperPicker(false)
        onCloseRequested: {
            if (root.activePanel === "palette" || root.activePanel === "wallpaper")
                root.activePanel = "";
        }
        onActionTriggered: (act) => root.executePaletteAction(act)
    }

    // === Native Quickshell Session Lock Screen & Background Daemons (always resident; unmapped when idle) ===
    LockScreen {
        id: lockScreen
    }

    Connections {
        target: IdleService
        function onLockRequested() {
            if (!lockScreen.locked)
                root.triggerLock();
        }
    }

    OsdOverlay {
        id: osdOverlay
    }

    NotifToasts {
        id: notifToasts
    }

    PolkitDialog {
        id: polkitDialog
    }

    // === Floating Reference Pins Manager (unmapped when count === 0 or under fullscreen/Game Mode) ===
    PinManager {
        id: pinManager
    }

    // === Heavy Overlays (LazyLoader + 45s Grace Teardown) ===
    LazyLoader {
        id: dropzoneLoader
        activeAsync: root.dropzoneOpen || dropzoneHold.running

        PhoneDropZone {
            open: root.dropzoneOpen
            onCloseRequested: root.closePanel("dropzone")
        }
    }

    LazyLoader {
        id: paletteLoader
        activeAsync: root.centeredPaletteOpen || paletteHold.running

        onItemChanged: {
            if (item && root.pendingClipboardOpen) {
                root.pendingClipboardOpen = false;
                item.openClipboard();
            }
        }

        CommandPalette {
            open: root.centeredPaletteOpen
            onCloseRequested: root.closePanel("palette")
            onActionTriggered: (act) => root.executePaletteAction(act)
        }
    }

    LazyLoader {
        id: drawerLoader
        activeAsync: root.drawerOpen || drawerHold.running

        DockDrawer {
            open: root.drawerOpen
            onCloseRequested: root.closeAllPanels()
        }
    }

    LazyLoader {
        id: overviewLoader
        activeAsync: root.overviewOpen || overviewHold.running

        WorkspaceOverview {
            open: root.overviewOpen
            onCloseRequested: root.closeAllPanels()
        }
    }

    LazyLoader {
        id: editLoader
        activeAsync: root.editOpen || editHold.running

        EditLayer {
            open: root.editOpen
            onCloseRequested: root.closeAllPanels()
        }
    }

    LazyLoader {
        id: shotLoader
        property bool keepAlive: false
        activeAsync: root.shotPendingAction !== "" || shotHold.running || keepAlive

        onItemChanged: {
            if (item && root.shotPendingAction !== "") {
                const act = root.shotPendingAction;
                root.shotPendingAction = "";
                if (act === "instant")
                    item.instantFullscreen();
                else
                    item.begin();
            }
        }

        ShotOverlay {
            onOpenChanged: shotLoader.keepAlive = open
            Component.onDestruction: shotLoader.keepAlive = false
            onCloseRequested: shotHold.restart()
            onPinRequested: (filePath, screenName, px, py, pw, ph) => {
                pinManager.addPin(filePath, screenName, px, py, pw, ph);
            }
            onExportCaptureRequested: (tmpPath, finalDir, finalPath, doCopy, doSave) => {
                root.handleShotExport(tmpPath, finalDir, finalPath, doCopy, doSave);
            }
            onInstantCaptureRequested: (monitorName, finalDir, finalPath, doCopy, doSave) => {
                root.handleInstantCapture(monitorName, finalDir, finalPath, doCopy, doSave);
            }
        }
    }

    LazyLoader {
        id: keybindsLoader
        property bool keepAlive: false
        active: root.keybindsOpen || keepAlive

        KeybindsOverlay {
            open: root.keybindsOpen
            onOverlayVisibleChanged: keybindsLoader.keepAlive = overlayVisible
            Component.onDestruction: keybindsLoader.keepAlive = false
            onCloseRequested: root.closePanel("keybinds")
        }
    }

    LazyLoader {
        id: windowSwitcherLoader
        property bool keepAlive: false
        active: root.windowSwitcherOpen || keepAlive

        WindowSwitcherOverlay {
            open: root.windowSwitcherOpen
            onOverlayVisibleChanged: windowSwitcherLoader.keepAlive = overlayVisible
            Component.onDestruction: windowSwitcherLoader.keepAlive = false
            onCloseRequested: root.closePanel("windows")
        }
    }

    LazyLoader {
        id: hubLoader
        activeAsync: root.hubOpen || hubHold.running

        SettingsHub {
            open: root.hubOpen
            page: root.hubPage
            polkitRegistered: polkitDialog.registered
            onOpenKeybindsOverlayRequested: {
                root.hubOpen = false;
                root.openPanel("keybinds");
            }
            onOpenChanged: {
                if (root.hubOpen !== open)
                    root.hubOpen = open;
            }
            onPageChanged: {
                if (root.hubPage !== page)
                    root.hubPage = page;
            }
            onOpenDrawer: (m) => {
                root.hubOpen = false;
                root.openDrawerMode(m);
            }
            onOpenOverview: root.openOverview()
            onOpenEditMode: root.openPanel("edit")
            onOpenShotOverlay: root.requestShot("begin")
            onRunInstantShot: root.requestShot("instant")
            onOpenAudioMixer: root.openPanel("audio")
            onOpenMediaPlayer: root.openPanel("media")
            onOpenDropZone: {
                root.hubOpen = false;
                root.openPanel("dropzone");
            }
            onTestLockScreen: root.triggerLock()
        }
    }

    // === Central IPC Targets (one handler per shell, not per monitor) ===
    IpcHandler {
        target: "bar"

        function toggle(): void { root.barEnabled = !root.barEnabled; }
        function setStyle(style: string): void {
            if (style === "islands" || style === "capsule" || style === "full")
                Prefs.set("barStyle", style);
        }
        function cycleStyle(): void { Prefs.cycleBarStyle(); }
        function setPosition(pos: string): void {
            if (pos === "top" || pos === "bottom")
                Prefs.set("barPosition", pos);
        }
        function getStyle(): string { return Prefs.barStyle; }
    }

    IpcHandler {
        target: "controlcentre"

        function toggle(): void { root.togglePanel("control"); }
        function open(): void { root._ccPage = "main"; root.openPanel("control"); }
        function close(): void { if (root.activePanel === "control") root.closeAllPanels(); }
        function openPage(page: string): void {
            if (page === "audio") { root.openPanel("audio"); return; }
            if (page === "main" || page === "huion" || page === "bluetooth" || page === "kdeconnect" || page === "network")
                root._ccPage = page;
            root.openPanel("control");
        }
    }

    IpcHandler {
        target: "kdeconnect"

        function toggle(): void {
            if (Prefs.kdeBindTarget === "dropzone") {
                root.togglePanel("dropzone");
                return;
            }
            if (root.activePanel === "control" && root._ccPage === "kdeconnect") {
                root.closeAllPanels();
                return;
            }
            root._ccPage = "kdeconnect";
            root.openPanel("control");
        }

        function open(): void {
            root._ccPage = "kdeconnect";
            root.openPanel("control");
        }

        function dropzone(): void {
            root.togglePanel("dropzone");
        }

        function sendFile(): void {
            KdeConnectService.sendFiles("", "");
        }
    }

    IpcHandler {
        target: "lock"

        function lock(): void { root.triggerLock(); }
        function isLocked(): bool { return lockScreen.locked; }
    }

    IpcHandler {
        target: "audio"

        function toggle(): void { root.togglePanel("audio"); }
        function open(): void { root.openPanel("audio"); }
        function close(): void { root.closePanel("audio"); }
        function toggleBoost(): void { AudioService.toggleBoost(); }
        function cycle(): void { AudioService.cycleAudioOutput(); }
    }

    IpcHandler {
        target: "media"

        function toggle(): void { root.togglePanel("media"); }
        function playPause(): void { MediaService.playPause(); }
        function next(): void { MediaService.next(); }
        function prev(): void { MediaService.prev(); }
    }

    IpcHandler {
        target: "clock"

        function toggle(): void { root.togglePanel("clock"); }
        function openTab(tab: string): void {
            if (tab === "today" || tab === "calendar" || tab === "pomodoro" || tab === "timers" || tab === "stopwatch" || tab === "world")
                root._clockTab = tab;
            root.openPanel("clock");
        }
    }

    IpcHandler {
        target: "notif"

        function toggle(): void { root.togglePanel("notif"); }
        function toggleDnd(): void { NotificationService.toggleDnd(true); }
        function act(): void { NotificationService.actOnNewest(); }
        function clear(): void { NotificationService.clearAll(); }
        function dismissOne(): void {
            if (NotificationService.toasts.length > 0)
                NotificationService.dismissToast(NotificationService.toasts[0].uid);
        }
    }

    IpcHandler {
        target: "osd"

        function show(payloadJson: string): bool { return OsdService.showFromPayload(payloadJson); }
        function volUp(): void { AudioService.stepMaster(5, true); }
        function volDown(): void { AudioService.stepMaster(-5, true); }
        function volMute(): void { AudioService.toggleMasterMute(true); }
        function micMute(): void { AudioService.toggleMicMute(true); }
        function brightUp(): void { HardwareService.stepBrightness(5, true); }
        function brightDown(): void { HardwareService.stepBrightness(-5, true); }
        function caps(): void { OsdService.showCapsLock(); }
        function numlock(): void { OsdService.showNumLock(); }
    }

    IpcHandler {
        target: "idle"

        function toggleStayAwake(): void { IdleService.toggleStayAwake(true); }
        function isStayAwake(): bool { return IdleService.stayAwake; }
    }

    IpcHandler {
        target: "power"

        function toggle(): void { root.togglePanel("power"); }
    }

    IpcHandler {
        target: "launcher"

        function toggle(): void { root.triggerLauncher(); }
        function open(): void {
            if (Prefs.launcherMode === "rofi")
                root.triggerLauncher();
            else
                root.openPanel("palette");
        }
        function palette(): void { root.togglePanel("palette"); }
        function close(): void {
            if (root.activePanel === "palette" || root.activePanel === "wallpaper" || root.activePanel === "drawer")
                root.closeAllPanels();
        }
    }

    IpcHandler {
        target: "wallpaper"

        function toggle(): void { root.openWallpaperPicker(true); }
        function open(): void { root.openWallpaperPicker(false); }
        function close(): void {
            if (root.activePanel === "wallpaper" || root.activePanel === "drawer")
                root.closeAllPanels();
        }
    }

    IpcHandler {
        target: "clipboard"

        function toggle(): void { root.openClipboard(true); }
        function open(): void { root.openClipboard(false); }
        function close(): void {
            if (root.activePanel === "palette")
                root.closeAllPanels();
        }
    }

    IpcHandler {
        target: "colorpicker"

        function pick(): void { root.triggerColorPicker(); }
    }

    IpcHandler {
        target: "keybinds"

        function toggle(): void { root.togglePanel("keybinds"); }
        function open(): void { root.openPanel("keybinds"); }
        function close(): void { root.closePanel("keybinds"); }
    }

    IpcHandler {
        target: "windows"

        function toggle(): void { root.togglePanel("windows"); }
        function open(): void { root.openPanel("windows"); }
        function close(): void { root.closePanel("windows"); }
    }

    IpcHandler {
        target: "workspaces"

        function toggle(): void { root.toggleOverview(); }
        function open(): void { root.openOverview(); }
        function close(): void {
            if (root.activePanel === "overview")
                root.closeAllPanels();
            if (HyprService.hyprspaceOpen)
                HyprService.closeHyprspace();
        }
        function toggleHyprspace(): void { root.toggleHyprspace(); }
        function openHyprspace(): void { root.openHyprspace(); }
        function closeHyprspace(): void { HyprService.closeHyprspace(); }
    }

    IpcHandler {
        target: "shot"

        function open(): void { root.requestShot("begin"); }
        function instant(): void { root.requestShot("instant"); }
        function close(): void {
            if (shotLoader.item)
                shotLoader.item.closeOverlay();
        }
    }

    IpcHandler {
        target: "pin"

        function toggleTracing(): void { pinManager.toggleTracing(); }
        function disableTracing(): void { pinManager.disableTracing(); }
        function toggleHide(): void { pinManager.toggleHide(); }
        function closeAll(): void { pinManager.closeAll(); }
        function status(): string {
            return JSON.stringify({
                count: pinManager.count,
                hidden: pinManager.hidden,
                anyTracing: pinManager.anyTracing,
                tracingCount: pinManager.tracingCount
            });
        }
    }

    IpcHandler {
        target: "edit"

        function toggle(): void { root.togglePanel("edit"); }
        function open(): void { root.openPanel("edit"); }
        function close(): void { if (root.activePanel === "edit") root.closeAllPanels(); }
    }

    IpcHandler {
        target: "hub"

        function toggle(): void {
            root.closeAllPanels();
            root.hubOpen = !root.hubOpen;
        }
        function open(): void {
            root.closeAllPanels();
            root.hubOpen = true;
        }
        function close(): void {
            root.hubOpen = false;
        }
        function openPage(p: string): void {
            root.closeAllPanels();
            const map = {
                "appearance": "appearance",
                "theme": "appearance",
                "motion": "motion",
                "animations": "motion",
                "launcher": "motion",
                "dock": "motion",
                "lock": "motion",
                "bar": "bar",
                "widgets": "widgets",
                "weather": "widgets",
                "capture": "capture",
                "shot": "capture",
                "devices": "devices",
                "hardware": "devices",
                "keybinds": "keybinds"
            };
            if (map[p])
                root.hubPage = map[p];
            root.hubOpen = true;
        }
    }

    IpcHandler {
        target: "theme"

        function applyWallpaper(path: string): void { WallpaperService.apply(path); }
        function sync(): void { ThemeBridge.syncCurrent(); }
        function setBlur(amount: string): void {
            const v = parseFloat(amount);
            if (!isNaN(v))
                Prefs.set("blurAmount", Math.max(0, Math.min(1, v)));
        }
    }

    IpcHandler {
        target: "shell"

        function closeAll(): void {
            root.closeAllPanels();
            root.hubOpen = false;
        }

        function status(): string {
            return JSON.stringify({
                barEnabled: root.barEnabled,
                barStyle: Prefs.barStyle,
                barPosition: Prefs.barPosition,
                barAutoHideMode: Prefs.barAutoHideMode,
                activePanel: root.activePanel,
                hubOpen: root.hubOpen,
                paletteLoaded: Theme.paletteLoaded,
                boostEnabled: AudioService.boostEnabled,
                launcherMode: Prefs.launcherMode,
                launcherStyle: Prefs.launcherStyle,
                dockPillMode: Prefs.dockPillMode,
                widgetsEnabled: Prefs.widgetsEnabled,
                cavaEnabled: Prefs.cavaEnabled
            });
        }
    }
}
