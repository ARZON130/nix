pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// KDE Connect device discovery & actions singleton (Send File(s), Send Clipboard, Ping, Ring).
// Polls only while Control Center's KDE Connect subpage is open or on explicit refresh.
Singleton {
    id: root

    property bool activeOpen: false
    property bool available: true
    property bool busy: false
    property string statusMsg: ""
    property var devices: []       // [{ id, name, reachable, paired, battery }]

    readonly property int onlineCount: {
        let c = 0;
        for (let i = 0; i < root.devices.length; i++) {
            if (root.devices[i].reachable)
                c++;
        }
        return c;
    }

    readonly property string activeDeviceName: {
        for (let i = 0; i < root.devices.length; i++) {
            if (root.devices[i].reachable)
                return root.devices[i].name || "Phone";
        }
        return "";
    }

    readonly property string firstOnlineId: {
        for (let i = 0; i < root.devices.length; i++) {
            if (root.devices[i].reachable)
                return root.devices[i].id || "";
        }
        return "";
    }

    onActiveOpenChanged: {
        if (root.activeOpen)
            root.refresh(false);
    }

    Timer {
        id: pollTimer
        interval: 4000
        repeat: true
        running: root.activeOpen
        onTriggered: root.refresh(false)
    }

    Timer {
        id: statusClearTimer
        interval: 3500
        repeat: false
        onTriggered: root.statusMsg = ""
    }

    function setStatus(msg) {
        root.statusMsg = msg;
        if (msg !== "")
            statusClearTimer.restart();
    }

    function refresh(forceNetRefresh) {
        if (probeProc.running)
            return;
        root.busy = true;
        probeProc.command = [
            "sh", "-c",
            "if ! command -v kdeconnect-cli >/dev/null 2>&1; then printf '{\"available\":false,\"devices\":[]}\\n'; exit 0; fi; " +
            "if ! pgrep -x kdeconnectd >/dev/null 2>&1; then " +
            "  for bin in \"$(command -v kdeconnectd 2>/dev/null || true)\" /run/current-system/sw/libexec/kdeconnectd \"/etc/profiles/per-user/$USER/libexec/kdeconnectd\"; do " +
            "    if [ -n \"$bin\" ] && [ -x \"$bin\" ]; then setsid -f \"$bin\" </dev/null >/dev/null 2>&1 || true; sleep 0.3; break; fi; " +
            "  done; " +
            "fi; " +
            (forceNetRefresh ? "timeout 2 kdeconnect-cli --refresh >/dev/null 2>&1 || true; " : "") +
            "out=$(timeout 2.5 kdeconnect-cli -l 2>/dev/null || true); " +
            "printf '%s\\n' \"$out\" | awk '" +
            "  /^- / { " +
            "    line = substr($0, 3); " +
            "    idx = index(line, \": \"); " +
            "    if (idx > 0) { " +
            "      name = substr(line, 1, idx - 1); " +
            "      rest = substr(line, idx + 2); " +
            "      split(rest, parts, \" \"); " +
            "      id = parts[1]; " +
            "      paired = (rest ~ /paired/) ? 1 : 0; " +
            "      reach = (rest ~ /reachable/) ? 1 : 0; " +
            "      if (paired == 1 && id != \"\") printf \"%s\\t%s\\t%d\\t%d\\n\", id, name, reach, paired; " +
            "    } " +
            "  }' | while IFS=\"$(printf '\\t')\" read -r id name reach paired; do " +
            "  bat=-1; " +
            "  if [ \"$reach\" = '1' ] && command -v gdbus >/dev/null 2>&1; then " +
            "    rawb=$(timeout 1 gdbus call --session -d org.kde.kdeconnect -o \"/modules/kdeconnect/devices/$id/battery\" -m org.freedesktop.DBus.Properties.Get org.kde.kdeconnect.device.battery charge 2>/dev/null || true); " +
            "    num=$(printf '%s' \"$rawb\" | tr -dc '0-9'); " +
            "    [ -n \"$num\" ] && [ \"$num\" -ge 0 ] && [ \"$num\" -le 100 ] && bat=\"$num\"; " +
            "  fi; " +
            "  printf '%s\\t%s\\t%s\\t%s\\t%s\\n' \"$id\" \"$name\" \"$reach\" \"$paired\" \"$bat\"; " +
            "done | jq -R -s 'split(\"\\n\") | map(select(length > 0)) | map(split(\"\\t\") | {id: .[0], name: .[1], reachable: (.[2] == \"1\"), paired: (.[3] == \"1\"), battery: ((.[4] // \"-1\") | tonumber)}) | {available: true, devices: .}'"
        ];
        probeProc.running = true;
    }

    Process {
        id: probeProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.busy = false;
                const raw = text.trim();
                if (!raw)
                    return;
                try {
                    const obj = JSON.parse(raw);
                    root.available = (obj.available !== false);
                    if (Array.isArray(obj.devices))
                        root.devices = obj.devices;
                } catch (e) {
                }
            }
        }
    }

    function sendFiles(deviceId, deviceName) {
        const id = String(deviceId || root.firstOnlineId || "").trim();
        const name = String(deviceName || root.activeDeviceName || "Phone");
        if (!id) {
            root.setStatus("No reachable device found");
            return;
        }
        root.setStatus("Opening file picker...");
        Quickshell.execDetached([
            "sh", "-c",
            "id=\"$1\"; name=\"$2\"; " +
            "if ! command -v zenity >/dev/null 2>&1; then " +
            "  command -v notify-send >/dev/null 2>&1 && notify-send -u low -a 'KDE Connect' 'KDE Connect' 'zenity is not installed'; exit 0; " +
            "fi; " +
            "files=$(zenity --file-selection --multiple --separator='\\n' --title=\"Send File(s) to $name\" 2>/dev/null || true); " +
            "[ -n \"$files\" ] || exit 0; " +
            "sent=0; first=''; " +
            "printf '%s\\n' \"$files\" | while IFS= read -r f; do " +
            "  [ -f \"$f\" ] || continue; " +
            "  timeout 20 kdeconnect-cli -d \"$id\" --share \"$f\" >/dev/null 2>&1 && sent=$((sent + 1)); " +
            "  [ -z \"$first\" ] && first=$(basename \"$f\"); " +
            "done; " +
            "command -v notify-send >/dev/null 2>&1 && notify-send -u low -a 'KDE Connect' \"Sent to $name\" 'File transfer started'",
            "arzon-kdc-share", id, name
        ]);
    }

    function sendClipboard(deviceId, deviceName) {
        const id = String(deviceId || root.firstOnlineId || "").trim();
        if (!id) {
            root.setStatus("No reachable device found");
            return;
        }
        Quickshell.execDetached(["kdeconnect-cli", "-d", id, "--send-clipboard"]);
        root.setStatus("Clipboard sent to " + (deviceName || "device"));
    }

    function pingDevice(deviceId, deviceName) {
        const id = String(deviceId || root.firstOnlineId || "").trim();
        if (!id) {
            root.setStatus("No reachable device found");
            return;
        }
        Quickshell.execDetached(["kdeconnect-cli", "-d", id, "--ping-msg", "Ping from Arzon"]);
        root.setStatus("Ping sent to " + (deviceName || "device"));
    }

    function ringDevice(deviceId, deviceName) {
        const id = String(deviceId || root.firstOnlineId || "").trim();
        if (!id) {
            root.setStatus("No reachable device found");
            return;
        }
        Quickshell.execDetached(["kdeconnect-cli", "-d", id, "--ring"]);
        root.setStatus("Ringing " + (deviceName || "device") + "...");
    }

    Component.onCompleted: root.refresh(false)
}
