pragma Singleton

import QtQuick
import Quickshell
import ".."

// Shared desktop wall clocks: minute precision by default (zero 1s wakeups on idle)
// with on-demand second precision enabled only while a consumer actually needs seconds.
Singleton {
    id: root

    property var secondConsumers: []
    readonly property bool gamingQuiet: (Prefs.autoPauseFullscreen && HyprService.activeFullscreen) || HardwareService.gameMode
    readonly property bool interactiveSeconds: root.secondConsumers.indexOf("lock-screen") >= 0
                                            || root.secondConsumers.indexOf("clock-panel") >= 0
    readonly property bool secondsEnabled: root.interactiveSeconds
                                        || (!root.gamingQuiet && (Prefs.clockSeconds || root.secondConsumers.length > 0))
    readonly property date date: minuteClock.date
    readonly property date secondDate: root.secondsEnabled ? secondsClock.date : minuteClock.date
    readonly property string dayKey: Qt.formatDate(root.date, "yyyy-MM-dd")

    function setSecondPrecision(owner, wanted) {
        const key = String(owner || "");
        if (!key)
            return;
        const idx = root.secondConsumers.indexOf(key);
        if (wanted && idx < 0) {
            root.secondConsumers = root.secondConsumers.concat([key]);
        } else if (!wanted && idx >= 0) {
            const next = root.secondConsumers.slice();
            next.splice(idx, 1);
            root.secondConsumers = next;
        }
    }

    SystemClock {
        id: minuteClock
        precision: SystemClock.Minutes
    }

    SystemClock {
        id: secondsClock
        precision: SystemClock.Seconds
        enabled: root.secondsEnabled
    }
}
