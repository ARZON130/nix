pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Native NetworkManager (nmcli) + kernel sysfs live telemetry singleton.
// Live telemetry timers run STRICTLY while the Control Center Network subpage is open.
Singleton {
    id: root

    property bool activeOpen: false
    property bool busy: false
    property bool scanning: false
    property string statusMsg: ""

    // Active connection metadata
    property bool connected: false
    property string connectionType: "none"     // "wired" | "wifi" | "none"
    property string activeIface: ""
    property string activeConnName: ""
    property bool hasWifiRadio: false
    property bool wifiEnabled: false

    // Live telemetry readouts
    property string pingMs: "--"
    property string packetLoss: "--"
    property string rxRate: "0 B/s"
    property string txRate: "0 B/s"
    property string rxTotal: "0 B"
    property string txTotal: "0 B"
    property string ipAddress: "--"
    property string gateway: "--"
    property string linkInfo: ""

    // DNS state
    property string dnsMode: "dhcp"            // "dhcp" | "cloudflare" | "google" | "custom"
    property string customDns: ""

    // Lists
    property var knownWifi: []                 // [{ ssid, signal, security, active, freq }]
    property var otherWifi: []                 // [{ ssid, signal, security, active, freq }]
    property var profiles: []                  // [{ name, type, device, active }]

    // Internal rate counters
    property double _prevRxBytes: -1
    property double _prevTxBytes: -1
    property double _prevSampleMs: 0
    property string _prevIface: ""

    readonly property string statusSummary: {
        if (!root.connected)
            return "Disconnected";
        return root.connectionType === "wifi" ? "Connected · Wi-Fi" : "Connected · Wired";
    }

    function formatBytes(b) {
        const v = Math.max(0, Number(b) || 0);
        if (v < 1024) return Math.round(v) + " B";
        if (v < 1048576) return (v / 1024).toFixed(1) + " KB";
        if (v < 1073741824) return (v / 1048576).toFixed(1) + " MB";
        return (v / 1073741824).toFixed(2) + " GB";
    }

    function formatRate(bps) {
        const v = Math.max(0, Number(bps) || 0);
        if (v < 1024) return Math.round(v) + " B/s";
        if (v < 1048576) return (v / 1024).toFixed(1) + " KB/s";
        return (v / 1048576).toFixed(2) + " MB/s";
    }

    function setStatus(msg) {
        root.statusMsg = msg;
        if (msg !== "")
            statusClearTimer.restart();
    }

    onActiveOpenChanged: {
        if (root.activeOpen) {
            root._prevRxBytes = -1;
            root._prevTxBytes = -1;
            root._prevSampleMs = 0;
            root.refresh(false);
            root.sampleTelemetry();
        } else {
            postActionTimer.stop();
            if (telProc.running)
                telProc.running = false;
        }
    }

    Timer {
        id: telemetryTimer
        interval: 2000
        repeat: true
        running: root.activeOpen && !HyprService.screenLocked
        onTriggered: root.sampleTelemetry()
    }

    Timer {
        id: nmPollTimer
        interval: 6000
        repeat: true
        running: root.activeOpen && !HyprService.screenLocked
        onTriggered: root.refresh(false)
    }

    Timer {
        id: statusClearTimer
        interval: 3500
        repeat: false
        onTriggered: root.statusMsg = ""
    }

    Timer {
        id: postActionTimer
        interval: 650
        repeat: false
        onTriggered: {
            if (!root.activeOpen)
                return;
            root.refresh(false);
            root.sampleTelemetry();
        }
    }

    // === 1. FULL NMCLI STATE + PROFILES + WI-FI SCAN ===
    function refresh(rescanWifi) {
        if (nmProc.running)
            return;
        root.busy = true;
        if (rescanWifi)
            root.scanning = true;
        nmProc.command = [
            "sh", "-c",
            "if ! command -v nmcli >/dev/null 2>&1; then printf '{\"ok\":false}\\n'; exit 0; fi; " +
            "devs=$(timeout 2 nmcli -t -f DEVICE,TYPE,STATE,CONNECTION dev status 2>/dev/null || true); " +
            "has_wifi=0; printf '%s\\n' \"$devs\" | grep -q ':wifi:' && has_wifi=1; " +
            "wifi_on=0; [ \"$(timeout 1.5 nmcli radio wifi 2>/dev/null | head -n1)\" = 'enabled' ] && wifi_on=1; " +
            "active_line=$(printf '%s\\n' \"$devs\" | awk -F: '$3==\"connected\" && ($2==\"ethernet\" || $2==\"wifi\") {print; exit}'); " +
            "iface=$(printf '%s' \"$active_line\" | awk -F: '{print $1}'); " +
            "ctype=$(printf '%s' \"$active_line\" | awk -F: '{print $2}'); " +
            "cname=$(printf '%s' \"$active_line\" | awk -F: '{print $4}'); " +
            "ip4=''; gw=''; link=''; dns_mode='dhcp'; dns_val=''; " +
            "if [ -n \"$iface\" ]; then " +
            "  ip4=$(timeout 1 ip -4 -o addr show dev \"$iface\" 2>/dev/null | awk '{print $4}' | cut -d/ -f1 | head -n1 || true); " +
            "  gw=$(timeout 1 ip route show default dev \"$iface\" 2>/dev/null | awk '/default/{print $3; exit}' || true); " +
            "  [ -z \"$gw\" ] && gw=$(timeout 1 ip route show default 2>/dev/null | awk '/default/{print $3; exit}' || true); " +
            "  if [ \"$ctype\" = 'ethernet' ]; then " +
            "    spd=$(cat \"/sys/class/net/$iface/speed\" 2>/dev/null || true); " +
            "    case \"$spd\" in ''|*[!0-9]*|-*) link=\"ETHERNET LINK: Connected ($iface)\" ;; *) link=\"ETHERNET LINK: ${spd}Mb/s ($iface)\" ;; esac; " +
            "  elif [ \"$ctype\" = 'wifi' ]; then " +
            "    wline=$(timeout 1.5 nmcli -t -f IN-USE,FREQ,RATE dev wifi list ifname \"$iface\" 2>/dev/null | grep '^\\*:' | head -n1 || true); " +
            "    freq=$(printf '%s' \"$wline\" | awk -F: '{print $2}' | tr -dc '0-9'); " +
            "    rate=$(printf '%s' \"$wline\" | awk -F: '{print $3}'); " +
            "    band='2.4GHz'; [ -n \"$freq\" ] && [ \"$freq\" -ge 4900 ] && band='5GHz'; " +
            "    link=\"WI-FI BAND: ${band}${rate:+ · ${rate}} ($iface)\"; " +
            "  fi; " +
            "fi; " +
            "if [ -n \"$cname\" ]; then " +
            "  ign=$(timeout 1.5 nmcli -g ipv4.ignore-auto-dns con show \"$cname\" 2>/dev/null | head -n1 | tr -d '[:space:]' || echo no); " +
            "  dns_val=$(timeout 1.5 nmcli -g ipv4.dns con show \"$cname\" 2>/dev/null | head -n1 | tr ',' ' ' | xargs || true); " +
            "  if [ \"$ign\" = 'yes' ] && [ -n \"$dns_val\" ]; then " +
            "    case \"$dns_val\" in *1.1.1.1*) dns_mode='cloudflare' ;; *8.8.8.8*) dns_mode='google' ;; *) dns_mode='custom' ;; esac; " +
            "  fi; " +
            "fi; " +
            "profiles=$(timeout 2 nmcli -t -f NAME,TYPE,DEVICE,ACTIVE con show 2>/dev/null | awk -F: '$2 ~ /ethernet|vpn|wireguard|tun/ {print $1\"\\t\"$2\"\\t\"$3\"\\t\"$4}' | jq -R -s 'split(\"\\n\") | map(select(length > 0)) | map(split(\"\\t\") | {name: .[0], type: .[1], device: (.[2] // \"\"), active: (.[3] == \"yes\")})'); " +
            "[ -z \"$profiles\" ] && profiles='[]'; " +
            "known_ssids=$(timeout 1.5 nmcli -t -f NAME,TYPE con show 2>/dev/null | awk -F: '$2==\"802-11-wireless\"{print $1}'); " +
            "wifi_json='[]'; " +
            "if [ \"$has_wifi\" = '1' ] && [ \"$wifi_on\" = '1' ]; then " +
            (rescanWifi ? "  timeout 4 nmcli dev wifi rescan >/dev/null 2>&1 || true; " : "") +
            "  wifi_json=$(timeout 3 nmcli -t -f IN-USE,SSID,SIGNAL,SECURITY,FREQ dev wifi list 2>/dev/null | awk -F: '$2 != \"\" { active = ($1 == \"*\") ? 1 : 0; print active\"\\t\"$2\"\\t\"$3\"\\t\"$4\"\\t\"$5 }' | jq -R -s 'split(\"\\n\") | map(select(length > 0)) | map(split(\"\\t\") | {active: (.[0] == \"1\"), ssid: .[1], signal: ((.[2] // \"0\") | tonumber), security: (.[3] // \"\"), freq: (.[4] // \"\")}) | unique_by(.ssid) | sort_by([(.active | not), -(.signal)])'); " +
            "fi; " +
            "[ -z \"$wifi_json\" ] && wifi_json='[]'; " +
            "known_json=$(printf '%s\\n' \"$known_ssids\" | jq -R -s 'split(\"\\n\") | map(select(length > 0))'); " +
            "jq -cn --arg iface \"$iface\" --arg ctype \"$ctype\" --arg cname \"$cname\" --arg ip4 \"$ip4\" --arg gw \"$gw\" --arg link \"$link\" " +
            "--arg dnsm \"$dns_mode\" --arg dnsv \"$dns_val\" --argjson hw \"$has_wifi\" --argjson won \"$wifi_on\" " +
            "--argjson profs \"$profiles\" --argjson wlist \"$wifi_json\" --argjson klist \"$known_json\" " +
            "'{ok:true, iface:$iface, ctype:$ctype, cname:$cname, ip:$ip4, gw:$gw, link:$link, dnsMode:$dnsm, dnsVal:$dnsv, hasWifi:($hw==1), wifiOn:($won==1), profiles:$profs, wifi:$wlist, known:$klist}'"
        ];
        nmProc.running = true;
    }

    Process {
        id: nmProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.busy = false;
                root.scanning = false;
                const raw = text.trim();
                if (!raw)
                    return;
                try {
                    const o = JSON.parse(raw);
                    if (!o.ok)
                        return;
                    root.activeIface = o.iface || "";
                    root.connectionType = o.ctype === "wifi" ? "wifi" : (o.ctype === "ethernet" ? "wired" : "none");
                    root.connected = root.activeIface !== "";
                    root.activeConnName = o.cname || root.activeIface || "Offline";
                    root.hasWifiRadio = !!o.hasWifi;
                    root.wifiEnabled = !!o.wifiOn;
                    root.ipAddress = o.ip || "--";
                    root.gateway = o.gw || "--";
                    root.linkInfo = o.link || (root.connected ? ("INTERFACE: " + root.activeIface) : "NO ACTIVE LINK");
                    root.dnsMode = o.dnsMode || "dhcp";
                    if (o.dnsMode === "custom" && o.dnsVal)
                        root.customDns = o.dnsVal;
                    root.profiles = Array.isArray(o.profiles) ? o.profiles : [];

                    const knownSet = {};
                    const kl = Array.isArray(o.known) ? o.known : [];
                    for (let i = 0; i < kl.length; i++)
                        knownSet[kl[i]] = true;
                    const knownOut = [];
                    const otherOut = [];
                    const wl = Array.isArray(o.wifi) ? o.wifi : [];
                    for (let j = 0; j < wl.length; j++) {
                        const w = wl[j];
                        if (w.active || knownSet[w.ssid])
                            knownOut.push(w);
                        else
                            otherOut.push(w);
                    }
                    root.knownWifi = knownOut;
                    root.otherWifi = otherOut.slice(0, 12);
                } catch (e) {
                }
            }
        }
    }

    // === 2. LIVE TELEMETRY PROBE (Ping + Packet Loss + RX/TX sysfs counters; ONLY while subpage open) ===
    function sampleTelemetry() {
        if (!root.activeOpen || telProc.running)
            return;
        const iface = root.activeIface;
        telProc.command = [
            "sh", "-c",
            "iface=\"$1\"; rx=0; tx=0; " +
            "if [ -n \"$iface\" ] && [ -r \"/sys/class/net/$iface/statistics/rx_bytes\" ]; then " +
            "  rx=$(cat \"/sys/class/net/$iface/statistics/rx_bytes\" 2>/dev/null || echo 0); " +
            "  tx=$(cat \"/sys/class/net/$iface/statistics/tx_bytes\" 2>/dev/null || echo 0); " +
            "fi; " +
            "pout=$(timeout 1.5 ping -c 1 -W 1 1.1.1.1 2>/dev/null || true); " +
            "ms=$(printf '%s\\n' \"$pout\" | sed -n 's/.*time=\\([0-9.]*\\).*/\\1/p' | head -n1); " +
            "loss=$(printf '%s\\n' \"$pout\" | sed -n 's/.* \\([0-9.]*%\\) packet loss.*/\\1/p' | head -n1); " +
            "[ -z \"$loss\" ] && loss=$([ -n \"$ms\" ] && echo '0%' || echo '100%'); " +
            "printf '%s\\t%s\\t%s\\t%s\\n' \"$rx\" \"$tx\" \"${ms:-}\" \"$loss\"",
            "arzon-net-tel", iface
        ];
        telProc.running = true;
    }

    Process {
        id: telProc
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = text.trim();
                if (!raw)
                    return;
                const parts = raw.split("\t");
                if (parts.length < 4)
                    return;
                const rx = parseFloat(parts[0]) || 0;
                const tx = parseFloat(parts[1]) || 0;
                const ms = parts[2].trim();
                const loss = parts[3].trim();

                root.pingMs = ms !== "" ? (Math.round(parseFloat(ms)) + " ms") : "--";
                root.packetLoss = loss || "--";
                root.rxTotal = root.formatBytes(rx);
                root.txTotal = root.formatBytes(tx);

                const nowMs = Date.now();
                if (root._prevSampleMs > 0 && root._prevIface === root.activeIface && rx >= root._prevRxBytes && tx >= root._prevTxBytes) {
                    const dt = Math.max(0.2, (nowMs - root._prevSampleMs) / 1000.0);
                    root.rxRate = root.formatRate((rx - root._prevRxBytes) / dt);
                    root.txRate = root.formatRate((tx - root._prevTxBytes) / dt);
                } else {
                    root.rxRate = "0 B/s";
                    root.txRate = "0 B/s";
                }
                root._prevRxBytes = rx;
                root._prevTxBytes = tx;
                root._prevSampleMs = nowMs;
                root._prevIface = root.activeIface;
            }
        }
    }

    // === 3. ACTIONS ===
    function toggleWifi() {
        const next = root.wifiEnabled ? "off" : "on";
        root.wifiEnabled = !root.wifiEnabled;
        Quickshell.execDetached(["nmcli", "radio", "wifi", next]);
        root.setStatus(next === "on" ? "Enabling Wi-Fi..." : "Wi-Fi disabled");
        postActionTimer.restart();
    }

    function setDnsProvider(mode, customAddr) {
        const conn = root.activeConnName;
        const iface = root.activeIface;
        if (!conn || !root.connected) {
            root.setStatus("No active connection");
            return;
        }
        let dns = "";
        let ignoreAuto = "no";
        if (mode === "cloudflare") {
            dns = "1.1.1.1 1.0.0.1";
            ignoreAuto = "yes";
        } else if (mode === "google") {
            dns = "8.8.8.8 8.8.4.4";
            ignoreAuto = "yes";
        } else if (mode === "custom") {
            dns = String(customAddr || root.customDns || "").trim();
            if (!dns) {
                root.setStatus("Enter a DNS IP (e.g. 9.9.9.9)");
                return;
            }
            root.customDns = dns;
            ignoreAuto = "yes";
        }
        root.dnsMode = mode;
        Quickshell.execDetached([
            "sh", "-c",
            "conn=\"$1\"; iface=\"$2\"; dns=\"$3\"; ign=\"$4\"; " +
            "nmcli con mod \"$conn\" ipv4.dns \"$dns\" ipv4.ignore-auto-dns \"$ign\" >/dev/null 2>&1 && " +
            "(nmcli dev reapply \"$iface\" >/dev/null 2>&1 || nmcli con up \"$conn\" >/dev/null 2>&1 || true)",
            "arzon-dns", conn, iface, dns, ignoreAuto
        ]);
        root.setStatus("DNS set to " + mode.toUpperCase());
        postActionTimer.restart();
    }

    function connectWifi(ssid, password) {
        const s = String(ssid || "").trim();
        if (!s) return;
        const pw = String(password || "");
        root.setStatus("Connecting to " + s + "...");
        if (pw !== "") {
            Quickshell.execDetached(["nmcli", "dev", "wifi", "connect", s, "password", pw]);
        } else {
            Quickshell.execDetached([
                "sh", "-c",
                "s=\"$1\"; nmcli con up \"$s\" >/dev/null 2>&1 || nmcli dev wifi connect \"$s\" >/dev/null 2>&1 || true",
                "arzon-wifi-up", s
            ]);
        }
        postActionTimer.restart();
    }

    function toggleProfile(connName, isActive) {
        const c = String(connName || "").trim();
        if (!c) return;
        const verb = isActive ? "down" : "up";
        root.setStatus((isActive ? "Disconnecting " : "Connecting ") + c + "...");
        Quickshell.execDetached(["nmcli", "con", verb, c]);
        postActionTimer.restart();
    }

    Component.onCompleted: root.refresh(false)
}
