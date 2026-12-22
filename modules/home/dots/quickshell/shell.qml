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
import "./services"

ShellRoot {
    id: root

    property bool barEnabled: true
    // Single active overlay/popup coordination:
    // "" | "control" | "audio" | "media" | "clock" | "notif" | "power" | "drawer" | "overview" | "edit"
    property string activePanel: ""

    function togglePanel(name) {
        root.activePanel = (root.activePanel === name) ? "" : name;
    }

    function openPanel(name) {
        root.activePanel = name;
    }

    function closeAllPanels() {
        root.activePanel = "";
        if (shotOverlay.open)
            shotOverlay.closeOverlay();
    }

    function openDrawerMode(mode) {
        if (root.activePanel === "drawer" && dockDrawer.mode === mode) {
            root.activePanel = "";
            return;
        }
        dockDrawer.mode = mode;
        root.activePanel = "drawer";
    }

    function triggerLauncher() {
        if (Prefs.launcherMode === "dock-drawer") {
            root.openDrawerMode("apps");
        } else {
            root.closeAllPanels();
            Quickshell.execDetached(["rofi", "-show", "drun", "-theme", Quickshell.env("HOME") + "/.config/rofi/launcher.rasi"]);
        }
    }

    // Eagerly initialize core singletons
    Component.onCompleted: {
        void Prefs.loaded;
        void Theme.paletteLoaded;
        void HyprService.activeWorkspaceId;
        void ThemeBridge.busy;
        void AudioService.masterVolumePct;
        void MediaService.hasPlayer;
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

            onLauncherRequested: root.triggerLauncher()
            onOverviewRequested: root.togglePanel("overview")
            onClockRequested: root.togglePanel("clock")
            onMediaRequested: root.togglePanel("media")
            onNotifRequested: root.togglePanel("notif")
            onAudioRequested: root.togglePanel("audio")
            onControlRequested: root.togglePanel("control")
            onSettingsRequested: {
                root.closeAllPanels();
                settingsHub.open = !settingsHub.open;
            }
            onPowerRequested: root.togglePanel("power")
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

    // === Phase 2 Popups ===
    ControlCenter {
        id: controlCenter
        open: root.activePanel === "control"
        onCloseRequested: root.closeAllPanels()
        onOpenAudioMixer: root.openPanel("audio")
        onOpenMediaPlayer: root.openPanel("media")
        onOpenPowerMenu: root.openPanel("power")
    }

    AudioMixerPanel {
        id: audioMixer
        open: root.activePanel === "audio"
        onCloseRequested: root.closeAllPanels()
    }

    MediaPlayerPanel {
        id: mediaPlayer
        open: root.activePanel === "media"
        onCloseRequested: root.closeAllPanels()
    }

    ClockPanel {
        id: clockPanel
        open: root.activePanel === "clock"
        onCloseRequested: root.closeAllPanels()
    }

    NotifPanel {
        id: notifPanel
        open: root.activePanel === "notif"
        onCloseRequested: root.closeAllPanels()
    }

    PowerPanel {
        id: powerPanel
        open: root.activePanel === "power"
        onCloseRequested: root.closeAllPanels()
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
            if (page === "main" || page === "huion" || page === "bluetooth")
                controlCenter.page = page;
            root.openPanel("control");
        }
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
        function open(): void { dockDrawer.mode = "wallpapers"; root.openPanel("drawer"); }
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
            if (p === "appearance" || p === "bar" || p === "launcher" || p === "widgets" || p === "weather" || p === "hardware" || p === "shot")
                settingsHub.page = p;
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
            Quickshell.execDetached([Quickshell.env("HOME") + "/.config/eww-wayland/scripts/popup-toggle.sh", "close"]);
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
