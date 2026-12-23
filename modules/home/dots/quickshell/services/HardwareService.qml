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
    readonly property string replayCtl: ewwScripts + "/replay-ctl.sh"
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
    property string recSub: "Ready · 60fps"
    property int recSeconds: 0
    property real _recStartEpoch: 0
    readonly property string recElapsed: root.formatRecTime(root.recSeconds)
    property bool wifiOn: false
    property string wifiLabel: "Off"
    property bool netOnline: false
    property string netIface: "Network"
    property bool keepAwake: false
    property bool gameMode: false
    property bool phoneConnected: false

    function formatRecTime(sec) {
        const s = Math.max(0, Math.floor(sec || 0));
        const m = Math.floor(s / 60);
        const r = s % 60;
        return (m < 10 ? "0" : "") + m + ":" + (r < 10 ? "0" : "") + r;
    }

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

    // Lightweight recording state monitor (keeps bar RecPill in sync even when CC is closed)
    Timer {
        id: recProbeTimer
        interval: 2000
        repeat: true
        running: true
        onTriggered: root.refreshRecording()
    }

    // Smooth 1s live timer while screen recording is active
    Timer {
        id: recTickTimer
        interval: 1000
        repeat: true
        running: root.recOn
        onTriggered: {
            if (root._recStartEpoch > 0) {
                const nowSec = Math.floor(Date.now() / 1000);
                root.recSeconds = Math.max(0, Math.round(nowSec - root._recStartEpoch));
            } else {
                root.recSeconds = root.recSeconds + 1;
            }
            root.recSub = "Recording · " + root.recElapsed;
        }
    }

    Timer {
        id: recCheckSoonTimer
        interval: 550
        repeat: false
        onTriggered: root.refreshRecording()
    }

    Timer {
        id: postActionTimer
        interval: 260
        repeat: false
        onTriggered: {
            root.refreshControl();
            root.refreshNotifs();
            root.refreshRecording();
            if (root.btOpen)
                root.refreshBluetooth();
        }
    }

    // Hardware gauges: direct live read of /proc/stat, /proc/meminfo (MemTotal - MemAvailable),
    // df /, hwmon CPU temp, and AMD sysfs / nvidia-smi GPU telemetry (never reads stale Eww cache).
    Process {
        id: hwProc
        command: [
            "sh", "-c",
            "export LC_NUMERIC=C; " +
            "cpu=$(head -n1 /proc/stat 2>/dev/null | awk '{u=$2+$3+$4+$7+$8; t=u+$5+$6; print t, $5+$6}'); " +
            "ram=$(awk '/^MemTotal:/{t=$2} /^MemAvailable:/{a=$2} END{if(t>0){u=t-a; if(u<0)u=0; printf \"%d|%.1f GiB / %.1f GiB\", int((u*100/t)+0.5), u/1048576, t/1048576} else printf \"0|0.0 GiB / 0.0 GiB\"}' /proc/meminfo 2>/dev/null || echo '0|0.0 GiB / 0.0 GiB'); " +
            "ram_pct=${ram%%|*}; ram_label=${ram#*|}; " +
            "disk=$(timeout 2 df -B1 / 2>/dev/null | awk 'NR==2 && $2>0 {printf \"%d|%.1f GiB / %.1f GiB\", int(($3*100/$2)+0.5), $3/1073741824, $2/1073741824}'); " +
            "[ -z \"$disk\" ] && disk='0|0.0 GiB / 0.0 GiB'; " +
            "disk_pct=${disk%%|*}; disk_label=${disk#*|}; " +
            "cpu_temp=0; " +
            "for hw in /sys/class/hwmon/hwmon*; do " +
            "  n=$(cat \"$hw/name\" 2>/dev/null || echo ''); " +
            "  case \"$n\" in k10temp|zenpower|coretemp|cpu_thermal) " +
            "    for t in \"$hw\"/temp1_input \"$hw\"/temp2_input; do " +
            "      if [ -f \"$t\" ]; then raw=$(tr -dc '0-9' < \"$t\" 2>/dev/null); if [ -n \"$raw\" ] && [ \"$raw\" -gt 0 ]; then cpu_temp=$((raw / 1000)); break 2; fi; fi; " +
            "    done ;; " +
            "  esac; " +
            "done; " +
            "gpu_name='GPU'; gpu_util=0; gpu_temp=0; " +
            "if command -v nvidia-smi >/dev/null 2>&1; then " +
            "  nv=$(timeout 2 nvidia-smi --query-gpu=name,utilization.gpu,temperature.gpu --format=csv,noheader,nounits 2>/dev/null | head -n 1 || true); " +
            "  if [ -n \"$nv\" ]; then " +
            "    gpu_name=$(printf '%s' \"$nv\" | awk -F, '{gsub(/NVIDIA GeForce /,\"\",$1); gsub(/^[ \t]+|[ \t]+$/,\"\",$1); print $1}'); " +
            "    gpu_util=$(printf '%s' \"$nv\" | awk -F, '{gsub(/[^0-9]/,\"\",$2); print ($2==\"\"?0:$2)}'); " +
            "    gpu_temp=$(printf '%s' \"$nv\" | awk -F, '{gsub(/[^0-9]/,\"\",$3); print ($3==\"\"?0:$3)}'); " +
            "  fi; " +
            "fi; " +
            "if [ \"$gpu_name\" = 'GPU' ]; then " +
            "  for card in /sys/class/drm/card[0-9]/device; do " +
            "    if [ -f \"$card/gpu_busy_percent\" ]; then " +
            "      gpu_name='AMD Radeon'; " +
            "      gpu_util=$(tr -dc '0-9' < \"$card/gpu_busy_percent\" 2>/dev/null || echo 0); [ -z \"$gpu_util\" ] && gpu_util=0; " +
            "      for t in \"$card\"/hwmon/hwmon*/temp1_input; do " +
            "        if [ -f \"$t\" ]; then raw=$(tr -dc '0-9' < \"$t\" 2>/dev/null); [ -n \"$raw\" ] && gpu_temp=$((raw / 1000)); break; fi; " +
            "      done; break; " +
            "    fi; " +
            "  done; " +
            "fi; " +
            "jq -cn --arg cpu \"$cpu\" --argjson ct \"${cpu_temp:-0}\" --argjson rp \"${ram_pct:-0}\" --arg rl \"$ram_label\" --argjson dp \"${disk_pct:-0}\" --arg dl \"$disk_label\" --arg gn \"$gpu_name\" --argjson gu \"${gpu_util:-0}\" --argjson gt \"${gpu_temp:-0}\" " +
            "'{cpu_raw:$cpu, cpu_temp:$ct, ram_pct:$rp, ram_label:$rl, disk_pct:$dp, disk_label:$dl, gpu_name:$gn, gpu_util:$gu, gpu_temp:$gt}'"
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
                    if (typeof obj.cpu_temp === "number") root.cpuTemp = Math.round(obj.cpu_temp);
                    if (typeof obj.ram_pct === "number") root.ramPct = Math.max(0, Math.min(100, Math.round(obj.ram_pct)));
                    if (typeof obj.ram_label === "string") root.ramLabel = obj.ram_label;
                    if (typeof obj.disk_pct === "number") root.diskPct = Math.max(0, Math.min(100, Math.round(obj.disk_pct)));
                    if (typeof obj.disk_label === "string") root.diskLabel = obj.disk_label;
                    if (typeof obj.gpu_util === "number") root.gpuUtil = Math.max(0, Math.min(100, Math.round(obj.gpu_util)));
                    if (typeof obj.gpu_temp === "number") root.gpuTemp = Math.round(obj.gpu_temp);
                    if (typeof obj.gpu_name === "string") root.gpuName = obj.gpu_name;
                } catch (e) {
                }
            }
        }
    }

    // Lightweight live screen recording probe (gpu-screen-recorder + start timestamp)
    Process {
        id: recProbeProc
        command: [
            "sh", "-c",
            "if pgrep -f '(^|/)gpu-screen-recorder([[:space:]]|$)' >/dev/null 2>&1; then " +
            "  now=$(date +%s); start=''; " +
            "  [ -r /tmp/arzon-replay-gsr.start ] && read -r start < /tmp/arzon-replay-gsr.start; " +
            "  case \"$start\" in ''|*[!0-9]*) start=$now ;; esac; " +
            "  printf '1 %s %s\\n' \"$start\" \"$now\"; " +
            "else printf '0 0 0\\n'; fi"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = text.trim();
                if (!raw)
                    return;
                const parts = raw.split(/\s+/);
                const active = parts[0] === "1";
                if (active) {
                    const startEpoch = parseInt(parts[1], 10) || 0;
                    const nowEpoch = parseInt(parts[2], 10) || Math.floor(Date.now() / 1000);
                    root._recStartEpoch = startEpoch > 0 ? startEpoch : nowEpoch;
                    root.recSeconds = Math.max(0, nowEpoch - root._recStartEpoch);
                    root.recOn = true;
                    root.recSub = "Recording · " + root.recElapsed;
                } else {
                    root.recOn = false;
                    root.recSeconds = 0;
                    root._recStartEpoch = 0;
                    root.recSub = "Ready · 60fps";
                }
            }
        }
    }

    // Control info (Brightness, Night Light, Huion, Rec, Wi-Fi/Network, Game Mode, Keep Awake)
    Process {
        id: ctrlProc
        command: ["sh", "-c", "rm -f /tmp/arzon-wl-cache-control.json; exec \"$1\"", "_", root.controlInfo]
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
                    if (!o.rec_on) {
                        root.recOn = false;
                        root.recSub = o.rec_sub || "Ready · 60fps";
                    } else if (!root.recOn) {
                        root.refreshRecording();
                    }
                    root.wifiOn = !!o.wifi_on;
                    root.wifiLabel = o.wifi_label || (root.wifiOn ? "On" : "Off");
                    root.netOnline = !!o.net_online;
                    root.netIface = o.net_iface || "Network";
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

    function refreshRecording() {
        if (!recProbeProc.running) recProbeProc.running = true;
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
        recCheckSoonTimer.restart();
        postActionTimer.restart();
    }

    function stopRecording() {
        Quickshell.execDetached([root.replayCtl, "stop"]);
        recCheckSoonTimer.restart();
        postActionTimer.restart();
    }

    function toggleWifi() {
        Quickshell.execDetached([root.controlCtl, "wifi-toggle"]);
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
        root.refreshRecording();
    }
}
