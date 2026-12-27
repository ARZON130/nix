pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import ".."

// Media player & My Music (mpv + yt-dlp library) singleton.
// Uses scripts/media-ctl.sh and exposes full 150+ track library for native QML ListView.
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

    // Library & search state (populated by media-ctl.sh get)
    property bool busy: false
    property bool shuffleOn: false
    property string statusMsg: ""
    property string syncedAt: ""
    property int libraryCount: 0
    property int favoritesCount: 0
    property var activeTrack: null
    property int activePos: -1
    property var libraryItems: []
    property string _libraryFingerprint: ""
    property var searchResults: []
    property string filterText: ""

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
            root.refreshLibrary();
        }
    }

    // Adaptive playback ticker: 1s while panel open & playing, 2s playing in background,
    // 8s paused, 12s when no player exists, and 0% CPU (completely stopped) in Game Mode / fullscreen.
    readonly property bool gamingQuiet: ((Prefs.autoPauseFullscreen && HyprService.activeFullscreen) || HardwareService.gameMode) && !root.panelOpen
    Timer {
        id: playbackTimer
        interval: (root.panelOpen && root.playing) ? 1000
                : (root.playing ? 2000
                : (root.panelOpen ? 3000
                : (root.hasPlayer ? 8000 : 12000)))
        repeat: true
        running: !root.gamingQuiet && (!HyprService.screenLocked || (Prefs.lockShowMedia && root.hasPlayer))
        onTriggered: root.refreshPlayback()
    }

    onGamingQuietChanged: {
        if (!root.gamingQuiet && !HyprService.screenLocked)
            root.refreshPlayback();
    }

    // Poll library while busy (search/sync running)
    Timer {
        id: busyTimer
        interval: 900
        repeat: true
        running: root.busy
        onTriggered: root.refreshLibrary()
    }

    Timer {
        id: postActionTimer
        interval: 260
        repeat: false
        onTriggered: {
            root.refreshPlayback();
            if (root.panelOpen)
                root.refreshLibrary();
        }
    }

    Timer {
        id: artRetryTimer
        interval: 450
        repeat: false
        onTriggered: root.refreshPlayback()
    }

    Connections {
        target: Prefs
        function onAppBoostMapChanged() {
            if (!root.playerBoostEnabled && root.volumePct > 100)
                root.volumePct = 100;
            postActionTimer.restart();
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
                        root.playing = false;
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
                    root.title = obj.title || "Nothing playing";
                    root.artist = obj.artist || "";
                    root.art = root.artUri(obj.art || "");
                    root.trackId = obj.track_id || "";
                    root.playerName = obj.player || "";
                    root.playerCount = obj.player_count || 1;
                    const p = root.playerName.toLowerCase();
                    root.playerLabel = p.indexOf("mpv") !== -1 ? "My Music"
                                     : p.indexOf("firefox") !== -1 ? "Firefox"
                                     : p.indexOf("spotify") !== -1 ? "Spotify"
                                     : p.indexOf("chrom") !== -1 ? "Chromium"
                                     : (root.playerName || "Player");
                    if (!root.seeking) {
                        root.position = Math.max(0, obj.pos || 0);
                        root.duration = Math.max(0, obj.dur || 0);
                    }
                    root.canSeek = root.duration > 0;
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

    // Direct, reliable JSON reader for music-library.json, favorites, and search results
    // (avoids media-ctl.sh get's jq error so all 150+ tracks always load cleanly)
    Process {
        id: libraryProc
        command: [
            "sh", "-c",
            "st=\"$1\"; " +
            "lib='{\"synced_at\":\"\",\"tracks\":[]}'; [ -s \"$st/music-library.json\" ] && lib=$(cat \"$st/music-library.json\" 2>/dev/null || echo '{\"synced_at\":\"\",\"tracks\":[]}'); " +
            "fav='[]'; [ -s \"$st/music-favorites.json\" ] && fav=$(cat \"$st/music-favorites.json\" 2>/dev/null || echo '[]'); " +
            "sr='[]'; [ -s /tmp/arzon-wl-music-search.json ] && sr=$(cat /tmp/arzon-wl-music-search.json 2>/dev/null || echo '[]'); " +
            "cur_id=''; [ -r \"$st/media-current-id\" ] && IFS= read -r cur_id < \"$st/media-current-id\" || true; " +
            "shuf=false; [ -r \"$st/music-shuffle\" ] && [ \"$(tr -d '[:space:]' < \"$st/music-shuffle\" 2>/dev/null)\" = 'true' ] && shuf=true; " +
            "busy=false; [ -f /tmp/arzon-wl-music-busy ] && busy=true; " +
            "smsg=''; [ -r /tmp/arzon-wl-music-status ] && IFS= read -r smsg < /tmp/arzon-wl-music-status || true; " +
            "case \"$lib\" in '{'*) ;; *) lib='{\"synced_at\":\"\",\"tracks\":[]}' ;; esac; " +
            "case \"$fav\" in '['*) ;; *) fav='[]' ;; esac; " +
            "case \"$sr\" in '['*) ;; *) sr='[]' ;; esac; " +
            "jq -cn --argjson lib \"$lib\" --argjson fav \"$fav\" --argjson sr \"$sr\" --arg cid \"$cur_id\" --argjson shuf \"$shuf\" --argjson busy \"$busy\" --arg smsg \"$smsg\" '" +
            "($fav | map(if type == \"string\" then . elif type == \"object\" then (.id // empty) else empty end)) as $fids | " +
            "def fmt_track: (.id // \"\") as $tid | {id: $tid, title: (.title // \"Untitled\"), artist: (.artist // \"YouTube Music\"), art: (.thumb_path // .art // .thumb // \"\"), fav: (($fids | index($tid)) != null)}; " +
            "(($lib.tracks // []) | map(select(type == \"object\") | fmt_track)) as $items | " +
            "(($sr // []) | map(select(type == \"object\") | fmt_track)) as $sitems | " +
            "($items | map(.id) | index($cid)) as $apos | " +
            "{busy: $busy, shuffle_on: $shuf, status_msg: $smsg, synced_at: ($lib.synced_at // \"\"), library_count: ($items | length), favorites_count: ($fids | length), active_pos: ($apos // -1), active_track: (if $apos != null then $items[$apos] else null end), library_items: $items, search_results: $sitems}'",
            "arzon-media-lib", root.stateDir
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = text.trim();
                if (!raw)
                    return;
                try {
                    const obj = JSON.parse(raw);
                    root.busy = !!obj.busy;
                    root.shuffleOn = !!obj.shuffle_on;
                    root.statusMsg = obj.status_msg || "";
                    root.syncedAt = obj.synced_at || "";
                    root.libraryCount = obj.library_count || 0;
                    root.favoritesCount = obj.favorites_count || 0;
                    root.activeTrack = obj.active_track || null;
                    root.activePos = (typeof obj.active_pos === "number") ? obj.active_pos : -1;
                    if (Array.isArray(obj.library_items)) {
                        let fp = "";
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
    }

    function refreshPlayback() {
        if (!playbackProc.running)
            playbackProc.running = true;
    }

    function refreshLibrary() {
        if (!libraryProc.running)
            libraryProc.running = true;
    }

    function playPause() {
        Quickshell.execDetached([root.mediaCtl, "play-pause"]);
        postActionTimer.restart();
    }

    function next() {
        Quickshell.execDetached([root.mediaCtl, "next"]);
        postActionTimer.restart();
    }

    function prev() {
        Quickshell.execDetached([root.mediaCtl, "prev"]);
        postActionTimer.restart();
    }

    function nextPlayer() {
        Quickshell.execDetached([root.mediaCtl, "next-player"]);
        postActionTimer.restart();
    }

    function seek(sec) {
        const clamped = Math.max(0, Math.min(root.duration, Math.round(sec)));
        root.position = clamped;
        Quickshell.execDetached([root.mediaCtl, "seek", String(clamped)]);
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
        const key = root.playerBoostKey;
        Quickshell.execDetached([
            "sh", "-c",
            "key=\"$1\"; pct=\"$2\"; " +
            "ids=$(timeout 1.5 pactl -f json list sink-inputs 2>/dev/null | jq -r --arg k \"$key\" '.[] | select(((.properties[\"application.name\"] // .properties[\"application.process.binary\"] // \"\") | ascii_downcase) | contains($k)) | .index' 2>/dev/null || true); " +
            "if [ -n \"$ids\" ]; then for sid in $ids; do timeout 1.5 pactl set-sink-input-volume \"$sid\" \"${pct}%\" >/dev/null 2>&1 || true; done; " +
            "else \"$3\" vol-set \"$pct\" >/dev/null 2>&1 || true; fi",
            "arzon-media-vol", key, String(clamped), root.mediaCtl
        ]);
    }

    function toggleMute() {
        Quickshell.execDetached([root.mediaCtl, "vol-mute"]);
        postActionTimer.restart();
    }

    function playFrom(ctx, trackId) {
        root.trackId = String(trackId);
        Quickshell.execDetached([root.mediaCtl, "play-from", String(ctx), String(trackId)]);
        postActionTimer.restart();
    }

    function playAll() {
        Quickshell.execDetached([root.mediaCtl, "play-all"]);
        postActionTimer.restart();
    }

    function shuffle() {
        Quickshell.execDetached([root.mediaCtl, "shuffle"]);
        postActionTimer.restart();
    }

    function syncLiked() {
        root.busy = true;
        root.statusMsg = "Syncing YouTube Liked Music...";
        Quickshell.execDetached([root.mediaCtl, "sync"]);
        postActionTimer.restart();
    }

    function searchYouTube(query) {
        const q = (query || "").trim();
        if (q !== "") {
            root.busy = true;
            root.statusMsg = "Searching \"" + q + "\"...";
        }
        Quickshell.execDetached([root.mediaCtl, "search", q]);
        postActionTimer.restart();
    }

    function queueTrack(trackId) {
        Quickshell.execDetached([root.mediaCtl, "queue-id", String(trackId)]);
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
