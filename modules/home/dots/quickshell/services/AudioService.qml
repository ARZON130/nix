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
    readonly property bool mixerActive: root.mixerOpen || root.ccOpen
    property bool dragging: false
    property double _subStartedAt: 0
    property int _subQuickExits: 0

    readonly property int masterVolumePct: {
        const raw = root.sinkReady ? Math.round((root.defaultSink.audio.volume || 0) * 100) : root.snapMasterVol;
        return Math.max(0, Math.min(150, raw));
    }
    readonly property bool masterMuted: root.sinkReady ? (root.defaultSink.audio.muted === true) : root.snapMasterMuted
    readonly property bool micMuted: root.sourceReady ? (root.defaultSource.audio.muted === true) : root.snapMicMuted
    readonly property bool over100: root.masterVolumePct > 100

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

    PwObjectTracker {
        objects: {
            const list = [];
            if (root.defaultSink) list.push(root.defaultSink);
            if (root.defaultSource) list.push(root.defaultSource);
            return list;
        }
    }

    onMixerActiveChanged: {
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
                if (line.indexOf(" on sink") !== -1
                    || line.indexOf(" on source") !== -1
                    || line.indexOf(" on card") !== -1
                    || line.indexOf(" on server") !== -1) {
                    if (!root.dragging)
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
            "{master_vol: (if $cur then ($cur | avg_pct) else 0 end), master_mute: (if $cur then ($cur.mute // false) else false end), master_desc: (if $cur then (($cur.description // $cur.name // \"Output\") | clean_sink) else \"No Output\" end), headphones: (if $cur then ((($cur.active_port // \"\") + \" \" + ($cur.description // \"\") + \" \" + ($cur.name // \"\")) | ascii_downcase | test(\"headphone|headset|earphone|airpods|buds|bluez\")) else false end), mic_mute: $mm, sinks: ($sinks | map({name: .name, desc: ((.description // .name) | clean_sink), active: (.name == $ds)})), apps: $grouped}'"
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
                        root.masterDesc = obj.master_desc;
                    if (typeof obj.headphones === "boolean")
                        root.activeSinkHeadphones = obj.headphones;
                    if (Array.isArray(obj.sinks))
                        root.sinks = obj.sinks;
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

    function setMasterPct(pct) {
        const clamped = Math.max(0, Math.min(root.masterMaxPct, Math.round(pct)));
        root.snapMasterVol = clamped;
        Quickshell.execDetached(["pactl", "set-sink-volume", "@DEFAULT_SINK@", clamped + "%"]);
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
        reconnectTimer.stop();
        eventDebounce.stop();
        postActionRefresh.stop();
        if (subProc.running)
            subProc.running = false;
        if (snapProc.running)
            snapProc.running = false;
    }
}
