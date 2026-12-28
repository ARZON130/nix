import QtQuick
import ".."
import "../ui"
import "../services"

// Hybrid Lucid + Arzon Control Center:
// 1) Header (Control Center + Power)
// 2) Volume (with right-aligned 150% Boost) & Brightness sliders
// 3) 2x3 Quick Toggles (Wi-Fi/Network | Bluetooth, Screen Rec | Night Light, DND | Huion Tablet)
// 4) Utility Chips (Clipboard, Awake, Game)
// 5) Compact Media Card with subtle Lucid-style progress bar
// 6) 4 Circular Hardware Gauges (CPU, RAM, Disk, GPU) at the footer
PopupSurface {
    id: root

    property string page: "main"   // "main" | "network" | "bluetooth" | "huion" | "kdeconnect" | "tailscale"
    property string wifiPromptSsid: ""
    // Unified keyboard focus across Control Center main sections:
    // "header" (0=Color Picker, 1=Settings, 2=Power) | "sliders" (0=volume, 1=brightness) | "tiles" (0..N-1) | "utils" (0=Edit, 1=Game, 2=Phone) | "media" (0=Prev, 1=Play, 2=Next)
    property string kbSection: "tiles"
    property int kbIdx: 0
    handleEscapeInternally: true

    function triggerTileById(tileId, openSubpage) {
        if (openSubpage && (tileId === "network" || tileId === "bluetooth" || tileId === "huion" || tileId === "tailscale")) {
            root.page = tileId;
            return;
        }
        switch (tileId) {
        case "network":    root.page = "network"; break;
        case "bluetooth":  root.page = "bluetooth"; break;
        case "rec":        HardwareService.toggleRecording(); break;
        case "nightlight": HardwareService.toggleNightLight(); break;
        case "dnd":        HardwareService.toggleDnd(); break;
        case "huion":      HardwareService.toggleDrawingMode(); break;
        case "tailscale":  TailscaleService.toggle(); break;
        case "awake":      IdleService.toggleStayAwake(true); break;
        case "gamemode":   HardwareService.toggleGameMode(); break;
        }
    }

    function _ccFocusList() {
        const list = [
            { sec: "header", idx: 0 },
            { sec: "header", idx: 1 },
            { sec: "header", idx: 2 },
            { sec: "sliders", idx: 0 },
            { sec: "sliders", idx: 1 }
        ];
        const tileIds = tilesFlow.activeTileIds || [];
        for (let i = 0; i < tileIds.length; i++)
            list.push({ sec: "tiles", idx: i });
        for (let u = 0; u < 3; u++)
            list.push({ sec: "utils", idx: u });
        for (let m = 0; m < 3; m++)
            list.push({ sec: "media", idx: m });
        return list;
    }

    function _stepFlatFocus(delta) {
        const list = root._ccFocusList();
        if (list.length === 0)
            return;
        let pos = 0;
        for (let i = 0; i < list.length; i++) {
            if (list[i].sec === root.kbSection && list[i].idx === root.kbIdx) {
                pos = i;
                break;
            }
        }
        const next = list[(pos + delta + list.length) % list.length];
        root.kbSection = next.sec;
        root.kbIdx = next.idx;
    }

    function _activateFocusedControl(shiftHeld) {
        if (root.kbSection === "header") {
            if (root.kbIdx === 0) {
                root.pickColorRequested();
            } else if (root.kbIdx === 1) {
                root.closeRequested();
                root.openSettingsHub();
            } else {
                root.openPowerMenu();
            }
        } else if (root.kbSection === "sliders") {
            if (root.kbIdx === 0)
                AudioService.toggleMasterMute();
            else
                HardwareService.setBrightness(HardwareService.brightness >= 90 ? 50 : 100);
        } else if (root.kbSection === "tiles") {
            const ids = tilesFlow.activeTileIds || [];
            if (ids.length > 0) {
                const idx = Math.max(0, Math.min(ids.length - 1, root.kbIdx));
                root.triggerTileById(ids[idx], !!shiftHeld);
            }
        } else if (root.kbSection === "utils") {
            if (root.kbIdx === 0) {
                root.closeRequested();
                root.openEditMode();
            } else if (root.kbIdx === 1) {
                HardwareService.toggleGameMode();
            } else if (root.kbIdx === 2) {
                root.page = "kdeconnect";
            }
        } else if (root.kbSection === "media") {
            if (root.kbIdx === 0)
                MediaService.prev();
            else if (root.kbIdx === 1)
                MediaService.playPause();
            else if (root.kbIdx === 2)
                MediaService.next();
        }
    }

    onPopupKeyPressed: (ev) => {
        if (customDnsInput.activeFocus || wifiPwInput.activeFocus) {
            if (ev.key === Qt.Key_Escape) {
                if (customDnsInput.activeFocus && customDnsInput.text !== "")
                    customDnsInput.text = "";
                else if (wifiPwInput.activeFocus && wifiPwInput.text !== "")
                    wifiPwInput.text = "";
                else
                    root.focusKeyScope();
                ev.accepted = true;
            }
            return;
        }
        if (ev.key === Qt.Key_Escape) {
            if (root.page !== "main") {
                root.page = "main";
            } else {
                root.closeRequested();
            }
            ev.accepted = true;
            return;
        }
        if (root.page !== "main")
            return;

        const tileCount = (tilesFlow.activeTileIds || []).length;

        if (ev.key === Qt.Key_Tab) {
            root.kbNavActive = true;
            root._stepFlatFocus(1);
            ev.accepted = true;
            return;
        }
        if (ev.key === Qt.Key_Backtab) {
            root.kbNavActive = true;
            root._stepFlatFocus(-1);
            ev.accepted = true;
            return;
        }
        if (ev.key === Qt.Key_Left || ev.key === Qt.Key_H) {
            root.kbNavActive = true;
            if (root.kbSection === "header") {
                root.kbIdx = (root.kbIdx - 1 + 3) % 3;
            } else if (root.kbSection === "sliders") {
                if (root.kbIdx === 0)
                    AudioService.setMasterPct(Math.max(0, AudioService.masterVolumePct - 5));
                else
                    HardwareService.setBrightness(Math.max(10, HardwareService.brightness - 5));
            } else if (root.kbSection === "tiles" && tileCount > 0) {
                root.kbIdx = (root.kbIdx - 1 + tileCount) % tileCount;
            } else if (root.kbSection === "utils") {
                root.kbIdx = (root.kbIdx - 1 + 3) % 3;
            } else if (root.kbSection === "media") {
                root.kbIdx = (root.kbIdx - 1 + 3) % 3;
            }
            ev.accepted = true;
            return;
        }
        if (ev.key === Qt.Key_Right || ev.key === Qt.Key_L) {
            root.kbNavActive = true;
            if (root.kbSection === "header") {
                root.kbIdx = (root.kbIdx + 1) % 3;
            } else if (root.kbSection === "sliders") {
                if (root.kbIdx === 0)
                    AudioService.setMasterPct(Math.min(AudioService.masterMaxPct, AudioService.masterVolumePct + 5));
                else
                    HardwareService.setBrightness(Math.min(100, HardwareService.brightness + 5));
            } else if (root.kbSection === "tiles" && tileCount > 0) {
                root.kbIdx = (root.kbIdx + 1) % tileCount;
            } else if (root.kbSection === "utils") {
                root.kbIdx = (root.kbIdx + 1) % 3;
            } else if (root.kbSection === "media") {
                root.kbIdx = (root.kbIdx + 1) % 3;
            }
            ev.accepted = true;
            return;
        }
        if (ev.key === Qt.Key_Down || ev.key === Qt.Key_J) {
            root.kbNavActive = true;
            if (root.kbSection === "header") {
                root.kbSection = "sliders";
                root.kbIdx = 0;
            } else if (root.kbSection === "sliders") {
                if (root.kbIdx === 0) {
                    root.kbIdx = 1;
                } else if (tileCount > 0) {
                    root.kbSection = "tiles";
                    root.kbIdx = 0;
                } else {
                    root.kbSection = "utils";
                    root.kbIdx = 0;
                }
            } else if (root.kbSection === "tiles") {
                if (root.kbIdx + 2 < tileCount) {
                    root.kbIdx += 2;
                } else {
                    root.kbSection = "utils";
                    root.kbIdx = Math.min(2, root.kbIdx % 2);
                }
            } else if (root.kbSection === "utils") {
                root.kbSection = "media";
                root.kbIdx = Math.min(2, root.kbIdx);
            } else {
                root.kbSection = "header";
                root.kbIdx = 0;
            }
            ev.accepted = true;
            return;
        }
        if (ev.key === Qt.Key_Up || ev.key === Qt.Key_K) {
            root.kbNavActive = true;
            if (root.kbSection === "header") {
                root.kbSection = "media";
                root.kbIdx = 1;
            } else if (root.kbSection === "sliders") {
                if (root.kbIdx === 1) {
                    root.kbIdx = 0;
                } else {
                    root.kbSection = "header";
                    root.kbIdx = 0;
                }
            } else if (root.kbSection === "tiles") {
                if (root.kbIdx - 2 >= 0) {
                    root.kbIdx -= 2;
                } else {
                    root.kbSection = "sliders";
                    root.kbIdx = 1;
                }
            } else if (root.kbSection === "utils") {
                if (tileCount > 0) {
                    root.kbSection = "tiles";
                    root.kbIdx = Math.max(0, tileCount - 1);
                } else {
                    root.kbSection = "sliders";
                    root.kbIdx = 1;
                }
            } else {
                root.kbSection = "utils";
                root.kbIdx = Math.min(2, root.kbIdx);
            }
            ev.accepted = true;
            return;
        }
        if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter || ev.key === Qt.Key_Space) {
            root.kbNavActive = true;
            root._activateFocusedControl(!!(ev.modifiers & Qt.ShiftModifier));
            ev.accepted = true;
        }
    }

    signal openAudioMixer()
    signal openMediaPlayer()
    signal openPowerMenu()
    signal openDropZone()
    signal openSettingsHub()
    signal openEditMode()
    signal pickColorRequested()

    readonly property int kdcContentHeight: {
        let h = 30 + 10 + 36 + 10; // header + drop zone button + spacings
        if (KdeConnectService.statusMsg !== "")
            h += 24;
        const devs = KdeConnectService.devices || [];
        if (devs.length === 0) {
            h += 172;
        } else {
            const shown = Math.min(3, devs.length);
            for (let i = 0; i < shown; i++) {
                h += (devs[i] && devs[i].reachable ? 132 : 58);
                if (i > 0)
                    h += 8;
            }
        }
        return h;
    }

    readonly property int btContentHeight: {
        let h = 34 + 10; // header
        if (BluetoothService.statusMsg !== "")
            h += 22;
        if (!BluetoothService.hasAdapter || !BluetoothService.powered || BluetoothService.devices.length === 0)
            return h + 168;
        const shown = Math.min(6, BluetoothService.devices.length);
        return h + shown * 58 + Math.max(0, shown - 1) * 6 + 6;
    }

    readonly property int tsContentHeight: {
        let h = 34 + 10 + 114 + 10; // header + status/actions card + spacings
        if (TailscaleService.statusMsg !== "")
            h += 22;
        const peers = TailscaleService.peers || [];
        if (peers.length === 0)
            return h + 136;
        const shown = Math.min(5, peers.length);
        return h + shown * 54 + Math.max(0, shown - 1) * 6 + 6;
    }

    readonly property int mainTileRows: Math.ceil(Prefs.enabledCcTiles().length / 2)

    align: "right"
    panelWidth: 408
    panelHeight: {
        if (root.page === "tailscale")
            return Math.min(580, root.tsContentHeight + 32);
        if (root.page === "kdeconnect")
            return Math.min(580, root.kdcContentHeight + 32);
        if (root.page === "bluetooth")
            return Math.min(540, root.btContentHeight + 32);
        if (root.page === "network")
            return 596;
        if (root.page === "huion")
            return 390;
        return Math.min(720, Math.max(540, 434 + root.mainTileRows * 62));
    }
    layerNamespace: "arzon-qs-cc"

    function _syncServiceFlags(isOpen) {
        HardwareService.ccOpen = isOpen;
        NetworkService.activeOpen = isOpen && (root.page === "network");
        BluetoothService.activeOpen = isOpen && (root.page === "bluetooth");
        KdeConnectService.activeOpen = isOpen && (root.page === "kdeconnect");
        TailscaleService.activeOpen = isOpen;
        AudioService.ccOpen = isOpen;
        MediaService.setPanelOpen("control-center", isOpen);
        if (!isOpen)
            root.wifiPromptSsid = "";
    }

    Component.onCompleted: {
        if (root.open)
            root._syncServiceFlags(true);
    }

    Component.onDestruction: root._syncServiceFlags(false)

    onOpenChanged: root._syncServiceFlags(root.open)

    onMorphVisibleChanged: {
        if (!root.morphVisible && !root.open)
            root.page = "main";
    }

    onPageChanged: {
        NetworkService.activeOpen = root.open && (root.page === "network");
        BluetoothService.activeOpen = root.open && (root.page === "bluetooth");
        KdeConnectService.activeOpen = root.open && (root.page === "kdeconnect");
        if (root.open && root.page === "tailscale")
            TailscaleService.refresh();
        if (root.page !== "network")
            root.wifiPromptSsid = "";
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
        property bool kbFocused: false

        signal clicked()
        signal subpageClicked()

        height: 54
        radius: Theme.radius
        color: {
            if (tile.active)
                return tile.danger ? Theme.alpha(Theme.error, 0.24) : Theme.accentTint;
            return tileMa.containsMouse ? Theme.bgHover : Theme.bgTile;
        }
        border.width: tile.kbFocused ? 2 : 1
        border.color: {
            if (tile.kbFocused)
                return Theme.accent;
            if (tile.active)
                return tile.danger ? Theme.error : Theme.accentBorder;
            return tileMa.containsMouse ? Theme.accentBorder : Theme.borderSoft;
        }
        scale: tileMa.pressed ? 0.96 : (tileMa.containsMouse ? 1.02 : 1.0)

        Behavior on color {
            ColorAnimation { duration: Theme.animFast }
        }
        Behavior on border.color {
            ColorAnimation { duration: Theme.animFast }
        }
        Behavior on scale {
            Anim { type: Anim.Jiggle }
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
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.fs(12)
                    font.weight: Font.DemiBold
                    color: Theme.text
                    elide: Text.ElideRight
                }

                Text {
                    width: parent.width
                    text: tile.subtitle
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.fs(10)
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
        readonly property bool pageActive: root.page === "main"
        x: pageActive ? 0 : -24
        y: 0
        width: parent.width
        height: parent.height
        opacity: pageActive ? 1.0 : 0.0
        scale: pageActive ? 1.0 : 0.97
        transformOrigin: Item.Center
        visible: opacity > 0.01
        enabled: pageActive
        contentWidth: width
        contentHeight: mainCol.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Behavior on x { Anim { type: Anim.SpatialSpring } }
        Behavior on opacity { Anim { type: Anim.FastEffects } }
        Behavior on scale { Anim { type: Anim.PopIn } }

        Column {
            id: mainCol
            width: parent.width
            spacing: 10

            // === 1. Header bar (no Mixer button; Power cleanly aligned top-right) ===
            Item {
                width: parent.width
                height: 30

                Row {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8

                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "󰕮"
                        size: 16
                        color: Theme.accent
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Control Center"
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.fs(15)
                        font.weight: Font.Bold
                        color: Theme.text
                    }
                }

                Row {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6

                    Chip {
                        readonly property bool kbFocused: root.kbNavActive && root.page === "main" && root.kbSection === "header" && root.kbIdx === 0
                        icon: "󰈊"
                        active: kbFocused
                        chipHeight: 26
                        padX: 8
                        onClicked: root.pickColorRequested()
                    }

                    Chip {
                        readonly property bool kbFocused: root.kbNavActive && root.page === "main" && root.kbSection === "header" && root.kbIdx === 1
                        icon: "󰒓"
                        active: kbFocused
                        chipHeight: 26
                        padX: 8
                        onClicked: {
                            root.closeRequested();
                            root.openSettingsHub();
                        }
                    }

                    Chip {
                        readonly property bool kbFocused: root.kbNavActive && root.page === "main" && root.kbSection === "header" && root.kbIdx === 2
                        icon: "⏻"
                        danger: true
                        active: kbFocused
                        chipHeight: 26
                        padX: 9
                        onClicked: root.openPowerMenu()
                    }
                }
            }

            // === 2. Sliders Card (Volume + Brightness aligned flush right) ===
            Card {
                width: parent.width
                padX: 12
                padY: 11

                Column {
                    width: parent.width
                    spacing: 10

                    // Volume slider row (150% chip anchored flush right; keyboard focus ring when active)
                    Rectangle {
                        readonly property bool kbFocused: root.kbNavActive && root.page === "main" && root.kbSection === "sliders" && root.kbIdx === 0
                        width: parent.width
                        height: 30
                        radius: Theme.radiusSm
                        color: kbFocused ? Theme.accentTint : "transparent"
                        border.width: kbFocused ? 2 : 0
                        border.color: Theme.accent

                        Item {
                            anchors.fill: parent
                            anchors.leftMargin: 3
                            anchors.rightMargin: 3

                            Chip {
                                id: volMuteChip
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                icon: AudioService.masterMuted ? "󰝟" : (AudioService.masterVolumePct < 35 ? "󰕿" : (AudioService.masterVolumePct < 75 ? "󰖀" : "󰕾"))
                                active: AudioService.masterMuted
                                danger: AudioService.masterMuted
                                chipHeight: 24
                                padX: 7
                                onClicked: AudioService.toggleMasterMute()
                            }

                            Chip {
                                id: boostChip
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                label: "150%"
                                fontSize: 10
                                active: AudioService.masterBoostEnabled
                                danger: AudioService.masterBoostEnabled
                                chipHeight: 22
                                padX: 7
                                onClicked: AudioService.toggleMasterBoost()
                            }

                            Text {
                                id: volPctText
                                anchors.right: boostChip.left
                                anchors.rightMargin: 6
                                anchors.verticalCenter: parent.verticalCenter
                                width: 36
                                horizontalAlignment: Text.AlignRight
                                text: AudioService.masterMuted ? "MUTE" : (Math.round(ccVolSlider.effectiveValue) + "%")
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                color: (AudioService.masterMuted || ccVolSlider.inWarning) ? Theme.error : Theme.text
                            }

                            Slider {
                                id: ccVolSlider
                                anchors.left: volMuteChip.right
                                anchors.leftMargin: 8
                                anchors.right: volPctText.left
                                anchors.rightMargin: 6
                                anchors.verticalCenter: parent.verticalCenter
                                from: 0
                                to: AudioService.masterMaxPct
                                wheelStep: 1
                                value: Math.min(AudioService.masterMaxPct, AudioService.masterVolumePct)
                                warningAbove: 100
                                onDraggingChanged: AudioService.dragging = dragging
                                onMoved: (v) => AudioService.setMasterPct(v)
                                onCommitted: (v) => AudioService.setMasterPct(v)
                            }
                        }
                    }

                    // Brightness (DDC/CI) slider row (aligned flush right; keyboard focus ring when active)
                    Rectangle {
                        readonly property bool kbFocused: root.kbNavActive && root.page === "main" && root.kbSection === "sliders" && root.kbIdx === 1
                        width: parent.width
                        height: 30
                        radius: Theme.radiusSm
                        color: kbFocused ? Theme.accentTint : "transparent"
                        border.width: kbFocused ? 2 : 0
                        border.color: Theme.accent

                        Item {
                            anchors.fill: parent
                            anchors.leftMargin: 3
                            anchors.rightMargin: 3

                            Chip {
                                id: brightChip
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                icon: "󰃠"
                                chipHeight: 24
                                padX: 7
                                onClicked: HardwareService.setBrightness(HardwareService.brightness >= 90 ? 50 : 100)
                            }

                            Text {
                                id: brightPctText
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                width: 36
                                horizontalAlignment: Text.AlignRight
                                text: Math.round(ccBrightSlider.effectiveValue) + "%"
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                color: Theme.text
                            }

                            Slider {
                                id: ccBrightSlider
                                anchors.left: brightChip.right
                                anchors.leftMargin: 8
                                anchors.right: brightPctText.left
                                anchors.rightMargin: 6
                                anchors.verticalCenter: parent.verticalCenter
                                from: 10
                                to: 100
                                stepSize: 1
                                value: HardwareService.brightness
                                onDraggingChanged: HardwareService.draggingBrightness = dragging
                                onMoved: (v) => HardwareService.setBrightness(v)
                                onCommitted: (v) => HardwareService.setBrightness(v)
                            }
                        }
                    }
                }
            }

            // === 3. Dynamic Customizable Quick Toggles Grid (responsive 2-col Flow; odd final tile spans full width) ===
            Flow {
                id: tilesFlow
                readonly property var activeTileIds: Prefs.enabledCcTiles()
                readonly property int halfW: Math.floor((width - 8) / 2)

                visible: activeTileIds.length > 0
                width: parent.width
                spacing: 8

                Repeater {
                    model: tilesFlow.activeTileIds

                    QuickTile {
                        required property string modelData
                        required property int index

                        readonly property bool isLastOdd: (tilesFlow.activeTileIds.length % 2 === 1)
                            && (index === tilesFlow.activeTileIds.length - 1)

                        width: isLastOdd ? tilesFlow.width : tilesFlow.halfW

                        icon: {
                            switch (modelData) {
                            case "network":    return NetworkService.connectionType === "wifi" ? "󰤨" : (NetworkService.connected ? "󰈀" : "󰤭");
                            case "bluetooth":  return "󰂯";
                            case "rec":        return HardwareService.recOn ? "󰻃" : "󰑋";
                            case "nightlight": return "󰖔";
                            case "dnd":        return Prefs.notifMode === "dnd" ? "󰂛" : (Prefs.notifMode === "panel" ? "󰂞" : "󰂚");
                            case "huion":      return "󰏫";
                            case "tailscale":  return "󰖂";
                            case "awake":      return IdleService.stayAwake ? "󰅶" : "󰛊";
                            case "gamemode":   return "󰊗";
                            default:           return "󰕮";
                            }
                        }

                        title: {
                            switch (modelData) {
                            case "network":    return NetworkService.connectionType === "wifi" ? "Wi-Fi" : "Network";
                            case "bluetooth":  return "Bluetooth";
                            case "rec":        return "Screen Rec";
                            case "nightlight": return "Night Light";
                            case "dnd":        return "Do Not Disturb";
                            case "huion":      return HardwareService.drawingMode ? "Drawing Mode" : "Huion Tablet";
                            case "tailscale":  return "VPN";
                            case "awake":      return "Keep Awake";
                            case "gamemode":   return "Game Mode";
                            default:           return modelData;
                            }
                        }

                        subtitle: {
                            switch (modelData) {
                            case "network":
                                return NetworkService.connected
                                    ? NetworkService.activeConnName
                                    : (NetworkService.hasWifiRadio && NetworkService.wifiEnabled ? "Not connected" : "Offline");
                            case "bluetooth":  return BluetoothService.summary;
                            case "rec":        return HardwareService.recOn ? ("Rec · " + HardwareService.recElapsed) : HardwareService.recSub;
                            case "nightlight": return HardwareService.nightLightOn ? HardwareService.nightLightLabel : "Off";
                            case "dnd":        return Prefs.notifMode === "dnd" ? "Silenced" : (Prefs.notifMode === "panel" ? "Panel only" : "Active");
                            case "huion":      return HardwareService.drawingMode ? "Active · DND" : HardwareService.huionStatus;
                            case "tailscale":
                                return !TailscaleService.available ? "Unavailable"
                                    : (TailscaleService.busy
                                        ? (TailscaleService.connected ? "Disconnecting..." : "Connecting...")
                                        : (TailscaleService.connected ? "Connected" : "Disconnected"));
                            case "awake":      return IdleService.stayAwake ? "Display awake" : "Auto sleep";
                            case "gamemode":   return HardwareService.gameMode ? "FX paused" : "Off";
                            default:           return "";
                            }
                        }

                        active: {
                            switch (modelData) {
                            case "network":    return NetworkService.connected;
                            case "bluetooth":  return BluetoothService.powered;
                            case "rec":        return HardwareService.recOn;
                            case "nightlight": return HardwareService.nightLightOn;
                            case "dnd":        return Prefs.notifMode === "dnd";
                            case "huion":      return HardwareService.drawingMode || HardwareService.huionOn;
                            case "tailscale":  return TailscaleService.connected;
                            case "awake":      return IdleService.stayAwake;
                            case "gamemode":   return HardwareService.gameMode;
                            default:           return false;
                            }
                        }

                        danger: modelData === "rec" && HardwareService.recOn
                        hasSubpage: modelData === "network" || modelData === "bluetooth" || modelData === "huion" || modelData === "tailscale"
                        kbFocused: root.kbNavActive && root.page === "main" && root.kbSection === "tiles" && index === root.kbIdx

                        onClicked: {
                            root.kbNavActive = false;
                            root.triggerTileById(modelData, false);
                        }

                        onSubpageClicked: {
                            root.kbNavActive = false;
                            root.triggerTileById(modelData, true);
                        }
                    }
                }
            }

            // === 4. Utility Chips Row (3 balanced chips: Edit, Game, Phone) ===
            Row {
                width: parent.width
                spacing: 8

                readonly property int chipW: Math.floor((width - 16) / 3)

                Chip {
                    readonly property bool kbFocused: root.kbNavActive && root.page === "main" && root.kbSection === "utils" && root.kbIdx === 0
                    width: parent.chipW
                    icon: "󰏫"
                    label: "Edit"
                    fontSize: 11
                    chipHeight: 28
                    padX: 8
                    border.width: kbFocused ? 2 : 1
                    border.color: kbFocused ? Theme.accent : Theme.borderSoft
                    onClicked: {
                        root.closeRequested();
                        root.openEditMode();
                    }
                }

                Chip {
                    readonly property bool kbFocused: root.kbNavActive && root.page === "main" && root.kbSection === "utils" && root.kbIdx === 1
                    width: parent.chipW
                    icon: "󰊗"
                    label: "Game"
                    fontSize: 11
                    active: HardwareService.gameMode
                    chipHeight: 28
                    padX: 8
                    border.width: kbFocused ? 2 : 1
                    border.color: kbFocused ? Theme.accent : (HardwareService.gameMode ? Theme.accent : Theme.borderSoft)
                    onClicked: HardwareService.toggleGameMode()
                }

                Chip {
                    readonly property bool kbFocused: root.kbNavActive && root.page === "main" && root.kbSection === "utils" && root.kbIdx === 2
                    width: parent.chipW
                    icon: "󰄜"
                    label: "Phone"
                    fontSize: 11
                    active: KdeConnectService.onlineCount > 0
                    chipHeight: 28
                    padX: 8
                    border.width: kbFocused ? 2 : 1
                    border.color: kbFocused ? Theme.accent : (KdeConnectService.onlineCount > 0 ? Theme.accent : Theme.borderSoft)
                    onClicked: root.page = "kdeconnect"
                }
            }

            // === 5. Compact Media Card with Lucid-style subtle wave/linear progress bar ===
            Card {
                width: parent.width
                padX: 11
                padY: 10

                Column {
                    width: parent.width
                    spacing: 8

                    Row {
                        width: parent.width
                        spacing: 10

                        RoundedArt {
                            width: 44
                            height: 44
                            source: MediaService.art
                            iconSize: 18

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.openMediaPlayer()
                            }
                        }

                        Item {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 154
                            height: 40

                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width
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
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.openMediaPlayer()
                            }
                        }

                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 4

                            Chip {
                                readonly property bool kbFocused: root.kbNavActive && root.page === "main" && root.kbSection === "media" && root.kbIdx === 0
                                icon: "󰒮"
                                chipHeight: 28
                                padX: 7
                                border.width: kbFocused ? 2 : 1
                                border.color: kbFocused ? Theme.accent : Theme.borderSoft
                                onClicked: MediaService.prev()
                            }

                            Chip {
                                readonly property bool kbFocused: root.kbNavActive && root.page === "main" && root.kbSection === "media" && root.kbIdx === 1
                                icon: MediaService.playing ? "󰏤" : "󰐊"
                                active: MediaService.playing
                                chipHeight: 28
                                padX: 8
                                border.width: kbFocused ? 2 : 1
                                border.color: kbFocused ? Theme.accent : (MediaService.playing ? Theme.accent : Theme.borderSoft)
                                onClicked: MediaService.playPause()
                            }

                            Chip {
                                readonly property bool kbFocused: root.kbNavActive && root.page === "main" && root.kbSection === "media" && root.kbIdx === 2
                                icon: "󰒭"
                                chipHeight: 28
                                padX: 7
                                border.width: kbFocused ? 2 : 1
                                border.color: kbFocused ? Theme.accent : Theme.borderSoft
                                onClicked: MediaService.next()
                            }
                        }
                    }

                    // Lucid-style subtle wave/linear progress indicator synced to MediaService.position & duration
                    Item {
                        id: mediaProgRow
                        width: parent.width
                        height: 14

                        readonly property real progress: (MediaService.hasPlayer && MediaService.duration > 0)
                            ? Math.max(0, Math.min(1, MediaService.position / MediaService.duration))
                            : 0

                        Text {
                            id: posLbl
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            width: 32
                            text: waveProgress.isSeeking
                                ? MediaService.formatTime(Math.round(waveProgress.seekFrac * MediaService.duration))
                                : (MediaService.hasPlayer && MediaService.duration > 0 ? MediaService.posStr : "0:00")
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            font.weight: waveProgress.isSeeking ? Font.Bold : Font.Normal
                            color: waveProgress.isSeeking ? Theme.accent : Theme.subtext
                        }

                        Text {
                            id: durLbl
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            width: 32
                            horizontalAlignment: Text.AlignRight
                            text: MediaService.hasPlayer && MediaService.duration > 0 ? MediaService.durStr : "--:--"
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            color: Theme.subtext
                        }

                        Canvas {
                            id: waveProgress
                            anchors.left: posLbl.right
                            anchors.leftMargin: 6
                            anchors.right: durLbl.left
                            anchors.rightMargin: 6
                            anchors.verticalCenter: parent.verticalCenter
                            height: 12

                            property bool isSeeking: false
                            property real seekFrac: 0
                            property real progress: isSeeking ? seekFrac : mediaProgRow.progress
                            property real smoothProgress: progress
                            property real waveAmp: (!isSeeking && MediaService.hasPlayer && MediaService.playing && MediaService.duration > 0) ? 2.0 : 0.0
                            property real phase: 0

                            Behavior on smoothProgress {
                                enabled: !waveProgress.isSeeking
                                NumberAnimation { duration: 280; easing.type: Easing.OutCubic }
                            }
                            Behavior on waveAmp {
                                NumberAnimation { duration: 260; easing.type: Easing.OutCubic }
                            }

                            function repaintWave() {
                                if (root.open && root.page === "main" && width > 2 && height > 2)
                                    requestPaint();
                            }

                            onSmoothProgressChanged: repaintWave()
                            onWaveAmpChanged: repaintWave()
                            onPhaseChanged: repaintWave()
                            onWidthChanged: repaintWave()

                            Connections {
                                target: Theme
                                function onRecoloured() { waveProgress.repaintWave(); }
                            }

                            Timer {
                                interval: 55
                                repeat: true
                                running: root.open && root.page === "main" && MediaService.hasPlayer && MediaService.playing && MediaService.duration > 0 && Theme.animScale > 0.001 && !HardwareService.gameMode && !HyprService.activeFullscreen && !HyprService.screenLocked
                                onTriggered: {
                                    waveProgress.phase = (waveProgress.phase + 0.24) % (Math.PI * 2);
                                }
                            }

                            onPaint: {
                                const ctx = getContext("2d");
                                ctx.reset();
                                const w = width;
                                const h = height;
                                if (w <= 2 || h <= 2)
                                    return;
                                const mid = h / 2;
                                const thick = 3;
                                const split = Math.max(0, Math.min(w, smoothProgress * w));
                                const gap = 5;

                                // Inactive track
                                const trackStart = split > 1 ? Math.min(w, split + gap) : 0;
                                if (w - trackStart > 2) {
                                    ctx.beginPath();
                                    ctx.strokeStyle = Theme.bgTrack;
                                    ctx.lineWidth = thick;
                                    ctx.lineCap = "round";
                                    ctx.moveTo(trackStart + thick / 2, mid);
                                    ctx.lineTo(w - thick / 2, mid);
                                    ctx.stroke();

                                    // M3 subtle end-stop dot
                                    if (w - trackStart > thick * 3) {
                                        ctx.beginPath();
                                        ctx.fillStyle = Theme.alpha(Theme.accent, 0.72);
                                        ctx.arc(w - thick / 2, mid, thick / 2, 0, Math.PI * 2);
                                        ctx.fill();
                                    }
                                }

                                // Active progress (subtle travelling sine wave while playing, clean line while paused)
                                if (split > 1.5) {
                                    ctx.beginPath();
                                    ctx.strokeStyle = Theme.accent;
                                    ctx.lineWidth = thick;
                                    ctx.lineCap = "round";
                                    ctx.lineJoin = "round";
                                    const x0 = thick / 2;
                                    const xEnd = Math.max(x0, split - thick / 2);
                                    if (waveAmp > 0.08 && xEnd - x0 > 4) {
                                        const wavelength = 20;
                                        const k = (Math.PI * 2) / wavelength;
                                        ctx.moveTo(x0, mid + waveAmp * Math.sin(x0 * k - phase));
                                        for (let x = x0 + 2; x < xEnd; x += 2) {
                                            ctx.lineTo(x, mid + waveAmp * Math.sin(x * k - phase));
                                        }
                                        ctx.lineTo(xEnd, mid + waveAmp * Math.sin(xEnd * k - phase));
                                    } else {
                                        ctx.moveTo(x0, mid);
                                        ctx.lineTo(xEnd, mid);
                                    }
                                    ctx.stroke();
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                enabled: MediaService.canSeek && MediaService.duration > 0
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                preventStealing: true
                                onPressed: (mouse) => {
                                    if (parent.width <= 0)
                                        return;
                                    waveProgress.seekFrac = Math.max(0, Math.min(1, mouse.x / parent.width));
                                    waveProgress.isSeeking = true;
                                    MediaService.seeking = true;
                                    waveProgress.repaintWave();
                                }
                                onPositionChanged: (mouse) => {
                                    if (!waveProgress.isSeeking || parent.width <= 0)
                                        return;
                                    waveProgress.seekFrac = Math.max(0, Math.min(1, mouse.x / parent.width));
                                    waveProgress.repaintWave();
                                }
                                onReleased: (mouse) => {
                                    if (!waveProgress.isSeeking)
                                        return;
                                    if (parent.width > 0)
                                        waveProgress.seekFrac = Math.max(0, Math.min(1, mouse.x / parent.width));
                                    if (MediaService.duration > 0)
                                        MediaService.seek(Math.round(waveProgress.seekFrac * MediaService.duration));
                                    waveProgress.isSeeking = false;
                                    MediaService.seeking = false;
                                }
                                onCanceled: () => {
                                    waveProgress.isSeeking = false;
                                    MediaService.seeking = false;
                                }
                            }
                        }
                    }
                }
            }

            // === 6. 4 Circular Hardware Gauges (CPU, RAM, Disk, GPU) at panel footer ===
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
        }
    }

    // === HUION DRAWING MODE SUBPAGE ===
    Column {
        readonly property bool pageActive: root.page === "huion"
        x: pageActive ? 0 : 28
        y: 0
        width: parent.width
        height: parent.height
        opacity: pageActive ? 1.0 : 0.0
        scale: pageActive ? 1.0 : 0.97
        transformOrigin: Item.Center
        visible: opacity > 0.01
        enabled: pageActive
        spacing: 12

        Behavior on x { Anim { type: Anim.SpatialSpring } }
        Behavior on opacity { Anim { type: Anim.FastEffects } }
        Behavior on scale { Anim { type: Anim.PopIn } }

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

    // === NETWORK & WI-FI SUBPAGE (Live Telemetry + DNS Provider + Networks/Profiles) ===
    Flickable {
        readonly property bool pageActive: root.page === "network"
        x: pageActive ? 0 : 28
        y: 0
        width: parent.width
        height: parent.height
        opacity: pageActive ? 1.0 : 0.0
        scale: pageActive ? 1.0 : 0.97
        transformOrigin: Item.Center
        visible: opacity > 0.01
        enabled: pageActive
        contentWidth: width
        contentHeight: netCol.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Behavior on x { Anim { type: Anim.SpatialSpring } }
        Behavior on opacity { Anim { type: Anim.FastEffects } }
        Behavior on scale { Anim { type: Anim.PopIn } }

        Column {
            id: netCol
            width: parent.width
            spacing: 10

            // Header
            Item {
                width: parent.width
                height: 36

                Row {
                    anchors.left: parent.left
                    anchors.right: netHdrRight.left
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8

                    Chip {
                        anchors.verticalCenter: parent.verticalCenter
                        icon: "󰅁"
                        chipHeight: 28
                        padX: 8
                        onClicked: root.page = "main"
                    }

                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        text: NetworkService.connectionType === "wifi" ? "󰤨" : (NetworkService.connected ? "󰈀" : "󰤭")
                        size: 16
                        color: NetworkService.connected ? Theme.accent : Theme.subtext
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 66
                        spacing: 0

                        Text {
                            width: parent.width
                            text: NetworkService.connected ? (NetworkService.activeConnName || NetworkService.activeIface) : "Network"
                            font.family: Theme.fontSans
                            font.pixelSize: 13
                            font.weight: Font.Bold
                            color: Theme.text
                            elide: Text.ElideRight
                        }

                        Text {
                            width: parent.width
                            text: NetworkService.statusSummary
                            font.family: Theme.fontSans
                            font.pixelSize: 10
                            color: NetworkService.connected ? Theme.accent : Theme.subtext
                            elide: Text.ElideRight
                        }
                    }
                }

                Row {
                    id: netHdrRight
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6

                    Chip {
                        anchors.verticalCenter: parent.verticalCenter
                        icon: "󰑐"
                        label: NetworkService.scanning ? "Scan" : ""
                        active: NetworkService.busy || NetworkService.scanning
                        chipHeight: 26
                        padX: 7
                        fontSize: 10
                        onClicked: NetworkService.refresh(true)
                    }

                    Switch {
                        visible: NetworkService.hasWifiRadio
                        anchors.verticalCenter: parent.verticalCenter
                        checked: NetworkService.wifiEnabled
                        onToggled: NetworkService.toggleWifi()
                    }
                }
            }

            // Status toast
            Text {
                visible: NetworkService.statusMsg !== ""
                width: parent.width
                text: NetworkService.statusMsg
                font.family: Theme.fontSans
                font.pixelSize: 11
                font.weight: Font.Medium
                color: Theme.accent
                elide: Text.ElideRight
            }

            // 2-Column Live Telemetry Grid (Theme.fontMono)
            Card {
                width: parent.width
                padX: 11
                padY: 10

                Column {
                    width: parent.width
                    spacing: 8

                    Grid {
                        id: netTeleGrid
                        width: parent.width
                        columns: 2
                        columnSpacing: 8
                        rowSpacing: 7

                        readonly property int cellW: Math.floor((width - 8) / 2)

                        Repeater {
                            model: [
                                { lbl: "PING",       val: NetworkService.pingMs,     col: Theme.accent },
                                { lbl: "PACKET LOSS", val: NetworkService.packetLoss, col: NetworkService.packetLoss === "0%" ? Theme.success : Theme.warning },
                                { lbl: "RECEIVING",  val: NetworkService.rxRate,     col: Theme.tertiary },
                                { lbl: "SENDING",    val: NetworkService.txRate,     col: Theme.secondary },
                                { lbl: "DOWNLOADED", val: NetworkService.rxTotal,    col: Theme.text },
                                { lbl: "UPLOADED",   val: NetworkService.txTotal,    col: Theme.text },
                                { lbl: "IP ADDRESS", val: NetworkService.ipAddress,  col: Theme.text },
                                { lbl: "GATEWAY",    val: NetworkService.gateway,    col: Theme.subtext }
                            ]

                            Rectangle {
                                required property var modelData
                                width: netTeleGrid.cellW
                                height: 38
                                radius: Theme.radiusSm
                                color: Theme.alpha(Theme.surfaceLow, 0.78)
                                border.width: 1
                                border.color: Theme.borderSoft

                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.leftMargin: 9
                                    anchors.rightMargin: 8
                                    spacing: 1

                                    Text {
                                        text: modelData.lbl
                                        font.family: Theme.fontSans
                                        font.pixelSize: 9
                                        font.weight: Font.Bold
                                        color: Theme.inkFaint
                                    }

                                    Text {
                                        width: parent.width
                                        text: modelData.val
                                        font.family: Theme.fontMono
                                        font.pixelSize: 12
                                        font.weight: Font.Bold
                                        color: modelData.col
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                        }
                    }

                    // Link speed / Wi-Fi band strip
                    Rectangle {
                        width: parent.width
                        height: 24
                        radius: Theme.radiusSm
                        color: Theme.alpha(Theme.primaryContainer, 0.30)
                        border.width: 1
                        border.color: Theme.borderSoft

                        Text {
                            anchors.centerIn: parent
                            width: parent.width - 16
                            horizontalAlignment: Text.AlignHCenter
                            text: NetworkService.linkInfo
                            font.family: Theme.fontMono
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: Theme.accent
                            elide: Text.ElideRight
                        }
                    }
                }
            }

            // DNS Provider 4-segment selector
            Card {
                width: parent.width
                padX: 11
                padY: 10

                Column {
                    width: parent.width
                    spacing: 8

                    Text {
                        text: "DNS PROVIDER"
                        font.family: Theme.fontSans
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        color: Theme.subtext
                    }

                    Tabs {
                        width: parent.width
                        height: 28
                        currentId: NetworkService.dnsMode
                        tabs: [
                            { id: "dhcp",       label: "DHCP" },
                            { id: "cloudflare", label: "Cloudflare" },
                            { id: "google",     label: "Google" },
                            { id: "custom",     label: "Custom" }
                        ]
                        onSelected: (m) => {
                            if (m === "custom")
                                NetworkService.dnsMode = "custom";
                            else
                                NetworkService.setDnsProvider(m, "");
                        }
                    }

                    Row {
                        visible: NetworkService.dnsMode === "custom"
                        width: parent.width
                        spacing: 6

                        Rectangle {
                            width: parent.width - 66
                            height: 28
                            radius: Theme.radiusSm
                            color: Theme.alpha(Theme.surfaceLow, 0.92)
                            border.width: 1
                            border.color: customDnsInput.activeFocus ? Theme.accent : Theme.borderSoft

                            TextInput {
                                id: customDnsInput
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                verticalAlignment: Text.AlignVCenter
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                                color: Theme.text
                                text: NetworkService.customDns
                                onAccepted: NetworkService.setDnsProvider("custom", text)

                                Text {
                                    visible: customDnsInput.text === ""
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "9.9.9.9 149.112.112.112"
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                    color: Theme.inkFaint
                                }
                            }
                        }

                        Chip {
                            label: "Apply"
                            active: true
                            fontSize: 11
                            chipHeight: 28
                            padX: 10
                            onClicked: NetworkService.setDnsProvider("custom", customDnsInput.text)
                        }
                    }
                }
            }

            // Inline Wi-Fi password prompt when connecting to secured network
            Card {
                visible: root.wifiPromptSsid !== ""
                width: parent.width
                padX: 11
                padY: 10

                Column {
                    width: parent.width
                    spacing: 7

                    Text {
                        text: "Password for " + root.wifiPromptSsid
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        color: Theme.accent
                    }

                    Row {
                        width: parent.width
                        spacing: 6

                        Rectangle {
                            width: parent.width - 116
                            height: 28
                            radius: Theme.radiusSm
                            color: Theme.alpha(Theme.surfaceLow, 0.92)
                            border.width: 1
                            border.color: wifiPwInput.activeFocus ? Theme.accent : Theme.borderSoft

                            TextInput {
                                id: wifiPwInput
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                verticalAlignment: Text.AlignVCenter
                                echoMode: TextInput.Password
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                color: Theme.text
                                onAccepted: {
                                    NetworkService.connectWifi(root.wifiPromptSsid, wifiPwInput.text);
                                    wifiPwInput.text = "";
                                    root.wifiPromptSsid = "";
                                }
                            }
                        }

                        Chip {
                            label: "Join"
                            active: true
                            fontSize: 11
                            chipHeight: 28
                            padX: 10
                            onClicked: {
                                NetworkService.connectWifi(root.wifiPromptSsid, wifiPwInput.text);
                                wifiPwInput.text = "";
                                root.wifiPromptSsid = "";
                            }
                        }

                        Chip {
                            icon: "󰅖"
                            chipHeight: 28
                            padX: 7
                            onClicked: {
                                wifiPwInput.text = "";
                                root.wifiPromptSsid = "";
                            }
                        }
                    }
                }
            }

            // WI-FI: KNOWN NETWORKS & OTHER NETWORKS
            Column {
                visible: NetworkService.hasWifiRadio && NetworkService.wifiEnabled
                width: parent.width
                spacing: 8

                Text {
                    visible: NetworkService.knownWifi.length > 0
                    text: "KNOWN NETWORKS"
                    font.family: Theme.fontSans
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    color: Theme.subtext
                }

                Repeater {
                    model: NetworkService.knownWifi

                    Card {
                        required property var modelData
                        width: parent.width
                        padX: 10
                        padY: 8

                        Item {
                            width: parent.width
                            height: 26

                            Row {
                                anchors.left: parent.left
                                anchors.right: kwBtn.left
                                anchors.rightMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 8

                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: modelData.signal >= 70 ? "󰤨" : (modelData.signal >= 40 ? "󰤥" : "󰤟")
                                    size: 14
                                    color: modelData.active ? Theme.accent : Theme.subtext
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - 26
                                    text: modelData.ssid + (modelData.security ? " 󰌾" : "")
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    font.weight: modelData.active ? Font.Bold : Font.Medium
                                    color: Theme.text
                                    elide: Text.ElideRight
                                }
                            }

                            Chip {
                                id: kwBtn
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                label: modelData.active ? "Connected" : "Connect"
                                active: !!modelData.active
                                fontSize: 10
                                chipHeight: 24
                                padX: 8
                                onClicked: {
                                    if (!modelData.active)
                                        NetworkService.connectWifi(modelData.ssid, "");
                                }
                            }
                        }
                    }
                }

                Text {
                    visible: NetworkService.otherWifi.length > 0
                    text: "OTHER NETWORKS"
                    font.family: Theme.fontSans
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    color: Theme.subtext
                }

                Repeater {
                    model: NetworkService.otherWifi

                    Card {
                        required property var modelData
                        width: parent.width
                        padX: 10
                        padY: 8

                        Item {
                            width: parent.width
                            height: 26

                            Row {
                                anchors.left: parent.left
                                anchors.right: owBtn.left
                                anchors.rightMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 8

                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: modelData.signal >= 70 ? "󰤨" : (modelData.signal >= 40 ? "󰤥" : "󰤟")
                                    size: 14
                                    color: Theme.subtext
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - 26
                                    text: modelData.ssid + (modelData.security ? " 󰌾" : "") + " · " + modelData.signal + "%"
                                    font.family: Theme.fontSans
                                    font.pixelSize: 11
                                    color: Theme.text
                                    elide: Text.ElideRight
                                }
                            }

                            Chip {
                                id: owBtn
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                label: "Connect"
                                fontSize: 10
                                chipHeight: 24
                                padX: 8
                                onClicked: {
                                    if (modelData.security && modelData.security !== "--") {
                                        root.wifiPromptSsid = modelData.ssid;
                                        wifiPwInput.text = "";
                                        wifiPwInput.forceActiveFocus();
                                    } else {
                                        NetworkService.connectWifi(modelData.ssid, "");
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // WIRED / VPN: ACTIVE INTERFACE & PROFILES
            Column {
                visible: NetworkService.profiles.length > 0
                width: parent.width
                spacing: 7

                Text {
                    text: "ACTIVE INTERFACE & PROFILES"
                    font.family: Theme.fontSans
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    color: Theme.subtext
                }

                Repeater {
                    model: NetworkService.profiles

                    Card {
                        required property var modelData
                        width: parent.width
                        padX: 10
                        padY: 8

                        Item {
                            width: parent.width
                            height: 28

                            Row {
                                anchors.left: parent.left
                                anchors.right: profBtn.left
                                anchors.rightMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 8

                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: modelData.type.indexOf("ethernet") !== -1 ? "󰈀" : "󰖂"
                                    size: 15
                                    color: modelData.active ? Theme.accent : Theme.subtext
                                }

                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - 26
                                    spacing: 0

                                    Text {
                                        width: parent.width
                                        text: modelData.name
                                        font.family: Theme.fontSans
                                        font.pixelSize: 12
                                        font.weight: modelData.active ? Font.Bold : Font.Medium
                                        color: Theme.text
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        text: (modelData.device ? (modelData.device + " · ") : "") + (modelData.active ? "Active" : "Inactive")
                                        font.family: Theme.fontMono
                                        font.pixelSize: 10
                                        color: modelData.active ? Theme.accent : Theme.subtext
                                    }
                                }
                            }

                            Chip {
                                id: profBtn
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                label: modelData.active ? "Disconnect" : "Connect"
                                active: !!modelData.active
                                fontSize: 10
                                chipHeight: 24
                                padX: 8
                                onClicked: NetworkService.toggleProfile(modelData.name, !!modelData.active)
                            }
                        }
                    }
                }
            }
        }
    }

    // === BLUETOOTH SUBPAGE (Native BluetoothService + Compact Dynamic Empty State) ===
    Column {
        readonly property bool pageActive: root.page === "bluetooth"
        x: pageActive ? 0 : 28
        y: 0
        width: parent.width
        height: parent.height
        opacity: pageActive ? 1.0 : 0.0
        scale: pageActive ? 1.0 : 0.97
        transformOrigin: Item.Center
        visible: opacity > 0.01
        enabled: pageActive
        spacing: 10

        Behavior on x { Anim { type: Anim.SpatialSpring } }
        Behavior on opacity { Anim { type: Anim.FastEffects } }
        Behavior on scale { Anim { type: Anim.PopIn } }

        Item {
            width: parent.width
            height: 32

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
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
                    font.family: Theme.fontSans
                    font.pixelSize: 15
                    font.weight: Font.Bold
                    color: Theme.text
                }
            }

            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                Chip {
                    visible: BluetoothService.hasAdapter && BluetoothService.powered
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "󰑐"
                    label: BluetoothService.scanning ? "Stop Scan" : "Scan"
                    active: BluetoothService.scanning
                    chipHeight: 26
                    fontSize: 11
                    padX: 8
                    onClicked: BluetoothService.toggleScan()
                }

                Switch {
                    visible: BluetoothService.hasAdapter
                    anchors.verticalCenter: parent.verticalCenter
                    checked: BluetoothService.powered
                    onToggled: BluetoothService.togglePower()
                }
            }
        }

        Text {
            visible: BluetoothService.statusMsg !== ""
            width: parent.width
            text: BluetoothService.statusMsg
            font.family: Theme.fontSans
            font.pixelSize: 11
            font.weight: Font.Medium
            color: Theme.accent
            elide: Text.ElideRight
        }

        // Compact Empty / Disabled / No-Adapter state
        Card {
            visible: !BluetoothService.hasAdapter || !BluetoothService.powered || BluetoothService.devices.length === 0
            width: parent.width
            padX: 14
            padY: 18

            Column {
                width: parent.width
                spacing: 8

                Icon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: !BluetoothService.hasAdapter ? "󰂲" : (BluetoothService.powered ? "󰂯" : "󰂲")
                    size: 28
                    color: Theme.subtext
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: !BluetoothService.hasAdapter
                        ? "No Bluetooth adapter found"
                        : (!BluetoothService.powered ? "Bluetooth is turned off" : "No Bluetooth devices found")
                    font.family: Theme.fontSans
                    font.pixelSize: 13
                    font.weight: Font.Bold
                    color: Theme.text
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: !BluetoothService.hasAdapter
                        ? "Check BlueZ service or connect a Bluetooth adapter."
                        : (!BluetoothService.powered
                           ? "Enable Bluetooth to connect headphones, controllers, or phones."
                           : "Put your device in pairing mode and run a 15-second scan.")
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    color: Theme.subtext
                }

                Chip {
                    visible: BluetoothService.hasAdapter
                    anchors.horizontalCenter: parent.horizontalCenter
                    icon: BluetoothService.powered ? "󰑐" : "󰂯"
                    label: BluetoothService.powered ? (BluetoothService.scanning ? "Scanning..." : "Scan for Devices") : "Enable Bluetooth"
                    active: true
                    chipHeight: 28
                    padX: 12
                    onClicked: {
                        if (!BluetoothService.powered)
                            BluetoothService.togglePower();
                        else
                            BluetoothService.toggleScan();
                    }
                }
            }
        }

        // Devices List
        ListView {
            visible: BluetoothService.hasAdapter && BluetoothService.powered && BluetoothService.devices.length > 0
            width: parent.width
            height: Math.max(60, parent.height - (BluetoothService.statusMsg !== "" ? 64 : 42))
            spacing: 6
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: BluetoothService.devices

            delegate: Card {
                required property var modelData
                width: ListView.view.width
                padX: 11
                padY: 9

                Item {
                    width: parent.width
                    height: 36

                    Row {
                        anchors.left: parent.left
                        anchors.right: btActChip.left
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 10

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 30
                            height: 30
                            radius: 15
                            color: modelData.connected ? Theme.accentTint : Theme.alpha(Theme.surfaceHighest, 0.72)
                            border.width: 1
                            border.color: modelData.connected ? Theme.accentBorder : Theme.borderSoft

                            Icon {
                                anchors.centerIn: parent
                                text: modelData.glyph || "󰂯"
                                size: 14
                                color: modelData.connected ? Theme.accent : Theme.subtext
                            }
                        }

                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 42
                            spacing: 1

                            Text {
                                width: parent.width
                                text: modelData.name || modelData.mac
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: modelData.connected ? Font.Bold : Font.Medium
                                color: Theme.text
                                elide: Text.ElideRight
                            }

                            Text {
                                text: modelData.status + (modelData.battery >= 0 ? (" · 󰁹 " + modelData.battery + "%") : "")
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                                color: modelData.connected ? Theme.accent : Theme.subtext
                            }
                        }
                    }

                    Chip {
                        id: btActChip
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        label: modelData.connected ? "Disconnect" : (modelData.paired ? "Connect" : "Pair")
                        active: !!modelData.connected
                        fontSize: 11
                        chipHeight: 26
                        padX: 9
                        onClicked: BluetoothService.deviceAction(modelData.mac, !!modelData.connected, !!modelData.paired, modelData.name)
                    }
                }
            }
        }
    }

    // === KDE CONNECT / SEND FILES SUBPAGE ===
    Column {
        readonly property bool pageActive: root.page === "kdeconnect"
        x: pageActive ? 0 : 28
        y: 0
        width: parent.width
        height: parent.height
        opacity: pageActive ? 1.0 : 0.0
        scale: pageActive ? 1.0 : 0.97
        transformOrigin: Item.Center
        visible: opacity > 0.01
        enabled: pageActive
        spacing: 10

        Behavior on x { Anim { type: Anim.SpatialSpring } }
        Behavior on opacity { Anim { type: Anim.FastEffects } }
        Behavior on scale { Anim { type: Anim.PopIn } }

        Item {
            width: parent.width
            height: 30

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                Chip {
                    icon: "󰅁"
                    label: "Back"
                    chipHeight: 28
                    onClicked: root.page = "main"
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "KDE Connect"
                    font.family: Theme.fontFamily
                    font.pixelSize: 15
                    font.weight: Font.Bold
                    color: Theme.text
                }
            }

            Chip {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                icon: "󰑐"
                label: KdeConnectService.busy ? "Scanning" : "Refresh"
                active: KdeConnectService.busy
                chipHeight: 26
                padX: 8
                fontSize: 11
                onClicked: KdeConnectService.refresh(true)
            }
        }

        // Action feedback banner
        Text {
            visible: KdeConnectService.statusMsg !== ""
            width: parent.width
            text: KdeConnectService.statusMsg
            font.family: Theme.fontFamily
            font.pixelSize: 11
            font.weight: Font.Medium
            color: Theme.accent
            elide: Text.ElideRight
        }

        // Prominent floating Phone Drop Zone launcher
        Chip {
            width: parent.width
            icon: "󰕒"
            label: "Open Drop Zone"
            active: true
            fontSize: 12
            chipHeight: 34
            padX: 12
            onClicked: {
                root.closeRequested();
                root.openDropZone();
            }
        }

        // Empty / unavailable state
        Card {
            visible: KdeConnectService.devices.length === 0
            width: parent.width
            padX: 14
            padY: 22

            Column {
                width: parent.width
                spacing: 8

                Icon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "󰄜"
                    size: 28
                    color: Theme.subtext
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: KdeConnectService.available ? "No paired KDE Connect devices" : "kdeconnect-cli is not installed"
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    color: Theme.text
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: "Pair your phone in KDE Connect and make sure both devices are on the same network."
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    color: Theme.subtext
                }

                Chip {
                    anchors.horizontalCenter: parent.horizontalCenter
                    icon: "󰑐"
                    label: "Refresh Devices"
                    active: true
                    chipHeight: 28
                    padX: 12
                    onClicked: KdeConnectService.refresh(true)
                }
            }
        }

        // Paired devices list with Send File(s), Send Clipboard, Ping & Ring
        ListView {
            visible: KdeConnectService.devices.length > 0
            width: parent.width
            height: Math.max(58, parent.height - (KdeConnectService.statusMsg !== "" ? 108 : 84))
            spacing: 8
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: KdeConnectService.devices

            delegate: Card {
                id: kdcCard
                required property var modelData
                width: ListView.view.width
                padX: 12
                padY: 11

                Column {
                    width: parent.width
                    spacing: 10

                    Item {
                        width: parent.width
                        height: 32

                        Row {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 9

                            Rectangle {
                                width: 32
                                height: 32
                                radius: 16
                                color: kdcCard.modelData.reachable ? Theme.accentTint : Theme.alpha(Theme.surfaceHighest, 0.7)
                                border.width: 1
                                border.color: kdcCard.modelData.reachable ? Theme.accentBorder : Theme.borderSoft

                                Icon {
                                    anchors.centerIn: parent
                                    text: "󰄜"
                                    size: 15
                                    color: kdcCard.modelData.reachable ? Theme.accent : Theme.subtext
                                }
                            }

                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 1

                                Text {
                                    text: kdcCard.modelData.name || "Device"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                    font.weight: Font.Bold
                                    color: Theme.text
                                }

                                Text {
                                    text: (kdcCard.modelData.reachable ? "Online" : "Offline")
                                        + (kdcCard.modelData.battery >= 0 ? (" · 󰁹 " + kdcCard.modelData.battery + "%") : "")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                    color: kdcCard.modelData.reachable ? Theme.accent : Theme.subtext
                                }
                            }
                        }

                        Rectangle {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            height: 20
                            width: kdcBadge.implicitWidth + 12
                            radius: Theme.radiusPill
                            color: kdcCard.modelData.reachable ? Theme.accentTint : Theme.alpha(Theme.surfaceHighest, 0.6)
                            border.width: 1
                            border.color: kdcCard.modelData.reachable ? Theme.accentBorder : Theme.borderSoft

                            Text {
                                id: kdcBadge
                                anchors.centerIn: parent
                                text: kdcCard.modelData.reachable ? "Connected" : "Unreachable"
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: kdcCard.modelData.reachable ? Theme.accent : Theme.subtext
                            }
                        }
                    }

                    // Device action buttons (2x2 clean grid when reachable)
                    Grid {
                        visible: !!kdcCard.modelData.reachable
                        width: parent.width
                        columns: 2
                        columnSpacing: 6
                        rowSpacing: 6

                        readonly property int btnW: Math.floor((width - 6) / 2)

                        Chip {
                            width: parent.btnW
                            icon: "󰕒"
                            label: "Send File(s)"
                            active: true
                            fontSize: 11
                            chipHeight: 30
                            padX: 8
                            onClicked: {
                                root.closeRequested();
                                KdeConnectService.sendFiles(kdcCard.modelData.id, kdcCard.modelData.name);
                            }
                        }

                        Chip {
                            width: parent.btnW
                            icon: "󰅌"
                            label: "Send Clipboard"
                            fontSize: 11
                            chipHeight: 30
                            padX: 8
                            onClicked: KdeConnectService.sendClipboard(kdcCard.modelData.id, kdcCard.modelData.name)
                        }

                        Chip {
                            width: parent.btnW
                            icon: "󰂚"
                            label: "Ping"
                            fontSize: 11
                            chipHeight: 28
                            padX: 8
                            onClicked: KdeConnectService.pingDevice(kdcCard.modelData.id, kdcCard.modelData.name)
                        }

                        Chip {
                            width: parent.btnW
                            icon: "󰀠"
                            label: "Ring Phone"
                            fontSize: 11
                            chipHeight: 28
                            padX: 8
                            onClicked: KdeConnectService.ringDevice(kdcCard.modelData.id, kdcCard.modelData.name)
                        }
                    }
                }
            }
        }
    }

    // ==================== TAILSCALE VPN & TAILDROP SUBPAGE ====================
    Column {
        readonly property bool pageActive: root.page === "tailscale"
        anchors.fill: parent
        spacing: 10
        opacity: pageActive ? 1.0 : 0.0
        x: pageActive ? 0 : 28
        visible: opacity > 0.01
        enabled: pageActive

        Behavior on opacity { Anim { type: Anim.FastEffects } }
        Behavior on x { Anim { type: Anim.DefaultSpatial } }

        Item {
            width: parent.width
            height: 30

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                Chip {
                    icon: "󰅁"
                    label: "Back"
                    chipHeight: 28
                    onClicked: root.page = "main"
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "VPN"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fs(15)
                    font.weight: Font.Bold
                    color: Theme.text
                }
            }

            Chip {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                icon: "󰑐"
                label: "Refresh"
                fontSize: 11
                chipHeight: 26
                padX: 9
                onClicked: TailscaleService.refresh()
            }
        }

        Text {
            visible: TailscaleService.statusMsg !== ""
            width: parent.width
            text: TailscaleService.statusMsg
            font.family: Theme.fontFamily
            font.pixelSize: 11
            font.weight: Font.Medium
            color: Theme.accent
            elide: Text.ElideRight
        }

        // Local Node Status, 100.x IP (Copyable) & Taildrop Actions
        Card {
            width: parent.width
            padX: 12
            padY: 11

            Column {
                width: parent.width
                spacing: 9

                Item {
                    width: parent.width
                    height: 32

                    Row {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 9

                        Rectangle {
                            width: 30
                            height: 30
                            radius: 15
                            color: TailscaleService.connected ? Theme.accent : Theme.alpha(Theme.surfaceHighest, 0.78)

                            Icon {
                                anchors.centerIn: parent
                                text: "󰖂"
                                size: 15
                                color: TailscaleService.connected ? Theme.fgAccent : Theme.subtext
                            }
                        }

                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 1

                            Text {
                                text: TailscaleService.selfIp !== "" ? TailscaleService.selfIp : (TailscaleService.connected ? "Connected" : "Disconnected")
                                font.family: Theme.fontMono
                                font.pixelSize: Theme.fs(13)
                                font.weight: Font.Bold
                                color: Theme.text
                            }

                            Text {
                                text: (TailscaleService.tailnetName !== "" ? (TailscaleService.tailnetName + " · ") : "")
                                    + TailscaleService.summary
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                color: TailscaleService.connected ? Theme.accent : Theme.subtext
                                elide: Text.ElideRight
                                width: 170
                            }
                        }
                    }

                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 5

                        Chip {
                            visible: TailscaleService.selfIp !== ""
                            icon: "󰆏"
                            label: "Copy"
                            fontSize: 10
                            iconSize: 11
                            chipHeight: 26
                            padX: 7
                            onClicked: TailscaleService.copySelfIp()
                        }

                        Chip {
                            icon: TailscaleService.connected ? "󰅖" : "󰐊"
                            label: TailscaleService.busy ? "..." : (TailscaleService.connected ? "Off" : "On")
                            active: TailscaleService.connected
                            fontSize: 10
                            iconSize: 11
                            chipHeight: 26
                            padX: 8
                            onClicked: TailscaleService.toggle()
                        }
                    }
                }

                // Taildrop Quick Actions (Receive to ~/Downloads & Send File)
                Row {
                    width: parent.width
                    spacing: 8

                    readonly property int halfBtnW: Math.floor((width - 8) / 2)

                    Chip {
                        width: parent.halfBtnW
                        icon: "󰇚"
                        label: "Receive Taildrop"
                        active: TailscaleService.connected
                        fontSize: 11
                        chipHeight: 30
                        padX: 9
                        onClicked: TailscaleService.receiveFiles()
                    }

                    Chip {
                        width: parent.halfBtnW
                        icon: "󰑊"
                        label: "Send File"
                        fontSize: 11
                        chipHeight: 30
                        padX: 9
                        onClicked: {
                            root.closeRequested();
                            TailscaleService.pickAndSendFiles("");
                        }
                    }
                }
            }
        }

        // Empty / unavailable peers state
        Card {
            visible: TailscaleService.peers.length === 0
            width: parent.width
            padX: 14
            padY: 18

            Column {
                width: parent.width
                spacing: 6

                Icon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "󰖂"
                    size: 24
                    color: Theme.subtext
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: TailscaleService.available ? "No Tailnet peers found" : "tailscale CLI not found"
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    color: Theme.text
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: TailscaleService.connected ? "Connect another device to your tailnet to use Taildrop." : "Toggle Tailscale On to discover peers."
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                    color: Theme.subtext
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    width: parent.width
                }
            }
        }

        // Tailnet Peers List (Online peers first with 1-click Taildrop Send)
        ListView {
            visible: TailscaleService.peers.length > 0
            width: parent.width
            height: Math.max(54, parent.height - (TailscaleService.statusMsg !== "" ? 186 : 162))
            spacing: 6
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: TailscaleService.peers

            delegate: Card {
                id: peerCard
                required property var modelData
                width: ListView.view.width
                padX: 10
                padY: 8

                Item {
                    width: parent.width
                    height: 36

                    Row {
                        anchors.left: parent.left
                        anchors.right: peerSendBtn.visible ? peerSendBtn.left : peerOffLbl.left
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 9

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 28
                            height: 28
                            radius: 14
                            color: peerCard.modelData.online ? Theme.accentTint : Theme.alpha(Theme.surfaceHighest, 0.55)
                            border.width: 1
                            border.color: peerCard.modelData.online ? Theme.accentBorder : Theme.borderSoft

                            Icon {
                                anchors.centerIn: parent
                                text: (peerCard.modelData.os === "android" || peerCard.modelData.os === "ios") ? "󰄜" : "󰌢"
                                size: 13
                                color: peerCard.modelData.online ? Theme.accent : Theme.subtext
                            }
                        }

                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(80, parent.width - 40)
                            spacing: 1

                            Text {
                                width: parent.width
                                text: peerCard.modelData.name || "Peer"
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fs(12)
                                font.weight: peerCard.modelData.online ? Font.Bold : Font.Medium
                                color: peerCard.modelData.online ? Theme.text : Theme.subtext
                                elide: Text.ElideRight
                            }

                            Text {
                                width: parent.width
                                text: (peerCard.modelData.ip !== "" ? peerCard.modelData.ip : "No IP")
                                    + (peerCard.modelData.os !== "" ? (" · " + peerCard.modelData.os) : "")
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                                color: Theme.inkFaint
                                elide: Text.ElideRight
                            }
                        }
                    }

                    Chip {
                        id: peerSendBtn
                        visible: !!peerCard.modelData.online && TailscaleService.connected
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        icon: "󰑊"
                        label: "Send"
                        active: true
                        fontSize: 10
                        iconSize: 11
                        chipHeight: 26
                        padX: 8
                        onClicked: {
                            root.closeRequested();
                            TailscaleService.pickAndSendFiles(peerCard.modelData.target);
                        }
                    }

                    Text {
                        id: peerOffLbl
                        visible: !peerSendBtn.visible
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: peerCard.modelData.online ? "Online" : "Offline"
                        font.family: Theme.fontMono
                        font.pixelSize: 10
                        color: Theme.inkFaint
                    }
                }
            }
        }
    }
}
