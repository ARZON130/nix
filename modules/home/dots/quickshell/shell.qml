//@ pragma Env QSG_DISTANCEFIELD_ANTIALIASING=gray

import QtQuick
import Quickshell
import Quickshell.Io
import "."
import "./bar"
import "./services"

ShellRoot {
    id: root

    property bool barEnabled: true

    // Eagerly initialize core singletons
    Component.onCompleted: {
        void Prefs.loaded;
        void Theme.paletteLoaded;
        void HyprService.activeWorkspaceId;
        void ThemeBridge.busy;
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
            onClockRequested: Quickshell.execDetached([Quickshell.env("HOME") + "/.config/eww-wayland/scripts/popup-toggle.sh", "arzon-cal"])
            onControlRequested: Quickshell.execDetached([Quickshell.env("HOME") + "/.config/eww-wayland/scripts/popup-toggle.sh", "arzon-control"])
            onSettingsRequested: Quickshell.execDetached([Quickshell.env("HOME") + "/.config/eww-wayland/scripts/popup-toggle.sh", "arzon-settings"])
            onPowerRequested: Quickshell.execDetached([Quickshell.env("HOME") + "/.config/eww-wayland/scripts/popup-toggle.sh", "arzon-power"])
        }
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
            Quickshell.execDetached([Quickshell.env("HOME") + "/.config/eww-wayland/scripts/popup-toggle.sh", "close"]);
        }

        function status(): string {
            return JSON.stringify({
                barEnabled: root.barEnabled,
                barStyle: Prefs.barStyle,
                barPosition: Prefs.barPosition,
                paletteLoaded: Theme.paletteLoaded,
                launcherMode: Prefs.launcherMode
            });
        }
    }
}
