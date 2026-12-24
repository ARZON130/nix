pragma Singleton

import QtQuick
import Quickshell
import ".."

// Lightweight non-blocking sound effects service (Notifications + Screen Recording)
// playing self-contained WAV assets via pw-play (with paplay fallback) and burst debounce.
Singleton {
    id: root

    readonly property string soundsDir: Quickshell.shellPath("assets/sounds")
    property var _lastPlayed: ({})

    function _playFile(key, filename, gapMs) {
        const now = Date.now();
        const minGap = gapMs !== undefined ? gapMs : 160;
        if (now - (root._lastPlayed[key] || 0) < minGap)
            return;
        root._lastPlayed[key] = now;

        const path = root.soundsDir + "/" + filename;
        Quickshell.execDetached([
            "sh", "-c",
            "f=\"$1\"; [ -r \"$f\" ] || exit 0; " +
            "if command -v pw-play >/dev/null 2>&1; then exec pw-play --volume 0.55 \"$f\" >/dev/null 2>&1; " +
            "elif command -v paplay >/dev/null 2>&1; then exec paplay --volume 42000 \"$f\" >/dev/null 2>&1; fi",
            "arzon-sound", path
        ]);
    }

    function playNotify() {
        if (!Prefs.soundNotif)
            return;
        if (Prefs.notifMode === "dnd")
            return;
        root._playFile("notify", "notify.wav", 400);
    }

    function playTimerDone() {
        if (!Prefs.soundNotif)
            return;
        if (HardwareService.gameMode || (Prefs.autoPauseFullscreen && HyprService.activeFullscreen))
            return;
        root._playFile("timer-done", "notify.wav", 400);
    }

    function playRecStart() {
        if (!Prefs.soundRec)
            return;
        root._playFile("rec-start", "rec-start.wav", 250);
    }

    function playRecStop() {
        if (!Prefs.soundRec)
            return;
        root._playFile("rec-stop", "rec-stop.wav", 250);
    }

    function preview(kind) {
        if (kind === "rec-start")
            root._playFile("preview-rec-start", "rec-start.wav", 120);
        else if (kind === "rec-stop")
            root._playFile("preview-rec-stop", "rec-stop.wav", 120);
        else
            root._playFile("preview-notify", "notify.wav", 120);
    }
}
