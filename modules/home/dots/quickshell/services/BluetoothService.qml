pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Native BlueZ / bluetoothctl singleton for Control Center Bluetooth subpage.
// Polls strictly while activeOpen is true and runs timed 15s discovery scans cleanly.
Singleton {
    id: root

    property bool activeOpen: false
    property bool hasAdapter: false
    property bool powered: false
    property bool scanning: false
    property bool busy: false
    property string statusMsg: ""
    property var devices: []       // [{ mac, name, connected, paired, battery, glyph, status }]
    property bool _btReady: false
    property int _prevConnectedCount: 0

    readonly property int connectedCount: {
        let c = 0;
        for (let i = 0; i < root.devices.length; i++) {
            if (root.devices[i].connected)
                c++;
        }
        return c;
    }

    readonly property string summary: {
        if (!root.hasAdapter) return "Unavailable";
        if (!root.powered) return "Off";
        if (root.connectedCount > 0) return root.connectedCount + " connected";
        return "On";
    }

    function setStatus(msg) {
        root.statusMsg = msg;
        if (msg !== "")
            statusClearTimer.restart();
    }

    onActiveOpenChanged: {
        if (root.activeOpen) {
            root.refresh();
        } else {
            postActionTimer.stop();
            if (probeProc.running)
                probeProc.running = false;
            root.busy = false;
            if (root.scanning)
                root.stopScan();
        }
    }

    Timer {
        id: pollTimer
        interval: 2500
        repeat: true
        running: root.activeOpen && !HyprService.screenLocked
        onTriggered: root.refresh()
    }

    Timer {
        id: scanStopTimer
        interval: 15000
        repeat: false
        onTriggered: root.stopScan()
    }

    Timer {
        id: statusClearTimer
        interval: 3500
        repeat: false
        onTriggered: root.statusMsg = ""
    }

    Timer {
        id: postActionTimer
        interval: 700
        repeat: false
        onTriggered: {
            if (root.activeOpen)
                root.refresh();
        }
    }

    function refresh() {
        if (probeProc.running)
            return;
        root.busy = true;
        probeProc.running = true;
    }

    Process {
        id: probeProc
        command: [
            "sh", "-c",
            "if ! command -v bluetoothctl >/dev/null 2>&1; then printf '{\"adapter\":false,\"powered\":false,\"scanning\":false,\"devices\":[]}\\n'; exit 0; fi; " +
            "show=$(timeout 2 bluetoothctl show 2>/dev/null || true); " +
            "if [ -z \"$show\" ] || printf '%s' \"$show\" | grep -qi 'No default controller'; then " +
            "  printf '{\"adapter\":false,\"powered\":false,\"scanning\":false,\"devices\":[]}\\n'; exit 0; " +
            "fi; " +
            "pow=0; printf '%s\\n' \"$show\" | grep -q 'Powered: yes' && pow=1; " +
            "disc=0; printf '%s\\n' \"$show\" | grep -q 'Discovering: yes' && disc=1; " +
            "devs=$(timeout 2 bluetoothctl devices 2>/dev/null | awk '/^Device /{mac=$2; $1=\"\"; $2=\"\"; sub(/^  /, \"\"); print mac\"\\t\"$0}' || true); " +
            "list_json=$(printf '%s\\n' \"$devs\" | while IFS=\"$(printf '\\t')\" read -r mac name; do " +
            "  [ -n \"$mac\" ] || continue; " +
            "  info=$(timeout 1.5 bluetoothctl info \"$mac\" 2>/dev/null || true); " +
            "  conn=0; printf '%s\\n' \"$info\" | grep -q 'Connected: yes' && conn=1; " +
            "  pair=0; printf '%s\\n' \"$info\" | grep -q 'Paired: yes' && pair=1; " +
            "  icon=$(printf '%s\\n' \"$info\" | awk -F': ' '/Icon:/{print $2; exit}' | tr -d '[:space:]'); " +
            "  bat=$(printf '%s\\n' \"$info\" | sed -n 's/.*Battery Percentage:.*(\\([0-9]*\\)).*/\\1/p' | head -n1); " +
            "  [ -z \"$bat\" ] && bat='-1'; " +
            "  glyph='󰂯'; " +
            "  case \"$icon\" in " +
            "    *headset*|*headphone*) glyph='󰋋' ;; " +
            "    *audio*|*speaker*) glyph='󰓃' ;; " +
            "    *phone*) glyph='󰄜' ;; " +
            "    *keyboard*) glyph='󰌌' ;; " +
            "    *mouse*) glyph='󰍽' ;; " +
            "    *gaming*|*joystick*) glyph='󰊗' ;; " +
            "  esac; " +
            "  st='Available'; [ \"$pair\" = '1' ] && st='Paired'; [ \"$conn\" = '1' ] && st='Connected'; " +
            "  printf '%s\\t%s\\t%s\\t%s\\t%s\\t%s\\t%s\\n' \"$mac\" \"${name:-$mac}\" \"$conn\" \"$pair\" \"$bat\" \"$glyph\" \"$st\"; " +
            "done | jq -R -s 'split(\"\\n\") | map(select(length > 0)) | map(split(\"\\t\") | {mac: .[0], name: .[1], connected: (.[2] == \"1\"), paired: (.[3] == \"1\"), battery: ((.[4] // \"-1\") | tonumber), glyph: .[5], status: .[6]}) | sort_by([(.connected | not), (.paired | not), (.name | ascii_downcase)])'); " +
            "[ -z \"$list_json\" ] && list_json='[]'; " +
            "jq -cn --argjson p \"$pow\" --argjson d \"$disc\" --argjson devs \"$list_json\" '{adapter:true, powered:($p==1), scanning:($d==1), devices:$devs}'"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                root.busy = false;
                const raw = text.trim();
                if (!raw)
                    return;
                try {
                    const o = JSON.parse(raw);
                    root.hasAdapter = !!o.adapter;
                    root.powered = !!o.powered;
                    if (!scanProc.running)
                        root.scanning = !!o.scanning;
                    if (Array.isArray(o.devices)) {
                        root.devices = o.devices;
                        let newConn = 0;
                        for (let i = 0; i < o.devices.length; i++) {
                            if (o.devices[i] && o.devices[i].connected)
                                newConn += 1;
                        }
                        if (root._btReady && newConn !== root._prevConnectedCount)
                            SoundService.playBluetooth(newConn > root._prevConnectedCount);
                        root._prevConnectedCount = newConn;
                        root._btReady = true;
                    }
                } catch (e) {
                }
            }
        }
    }

    Process {
        id: scanProc
        command: ["sh", "-c", "timeout 15 bluetoothctl --timeout 15 scan on >/dev/null 2>&1 || true"]
        onExited: {
            root.scanning = false;
            scanStopTimer.stop();
            root.refresh();
        }
    }

    function togglePower() {
        const next = root.powered ? "off" : "on";
        root.powered = !root.powered;
        if (next === "off")
            root.stopScan();
        Quickshell.execDetached(["bluetoothctl", "power", next]);
        root.setStatus(next === "on" ? "Enabling Bluetooth..." : "Bluetooth turned off");
        postActionTimer.restart();
    }

    function startScan() {
        if (!root.powered || root.scanning)
            return;
        root.scanning = true;
        root.setStatus("Scanning for 15s...");
        scanProc.running = true;
        scanStopTimer.restart();
        postActionTimer.restart();
    }

    function stopScan() {
        scanStopTimer.stop();
        if (scanProc.running)
            scanProc.running = false;
        if (root.scanning) {
            root.scanning = false;
            Quickshell.execDetached(["bluetoothctl", "scan", "off"]);
        }
    }

    function toggleScan() {
        if (root.scanning)
            root.stopScan();
        else
            root.startScan();
    }

    function deviceAction(mac, connected, paired, name) {
        const m = String(mac || "").trim();
        if (!m) return;
        const label = name || m;
        if (connected) {
            root.setStatus("Disconnecting " + label + "...");
            Quickshell.execDetached(["bluetoothctl", "disconnect", m]);
        } else if (paired) {
            root.setStatus("Connecting to " + label + "...");
            Quickshell.execDetached(["bluetoothctl", "connect", m]);
        } else {
            root.setStatus("Pairing " + label + "...");
            Quickshell.execDetached([
                "sh", "-c",
                "m=\"$1\"; bluetoothctl trust \"$m\" >/dev/null 2>&1; bluetoothctl pair \"$m\" >/dev/null 2>&1 && bluetoothctl connect \"$m\" >/dev/null 2>&1 || true",
                "arzon-bt-pair", m
            ]);
        }
        postActionTimer.restart();
    }

    Component.onCompleted: root.refresh()
}
