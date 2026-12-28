pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."

// Native Wayland idle manager built on Quickshell.Wayland.IdleMonitor (ext-idle-notify).
// Replaces hypridle cleanly with native Quickshell LockScreen (10 min) + DPMS off/on (15 min),
// honoring Wayland idle inhibitors, fullscreen apps, Game Mode, and the Keep Awake toggle.
Singleton {
    id: root

    property bool stayAwake: false
    property bool dpmsOff: false
    readonly property bool active: true
    readonly property int lockTimeoutSec: 600
    readonly property int dpmsTimeoutSec: 900

    readonly property bool idleAllowed: !root.stayAwake && !HardwareService.gameMode && !HyprService.activeFullscreen

    signal lockRequested()

    function setStayAwake(enabled, showOsd) {
        const next = !!enabled;
        if (root.stayAwake === next)
            return;
        root.stayAwake = next;
        if (showOsd)
            OsdService.showMessage(next ? "󰅶" : "󰒲", next ? "Keep Awake On" : "Keep Awake Off",
                next ? "Idle lock & DPMS paused" : "Idle timers active", next, false, 1500);
    }

    function toggleStayAwake(showOsd) {
        root.setStayAwake(!root.stayAwake, showOsd !== false);
    }

    // Stage 1 (10 min): pause active media players and trigger native Quickshell PAM LockScreen
    IdleMonitor {
        id: lockMonitor
        timeout: root.lockTimeoutSec
        enabled: root.idleAllowed
        respectInhibitors: true
        onIsIdleChanged: {
            if (isIdle && root.idleAllowed) {
                Quickshell.execDetached(["sh", "-c", "command -v playerctl >/dev/null 2>&1 && playerctl -a pause >/dev/null 2>&1 || true"]);
                root.lockRequested();
            }
        }
    }

    // Stage 2 (15 min): turn displays off via Hyprland DPMS and restore immediately on activity
    IdleMonitor {
        id: dpmsMonitor
        timeout: root.dpmsTimeoutSec
        enabled: root.idleAllowed || root.dpmsOff
        respectInhibitors: true
        onIsIdleChanged: {
            if (isIdle && root.idleAllowed) {
                root.dpmsOff = true;
                HyprService.dispatch("dpms off");
            } else if (!isIdle && root.dpmsOff) {
                root.dpmsOff = false;
                HyprService.dispatch("dpms on");
            }
        }
    }
}
