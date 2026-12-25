pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import ".."

// KDE Connect device discovery & actions singleton (Send File(s), Send Clipboard, Ping, Ring).
// Polls only while Control Center's KDE Connect subpage is open or on explicit refresh.
Singleton {
    id: root

    property bool activeOpen: false
    property bool dropZoneOpen: false
    property bool available: true
    property bool busy: false
    property bool sending: false
    property string statusMsg: ""
    property var devices: []       // [{ id, name, reachable, paired, battery }]

    signal transferStatus(string state, string message)

    readonly property bool pollingActive: root.activeOpen || root.dropZoneOpen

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

    onPollingActiveChanged: {
        if (root.pollingActive)
            root.refresh(false);
    }

    Timer {
        id: pollTimer
        interval: 4000
        repeat: true
        running: root.pollingActive && !HyprService.screenLocked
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

    // Instant probe of currently reachable paired devices via `kdeconnect-cli -a --id-name-only`
    // followed by full battery/offline discovery so PhoneDropZone shows "Connected · <Device>" immediately.
    function refreshFast() {
        if (!fastProbeProc.running)
            fastProbeProc.running = true;
        root.refresh(false);
    }

    Process {
        id: fastProbeProc
        command: [
            "sh", "-c",
            "command -v kdeconnect-cli >/dev/null 2>&1 || exit 0; " +
            "timeout 1.5 kdeconnect-cli -a --id-name-only 2>/dev/null || true"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = text.trim();
                if (!raw)
                    return;
                const lines = raw.split(/\r?\n/);
                const quick = [];
                for (let i = 0; i < lines.length; i++) {
                    const line = lines[i].trim();
                    const sp = line.indexOf(" ");
                    if (sp <= 0)
                        continue;
                    const id = line.slice(0, sp).trim();
                    const name = line.slice(sp + 1).trim();
                    if (!id || !name)
                        continue;
                    quick.push({ id: id, name: name, reachable: true, paired: true, battery: -1 });
                }
                if (quick.length > 0 && root.onlineCount === 0)
                    root.devices = quick;
            }
        }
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

    Process {
        id: transferProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.sending = false;
                const raw = text.trim();
                if (!raw)
                    return;
                const lines = raw.split(/\r?\n/);
                const last = lines[lines.length - 1];
                try {
                    const o = JSON.parse(last);
                    const msg = String(o.msg || (o.ok ? "Sent" : "Transfer failed"));
                    root.setStatus(msg);
                    root.transferStatus(o.ok ? "ok" : "error", msg);
                    if (o.ok && Prefs.kdeSilentTransfer) {
                        OsdService.showMessage("󰄜", String(o.title || "Sent to Phone"), String(o.detail || "Transfer queued"), false, false, 1800);
                    }
                } catch (e) {
                    root.transferStatus("error", "Transfer failed");
                }
            }
        }
    }

    function _decodeFileUrl(u) {
        let s = String(u || "").trim();
        if (s.indexOf("file://") === 0) {
            s = s.slice(7);
            try { s = decodeURIComponent(s); } catch (e) {}
        }
        return s;
    }

    function shareUrls(urls) {
        if (transferProc.running) {
            root.transferStatus("error", "Another transfer is in progress");
            return;
        }
        const id = root.firstOnlineId;
        const name = root.activeDeviceName || "Phone";
        if (!id) {
            root.setStatus("No connected device");
            root.transferStatus("error", "Disconnected · No device found");
            return;
        }
        const items = [];
        for (let i = 0; i < urls.length; i++) {
            const raw = String(urls[i] || "").trim();
            if (!raw) continue;
            if (raw.indexOf("http://") === 0 || raw.indexOf("https://") === 0)
                items.push(raw);
            else
                items.push(root._decodeFileUrl(raw));
        }
        if (items.length === 0) {
            root.transferStatus("error", "Nothing valid to send");
            return;
        }
        root.sending = true;
        root.transferStatus("sending", items.length === 1 ? "Sending 1 item..." : ("Sending " + items.length + " items..."));
        const silentFlag = Prefs.kdeSilentTransfer ? "1" : "0";
        const args = [
            "sh", "-c",
            "id=\"$1\"; name=\"$2\"; silent=\"$3\"; shift 3; sent=0; first=''; " +
            "for item in \"$@\"; do " +
            "  [ -n \"$item\" ] || continue; " +
            "  if timeout 20 kdeconnect-cli -d \"$id\" --share \"$item\" </dev/null >/dev/null 2>&1; then " +
            "    sent=$((sent + 1)); [ -z \"$first\" ] && first=\"$(basename \"$item\")\"; " +
            "  fi; " +
            "done; " +
            "if [ \"$sent\" -gt 0 ]; then " +
            "  if [ \"$silent\" = '1' ]; then " +
            "    detail=$([ \"$sent\" -eq 1 ] && echo '1 item sent' || echo \"${sent} items sent\"); " +
            "    jq -cn --arg m \"Sent (${detail})\" --arg t \"Sent to ${name}\" --arg d \"$detail\" '{ok:true, msg:$m, title:$t, detail:$d}'; " +
            "  else " +
            "    lbl=\"$first\"; [ \"$sent\" -gt 1 ] && lbl=\"${sent} items\"; " +
            "    command -v notify-send >/dev/null 2>&1 && notify-send -u low -h boolean:transient:true -a 'Phone Share' \"Sent to $name\" \"$lbl\" || true; " +
            "    jq -cn --arg m \"Sent ${lbl} to ${name}\" --arg t \"Sent to ${name}\" --arg d \"$lbl\" '{ok:true, msg:$m, title:$t, detail:$d}'; " +
            "  fi; " +
            "else " +
            "  jq -cn --arg m \"Failed to send to ${name}\" '{ok:false, msg:$m}'; " +
            "fi",
            "arzon-kdc-urls", id, name, silentFlag
        ].concat(items);
        transferProc.command = args;
        transferProc.running = true;
    }

    function shareText(textPayload) {
        if (transferProc.running) {
            root.transferStatus("error", "Another transfer is in progress");
            return;
        }
        const clean = String(textPayload || "").trim();
        if (!clean) {
            root.transferStatus("error", "Dropped text is empty");
            return;
        }
        // Check if plain text actually contains file:// URIs
        const lines = clean.split(/\r?\n/).map((l) => l.trim()).filter((l) => l.length > 0 && l.indexOf("#") !== 0);
        if (lines.length > 0 && lines.every((l) => l.indexOf("file://") === 0)) {
            root.shareUrls(lines);
            return;
        }
        if (/^https?:\/\/\S+$/i.test(clean)) {
            root.shareUrls([clean]);
            return;
        }
        const id = root.firstOnlineId;
        const name = root.activeDeviceName || "Phone";
        if (!id) {
            root.setStatus("No connected device");
            root.transferStatus("error", "Disconnected · No device found");
            return;
        }
        root.sending = true;
        root.transferStatus("sending", "Sending text...");
        const silentFlag = Prefs.kdeSilentTransfer ? "1" : "0";
        transferProc.command = [
            "sh", "-c",
            "id=\"$1\"; name=\"$2\"; silent=\"$3\"; txt=\"$4\"; " +
            "if timeout 15 kdeconnect-cli -d \"$id\" --share-text \"$txt\" </dev/null >/dev/null 2>&1; then " +
            "  if [ \"$silent\" != '1' ] && command -v notify-send >/dev/null 2>&1; then notify-send -u low -h boolean:transient:true -a 'Phone Share' \"Sent to $name\" 'Shared text' || true; fi; " +
            "  jq -cn --arg m \"Sent text to ${name}\" --arg t \"Sent to ${name}\" --arg d 'Text shared' '{ok:true, msg:$m, title:$t, detail:$d}'; " +
            "else " +
            "  jq -cn --arg m \"Failed to send text to ${name}\" '{ok:false, msg:$m}'; " +
            "fi",
            "arzon-kdc-text", id, name, silentFlag, clean
        ];
        transferProc.running = true;
    }

    function sendCopiedFromClipboard() {
        if (transferProc.running) {
            root.transferStatus("error", "Another transfer is in progress");
            return;
        }
        const id = root.firstOnlineId;
        const name = root.activeDeviceName || "Phone";
        if (!id) {
            root.setStatus("No connected device");
            root.transferStatus("error", "Disconnected · No device found");
            return;
        }
        root.sending = true;
        root.transferStatus("sending", "Inspecting clipboard...");
        const silentFlag = Prefs.kdeSilentTransfer ? "1" : "0";
        transferProc.command = [
            "sh", "-c",
            "id=\"$1\"; name=\"$2\"; silent=\"$3\"; " +
            "if ! command -v wl-paste >/dev/null 2>&1; then jq -cn '{ok:false, msg:\"wl-paste not installed\"}'; exit 0; fi; " +
            "types=$(timeout 2 wl-paste --list-types 2>/dev/null || true); " +
            "if printf '%s\\n' \"$types\" | grep -qx 'text/uri-list'; then " +
            "  raw=$(timeout 2 wl-paste -t text/uri-list 2>/dev/null || true); " +
            "  sent=0; first=''; " +
            "  while IFS= read -r line; do " +
            "    line=$(printf '%s' \"$line\" | tr -d '\\r'); " +
            "    [ -n \"$line\" ] || continue; case \"$line\" in '#'*) continue ;; esac; " +
            "    p=\"$line\"; " +
            "    case \"$p\" in file://*) " +
            "      p=\"${p#file://}\"; " +
            "      if command -v python3 >/dev/null 2>&1; then p=$(python3 -c 'import sys,urllib.parse; print(urllib.parse.unquote(sys.argv[1]))' \"$p\"); fi ;; " +
            "    esac; " +
            "    if [ -e \"$p\" ] && timeout 20 kdeconnect-cli -d \"$id\" --share \"$p\" </dev/null >/dev/null 2>&1; then " +
            "      sent=$((sent + 1)); [ -z \"$first\" ] && first=$(basename \"$p\"); " +
            "    fi; " +
            "  done <<EOF\n$raw\nEOF\n" +
            "  if [ \"$sent\" -gt 0 ]; then " +
            "    detail=$([ \"$sent\" -eq 1 ] && echo '1 file sent' || echo \"${sent} files sent\"); " +
            "    lbl=\"$first\"; [ \"$sent\" -gt 1 ] && lbl=\"${sent} files\"; " +
            "    if [ \"$silent\" != '1' ] && command -v notify-send >/dev/null 2>&1; then notify-send -u low -h boolean:transient:true -a 'Phone Share' \"Sent to $name\" \"$lbl\" || true; fi; " +
            "    jq -cn --arg m \"Sent (${detail})\" --arg t \"Sent to ${name}\" --arg d \"$detail\" '{ok:true, msg:$m, title:$t, detail:$d}'; exit 0; " +
            "  fi; " +
            "fi; " +
            "for mime in image/png image/jpeg image/webp; do " +
            "  if printf '%s\\n' \"$types\" | grep -qx \"$mime\"; then " +
            "    ext=\"${mime#image/}\"; tmp=\"/tmp/arzon-kdc-clip-$(date +%s).${ext}\"; " +
            "    if timeout 3 wl-paste -t \"$mime\" > \"$tmp\" 2>/dev/null && [ -s \"$tmp\" ]; then " +
            "      if timeout 20 kdeconnect-cli -d \"$id\" --share \"$tmp\" </dev/null >/dev/null 2>&1; then " +
            "        (sleep 10 && rm -f \"$tmp\") >/dev/null 2>&1 & " +
            "        if [ \"$silent\" != '1' ] && command -v notify-send >/dev/null 2>&1; then notify-send -u low -h boolean:transient:true -a 'Phone Share' \"Sent to $name\" 'Clipboard image' || true; fi; " +
            "        jq -cn --arg m \"Sent image to ${name}\" --arg t \"Sent to ${name}\" --arg d 'Image sent' '{ok:true, msg:$m, title:$t, detail:$d}'; exit 0; " +
            "      fi; " +
            "    fi; rm -f \"$tmp\"; " +
            "  fi; " +
            "done; " +
            "txt=$(timeout 2 wl-paste --no-newline 2>/dev/null || true); " +
            "if [ -n \"$txt\" ]; then " +
            "  case \"$txt\" in " +
            "    http://*|https://*) " +
            "      if timeout 15 kdeconnect-cli -d \"$id\" --share \"$txt\" </dev/null >/dev/null 2>&1; then " +
            "        if [ \"$silent\" != '1' ] && command -v notify-send >/dev/null 2>&1; then notify-send -u low -h boolean:transient:true -a 'Phone Share' \"Sent to $name\" 'Shared link' || true; fi; " +
            "        jq -cn --arg m \"Sent link to ${name}\" --arg t \"Sent to ${name}\" --arg d 'Link shared' '{ok:true, msg:$m, title:$t, detail:$d}'; exit 0; " +
            "      fi ;; " +
            "    *) " +
            "      if timeout 15 kdeconnect-cli -d \"$id\" --share-text \"$txt\" </dev/null >/dev/null 2>&1; then " +
            "        if [ \"$silent\" != '1' ] && command -v notify-send >/dev/null 2>&1; then notify-send -u low -h boolean:transient:true -a 'Phone Share' \"Sent to $name\" 'Shared text' || true; fi; " +
            "        jq -cn --arg m \"Sent text to ${name}\" --arg t \"Sent to ${name}\" --arg d 'Text shared' '{ok:true, msg:$m, title:$t, detail:$d}'; exit 0; " +
            "      fi ;; " +
            "  esac; " +
            "  jq -cn --arg m \"Failed to send clipboard to ${name}\" '{ok:false, msg:$m}'; exit 0; " +
            "fi; " +
            "jq -cn '{ok:false, msg:\"Clipboard is empty\"}'",
            "arzon-kdc-clip", id, name, silentFlag
        ];
        transferProc.running = true;
    }

    function sendFiles(deviceId, deviceName) {
        const id = String(deviceId || root.firstOnlineId || "").trim();
        const name = String(deviceName || root.activeDeviceName || "Phone");
        if (!id) {
            root.setStatus("No reachable device found");
            return;
        }
        root.setStatus("Opening file picker...");
        const silentFlag = Prefs.kdeSilentTransfer ? "1" : "0";
        Quickshell.execDetached([
            "sh", "-c",
            "id=\"$1\"; name=\"$2\"; silent=\"$3\"; " +
            "if ! command -v zenity >/dev/null 2>&1; then " +
            "  command -v notify-send >/dev/null 2>&1 && notify-send -u low -h boolean:transient:true -a 'Phone Share' 'KDE Connect' 'zenity is not installed'; exit 0; " +
            "fi; " +
            "files=$(zenity --file-selection --multiple --separator='\\n' --title=\"Send File(s) to $name\" 2>/dev/null || true); " +
            "[ -n \"$files\" ] || exit 0; " +
            "sent=0; " +
            "while IFS= read -r f; do " +
            "  [ -f \"$f\" ] || continue; " +
            "  if timeout 20 kdeconnect-cli -d \"$id\" --share \"$f\" </dev/null >/dev/null 2>&1; then sent=$((sent + 1)); fi; " +
            "done <<EOF\n$files\nEOF\n" +
            "if [ \"$sent\" -gt 0 ] && command -v notify-send >/dev/null 2>&1; then " +
            "  detail=$([ \"$sent\" -eq 1 ] && echo '1 file sent' || echo \"${sent} files sent\"); " +
            "  notify-send -u low -h boolean:transient:true -a 'Phone Share' \"Sent to $name\" \"$detail\" || true; " +
            "fi",
            "arzon-kdc-share", id, name, silentFlag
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
