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
    readonly property var resolvedMeta: root._resolveMeta(root.trackTitle, root.trackArtist)
    readonly property string normTitlePrimary: root._cleanTitleKeepFeat(root.resolvedMeta.title) || root.resolvedMeta.title
    readonly property string normTitleSimple: root._cleanTitleSimple(root.normTitlePrimary) || root.normTitlePrimary
    readonly property string normArtist: root._cleanArtist(root.resolvedMeta.artist)
    readonly property string trackKey: {
        if (!MediaService.hasPlayer || root.trackTitle === "" || root.trackTitle === "Nothing playing" || root.trackTitle === "Loading track...")
            return "";
        const nt = root._normCompare(root.normTitleSimple || root.normTitlePrimary);
        if (nt === "")
            return "";
        const na = root._normCompare(root.normArtist);
        return "v2|" + nt + "|" + na + "|" + root.trackDuration;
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

    function _resolveMeta(rawTitle, rawArtist) {
        let t = String(rawTitle || "").trim();
        let a = String(rawArtist || "").trim();
        // mpv playlist entries often expose "Title — Artist" when MPRIS xesam:artist is empty
        if (a === "" && t.indexOf(" — ") !== -1) {
            const idx = t.lastIndexOf(" — ");
            const left = t.slice(0, idx).trim();
            const right = t.slice(idx + 3).trim();
            if (left !== "" && right !== "") {
                t = left;
                a = right;
            }
        }
        return { title: t, artist: a };
    }

    function _cleanTitleKeepFeat(raw) {
        return String(raw || "")
            .replace(/\s*[\(\[][^)\]]*(official|music\s*video|lyric\s*video|audio|lyrics?|m\/?v|hd|4k|remaster(?:ed)?|explicit|visualizer|topic|hq|sped\s*up|slowed)[^)\]]*[\)\]]/gi, "")
            .replace(/\s+/g, " ")
            .trim();
    }

    function _cleanTitleSimple(raw) {
        return root._cleanTitleKeepFeat(raw)
            .replace(/\s*[\(\[]\s*(?:feat\.?|ft\.?|featuring|with)\b[^)\]]*[\)\]]/gi, "")
            .replace(/\s+(?:feat\.?|ft\.?|featuring)\s+.+$/i, "")
            .replace(/\s*[\(\[][^)\]]*[\)\]]\s*$/g, "")
            .replace(/\s+/g, " ")
            .trim();
    }

    function _cleanArtist(raw) {
        let s = String(raw || "").trim();
        if (s === "" || /^(youtube music|local music|unknown artist)$/i.test(s))
            return "";
        return s
            .replace(/\s*-\s*Topic$/i, "")
            .replace(/\s*VEVO$/i, "")
            .replace(/\s*(?:-\s*)?Official(?:\s+(?:Channel|Music|Artist|Video))?$/i, "")
            .replace(/^Official\s+/i, "")
            .replace(/\s+/g, " ")
            .trim();
    }

    function _normCompare(raw) {
        let s = String(raw || "");
        try {
            s = s.normalize("NFD").replace(/[\u0300-\u036f]/g, "");
        } catch (e) {
        }
        return s
            .toLowerCase()
            .replace(/['’`]/g, "")
            .replace(/[^a-z0-9\s]+/g, " ")
            .replace(/\s+/g, " ")
            .trim();
    }

    function _primaryArtistNorm(raw) {
        const cleaned = root._cleanArtist(raw)
            .replace(/\s*(?:feat\.?|ft\.?|featuring)\b.*$/i, "")
            .split(/\s*(?:,|&|;|\/|\bx\b|\band\b)\s*/i)[0];
        return root._normCompare(cleaned);
    }

    function _tokenMatchRatio(a, b) {
        if (!a || !b)
            return 0;
        const ta = a.split(" ").filter((w) => w.length > 0);
        const tb = b.split(" ").filter((w) => w.length > 0);
        if (ta.length === 0 || tb.length === 0)
            return 0;
        const setB = {};
        for (let i = 0; i < tb.length; i++)
            setB[tb[i]] = true;
        let common = 0;
        for (let j = 0; j < ta.length; j++) {
            if (setB[ta[j]])
                common += 1;
        }
        return common / Math.max(ta.length, tb.length);
    }

    function _titleMatchScore(candTitle, targetPrimary, targetSimple) {
        const cFull = root._normCompare(root._cleanTitleKeepFeat(candTitle));
        const cSimple = root._normCompare(root._cleanTitleSimple(candTitle));
        const tFull = root._normCompare(targetPrimary);
        const tSimple = root._normCompare(targetSimple);
        if (!cFull && !cSimple)
            return -1;
        if ((tFull !== "" && (cFull === tFull || cSimple === tFull))
            || (tSimple !== "" && (cSimple === tSimple || cFull === tSimple)))
            return 50;
        const ratio = Math.max(
            root._tokenMatchRatio(cSimple || cFull, tSimple || tFull),
            root._tokenMatchRatio(cFull, tFull)
        );
        if (ratio >= 0.75)
            return Math.round(30 + ratio * 15);
        return -1;
    }

    function _artistMatchScore(candArtist, targetArtist) {
        const tFull = root._normCompare(targetArtist);
        if (tFull === "")
            return 0;
        const tMain = root._primaryArtistNorm(targetArtist);
        const cFull = root._normCompare(root._cleanArtist(candArtist) || candArtist);
        const cMain = root._primaryArtistNorm(candArtist);
        if (!cFull && !cMain)
            return -1;
        if (cFull === tFull || (tMain !== "" && cMain === tMain))
            return 50;
        if (tMain.length >= 3 && (cFull.indexOf(tMain) !== -1 || tFull.indexOf(cMain) !== -1 && cMain.length >= 3))
            return 38;
        const ratio = Math.max(
            root._tokenMatchRatio(cMain || cFull, tMain || tFull),
            root._tokenMatchRatio(cFull, tFull)
        );
        if (ratio >= 0.65)
            return Math.round(25 + ratio * 15);
        return -1;
    }

    function _hashKey(s) {
        let h1 = 5381;
        let h2 = 2166136261;
        for (let i = 0; i < s.length; i++) {
            const ch = s.charCodeAt(i);
            h1 = ((h1 * 33) ^ ch) >>> 0;
            h2 = Math.imul(h2 ^ ch, 16777619) >>> 0;
        }
        return h1.toString(16).padStart(8, "0") + h2.toString(16).padStart(8, "0");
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

    // Strict validator & scorer: rejects wrong artist, wrong title, or duration drift > 12s
    // instead of blindly accepting the top /api/search result.
    function _pickRecord(parsed, titlePrimary, titleSimple, artist, dur) {
        if (parsed && typeof parsed === "object" && !Array.isArray(parsed) && parsed.notFound === true)
            return null;
        const list = Array.isArray(parsed)
            ? parsed
            : (parsed && typeof parsed === "object" ? [parsed] : []);
        const hasArtist = root._normCompare(artist) !== "";
        const maxDurDiff = 12;
        let best = null;
        let bestScore = -1;

        for (let i = 0; i < list.length; i++) {
            const r = list[i];
            if (!r || (!r.syncedLyrics && !r.plainLyrics && !r.instrumental))
                continue;

            const tScore = root._titleMatchScore(r.trackName || r.name || "", titlePrimary, titleSimple);
            if (tScore < 0)
                continue;

            const aScore = root._artistMatchScore(r.artistName || "", artist);
            if (hasArtist && aScore < 0)
                continue;

            let dScore = 0;
            if (dur > 0 && typeof r.duration === "number" && r.duration > 0) {
                const diff = Math.abs(r.duration - dur);
                if (diff > maxDurDiff)
                    continue;
                dScore = Math.round((maxDurDiff - diff) * 2);
            }

            let sc = tScore + aScore + dScore;
            if (r.syncedLyrics)
                sc += 20;
            else if (r.plainLyrics)
                sc += 6;

            const minThreshold = hasArtist ? 65 : 50;
            if (sc >= minThreshold && sc > bestScore) {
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

        const titlePrimary = root.normTitlePrimary || root.trackTitle;
        const titleSimple = root.normTitleSimple || titlePrimary;
        const cleanArtist = root.normArtist;
        const cacheFile = root.cacheDir + "/" + root._hashKey(key) + ".json";

        root.status = "loading";
        fetchProc.wantedKey = key;
        fetchProc.cacheFile = cacheFile;
        fetchProc.wantedTitlePrimary = titlePrimary;
        fetchProc.wantedTitleSimple = titleSimple;
        fetchProc.wantedArtist = cleanArtist;
        fetchProc.wantedDuration = root.trackDuration;
        fetchProc.running = false;
        fetchProc.command = [
            "bash", "-c",
            "f=\"$1\"; t1=\"$2\"; t2=\"$3\"; artist=\"$4\"; dur=\"$5\"; fresh=\"$6\"; " +
            "d=\"$(dirname \"$f\")\"; mkdir -p \"$d\"; " +
            "find \"$d\" \\( -name '*.json' -mtime +60 -o -name '*.json.*' -mmin +5 \\) -delete 2>/dev/null || true; " +
            "if [ \"$fresh\" != '1' ] && [ -s \"$f\" ]; then cat \"$f\"; exit 0; fi; " +
            "ua='ArzonShell/1.0 (https://github.com/arzon130)'; api='https://lrclib.net/api'; tmp=\"$f.$$\"; " +
            "code='000'; any_ok='0'; " +
            "try_get() { " +
            "  local tn=\"$1\"; " +
            "  if [ -n \"$dur\" ] && [ \"$dur\" != '0' ]; then " +
            "    code=$(curl -s --max-time 8 -A \"$ua\" -o \"$tmp\" -w '%{http_code}' -G \"$api/get\" --data-urlencode \"track_name=$tn\" --data-urlencode \"artist_name=$artist\" --data-urlencode \"duration=$dur\" 2>/dev/null || echo 000); " +
            "  else " +
            "    code=$(curl -s --max-time 8 -A \"$ua\" -o \"$tmp\" -w '%{http_code}' -G \"$api/get\" --data-urlencode \"track_name=$tn\" --data-urlencode \"artist_name=$artist\" 2>/dev/null || echo 000); " +
            "  fi; " +
            "  [ \"$code\" != '000' ] && any_ok='1'; " +
            "  [ \"$code\" = '200' ] && [ -s \"$tmp\" ]; " +
            "}; " +
            "try_search() { " +
            "  local tn=\"$1\"; " +
            "  if [ -n \"$artist\" ]; then " +
            "    code=$(curl -s --max-time 8 -A \"$ua\" -o \"$tmp\" -w '%{http_code}' -G \"$api/search\" --data-urlencode \"track_name=$tn\" --data-urlencode \"artist_name=$artist\" 2>/dev/null || echo 000); " +
            "  else " +
            "    code=$(curl -s --max-time 8 -A \"$ua\" -o \"$tmp\" -w '%{http_code}' -G \"$api/search\" --data-urlencode \"q=$tn\" 2>/dev/null || echo 000); " +
            "  fi; " +
            "  [ \"$code\" != '000' ] && any_ok='1'; " +
            "  [ \"$code\" = '200' ] && [ -s \"$tmp\" ] && [ \"$(tr -d '[:space:]' < \"$tmp\")\" != '[]' ]; " +
            "}; " +
            "matched='0'; " +
            "if [ -n \"$artist\" ]; then " +
            "  if try_get \"$t1\"; then matched='1'; " +
            "  elif [ \"$t2\" != \"$t1\" ] && try_get \"$t2\"; then matched='1'; " +
            "  elif try_search \"$t1\"; then matched='1'; " +
            "  elif [ \"$t2\" != \"$t1\" ] && try_search \"$t2\"; then matched='1'; fi; " +
            "else " +
            "  if try_search \"$t2\"; then matched='1'; fi; " +
            "fi; " +
            "if [ \"$matched\" = '1' ] && [ -s \"$tmp\" ]; then " +
            "  cat \"$tmp\"; rm -f \"$tmp\"; exit 0; " +
            "fi; " +
            "rm -f \"$tmp\"; " +
            "if [ \"$any_ok\" = '1' ]; then printf '[]'; exit 0; fi; " +
            "exit 1",
            "arzon-lyrics-fetch",
            cacheFile,
            titlePrimary,
            titleSimple,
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

    function _saveCache(path, payloadObj) {
        if (!path || !payloadObj)
            return;
        Quickshell.execDetached([
            "sh", "-c",
            "mkdir -p \"$(dirname \"$1\")\" && tmp=\"$1.tmp.$$\" && printf '%s' \"$2\" > \"$tmp\" && mv -f \"$tmp\" \"$1\"",
            "arzon-lyrics-cache", path, JSON.stringify(payloadObj)
        ]);
    }

    Process {
        id: fetchProc
        property string wantedKey: ""
        property string cacheFile: ""
        property string wantedTitlePrimary: ""
        property string wantedTitleSimple: ""
        property string wantedArtist: ""
        property int wantedDuration: 0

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
                    const fromNotFoundCache = parsed && typeof parsed === "object" && !Array.isArray(parsed) && parsed.notFound === true;
                    const rec = root._pickRecord(
                        parsed,
                        fetchProc.wantedTitlePrimary,
                        fetchProc.wantedTitleSimple,
                        fetchProc.wantedArtist,
                        fetchProc.wantedDuration
                    );
                    if (!rec) {
                        root.status = "none";
                        root.lines = [];
                        root.synced = false;
                        if (!fromNotFoundCache)
                            root._saveCache(fetchProc.cacheFile, { notFound: true });
                        return;
                    }
                    root.matchedTitle = String(rec.trackName || root.trackTitle);
                    root.matchedArtist = String(rec.artistName || root.trackArtist);
                    if (rec.instrumental && !rec.syncedLyrics && !rec.plainLyrics) {
                        root.status = "instrumental";
                        root.lines = [];
                        root.synced = false;
                        root._saveCache(fetchProc.cacheFile, rec);
                        return;
                    }
                    if (rec.syncedLyrics) {
                        const lrcLines = root._parseLrc(rec.syncedLyrics);
                        if (lrcLines.length > 0) {
                            root.lines = lrcLines;
                            root.synced = true;
                            root.status = "found";
                            root.resyncPosition(MediaService.position);
                            root._saveCache(fetchProc.cacheFile, rec);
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
                            root._saveCache(fetchProc.cacheFile, rec);
                            return;
                        }
                    }
                    root.status = "none";
                    if (!fromNotFoundCache)
                        root._saveCache(fetchProc.cacheFile, { notFound: true });
                } catch (e) {
                    root.status = "none";
                }
            }
        }
    }
}
