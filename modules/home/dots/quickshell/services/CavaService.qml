pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import ".."

// On-demand Cava audio visualizer singleton (zero CPU when no visualizer is active or audio is idle).
Singleton {
    id: root

    readonly property string confPath: Quickshell.env("HOME") + "/.cache/arzon/qs-cava.conf"
    property var demands: ({})
    property var levels: []
    property int liveBars: 0
    property double lastMotion: 0
    property bool active: false

    readonly property int bars: {
        let best = 0;
        for (const k in root.demands)
            best = Math.max(best, root.demands[k]);
        return Math.min(64, best);
    }

    // Pause Cava automatically in fullscreen (when enabled), Game Mode, or LockScreen for zero CPU overhead.
    // Also gate Cava on live audio activity (MPRIS playing or active PipeWire stream) with a 4s grace
    // period so track transitions never stutter while silent desktops spend 0% CPU on cava.
    readonly property bool gamingQuiet: (Prefs.autoPauseFullscreen && HyprService.activeFullscreen)
        || HardwareService.gameMode
        || HyprService.screenLocked
    readonly property bool audioSounding: {
        if (MediaService.playing)
            return true;
        const list = AudioService.apps || [];
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].active && !list[i].mute)
                return true;
        }
        return false;
    }
    property bool audioIdle: true
    readonly property bool shouldRun: Prefs.cavaEnabled && root.bars > 0 && !root.gamingQuiet && !root.audioIdle

    Component.onCompleted: root.audioIdle = !root.audioSounding

    onAudioSoundingChanged: {
        if (root.audioSounding) {
            audioGraceTimer.stop();
            root.audioIdle = false;
        } else {
            audioGraceTimer.restart();
        }
    }

    Timer {
        id: audioGraceTimer
        interval: 4000
        repeat: false
        onTriggered: {
            if (!root.audioSounding)
                root.audioIdle = true;
        }
    }

    function want(uid, count) {
        if (!uid)
            return;
        const n = Math.max(12, Math.min(64, Math.round(count || Prefs.cavaBars)));
        if (root.demands[uid] === n)
            return;
        const d = {};
        for (const k in root.demands) d[k] = root.demands[k];
        d[uid] = n;
        root.demands = d;
    }

    function drop(uid) {
        if (!uid || root.demands[uid] === undefined)
            return;
        const d = {};
        for (const k in root.demands) {
            if (k !== uid) d[k] = root.demands[k];
        }
        root.demands = d;
    }

    function confText(n) {
        return "[general]\nbars = " + n + "\nframerate = 45\nautosens = 1\n\n"
             + "[smoothing]\nnoise_reduction = 50\n\n"
             + "[output]\nmethod = raw\nraw_target = /dev/stdout\ndata_format = ascii\n"
             + "ascii_max_range = 100\nbar_delimiter = 32\nframe_delimiter = 10\nchannels = mono\n";
    }

    function syncProcess() {
        if (!root.shouldRun) {
            cavaProc.running = false;
            root.liveBars = 0;
            root.levels = [];
            root.active = false;
            return;
        }
        if (cavaProc.running && root.liveBars === root.bars)
            return;
        root.liveBars = root.bars;
        cavaProc.running = false;
        cavaProc.command = [
            "sh", "-c",
            "command -v cava >/dev/null 2>&1 || exit 0; mkdir -p \"$(dirname \"$2\")\" && printf '%s' \"$1\" > \"$2\" && exec cava -p \"$2\"",
            "arzon-cava", root.confText(root.bars), root.confPath
        ];
        cavaProc.running = true;
    }

    onBarsChanged: restartTimer.restart()
    onShouldRunChanged: restartTimer.restart()

    Timer {
        id: restartTimer
        interval: 220
        repeat: false
        onTriggered: root.syncProcess()
    }

    Timer {
        interval: 150
        repeat: true
        running: cavaProc.running
        onTriggered: root.active = (Date.now() - root.lastMotion) < 600
    }

    Process {
        id: cavaProc
        running: false
        onRunningChanged: {
            if (!cavaProc.running) {
                root.levels = [];
                root.active = false;
            }
        }
        stdout: SplitParser {
            onRead: (line) => {
                const raw = line.trim();
                if (!raw)
                    return;
                const parts = raw.split(/\s+/);
                const out = [];
                let moved = false;
                for (let i = 0; i < parts.length; i++) {
                    const v = Math.max(0, Math.min(1, (parseInt(parts[i], 10) || 0) / 100.0));
                    if (v > 0.02) moved = true;
                    out.push(v);
                }
                if (moved) {
                    root.lastMotion = Date.now();
                    root.active = true;
                }
                root.levels = out;
            }
        }
    }
}
