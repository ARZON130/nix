pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Hardware gauges (CPU, RAM, Disk, GPU/Temp), Control Center state (Brightness, Night Light,
// Huion Drawing Mode, Recording, Bluetooth) and Dunst Notifications/DND bridge.
Singleton {
    id: root

    readonly property string homeDir: Quickshell.env("HOME")
    readonly property string ewwScripts: homeDir + "/.config/eww-wayland/scripts"
    readonly property string controlCtl: ewwScripts + "/control-ctl.sh"
    readonly property string controlInfo: ewwScripts + "/control-info.sh"
    readonly property string btInfoScript: ewwScripts + "/bt-info.sh"
    readonly property string btCtlScript: ewwScripts + "/bt-ctl.sh"
    readonly property string notifCtlScript: ewwScripts + "/notif-ctl.sh"
    readonly property string gpuInfoScript: homeDir + "/.config/eww/scripts/gpu-info.sh"
    readonly property string clipboardScript: ewwScripts + "/clipboard-picker.sh"

    // Demand flags (only poll heavy telemetry while panels are open!)
    property bool ccOpen: false
    property bool btOpen: false
    property bool notifOpen: false
    property bool draggingBrightness: false

    // 4 Desktop hardware gauges (CPU, RAM, Disk, GPU/Temp)
    property int cpuPct: 0
    property int cpuTemp: 0
    property int ramPct: 0
    property string ramLabel: ""
    property int diskPct: 0
    property string diskLabel: ""
    property int gpuUtil: 0
    property int gpuTemp: 0
    property string gpuName: "GPU"

    // Control Center / Huion / Display / Quick controls
    property int brightness: 80
    property bool nightLightOn: false
    property int nightLightLevel: 3
    property string nightLightLabel: "Off"
    property bool huionOn: false
    property bool huionConnected: false
    property string huionStatus: "Disconnected"
    property bool huionMapped: false
    property string huionDisplayMode: "extend"
    property string huionRotation: "0"
    property bool drawingMode: false
    property bool recOn: false
    property string recSub: "Idle"
    property bool keepAwake: false
    property bool gameMode: false
    property bool phoneConnected: false

    // Bluetooth subpage
    property bool btAvailable: true
    property bool btPowered: false
    property bool btScanning: false
    property int btConnectedCount: 0
    property string btActiveName: "Off"
    property var btDevices: []

    // Notifications & DND (dunstctl)
    property bool dndPaused: false
    property int notifCount: 0
    property var notifications: []

    property real _prevCpuTotal: 0
    property real _prevCpuIdle: 0

    onCcOpenChanged: {
        if (root.ccOpen) {
            root.refreshControl();
            root.refreshHardware();
        }
    }

    onBtOpenChanged: {
        if (root.btOpen)
            root.refreshBluetooth();
    }

    onNotifOpenChanged: {
        if (root.notifOpen)
            root.refreshNotifs();
    }

    Timer {
        id: hwTimer
        interval: 2200
        repeat: true
        running: root.ccOpen
        onTriggered: {
            root.refreshHardware();
            root.refreshControl();
        }
    }

    Timer {
        id: btTimer
        interval: 2500
        repeat: true
        running: root.ccOpen && root.btOpen
        onTriggered: root.refreshBluetooth()
    }

    // Lightweight bar notification badge check (every 3.5s, faster when panel open)
    Timer {
        id: notifTimer
        interval: root.notifOpen ? 1500 : 3500
        repeat: true
        running: true
        onTriggered: root.refreshNotifs()
    }

    Timer {
        id: postActionTimer
        interval: 260
        repeat: false
        onTriggered: {
            root.refreshControl();
            root.refreshNotifs();
            if (root.btOpen)
                root.refreshBluetooth();
        }
    }

    // Hardware gauges: /proc/stat + gpu-info.sh
    Process {
        id: hwProc
        command: [
            "sh", "-c",
            "cpu=$(head -n1 /proc/stat 2>/dev/null | awk '{u=$2+$3+$4+$7+$8; t=u+$5+$6; print t, $5+$6}'); " +
            "gpu=$(\"" + root.gpuInfoScript + "\" 2>/dev/null || echo '{}'); " +
            "jq -cn --arg cpu \"$cpu\" --argjson g \"$gpu\" '{cpu_raw:$cpu, gpu:$g}'"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = text.trim();
                if (!raw)
                    return;
                try {
                    const obj = JSON.parse(raw);
                    if (obj.cpu_raw) {
                        const parts = obj.cpu_raw.trim().split(/\s+/);
                        if (parts.length >= 2) {
                            const total = parseFloat(parts[0]) || 0;
                            const idle = parseFloat(parts[1]) || 0;
                            if (root._prevCpuTotal > 0 && total > root._prevCpuTotal) {
                                const dt = total - root._prevCpuTotal;
                                const di = idle - root._prevCpuIdle;
                                root.cpuPct = Math.max(0, Math.min(100, Math.round(((dt - di) / dt) * 100)));
                            }
                            root._prevCpuTotal = total;
                            root._prevCpuIdle = idle;
                        }
                    }
                    const g = obj.gpu || {};
                    if (typeof g.cpu_temp === "number") root.cpuTemp = Math.round(g.cpu_temp);
                    if (typeof g.ram_pct === "number") root.ramPct = Math.max(0, Math.min(100, Math.round(g.ram_pct)));
                    if (typeof g.ram_label === "string") root.ramLabel = g.ram_label;
                    if (typeof g.disk_pct === "number") root.diskPct = Math.max(0, Math.min(100, Math.round(g.disk_pct)));
                    if (typeof g.disk_label === "string") root.diskLabel = g.disk_label;
                    if (typeof g.gpu_util === "number") root.gpuUtil = Math.max(0, Math.min(100, Math.round(g.gpu_util)));
                    if (typeof g.gpu_temp === "number") root.gpuTemp = Math.round(g.gpu_temp);
                    if (typeof g.gpu_name === "string") root.gpuName = g.gpu_name;
                } catch (e) {
                }
            }
        }
    }

    // Control info (Brightness, Night Light, Huion, Rec, Game Mode, Keep Awake)
    Process {
        id: ctrlProc
        command: [root.controlInfo]
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = text.trim();
                if (!raw)
                    return;
                try {
                    const o = JSON.parse(raw);
                    if (!root.draggingBrightness && typeof o.brightness === "number")
                        root.brightness = Math.max(0, Math.min(100, Math.round(o.brightness)));
                    root.nightLightOn = !!o.nightlight_on;
                    root.nightLightLevel = (typeof o.nightlight_level === "number") ? Math.round(o.nightlight_level) : 3;
                    root.nightLightLabel = o.nightlight_label || (root.nightLightOn ? "On" : "Off");
                    root.huionOn = !!o.huion_on;
                    root.huionConnected = !!o.huion_connected;
                    root.huionStatus = o.huion_status || (root.huionOn ? "Active" : "Disconnected");
                    root.huionMapped = !!o.huion_mapped;
                    root.huionDisplayMode = o.huion_display_mode || "extend";
                    root.huionRotation = String(o.huion_rotation || "0");
                    root.drawingMode = !!o.drawing_mode;
                    root.recOn = !!o.rec_on;
                    root.recSub = o.rec_sub || "Idle";
                    root.keepAwake = !!o.keep_awake;
                    root.gameMode = !!o.game_mode;
                    root.phoneConnected = !!o.phone_connected;
                } catch (e) {
                }
            }
        }
    }

    // Bluetooth info
    Process {
        id: btProc
        command: [root.btInfoScript]
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = text.trim();
                if (!raw)
                    return;
                try {
                    const o = JSON.parse(raw);
                    root.btAvailable = (o.available !== false);
                    root.btPowered = !!o.powered;
                    root.btScanning = !!o.scanning;
                    root.btConnectedCount = o.connected_count || 0;
                    root.btActiveName = o.active_name || (root.btPowered ? "On" : "Off");
                    if (Array.isArray(o.devices))
                        root.btDevices = o.devices;
                } catch (e) {
                }
            }
        }
    }

    // Dunst notifications & DND
    Process {
        id: notifProc
        command: [
            "sh", "-c",
            "if ! command -v dunstctl >/dev/null 2>&1; then printf '{\"paused\":false,\"count\":0,\"items\":[]}\\n'; exit 0; fi; " +
            "p=$(timeout 1 dunstctl is-paused 2>/dev/null || echo false); " +
            "h=$(timeout 1.5 dunstctl history 2>/dev/null || echo '{}'); " +
            "[ -z \"$h\" ] && h='{}'; " +
            "jq -cn --arg p \"$p\" --argjson h \"$h\" '" +
            "  (($h.data[0] // []) | map({" +
            "    id: (.id.data // 0), " +
            "    app: (.appname.data // \"System\"), " +
            "    summary: (.summary.data // \"\"), " +
            "    body: (.body.data // \"\"), " +
            "    urgency: (.urgency.data // \"NORMAL\")" +
            "  }) | .[0:25]) as $items | " +
            "  {paused: ($p == \"true\"), count: ($items | length), items: $items}'"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = text.trim();
                if (!raw)
                    return;
                try {
                    const o = JSON.parse(raw);
                    root.dndPaused = !!o.paused;
                    root.notifCount = o.count || 0;
                    if (Array.isArray(o.items))
                        root.notifications = o.items;
                } catch (e) {
                }
            }
        }
    }

    function refreshHardware() {
        if (!hwProc.running) hwProc.running = true;
    }

    function refreshControl() {
        if (!ctrlProc.running) ctrlProc.running = true;
    }

    function refreshBluetooth() {
        if (!btProc.running) btProc.running = true;
    }

    function refreshNotifs() {
        if (!notifProc.running) notifProc.running = true;
    }

    function setBrightness(val) {
        const clamped = Math.max(5, Math.min(100, Math.round(val)));
        root.brightness = clamped;
        Quickshell.execDetached([root.controlCtl, "brightness-set", String(clamped)]);
    }

    function toggleNightLight() {
        root.nightLightOn = !root.nightLightOn;
        Quickshell.execDetached([root.controlCtl, "nightlight-toggle"]);
        postActionTimer.restart();
    }

    function setNightLight(lvl) {
        Quickshell.execDetached([root.controlCtl, "nightlight-set", String(Math.round(lvl))]);
        postActionTimer.restart();
    }

    function toggleHuion() {
        Quickshell.execDetached([root.controlCtl, "huion-toggle"]);
        postActionTimer.restart();
    }

    function toggleDrawingMode() {
        Quickshell.execDetached([root.controlCtl, "drawing-mode-toggle"]);
        postActionTimer.restart();
    }

    function setDisplayMode(mode) {
        Quickshell.execDetached([root.controlCtl, "display-mode", String(mode)]);
        postActionTimer.restart();
    }

    function setHuionRotation(rot) {
        Quickshell.execDetached([root.controlCtl, "huion-rotation", String(rot)]);
        postActionTimer.restart();
    }

    function mapHuion() {
        Quickshell.execDetached([root.controlCtl, "huion-map"]);
        postActionTimer.restart();
    }

    function toggleRecording() {
        Quickshell.execDetached([root.controlCtl, "rec-toggle"]);
        postActionTimer.restart();
    }

    function toggleKeepAwake() {
        Quickshell.execDetached([root.controlCtl, "keep-awake-toggle"]);
        postActionTimer.restart();
    }

    function toggleGameMode() {
        Quickshell.execDetached([root.controlCtl, "gamemode-toggle"]);
        postActionTimer.restart();
    }

    function openColorPicker() {
        Quickshell.execDetached([root.controlCtl, "color-picker"]);
    }

    function openClipboard() {
        Quickshell.execDetached([root.clipboardScript]);
    }

    function openNetworkConfig() {
        Quickshell.execDetached([root.controlCtl, "net-config"]);
    }

    function toggleDnd() {
        root.dndPaused = !root.dndPaused;
        Quickshell.execDetached([root.notifCtlScript, "dnd-toggle"]);
        postActionTimer.restart();
    }

    function clearNotifs() {
        root.notifications = [];
        root.notifCount = 0;
        Quickshell.execDetached([root.notifCtlScript, "clear-all"]);
        postActionTimer.restart();
    }

    function removeNotif(id) {
        Quickshell.execDetached([root.notifCtlScript, "remove", String(id)]);
        postActionTimer.restart();
    }

    function btTogglePower() {
        Quickshell.execDetached([root.btCtlScript, "power-toggle"]);
        postActionTimer.restart();
    }

    function btToggleScan() {
        Quickshell.execDetached([root.btCtlScript, "scan-toggle"]);
        postActionTimer.restart();
    }

    function btToggleDevice(mac) {
        Quickshell.execDetached([root.btCtlScript, "toggle-device", String(mac)]);
        postActionTimer.restart();
    }

    function powerAction(act) {
        Quickshell.execDetached([root.controlCtl, "power", String(act)]);
    }

    Component.onCompleted: {
        root.refreshNotifs();
        root.refreshHardware();
    }
}
