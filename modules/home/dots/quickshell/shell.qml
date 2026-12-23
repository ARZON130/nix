//@ pragma Env QSG_DISTANCEFIELD_ANTIALIASING=gray

import QtQuick
import Quickshell
import Quickshell.Io
import "."
import "./bar"
import "./panels"
import "./dock"
import "./overview"
import "./widgets"
import "./edit"
import "./shot"
import "./hub"
import "./lock"
import "./services"

ShellRoot {
    id: root

    property bool barEnabled: true
    // Single active overlay/popup coordination:
    // "" | "control" | "audio" | "media" | "clock" | "notif" | "power" | "dropzone" | "drawer" | "overview" | "edit"
    property string activePanel: ""
    property var lastAnchorScreen: null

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

        const target = panelName === "control" ? controlCenter
                     : panelName === "audio"   ? audioMixer
                     : panelName === "media"   ? mediaPlayer
                     : panelName === "clock"   ? clockPanel
                     : panelName === "notif"   ? notifPanel
                     : panelName === "power"   ? powerPanel
                     : null;
        if (!target)
            return;
        target.targetScreen = a.screen || null;
        target.anchorX = (typeof a.x === "number") ? Math.round(a.x) : -1;
        target.anchorWidth = (typeof a.width === "number") ? Math.round(a.width) : 0;
        target.anchorHeight = (typeof a.height === "number") ? Math.round(a.height) : Prefs.barHeight;
        target.screenWidth = (typeof a.screenWidth === "number" && a.screenWidth > 0) ? Math.round(a.screenWidth) : 1920;
    }

    function togglePanel(name, anchor) {
        if (root.activePanel === name) {
            root.activePanel = "";
            return;
        }
        root.applyAnchor(name, anchor);
        root.activePanel = name;
    }

    function openPanel(name, anchor) {
        root.applyAnchor(name, anchor);
        root.activePanel = name;
    }

    function closePanel(name) {
        if (root.activePanel === name)
            root.activePanel = "";
    }

    function closeAllPanels() {
        root.activePanel = "";
        if (shotOverlay.open)
            shotOverlay.closeOverlay();
    }

    function triggerLock() {
        root.closeAllPanels();
        settingsHub.open = false;
        const b = root.findBar(root.lastAnchorScreen);
        const anchor = (b && typeof b.anchorFor === "function") ? b.anchorFor("clock") : null;
        lockScreen.beginLock(anchor);
    }

    function openDrawerMode(mode) {
        if (root.activePanel === "drawer") {
            root.activePanel = "";
            return;
        }
        root.activePanel = "drawer";
    }

    function triggerLauncher() {
        if (Prefs.launcherMode === "dock-drawer") {
            root.openDrawerMode("apps");
            return;
        }
        root.closeAllPanels();
        Quickshell.execDetached(["rofi", "-show", "drun", "-theme", Quickshell.env("HOME") + "/.config/rofi/launcher.rasi"]);
    }

    // Eagerly initialize core singletons
    Component.onCompleted: {
        void Prefs.loaded;
        void Theme.paletteLoaded;
        void HyprService.activeWorkspaceId;
        void ThemeBridge.busy;
        void AudioService.masterVolumePct;
        void MediaService.hasPlayer;
        void KdeConnectService.available;
        void SoundService.soundsDir;
        void HardwareService.dndPaused;
        void WeatherService.loaded;
        void WallpaperService.scanning;
        void CavaService.active;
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

            onLauncherRequested: root.triggerLauncher()
            onOverviewRequested: root.togglePanel("overview")
            onClockRequested: (anchor) => root.togglePanel("clock", anchor)
            onMediaRequested: (anchor) => root.togglePanel("media", anchor)
            onNotifRequested: (anchor) => root.togglePanel("notif", anchor)
            onAudioRequested: (anchor) => root.togglePanel("audio", anchor)
            onControlRequested: (anchor) => root.togglePanel("control", anchor)
            onSettingsRequested: {
                root.closeAllPanels();
                settingsHub.open = !settingsHub.open;
            }
            onPowerRequested: (anchor) => root.togglePanel("power", anchor)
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

    // === Phase 2 Popups (Lucid pill->panel morph) ===
    ControlCenter {
        id: controlCenter
        open: root.activePanel === "control"
        onCloseRequested: root.closePanel("control")
        onOpenAudioMixer: root.openPanel("audio")
        onOpenMediaPlayer: root.openPanel("media")
        onOpenPowerMenu: root.openPanel("power")
        onOpenDropZone: root.openPanel("dropzone")
    }

    PhoneDropZone {
        id: phoneDropZone
        open: root.activePanel === "dropzone"
        onCloseRequested: root.closePanel("dropzone")
    }

    AudioMixerPanel {
        id: audioMixer
        open: root.activePanel === "audio"
        onCloseRequested: root.closePanel("audio")
    }

    MediaPlayerPanel {
        id: mediaPlayer
        open: root.activePanel === "media"
        onCloseRequested: root.closePanel("media")
    }

    ClockPanel {
        id: clockPanel
        open: root.activePanel === "clock"
        onCloseRequested: root.closePanel("clock")
    }

    NotifPanel {
        id: notifPanel
        open: root.activePanel === "notif"
        onCloseRequested: root.closePanel("notif")
    }

    PowerPanel {
        id: powerPanel
        open: root.activePanel === "power"
        onCloseRequested: root.closePanel("power")
        onLockRequested: root.triggerLock()
    }

    // === Native Quickshell Session Lock Screen (ClockPill -> Fullscreen morph + PAM) ===
    LockScreen {
        id: lockScreen
    }

    // === Phase 3 & 4 Overlays & Windows ===
    DockDrawer {
        id: dockDrawer
        open: root.activePanel === "drawer"
        onCloseRequested: root.closeAllPanels()
    }

    WorkspaceOverview {
        id: workspaceOverview
        open: root.activePanel === "overview"
        onCloseRequested: root.closeAllPanels()
    }

    EditLayer {
        id: editLayer
        open: root.activePanel === "edit"
        onCloseRequested: root.closeAllPanels()
    }

    ShotOverlay {
        id: shotOverlay
        onCloseRequested: {}
    }

    SettingsHub {
        id: settingsHub
        onOpenDrawer: (m) => root.openDrawerMode(m)
        onOpenOverview: root.openPanel("overview")
        onOpenEditMode: root.openPanel("edit")
        onOpenShotOverlay: {
            root.closeAllPanels();
            shotOverlay.begin();
        }
        onRunInstantShot: shotOverlay.instantFullscreen()
        onOpenAudioMixer: root.openPanel("audio")
        onOpenMediaPlayer: root.openPanel("media")
        onOpenDropZone: {
            settingsHub.open = false;
            root.openPanel("dropzone");
        }
        onTestLockScreen: root.triggerLock()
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
        function open(): void { controlCenter.page = "main"; root.openPanel("control"); }
        function close(): void { if (root.activePanel === "control") root.closeAllPanels(); }
        function openPage(page: string): void {
            if (page === "audio") { root.openPanel("audio"); return; }
            if (page === "main" || page === "huion" || page === "bluetooth" || page === "kdeconnect")
                controlCenter.page = page;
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
            if (root.activePanel === "control" && controlCenter.page === "kdeconnect") {
                root.closeAllPanels();
                return;
            }
            controlCenter.page = "kdeconnect";
            root.openPanel("control");
        }

        function open(): void {
            controlCenter.page = "kdeconnect";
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
        function toggleBoost(): void { AudioService.toggleBoost(); }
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
            if (tab === "today" || tab === "calendar")
                clockPanel.activeTab = tab;
            root.openPanel("clock");
        }
    }

    IpcHandler {
        target: "notif"

        function toggle(): void { root.togglePanel("notif"); }
        function toggleDnd(): void { HardwareService.toggleDnd(); }
    }

    IpcHandler {
        target: "power"

        function toggle(): void { root.togglePanel("power"); }
    }

    IpcHandler {
        target: "launcher"

        function toggle(): void { root.triggerLauncher(); }
        function open(): void { root.openDrawerMode("apps"); }
        function close(): void { if (root.activePanel === "drawer") root.closeAllPanels(); }
    }

    IpcHandler {
        target: "wallpaper"

        function toggle(): void { root.openDrawerMode("wallpapers"); }
        function open(): void { root.activePanel = "drawer"; }
        function close(): void { if (root.activePanel === "drawer") root.closeAllPanels(); }
    }

    IpcHandler {
        target: "workspaces"

        function toggle(): void { root.togglePanel("overview"); }
        function open(): void { root.openPanel("overview"); }
        function close(): void { if (root.activePanel === "overview") root.closeAllPanels(); }
    }

    IpcHandler {
        target: "shot"

        function open(): void {
            root.closeAllPanels();
            shotOverlay.begin();
        }
        function instant(): void {
            shotOverlay.instantFullscreen();
        }
        function close(): void {
            shotOverlay.closeOverlay();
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
            settingsHub.open = !settingsHub.open;
        }
        function open(): void {
            root.closeAllPanels();
            settingsHub.open = true;
        }
        function close(): void {
            settingsHub.open = false;
        }
        function openPage(p: string): void {
            root.closeAllPanels();
            const map = {
                "appearance": "appearance",
                "launcher": "appearance",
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
                settingsHub.page = map[p];
            settingsHub.open = true;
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
            settingsHub.open = false;
        }

        function status(): string {
            return JSON.stringify({
                barEnabled: root.barEnabled,
                barStyle: Prefs.barStyle,
                barPosition: Prefs.barPosition,
                activePanel: root.activePanel,
                hubOpen: settingsHub.open,
                paletteLoaded: Theme.paletteLoaded,
                boostEnabled: AudioService.boostEnabled,
                launcherMode: Prefs.launcherMode,
                widgetsEnabled: Prefs.widgetsEnabled,
                cavaEnabled: Prefs.cavaEnabled
            });
        }
    }
}
