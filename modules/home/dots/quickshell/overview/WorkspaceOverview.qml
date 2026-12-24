import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import ".."
import "../ui"
import "../services"

// Workspace Overview (Workspaces 1-10 with event-driven HyprService window tiles + Scratchpads section).
PanelWindow {
    id: root

    property bool open: false
    signal closeRequested()

    property bool _shown: false
    property bool _revealed: false

    function _syncOpenState() {
        if (root.open) {
            closeTimer.stop();
            if (Prefs.animSpeed === "off") {
                openTimer.stop();
                root._shown = true;
                root._revealed = true;
            } else if (!root._shown) {
                root._revealed = false;
                root._shown = true;
                openTimer.restart();
            } else {
                root._revealed = true;
            }
        } else {
            openTimer.stop();
            root._revealed = false;
            if (root._shown) {
                if (Prefs.animSpeed === "off")
                    root._shown = false;
                else
                    closeTimer.restart();
            }
        }
    }

    Component.onCompleted: {
        if (root.open)
            root._syncOpenState();
    }

    Component.onDestruction: {
        openTimer.stop();
        closeTimer.stop();
    }

    onOpenChanged: root._syncOpenState()

    Timer {
        id: openTimer
        interval: 16
        repeat: false
        onTriggered: {
            if (root.open)
                root._revealed = true;
        }
    }

    Timer {
        id: closeTimer
        interval: Theme.animExit + 20
        repeat: false
        onTriggered: {
            if (!root.open)
                root._shown = false;
        }
    }

    visible: root._shown
    color: "transparent"

    WlrLayershell.namespace: "arzon-qs-overview"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    anchors {
        top: true
    }

    margins {
        top: Prefs.barBottom ? 18 : (Prefs.barHeight + Prefs.effectiveTopMargin + 12)
    }

    readonly property var targetScreenObj: {
        const list = Quickshell.screens || [];
        const focused = HyprService.focusedMonitorName;
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].name === focused)
                return list[i];
        }
        return list.length > 0 ? list[0] : null;
    }
    readonly property int screenW: (root.targetScreenObj && root.targetScreenObj.width > 0)
        ? Math.round(root.targetScreenObj.width) : 1920
    readonly property int frameW: Math.min(1120, Math.max(760, root.screenW - 36))

    implicitWidth: root.frameW + 24
    implicitHeight: 544

    HyprlandFocusGrab {
        active: root.open && root._shown
        windows: [root]
        onCleared: {
            if (root.open)
                root.closeRequested();
        }
    }

    Shortcut {
        sequence: "Escape"
        enabled: root.open
        onActivated: root.closeRequested()
    }

    readonly property var scratchpadWindows: root._shown ? HyprService.specialClients() : []

    function resolveIconForClass(cls) {
        const key = String(cls || "").trim();
        if (!key)
            return "";
        const entry = DesktopEntries.heuristicLookup(key);
        if (entry && entry.icon)
            return Quickshell.iconPath(entry.icon, true);
        return "";
    }

    Rectangle {
        id: overviewFrame
        anchors.horizontalCenter: parent.horizontalCenter
        y: root._revealed ? 6 : -14
        width: root.frameW
        height: 520
        radius: Theme.radius + 6
        color: Theme.bg
        border.width: 1
        border.color: Theme.pillBorder
        clip: true
        opacity: root._revealed ? 1.0 : 0.0
        scale: root._revealed ? 1.0 : 0.94
        transformOrigin: Item.Top

        Behavior on y {
            Anim { type: root._revealed ? Anim.SpatialSpring : Anim.FastEffects }
        }
        Behavior on opacity {
            Anim { type: Anim.FastEffects }
        }
        Behavior on scale {
            Anim { type: root._revealed ? Anim.PopIn : Anim.FastEffects }
        }

        Column {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12

            // Header (RowLayout prevents Close button from ever clipping at any font or screen width)
            RowLayout {
                width: parent.width
                height: 30
                spacing: 8

                Icon {
                    Layout.alignment: Qt.AlignVCenter
                    text: "󰕰"
                    size: 16
                    color: Theme.accent
                }

                Text {
                    Layout.alignment: Qt.AlignVCenter
                    text: "Workspace Overview"
                    font.family: Theme.fontFamily
                    font.pixelSize: 15
                    font.weight: Font.Bold
                    color: Theme.text
                }

                Text {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.fillWidth: true
                    text: "· Click workspace or window to focus · Middle-click to close"
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    color: Theme.subtext
                    elide: Text.ElideRight
                }

                Chip {
                    id: closeOverviewBtn
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredWidth: implicitWidth
                    icon: "󰅖"
                    label: "Close"
                    chipHeight: 28
                    padX: 11
                    onClicked: root.closeRequested()
                }
            }

            // 2x5 Workspaces 1..10 live grid
            Grid {
                id: wsGrid
                width: parent.width
                columns: 5
                columnSpacing: 10
                rowSpacing: 10

                readonly property int cardW: Math.floor((width - 40) / 5)
                readonly property int cardH: 154

                Repeater {
                    model: root._shown ? 10 : 0

                    Rectangle {
                        id: wsCard
                        required property int index
                        readonly property int wsId: index + 1
                        readonly property bool isActive: HyprService.activeWorkspaceId === wsId
                        readonly property var wins: root.open ? HyprService.clientsOnWorkspace(wsId) : []

                        width: wsGrid.cardW
                        height: wsGrid.cardH
                        radius: Theme.radius
                        color: isActive ? Theme.alpha(Theme.primaryContainer, 0.34)
                             : (wsCardMa.containsMouse ? Theme.bgHover : Theme.bgTile)
                        border.width: isActive ? 2 : 1
                        border.color: isActive ? Theme.accent : (wsCardMa.containsMouse ? Theme.accentBorder : Theme.borderSoft)
                        clip: true
                        scale: wsCardMa.pressed ? 0.97 : (wsCardMa.containsMouse ? 1.02 : 1.0)

                        Behavior on color { ColorAnimation { duration: Theme.animFast } }
                        Behavior on border.color { ColorAnimation { duration: Theme.animFast } }
                        Behavior on scale { Anim { type: Anim.Jiggle } }

                        MouseArea {
                            id: wsCardMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                HyprService.focusWorkspace(wsCard.wsId);
                                root.closeRequested();
                            }
                        }

                        // Workspace header badge
                        Row {
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.margins: 7
                            spacing: 6
                            z: 3

                            Rectangle {
                                width: 22
                                height: 18
                                radius: Theme.radiusPill
                                color: wsCard.isActive ? Theme.accent : Theme.alpha(Theme.surfaceHighest, 0.9)

                                Text {
                                    anchors.centerIn: parent
                                    text: String(wsCard.wsId)
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                    color: wsCard.isActive ? Theme.fgAccent : Theme.text
                                }
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: wsCard.wins.length > 0 ? (wsCard.wins.length + (wsCard.wins.length === 1 ? " window" : " windows")) : "Empty"
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                color: wsCard.isActive ? Theme.accent : Theme.subtext
                            }
                        }

                        // Empty indicator
                        Text {
                            visible: wsCard.wins.length === 0
                            anchors.centerIn: parent
                            text: String(wsCard.wsId)
                            font.family: Theme.fontFamily
                            font.pixelSize: 28
                            font.weight: Font.Bold
                            color: Theme.alpha(Theme.subtext, 0.22)
                        }

                        // Window tiles inside workspace card (event-driven HyprService clients)
                        Grid {
                            id: winGrid
                            visible: wsCard.wins.length > 0
                            anchors.fill: parent
                            anchors.topMargin: 28
                            anchors.leftMargin: 6
                            anchors.rightMargin: 6
                            anchors.bottomMargin: 6
                            columns: wsCard.wins.length <= 1 ? 1 : 2
                            columnSpacing: 4
                            rowSpacing: 4

                            readonly property int maxShown: Math.min(4, wsCard.wins.length)
                            readonly property int rowCount: Math.max(1, Math.ceil(maxShown / columns))
                            readonly property int cellW: Math.floor((width - (columns - 1) * 4) / columns)
                            readonly property int cellH: Math.floor((height - (rowCount - 1) * 4) / rowCount)

                            Repeater {
                                model: wsCard.wins.slice(0, 4)

                                Rectangle {
                                    id: winTile
                                    required property var modelData
                                    readonly property string winAddr: modelData && modelData.address ? String(modelData.address) : ""
                                    readonly property string winClass: modelData ? String(modelData.class || modelData.initialClass || modelData.title || "Window") : "Window"
                                    readonly property string winTitle: modelData ? String(modelData.title || modelData.initialTitle || winClass) : winClass
                                    readonly property string winIcon: root.resolveIconForClass(winClass)
                                    readonly property bool isFocusedWin: HyprService.normalizeAddress(winAddr) !== ""
                                        && HyprService.normalizeAddress(winAddr) === HyprService.activeAddress

                                    width: winGrid.cellW
                                    height: winGrid.cellH
                                    radius: 6
                                    color: isFocusedWin ? Theme.alpha(Theme.primaryContainer, 0.42) : Theme.surfaceLow
                                    border.width: 1
                                    border.color: (winMa.containsMouse || isFocusedWin) ? Theme.accent : Theme.borderSoft
                                    clip: true

                                    // Crisp centered app icon (with Nerd Font fallback)
                                    Item {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.bottom: titleBar.top

                                        Image {
                                            id: tileIconImg
                                            anchors.centerIn: parent
                                            width: Math.min(28, Math.max(16, Math.round(parent.height * 0.56)))
                                            height: width
                                            visible: winTile.winIcon !== ""
                                            source: winTile.winIcon
                                            sourceSize.width: 48
                                            sourceSize.height: 48
                                            asynchronous: true
                                            cache: true
                                            smooth: true
                                        }

                                        Icon {
                                            anchors.centerIn: parent
                                            visible: winTile.winIcon === "" || tileIconImg.status !== Image.Ready
                                            text: "󰖯"
                                            size: 16
                                            color: winTile.isFocusedWin ? Theme.accent : Theme.subtext
                                        }
                                    }

                                    // Bottom window title pill
                                    Rectangle {
                                        id: titleBar
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        height: 19
                                        color: Theme.alpha(Theme.surface, 0.84)

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.leftMargin: 5
                                            anchors.rightMargin: 5
                                            text: winTile.winTitle
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 9
                                            color: (winMa.containsMouse || winTile.isFocusedWin) ? Theme.accent : Theme.text
                                            elide: Text.ElideRight
                                        }
                                    }

                                    MouseArea {
                                        id: winMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: (mouse) => {
                                            if (mouse.button === Qt.MiddleButton) {
                                                HyprService.closeWindow(winTile.winAddr);
                                            } else {
                                                HyprService.focusWindow(winTile.winAddr);
                                                root.closeRequested();
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Scratchpads section underneath
            Card {
                width: parent.width
                height: 118
                padX: 12
                padY: 10

                Column {
                    width: parent.width
                    spacing: 8

                    RowLayout {
                        width: parent.width
                        spacing: 8

                        Icon {
                            Layout.alignment: Qt.AlignVCenter
                            text: "󰆍"
                            size: 14
                            color: Theme.tertiary
                        }

                        Text {
                            Layout.alignment: Qt.AlignVCenter
                            Layout.fillWidth: true
                            text: "SCRATCHPADS"
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            color: Theme.subtext
                            elide: Text.ElideRight
                        }

                        Chip {
                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: implicitWidth
                            icon: "󰆍"
                            label: "Toggle Term"
                            chipHeight: 24
                            padX: 10
                            fontSize: 11
                            onClicked: {
                                HyprService.toggleSpecial("term");
                                root.closeRequested();
                            }
                        }
                    }

                    Text {
                        visible: root.scratchpadWindows.length === 0
                        text: "No hidden scratchpad windows right now — press Toggle Term or Super+Shift+Return."
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        color: Theme.subtext
                    }

                    Row {
                        visible: root.scratchpadWindows.length > 0
                        spacing: 8

                        Repeater {
                            model: root.scratchpadWindows.slice(0, 6)

                            Rectangle {
                                id: spCard
                                required property var modelData
                                readonly property string spAddr: modelData && modelData.address ? String(modelData.address) : ""
                                readonly property string spWs: (modelData && modelData.workspace && modelData.workspace.name)
                                    ? String(modelData.workspace.name) : "special:term"
                                readonly property string spClass: modelData ? String(modelData.class || modelData.initialClass || spWs) : spWs
                                readonly property string spTitle: (modelData && modelData.title) ? String(modelData.title) : spClass
                                readonly property string spIcon: root.resolveIconForClass(spClass)

                                width: 170
                                height: 64
                                radius: Theme.radiusSm
                                color: Theme.surfaceLow
                                border.width: 1
                                border.color: spMa.containsMouse ? Theme.accent : Theme.borderSoft
                                clip: true

                                Item {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.bottom: spBar.top

                                    Image {
                                        id: spIconImg
                                        anchors.centerIn: parent
                                        width: 24
                                        height: 24
                                        visible: spCard.spIcon !== ""
                                        source: spCard.spIcon
                                        sourceSize.width: 48
                                        sourceSize.height: 48
                                        asynchronous: true
                                        cache: true
                                        smooth: true
                                    }

                                    Icon {
                                        anchors.centerIn: parent
                                        visible: spCard.spIcon === "" || spIconImg.status !== Image.Ready
                                        text: "󰆍"
                                        size: 16
                                        color: Theme.tertiary
                                    }
                                }

                                Rectangle {
                                    id: spBar
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    height: 20
                                    color: Theme.alpha(Theme.surface, 0.84)

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.leftMargin: 6
                                        anchors.rightMargin: 6
                                        text: spCard.spTitle
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                        color: Theme.text
                                        elide: Text.ElideRight
                                    }
                                }

                                MouseArea {
                                    id: spMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        HyprService.toggleSpecial(spCard.spWs);
                                        root.closeRequested();
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
