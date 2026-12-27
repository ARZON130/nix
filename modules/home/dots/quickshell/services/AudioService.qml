pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import ".."

// Live PipeWire + PulseAudio (pactl) audio state with independent per-device (Master)
// and per-app 150% Boost toggles and grouped app streams.
Singleton {
    id: root

    readonly property string homeDir: Quickshell.env("HOME")
    readonly property string audioCtl: Quickshell.shellPath("scripts/audio-ctl.sh")

    // Live default sink/source via Quickshell PipeWire (instant bar updates)
    readonly property var defaultSink: Pipewire.defaultAudioSink
    readonly property var defaultSource: Pipewire.defaultAudioSource
    readonly property bool sinkReady: !!root.defaultSink && !!root.defaultSink.audio
    readonly property bool sourceReady: !!root.defaultSource && !!root.defaultSource.audio
    readonly property var _allPwNodes: (Pipewire.nodes && Pipewire.nodes.values) ? Pipewire.nodes.values : []

    // Snapshot state populated by pactl when mixer or CC is open
    property int snapMasterVol: 50
    property bool snapMasterMuted: false
    property bool snapMicMuted: false
    property string masterDesc: "Audio Output"
    property bool activeSinkHeadphones: false
    property var sinks: []
    property var apps: []

    property bool mixerOpen: false
    property bool ccOpen: false
    property bool hubOpen: false
    readonly property bool mixerActive: root.mixerOpen || root.ccOpen || root.hubOpen
    property bool dragging: false
    property double _subStartedAt: 0
    property int _subQuickExits: 0

    // Deferred, re-entrancy-safe on-demand PwObjectTracker node list (strictly [] when mixer/CC are closed!)
    property var _mixerTrackedNodes: []

    readonly property int masterVolumePct: {
        const raw = root.sinkReady ? Math.round((root.defaultSink.audio.volume || 0) * 100) : root.snapMasterVol;
        return Math.max(0, Math.min(150, raw));
    }
    readonly property int micVolumePct: {
        const raw = root.sourceReady ? Math.round((root.defaultSource.audio.volume || 0) * 100) : 100;
        return Math.max(0, Math.min(100, raw));
    }
    readonly property bool masterMuted: root.sinkReady ? (root.defaultSink.audio.muted === true) : root.snapMasterMuted
    readonly property bool micMuted: root.sourceReady ? (root.defaultSource.audio.muted === true) : root.snapMicMuted
    readonly property bool over100: root.masterVolumePct > 100

    function _portHintForSink(rawName) {
        const key = String(rawName || "");
        if (!key || !Array.isArray(root.sinks))
            return "";
        for (let i = 0; i < root.sinks.length; i++) {
            const s = root.sinks[i];
            if (s && s.name === key && s.port)
                return String(s.port);
        }
        return "";
    }

    function cleanDeviceLabel(raw, portHint, isInput) {
        return root._cleanDeviceLabel(raw, portHint, isInput);
    }

    function _cleanDeviceLabel(raw, portHint, isInput) {
        const src = String(raw || "").trim();
        if (!src)
            return "";
        const port = String(portHint || "").toLowerCase();
        const low = src.toLowerCase();

        // Shorten verbose GPU / display HDMI & DisplayPort audio descriptors
        if (/(hdmi\s*\/\s*dp|displayport|\bhdmi\b)/i.test(src)
            && /(navi\s*\d+|radeon|amd|nvidia|geforce|rtx|gtx|ga\d+|ad\d+|tu\d+|intel.*display|hdmi\s*\/\s*dp\s+audio)/i.test(src)) {
            return "HDMI / DP Audio";
        }

        // Shorten generic onboard HD Audio controller names (AMD Family 17h/19h/1Ah, Starship/Matisse, Built-in, etc.)
        if (/(family\s+1[79a-f]h|starship\s*\/\s*matisse|renoir|rembrandt|phoenix|raphael|built-in\s+audio|hd\s+audio\s+controller)/i.test(low)
            && !/(hdmi|displayport)/i.test(low)) {
            if (isInput)
                return "Analog Mic";
            if (/(headphone|headset)/.test(port))
                return "Headphones";
            if (/(lineout|line-out|line\s+out)/.test(port))
                return "Line Out";
            if (/speaker/.test(port))
                return "Speakers";
            return "Analog Audio";
        }

        return src
            .replace(/\s*\((HDMI|DisplayPort|Analog|Digital)[^)]*\)/gi, "")
            .replace(/\s+(Analog|Digital)\s+Stereo$/i, "")
            .replace(/\s+Digital\s+Surround.*$/i, "")
            .replace(/\s+Pro\s+Audio$/i, "")
            .replace(/\s+/g, " ")
            .trim();
    }

    function _outputIconFor(node, label) {
        const props = (node && node.properties) ? node.properties : ({});
        const hay = (
            String(label || "") + " " +
            String(node ? (node.name || "") : "") + " " +
            String(props["device.icon-name"] || "") + " " +
            String(props["device.form-factor"] || "") + " " +
            String(props["device.bus"] || "")
        ).toLowerCase();
        if (/(headphone|headset|earphone|airpods|buds)/.test(hay)) return "󰋋";
        if (/(bluez|bluetooth)/.test(hay)) return "󰂯";
        if (/(hdmi|displayport|\bdp\b)/.test(hay)) return "󰍹";
        if (/\busb\b/.test(hay)) return "󰕾";
        return "󰓃";
    }

    function _inputIconFor(node, label) {
        const props = (node && node.properties) ? node.properties : ({});
        const hay = (
            String(label || "") + " " +
            String(node ? (node.name || "") : "") + " " +
            String(props["device.bus"] || "")
        ).toLowerCase();
        if (/(bluez|bluetooth)/.test(hay)) return "󰂯";
        if (/(headset|headphone)/.test(hay)) return "󰋎";
        return "󰍬";
    }

    function _prettyStreamApp(raw) {
        const clean = String(raw || "").replace(/\s+/g, " ").trim();
        if (!clean)
            return "";
        const low = clean.toLowerCase();
        if (low === "vesktop") return "Vesktop";
        if (low === "firefox") return "Firefox";
        if (low === "spotify") return "Spotify";
        if (low === "chromium") return "Chromium";
        if (low === "discord") return "Discord";
        if (low === "mpv") return "mpv";
        if (low === "steam") return "Steam";
        return clean.length > 26 ? (clean.slice(0, 25) + "…") : clean;
    }

    function _cleanMediaSubtitle(rawMedia, appName) {
        const r = String(rawMedia || "").replace(/\s+/g, " ").replace(/\s+[-—]\s+mpv$/i, "").trim();
        if (!r)
            return "";
        const low = r.toLowerCase();
        const appLow = String(appName || "").toLowerCase();
        if (low === appLow || low === "(null)" || low === "null" || low === "n/a"
            || low === "playback" || low === "audiostream" || low === "audio stream"
            || /^audio stream #\d+$/.test(low) || /^alsa plug-in/.test(low) || /^webrtc/.test(low))
            return "";
        return r.length > 34 ? (r.slice(0, 33) + "…") : r;
    }

    function _resolveAppIcon(appName, binary, iconName) {
        const tries = [iconName, binary, appName];
        for (let i = 0; i < tries.length; i++) {
            const t = String(tries[i] || "").trim();
            if (!t)
                continue;
            const entry = DesktopEntries.heuristicLookup(t);
            if (entry && entry.icon) {
                const p = Quickshell.iconPath(String(entry.icon), true);
                if (p)
                    return p;
            }
            const direct = Quickshell.iconPath(t, true);
            if (direct)
                return direct;
        }
        return "";
    }

    readonly property string activeOutputName: {
        if (root.defaultSink) {
            const raw = root.defaultSink.description || root.defaultSink.nickname || root.defaultSink.name || "";
            const port = root._portHintForSink(root.defaultSink.name);
            const clean = root._cleanDeviceLabel(raw, port, false);
            if (clean !== "")
                return clean;
        }
        return root._cleanDeviceLabel(root.masterDesc, "", false) || "Audio Output";
    }

    readonly property string activeOutputIcon: root._outputIconFor(root.defaultSink, root.activeOutputName)

    readonly property string activeInputName: {
        if (root.defaultSource) {
            const raw = root.defaultSource.description || root.defaultSource.nickname || root.defaultSource.name || "";
            const clean = root._cleanDeviceLabel(raw, "", true);
            if (clean !== "")
                return clean;
        }
        return "Default Microphone";
    }

    readonly property string activeInputIcon: root._inputIconFor(root.defaultSource, root.activeInputName)

    // Reactive native PipeWire Output Devices (populated strictly while mixer/CC/hub is open)
    readonly property var outputDevices: {
        if (!root.mixerActive)
            return [];
        const nodes = root._allPwNodes;
        const out = [];
        for (let i = 0; i < nodes.length; i++) {
            const n = nodes[i];
            if (!n || (n.type & PwNodeType.Audio) === 0 || n.isStream || !n.isSink)
                continue;
            const props = n.properties || ({});
            const rawName = String(n.name || "");
            if (props["node.virtual"] === "true" || rawName.indexOf(".monitor") !== -1)
                continue;
            const port = root._portHintForSink(rawName);
            const clean = root._cleanDeviceLabel(n.description || n.nickname || rawName, port, false) || "Audio Output";
            out.push({
                node: n,
                id: n.id,
                name: clean,
                rawName: rawName,
                isDefault: !!root.defaultSink && n.id === root.defaultSink.id,
                icon: root._outputIconFor(n, clean + " " + port)
            });
        }
        out.sort((a, b) => a.name.toLowerCase().localeCompare(b.name.toLowerCase()));
        return out;
    }

    // Reactive native PipeWire Input Devices (real microphones only, excluding sink monitors)
    readonly property var inputDevices: {
        if (!root.mixerActive)
            return [];
        const nodes = root._allPwNodes;
        const out = [];
        for (let i = 0; i < nodes.length; i++) {
            const n = nodes[i];
            if (!n || (n.type & PwNodeType.Audio) === 0 || n.isStream || n.isSink)
                continue;
            const props = n.properties || ({});
            const rawName = String(n.name || "");
            const desc = String(n.description || n.nickname || rawName);
            const descLow = desc.toLowerCase();
            if (props["node.virtual"] === "true"
                || props["stream.monitor"] === "true"
                || props["media.class"] === "Audio/Sink"
                || rawName.indexOf(".monitor") !== -1
                || descLow.indexOf("monitor of ") !== -1)
                continue;
            const clean = root._cleanDeviceLabel(desc, "", true) || "Microphone";
            out.push({
                node: n,
                id: n.id,
                name: clean,
                rawName: rawName,
                isDefault: !!root.defaultSource && n.id === root.defaultSource.id,
                icon: root._inputIconFor(n, clean)
            });
        }
        out.sort((a, b) => a.name.toLowerCase().localeCompare(b.name.toLowerCase()));
        return out;
    }

    // Reactive native PipeWire Playback App Streams (strictly while mixer/CC is open)
    readonly property var appStreams: {
        if (!root.mixerActive)
            return [];
        const nodes = root._allPwNodes;
        const out = [];
        for (let i = 0; i < nodes.length; i++) {
            const n = nodes[i];
            if (!n || (n.type & PwNodeType.Audio) === 0 || !n.isStream || !n.isSink)
                continue;
            const props = n.properties || ({});
            if (props["stream.monitor"] === "true" || props["node.virtual"] === "true")
                continue;
            const rawApp = String(props["application.name"] || props["application.process.binary"] || n.description || n.name || "").trim();
            if (!rawApp)
                continue;
            const noiseCheck = (rawApp + " " + String(n.name || "")).toLowerCase();
            if (/\b(cava|quickshell|peak-detect|pavucontrol|easyeffects|pw-top|helvum|qpwgraph)\b/.test(noiseCheck))
                continue;
            const appName = root._prettyStreamApp(rawApp);
            if (!appName)
                continue;
            const vol = (n.audio && typeof n.audio.volume === "number") ? n.audio.volume : 1.0;
            const volPct = Math.max(0, Math.min(150, Math.round(vol * 100)));
            const muted = !!(n.audio && n.audio.muted === true);
            const boosted = root.isAppBoosted(appName, volPct);
            const binary = String(props["application.process.binary"] || "");
            const iconHint = String(props["application.icon-name"] || "");
            out.push({
                node: n,
                id: n.id,
                appName: appName,
                mediaName: root._cleanMediaSubtitle(props["media.name"] || "", appName),
                iconPath: root._resolveAppIcon(appName, binary, iconHint),
                fallbackIcon: /(spotify|mpv|vlc|music|rhythmbox)/.test(appName.toLowerCase()) ? "󰎈" : "󰕾",
                volume: vol,
                volumePct: volPct,
                muted: muted,
                boosted: boosted,
                maxPct: boosted ? 150 : 100
            });
        }
        out.sort((a, b) => {
            const cmp = a.appName.toLowerCase().localeCompare(b.appName.toLowerCase());
            return cmp !== 0 ? cmp : (a.id - b.id);
        });
        return out;
    }

    function _syncMixerTrackedNodes() {
        if (!root.mixerActive) {
            if (root._mixerTrackedNodes.length > 0)
                root._mixerTrackedNodes = [];
            return;
        }
        const nodes = root._allPwNodes;
        const next = [];
        for (let i = 0; i < nodes.length; i++) {
            const n = nodes[i];
            if (n && (n.type & PwNodeType.Audio) !== 0)
                next.push(n);
        }
        if (next.length === root._mixerTrackedNodes.length) {
            let same = true;
            for (let k = 0; k < next.length; k++) {
                if (next[k] !== root._mixerTrackedNodes[k]) {
                    same = false;
                    break;
                }
            }
            if (same)
                return;
        }
        root._mixerTrackedNodes = next;
    }

    // Independent Master Output 150% boost (persisted in Prefs.masterBoost; preserved if currently > 100%)
    readonly property bool masterBoostEnabled: Prefs.masterBoost || root.masterVolumePct > 100
    readonly property int masterMaxPct: root.masterBoostEnabled ? 150 : 100

    // Backward-compatible aliases (e.g. shell.qml IPC)
    readonly property bool boostEnabled: root.masterBoostEnabled
    readonly property int maxVolumePct: root.masterMaxPct

    function appKey(name) {
        return String(name || "").trim().toLowerCase();
    }

    function isAppBoosted(appName, currentVol) {
        const k = root.appKey(appName);
        const mapped = !!(k && Prefs.appBoostMap && Prefs.appBoostMap[k] === true);
        return mapped || ((currentVol || 0) > 100);
    }

    function appMaxPct(appName, currentVol) {
        return root.isAppBoosted(appName, currentVol) ? 150 : 100;
    }

    function appIdsForName(appName) {
        const k = root.appKey(appName);
        if (!k || !Array.isArray(root.apps))
            return "";
        for (let i = 0; i < root.apps.length; i++) {
            const a = root.apps[i];
            const ak = root.appKey(a.app);
            if (ak === k || ak.indexOf(k) !== -1 || k.indexOf(ak) !== -1)
                return String(a.ids || "");
        }
        return "";
    }

    // Minimal always-on tracker: default sink & source only (0% idle overhead)
    PwObjectTracker {
        objects: {
            const list = [];
            if (root.defaultSink) list.push(root.defaultSink);
            if (root.defaultSource) list.push(root.defaultSource);
            return list;
        }
    }

    // On-demand tracker: binds full audio device & app stream nodes STRICTLY while mixer/CC is open
    // (updated out-of-band via mixerTrackerSyncTimer using immutable registry traits only -> PipeWire 1.6 safe)
    PwObjectTracker {
        objects: root._mixerTrackedNodes
    }

    Timer {
        id: mixerTrackerSyncTimer
        interval: 45
        repeat: false
        onTriggered: root._syncMixerTrackedNodes()
    }

    on_AllPwNodesChanged: {
        if (root.mixerActive)
            mixerTrackerSyncTimer.restart();
    }

    onMixerActiveChanged: {
        mixerTrackerSyncTimer.restart();
        if (root.mixerActive)
            root.refresh();
    }

    // Event-driven PipeWire/PulseAudio listener (zero idle polling; folds bursts via 150ms debounce)
    Process {
        id: subProc
        command: [
            "sh", "-c",
            "if command -v setpriv >/dev/null 2>&1; then exec setpriv --pdeathsig TERM pactl subscribe; else exec pactl subscribe; fi"
        ]
        environment: ({ LC_ALL: "C" })
        onStarted: {
            root._subStartedAt = Date.now();
            eventDebounce.restart();
        }
        onExited: {
            eventDebounce.stop();
            const fastExit = (Date.now() - root._subStartedAt) < 1000;
            root._subQuickExits = fastExit ? (root._subQuickExits + 1) : 0;
            reconnectTimer.interval = Math.min(60000, 2000 * Math.pow(2, Math.max(0, root._subQuickExits - 3)));
            reconnectTimer.restart();
        }
        stdout: SplitParser {
            onRead: (line) => {
                if (root.dragging || HardwareService.gameMode || HyprService.screenLocked)
                    return;
                const isStreamEv = line.indexOf(" on sink-input") !== -1 || line.indexOf(" on source-output") !== -1;
                if (isStreamEv) {
                    // Only snapshot stream events when mixer/CC or live Cava visualizer needs them
                    if (root.mixerActive || (Prefs.cavaEnabled && CavaService.bars > 0))
                        eventDebounce.restart();
                    return;
                }
                if (line.indexOf(" on sink ") !== -1
                    || line.indexOf(" on source ") !== -1
                    || line.indexOf(" on card ") !== -1
                    || line.indexOf(" on server") !== -1) {
                    eventDebounce.restart();
                }
            }
        }
    }

    Timer {
        id: eventDebounce
        interval: 150
        repeat: false
        onTriggered: {
            if (HardwareService.gameMode || HyprService.screenLocked)
                return;
            if (snapProc.running)
                eventDebounce.restart();
            else if (!root.dragging)
                root.refresh();
        }
    }

    Timer {
        id: reconnectTimer
        interval: 2000
        repeat: false
        onTriggered: {
            if (!subProc.running)
                subProc.running = true;
        }
    }

    Timer {
        id: postActionRefresh
        interval: 180
        repeat: false
        onTriggered: root.refresh()
    }

    Process {
        id: snapProc
        command: [
            "sh", "-c",
            "export LC_NUMERIC=C; " +
            "dsink=$(timeout 2 pactl get-default-sink 2>/dev/null || echo ''); " +
            "sinks=$(timeout 2 pactl -f json list sinks 2>/dev/null || echo '[]'); " +
            "apps=$(timeout 2 pactl -f json list sink-inputs 2>/dev/null || echo '[]'); " +
            "mic=$(timeout 2 pactl get-source-mute @DEFAULT_SOURCE@ 2>/dev/null || echo ''); " +
            "mic_m=false; case \"$mic\" in *yes*) mic_m=true ;; esac; " +
            "mpv_t=''; case \"$apps\" in *mpv*|*MPV*) mpv_t=$(timeout 0.6 playerctl -p mpv metadata title 2>/dev/null | tr -d '\\r\\n' || true) ;; esac; " +
            "case \"$sinks\" in '['*) ;; *) sinks='[]' ;; esac; " +
            "case \"$apps\" in '['*) ;; *) apps='[]' ;; esac; " +
            "jq -cn --arg ds \"$dsink\" --arg mpvt \"$mpv_t\" --argjson mm \"$mic_m\" --argjson sinks \"$sinks\" --argjson apps \"$apps\" '" +
            "def avg_pct: [(.volume // {}) | to_entries[]?.value.value_percent // empty | rtrimstr(\"%\") | tonumber] | if length > 0 then (add / length | round) else 0 end | if . > 150 then 150 elif . < 0 then 0 else . end; " +
            "def clean($n): tostring | gsub(\"^\\\\([0-9]+\\\\)\\\\s*\"; \"\") | gsub(\"[[:space:]]+\"; \" \") | sub(\"^ \"; \"\") | sub(\" $\"; \"\") | if length > $n then .[0:($n-1)] + \"…\" else . end; " +
            "def pretty_app: tostring | gsub(\"[[:space:]]+\"; \" \") | sub(\"^ \"; \"\") | sub(\" $\"; \"\") | (ascii_downcase) as $lc | if $lc == \"vesktop\" then \"Vesktop\" elif $lc == \"firefox\" then \"Firefox\" elif $lc == \"spotify\" then \"Spotify\" elif $lc == \"chromium\" then \"Chromium\" elif $lc == \"discord\" then \"Discord\" elif $lc == \"mpv\" then \"mpv\" else . end | clean(22); " +
            "def is_noise($r; $alc): ($r | ascii_downcase) as $m | ($r == \"\" or $m == \"(null)\" or $m == \"null\" or $m == \"n/a\" or $m == \"playback\" or $m == \"audiostream\" or $m == \"audio stream\" or ($m | test(\"^audio stream #[0-9]+$\")) or ($m | test(\"^alsa plug-in\")) or ($m | test(\"^webrtc\")) or ($m == $alc)); " +
            "def clean_media($an): ($an | ascii_downcase) as $alc | (tostring | gsub(\"^[[:space:]]+|[[:space:]]+$\"; \"\") | gsub(\"\\\\s+[-—]\\\\s+mpv$\"; \"\")) as $r | if $alc == \"mpv\" then (if ($mpvt|length)>0 then ($mpvt|clean(26)) elif (is_noise($r;$alc)|not) then ($r|clean(26)) else \"\" end) elif is_noise($r;$alc) then \"\" else ($r|clean(26)) end; " +
            "def clean_sink: tostring | gsub(\"\\\\s*\\\\((HDMI|DisplayPort|Analog|Digital)[^)]*\\\\)\"; \"\") | gsub(\"\\\\s+(Analog|Digital) Stereo$\"; \"\") | gsub(\"\\\\s+Digital Surround.*$\"; \"\") | clean(28); " +
            "($sinks | map(select(.name == $ds)) | .[0] // $sinks[0] // null) as $cur | " +
            "($apps | map(select((.corked // false) == false or ((.properties[\"application.name\"] // .properties[\"application.process.binary\"] // \"\") | ascii_downcase | test(\"firefox|chrom|brave|vesktop|discord|spotify|mpv|vlc|steam|wine|proton\")))) " +
            "| map(((.properties[\"application.name\"] // .properties[\"application.process.binary\"] // .properties[\"media.name\"] // \"App\") | pretty_app) as $an | {id: (.index | tostring), app: $an, media: ((.properties[\"media.name\"] // \"\") | clean_media($an)), vol: avg_pct, mute: (.mute // false), corked: (.corked // false)}) " +
            "| group_by(.app | ascii_downcase) " +
            "| map({ids: (map(.id) | join(\",\")), count: length, app: .[0].app, media: ((map(.media) | map(select(length > 0)) | .[0]) // \"\"), vol: (map(.vol) | max), mute: (all(.mute)), active: (any(.corked | not))}) " +
            "| map(select(.active or .media != \"\" or (.app | ascii_downcase | test(\"firefox|chrom|brave|vesktop|discord|spotify|mpv|vlc\")))) | sort_by(.app | ascii_downcase)) as $grouped | " +
            "{master_vol: (if $cur then ($cur | avg_pct) else 0 end), master_mute: (if $cur then ($cur.mute // false) else false end), master_desc: (if $cur then (($cur.description // $cur.name // \"Output\") | clean_sink) else \"No Output\" end), headphones: (if $cur then ((($cur.active_port // \"\") + \" \" + ($cur.description // \"\") + \" \" + ($cur.name // \"\")) | ascii_downcase | test(\"headphone|headset|earphone|airpods|buds|bluez\")) else false end), mic_mute: $mm, sinks: ($sinks | map({name: .name, desc: (.description // .name), port: (.active_port // \"\"), active: (.name == $ds)})), apps: $grouped}'"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = text.trim();
                if (!raw)
                    return;
                try {
                    const obj = JSON.parse(raw);
                    if (typeof obj.master_vol === "number") {
                        root.snapMasterVol = obj.master_vol;
                        if (obj.master_vol > 100 && !Prefs.masterBoost)
                            Prefs.set("masterBoost", true);
                    }
                    if (typeof obj.master_mute === "boolean")
                        root.snapMasterMuted = obj.master_mute;
                    if (typeof obj.mic_mute === "boolean")
                        root.snapMicMuted = obj.mic_mute;
                    if (typeof obj.master_desc === "string")
                        root.masterDesc = root._cleanDeviceLabel(obj.master_desc, "", false) || obj.master_desc;
                    if (typeof obj.headphones === "boolean")
                        root.activeSinkHeadphones = obj.headphones;
                    if (Array.isArray(obj.sinks)) {
                        root.sinks = obj.sinks.map((s) => ({
                            name: s.name,
                            desc: root._cleanDeviceLabel(s.desc || s.name, s.port || "", false) || s.name,
                            port: s.port || "",
                            active: !!s.active
                        }));
                        for (let si = 0; si < root.sinks.length; si++) {
                            if (root.sinks[si].active) {
                                root.masterDesc = root.sinks[si].desc;
                                break;
                            }
                        }
                    }
                    if (Array.isArray(obj.apps)) {
                        root.apps = obj.apps;
                        // Preserve boost flag for any app currently above 100%
                        for (let i = 0; i < obj.apps.length; i++) {
                            const a = obj.apps[i];
                            if ((a.vol || 0) > 100)
                                Prefs.setAppBoost(a.app, true);
                        }
                    }
                } catch (e) {
                }
            }
        }
    }

    function refresh() {
        if (!snapProc.running)
            snapProc.running = true;
    }

    // Master-only 150% boost toggle (never touches app streams)
    function toggleMasterBoost() {
        const next = !root.masterBoostEnabled;
        Prefs.set("masterBoost", next);
        if (!next && root.masterVolumePct > 100) {
            root.setMasterPct(100);
        }
        postActionRefresh.restart();
    }

    function toggleBoost() {
        root.toggleMasterBoost();
    }

    // Per-app 150% boost toggle (never touches Master or other apps)
    function toggleAppBoost(appName, ids, currentVol) {
        const k = root.appKey(appName);
        if (!k)
            return;
        const currentlyBoosted = root.isAppBoosted(k, currentVol);
        const next = !currentlyBoosted;
        Prefs.setAppBoost(k, next);
        if (!next && (currentVol || 0) > 100) {
            const targetIds = ids || root.appIdsForName(k);
            if (targetIds)
                root._applyIdsVolume(targetIds, 100);
        }
        postActionRefresh.restart();
    }

    function _applyIdsVolume(idsCsv, pct) {
        const cleanIds = String(idsCsv || "").trim();
        if (!cleanIds)
            return;
        Quickshell.execDetached([
            "sh", "-c",
            "IFS=,; for sid in $1; do case \"$sid\" in ''|*[!0-9]*) continue ;; esac; timeout 2 pactl set-sink-input-volume \"$sid\" \"${2}%\" >/dev/null 2>&1 || true; done",
            "arzon-app-vol", cleanIds, String(pct)
        ]);
    }

    function setDefaultOutput(node) {
        if (!node)
            return;
        Pipewire.preferredDefaultAudioSink = node;
        const port = root._portHintForSink(node.name);
        const clean = root._cleanDeviceLabel(node.description || node.nickname || node.name || "", port, false);
        if (clean !== "")
            root.masterDesc = clean;
        const icon = root._outputIconFor(node, clean + " " + port);
        root.activeSinkHeadphones = (icon === "󰋋" || icon === "󰂯");
        postActionRefresh.restart();
    }

    function setDefaultInput(node) {
        if (!node)
            return;
        Pipewire.preferredDefaultAudioSource = node;
        postActionRefresh.restart();
    }

    function setNodeVolume(node, v, allowBoost) {
        if (!node || !node.audio)
            return;
        const cap = allowBoost ? 1.5 : 1.0;
        const clamped = Math.max(0.0, Math.min(cap, Math.round((Number(v) || 0.0) * 100) / 100));
        node.audio.volume = clamped;
    }

    function toggleNodeMute(node) {
        if (!node || !node.audio)
            return;
        node.audio.muted = !node.audio.muted;
    }

    function setMicPct(pct) {
        const clamped = Math.max(0, Math.min(100, Math.round(pct)));
        if (root.sourceReady) {
            root.defaultSource.audio.volume = clamped / 100.0;
        } else {
            Quickshell.execDetached(["pactl", "set-source-volume", "@DEFAULT_SOURCE@", clamped + "%"]);
        }
    }

    function stepMic(delta) {
        root.setMicPct(root.micVolumePct + Math.round(delta));
    }

    function toggleStreamBoost(stream) {
        if (!stream || !stream.appName)
            return;
        const k = root.appKey(stream.appName);
        if (!k)
            return;
        const currentlyBoosted = root.isAppBoosted(k, stream.volumePct);
        const next = !currentlyBoosted;
        Prefs.setAppBoost(k, next);
        if (!next && stream.node && stream.node.audio && (stream.node.audio.volume || 0) > 1.0)
            stream.node.audio.volume = 1.0;
    }

    function setMasterPct(pct) {
        const clamped = Math.max(0, Math.min(root.masterMaxPct, Math.round(pct)));
        root.snapMasterVol = clamped;
        if (root.sinkReady) {
            root.defaultSink.audio.volume = clamped / 100.0;
        } else {
            Quickshell.execDetached(["pactl", "set-sink-volume", "@DEFAULT_SINK@", clamped + "%"]);
        }
    }

    function stepMaster(delta, showOsd) {
        const next = Math.max(0, Math.min(root.masterMaxPct, root.masterVolumePct + Math.round(delta)));
        root.setMasterPct(next);
        if (showOsd)
            OsdService.showVolume(next, false, root.activeSinkHeadphones, root.masterMaxPct);
        postActionRefresh.restart();
    }

    function toggleMasterMute(showOsd) {
        const nextMuted = !root.masterMuted;
        root.snapMasterMuted = nextMuted;
        Quickshell.execDetached(["pactl", "set-sink-mute", "@DEFAULT_SINK@", "toggle"]);
        if (showOsd)
            OsdService.showVolume(root.masterVolumePct, nextMuted, root.activeSinkHeadphones, root.masterMaxPct);
        postActionRefresh.restart();
    }

    function toggleMicMute(showOsd) {
        const nextMuted = !root.micMuted;
        root.snapMicMuted = nextMuted;
        Quickshell.execDetached(["pactl", "set-source-mute", "@DEFAULT_SOURCE@", "toggle"]);
        SoundService.playMic(nextMuted);
        if (showOsd)
            OsdService.showMic(nextMuted);
        postActionRefresh.restart();
    }

    function setAppGroupPct(ids, pct, appName) {
        const maxV = appName ? root.appMaxPct(appName, 0) : 150;
        const clamped = Math.max(0, Math.min(maxV, Math.round(pct)));
        root._applyIdsVolume(ids, clamped);
        postActionRefresh.restart();
    }

    function toggleAppGroupMute(ids) {
        Quickshell.execDetached([root.audioCtl, "app-mute", String(ids)]);
        postActionRefresh.restart();
    }

    function setSink(name) {
        const target = String(name || "").trim();
        if (!target)
            return;
        Quickshell.execDetached([
            "sh", "-c",
            "target=\"$1\"; pactl set-default-sink \"$target\" >/dev/null 2>&1 || exit 0; " +
            "for sid in $(pactl list short sink-inputs 2>/dev/null | awk '{print $1}'); do " +
            "  pactl move-sink-input \"$sid\" \"$target\" >/dev/null 2>&1 || true; " +
            "done",
            "arzon-set-sink", target
        ]);
        postActionRefresh.restart();
    }

    Process {
        id: cycleProc
        command: [
            "sh", "-c",
            "export LC_ALL=C; " +
            "cur=$(timeout 2 pactl get-default-sink 2>/dev/null || true); " +
            "sinks=$(timeout 2 pactl -f json list sinks 2>/dev/null || echo '[]'); " +
            "case \"$sinks\" in '['*) ;; *) exit 0 ;; esac; " +
            "picked=$(printf '%s' \"$sinks\" | jq -r --arg cur \"$cur\" '" +
            "  def clean_sink: tostring | gsub(\"\\\\s*\\\\((HDMI|DisplayPort|Analog|Digital)[^)]*\\\\)\"; \"\") | gsub(\"\\\\s+(Analog|Digital) Stereo$\"; \"\") | gsub(\"\\\\s+Digital Surround.*$\"; \"\") | gsub(\"[[:space:]]+\"; \" \") | sub(\"^ \"; \"\") | sub(\" $\"; \"\"); " +
            "  [.[] | select(((.ports // []) | length == 0) or ([.ports[]? | .availability != \"not available\"] | any))] as $avail | " +
            "  if ($avail | length) == 0 then \"\" else " +
            "    (($avail | map(.name) | index($cur)) as $i | if $i != null then ($i + 1) % ($avail | length) else 0 end) as $ni | " +
            "    $avail[$ni] | .name + \"\\t\" + ((.description // .properties.\"device.description\" // .name) | clean_sink) + \"\\t\" + (if (((.active_port // \"\") + \" \" + (.description // \"\") + \" \" + (.name // \"\")) | ascii_downcase | test(\"headphone|headset|earphone|airpods|buds|bluez\")) then \"1\" else \"0\" end) " +
            "  end'); " +
            "[ -n \"$picked\" ] || { printf '__NONE__\\n'; exit 0; }; " +
            "next_name=$(printf '%s' \"$picked\" | cut -f1); " +
            "next_desc=$(printf '%s' \"$picked\" | cut -f2); " +
            "is_hp=$(printf '%s' \"$picked\" | cut -f3); " +
            "pactl set-default-sink \"$next_name\" >/dev/null 2>&1 || true; " +
            "for sid in $(pactl list short sink-inputs 2>/dev/null | awk '{print $1}'); do " +
            "  pactl move-sink-input \"$sid\" \"$next_name\" >/dev/null 2>&1 || true; " +
            "done; " +
            "printf '%s\\t%s\\n' \"$next_desc\" \"$is_hp\""
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = text.trim();
                if (!raw || raw === "__NONE__") {
                    OsdService.showMessage("󰝟", "No Audio Outputs", "", false, true, 1600);
                    return;
                }
                const parts = raw.split("\t");
                const desc = (parts[0] || "Audio Output").trim();
                root.activeSinkHeadphones = (parts[1] || "0").trim() === "1";
                root.masterDesc = desc;
                OsdService.showAudioOutput(desc);
                postActionRefresh.restart();
            }
        }
    }

    // Cycle to the next available audio output (filtering out unplugged "not available" ports),
    // move active streams to the new sink, and show native click-through OSD feedback.
    function cycleAudioOutput() {
        if (!cycleProc.running)
            cycleProc.running = true;
    }

    function nextSink() {
        root.cycleAudioOutput();
    }

    Component.onCompleted: {
        root.refresh();
        subProc.running = true;
    }

    Component.onDestruction: {
        mixerTrackerSyncTimer.stop();
        reconnectTimer.stop();
        eventDebounce.stop();
        postActionRefresh.stop();
        if (subProc.running)
            subProc.running = false;
        if (snapProc.running)
            snapProc.running = false;
        if (cycleProc.running)
            cycleProc.running = false;
    }
}
