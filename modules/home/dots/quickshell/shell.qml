//@ pragma Env QSG_DISTANCEFIELD_ANTIALIASING=gray

import QtQuick
import Quickshell
import Quickshell.Io
import "."
import "./bar"
import "./panels"
import "./services"

ShellRoot {
    id: root

    property bool barEnabled: true
    // Single active popup coordination: "" | "control" | "audio" | "media" | "clock" | "notif" | "power"
    property string activePanel: ""

    function togglePanel(name) {
        root.activePanel = (root.activePanel === name) ? "" : name;
    }

    function openPanel(name) {
        root.activePanel = name;
    }

    function closeAllPanels() {
        root.activePanel = "";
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
    }

    // One top/bottom bar per active monitor (DP-2 + HDMI-A-1)
    Variants {
        id: bars
        model: Quickshell.screens

        BarWindow {
            required property var modelData
            targetScreen: modelData
            barVisible: root.barEnabled

            onLauncherRequested: Quickshell.execDetached([Quickshell.env("HOME") + "/.config/hypr/scripts/shell-ipc.sh", "launcher"])
            onOverviewRequested: Quickshell.execDetached([Quickshell.env("HOME") + "/.config/hypr/scripts/shell-ipc.sh", "workspaces"])
            onClockRequested: root.togglePanel("clock")
            onMediaRequested: root.togglePanel("media")
            onNotifRequested: root.togglePanel("notif")
            onAudioRequested: root.togglePanel("audio")
            onControlRequested: root.togglePanel("control")
            onSettingsRequested: Quickshell.execDetached([Quickshell.env("HOME") + "/.config/eww-wayland/scripts/popup-toggle.sh", "arzon-settings"])
            onPowerRequested: root.togglePanel("power")
        }
    }

    // === Phase 2 Native QML Panels ===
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

    // === Central IPC Targets (one handler per shell, not per monitor) ===
    IpcHandler {
        target: "bar"

        function toggle(): void {
            root.barEnabled = !root.barEnabled;
        }

        function setStyle(style: string): void {
            if (style === "islands" || style === "capsule" || style === "full")
                Prefs.set("barStyle", style);
        }

        function cycleStyle(): void {
            Prefs.cycleBarStyle();
        }

        function setPosition(pos: string): void {
            if (pos === "top" || pos === "bottom")
                Prefs.set("barPosition", pos);
        }

        function getStyle(): string {
            return Prefs.barStyle;
        }
    }

    IpcHandler {
        target: "controlcentre"

        function toggle(): void {
            root.togglePanel("control");
        }

        function open(): void {
            controlCenter.page = "main";
            root.openPanel("control");
        }

        function close(): void {
            if (root.activePanel === "control")
                root.closeAllPanels();
        }

        function openPage(page: string): void {
            if (page === "audio") {
                root.openPanel("audio");
                return;
            }
            if (page === "main" || page === "huion" || page === "bluetooth")
                controlCenter.page = page;
            root.openPanel("control");
        }
    }

    IpcHandler {
        target: "audio"

        function toggle(): void {
            root.togglePanel("audio");
        }

        function toggleBoost(): void {
            AudioService.toggleBoost();
        }
    }

    IpcHandler {
        target: "media"

        function toggle(): void {
            root.togglePanel("media");
        }

        function playPause(): void {
            MediaService.playPause();
        }

        function next(): void {
            MediaService.next();
        }

        function prev(): void {
            MediaService.prev();
        }
    }

    IpcHandler {
        target: "clock"

        function toggle(): void {
            root.togglePanel("clock");
        }

        function openTab(tab: string): void {
            if (tab === "today" || tab === "calendar")
                clockPanel.activeTab = tab;
            root.openPanel("clock");
        }
    }

    IpcHandler {
        target: "notif"

        function toggle(): void {
            root.togglePanel("notif");
        }

        function toggleDnd(): void {
            HardwareService.toggleDnd();
        }
    }

    IpcHandler {
        target: "power"

        function toggle(): void {
            root.togglePanel("power");
        }
    }

    IpcHandler {
        target: "theme"

        function applyWallpaper(path: string): void {
            ThemeBridge.applyWallpaper(path);
        }

        function sync(): void {
            ThemeBridge.syncCurrent();
        }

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
            Quickshell.execDetached([Quickshell.env("HOME") + "/.config/eww-wayland/scripts/popup-toggle.sh", "close"]);
        }

        function status(): string {
            return JSON.stringify({
                barEnabled: root.barEnabled,
                barStyle: Prefs.barStyle,
                barPosition: Prefs.barPosition,
                activePanel: root.activePanel,
                paletteLoaded: Theme.paletteLoaded,
                boostEnabled: AudioService.boostEnabled,
                launcherMode: Prefs.launcherMode
            });
        }
    }
}
