pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import ".."

// Lightweight on-demand Tailscale VPN + Taildrop singleton.
// Zero background polling while Control Center is closed or during Game Mode / fullscreen.
// Refreshes on startup, when Control Center opens, and after explicit user actions.
Singleton {
    id: root

    property bool activeOpen: false
    property bool available: true
    property bool connected: false
    property bool busy: false
    property string backendState: ""
    property string selfIp: ""
    property string tailnetName: ""
    property int onlinePeersCount: 0
    property var peers: []          // [{ name, target, os, online, ip, isExitNode }]
    property bool exitNodeActive: false
    property string statusMsg: ""

    readonly property string summary: {
        if (!root.available)
            return "Unavailable";
        if (root.busy)
            return root.connected ? "Disconnecting..." : "Connecting...";
        if (root.connected) {
            if (root.exitNodeActive)
                return "Exit node · " + root.onlinePeersCount + " online";
            return root.onlinePeersCount === 1
                ? "Connected · 1 peer"
                : ("Connected · " + root.onlinePeersCount + " peers");
        }
        if (root.backendState === "NeedsLogin")
            return "Needs login";
        return "Disconnected";
    }

    readonly property string firstOnlinePeerTarget: {
        for (let i = 0; i < root.peers.length; i++) {
            if (root.peers[i] && root.peers[i].online && root.peers[i].target)
                return root.peers[i].target;
        }
        return "";
    }

    onActiveOpenChanged: {
        if (root.activeOpen)
            root.refresh();
    }

    // Slow refresh strictly while Control Center is open and not gaming/fullscreen/locked
    Timer {
        id: openPollTimer
        interval: 45000
        repeat: true
        running: root.activeOpen && !HardwareService.gameMode && !HyprService.activeFullscreen && !HyprService.screenLocked
        onTriggered: root.refresh()
    }

    Timer {
        id: statusClearTimer
        interval: 3500
        repeat: false
        onTriggered: root.statusMsg = ""
    }

    function setStatus(msg) {
        root.statusMsg = String(msg || "");
        if (root.statusMsg !== "")
            statusClearTimer.restart();
    }

    function _pickIpv4(ips) {
        if (!Array.isArray(ips))
            return "";
        for (let i = 0; i < ips.length; i++) {
            const s = String(ips[i] || "").trim();
            if (s.indexOf(".") !== -1 && s.indexOf(":") === -1)
                return s;
        }
        return ips.length > 0 ? String(ips[0] || "").trim() : "";
    }

    function _shortPeerTarget(peer) {
        const dns = String(peer.DNSName || "").trim();
        if (dns !== "") {
            const cleanDns = dns.endsWith(".") ? dns.slice(0, -1) : dns;
            const dot = cleanDns.indexOf(".");
            return dot > 0 ? cleanDns.slice(0, dot) : cleanDns;
        }
        const host = String(peer.HostName || "").trim();
        if (host !== "" && host !== "device-of-shared-to-user")
            return host;
        return root._pickIpv4(peer.TailscaleIPs);
    }

    function _parseStatusJson(raw) {
        if (!raw || raw === "__MISSING__") {
            root.available = false;
            root.connected = false;
            root.backendState = "";
            root.selfIp = "";
            root.tailnetName = "";
            root.onlinePeersCount = 0;
            root.peers = [];
            root.exitNodeActive = false;
            return;
        }
        try {
            const obj = JSON.parse(raw);
            root.available = true;
            const state = String(obj.BackendState || "");
            root.backendState = state;
            root.connected = (state === "Running");
            root.selfIp = root._pickIpv4(obj.TailscaleIPs || (obj.Self ? obj.Self.TailscaleIPs : []));
            root.tailnetName = (obj.CurrentTailnet && obj.CurrentTailnet.Name)
                ? String(obj.CurrentTailnet.Name)
                : ((obj.CurrentTailnet && obj.CurrentTailnet.MagicDNSSuffix) ? String(obj.CurrentTailnet.MagicDNSSuffix) : "");

            let exitActive = !!(obj.ExitNodeStatus && obj.ExitNodeStatus.ID);
            const peerList = [];
            let onlineCount = 0;
            const peerMap = obj.Peer || {};
            const keys = Object.keys(peerMap);
            for (let i = 0; i < keys.length; i++) {
                const p = peerMap[keys[i]];
                if (!p || typeof p !== "object")
                    continue;
                const target = root._shortPeerTarget(p);
                const host = String(p.HostName || "").trim();
                const displayName = (host !== "" && host !== "device-of-shared-to-user") ? host : (target || "Peer");
                const isOnline = !!p.Online;
                const isExit = !!p.ExitNode;
                if (isExit)
                    exitActive = true;
                if (isOnline)
                    onlineCount += 1;
                peerList.push({
                    name: displayName,
                    target: target || displayName,
                    os: String(p.OS || "").trim().toLowerCase(),
                    online: isOnline,
                    ip: root._pickIpv4(p.TailscaleIPs),
                    isExitNode: isExit
                });
            }
            peerList.sort((a, b) => {
                if (a.online !== b.online)
                    return a.online ? -1 : 1;
                return a.name.toLowerCase().localeCompare(b.name.toLowerCase());
            });
            root.exitNodeActive = exitActive;
            root.onlinePeersCount = onlineCount;
            root.peers = peerList;
        } catch (e) {
            root.connected = false;
            root.onlinePeersCount = 0;
            root.peers = [];
            root.exitNodeActive = false;
        }
    }

    function refresh() {
        if (statusProc.running)
            return;
        statusProc.running = true;
    }

    function toggle() {
        if (!root.available || root.busy || toggleProc.running)
            return;
        const turningOff = root.connected;
        root.busy = true;
        toggleProc.turningOff = turningOff;
        toggleProc.command = [
            "sh", "-c",
            "act=\"$1\"; " +
            "if ! command -v tailscale >/dev/null 2>&1; then printf 'ERROR:tailscale not installed\\n'; exit 1; fi; " +
            "err=$(timeout 12 tailscale \"$act\" 2>&1 >/dev/null); rc=$?; " +
            "if [ \"$rc\" -eq 0 ]; then printf 'OK\\n'; else printf 'ERROR:%s\\n' \"$(printf '%s' \"$err\" | head -n 1)\"; fi",
            "arzon-ts-toggle", turningOff ? "down" : "up"
        ];
        toggleProc.running = true;
    }

    function copySelfIp() {
        if (!root.selfIp)
            return;
        Quickshell.execDetached([
            "sh", "-c",
            "command -v wl-copy >/dev/null 2>&1 && printf '%s' \"$1\" | wl-copy || true",
            "arzon-ts-copy-ip", root.selfIp
        ]);
        root.setStatus("Copied " + root.selfIp);
        OsdService.showMessage("󰆏", "Tailscale IP Copied", root.selfIp, false, false, 1600);
    }

    function _resolveTargetPeer(peerName) {
        const explicit = String(peerName || "").trim();
        if (explicit !== "")
            return explicit;
        const prefPeer = String(Prefs.taildropDefaultPeer || "").trim();
        if (prefPeer !== "")
            return prefPeer;
        return root.firstOnlinePeerTarget;
    }

    function sendFiles(peerName, filePaths) {
        if (!root.available) {
            OsdService.showMessage("󰖂", "Taildrop", "Tailscale is not installed", true, false, 2000);
            return;
        }
        const target = root._resolveTargetPeer(peerName);
        if (!target) {
            root.setStatus("No online Tailscale peer found");
            OsdService.showMessage("󰖂", "Taildrop", "No online peer available", true, false, 2000);
            return;
        }
        const files = [];
        const rawList = Array.isArray(filePaths) ? filePaths : (filePaths ? [filePaths] : []);
        for (let i = 0; i < rawList.length; i++) {
            let p = String(rawList[i] || "").trim();
            if (p.indexOf("file://") === 0) {
                p = p.slice(7);
                try { p = decodeURIComponent(p); } catch (e) {}
            }
            if (p !== "")
                files.push(p);
        }
        if (files.length === 0)
            return;
        if (transferProc.running) {
            OsdService.showMessage("󰖂", "Taildrop", "Transfer already in progress", false, false, 1600);
            return;
        }
        root.setStatus("Sending via Taildrop...");
        transferProc.targetLabel = target;
        transferProc.fileCount = files.length;
        transferProc.command = [
            "sh", "-c",
            "peer=\"$1\"; shift; " +
            "err=$(timeout 45 tailscale file cp -- \"$@\" \"${peer}:\" </dev/null 2>&1 >/dev/null); rc=$?; " +
            "if [ \"$rc\" -eq 0 ]; then printf 'OK\\n'; else printf 'ERROR:%s\\n' \"$(printf '%s' \"$err\" | head -n 1)\"; fi",
            "arzon-ts-send", target
        ].concat(files);
        transferProc.running = true;
    }

    function pickAndSendFiles(peerName) {
        const target = root._resolveTargetPeer(peerName);
        if (!target) {
            root.setStatus("No online Tailscale peer found");
            OsdService.showMessage("󰖂", "Taildrop", "No online peer available", true, false, 2000);
            return;
        }
        if (pickSendProc.running)
            return;
        root.setStatus("Select file(s) for " + target + "...");
        pickSendProc.targetLabel = target;
        pickSendProc.command = [
            "sh", "-c",
            "peer=\"$1\"; " +
            "if ! command -v zenity >/dev/null 2>&1; then printf 'ERROR:zenity is not installed\\n'; exit 0; fi; " +
            "sel=$(zenity --file-selection --multiple --separator='\\n' --title=\"Taildrop to ${peer}\" 2>/dev/null || true); " +
            "[ -n \"$sel\" ] || { printf 'CANCEL\\n'; exit 0; }; " +
            "cnt=0; set --; " +
            "while IFS= read -r f; do [ -f \"$f\" ] && { set -- \"$@\" \"$f\"; cnt=$((cnt + 1)); }; done <<EOF\n$sel\nEOF\n" +
            "[ \"$cnt\" -gt 0 ] || { printf 'CANCEL\\n'; exit 0; }; " +
            "err=$(timeout 60 tailscale file cp -- \"$@\" \"${peer}:\" </dev/null 2>&1 >/dev/null); rc=$?; " +
            "if [ \"$rc\" -eq 0 ]; then printf 'OK:%d\\n' \"$cnt\"; else printf 'ERROR:%s\\n' \"$(printf '%s' \"$err\" | head -n 1)\"; fi",
            "arzon-ts-pick-send", target
        ];
        pickSendProc.running = true;
    }

    function receiveFiles() {
        if (!root.available || receiveProc.running)
            return;
        root.setStatus("Receiving Taildrop files...");
        receiveProc.running = true;
    }

    Process {
        id: statusProc
        command: [
            "sh", "-c",
            "if ! command -v tailscale >/dev/null 2>&1; then printf '__MISSING__\\n'; exit 0; fi; " +
            "timeout 2.5 tailscale status --json 2>/dev/null || printf '{}'\\n"
        ]
        stdout: StdioCollector {
            onStreamFinished: root._parseStatusJson(text.trim())
        }
    }

    Process {
        id: toggleProc
        property bool turningOff: false
        stdout: StdioCollector {
            onStreamFinished: {
                root.busy = false;
                const res = text.trim();
                if (res === "OK") {
                    const msg = toggleProc.turningOff ? "Disconnected" : "Connected";
                    root.setStatus("Tailscale " + msg);
                    OsdService.showMessage("󰖂", "Tailscale VPN", msg, false, false, 1800);
                } else {
                    const err = res.indexOf("ERROR:") === 0 ? res.slice(6).trim() : "Permission required (check operator)";
                    const shortErr = err.length > 64 ? (err.slice(0, 61) + "...") : err;
                    root.setStatus(shortErr || "Tailscale toggle failed");
                    OsdService.showMessage("󰖂", "Tailscale Error", shortErr || "Could not toggle Tailscale", true, false, 2800);
                }
                root.refresh();
            }
        }
    }

    Process {
        id: transferProc
        property string targetLabel: ""
        property int fileCount: 0
        stdout: StdioCollector {
            onStreamFinished: {
                const res = text.trim();
                if (res === "OK") {
                    const detail = (transferProc.fileCount === 1 ? "1 file" : (transferProc.fileCount + " files")) + " → " + transferProc.targetLabel;
                    root.setStatus("Sent " + detail);
                    OsdService.showMessage("󰄜", "Taildrop Sent", detail, false, false, 1900);
                } else {
                    const err = res.indexOf("ERROR:") === 0 ? res.slice(6).trim() : "Taildrop failed";
                    const shortErr = err.length > 64 ? (err.slice(0, 61) + "...") : err;
                    root.setStatus(shortErr || "Taildrop failed");
                    OsdService.showMessage("󰖂", "Taildrop Failed", shortErr || "Could not send files", true, false, 2600);
                }
            }
        }
    }

    Process {
        id: pickSendProc
        property string targetLabel: ""
        stdout: StdioCollector {
            onStreamFinished: {
                const res = text.trim();
                if (res === "CANCEL" || res === "")
                    return;
                if (res.indexOf("OK:") === 0) {
                    const cnt = parseInt(res.slice(3), 10) || 1;
                    const detail = (cnt === 1 ? "1 file" : (cnt + " files")) + " → " + pickSendProc.targetLabel;
                    root.setStatus("Sent " + detail);
                    OsdService.showMessage("󰄜", "Taildrop Sent", detail, false, false, 1900);
                } else {
                    const err = res.indexOf("ERROR:") === 0 ? res.slice(6).trim() : "Taildrop failed";
                    const shortErr = err.length > 64 ? (err.slice(0, 61) + "...") : err;
                    root.setStatus(shortErr || "Taildrop failed");
                    OsdService.showMessage("󰖂", "Taildrop Failed", shortErr || "Could not send files", true, false, 2600);
                }
            }
        }
    }

    Process {
        id: receiveProc
        command: [
            "sh", "-c",
            "dir=\"$HOME/Downloads\"; mkdir -p \"$dir\"; " +
            "out=$(timeout 45 tailscale file get --conflict=rename --verbose \"$dir\" </dev/null 2>&1); rc=$?; " +
            "if [ \"$rc\" -eq 0 ]; then " +
            "  cnt=$(printf '%s\\n' \"$out\" | grep -cE '(moved|wrote|saving|->)' || true); " +
            "  printf 'OK:%d\\n' \"$cnt\"; " +
            "else " +
            "  printf 'ERROR:%s\\n' \"$(printf '%s' \"$out\" | head -n 1)\"; " +
            "fi"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const res = text.trim();
                if (res.indexOf("OK:") === 0) {
                    const cnt = parseInt(res.slice(3), 10) || 0;
                    const msg = cnt > 0
                        ? ((cnt === 1 ? "1 file" : (cnt + " files")) + " saved to ~/Downloads")
                        : "Checked ~/Downloads (no pending files)";
                    root.setStatus(msg);
                    OsdService.showMessage("󰇚", "Taildrop Receive", msg, false, false, 2200);
                } else {
                    const err = res.indexOf("ERROR:") === 0 ? res.slice(6).trim() : "Could not receive files";
                    const shortErr = err.length > 64 ? (err.slice(0, 61) + "...") : err;
                    root.setStatus(shortErr || "Taildrop receive failed");
                    OsdService.showMessage("󰖂", "Taildrop Error", shortErr || "Could not receive files", true, false, 2600);
                }
            }
        }
    }

    Component.onCompleted: root.refresh()

    Component.onDestruction: {
        openPollTimer.stop();
        statusClearTimer.stop();
    }
}
