import QtQuick
import ".."
import "../ui"
import "../services"

// Music Player & My Music (mpv + yt-dlp library) popup.
// Features:
// - 2 separate clear bars: Progress (MM:SS / MM:SS) with smooth seek + Volume (XX%) respecting 150% Boost
// - Native QML ListView rendering the full 150+ track library WITHOUT resetting scroll on click
// - Inline YouTube search, local instant filter, Play All / Shuffle / Sync Liked, queue & favorites
PopupSurface {
    id: root

    property string activeTab: "music"   // "player" | "music"

    align: "right"
    panelWidth: 420
    panelHeight: 620
    layerNamespace: "arzon-qs-media"

    onOpenChanged: MediaService.panelOpen = root.open

    function focusActiveTrack() {
        const idx = MediaService.activeIndexInFiltered();
        if (idx >= 0)
            libraryList.positionViewAtIndex(idx, ListView.Center);
    }

    Column {
        anchors.fill: parent
        spacing: 10

        // Header + Player switcher
        Row {
            width: parent.width
            height: 28
            spacing: 8

            Icon {
                anchors.verticalCenter: parent.verticalCenter
                text: "󰎈"
                size: 16
                color: Theme.accent
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "My Music"
                font.family: Theme.fontFamily
                font.pixelSize: 15
                font.weight: Font.Bold
                color: Theme.text
            }

            Item {
                width: Math.max(8, parent.width - 235)
                height: 1
            }

            Chip {
                visible: MediaService.hasPlayer
                anchors.verticalCenter: parent.verticalCenter
                icon: MediaService.playerCount > 1 ? "󰓦" : "󰐊"
                label: MediaService.playerLabel
                chipHeight: 24
                padX: 8
                fontSize: 11
                onClicked: {
                    if (MediaService.playerCount > 1)
                        MediaService.nextPlayer();
                }
            }
        }

        // Mode tabs: Player | My Music
        Tabs {
            width: parent.width
            currentId: root.activeTab
            tabs: [
                { id: "player", label: "Player",   icon: "󰐊" },
                { id: "music",  label: "My Music", icon: "󰲸" }
            ]
            onSelected: (tid) => root.activeTab = tid
        }

        // === NOW PLAYING CARD + 2 SEPARATE BARS (Progress + Volume) ===
        Card {
            id: nowCard
            width: parent.width
            padX: 12
            padY: 11

            Column {
                width: parent.width
                spacing: 10

                // Cover + metadata + transport controls
                Row {
                    width: parent.width
                    spacing: 11

                    RoundedArt {
                        width: root.activeTab === "player" ? 72 : 52
                        height: root.activeTab === "player" ? 72 : 52
                        source: MediaService.art
                        iconSize: root.activeTab === "player" ? 26 : 18
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - (root.activeTab === "player" ? 84 : 172)
                        spacing: 3

                        Text {
                            width: parent.width
                            text: MediaService.hasPlayer ? MediaService.title : "Nothing playing"
                            font.family: Theme.fontFamily
                            font.pixelSize: root.activeTab === "player" ? 14 : 13
                            font.weight: Font.Bold
                            color: Theme.text
                            elide: Text.ElideRight
                        }

                        Text {
                            width: parent.width
                            text: MediaService.artist !== "" ? MediaService.artist : (MediaService.hasPlayer ? MediaService.playerLabel : "Pick a track below")
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            color: Theme.subtext
                            elide: Text.ElideRight
                        }

                        // Transport controls inside column on Player tab
                        Row {
                            visible: root.activeTab === "player"
                            topPadding: 4
                            spacing: 6

                            Chip {
                                icon: "󰒮"
                                chipHeight: 30
                                padX: 10
                                onClicked: MediaService.prev()
                            }

                            Chip {
                                icon: MediaService.playing ? "󰏤" : "󰐊"
                                active: MediaService.playing
                                chipHeight: 30
                                padX: 14
                                onClicked: MediaService.playPause()
                            }

                            Chip {
                                icon: "󰒭"
                                chipHeight: 30
                                padX: 10
                                onClicked: MediaService.next()
                            }
                        }
                    }

                    // Compact transport buttons on My Music tab
                    Row {
                        visible: root.activeTab === "music"
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4

                        Chip {
                            icon: "󰒮"
                            chipHeight: 28
                            padX: 7
                            onClicked: MediaService.prev()
                        }

                        Chip {
                            icon: MediaService.playing ? "󰏤" : "󰐊"
                            active: MediaService.playing
                            chipHeight: 28
                            padX: 8
                            onClicked: MediaService.playPause()
                        }

                        Chip {
                            icon: "󰒭"
                            chipHeight: 28
                            padX: 7
                            onClicked: MediaService.next()
                        }
                    }
                }

                // BAR 1: Music Progress (MM:SS / MM:SS)
                Row {
                    width: parent.width
                    spacing: 8

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 36
                        text: MediaService.formatTime(seekSlider.effectiveValue)
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        color: Theme.subtext
                    }

                    Slider {
                        id: seekSlider
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 88
                        from: 0
                        to: Math.max(1, MediaService.duration)
                        stepSize: 1
                        value: Math.min(Math.max(1, MediaService.duration), MediaService.position)
                        enabled: MediaService.canSeek
                        onDraggingChanged: MediaService.seeking = dragging
                        onCommitted: (v) => MediaService.seek(v)
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 36
                        horizontalAlignment: Text.AlignRight
                        text: MediaService.durStr
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        color: Theme.subtext
                    }
                }

                // BAR 2: Dedicated Player Audio Volume (XX%, Boost-aware 100%/150%)
                Row {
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
                        to: AudioService.maxVolumePct
                        stepSize: 1
                        value: Math.min(AudioService.maxVolumePct, MediaService.volumePct)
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
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        color: (MediaService.muted || mediaVolSlider.inWarning) ? Theme.error : Theme.accent
                    }

                    Chip {
                        anchors.verticalCenter: parent.verticalCenter
                        label: "150%"
                        fontSize: 10
                        active: AudioService.boostEnabled
                        danger: AudioService.boostEnabled
                        chipHeight: 22
                        padX: 6
                        onClicked: AudioService.toggleBoost()
                    }
                }
            }
        }

        // === PLAYER TAB EXTRAS ===
        Card {
            visible: root.activeTab === "player"
            width: parent.width
            padX: 12
            padY: 12

            Column {
                width: parent.width
                spacing: 8

                Text {
                    text: "QUICK ACTIONS"
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    color: Theme.subtext
                }

                Row {
                    spacing: 6

                    Chip {
                        icon: "󰐊"
                        label: "Play All"
                        onClicked: MediaService.playAll()
                    }

                    Chip {
                        icon: "󰒝"
                        label: "Shuffle"
                        active: MediaService.shuffleOn
                        onClicked: MediaService.shuffle()
                    }

                    Chip {
                        icon: "󰲸"
                        label: "Library (" + MediaService.libraryCount + ")"
                        onClicked: root.activeTab = "music"
                    }
                }

                Text {
                    visible: MediaService.statusMsg !== ""
                    width: parent.width
                    text: MediaService.statusMsg
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    color: Theme.subtext
                    elide: Text.ElideRight
                }
            }
        }

        // === MY MUSIC TAB (YouTube Search + Full Native ListView) ===
        Column {
            visible: root.activeTab === "music"
            width: parent.width
            height: parent.height - nowCard.height - 92
            spacing: 8

            // YouTube Search bar
            Row {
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

            // Action row + local filter
            Row {
                width: parent.width
                spacing: 6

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
                    label: "Sync"
                    chipHeight: 26
                    padX: 8
                    fontSize: 11
                    onClicked: MediaService.syncLiked()
                }

                // Inline filter input
                Rectangle {
                    width: Math.max(80, parent.width - 244)
                    height: 26
                    radius: Theme.radiusPill
                    color: Theme.alpha(Theme.surfaceLow, 0.90)
                    border.width: 1
                    border.color: filterInput.activeFocus ? Theme.accent : Theme.borderSoft

                    TextInput {
                        id: filterInput
                        anchors.fill: parent
                        anchors.leftMargin: 9
                        anchors.rightMargin: 9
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
                            text: "Filter (" + MediaService.libraryCount + ")..."
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            color: Theme.subtext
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
                                    source: MediaService.artUri(modelData.art || "")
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
                                    icon: "󰋑"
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

            // Pinned active track bar with ◎ focus button (centers ListView on playing track)
            Rectangle {
                id: activeBar
                visible: MediaService.activeIndexInFiltered() >= 0
                width: parent.width
                height: 30
                radius: Theme.radiusSm
                color: Theme.accentTint
                border.width: 1
                border.color: Theme.accentBorder

                Row {
                    anchors.fill: parent
                    anchors.leftMargin: 9
                    anchors.rightMargin: 6
                    spacing: 6

                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "󰎈"
                        size: 12
                        color: Theme.accent
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 78
                        text: (MediaService.activeIndexInFiltered() + 1) + "/" + MediaService.filteredLibrary.length + " · " + (MediaService.activeTrack ? MediaService.activeTrack.title : MediaService.title)
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                        color: Theme.text
                        elide: Text.ElideRight
                    }

                    Chip {
                        anchors.verticalCenter: parent.verticalCenter
                        label: "◎"
                        fontSize: 12
                        active: true
                        chipHeight: 22
                        padX: 8
                        onClicked: root.focusActiveTrack()
                    }
                }
            }

            // FULL NATIVE QML LISTVIEW (all 150+ tracks, NEVER resets scroll when clicking a track!)
            ListView {
                id: libraryList
                property real savedScrollY: 0
                width: parent.width
                height: Math.max(120, parent.height - (searchCard.visible ? searchCard.height + 8 : 0) - (activeBar.visible ? 38 : 0) - 72)
                clip: true
                spacing: 3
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

                    width: ListView.view.width
                    height: 40
                    radius: Theme.radiusSm
                    color: isCurrent ? Theme.accentTint : (rowMa.containsMouse ? Theme.bgHover : Theme.alpha(Theme.surfaceHigh, 0.36))
                    border.width: isCurrent ? 1 : 0
                    border.color: Theme.accentBorder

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
                            source: MediaService.artUri(modelData.art || "")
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
