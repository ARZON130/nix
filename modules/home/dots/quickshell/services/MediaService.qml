pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import ".."

// Media player & My Music (mpv + yt-dlp multi-playlist library + YouTube History scrobble) singleton.
// Uses scripts/media-ctl.sh and exposes full multi-playlist library (up to 2000 tracks) for native QML ListView.
Singleton {
    id: root

    readonly property string homeDir: Quickshell.env("HOME")
    readonly property string stateDir: homeDir + "/.local/state/arzon"
    readonly property string mediaCtl: Quickshell.shellPath("scripts/media-ctl.sh")
    readonly property string mediaProbe: Quickshell.shellPath("scripts/media-probe.sh")
    readonly property string playerFile: stateDir + "/media-player"

    // Live playback state
    property bool hasPlayer: false
    property bool playing: false
    property string status: "Stopped"
    property string title: "Nothing playing"
    property string artist: ""
    property string art: ""
    property string trackId: ""
    property string playerName: ""
    property string playerLabel: "Player"
    property int playerCount: 0

    // Progress (seconds)
    property int position: 0
    property int duration: 0
    property bool canSeek: false
    property bool seeking: false
    property double _seekHoldUntilMs: 0
    property int _seekTargetPos: -1

    // Per-player independent 150% audio boost (does NOT affect Master or other apps)
    property int volumePct: 100
    property bool muted: false
    property bool draggingVolume: false

    readonly property string playerBoostKey: {
        const p = String(root.playerName || "").toLowerCase();
        if (p.indexOf("mpv") !== -1 || p === "") return "mpv";
        if (p.indexOf("firefox") !== -1) return "firefox";
        if (p.indexOf("spotify") !== -1) return "spotify";
        if (p.indexOf("chrom") !== -1) return "chromium";
        return p.split(".")[0] || "mpv";
    }
    readonly property bool playerBoostEnabled: AudioService.isAppBoosted(root.playerBoostKey, root.volumePct)
    readonly property int playerMaxPct: root.playerBoostEnabled ? 150 : 100

    // Library, playlists & search state (populated by libraryProc via media-ctl.sh library-json)
    property bool syncing: false
    property bool discovering: false
    property bool searching: false
    property bool _externalBusy: false
    readonly property bool busy: root.syncing || root.discovering || root.searching || root._externalBusy
    property bool shuffleOn: false
    property string statusMsg: ""
    property string errorMsg: ""
    property bool buffering: false
    property int playbackErrors: 0
    property int _timeoutSkips: 0
    property var _pendingTrack: null
    property double _playHoldUntilMs: 0
    property double _lastLibraryFetchMs: 0
    property int _pendingVolPct: -1
    property string _pendingVolKey: "mpv"
    readonly property var resolvedActiveTrack: root.lookupKnownTrack(root.trackId) || root.activeTrack
    property string syncedAt: ""
    property int libraryCount: 0
    property int favoritesCount: 0
    property var activeTrack: null
    property int activePos: -1
    property var libraryItems: []
    property string _libraryFingerprint: ""
    property bool _pendingLibraryRefresh: false
    property var searchResults: []
    property string filterText: ""
    property string _syncOut: ""
    property string _syncErr: ""
    property string _discoverOut: ""
    property string _discoverErr: ""
    property string _searchOut: ""
    property string _selectOut: ""
    property var playlists: [{ id: "LM", title: "Liked Music", count: 0, synced_at: "", manual: false, builtin: true }]
    property string activePlaylistId: "LM"
    readonly property var activePlaylist: {
        const list = root.playlists || [];
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].id === root.activePlaylistId)
                return list[i];
        }
        return list.length > 0 ? list[0] : { id: "LM", title: "Liked Music", count: root.libraryCount, synced_at: root.syncedAt, manual: false, builtin: true };
    }

    function formatPlayerLabel(rawName) {
        const raw = String(rawName || "").trim();
        if (!raw)
            return "My Music";
        const p = raw.toLowerCase();
        if (p.indexOf("mpv") !== -1) return "My Music";
        if (p.indexOf("kdeconnect") !== -1) return "KDE Connect";
        if (p.indexOf("firefox") !== -1) return "Firefox";
        if (p.indexOf("spotify") !== -1) return "Spotify";
        if (p.indexOf("brave") !== -1) return "Brave";
        if (p.indexOf("chromium") !== -1) return "Chromium";
        if (p.indexOf("chrome") !== -1) return "Chrome";
        if (p.indexOf("vlc") !== -1) return "VLC";
        if (p.indexOf("vesktop") !== -1) return "Vesktop";
        if (p.indexOf("discord") !== -1) return "Discord";
        if (p.indexOf("plasma-browser-integration") !== -1) return "Browser";
        let clean = raw
            .replace(/^org\.mpris\.MediaPlayer2\./i, "")
            .replace(/\.instance\d+$/i, "")
            .replace(/\.mpris_[A-Za-z0-9_-]+$/i, "")
            .replace(/_[0-9a-f]{8,}$/i, "");
        const segs = clean.split(/[._-]+/).filter((s) => s.length > 0);
        if (segs.length === 0)
            return "Player";
        const first = segs[0];
        return first.charAt(0).toUpperCase() + first.slice(1);
    }

    // YouTube History / Recap Sync scrobble state (0% CPU when paused/idle/already synced)
    property string scrobbledTrackId: ""
    property bool scrobbling: false
    property string _scrobbleRunningId: ""
    property string _scrobbleFailedId: ""
    property real _scrobbleAccumSec: 0
    property double _scrobbleLastTickMs: 0
    property int _scrobbleLastPos: 0
    readonly property bool isMpvYoutubeTrack: root.hasPlayer
        && root.playerName.toLowerCase().indexOf("mpv") !== -1
        && root.trackId.indexOf("yt:") === 0
    readonly property bool currentTrackScrobbled: root.trackId !== "" && root.scrobbledTrackId === root.trackId
    readonly property int scrobbleTargetSec: (root.duration > 0 && root.duration < 60)
        ? Math.max(5, Math.round(root.duration * 0.5))
        : 30

    // Owner-keyed demand map: prevents LazyLoader destruction races when switching directly
    // between ControlCenter and MediaPlayerPanel.
    property var _panelOwners: ({})
    readonly property bool panelOpen: Object.keys(root._panelOwners).length > 0

    function setPanelOpen(owner, wanted) {
        const key = String(owner || "");
        if (!key)
            return;
        const has = root._panelOwners[key] === true;
        if (has === !!wanted)
            return;
        const next = {};
        for (const k in root._panelOwners) {
            if (root._panelOwners[k])
                next[k] = true;
        }
        if (wanted)
            next[key] = true;
        else
            delete next[key];
        root._panelOwners = next;
    }

    function artUri(raw) {
        const s = String(raw || "").trim();
        if (!s)
            return "";
        if (s.indexOf("file://") === 0 || s.indexOf("http://") === 0 || s.indexOf("https://") === 0)
            return s;
        if (s.indexOf("/") === 0)
            return "file://" + s;
        return s;
    }

    function ytFallbackArt(trackId) {
        const s = String(trackId || "").trim();
        if (s.indexOf("yt:") === 0) {
            const vid = s.slice(3);
            if (/^[A-Za-z0-9_-]{11}$/.test(vid))
                return "https://i.ytimg.com/vi/" + vid + "/mqdefault.jpg";
        }
        return "";
    }

    function isRawSlugTitle(raw) {
        const s = String(raw || "").trim();
        if (!s)
            return true;
        const low = s.toLowerCase();
        if (low === "unknown track" || low === "nothing playing")
            return true;
        if (/^(https?:\/\/|watch\?v=|\/watch\?|youtu\.be\/|music\.youtube\.com\/|www\.youtube\.com\/|youtube\.com\/)/i.test(s))
            return true;
        if (/[?&]v=[A-Za-z0-9_-]{11}(?:&|$)/.test(s) && s.indexOf(" ") === -1)
            return true;
        if (/^[A-Za-z0-9_-]{11}$/.test(s))
            return true;
        return false;
    }

    function lookupKnownTrack(tid) {
        const clean = String(tid || "").trim();
        if (!clean)
            return null;
        if (root._pendingTrack && root._pendingTrack.id === clean)
            return root._pendingTrack;
        if (root.activeTrack && root.activeTrack.id === clean)
            return root.activeTrack;
        const lists = [root.libraryItems, root.searchResults];
        for (let l = 0; l < lists.length; l++) {
            const arr = lists[l];
            if (!Array.isArray(arr))
                continue;
            for (let i = 0; i < arr.length; i++) {
                if (arr[i] && arr[i].id === clean)
                    return arr[i];
            }
        }
        return null;
    }

    readonly property string posStr: formatTime(root.position)
    readonly property string durStr: formatTime(root.duration)
    readonly property var filteredLibrary: {
        const q = root.filterText.trim().toLowerCase();
        if (!q)
            return root.libraryItems;
        return root.libraryItems.filter((item) => {
            const t = (item.title || "").toLowerCase();
            const a = (item.artist || "").toLowerCase();
            return t.indexOf(q) !== -1 || a.indexOf(q) !== -1;
        });
    }

    function formatTime(sec) {
        const s = Math.max(0, Math.floor(sec || 0));
        const m = Math.floor(s / 60);
        const r = s % 60;
        return m + ":" + (r < 10 ? "0" : "") + r;
    }

    function activeIndexInFiltered() {
        const list = root.filteredLibrary;
        const tid = root.trackId || (root.activeTrack ? (root.activeTrack.id || "") : "");
        if (!tid || !Array.isArray(list))
            return -1;
        for (let i = 0; i < list.length; i++) {
            if (list[i].id === tid)
                return i;
        }
        return -1;
    }

    onPanelOpenChanged: {
        if (root.panelOpen) {
            root.refreshPlayback();
            if (root.libraryItems.length === 0 || root._externalBusy || (Date.now() - root._lastLibraryFetchMs) > 5000)
                root.refreshLibrary();
        }
    }

    // Adaptive playback ticker: 500ms while actively buffering a track, 1s while panel open & playing,
    // 2s playing in background, 3s panel open paused, 8s paused, 12s when no player exists,
    // and 0% CPU (completely stopped) in Game Mode / fullscreen.
    readonly property bool gamingQuiet: ((Prefs.autoPauseFullscreen && HyprService.activeFullscreen) || HardwareService.gameMode) && !root.panelOpen
    Timer {
        id: playbackTimer
        interval: root.buffering ? 500
                : ((root.panelOpen && root.playing) ? 1000
                : (root.playing ? 2000
                : (root.panelOpen ? 3000
                : (root.hasPlayer ? 8000 : 12000))))
        repeat: true
        running: !root.gamingQuiet && (!HyprService.screenLocked || (Prefs.lockShowMedia && root.hasPlayer))
        onTriggered: root.refreshPlayback()
    }

    onGamingQuietChanged: {
        if (!root.gamingQuiet && !HyprService.screenLocked)
            root.refreshPlayback();
    }

    // Poll library only when an external process holds busy file (zero polling during idle)
    Timer {
        id: busyTimer
        interval: 1200
        repeat: true
        running: root._externalBusy && !root.syncing && !root.discovering && !root.searching
        onTriggered: root.refreshLibrary()
    }

    // Safety guard so Sync / Discover / Search can never stay locked indefinitely
    Timer {
        id: syncTimeoutTimer
        interval: 105000
        repeat: false
        onTriggered: {
            if (syncProc.running)
                syncProc.running = false;
            if (root.syncing) {
                root.syncing = false;
                root.errorMsg = "Sync timed out";
                root.statusMsg = "Sync timed out";
                root.refreshLibrary();
            }
        }
    }

    Timer {
        id: discoverTimeoutTimer
        interval: 45000
        repeat: false
        onTriggered: {
            if (discoverProc.running)
                discoverProc.running = false;
            if (root.discovering) {
                root.discovering = false;
                root.errorMsg = "Playlist discovery timed out";
                root.statusMsg = "Playlist discovery timed out";
                root.refreshLibrary();
            }
        }
    }

    Timer {
        id: searchTimeoutTimer
        interval: 35000
        repeat: false
        onTriggered: {
            if (searchProc.running)
                searchProc.running = false;
            if (root.searching) {
                root.searching = false;
                root.errorMsg = "Search timed out";
                root.refreshLibrary();
            }
        }
    }

    // Watchdog for streams genuinely stuck buffering at 0:00 / 0:00 for > 20s (zero idle CPU when not buffering).
    // Skips to next track on transient hangs instead of killing the playlist; stops after 3 consecutive timeouts.
    Timer {
        id: bufferingTimeoutTimer
        interval: 20000
        repeat: false
        onTriggered: {
            if (!root.hasPlayer || !root.buffering || root.duration > 0 || root.position > 0)
                return;
            if (!root.playing && root.status === "Paused") {
                root.buffering = false;
                return;
            }
            root._timeoutSkips += 1;
            if (root._timeoutSkips >= 3) {
                root.buffering = false;
                root._pendingTrack = null;
                root.errorMsg = "Playback timed out — check network";
                root.statusMsg = root.errorMsg;
                Quickshell.execDetached([root.mediaCtl, "stop-mpv"]);
                postActionTimer.restart();
            } else {
                root._pendingTrack = null;
                root.errorMsg = "Track timed out — skipped";
                root.statusMsg = root.errorMsg;
                Quickshell.execDetached([root.mediaCtl, "next"]);
                bufferingTimeoutTimer.restart();
                postActionTimer.restart();
            }
        }
    }

    Timer {
        id: postActionTimer
        interval: 120
        repeat: false
        onTriggered: {
            root.refreshPlayback();
            if (root.panelOpen)
                root.refreshLibrary();
        }
    }

    // Coalesces rapid volume wheel/drag ticks into a single pactl update (zero subprocess storm)
    Timer {
        id: volApplyTimer
        interval: 45
        repeat: false
        onTriggered: {
            if (root._pendingVolPct < 0)
                return;
            const pct = root._pendingVolPct;
            const key = root._pendingVolKey || "mpv";
            root._pendingVolPct = -1;
            Quickshell.execDetached([
                "sh", "-c",
                "key=\"$1\"; pct=\"$2\"; " +
                "ids=$(timeout 1.5 pactl -f json list sink-inputs 2>/dev/null | jq -r --arg k \"$key\" '.[] | select(((.properties[\"application.name\"] // .properties[\"application.process.binary\"] // \"\") | ascii_downcase) | contains($k)) | .index' 2>/dev/null || true); " +
                "if [ -n \"$ids\" ]; then for sid in $ids; do timeout 1.5 pactl set-sink-input-volume \"$sid\" \"${pct}%\" >/dev/null 2>&1 || true; done; " +
                "else \"$3\" vol-set \"$pct\" >/dev/null 2>&1 || true; fi",
                "arzon-media-vol", key, String(pct), root.mediaCtl
            ]);
        }
    }

    Timer {
        id: artRetryTimer
        interval: 450
        repeat: false
        onTriggered: root.refreshPlayback()
    }

    Timer {
        id: seekConfirmTimer
        interval: 160
        repeat: false
        onTriggered: root.refreshPlayback()
    }

    // YouTube History / Recap Sync real-playback accumulator:
    // Strictly runs ONLY while playing a YouTube track in mpv with Recap Sync enabled and not yet scrobbled.
    Timer {
        id: scrobbleTimer
        interval: 1000
        repeat: true
        running: Prefs.musicRecapSync
            && root.isMpvYoutubeTrack
            && root.playing
            && !root.currentTrackScrobbled
            && !root.scrobbling
            && root._scrobbleFailedId !== root.trackId
        onTriggered: {
            const now = Date.now();
            if (root._scrobbleLastTickMs > 0) {
                const dt = Math.max(0, Math.min(2.5, (now - root._scrobbleLastTickMs) / 1000.0));
                root._scrobbleAccumSec += dt;
            }
            root._scrobbleLastTickMs = now;
            if (root._scrobbleAccumSec >= root.scrobbleTargetSec)
                root._triggerMarkWatched(root.trackId);
        }
    }

    onTrackIdChanged: {
        root._scrobbleAccumSec = 0;
        root._scrobbleLastTickMs = root.playing ? Date.now() : 0;
        root._scrobbleLastPos = 0;
        root._scrobbleFailedId = "";
        if (root.scrobbledTrackId !== root.trackId)
            root.scrobbledTrackId = "";
    }

    onPlayingChanged: {
        if (root.playing) {
            root._scrobbleLastTickMs = Date.now();
        } else {
            root._scrobbleLastTickMs = 0;
        }
    }

    onPositionChanged: {
        // If the same track is restarted from the beginning after being scrobbled, allow a fresh scrobble
        if (root.currentTrackScrobbled && root._scrobbleLastPos > 25 && root.position <= 3) {
            root.scrobbledTrackId = "";
            root._scrobbleAccumSec = 0;
            root._scrobbleLastTickMs = root.playing ? Date.now() : 0;
        }
        root._scrobbleLastPos = root.position;
    }

    function _triggerMarkWatched(tid) {
        const clean = String(tid || "");
        if (!Prefs.musicRecapSync || clean.indexOf("yt:") !== 0 || root.scrobbling)
            return;
        const vid = clean.slice(3);
        if (!/^[A-Za-z0-9_-]{6,32}$/.test(vid))
            return;
        root.scrobbling = true;
        root._scrobbleRunningId = clean;
        scrobbleProc.command = [root.mediaCtl, "mark-watched", vid];
        scrobbleProc.running = true;
    }

    Process {
        id: scrobbleProc
        stdout: StdioCollector {
            onStreamFinished: {
                const ok = text.trim().indexOf("OK") !== -1;
                const finishedId = root._scrobbleRunningId;
                root.scrobbling = false;
                root._scrobbleRunningId = "";
                if (ok && finishedId !== "") {
                    if (finishedId === root.trackId)
                        root.scrobbledTrackId = finishedId;
                } else if (finishedId !== "") {
                    root._scrobbleFailedId = finishedId;
                }
            }
        }
        onExited: (exitCode) => {
            if (exitCode !== 0 && root.scrobbling) {
                root._scrobbleFailedId = root._scrobbleRunningId;
                root.scrobbling = false;
                root._scrobbleRunningId = "";
            }
        }
    }

    Connections {
        target: Prefs
        function onAppBoostMapChanged() {
            if (!root.playerBoostEnabled && root.volumePct > 100)
                root.volumePct = 100;
            postActionTimer.restart();
        }
        function onMusicRecapSyncChanged() {
            if (Prefs.musicRecapSync && root.playing && root.isMpvYoutubeTrack)
                root._scrobbleLastTickMs = Date.now();
            else
                root._scrobbleLastTickMs = 0;
        }
    }

    Process {
        id: playbackProc
        command: [root.mediaProbe]
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = text.trim();
                if (!raw)
                    return;
                try {
                    const obj = JSON.parse(raw);
                    root.hasPlayer = !!obj.has_player;
                    if (!root.hasPlayer) {
                        // Preserve optimistic loading UI during the brief mpv startup/restart window
                        if (root.buffering && Date.now() < root._playHoldUntilMs) {
                            root.hasPlayer = true;
                            return;
                        }
                        root.playing = false;
                        root.buffering = false;
                        root._timeoutSkips = 0;
                        root._pendingTrack = null;
                        bufferingTimeoutTimer.stop();
                        root.status = "Stopped";
                        root.title = "Nothing playing";
                        root.artist = "";
                        root.art = "";
                        root.trackId = "";
                        root.playerCount = 0;
                        root.playerName = "";
                        root.playerLabel = "My Music";
                        root.position = 0;
                        root.duration = 0;
                        root.canSeek = false;
                        return;
                    }
                    root.status = obj.status || "Stopped";
                    root.playing = (root.status === "Playing");
                    root.playerName = obj.player || "";
                    root.playerCount = obj.player_count || 1;
                    root.playerLabel = root.formatPlayerLabel(root.playerName);
                    const isMpv = root.playerName.toLowerCase().indexOf("mpv") !== -1;
                    const mState = String(obj.mpv_state || "");
                    const mErr = String(obj.mpv_error || "");
                    const mErrCnt = (typeof obj.mpv_errors === "number") ? Math.max(0, Math.round(obj.mpv_errors)) : 0;
                    const incomingTrackId = obj.track_id || "";
                    const incomingDur = Math.max(0, obj.dur || 0);
                    const incomingPos = Math.max(0, obj.pos || 0);
                    let known = root.lookupKnownTrack(incomingTrackId);
                    if (!known && isMpv && mState === "loading" && root._pendingTrack
                        && (incomingTrackId === "" || incomingTrackId === root._pendingTrack.id)) {
                        known = root._pendingTrack;
                    }
                    const rawTitle = String(obj.title || "").trim();
                    const rawArtist = String(obj.artist || "").trim();
                    const rawArt = root.artUri(obj.art || "");
                    const isLoadingMpv = isMpv && (mState === "loading" || (root.playing && incomingDur <= 0 && incomingPos <= 0));

                    if (isMpv && (root.isRawSlugTitle(rawTitle) || (isLoadingMpv && known && known.title))) {
                        if (known && known.title && !root.isRawSlugTitle(known.title)) {
                            root.title = known.title;
                        } else if (!root.isRawSlugTitle(root.title)
                            && (incomingTrackId === "" || incomingTrackId === root.trackId || isLoadingMpv)) {
                            // Keep current clean playlist title while stream resolves
                        } else if (rawTitle !== "" && !root.isRawSlugTitle(rawTitle)) {
                            root.title = rawTitle;
                        } else {
                            root.title = "Loading track...";
                        }
                    } else {
                        root.title = rawTitle || (known && known.title ? known.title : "Nothing playing");
                    }

                    if (rawArtist !== "") {
                        root.artist = rawArtist;
                    } else if (isMpv && known && known.artist) {
                        root.artist = known.artist;
                    } else if (isMpv && isLoadingMpv && (incomingTrackId === "" || incomingTrackId === root.trackId)) {
                        // Preserve known artist during buffering
                    } else {
                        root.artist = "";
                    }

                    if (rawArt !== "") {
                        root.art = rawArt;
                    } else if (isMpv && known && known.art) {
                        root.art = root.artUri(known.art);
                    } else if (isMpv && incomingTrackId !== "") {
                        root.art = root.ytFallbackArt(incomingTrackId);
                    } else if (isMpv && isLoadingMpv && (incomingTrackId === "" || incomingTrackId === root.trackId)) {
                        // Preserve known cover art during buffering
                    } else {
                        root.art = "";
                    }

                    if (incomingTrackId !== "")
                        root.trackId = incomingTrackId;
                    else if (!isMpv || !isLoadingMpv)
                        root.trackId = "";

                    if (!root.seeking) {
                        const nowMs = Date.now();
                        const inSeekHold = nowMs < root._seekHoldUntilMs;
                        const seekLanded = root._seekTargetPos >= 0 && Math.abs(incomingPos - root._seekTargetPos) <= 3;
                        if (!inSeekHold || seekLanded) {
                            root.position = incomingPos;
                            if (seekLanded || !inSeekHold) {
                                root._seekHoldUntilMs = 0;
                                root._seekTargetPos = -1;
                            }
                        }
                        root.duration = incomingDur;
                    }
                    root.canSeek = root.duration > 0;

                    // Track mpv buffering & error state explicitly (never mistake 0:00/0:00 buffering for EOF)
                    root.playbackErrors = mErrCnt;
                    if (isMpv) {
                        if (mState === "stopped_error") {
                            root.buffering = false;
                            root._timeoutSkips = 0;
                            root._pendingTrack = null;
                            bufferingTimeoutTimer.stop();
                            root.errorMsg = mErr || "Playback failed — check cookies/network";
                        } else if (mState === "error" && mErr !== "") {
                            root.errorMsg = mErr;
                            if (!root.buffering) {
                                root.buffering = true;
                                bufferingTimeoutTimer.restart();
                            }
                        } else if (root.duration > 0 || root.position > 0 || mState === "playing") {
                            root.buffering = false;
                            root._timeoutSkips = 0;
                            root._pendingTrack = null;
                            bufferingTimeoutTimer.stop();
                            if (mErrCnt === 0 && (root.errorMsg === "Track unavailable — skipped"
                                || root.errorMsg === "Track timed out — skipped"
                                || root.errorMsg === "Playback failed — check cookies/network"
                                || root.errorMsg === "Playback timed out — check network"
                                || root.errorMsg.indexOf("Stream timed out") === 0)) {
                                root.errorMsg = "";
                            }
                        } else if (mState === "idle" || mState === "paused") {
                            root.buffering = false;
                            root._pendingTrack = null;
                            bufferingTimeoutTimer.stop();
                        } else if (mState === "loading" || (root.playing && root.duration <= 0 && root.position <= 0)) {
                            if (!root.buffering) {
                                root.buffering = true;
                                bufferingTimeoutTimer.restart();
                            }
                        }
                    } else {
                        root.buffering = false;
                        root._timeoutSkips = 0;
                        root._pendingTrack = null;
                        bufferingTimeoutTimer.stop();
                    }
                    if (!root.draggingVolume && typeof obj.vol === "number") {
                        const v = Math.max(0, Math.min(150, Math.round(obj.vol)));
                        root.volumePct = v;
                        if (v > 100)
                            Prefs.setAppBoost(root.playerBoostKey, true);
                    }
                    root.muted = !!obj.muted;
                    if (obj.art_fetching)
                        artRetryTimer.restart();
                } catch (e) {
                }
            }
        }
    }

    // Reliable --slurpfile JSON reader via media-ctl.sh library-json (no 128KB argv E2BIG ceiling)
    Process {
        id: libraryProc
        command: [root.mediaCtl, "library-json"]
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = text.trim();
                if (!raw)
                    return;
                try {
                    const obj = JSON.parse(raw);
                    root._lastLibraryFetchMs = Date.now();
                    root._externalBusy = !!obj.busy;
                    root.shuffleOn = !!obj.shuffle_on;
                    if (!root.syncing && !root.discovering && !root.searching)
                        root.statusMsg = obj.status_msg || "";
                    root.syncedAt = obj.synced_at || "";
                    root.libraryCount = obj.library_count || 0;
                    root.favoritesCount = obj.favorites_count || 0;
                    root.activeTrack = obj.active_track || null;
                    root.activePos = (typeof obj.active_pos === "number") ? obj.active_pos : -1;
                    if (typeof obj.active_playlist_id === "string" && obj.active_playlist_id !== "")
                        root.activePlaylistId = obj.active_playlist_id;
                    if (Array.isArray(obj.playlists) && obj.playlists.length > 0)
                        root.playlists = obj.playlists;
                    if (Array.isArray(obj.library_items)) {
                        let fp = root.activePlaylistId + ":" + obj.library_items.length + "\n";
                        for (let i = 0; i < obj.library_items.length; i++) {
                            const it = obj.library_items[i];
                            fp += (it.id || "") + "|" + (it.fav ? "1" : "0") + "|" + (it.art || "") + "\n";
                        }
                        if (fp !== root._libraryFingerprint) {
                            root._libraryFingerprint = fp;
                            root.libraryItems = obj.library_items;
                        }
                    }
                    if (Array.isArray(obj.search_results))
                        root.searchResults = obj.search_results;
                } catch (e) {
                }
            }
        }
        onExited: (exitCode) => {
            if (exitCode !== 0)
                root._externalBusy = false;
            if (root._pendingLibraryRefresh) {
                root._pendingLibraryRefresh = false;
                libraryProc.running = true;
            }
        }
    }

    Process {
        id: syncProc
        stdout: StdioCollector {
            onStreamFinished: root._syncOut = text.trim()
        }
        stderr: StdioCollector {
            onStreamFinished: root._syncErr = text.trim()
        }
        onExited: (exitCode) => {
            syncTimeoutTimer.stop();
            root.syncing = false;
            root._externalBusy = false;
            if (exitCode === 0) {
                root.errorMsg = "";
                if (root._syncOut !== "")
                    root.statusMsg = root._syncOut;
            } else {
                const msg = root._syncErr || root._syncOut || "Sync failed — check Firefox YouTube sign-in";
                root.errorMsg = msg;
                root.statusMsg = msg;
            }
            root._syncOut = "";
            root._syncErr = "";
            root.refreshLibrary();
        }
    }

    Process {
        id: discoverProc
        stdout: StdioCollector {
            onStreamFinished: root._discoverOut = text.trim()
        }
        stderr: StdioCollector {
            onStreamFinished: root._discoverErr = text.trim()
        }
        onExited: (exitCode) => {
            discoverTimeoutTimer.stop();
            root.discovering = false;
            root._externalBusy = false;
            if (exitCode === 0) {
                root.errorMsg = "";
                if (root._discoverOut !== "")
                    root.statusMsg = root._discoverOut;
            } else {
                const msg = root._discoverErr || root._discoverOut || "Could not discover playlists";
                root.errorMsg = msg;
                root.statusMsg = msg;
            }
            root._discoverOut = "";
            root._discoverErr = "";
            root.refreshLibrary();
        }
    }

    Process {
        id: searchProc
        stdout: StdioCollector {
            onStreamFinished: root._searchOut = text.trim()
        }
        onExited: (exitCode) => {
            searchTimeoutTimer.stop();
            root.searching = false;
            root._externalBusy = false;
            if (exitCode !== 0)
                root.errorMsg = "YouTube search failed";
            else if (root._searchOut !== "")
                root.statusMsg = root._searchOut;
            root._searchOut = "";
            root.refreshLibrary();
        }
    }

    Process {
        id: selectPlaylistProc
        stdout: StdioCollector {
            onStreamFinished: root._selectOut = text.trim()
        }
        onExited: (exitCode) => {
            const out = root._selectOut;
            root._selectOut = "";
            root.refreshLibrary();
            if (exitCode === 0 && out.indexOf("NEEDS_SYNC:") === 0) {
                const pid = out.slice(11).trim();
                if (pid)
                    root.syncPlaylist(pid);
            }
        }
    }

    function refreshPlayback() {
        if (!playbackProc.running)
            playbackProc.running = true;
    }

    function refreshLibrary() {
        if (libraryProc.running) {
            root._pendingLibraryRefresh = true;
            return;
        }
        root._pendingLibraryRefresh = false;
        libraryProc.running = true;
    }

    function clearError() {
        root.errorMsg = "";
    }

    function playPause() {
        if (root.hasPlayer) {
            root.playing = !root.playing;
            root.status = root.playing ? "Playing" : "Paused";
        }
        Quickshell.execDetached([root.mediaCtl, "play-pause"]);
        postActionTimer.restart();
    }

    function next() {
        root._pendingTrack = null;
        root._timeoutSkips = 0;
        if (root.hasPlayer && root.playerName.toLowerCase().indexOf("mpv") !== -1) {
            root.buffering = true;
            root.position = 0;
            root.duration = 0;
            root.canSeek = false;
            root._playHoldUntilMs = Date.now() + 2500;
            bufferingTimeoutTimer.restart();
        }
        Quickshell.execDetached([root.mediaCtl, "next"]);
        postActionTimer.restart();
    }

    function prev() {
        root._pendingTrack = null;
        root._timeoutSkips = 0;
        if (root.hasPlayer && root.playerName.toLowerCase().indexOf("mpv") !== -1) {
            root.buffering = true;
            root.position = 0;
            root.duration = 0;
            root.canSeek = false;
            root._playHoldUntilMs = Date.now() + 2500;
            bufferingTimeoutTimer.restart();
        }
        Quickshell.execDetached([root.mediaCtl, "prev"]);
        postActionTimer.restart();
    }

    function nextPlayer() {
        root._pendingTrack = null;
        Quickshell.execDetached([root.mediaCtl, "next-player"]);
        postActionTimer.restart();
    }

    function seek(sec) {
        const clamped = Math.max(0, Math.min(root.duration, Math.round(sec)));
        root.position = clamped;
        root._seekTargetPos = clamped;
        root._seekHoldUntilMs = Date.now() + 750;
        if (root.player === "mpv") {
            Quickshell.execDetached([
                "sh", "-c",
                "s=\"$1\"; " +
                "py=\"$(command -v arzon-python-gtk3 2>/dev/null || command -v python3 2>/dev/null || true)\"; " +
                "if [ -S /tmp/arzon-mpv.sock ] && [ -n \"$py\" ]; then " +
                "  \"$py\" -c 'import socket,sys; c=socket.socket(socket.AF_UNIX,socket.SOCK_STREAM); c.settimeout(0.35); c.connect(\"/tmp/arzon-mpv.sock\"); c.sendall((\"{\\\"command\\\":[\\\"seek\\\",\"+sys.argv[1]+\",\\\"absolute\\\"]}\\n\").encode()); c.close()' \"$s\" 2>/dev/null && exit 0; " +
                "fi; " +
                "exec \"$2\" seek \"$s\"",
                "arzon-mpv-seek", String(clamped), root.mediaCtl
            ]);
        } else {
            Quickshell.execDetached([root.mediaCtl, "seek", String(clamped)]);
        }
        seekConfirmTimer.restart();
        if (playbackTimer.running)
            playbackTimer.restart();
    }

    function togglePlayerBoost() {
        const key = root.playerBoostKey;
        const next = !root.playerBoostEnabled;
        Prefs.setAppBoost(key, next);
        if (!next && root.volumePct > 100) {
            root.setVolumePct(100);
        }
        postActionTimer.restart();
    }

    function setVolumePct(pct) {
        const clamped = Math.max(0, Math.min(root.playerMaxPct, Math.round(pct)));
        root.volumePct = clamped;
        root._pendingVolPct = clamped;
        root._pendingVolKey = root.playerBoostKey;
        volApplyTimer.restart();
    }

    function toggleMute() {
        Quickshell.execDetached([root.mediaCtl, "vol-mute"]);
        postActionTimer.restart();
    }

    function playFrom(ctx, trackId) {
        const tid = String(trackId);
        const known = root.lookupKnownTrack(tid);
        root.trackId = tid;
        if (known) {
            root._pendingTrack = known;
            root.hasPlayer = true;
            if (known.title && !root.isRawSlugTitle(known.title))
                root.title = known.title;
            root.artist = known.artist || "";
            root.art = root.artUri(known.art || "") || root.ytFallbackArt(tid);
            root.position = 0;
            root.duration = 0;
            root.canSeek = false;
        } else {
            root._pendingTrack = null;
        }
        root.errorMsg = "";
        root._timeoutSkips = 0;
        root.buffering = true;
        root._playHoldUntilMs = Date.now() + 2500;
        bufferingTimeoutTimer.restart();
        Quickshell.execDetached([root.mediaCtl, "play-from", String(ctx), tid]);
        postActionTimer.restart();
    }

    function playAll() {
        root._pendingTrack = null;
        root._timeoutSkips = 0;
        root.errorMsg = "";
        root.hasPlayer = true;
        root.buffering = true;
        root._playHoldUntilMs = Date.now() + 2500;
        bufferingTimeoutTimer.restart();
        Quickshell.execDetached([root.mediaCtl, "play-all"]);
        postActionTimer.restart();
    }

    function shuffle() {
        root._pendingTrack = null;
        root._timeoutSkips = 0;
        root.errorMsg = "";
        root.hasPlayer = true;
        root.buffering = true;
        root._playHoldUntilMs = Date.now() + 2500;
        bufferingTimeoutTimer.restart();
        Quickshell.execDetached([root.mediaCtl, "shuffle"]);
        postActionTimer.restart();
    }

    function syncPlaylist(pid) {
        if (root.syncing || syncProc.running)
            return;
        const targetPid = String(pid || root.activePlaylistId || "LM").trim() || "LM";
        let label = "Playlist";
        const list = root.playlists || [];
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].id === targetPid && list[i].title) {
                label = list[i].title;
                break;
            }
        }
        root.errorMsg = "";
        root._syncOut = "";
        root._syncErr = "";
        root.syncing = true;
        root.statusMsg = "Syncing " + label + "...";
        syncProc.command = [root.mediaCtl, "sync", targetPid];
        syncProc.running = true;
        syncTimeoutTimer.restart();
    }

    function syncCurrentPlaylist() {
        root.syncPlaylist(root.activePlaylistId || "LM");
    }

    function syncLiked() {
        root.syncCurrentPlaylist();
    }

    function selectPlaylist(pid) {
        const clean = String(pid || "").trim();
        if (!clean || clean === root.activePlaylistId)
            return;
        root.activePlaylistId = clean;
        root.filterText = "";
        root.errorMsg = "";
        if (selectPlaylistProc.running)
            selectPlaylistProc.running = false;
        root._selectOut = "";
        selectPlaylistProc.command = [root.mediaCtl, "select-playlist", clean];
        selectPlaylistProc.running = true;
    }

    function discoverPlaylists() {
        if (root.discovering || discoverProc.running)
            return;
        root.errorMsg = "";
        root._discoverOut = "";
        root._discoverErr = "";
        root.discovering = true;
        root.statusMsg = "Discovering YouTube playlists...";
        discoverProc.command = [root.mediaCtl, "discover-playlists"];
        discoverProc.running = true;
        discoverTimeoutTimer.restart();
    }

    function addPlaylist(urlOrId) {
        const clean = String(urlOrId || "").trim();
        if (!clean || root.syncing || syncProc.running)
            return;
        root.errorMsg = "";
        root._syncOut = "";
        root._syncErr = "";
        root.syncing = true;
        root.statusMsg = "Adding & syncing playlist...";
        syncProc.command = [root.mediaCtl, "add-playlist", clean];
        syncProc.running = true;
        syncTimeoutTimer.restart();
    }

    function removePlaylist(pid) {
        const clean = String(pid || "").trim();
        if (!clean || clean === "LM")
            return;
        Quickshell.execDetached([root.mediaCtl, "remove-playlist", clean]);
        postActionTimer.restart();
    }

    function searchYouTube(query) {
        const q = (query || "").trim();
        root.errorMsg = "";
        if (searchProc.running)
            searchProc.running = false;
        root._searchOut = "";
        if (q !== "") {
            root.searching = true;
            root.statusMsg = "Searching \"" + q + "\"...";
            searchTimeoutTimer.restart();
        } else {
            root.searching = false;
            searchTimeoutTimer.stop();
        }
        searchProc.command = [root.mediaCtl, "search", q];
        searchProc.running = true;
    }

    function queueTrack(trackId) {
        const tid = String(trackId);
        const known = root.lookupKnownTrack(tid);
        if (known && known.title)
            root.statusMsg = "Up next: " + known.title;
        Quickshell.execDetached([root.mediaCtl, "queue-id", tid]);
        postActionTimer.restart();
    }

    function toggleFav(trackId) {
        Quickshell.execDetached([root.mediaCtl, "fav-id", String(trackId)]);
        postActionTimer.restart();
    }

    Component.onCompleted: {
        root.refreshPlayback();
        root.refreshLibrary();
    }
}
