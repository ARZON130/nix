pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import ".."

// Strictly on-demand synchronized lyrics service powered by LRCLIB (https://lrclib.net)
// with persistent disk caching in ~/.cache/arzon/lyrics/.
// Performs ZERO network requests and runs ZERO timers while `active` is false.
Singleton {
    id: root

    // Set true strictly while MediaPlayerPanel is open AND its Lyrics view is visible
    property bool active: false

    readonly property string cacheDir: Quickshell.env("HOME") + "/.cache/arzon/lyrics"
    readonly property string trackTitle: MediaService.hasPlayer ? String(MediaService.title || "").trim() : ""
    readonly property string trackArtist: MediaService.hasPlayer ? String(MediaService.artist || "").trim() : ""
    readonly property int trackDuration: MediaService.hasPlayer ? Math.max(0, Math.round(MediaService.duration || 0)) : 0
    readonly property string trackKey: {
        if (!MediaService.hasPlayer || root.trackTitle === "" || root.trackTitle === "Nothing playing")
            return "";
        return root.trackTitle + "\u0001" + root.trackArtist + "\u0001" + root.trackDuration;
    }

    // "idle" | "loading" | "found" | "instrumental" | "none" | "offline"
    property string status: "idle"
    property bool synced: false
    property var lines: []
    property string loadedKey: ""
    property string matchedTitle: ""
    property string matchedArtist: ""

    // Smooth interpolated playback position (seconds) while synced lyrics are active & playing
    property real livePos: 0
    property real _posBase: 0
    property double _posStamp: Date.now()
    property int currentIndex: -1

    function _cleanTitle(raw) {
        return String(raw || "")
            .replace(/\s*[\(\[][^)\]]*(official|video|audio|lyrics?|mv|hd|4k|remaster|explicit|visualizer|topic)[^)\]]*[\)\]]/gi, "")
            .replace(/\s*[\(\[]feat\.?[^)\]]*[\)\]]/gi, "")
            .replace(/\s+/g, " ")
            .trim();
    }

    function _cleanArtist(raw) {
        return String(raw || "")
            .replace(/\s*-\s*Topic$/i, "")
            .replace(/\s*VEVO$/i, "")
            .trim();
    }

    function _hashKey(s) {
        let h = 5381;
        for (let i = 0; i < s.length; i++)
            h = ((h * 33) ^ s.charCodeAt(i)) >>> 0;
        return h.toString(16);
    }

    function _parseStamp(str) {
        const m = /^(\d+):(\d+(?:\.\d+)?)$/.exec(String(str || "").trim());
        return m ? (parseInt(m[1], 10) * 60 + parseFloat(m[2])) : -1;
    }

    function _parseLrc(src) {
        const out = [];
        const rows = String(src || "").split(/\r?\n/);
        for (let i = 0; i < rows.length; i++) {
            let row = rows[i];
            const stamps = [];
            const re = /^\s*\[(\d+:\d+(?:\.\d+)?)\]/;
            let m = re.exec(row);
            while (m) {
                const sec = root._parseStamp(m[1]);
                if (sec >= 0)
                    stamps.push(sec);
                row = row.slice(m[0].length);
                m = re.exec(row);
            }
            if (stamps.length === 0)
                continue;
            // Strip enhanced word-level <mm:ss.xx> tags into clean readable line text
            const text = row.replace(/<\d+:\d+(?:\.\d+)?>/g, "").replace(/\s+/g, " ").trim();
            for (let s = 0; s < stamps.length; s++)
                out.push({ t: stamps[s], text: text !== "" ? text : "♪" });
        }
        out.sort((a, b) => a.t - b.t);
        return out;
    }

    function _pickRecord(parsed, artist, dur) {
        const list = Array.isArray(parsed)
            ? parsed
            : (parsed && typeof parsed === "object" ? [parsed] : []);
        const aLow = root._cleanArtist(artist).toLowerCase();
        let best = null;
        let bestScore = -1e9;
        for (let i = 0; i < list.length; i++) {
            const r = list[i];
            if (!r || (!r.syncedLyrics && !r.plainLyrics && !r.instrumental))
                continue;
            let sc = 0;
            const rArtist = String(r.artistName || "").toLowerCase();
            if (aLow !== "" && rArtist !== "") {
                if (rArtist.indexOf(aLow) !== -1 || aLow.indexOf(rArtist) !== -1)
                    sc += 25;
                else
                    sc -= 35;
            }
            if (dur > 0 && typeof r.duration === "number" && r.duration > 0)
                sc -= Math.min(40, Math.abs(r.duration - dur) * 1.5);
            if (r.syncedLyrics)
                sc += 18;
            else if (r.plainLyrics)
                sc += 4;
            if (sc > bestScore) {
                bestScore = sc;
                best = r;
            }
        }
        return best;
    }

    function _updateCurrentIndex() {
        if (!root.synced || root.lines.length === 0) {
            if (root.currentIndex !== -1)
                root.currentIndex = -1;
            return;
        }
        const sec = root.livePos + 0.15;
        if (sec < root.lines[0].t) {
            if (root.currentIndex !== -1)
                root.currentIndex = -1;
            return;
        }
        let i = (root.currentIndex >= 0 && root.currentIndex < root.lines.length && root.lines[root.currentIndex].t <= sec)
            ? root.currentIndex
            : 0;
        while (i + 1 < root.lines.length && root.lines[i + 1].t <= sec)
            i += 1;
        if (i !== root.currentIndex)
            root.currentIndex = i;
    }

    function resyncPosition(posSec) {
        const p = Math.max(0, Number(posSec || 0));
        root._posBase = p;
        root._posStamp = Date.now();
        root.livePos = p;
        root._updateCurrentIndex();
    }

    function seekToLine(idx) {
        if (!root.synced || !MediaService.canSeek || idx < 0 || idx >= root.lines.length)
            return;
        const target = Math.max(0, Math.floor(root.lines[idx].t));
        MediaService.seek(target);
        root.resyncPosition(target);
    }

    function retry() {
        root.loadedKey = "";
        root.lookup(true);
    }

    function lookup(forceFresh) {
        if (!root.active)
            return;
        const key = root.trackKey;
        if (!forceFresh && key === root.loadedKey && root.status !== "offline")
            return;

        root.loadedKey = key;
        root.lines = [];
        root.synced = false;
        root.currentIndex = -1;
        root.matchedTitle = "";
        root.matchedArtist = "";

        if (key === "") {
            root.status = "idle";
            return;
        }

        const cleanTitle = root._cleanTitle(root.trackTitle) || root.trackTitle;
        const cleanArtist = root._cleanArtist(root.trackArtist);
        const cacheFile = root.cacheDir + "/" + root._hashKey(key) + ".json";

        root.status = "loading";
        fetchProc.wantedKey = key;
        fetchProc.cacheFile = cacheFile;
        fetchProc.running = false;
        fetchProc.command = [
            "sh", "-c",
            "f=\"$1\"; title=\"$2\"; artist=\"$3\"; dur=\"$4\"; fresh=\"$5\"; " +
            "d=\"$(dirname \"$f\")\"; mkdir -p \"$d\"; " +
            "find \"$d\" \\( -name '*.json' -mtime +60 -o -name '*.json.*' -mmin +5 \\) -delete 2>/dev/null || true; " +
            "if [ \"$fresh\" != '1' ] && [ -s \"$f\" ]; then cat \"$f\"; exit 0; fi; " +
            "ua='ArzonShell/1.0 (https://github.com/arzon130)'; api='https://lrclib.net/api'; t=\"$f.$$\"; " +
            "code='000'; " +
            "if [ -n \"$artist\" ]; then " +
            "  if [ -n \"$dur\" ] && [ \"$dur\" != '0' ]; then " +
            "    code=$(curl -s --max-time 8 -A \"$ua\" -o \"$t\" -w '%{http_code}' -G \"$api/get\" --data-urlencode \"track_name=$title\" --data-urlencode \"artist_name=$artist\" --data-urlencode \"duration=$dur\" 2>/dev/null || echo 000); " +
            "  else " +
            "    code=$(curl -s --max-time 8 -A \"$ua\" -o \"$t\" -w '%{http_code}' -G \"$api/get\" --data-urlencode \"track_name=$title\" --data-urlencode \"artist_name=$artist\" 2>/dev/null || echo 000); " +
            "  fi; " +
            "fi; " +
            "if [ \"$code\" != '200' ]; then " +
            "  if [ -n \"$artist\" ]; then " +
            "    code=$(curl -s --max-time 8 -A \"$ua\" -o \"$t\" -w '%{http_code}' -G \"$api/search\" --data-urlencode \"track_name=$title\" --data-urlencode \"artist_name=$artist\" 2>/dev/null || echo 000); " +
            "  else " +
            "    code=$(curl -s --max-time 8 -A \"$ua\" -o \"$t\" -w '%{http_code}' -G \"$api/search\" --data-urlencode \"q=$title\" 2>/dev/null || echo 000); " +
            "  fi; " +
            "fi; " +
            "if [ \"$code\" = '200' ] && [ -s \"$t\" ]; then " +
            "  mv -f \"$t\" \"$f\" && cat \"$f\"; exit 0; " +
            "fi; " +
            "rm -f \"$t\"; " +
            "if [ \"$code\" = '404' ]; then printf '[]'; exit 0; fi; " +
            "exit 1",
            "arzon-lyrics-fetch",
            cacheFile,
            cleanTitle,
            cleanArtist,
            root.trackDuration > 0 ? String(root.trackDuration) : "",
            forceFresh ? "1" : "0"
        ];
        fetchProc.running = true;
    }

    onActiveChanged: {
        if (root.active) {
            root.resyncPosition(MediaService.position);
            root.lookup(false);
        } else if (fetchProc.running) {
            fetchProc.running = false;
        }
    }

    onTrackKeyChanged: {
        if (root.active) {
            root.resyncPosition(MediaService.position);
            root.lookup(false);
        }
    }

    Connections {
        target: MediaService
        enabled: root.active
        function onPositionChanged() {
            root.resyncPosition(MediaService.position);
        }
        function onPlayingChanged() {
            root.resyncPosition(MediaService.position);
        }
    }

    // Smooth 200ms lyric highlight tracker — runs ONLY while Lyrics view is open & playing synced lyrics
    Timer {
        id: syncTimer
        interval: 200
        repeat: true
        running: root.active
            && root.synced
            && MediaService.playing
            && !HardwareService.gameMode
            && !HyprService.screenLocked
        onTriggered: {
            const maxDur = root.trackDuration > 0 ? root.trackDuration : 1e9;
            root.livePos = Math.min(maxDur, root._posBase + (Date.now() - root._posStamp) / 1000.0);
            root._updateCurrentIndex();
        }
    }

    Process {
        id: fetchProc
        property string wantedKey: ""
        property string cacheFile: ""

        stdout: StdioCollector {
            id: collector
            onStreamFinished: {
                if (fetchProc.wantedKey !== root.loadedKey)
                    return;
                const raw = collector.text.trim();
                if (raw === "") {
                    root.status = "offline";
                    return;
                }
                try {
                    const parsed = JSON.parse(raw);
                    const rec = root._pickRecord(parsed, root.trackArtist, root.trackDuration);
                    if (!rec) {
                        root.status = "none";
                        root.lines = [];
                        root.synced = false;
                        return;
                    }
                    root.matchedTitle = String(rec.trackName || root.trackTitle);
                    root.matchedArtist = String(rec.artistName || root.trackArtist);
                    if (rec.instrumental && !rec.syncedLyrics && !rec.plainLyrics) {
                        root.status = "instrumental";
                        root.lines = [];
                        root.synced = false;
                        return;
                    }
                    if (rec.syncedLyrics) {
                        const lrcLines = root._parseLrc(rec.syncedLyrics);
                        if (lrcLines.length > 0) {
                            root.lines = lrcLines;
                            root.synced = true;
                            root.status = "found";
                            root.resyncPosition(MediaService.position);
                            // Trim multi-record /api/search cache file down to the single matched record
                            if (raw.charAt(0) === "[" && fetchProc.cacheFile !== "") {
                                Quickshell.execDetached([
                                    "sh", "-c",
                                    "tmp=\"$1.tmp.$$\"; printf '%s' \"$2\" > \"$tmp\" && mv -f \"$tmp\" \"$1\"",
                                    "arzon-lyrics-trim", fetchProc.cacheFile, JSON.stringify(rec)
                                ]);
                            }
                            return;
                        }
                    }
                    if (rec.plainLyrics) {
                        const plain = String(rec.plainLyrics)
                            .split(/\r?\n/)
                            .map((line) => ({ t: -1, text: line.trim() }))
                            .filter((it) => it.text !== "");
                        if (plain.length > 0) {
                            root.lines = plain;
                            root.synced = false;
                            root.status = "found";
                            root.currentIndex = -1;
                            return;
                        }
                    }
                    root.status = "none";
                } catch (e) {
                    root.status = "none";
                }
            }
        }
    }
}
