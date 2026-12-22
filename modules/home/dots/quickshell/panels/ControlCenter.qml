import QtQuick
import ".."
import "../ui"
import "../services"

// Hybrid Lucid + Arzon Control Center:
// 1) Clean Volume slider (with 150% Boost toggle)
// 2) Clean Brightness slider (DDC/CI)
// 3) Compact Media card (mpv/MPRIS)
// 4) 4 Circular Hardware Gauges (CPU, RAM, Disk, GPU/Temp — desktop PC, no battery)
// 5) Quick tiles & subpages: Huion Drawing Mode, Night Light, Bluetooth, Screen Record, DND, Network, Picker, Clipboard.
PopupSurface {
    id: root

    property string page: "main"   // "main" | "huion" | "bluetooth"

    signal openAudioMixer()
    signal openMediaPlayer()
    signal openPowerMenu()

    align: "right"
    panelWidth: 400
    panelHeight: 620
    layerNamespace: "arzon-qs-cc"

    onOpenChanged: {
        HardwareService.ccOpen = root.open;
        HardwareService.btOpen = root.open && (root.page === "bluetooth");
        AudioService.mixerActive = root.open;
        MediaService.panelOpen = root.open;
        if (!root.open)
            root.page = "main";
    }

    onPageChanged: {
        HardwareService.btOpen = root.open && (root.page === "bluetooth");
    }

    // Helper component for 2-column quick action tiles
    component QuickTile: Rectangle {
        id: tile
        property string icon: ""
        property string title: ""
        property string subtitle: ""
        property bool active: false
        property bool danger: false
        property bool hasSubpage: false

        signal clicked()
        signal subpageClicked()

        height: 54
        radius: Theme.radius
        color: {
            if (tile.active)
                return tile.danger ? Theme.alpha(Theme.error, 0.24) : Theme.accentTint;
            return tileMa.containsMouse ? Theme.bgHover : Theme.bgTile;
        }
        border.width: 1
        border.color: {
            if (tile.active)
                return tile.danger ? Theme.error : Theme.accentBorder;
            return tileMa.containsMouse ? Theme.accentBorder : Theme.borderSoft;
        }

        Behavior on color {
            ColorAnimation { duration: 130 }
        }

        Row {
            anchors.fill: parent
            anchors.leftMargin: 11
            anchors.rightMargin: 8
            spacing: 9

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 30
                height: 30
                radius: 15
                color: tile.active ? (tile.danger ? Theme.error : Theme.accent) : Theme.alpha(Theme.surfaceHighest, 0.85)

                Icon {
                    anchors.centerIn: parent
                    text: tile.icon
                    size: 14
                    color: tile.active ? (tile.danger ? Theme.fgError : Theme.fgAccent) : Theme.accent
                }
            }

            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - (tile.hasSubpage ? 70 : 42)
                spacing: 1

                Text {
                    width: parent.width
                    text: tile.title
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    color: Theme.text
                    elide: Text.ElideRight
                }

                Text {
                    width: parent.width
                    text: tile.subtitle
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                    color: tile.active ? (tile.danger ? Theme.error : Theme.accent) : Theme.subtext
                    elide: Text.ElideRight
                }
            }

            Rectangle {
                visible: tile.hasSubpage
                anchors.verticalCenter: parent.verticalCenter
                width: 24
                height: 28
                radius: Theme.radiusSm
                color: subMa.containsMouse ? Theme.bgHover : "transparent"

                Icon {
                    anchors.centerIn: parent
                    text: "󰅂"
                    size: 14
                    color: Theme.subtext
                }

                MouseArea {
                    id: subMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: tile.subpageClicked()
                }
            }
        }

        MouseArea {
            id: tileMa
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.right: parent.right
            anchors.rightMargin: tile.hasSubpage ? 32 : 0
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: tile.clicked()
        }
    }

    // === MAIN PAGE ===
    Flickable {
        visible: root.page === "main"
        anchors.fill: parent
        contentWidth: width
        contentHeight: mainCol.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: mainCol
            width: parent.width
            spacing: 10

            // Header bar
            Row {
                width: parent.width
                height: 30
                spacing: 6

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "󰕮"
                    size: 16
                    color: Theme.accent
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Control Center"
                    font.family: Theme.fontFamily
                    font.pixelSize: 15
                    font.weight: Font.Bold
                    color: Theme.text
                }

                Item {
                    width: Math.max(8, parent.width - 270)
                    height: 1
                }

                Chip {
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "󰕾"
                    label: "Mixer"
                    chipHeight: 26
                    padX: 9
                    onClicked: root.openAudioMixer()
                }

                Chip {
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "⏻"
                    danger: true
                    chipHeight: 26
                    padX: 8
                    onClicked: root.openPowerMenu()
                }
            }

            // === BLOCK 1 & 2 (Lucid): Clean Volume & Brightness Sliders ===
            Card {
                width: parent.width
                padX: 12
                padY: 11

                Column {
                    width: parent.width
                    spacing: 10

                    // Block 1: Volume slider
                    Row {
                        width: parent.width
                        spacing: 8

                        Chip {
                            anchors.verticalCenter: parent.verticalCenter
                            icon: AudioService.masterMuted ? "󰝟" : (AudioService.masterVolumePct < 35 ? "󰕿" : (AudioService.masterVolumePct < 75 ? "󰖀" : "󰕾"))
                            active: AudioService.masterMuted
                            danger: AudioService.masterMuted
                            chipHeight: 26
                            padX: 7
                            onClicked: AudioService.toggleMasterMute()
                        }

                        Slider {
                            id: ccVolSlider
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 134
                            from: 0
                            to: AudioService.maxVolumePct
                            value: Math.min(AudioService.maxVolumePct, AudioService.masterVolumePct)
                            warningAbove: 100
                            onDraggingChanged: AudioService.dragging = dragging
                            onMoved: (v) => AudioService.setMasterPct(v)
                            onCommitted: (v) => AudioService.setMasterPct(v)
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 38
                            horizontalAlignment: Text.AlignRight
                            text: AudioService.masterMuted ? "MUTE" : (Math.round(ccVolSlider.effectiveValue) + "%")
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            color: (AudioService.masterMuted || ccVolSlider.inWarning) ? Theme.error : Theme.text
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

                    // Block 2: Brightness (DDC/CI) slider
                    Row {
                        width: parent.width
                        spacing: 8

                        Chip {
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "󰃠"
                            chipHeight: 26
                            padX: 7
                            onClicked: HardwareService.setBrightness(HardwareService.brightness >= 90 ? 50 : 100)
                        }

                        Slider {
                            id: ccBrightSlider
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 84
                            from: 5
                            to: 100
                            stepSize: 1
                            value: HardwareService.brightness
                            accentColor: Theme.secondary
                            onDraggingChanged: HardwareService.draggingBrightness = dragging
                            onMoved: (v) => HardwareService.setBrightness(v)
                            onCommitted: (v) => HardwareService.setBrightness(v)
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 38
                            horizontalAlignment: Text.AlignRight
                            text: Math.round(ccBrightSlider.effectiveValue) + "%"
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            color: Theme.text
                        }
                    }
                }
            }

            // === BLOCK 3 (Lucid): Compact Media Card ===
            Card {
                width: parent.width
                padX: 11
                padY: 10

                Row {
                    width: parent.width
                    spacing: 10

                    // Cover thumbnail
                    Rectangle {
                        width: 46
                        height: 46
                        radius: Theme.radiusSm
                        color: Theme.surfaceHigh
                        clip: true

                        Icon {
                            anchors.centerIn: parent
                            text: "󰎈"
                            size: 18
                            color: Theme.accent
                            visible: coverImg.status !== Image.Ready
                        }

                        Image {
                            id: coverImg
                            anchors.fill: parent
                            source: MediaService.art
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.openMediaPlayer()
                        }
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 156
                        spacing: 2

                        Text {
                            width: parent.width
                            text: MediaService.hasPlayer ? MediaService.title : "My Music"
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            font.weight: Font.Bold
                            color: Theme.text
                            elide: Text.ElideRight
                        }

                        Text {
                            width: parent.width
                            text: MediaService.hasPlayer ? (MediaService.artist || MediaService.playerLabel) : "Open player & library"
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            color: Theme.subtext
                            elide: Text.ElideRight
                        }

                        MouseArea {
                            width: parent.width
                            height: 4
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.openMediaPlayer()
                        }
                    }

                    Row {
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
            }

            // === BLOCK 4 (Lucid): 4 Circular Desktop Hardware Gauges (CPU, RAM, Disk, GPU/Temp) ===
            Card {
                width: parent.width
                padX: 10
                padY: 11

                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 16

                    CircularGauge {
                        percent: HardwareService.cpuPct
                        valueText: HardwareService.cpuPct + "%"
                        label: "CPU"
                        detail: HardwareService.cpuTemp > 0 ? (HardwareService.cpuTemp + "°C") : ""
                        icon: "󰍛"
                        ringColor: HardwareService.cpuTemp >= 80 ? Theme.error : Theme.accent
                        ringSize: 60
                    }

                    CircularGauge {
                        percent: HardwareService.ramPct
                        valueText: HardwareService.ramPct + "%"
                        label: "RAM"
                        detail: HardwareService.ramLabel ? HardwareService.ramLabel.split("/")[0].trim() : ""
                        icon: "󰘚"
                        ringColor: Theme.secondary
                        ringSize: 60
                    }

                    CircularGauge {
                        percent: HardwareService.diskPct
                        valueText: HardwareService.diskPct + "%"
                        label: "Disk"
                        detail: "Root"
                        icon: "󰋊"
                        ringColor: Theme.tertiary
                        ringSize: 60
                    }

                    CircularGauge {
                        percent: HardwareService.gpuUtil
                        valueText: HardwareService.gpuUtil + "%"
                        label: "GPU"
                        detail: HardwareService.gpuTemp > 0 ? (HardwareService.gpuTemp + "°C") : ""
                        icon: "󰢮"
                        ringColor: HardwareService.gpuTemp >= 82 ? Theme.error : Theme.success
                        ringSize: 60
                    }
                }
            }

            // === Arzon Quick Controls Grid (2 columns) ===
            Grid {
                width: parent.width
                columns: 2
                columnSpacing: 8
                rowSpacing: 8

                readonly property int tileW: Math.floor((width - 8) / 2)

                QuickTile {
                    width: parent.tileW
                    icon: "󰏫"
                    title: HardwareService.drawingMode ? "Drawing Mode" : "Huion Tablet"
                    subtitle: HardwareService.drawingMode ? "Active · DND" : HardwareService.huionStatus
                    active: HardwareService.drawingMode || HardwareService.huionOn
                    hasSubpage: true
                    onClicked: HardwareService.toggleDrawingMode()
                    onSubpageClicked: root.page = "huion"
                }

                QuickTile {
                    width: parent.tileW
                    icon: "󰖔"
                    title: "Night Light"
                    subtitle: HardwareService.nightLightOn ? HardwareService.nightLightLabel : "Off"
                    active: HardwareService.nightLightOn
                    onClicked: HardwareService.toggleNightLight()
                }

                QuickTile {
                    width: parent.tileW
                    icon: "󰂯"
                    title: "Bluetooth"
                    subtitle: HardwareService.btPowered ? (HardwareService.btConnectedCount > 0 ? (HardwareService.btConnectedCount + " connected") : "On") : "Open"
                    active: HardwareService.btPowered
                    hasSubpage: true
                    onClicked: root.page = "bluetooth"
                    onSubpageClicked: root.page = "bluetooth"
                }

                QuickTile {
                    width: parent.tileW
                    icon: HardwareService.recOn ? "󰻃" : "󰑋"
                    title: "Screen Rec"
                    subtitle: HardwareService.recOn ? "Recording..." : HardwareService.recSub
                    active: HardwareService.recOn
                    danger: HardwareService.recOn
                    onClicked: HardwareService.toggleRecording()
                }

                QuickTile {
                    width: parent.tileW
                    icon: HardwareService.dndPaused ? "󰂛" : "󰂚"
                    title: "Do Not Disturb"
                    subtitle: HardwareService.dndPaused ? "Silenced" : "Active"
                    active: HardwareService.dndPaused
                    onClicked: HardwareService.toggleDnd()
                }

                QuickTile {
                    width: parent.tileW
                    icon: "󰈀"
                    title: "Network"
                    subtitle: "Connections"
                    active: false
                    onClicked: {
                        root.closeRequested();
                        HardwareService.openNetworkConfig();
                    }
                }
            }

            // Compact Utility Footer Chips
            Row {
                width: parent.width
                spacing: 6

                Chip {
                    icon: "󰈊"
                    label: "Picker"
                    chipHeight: 28
                    padX: 9
                    onClicked: {
                        root.closeRequested();
                        HardwareService.openColorPicker();
                    }
                }

                Chip {
                    icon: "󰅌"
                    label: "Clipboard"
                    chipHeight: 28
                    padX: 9
                    onClicked: {
                        root.closeRequested();
                        HardwareService.openClipboard();
                    }
                }

                Chip {
                    icon: "󰅶"
                    label: "Awake"
                    active: HardwareService.keepAwake
                    chipHeight: 28
                    padX: 9
                    onClicked: HardwareService.toggleKeepAwake()
                }

                Chip {
                    icon: "󰊗"
                    label: "Game"
                    active: HardwareService.gameMode
                    chipHeight: 28
                    padX: 9
                    onClicked: HardwareService.toggleGameMode()
                }
            }
        }
    }

    // === HUION DRAWING MODE SUBPAGE ===
    Column {
        visible: root.page === "huion"
        anchors.fill: parent
        spacing: 12

        Row {
            width: parent.width
            spacing: 8

            Chip {
                icon: "󰅁"
                label: "Back"
                chipHeight: 28
                onClicked: root.page = "main"
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "Huion & Drawing Mode"
                font.family: Theme.fontFamily
                font.pixelSize: 15
                font.weight: Font.Bold
                color: Theme.text
            }
        }

        Card {
            width: parent.width
            Column {
                width: parent.width
                spacing: 10

                Row {
                    width: parent.width
                    spacing: 8

                    Column {
                        width: parent.width - 50
                        spacing: 2
                        Text {
                            text: "Drawing Mode"
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            font.weight: Font.Bold
                            color: Theme.text
                        }
                        Text {
                            text: "Enables Huion, maps pen & activates DND"
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            color: Theme.subtext
                        }
                    }

                    Switch {
                        anchors.verticalCenter: parent.verticalCenter
                        checked: HardwareService.drawingMode
                        onToggled: HardwareService.toggleDrawingMode()
                    }
                }

                Row {
                    width: parent.width
                    spacing: 8

                    Column {
                        width: parent.width - 50
                        spacing: 2
                        Text {
                            text: "Huion Display Output"
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            color: Theme.text
                        }
                        Text {
                            text: HardwareService.huionStatus
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            color: Theme.subtext
                        }
                    }

                    Switch {
                        anchors.verticalCenter: parent.verticalCenter
                        checked: HardwareService.huionOn
                        onToggled: HardwareService.toggleHuion()
                    }
                }
            }
        }

        Card {
            width: parent.width
            Column {
                width: parent.width
                spacing: 10

                Text {
                    text: "DISPLAY MODE"
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    color: Theme.subtext
                }

                Row {
                    spacing: 6

                    Chip {
                        label: "Extend"
                        active: HardwareService.huionDisplayMode === "extend"
                        onClicked: HardwareService.setDisplayMode("extend")
                    }

                    Chip {
                        label: "Mirror"
                        active: HardwareService.huionDisplayMode === "mirror"
                        onClicked: HardwareService.setDisplayMode("mirror")
                    }

                    Chip {
                        label: "Huion Only"
                        active: HardwareService.huionDisplayMode === "huion-only"
                        onClicked: HardwareService.setDisplayMode("huion-only")
                    }
                }

                Text {
                    topPadding: 4
                    text: "ROTATION & PEN MAPPING"
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    color: Theme.subtext
                }

                Row {
                    spacing: 6

                    Chip {
                        label: "0°"
                        active: HardwareService.huionRotation === "0"
                        onClicked: HardwareService.setHuionRotation("0")
                    }

                    Chip {
                        label: "180°"
                        active: HardwareService.huionRotation === "180"
                        onClicked: HardwareService.setHuionRotation("180")
                    }

                    Chip {
                        icon: "󰏫"
                        label: "Map Pen"
                        onClicked: HardwareService.mapHuion()
                    }
                }
            }
        }
    }

    // === BLUETOOTH SUBPAGE ===
    Column {
        visible: root.page === "bluetooth"
        anchors.fill: parent
        spacing: 10

        Row {
            width: parent.width
            spacing: 8

            Chip {
                icon: "󰅁"
                label: "Back"
                chipHeight: 28
                onClicked: root.page = "main"
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "Bluetooth"
                font.family: Theme.fontFamily
                font.pixelSize: 15
                font.weight: Font.Bold
                color: Theme.text
            }

            Item {
                width: Math.max(8, parent.width - 230)
                height: 1
            }

            Chip {
                anchors.verticalCenter: parent.verticalCenter
                icon: "󰑐"
                label: HardwareService.btScanning ? "Scanning" : "Scan"
                active: HardwareService.btScanning
                chipHeight: 26
                onClicked: HardwareService.btToggleScan()
            }

            Switch {
                anchors.verticalCenter: parent.verticalCenter
                checked: HardwareService.btPowered
                onToggled: HardwareService.btTogglePower()
            }
        }

        ListView {
            width: parent.width
            height: parent.height - 46
            spacing: 6
            clip: true
            model: HardwareService.btDevices

            delegate: Card {
                required property var modelData
                width: ListView.view.width
                padX: 11
                padY: 9

                Row {
                    width: parent.width
                    spacing: 10

                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData.glyph || "󰂯"
                        size: 16
                        color: modelData.connected ? Theme.accent : Theme.subtext
                    }

                    Column {
                        width: parent.width - 110
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 1

                        Text {
                            width: parent.width
                            text: modelData.name || modelData.mac
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            font.weight: modelData.connected ? Font.Bold : Font.Medium
                            color: Theme.text
                            elide: Text.ElideRight
                        }

                        Text {
                            text: (modelData.status || "") + (modelData.battery ? (" · " + modelData.battery) : "")
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            color: modelData.connected ? Theme.accent : Theme.subtext
                        }
                    }

                    Chip {
                        anchors.verticalCenter: parent.verticalCenter
                        label: modelData.connected ? "Disconnect" : "Connect"
                        active: !!modelData.connected
                        chipHeight: 26
                        padX: 8
                        onClicked: HardwareService.btToggleDevice(modelData.mac)
                    }
                }
            }
        }
    }
}
