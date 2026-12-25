pragma Singleton

import QtQuick
import Quickshell
import ".."

// Lightweight non-blocking sound effects service (Notifications, Recording & subtle system micro-sounds).
// Plays local self-contained WAV/OGA assets under assets/sounds/ via pw-play (with paplay fallback),
// with per-event debounce and strict respect for DND and Game Mode.
Singleton {
    id: root

    readonly property string soundsDir: Quickshell.shellPath("assets/sounds")
    property var _lastPlayed: ({})

    readonly property var notifSoundOptions: [
        { id: "default", label: "Default", file: "notify.wav" },
        { id: "chime",   label: "Chime",   file: "chime.oga" },
        { id: "glint",   label: "Glint",   file: "glint.oga" },
        { id: "pulse",   label: "Pulse",   file: "pulse.oga" },
        { id: "tap",     label: "Tap",     file: "tap.oga" },
        { id: "none",    label: "None",    file: "" }
    ]

    function _notifFileFor(toneId) {
        const key = String(toneId || Prefs.notifSound || "default");
        for (let i = 0; i < root.notifSoundOptions.length; i++) {
            if (root.notifSoundOptions[i].id === key)
                return root.notifSoundOptions[i].file;
        }
        return "notify.wav";
    }

    function _playFile(key, filename, gapMs, vol) {
        if (!filename || filename === "")
            return;
        const now = Date.now();
        const minGap = gapMs !== undefined ? gapMs : 200;
        if (now - (root._lastPlayed[key] || 0) < minGap)
            return;
        root._lastPlayed[key] = now;

        const pwVol = (vol !== undefined) ? String(vol) : "0.52";
        const paVol = String(Math.round(65536 * Math.min(1.0, Math.max(0.1, Number(pwVol)))));
        const path = root.soundsDir + "/" + filename;
        Quickshell.execDetached([
            "sh", "-c",
            "f=\"$1\"; pv=\"$2\"; av=\"$3\"; [ -r \"$f\" ] || exit 0; " +
            "if command -v pw-play >/dev/null 2>&1; then exec pw-play --volume \"$pv\" \"$f\" >/dev/null 2>&1; " +
            "elif command -v paplay >/dev/null 2>&1; then exec paplay --volume \"$av\" \"$f\" >/dev/null 2>&1; fi",
            "arzon-sound", path, pwVol, paVol
        ]);
    }

    function playNotify() {
        if (!Prefs.soundNotif || Prefs.notifSound === "none")
            return;
        if (Prefs.notifMode === "dnd" || HardwareService.gameMode)
            return;
        root._playFile("notify", root._notifFileFor(Prefs.notifSound), 350, "0.55");
    }

    function playTimerDone() {
        if (!Prefs.soundNotif)
            return;
        if (HardwareService.gameMode || (Prefs.autoPauseFullscreen && HyprService.activeFullscreen))
            return;
        const f = Prefs.notifSound === "none" ? "chime.oga" : root._notifFileFor(Prefs.notifSound);
        root._playFile("timer-done", f, 350, "0.58");
    }

    function playRecStart() {
        if (!Prefs.soundRec)
            return;
        root._playFile("rec-start", "rec-start.wav", 250, "0.55");
    }

    function playRecStop() {
        if (!Prefs.soundRec)
            return;
        root._playFile("rec-stop", "rec-stop.wav", 250, "0.55");
    }

    function playScreenshot() {
        if (!Prefs.soundScreenshot || Prefs.notifMode === "dnd" || HardwareService.gameMode)
            return;
        root._playFile("screenshot", "capture.oga", 220, "0.48");
    }

    function playMic(muted) {
        if (!Prefs.soundMic || HardwareService.gameMode)
            return;
        root._playFile("mic", muted ? "mic-off.oga" : "mic-on.oga", 180, "0.45");
    }

    function playBluetooth(connected) {
        if (!Prefs.soundBluetooth || Prefs.notifMode === "dnd" || HardwareService.gameMode)
            return;
        root._playFile("bluetooth", connected ? "bt-in.oga" : "bt-out.oga", 250, "0.46");
    }

    function playCapsLock(on) {
        if (!Prefs.soundCapsLock || HardwareService.gameMode)
            return;
        root._playFile("capslock", on ? "caps-on.oga" : "caps-off.oga", 180, "0.38");
    }

    function preview(kind) {
        const k = String(kind || "notify");
        if (k === "rec-start") {
            root._playFile("preview-rec-start", "rec-start.wav", 120, "0.55");
        } else if (k === "rec-stop") {
            root._playFile("preview-rec-stop", "rec-stop.wav", 120, "0.55");
        } else if (k === "screenshot") {
            root._playFile("preview-shot", "capture.oga", 120, "0.48");
        } else if (k === "mic") {
            root._playFile("preview-mic", "mic-on.oga", 120, "0.45");
        } else if (k === "bluetooth") {
            root._playFile("preview-bt", "bt-in.oga", 120, "0.46");
        } else if (k === "capslock") {
            root._playFile("preview-caps", "caps-on.oga", 120, "0.38");
        } else if (k === "notify") {
            const f = root._notifFileFor(Prefs.notifSound);
            if (f !== "")
                root._playFile("preview-notify", f, 120, "0.55");
        } else {
            const f = root._notifFileFor(k);
            if (f !== "")
                root._playFile("preview-tone", f, 120, "0.55");
        }
    }
}
