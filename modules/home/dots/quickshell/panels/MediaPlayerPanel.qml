import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import ".."
import "../ui"
import "../services"

// Music Player & My Music (mpv + yt-dlp library) popup.
// Features:
// - 3 persisted Now Playing layouts (Prefs.mediaLayout): "card" | "vinyl" | "mini"
// - On-demand Synchronized Lyrics (LRCLIB + ~/.cache/arzon/lyrics/ disk cache) active strictly when open & toggled
// - 2 separate clear bars: Progress (MM:SS / MM:SS) with smooth seek + Volume (XX%) respecting 150% Boost
// - Native QML ListView rendering the full 150+ track library WITHOUT resetting scroll on click
PopupSurface {
    id: root

    property string activeTab: "music"   // "player" | "music"
    property bool showLyrics: false
    property int libFocusedIdx: -1
    handleEscapeInternally: true

    function moveLibraryFocus(delta) {
        const list = MediaService.filteredLibrary || [];
        const n = list.length;
        if (n <= 0) {
            root.libFocusedIdx = -1;
            return;
        }
        if (root.libFocusedIdx < 0) {
            const act = MediaService.activeIndexInFiltered();
            root.libFocusedIdx = act >= 0 ? act : 0;
        } else {
            root.libFocusedIdx = (root.libFocusedIdx + delta + n) % n;
        }
        libraryList.positionViewAtIndex(root.libFocusedIdx, ListView.Contain);
    }

    onPopupKeyPressed: (ev) => {
        if (ytInput.activeFocus || filterInput.activeFocus || addPlInput.activeFocus) {
            if (ev.key === Qt.Key_Escape) {
                if (addPlInput.activeFocus) {
                    addPlInput.text = "";
                    musicTabCol.addPlaylistOpen = false;
                    root.focusKeyScope();
                } else if (filterInput.activeFocus && filterInput.text !== "")
                    filterInput.text = "";
                else if (ytInput.activeFocus && ytInput.text !== "")
                    ytInput.text = "";
                else
                    root.focusKeyScope();
                ev.accepted = true;
            }
            return;
        }
        if (ev.key === Qt.Key_Escape) {
            if (root.showLyrics)
                root.showLyrics = false;
            else
                root.closeRequested();
            ev.accepted = true;
        } else if (ev.key === Qt.Key_1) {
            root.kbNavActive = true;
            root.showLyrics = false;
            root.activeTab = "player";
            ev.accepted = true;
        } else if (ev.key === Qt.Key_2) {
            root.kbNavActive = true;
            root.showLyrics = false;
            root.activeTab = "music";
            ev.accepted = true;
        } else if (ev.key === Qt.Key_Tab || ev.key === Qt.Key_Backtab) {
            root.kbNavActive = true;
            root.showLyrics = false;
            root.activeTab = (root.activeTab === "player") ? "music" : "player";
            ev.accepted = true;
        } else if (ev.key === Qt.Key_L) {
            root.kbNavActive = true;
            root.showLyrics = !root.showLyrics;
            ev.accepted = true;
        } else if (ev.key === Qt.Key_Space) {
            root.kbNavActive = true;
            MediaService.playPause();
            ev.accepted = true;
        } else if (ev.key === Qt.Key_Left) {
            root.kbNavActive = true;
            if (MediaService.canSeek && MediaService.duration > 0)
                MediaService.seek(Math.max(0, MediaService.position - 5));
            ev.accepted = true;
        } else if (ev.key === Qt.Key_Right) {
            root.kbNavActive = true;
            if (MediaService.canSeek && MediaService.duration > 0)
                MediaService.seek(Math.min(MediaService.duration, MediaService.position + 5));
            ev.accepted = true;
        } else if (ev.key === Qt.Key_N) {
            root.kbNavActive = true;
            MediaService.next();
            ev.accepted = true;
        } else if (ev.key === Qt.Key_P) {
            root.kbNavActive = true;
            MediaService.prev();
            ev.accepted = true;
        } else if (ev.key === Qt.Key_Slash || ((ev.modifiers & Qt.ControlModifier) && ev.key === Qt.Key_F)) {
            root.showLyrics = false;
            root.activeTab = "music";
            const useYt = (ev.key === Qt.Key_Slash && (ev.modifiers & Qt.ShiftModifier));
            Qt.callLater(function() {
                if (useYt)
                    ytInput.forceActiveFocus();
                else
                    filterInput.forceActiveFocus();
            });
            ev.accepted = true;
        } else if (root.activeTab === "music" && !root.showLyrics && (ev.key === Qt.Key_Down || ev.key === Qt.Key_J)) {
            root.kbNavActive = true;
            root.moveLibraryFocus(1);
            ev.accepted = true;
        } else if (root.activeTab === "music" && !root.showLyrics && (ev.key === Qt.Key_Up || ev.key === Qt.Key_K)) {
            root.kbNavActive = true;
            root.moveLibraryFocus(-1);
            ev.accepted = true;
        } else if (root.activeTab === "music" && !root.showLyrics && (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter)) {
            const list = MediaService.filteredLibrary || [];
            if (root.libFocusedIdx >= 0 && root.libFocusedIdx < list.length && list[root.libFocusedIdx]) {
                root.kbNavActive = true;
                MediaService.playFrom("library", list[root.libFocusedIdx].id);
                ev.accepted = true;
            }
        }
    }

    readonly property bool reducedMotion: Theme.animScale <= 0.001 || HardwareService.gameMode
    readonly property string layoutMode: Prefs.mediaLayout
    readonly property bool isVinyl: root.layoutMode === "vinyl"
    readonly property bool isMini: root.layoutMode === "mini"
    readonly property bool vinylSpinning: root.open
        && MediaService.playing
        && !MediaService.buffering
        && root.isVinyl
        && !root.reducedMotion
        && !HyprService.screenLocked

    align: "right"
    panelWidth: root.isMini && root.activeTab === "player" && !root.showLyrics ? 380 : 420
    panelHeight: {
        if (root.showLyrics)
            return 600;
        if (root.activeTab === "player")
            return Math.max(190, Math.round(headerRow.height + tabsRow.height + nowCard.implicitHeight + 52));
        return 620;
    }
    layerNamespace: "arzon-qs-media"

    Binding {
        target: LyricsService
        property: "active"
        value: root.open && root.showLyrics
    }

    Component.onCompleted: {
        if (root.open) {
            MediaService.setPanelOpen("media-panel", true);
            if (MediaService.libraryItems.length === 0)
                MediaService.refreshLibrary();
        }
    }

    Component.onDestruction: {
        MediaService.setPanelOpen("media-panel", false);
        LyricsService.active = false;
    }

    onOpenChanged: {
        MediaService.setPanelOpen("media-panel", root.open);
        if (root.open && MediaService.libraryItems.length === 0)
            MediaService.refreshLibrary();
        if (root.open)
            Qt.callLater(root.scrollToActivePlaylist);
    }

    onActiveTabChanged: {
        if (root.activeTab === "music" && MediaService.libraryItems.length === 0)
            MediaService.refreshLibrary();
        if (root.activeTab === "music")
            Qt.callLater(root.scrollToActivePlaylist);
    }

    function scrollToActivePlaylist() {
        const list = MediaService.playlists || [];
        let idx = -1;
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].id === MediaService.activePlaylistId) {
                idx = i;
                break;
            }
        }
        if (idx >= 0 && idx < playlistChips.count)
            playlistChips.positionViewAtIndex(idx, ListView.Contain);
    }

    Connections {
        target: MediaService
        function onActivePlaylistIdChanged() { Qt.callLater(root.scrollToActivePlaylist); }
        function onPlaylistsChanged() { Qt.callLater(root.scrollToActivePlaylist); }
    }

    function focusActiveTrack() {
        const idx = MediaService.activeIndexInFiltered();
        if (idx >= 0)
            libraryList.positionViewAtIndex(idx, ListView.Center);
    }

    Column {
        id: rootCol
        width: parent.width
        spacing: 10

        // Header + Layout switcher (Card / Vinyl / Mini) + Lyrics toggle + Player switcher
        RowLayout {
            id: headerRow
            width: parent.width
            height: 28
            spacing: 6

            Icon {
                Layout.alignment: Qt.AlignVCenter
                text: "󰎈"
                size: 16
                color: Theme.accent
            }

            Text {
                Layout.alignment: Qt.AlignVCenter
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: MediaService.hasPlayer ? MediaService.playerLabel : "My Music"
                font.family: Theme.fontFamily
                font.pixelSize: 14
                font.weight: Font.Bold
                color: Theme.text
                elide: Text.ElideRight
            }

            Chip {
                visible: MediaService.playerCount > 1
                Layout.alignment: Qt.AlignVCenter
                Layout.preferredWidth: implicitWidth
                icon: "󰓡"
                chipHeight: 22
                padX: 6
                iconSize: 12
                onClicked: MediaService.nextPlayer()
            }

            Row {
                Layout.alignment: Qt.AlignVCenter
                Layout.preferredWidth: implicitWidth
                spacing: 4

                Chip {
                    icon: "󰐰"
                    active: root.layoutMode === "card"
                    chipHeight: 24
                    padX: 6
                    iconSize: 12
                    onClicked: Prefs.set("mediaLayout", "card")
                }

                Chip {
                    icon: "󰀥"
                    active: root.layoutMode === "vinyl"
                    chipHeight: 24
                    padX: 6
                    iconSize: 12
                    onClicked: Prefs.set("mediaLayout", "vinyl")
                }

                Chip {
                    icon: "󰘖"
                    active: root.layoutMode === "mini"
                    chipHeight: 24
                    padX: 6
                    iconSize: 12
                    onClicked: Prefs.set("mediaLayout", "mini")
                }

                Chip {
                    icon: "󰲸"
                    label: "Lyrics"
                    active: root.showLyrics
                    chipHeight: 24
                    padX: 8
                    iconSize: 12
                    fontSize: 10
                    onClicked: root.showLyrics = !root.showLyrics
                }
            }
        }

        // Mode tabs: Player | My Music (mutually exclusive with Lyrics view)
        Tabs {
            id: tabsRow
            width: parent.width
            currentId: root.showLyrics ? "" : root.activeTab
            tabs: [
                { id: "player", label: "Player",   icon: "󰐊" },
                { id: "music",  label: "My Music", icon: "󰲸" }
            ]
            onSelected: (tid) => {
                root.activeTab = tid;
                if (root.showLyrics)
                    root.showLyrics = false;
            }
        }

        // === NOW PLAYING CARD (Adapts cleanly across Card / Vinyl / Mini) ===
        Card {
            id: nowCard
            width: parent.width
            padX: root.isMini ? 10 : 12
            padY: root.isMini ? 9 : 11

            Column {
                width: parent.width
                spacing: root.isMini ? 7 : 10

                // --- LAYOUT A: CARD (Rich Classic Layout) ---
                Row {
                    visible: root.layoutMode === "card"
                    width: parent.width
                    spacing: 11

                    RoundedArt {
                        width: (root.activeTab === "player" && !root.showLyrics) ? 72 : 52
                        height: (root.activeTab === "player" && !root.showLyrics) ? 72 : 52
                        source: MediaService.art
                        fallbackSource: MediaService.ytFallbackArt(MediaService.trackId)
                        crossfade: true
                        iconSize: (root.activeTab === "player" && !root.showLyrics) ? 26 : 18
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - ((root.activeTab === "player" && !root.showLyrics) ? 84 : 172)
                        spacing: 3

                        Text {
                            id: cardTitleTxt
                            width: parent.width
                            text: MediaService.hasPlayer ? MediaService.title : "Nothing playing"
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fs((root.activeTab === "player" && !root.showLyrics) ? 14 : 13)
                            font.weight: Font.Bold
                            color: Theme.text
                            elide: Text.ElideRight

                            Behavior on text {
                                enabled: root.open && root.layoutMode === "card" && !root.reducedMotion
                                SequentialAnimation {
                                    NumberAnimation { target: cardTitleTxt; property: "opacity"; to: 0.0; duration: Math.round(75 * Theme.animScale); easing.type: Easing.OutCubic }
                                    PropertyAction {}
                                    NumberAnimation { target: cardTitleTxt; property: "opacity"; to: 1.0; duration: Math.round(135 * Theme.animScale); easing.type: Easing.OutCubic }
                                }
                            }
                        }

                        Text {
                            id: cardArtistTxt
                            width: parent.width
                            text: MediaService.buffering
                                ? (MediaService.artist !== "" ? ("Loading… · " + MediaService.artist) : "Loading…")
                                : (MediaService.artist !== "" ? MediaService.artist : (MediaService.hasPlayer ? MediaService.playerLabel : "Pick a track below"))
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fs(11)
                            color: MediaService.buffering ? Theme.accent : Theme.subtext
                            elide: Text.ElideRight

                            Behavior on text {
                                enabled: root.open && root.layoutMode === "card" && !root.reducedMotion
                                SequentialAnimation {
                                    NumberAnimation { target: cardArtistTxt; property: "opacity"; to: 0.0; duration: Math.round(75 * Theme.animScale); easing.type: Easing.OutCubic }
                                    PropertyAction {}
                                    NumberAnimation { target: cardArtistTxt; property: "opacity"; to: 1.0; duration: Math.round(135 * Theme.animScale); easing.type: Easing.OutCubic }
                                }
                            }
                        }

                        Row {
                            visible: root.activeTab === "player" && !root.showLyrics
                            topPadding: 4
                            spacing: 6

                            Chip { icon: "󰒮"; chipHeight: 30; padX: 10; onClicked: MediaService.prev() }
                            Chip {
                                id: cardPlayBtn
                                icon: MediaService.buffering ? "󰑐" : (MediaService.playing ? "󰏤" : "󰐊")
                                active: MediaService.playing || MediaService.buffering
                                chipHeight: 30
                                padX: 14
                                onClicked: MediaService.playPause()

                                SequentialAnimation on opacity {
                                    running: root.open && root.layoutMode === "card" && root.activeTab === "player" && !root.showLyrics && MediaService.buffering && !root.reducedMotion
                                    loops: Animation.Infinite
                                    NumberAnimation { to: 0.55; duration: 520; easing.type: Easing.InOutSine }
                                    NumberAnimation { to: 1.0; duration: 520; easing.type: Easing.InOutSine }
                                    onRunningChanged: {
                                        if (!running)
                                            cardPlayBtn.opacity = 1.0;
                                    }
                                }
                            }
                            Chip { icon: "󰒭"; chipHeight: 30; padX: 10; onClicked: MediaService.next() }
                        }
                    }

                    Row {
                        visible: root.activeTab === "music" || root.showLyrics
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4

                        Chip { icon: "󰒮"; chipHeight: 28; padX: 7; onClicked: MediaService.prev() }
                        Chip {
                            id: cardCompactPlayBtn
                            icon: MediaService.buffering ? "󰑐" : (MediaService.playing ? "󰏤" : "󰐊")
                            active: MediaService.playing || MediaService.buffering
                            chipHeight: 28
                            padX: 8
                            onClicked: MediaService.playPause()

                            SequentialAnimation on opacity {
                                running: root.open && root.layoutMode === "card" && (root.activeTab === "music" || root.showLyrics) && MediaService.buffering && !root.reducedMotion
                                loops: Animation.Infinite
                                NumberAnimation { to: 0.55; duration: 520; easing.type: Easing.InOutSine }
                                NumberAnimation { to: 1.0; duration: 520; easing.type: Easing.InOutSine }
                                onRunningChanged: {
                                    if (!running)
                                        cardCompactPlayBtn.opacity = 1.0;
                                }
                            }
                        }
                        Chip { icon: "󰒭"; chipHeight: 28; padX: 7; onClicked: MediaService.next() }
                    }
                }

                // --- LAYOUT B: VINYL (Spinning Circular Record + Grooves + Center Label) ---
                Row {
                    visible: root.isVinyl
                    width: parent.width
                    spacing: 14

                    // Spinning vinyl disc
                    Item {
                        id: vinylWrap
                        readonly property int discSize: (root.activeTab === "player" && !root.showLyrics) ? 116 : 74
                        anchors.verticalCenter: parent.verticalCenter
                        width: discSize
                        height: discSize

                        Item {
                            id: vinylDisc
                            anchors.fill: parent
                            property real baseAngle: 0

                            NumberAnimation on rotation {
                                id: vinylSpinAnim
                                running: root.vinylSpinning
                                from: vinylDisc.baseAngle
                                to: vinylDisc.baseAngle + 360
                                duration: 14000
                                loops: Animation.Infinite
                                onRunningChanged: {
                                    if (!running)
                                        vinylDisc.baseAngle = ((vinylDisc.rotation % 360) + 360) % 360;
                                }
                            }

                            // Outer black vinyl platter
                            Rectangle {
                                anchors.fill: parent
                                radius: Math.round(width / 2)
                                color: "#121216"
                                border.width: 2
                                border.color: Theme.alpha(Theme.accent, MediaService.playing ? 0.55 : 0.24)
                            }

                            // Subtle concentric vinyl grooves
                            Rectangle {
                                anchors.centerIn: parent
                                width: Math.round(parent.width * 0.88)
                                height: width
                                radius: Math.round(width / 2)
                                color: "transparent"
                                border.width: 1
                                border.color: Theme.alpha("#ffffff", 0.08)
                            }

                            Rectangle {
                                anchors.centerIn: parent
                                width: Math.round(parent.width * 0.76)
                                height: width
                                radius: Math.round(width / 2)
                                color: "transparent"
                                border.width: 1
                                border.color: Theme.alpha("#ffffff", 0.06)
                            }

                            Rectangle {
                                anchors.centerIn: parent
                                width: Math.round(parent.width * 0.64)
                                height: width
                                radius: Math.round(width / 2)
                                color: "transparent"
                                border.width: 1
                                border.color: Theme.alpha("#ffffff", 0.08)
                            }

                            // Circular album art center label
                            RoundedArt {
                                anchors.centerIn: parent
                                width: Math.round(parent.width * 0.54)
                                height: width
                                radius: Math.round(width / 2)
                                borderWidth: 1
                                borderColor: Theme.alpha("#ffffff", 0.22)
                                source: MediaService.art
                                fallbackSource: MediaService.ytFallbackArt(MediaService.trackId)
                                crossfade: true
                                iconSize: vinylWrap.discSize >= 100 ? 20 : 14
                            }

                            // Center spindle hole
                            Rectangle {
                                anchors.centerIn: parent
                                width: vinylWrap.discSize >= 100 ? 12 : 8
                                height: width
                                radius: Math.round(width / 2)
                                color: Theme.surfaceContainer
                                border.width: 1
                                border.color: Theme.alpha("#ffffff", 0.26)
                            }
                        }
                    }

                    // Metadata + transport controls beside vinyl
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - vinylWrap.width - 14
                        spacing: 4

                        Text {
                            text: MediaService.buffering ? "LOADING…" : (MediaService.playing ? "SPINNING NOW" : "PAUSED")
                            font.family: Theme.fontSans
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: (MediaService.buffering || MediaService.playing) ? Theme.accent : Theme.subtext
                        }

                        Text {
                            id: vinylTitleTxt
                            width: parent.width
                            text: MediaService.hasPlayer ? MediaService.title : "Nothing playing"
                            font.family: Theme.fontFamily
                            font.pixelSize: 14
                            font.weight: Font.Bold
                            color: Theme.text
                            elide: Text.ElideRight

                            Behavior on text {
                                enabled: root.open && root.isVinyl && !root.reducedMotion
                                SequentialAnimation {
                                    NumberAnimation { target: vinylTitleTxt; property: "opacity"; to: 0.0; duration: Math.round(75 * Theme.animScale); easing.type: Easing.OutCubic }
                                    PropertyAction {}
                                    NumberAnimation { target: vinylTitleTxt; property: "opacity"; to: 1.0; duration: Math.round(135 * Theme.animScale); easing.type: Easing.OutCubic }
                                }
                            }
                        }

                        Text {
                            id: vinylArtistTxt
                            width: parent.width
                            text: MediaService.artist !== "" ? MediaService.artist : (MediaService.hasPlayer ? MediaService.playerLabel : "Pick a track below")
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            color: Theme.subtext
                            elide: Text.ElideRight

                            Behavior on text {
                                enabled: root.open && root.isVinyl && !root.reducedMotion
                                SequentialAnimation {
                                    NumberAnimation { target: vinylArtistTxt; property: "opacity"; to: 0.0; duration: Math.round(75 * Theme.animScale); easing.type: Easing.OutCubic }
                                    PropertyAction {}
                                    NumberAnimation { target: vinylArtistTxt; property: "opacity"; to: 1.0; duration: Math.round(135 * Theme.animScale); easing.type: Easing.OutCubic }
                                }
                            }
                        }

                        Row {
                            topPadding: 4
                            spacing: 6

                            Chip { icon: "󰒮"; chipHeight: 30; padX: 10; onClicked: MediaService.prev() }
                            Chip {
                                id: vinylPlayBtn
                                icon: MediaService.buffering ? "󰑐" : (MediaService.playing ? "󰏤" : "󰐊")
                                active: MediaService.playing || MediaService.buffering
                                chipHeight: 30
                                padX: 14
                                onClicked: MediaService.playPause()

                                SequentialAnimation on opacity {
                                    running: root.open && root.isVinyl && MediaService.buffering && !root.reducedMotion
                                    loops: Animation.Infinite
                                    NumberAnimation { to: 0.55; duration: 520; easing.type: Easing.InOutSine }
                                    NumberAnimation { to: 1.0; duration: 520; easing.type: Easing.InOutSine }
                                    onRunningChanged: {
                                        if (!running)
                                            vinylPlayBtn.opacity = 1.0;
                                    }
                                }
                            }
                            Chip { icon: "󰒭"; chipHeight: 30; padX: 10; onClicked: MediaService.next() }
                        }
                    }
                }

                // --- LAYOUT C: MINI (Compact Horizontal Quick-Glance Strip) ---
                Row {
                    visible: root.isMini
                    width: parent.width
                    spacing: 9

                    RoundedArt {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 38
                        height: 38
                        radius: 8
                        source: MediaService.art
                        fallbackSource: MediaService.ytFallbackArt(MediaService.trackId)
                        crossfade: true
                        iconSize: 15
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 154
                        spacing: 1

                        Text {
                            id: miniTitleTxt
                            width: parent.width
                            text: MediaService.hasPlayer ? MediaService.title : "Nothing playing"
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fs(12)
                            font.weight: Font.Bold
                            color: Theme.text
                            elide: Text.ElideRight

                            Behavior on text {
                                enabled: root.open && root.isMini && !root.reducedMotion
                                SequentialAnimation {
                                    NumberAnimation { target: miniTitleTxt; property: "opacity"; to: 0.0; duration: Math.round(75 * Theme.animScale); easing.type: Easing.OutCubic }
                                    PropertyAction {}
                                    NumberAnimation { target: miniTitleTxt; property: "opacity"; to: 1.0; duration: Math.round(135 * Theme.animScale); easing.type: Easing.OutCubic }
                                }
                            }
                        }

                        Text {
                            id: miniArtistTxt
                            width: parent.width
                            text: MediaService.buffering
                                ? (MediaService.artist !== "" ? ("Loading… · " + MediaService.artist) : "Loading…")
                                : (MediaService.artist !== "" ? MediaService.artist : MediaService.playerLabel)
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fs(10)
                            color: MediaService.buffering ? Theme.accent : Theme.subtext
                            elide: Text.ElideRight

                            Behavior on text {
                                enabled: root.open && root.isMini && !root.reducedMotion
                                SequentialAnimation {
                                    NumberAnimation { target: miniArtistTxt; property: "opacity"; to: 0.0; duration: Math.round(75 * Theme.animScale); easing.type: Easing.OutCubic }
                                    PropertyAction {}
                                    NumberAnimation { target: miniArtistTxt; property: "opacity"; to: 1.0; duration: Math.round(135 * Theme.animScale); easing.type: Easing.OutCubic }
                                }
                            }
                        }
                    }

                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4

                        Chip { icon: "󰒮"; chipHeight: 26; padX: 6; iconSize: 12; onClicked: MediaService.prev() }
                        Chip {
                            id: miniPlayBtn
                            icon: MediaService.buffering ? "󰑐" : (MediaService.playing ? "󰏤" : "󰐊")
                            active: MediaService.playing || MediaService.buffering
                            chipHeight: 26
                            padX: 8
                            iconSize: 12
                            onClicked: MediaService.playPause()

                            SequentialAnimation on opacity {
                                running: root.open && root.isMini && MediaService.buffering && !root.reducedMotion
                                loops: Animation.Infinite
                                NumberAnimation { to: 0.55; duration: 520; easing.type: Easing.InOutSine }
                                NumberAnimation { to: 1.0; duration: 520; easing.type: Easing.InOutSine }
                                onRunningChanged: {
                                    if (!running)
                                        miniPlayBtn.opacity = 1.0;
                                }
                            }
                        }
                        Chip { icon: "󰒭"; chipHeight: 26; padX: 6; iconSize: 12; onClicked: MediaService.next() }
                    }
                }

                // BAR 1: Music Progress (MM:SS / MM:SS) with TextMetrics-stabilized width & scrub preview
                Row {
                    id: progressRow
                    width: parent.width
                    spacing: 8

                    readonly property int timeColW: Math.max(36, Math.ceil(timeMetrics.advanceWidth) + 2)

                    TextMetrics {
                        id: timeMetrics
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.fs(11)
                        font.weight: Font.Bold
                        text: {
                            const sample = MediaService.formatTime(Math.max(MediaService.duration, MediaService.position));
                            return (sample || "00:00").replace(/[1-9]/g, "0");
                        }
                    }

                    Text {
                        id: elapsedTxt
                        anchors.verticalCenter: parent.verticalCenter
                        width: progressRow.timeColW
                        text: MediaService.formatTime(seekSlider.effectiveValue)
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.fs(11)
                        font.weight: seekSlider.dragging ? Font.Bold : Font.Normal
                        color: seekSlider.dragging ? Theme.accent : Theme.subtext

                        Behavior on color {
                            ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast }
                        }
                    }

                    Slider {
                        id: seekSlider
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(60, parent.width - (progressRow.timeColW * 2 + 16))
                        from: 0
                        to: Math.max(1, MediaService.duration)
                        stepSize: 1
                        value: Math.min(Math.max(1, MediaService.duration), MediaService.position)
                        enabled: MediaService.canSeek
                        wavy: true
                        wavyActive: root.open && MediaService.playing && !seekSlider.dragging
                        onDraggingChanged: MediaService.seeking = dragging
                        onCommitted: (v) => MediaService.seek(v)
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: progressRow.timeColW
                        horizontalAlignment: Text.AlignRight
                        text: MediaService.durStr
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.fs(11)
                        color: Theme.subtext
                    }
                }

                // BAR 2: Dedicated Player Audio Volume (XX%, Boost-aware 100%/150%) — hidden in Mini layout unless lyrics/music closed? Keep accessible in Card & Vinyl
                Row {
                    visible: !root.isMini
                    width: parent.width
                    spacing: 8

                    Chip {
                        anchors.verticalCenter: parent.verticalCenter
                        icon: MediaService.muted ? "󰝟" : (MediaService.volumePct < 35 ? "󰕿" : (MediaService.volumePct < 75 ? "󰖀" : "󰕾"))
                        active: MediaService.muted
                        danger: MediaService.muted
                        chipHeight: 24
                        padX: 7
                        onClicked: MediaService.toggleMute()
                    }

                    Slider {
                        id: mediaVolSlider
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 124
                        from: 0
                        to: MediaService.playerMaxPct
                        stepSize: 1
                        wheelStep: 1
                        value: Math.min(MediaService.playerMaxPct, MediaService.volumePct)
                        warningAbove: 100
                        onDraggingChanged: MediaService.draggingVolume = dragging
                        onMoved: (v) => MediaService.setVolumePct(v)
                        onCommitted: (v) => MediaService.setVolumePct(v)
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 36
                        horizontalAlignment: Text.AlignRight
                        text: MediaService.muted ? "MUTE" : (Math.round(mediaVolSlider.effectiveValue) + "%")
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.fs(11)
                        font.weight: Font.Bold
                        color: (MediaService.muted || mediaVolSlider.inWarning) ? Theme.error : Theme.accent
                    }

                    Chip {
                        anchors.verticalCenter: parent.verticalCenter
                        label: "150%"
                        fontSize: 10
                        active: MediaService.playerBoostEnabled
                        danger: MediaService.playerBoostEnabled
                        chipHeight: 22
                        padX: 6
                        onClicked: MediaService.togglePlayerBoost()
                    }
                }
            }
        }

        // === ON-DEMAND SYNCHRONIZED LYRICS PANEL (LRCLIB + disk cache) ===
        Card {
            id: lyricsCard
            visible: root.showLyrics
            width: parent.width
            height: Math.max(180, Math.round(root.panelHeight - 28 - headerRow.height - tabsRow.height - nowCard.implicitHeight - 30))
            padX: 12
            padY: 10

            Column {
                anchors.fill: parent
                spacing: 8

                // Lyrics status header
                Item {
                    width: parent.width
                    height: 24

                    Row {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6

                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "󰲸"
                            size: 13
                            color: Theme.accent
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: LyricsService.status === "found"
                                ? (LyricsService.synced ? "SYNCED LYRICS" : "PLAIN LYRICS")
                                : "LYRICS"
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: Theme.accent
                        }
                    }

                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4

                        Chip {
                            icon: "󰑐"
                            label: "Refresh"
                            chipHeight: 22
                            padX: 7
                            iconSize: 11
                            fontSize: 10
                            onClicked: LyricsService.retry()
                        }

                        Chip {
                            icon: "󰅖"
                            chipHeight: 22
                            padX: 6
                            iconSize: 11
                            onClicked: root.showLyrics = false
                        }
                    }
                }

                // State placeholder (idle / loading / instrumental / none / offline)
                Item {
                    visible: LyricsService.status !== "found"
                    width: parent.width
                    height: Math.max(100, parent.height - 34)

                    Column {
                        anchors.centerIn: parent
                        spacing: 8

                        Icon {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: LyricsService.status === "loading" ? "󰑐"
                                : (LyricsService.status === "instrumental" ? "󰎇"
                                : (LyricsService.status === "offline" ? "󰖪" : "󰲸"))
                            size: 28
                            color: Theme.inkMuted
                        }

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: LyricsService.status === "loading" ? "Loading lyrics from LRCLIB..."
                                : (LyricsService.status === "instrumental" ? "Instrumental track"
                                : (LyricsService.status === "offline" ? "Offline — could not reach LRCLIB"
                                : (LyricsService.status === "idle" ? "Play a track to load lyrics" : "No matching lyrics found")))
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                            color: Theme.subtext
                        }

                        Chip {
                            visible: LyricsService.status === "offline" || LyricsService.status === "none"
                            anchors.horizontalCenter: parent.horizontalCenter
                            icon: "󰑐"
                            label: "Try Again"
                            chipHeight: 26
                            padX: 10
                            fontSize: 11
                            onClicked: LyricsService.retry()
                        }
                    }
                }

                // Scrollable synced / plain lyrics list with 10% top/bottom alpha fade mask & active glow
                Item {
                    id: lyricsViewport
                    visible: LyricsService.status === "found"
                    width: parent.width
                    height: Math.max(100, parent.height - 34)

                    Rectangle {
                        id: lyricsFadeMask
                        anchors.fill: parent
                        visible: false
                        layer.enabled: true
                        gradient: Gradient {
                            orientation: Gradient.Vertical
                            GradientStop { position: 0.0;  color: Qt.rgba(0, 0, 0, 0) }
                            GradientStop { position: 0.10; color: Qt.rgba(0, 0, 0, 1) }
                            GradientStop { position: 0.90; color: Qt.rgba(0, 0, 0, 1) }
                            GradientStop { position: 1.0;  color: Qt.rgba(0, 0, 0, 0) }
                        }
                    }

                    ListView {
                        id: lyricsList
                        anchors.fill: parent
                        topMargin: Math.round(height * 0.08)
                        bottomMargin: Math.round(height * 0.08)
                        clip: true
                        spacing: 6
                        boundsBehavior: Flickable.StopAtBounds
                        model: LyricsService.lines
                        preferredHighlightBegin: Math.round(height * 0.36)
                        preferredHighlightEnd: Math.round(height * 0.56)
                        highlightRangeMode: LyricsService.synced ? ListView.ApplyRange : ListView.NoHighlightRange
                        highlightMoveDuration: Theme.animNormal
                        currentIndex: LyricsService.synced ? Math.max(0, LyricsService.currentIndex) : -1

                        layer.enabled: root.open && root.showLyrics && LyricsService.status === "found"
                        layer.effect: MultiEffect {
                            maskEnabled: true
                            maskSource: lyricsFadeMask
                            maskThresholdMin: 0.5
                            maskSpreadAtMin: 1.0
                        }

                        delegate: Rectangle {
                            id: lyricRow
                            required property var modelData
                            required property int index

                            readonly property bool isCurrent: LyricsService.synced && index === LyricsService.currentIndex
                            readonly property bool isPast: LyricsService.synced && LyricsService.currentIndex >= 0 && index < LyricsService.currentIndex

                            width: ListView.view.width
                            height: lyricTxt.implicitHeight + 10
                            radius: Theme.radiusSm
                            color: isCurrent ? Theme.accentTint
                                 : (lyricMa.containsMouse && LyricsService.synced ? Theme.bgHover : "transparent")

                            Behavior on color {
                                ColorAnimation { duration: root.reducedMotion ? 0 : 150 }
                            }

                            Text {
                                id: lyricTxt
                                property real glowScale: (lyricRow.isCurrent && !root.reducedMotion) ? 1.0 : 0.0

                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                text: modelData.text || ""
                                wrapMode: Text.WordWrap
                                font.family: Theme.fontSans
                                font.pixelSize: lyricRow.isCurrent ? 14 : 12
                                font.weight: lyricRow.isCurrent ? Font.Bold : Font.Medium
                                color: lyricRow.isCurrent ? Theme.accent
                                     : (lyricRow.isPast ? Theme.inkFaint : Theme.text)

                                Behavior on color {
                                    ColorAnimation { duration: root.reducedMotion ? 0 : 160 }
                                }
                                Behavior on glowScale {
                                    NumberAnimation {
                                        duration: root.reducedMotion ? 0 : Theme.animNormal
                                        easing.type: Easing.OutCubic
                                    }
                                }

                                layer.enabled: lyricTxt.glowScale > 0.01 && root.open && root.showLyrics && !root.reducedMotion
                                layer.effect: MultiEffect {
                                    shadowEnabled: true
                                    shadowColor: Theme.accent
                                    shadowOpacity: 0.48 * lyricTxt.glowScale
                                    shadowBlur: 0.55 * lyricTxt.glowScale
                                    shadowHorizontalOffset: 0
                                    shadowVerticalOffset: 0
                                }
                            }

                            MouseArea {
                                id: lyricMa
                                anchors.fill: parent
                                hoverEnabled: LyricsService.synced && MediaService.canSeek
                                cursorShape: (LyricsService.synced && MediaService.canSeek) ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: {
                                    if (LyricsService.synced && MediaService.canSeek)
                                        LyricsService.seekToLine(lyricRow.index);
                                }
                            }
                        }
                    }
                }
            }
        }

        // === MY MUSIC TAB (YouTube Search + Multi-Playlist Selector + Full Native ListView) ===
        Column {
            id: musicTabCol
            property bool addPlaylistOpen: false

            visible: root.activeTab === "music" && !root.showLyrics
            width: parent.width
            height: Math.max(200, Math.round(root.panelHeight - 28 - headerRow.height - tabsRow.height - nowCard.implicitHeight - 30))
            spacing: 7

            // YouTube Search bar
            Row {
                id: ytSearchRow
                width: parent.width
                spacing: 6

                Rectangle {
                    width: parent.width - 78
                    height: 30
                    radius: Theme.radiusPill
                    color: Theme.alpha(Theme.surfaceLow, 0.90)
                    border.width: 1
                    border.color: ytInput.activeFocus ? Theme.accent : Theme.borderSoft

                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 8
                        spacing: 6

                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "󰍉"
                            size: 13
                            color: Theme.subtext
                        }

                        TextInput {
                            id: ytInput
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 24
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            color: Theme.text
                            selectionColor: Theme.accent
                            selectedTextColor: Theme.fgAccent
                            clip: true
                            onAccepted: MediaService.searchYouTube(ytInput.text)

                            Text {
                                visible: ytInput.text === ""
                                text: "Search YouTube Music..."
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                color: Theme.subtext
                            }
                        }
                    }
                }

                Chip {
                    icon: MediaService.busy ? "󰑐" : "󰍉"
                    label: "Go"
                    chipHeight: 30
                    padX: 10
                    onClicked: MediaService.searchYouTube(ytInput.text)
                }
            }

            // Multi-Playlist Selector Strip (scrollable chips + Discover + Add URL/ID)
            Item {
                id: playlistStrip
                width: parent.width
                height: 26

                ListView {
                    id: playlistChips
                    anchors.left: parent.left
                    anchors.right: plToolsRow.left
                    anchors.rightMargin: 10
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    orientation: ListView.Horizontal
                    spacing: 6
                    rightMargin: 4
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    model: MediaService.playlists

                    Component.onCompleted: Qt.callLater(root.scrollToActivePlaylist)

                    delegate: Rectangle {
                        id: plChip
                        required property var modelData
                        readonly property bool isCurrent: modelData.id === MediaService.activePlaylistId
                        readonly property bool removable: !!modelData.manual && !modelData.builtin
                        readonly property string countSuffix: (modelData.count || 0) > 0 ? (" (" + modelData.count + ")") : ""

                        height: 26
                        implicitWidth: Math.round(plChipRow.implicitWidth) + 18
                        width: implicitWidth
                        radius: Theme.radiusPill
                        color: plChip.isCurrent
                            ? Theme.accent
                            : (plChipMa.containsMouse ? Theme.bgHover : Theme.alpha(Theme.surfaceHighest, 0.55))
                        border.width: 1
                        border.color: plChip.isCurrent
                            ? Theme.accent
                            : (plChipMa.containsMouse ? Theme.accentBorder : Theme.borderSoft)

                        Row {
                            id: plChipRow
                            anchors.centerIn: parent
                            spacing: 5

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: (plChip.modelData.title || plChip.modelData.id) + plChip.countSuffix
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: plChip.isCurrent ? Font.Bold : Font.Medium
                                color: plChip.isCurrent ? Theme.fgAccent : Theme.text
                                elide: Text.ElideRight
                                width: Math.min(Math.ceil(implicitWidth), 210)
                            }

                            Icon {
                                visible: plChip.removable && (plChip.isCurrent || plChipMa.containsMouse || plRmMa.containsMouse)
                                anchors.verticalCenter: parent.verticalCenter
                                text: "󰅖"
                                size: 11
                                color: plRmMa.containsMouse
                                    ? Theme.error
                                    : (plChip.isCurrent ? Theme.fgAccent : Theme.subtext)
                                z: 3

                                MouseArea {
                                    id: plRmMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: MediaService.removePlaylist(plChip.modelData.id)
                                }
                            }
                        }

                        MouseArea {
                            id: plChipMa
                            anchors.fill: parent
                            anchors.rightMargin: plChip.removable ? 18 : 0
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            cursorShape: Qt.PointingHandCursor
                            onClicked: (mouse) => {
                                if (mouse.button === Qt.RightButton && plChip.removable)
                                    MediaService.removePlaylist(plChip.modelData.id);
                                else
                                    MediaService.selectPlaylist(plChip.modelData.id);
                            }
                        }
                    }
                }

                // Soft horizontal edge fades when playlists extend past left/right clip bounds (zero idle CPU, click-through)
                Rectangle {
                    id: plFadeLeft
                    anchors.left: playlistChips.left
                    anchors.top: playlistChips.top
                    anchors.bottom: playlistChips.bottom
                    width: 24
                    z: 5
                    enabled: false
                    visible: playlistChips.contentX > 2
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: Theme.alpha(Theme.bgSolid, 0.96) }
                        GradientStop { position: 0.55; color: Theme.alpha(Theme.bgSolid, 0.65) }
                        GradientStop { position: 1.0; color: Theme.alpha(Theme.bgSolid, 0.0) }
                    }
                }

                Rectangle {
                    id: plFadeRight
                    anchors.right: playlistChips.right
                    anchors.top: playlistChips.top
                    anchors.bottom: playlistChips.bottom
                    width: 24
                    z: 5
                    enabled: false
                    visible: (playlistChips.contentX + playlistChips.width) < (playlistChips.contentWidth - 2)
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: Theme.alpha(Theme.bgSolid, 0.0) }
                        GradientStop { position: 0.45; color: Theme.alpha(Theme.bgSolid, 0.65) }
                        GradientStop { position: 1.0; color: Theme.alpha(Theme.bgSolid, 0.96) }
                    }
                }

                Row {
                    id: plToolsRow
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4

                    Chip {
                        icon: "󰇧"
                        chipHeight: 26
                        padX: 7
                        iconSize: 12
                        onClicked: MediaService.discoverPlaylists()
                    }

                    Chip {
                        icon: musicTabCol.addPlaylistOpen ? "󰅖" : "󰐕"
                        active: musicTabCol.addPlaylistOpen
                        chipHeight: 26
                        padX: 7
                        iconSize: 12
                        onClicked: {
                            musicTabCol.addPlaylistOpen = !musicTabCol.addPlaylistOpen;
                            if (musicTabCol.addPlaylistOpen)
                                Qt.callLater(() => addPlInput.forceActiveFocus());
                        }
                    }
                }
            }

            // Inline manual Add Playlist URL/ID bar (toggled by "+")
            Row {
                id: addPlRow
                visible: musicTabCol.addPlaylistOpen
                width: parent.width
                spacing: 6

                Rectangle {
                    width: parent.width - 66
                    height: 28
                    radius: Theme.radiusPill
                    color: Theme.alpha(Theme.surfaceLow, 0.90)
                    border.width: 1
                    border.color: addPlInput.activeFocus ? Theme.accent : Theme.borderSoft

                    TextInput {
                        id: addPlInput
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        verticalAlignment: Text.AlignVCenter
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        color: Theme.text
                        selectionColor: Theme.accent
                        selectedTextColor: Theme.fgAccent
                        clip: true
                        onAccepted: {
                            const val = addPlInput.text.trim();
                            if (val !== "") {
                                MediaService.addPlaylist(val);
                                addPlInput.text = "";
                                musicTabCol.addPlaylistOpen = false;
                            }
                        }

                        Text {
                            visible: addPlInput.text === ""
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Paste playlist URL or ID (PL..., VL..., RDCLAK...)"
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            color: Theme.subtext
                            elide: Text.ElideRight
                            width: parent.width
                        }
                    }
                }

                Chip {
                    icon: "󰐕"
                    label: "Add"
                    active: true
                    chipHeight: 28
                    padX: 9
                    fontSize: 11
                    onClicked: {
                        const val = addPlInput.text.trim();
                        if (val !== "") {
                            MediaService.addPlaylist(val);
                            addPlInput.text = "";
                            musicTabCol.addPlaylistOpen = false;
                        }
                    }
                }
            }

            // Action row + Recap Sync (YT History) toggle
            Row {
                id: musicActionRow
                width: parent.width
                spacing: 5

                Chip {
                    icon: "󰐊"
                    label: "Play All"
                    chipHeight: 26
                    padX: 8
                    fontSize: 11
                    onClicked: MediaService.playAll()
                }

                Chip {
                    icon: "󰒝"
                    label: "Shuffle"
                    active: MediaService.shuffleOn
                    chipHeight: 26
                    padX: 8
                    fontSize: 11
                    onClicked: MediaService.shuffle()
                }

                Chip {
                    icon: "󰑐"
                    label: MediaService.syncing ? "Syncing" : "Sync"
                    active: MediaService.syncing
                    enabled: !MediaService.syncing
                    chipHeight: 26
                    padX: 8
                    fontSize: 11
                    onClicked: MediaService.syncCurrentPlaylist()
                }

                Chip {
                    icon: "󰋚"
                    label: "YT History"
                    active: Prefs.musicRecapSync
                    chipHeight: 26
                    padX: 8
                    fontSize: 11
                    onClicked: Prefs.set("musicRecapSync", !Prefs.musicRecapSync)
                }
            }

            // Inline local filter + subtle sync/history status
            Row {
                id: filterRow
                width: parent.width
                spacing: 6

                Rectangle {
                    width: (MediaService.currentTrackScrobbled || MediaService.scrobbling) ? (parent.width - historyBadge.width - 6) : parent.width
                    height: 26
                    radius: Theme.radiusPill
                    color: Theme.alpha(Theme.surfaceLow, 0.90)
                    border.width: 1
                    border.color: filterInput.activeFocus ? Theme.accent : Theme.borderSoft

                    TextInput {
                        id: filterInput
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        verticalAlignment: Text.AlignVCenter
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        color: Theme.text
                        selectionColor: Theme.accent
                        selectedTextColor: Theme.fgAccent
                        clip: true
                        text: MediaService.filterText
                        onTextChanged: MediaService.filterText = text

                        Text {
                            visible: filterInput.text === ""
                            anchors.verticalCenter: parent.verticalCenter
                            text: MediaService.busy && MediaService.statusMsg !== ""
                                ? MediaService.statusMsg
                                : ("Filter " + (MediaService.activePlaylist ? MediaService.activePlaylist.title : "Library") + " (" + MediaService.libraryCount + ")...")
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            color: MediaService.busy ? Theme.accent : Theme.subtext
                            elide: Text.ElideRight
                            width: parent.width
                        }
                    }
                }

                Rectangle {
                    id: historyBadge
                    visible: MediaService.currentTrackScrobbled || MediaService.scrobbling
                    anchors.verticalCenter: parent.verticalCenter
                    height: 26
                    width: Math.round(historyBadgeRow.implicitWidth) + 14
                    radius: Theme.radiusPill
                    color: MediaService.currentTrackScrobbled
                        ? Theme.alpha(Theme.success, 0.16)
                        : Theme.accentTint
                    border.width: 1
                    border.color: MediaService.currentTrackScrobbled ? Theme.success : Theme.accentBorder

                    Row {
                        id: historyBadgeRow
                        anchors.centerIn: parent
                        spacing: 4

                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            text: MediaService.currentTrackScrobbled ? "󰄬" : "󰑐"
                            size: 11
                            color: MediaService.currentTrackScrobbled ? Theme.success : Theme.accent
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: MediaService.currentTrackScrobbled ? "Logged" : "Logging"
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: MediaService.currentTrackScrobbled ? Theme.success : Theme.accent
                        }
                    }
                }
            }

            // Compact error banner when Sync / Discover / Search fails (replaces infinite spinner)
            Rectangle {
                id: errorBanner
                visible: MediaService.errorMsg !== ""
                width: parent.width
                height: 28
                radius: Theme.radiusSm
                color: Theme.alpha(Theme.error, 0.16)
                border.width: 1
                border.color: Theme.alpha(Theme.error, 0.55)

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 9
                    anchors.rightMargin: 6
                    spacing: 6

                    Icon {
                        Layout.alignment: Qt.AlignVCenter
                        text: "󰀨"
                        size: 13
                        color: Theme.error
                    }

                    Text {
                        Layout.alignment: Qt.AlignVCenter
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: MediaService.errorMsg
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                        color: Theme.text
                        elide: Text.ElideRight
                    }

                    Icon {
                        Layout.alignment: Qt.AlignVCenter
                        text: "󰅖"
                        size: 12
                        color: Theme.subtext

                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -4
                            cursorShape: Qt.PointingHandCursor
                            onClicked: MediaService.clearError()
                        }
                    }
                }
            }

            // Search results strip (only visible when search results exist)
            Card {
                id: searchCard
                visible: MediaService.searchResults.length > 0
                width: parent.width
                padX: 8
                padY: 6

                Column {
                    width: parent.width
                    spacing: 4

                    Row {
                        width: parent.width
                        spacing: 6

                        Text {
                            text: "SEARCH RESULTS (" + MediaService.searchResults.length + ")"
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: Theme.accent
                        }

                        Item {
                            width: Math.max(8, parent.width - 170)
                            height: 1
                        }

                        Chip {
                            label: "Clear"
                            fontSize: 10
                            chipHeight: 20
                            padX: 7
                            onClicked: {
                                ytInput.text = "";
                                MediaService.searchYouTube("");
                            }
                        }
                    }

                    ListView {
                        width: parent.width
                        height: Math.min(114, MediaService.searchResults.length * 38)
                        clip: true
                        spacing: 3
                        model: MediaService.searchResults

                        delegate: Rectangle {
                            required property var modelData
                            width: ListView.view.width
                            height: 34
                            radius: Theme.radiusSm
                            color: srMa.containsMouse ? Theme.bgHover : "transparent"

                            Row {
                                anchors.fill: parent
                                anchors.leftMargin: 6
                                anchors.rightMargin: 4
                                spacing: 7

                                RoundedArt {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 26
                                    height: 26
                                    radius: 5
                                    cacheImage: false
                                    maxSourceWidth: 64
                                    maxSourceHeight: 64
                                    source: MediaService.artUri(modelData.art || "")
                                    fallbackSource: modelData.fallback_art || MediaService.ytFallbackArt(modelData.id)
                                    iconSize: 11
                                }

                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - 96
                                    spacing: 0

                                    Text {
                                        width: parent.width
                                        text: modelData.title || "Untitled"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                        color: Theme.text
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        width: parent.width
                                        text: modelData.artist || "YouTube"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        color: Theme.subtext
                                        elide: Text.ElideRight
                                    }
                                }

                                Chip {
                                    anchors.verticalCenter: parent.verticalCenter
                                    icon: "󰐕"
                                    chipHeight: 22
                                    padX: 6
                                    onClicked: MediaService.queueTrack(modelData.id)
                                }

                                Chip {
                                    anchors.verticalCenter: parent.verticalCenter
                                    icon: modelData.fav ? "󰋑" : "󰋕"
                                    active: !!modelData.fav
                                    chipHeight: 22
                                    padX: 6
                                    onClicked: MediaService.toggleFav(modelData.id)
                                }
                            }

                            MouseArea {
                                id: srMa
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                anchors.right: parent.right
                                anchors.rightMargin: 64
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: MediaService.playFrom("search", modelData.id)
                            }
                        }
                    }
                }
            }

            // Pinned active track bar with ◎ focus button (symmetrical right-aligned RowLayout)
            Rectangle {
                id: activeBar
                visible: MediaService.activeIndexInFiltered() >= 0
                width: parent.width
                height: 30
                radius: Theme.radiusSm
                color: Theme.accentTint
                border.width: 1
                border.color: Theme.accentBorder

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 5
                    spacing: 7

                    Icon {
                        Layout.alignment: Qt.AlignVCenter
                        text: MediaService.buffering ? "󰑐" : "󰎈"
                        size: 12
                        color: Theme.accent
                    }

                    Text {
                        Layout.alignment: Qt.AlignVCenter
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: (MediaService.activeIndexInFiltered() + 1) + "/" + MediaService.filteredLibrary.length + " · " + (MediaService.resolvedActiveTrack ? MediaService.resolvedActiveTrack.title : MediaService.title)
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                        color: Theme.text
                        elide: Text.ElideRight
                        maximumLineCount: 1
                    }

                    Chip {
                        Layout.alignment: Qt.AlignVCenter
                        Layout.preferredWidth: implicitWidth
                        label: "◎"
                        fontSize: 12
                        active: true
                        chipHeight: 22
                        padX: 8
                        onClicked: root.focusActiveTrack()
                    }
                }
            }

            // FULL NATIVE QML LISTVIEW (up to 2000 tracks, lean cacheBuffer, NEVER resets scroll on click)
            ListView {
                id: libraryList
                property real savedScrollY: 0
                width: parent.width
                height: Math.max(100, parent.height
                    - ytSearchRow.height - 7
                    - playlistStrip.height - 7
                    - (addPlRow.visible ? addPlRow.height + 7 : 0)
                    - musicActionRow.height - 7
                    - filterRow.height - 7
                    - (errorBanner.visible ? errorBanner.height + 7 : 0)
                    - (searchCard.visible ? searchCard.height + 7 : 0)
                    - (activeBar.visible ? activeBar.height + 7 : 0))
                clip: true
                spacing: 3
                cacheBuffer: 240
                boundsBehavior: Flickable.StopAtBounds
                model: MediaService.filteredLibrary

                onContentYChanged: {
                    if (contentY > 0 || moving)
                        savedScrollY = contentY;
                }
                onModelChanged: {
                    const targetY = savedScrollY;
                    if (targetY > 0) {
                        Qt.callLater(() => {
                            const maxY = Math.max(0, libraryList.contentHeight - libraryList.height);
                            libraryList.contentY = Math.min(targetY, maxY);
                        });
                    }
                }

                delegate: Rectangle {
                    required property var modelData
                    required property int index

                    readonly property string currentTid: MediaService.trackId || (MediaService.activeTrack ? (MediaService.activeTrack.id || "") : "")
                    readonly property bool isCurrent: modelData.id === currentTid
                    readonly property bool isKbFocused: root.kbNavActive && root.activeTab === "music" && !root.showLyrics && index === root.libFocusedIdx

                    width: ListView.view.width
                    height: 40
                    radius: Theme.radiusSm
                    color: isKbFocused
                        ? Theme.bgHover
                        : (isCurrent ? Theme.accentTint : (rowMa.containsMouse ? Theme.bgHover : Theme.alpha(Theme.surfaceHigh, 0.36)))
                    border.width: isKbFocused ? 2 : (isCurrent ? 1 : 0)
                    border.color: isKbFocused ? Theme.accent : Theme.accentBorder

                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: 6
                        anchors.rightMargin: 6
                        spacing: 7

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 22
                            horizontalAlignment: Text.AlignRight
                            text: isCurrent ? "󰐊" : String(index + 1)
                            font.family: isCurrent ? Theme.iconFont : Theme.fontFamily
                            font.pixelSize: 11
                            font.weight: isCurrent ? Font.Bold : Font.Normal
                            color: isCurrent ? Theme.accent : Theme.subtext
                        }

                        RoundedArt {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 28
                            height: 28
                            radius: 5
                            cacheImage: false
                            maxSourceWidth: 64
                            maxSourceHeight: 64
                            source: MediaService.artUri(modelData.art || "")
                            fallbackSource: modelData.fallback_art || MediaService.ytFallbackArt(modelData.id)
                            iconSize: 11
                        }

                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 126
                            spacing: 1

                            Text {
                                width: parent.width
                                text: modelData.title || "Untitled"
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                font.weight: isCurrent ? Font.Bold : Font.Medium
                                color: isCurrent ? Theme.accent : Theme.text
                                elide: Text.ElideRight
                            }

                            Text {
                                width: parent.width
                                text: modelData.artist || "YouTube Music"
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                color: Theme.subtext
                                elide: Text.ElideRight
                            }
                        }

                        Chip {
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "󰐕"
                            chipHeight: 22
                            padX: 6
                            onClicked: MediaService.queueTrack(modelData.id)
                        }

                        Chip {
                            anchors.verticalCenter: parent.verticalCenter
                            icon: modelData.fav ? "󰋑" : "󰋕"
                            active: !!modelData.fav
                            chipHeight: 22
                            padX: 6
                            onClicked: MediaService.toggleFav(modelData.id)
                        }
                    }

                    MouseArea {
                        id: rowMa
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.right: parent.right
                        anchors.rightMargin: 64
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: MediaService.playFrom("library", modelData.id)
                    }
                }
            }
        }
    }
}
