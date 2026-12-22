pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Media player & My Music (mpv + yt-dlp library) singleton.
// Reuses ~/.config/eww-wayland/scripts/media-ctl.sh and exposes full 150+ track library for native QML ListView.
Singleton {
    id: root

    readonly property string homeDir: Quickshell.env("HOME")
    readonly property string mediaCtl: homeDir + "/.config/eww-wayland/scripts/media-ctl.sh"
    readonly property string playerFile: homeDir + "/.local/state/arzon/media-player"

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

    // Player audio volume (respects AudioService.maxVolumePct 100% / 150%)
    property int volumePct: 100
    property bool muted: false
    property bool draggingVolume: false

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
    property var searchResults: []
    property string filterText: ""

    // Demand flag: true while MediaPlayerPanel or ControlCenter is open
    property bool panelOpen: false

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

    // Fast 1s playback ticker while playing or panel open; gentle 3s idle poll for bar pill detection
    Timer {
        id: playbackTimer
        interval: (root.playing || root.panelOpen) ? 1000 : 3000
        repeat: true
        running: true
        onTriggered: root.refreshPlayback()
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

    Process {
        id: playbackProc
        command: [
            "sh", "-c",
            "pls=$(timeout 1.2 playerctl -l 2>/dev/null || true); " +
            "pcount=$(printf '%s\\n' \"$pls\" | awk 'NF{c++} END{print c+0}'); " +
            "pref=''; [ -r \"$HOME/.local/state/arzon/media-player\" ] && IFS= read -r pref < \"$HOME/.local/state/arzon/media-player\" || true; " +
            "pl=''; " +
            "if [ -n \"$pref\" ] && printf '%s\\n' \"$pls\" | grep -Fxq \"$pref\"; then pl=\"$pref\"; " +
            "elif printf '%s\\n' \"$pls\" | grep -qx 'mpv'; then pl='mpv'; " +
            "else pl=$(printf '%s\\n' \"$pls\" | awk 'NF{print; exit}'); fi; " +
            "if [ -z \"$pl\" ]; then printf '{\"has_player\":false}\\n'; exit 0; fi; " +
            "st=$(timeout 1 playerctl -p \"$pl\" status 2>/dev/null || echo Stopped); " +
            "ti=$(timeout 1 playerctl -p \"$pl\" metadata title 2>/dev/null | tr -d '\\r\\n' || echo ''); " +
            "ar=$(timeout 1 playerctl -p \"$pl\" metadata artist 2>/dev/null | tr -d '\\r\\n' || echo ''); " +
            "au=$(timeout 1 playerctl -p \"$pl\" metadata mpris:artUrl 2>/dev/null | tr -d '\\r\\n' || echo ''); " +
            "pos=$(timeout 1 playerctl -p \"$pl\" position 2>/dev/null || echo 0); " +
            "len_us=$(timeout 1 playerctl -p \"$pl\" metadata mpris:length 2>/dev/null || echo 0); " +
            "vol_raw=$(timeout 1 playerctl -p \"$pl\" volume 2>/dev/null || echo ''); " +
            "muted=false; vol_pct=100; " +
            "if [ \"$pl\" = 'mpv' ] && [ -S /tmp/arzon-mpv.sock ]; then " +
            "  mv=$(printf '{\"command\":[\"get_property\",\"volume\"]}\\n' | timeout 0.4 socat - /tmp/arzon-mpv.sock 2>/dev/null | jq -r '.data // empty' 2>/dev/null || true); " +
            "  mm=$(printf '{\"command\":[\"get_property\",\"mute\"]}\\n' | timeout 0.4 socat - /tmp/arzon-mpv.sock 2>/dev/null | jq -r '.data // false' 2>/dev/null || echo false); " +
            "  [ -n \"$mv\" ] && vol_pct=$(awk -v v=\"$mv\" 'BEGIN{printf \"%d\", (v+0.5)}'); " +
            "  [ \"$mm\" = 'true' ] && muted=true; " +
            "elif [ -n \"$vol_raw\" ]; then " +
            "  vol_pct=$(awk -v v=\"$vol_raw\" 'BEGIN{printf \"%d\", (v*100+0.5)}'); " +
            "fi; " +
            "tid=''; [ -r \"$HOME/.local/state/arzon/music-active-id\" ] && IFS= read -r tid < \"$HOME/.local/state/arzon/music-active-id\" || true; " +
            "if [ \"$pl\" = 'mpv' ] && [ -z \"$au\" ] && [ -n \"$tid\" ]; then " +
            "  vid=\"${tid#yt:}\"; cand=\"$HOME/.cache/arzon/music-thumbs/${vid}.jpg\"; [ -s \"$cand\" ] && au=\"file://$cand\"; " +
            "fi; " +
            "jq -cn --arg pl \"$pl\" --arg st \"$st\" --arg ti \"$ti\" --arg ar \"$ar\" --arg au \"$au\" --arg tid \"$tid\" " +
            "  --argjson pc \"$pcount\" --arg pos \"$pos\" --arg len \"$len_us\" --argjson vp \"$vol_pct\" --argjson mu \"$muted\" '" +
            "  ($pos | tonumber? // 0 | floor) as $p | ($len | tonumber? // 0 | . / 1000000 | floor) as $d | " +
            "  {has_player:true, player:$pl, player_count:$pc, status:$st, title:(if ($ti|length)>0 then $ti else \"Unknown track\" end), artist:$ar, art:$au, track_id:$tid, pos:$p, dur:$d, vol:$vp, muted:$mu}'"
        ]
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
                    root.art = obj.art || "";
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
                    if (!root.draggingVolume && typeof obj.vol === "number")
                        root.volumePct = Math.max(0, Math.min(150, Math.round(obj.vol)));
                    root.muted = !!obj.muted;
                } catch (e) {
                }
            }
        }
    }

    Process {
        id: libraryProc
        command: [root.mediaCtl, "get"]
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
                    if (Array.isArray(obj.library_items))
                        root.libraryItems = obj.library_items;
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

    function setVolumePct(pct) {
        const clamped = Math.max(0, Math.min(AudioService.maxVolumePct, Math.round(pct)));
        root.volumePct = clamped;
        Quickshell.execDetached([root.mediaCtl, "vol-set", String(clamped)]);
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
