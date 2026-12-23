import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import ".."
import "../ui"
import "../services"

// Live Workspace Overview (Workspaces 1-10 with ScreencopyView live window previews + Scratchpads section).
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

    implicitWidth: 1128
    implicitHeight: 532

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

    readonly property var scratchpadWindows: root._shown ? HyprService.specialToplevels() : []

    Rectangle {
        id: overviewFrame
        anchors.horizontalCenter: parent.horizontalCenter
        y: root._revealed ? 4 : -10
        width: 1120
        height: 520
        radius: Theme.radius + 4
        color: Theme.bg
        border.width: 1
        border.color: Theme.pillBorder
        clip: true
        opacity: root._revealed ? 1.0 : 0.0
        scale: root._revealed ? 1.0 : 0.96
        transformOrigin: Item.Top

        Behavior on y {
            NumberAnimation {
                duration: root._revealed ? Theme.animEnter : Theme.animExit
                easing.type: Easing.Bezier
                easing.bezierCurve: root._revealed ? Theme.curveEnter : Theme.curveExit
            }
        }
        Behavior on opacity {
            NumberAnimation {
                duration: root._revealed ? Theme.animNormal : Theme.animExit
                easing.type: Easing.OutCubic
            }
        }
        Behavior on scale {
            NumberAnimation {
                duration: root._revealed ? Theme.animEnter : Theme.animExit
                easing.type: Easing.Bezier
                easing.bezierCurve: root._revealed ? Theme.curveEnter : Theme.curveExit
            }
        }

        Column {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12

            // Header
            Row {
                width: parent.width
                height: 28
                spacing: 8

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "󰕰"
                    size: 16
                    color: Theme.accent
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Workspace Overview"
                    font.family: Theme.fontFamily
                    font.pixelSize: 15
                    font.weight: Font.Bold
                    color: Theme.text
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "· Click workspace or window to focus · Middle-click to close"
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    color: Theme.subtext
                }

                Item {
                    width: Math.max(8, parent.width - 540)
                    height: 1
                }

                Chip {
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "󰅖"
                    label: "Close"
                    chipHeight: 26
                    padX: 9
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
                        readonly property var wins: root.open ? HyprService.toplevelsOnWorkspace(wsId) : []

                        width: wsGrid.cardW
                        height: wsGrid.cardH
                        radius: Theme.radius
                        color: isActive ? Theme.alpha(Theme.primaryContainer, 0.34)
                             : (wsCardMa.containsMouse ? Theme.bgHover : Theme.bgTile)
                        border.width: isActive ? 2 : 1
                        border.color: isActive ? Theme.accent : (wsCardMa.containsMouse ? Theme.accentBorder : Theme.borderSoft)
                        clip: true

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

                        // Live window ScreencopyView tiles inside workspace card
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
                                    readonly property string winClass: {
                                        if (!modelData) return "";
                                        const o = modelData.lastIpcObject;
                                        return (modelData.wayland && modelData.wayland.appId) || (o && o.class) || modelData.title || "Window";
                                    }

                                    width: winGrid.cellW
                                    height: winGrid.cellH
                                    radius: 6
                                    color: Theme.surfaceLow
                                    border.width: 1
                                    border.color: winMa.containsMouse ? Theme.accent : Theme.borderSoft
                                    clip: true

                                    ScreencopyView {
                                        id: scView
                                        anchors.fill: parent
                                        constraintSize.width: Math.max(40, winTile.width)
                                        constraintSize.height: Math.max(30, winTile.height)
                                        captureSource: (root.open && winTile.modelData && winTile.modelData.wayland) ? winTile.modelData.wayland : null
                                        live: root.open
                                    }

                                    // Fallback label when capture has not produced a frame yet
                                    Text {
                                        visible: !scView.hasContent
                                        anchors.centerIn: parent
                                        width: parent.width - 8
                                        horizontalAlignment: Text.AlignHCenter
                                        text: winTile.winClass
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        color: Theme.subtext
                                        elide: Text.ElideRight
                                    }

                                    // Bottom window title pill
                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        height: 18
                                        color: Theme.alpha(Theme.surface, 0.78)

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.leftMargin: 5
                                            anchors.rightMargin: 5
                                            text: winTile.winClass
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 9
                                            color: winMa.containsMouse ? Theme.accent : Theme.text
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

                    Row {
                        width: parent.width
                        spacing: 8

                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "󰆍"
                            size: 14
                            color: Theme.tertiary
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "SCRATCHPADS"
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            color: Theme.subtext
                        }

                        Item {
                            width: Math.max(8, parent.width - 260)
                            height: 1
                        }

                        Chip {
                            icon: "󰆍"
                            label: "Toggle Term"
                            chipHeight: 24
                            padX: 9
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
                                readonly property string spWs: {
                                    const ws = modelData && (modelData.workspace || (modelData.lastIpcObject ? modelData.lastIpcObject.workspace : null));
                                    return (ws && ws.name) ? String(ws.name) : "special:term";
                                }
                                readonly property string spTitle: (modelData && modelData.title) ? String(modelData.title) : spWs

                                width: 170
                                height: 64
                                radius: Theme.radiusSm
                                color: Theme.surfaceLow
                                border.width: 1
                                border.color: spMa.containsMouse ? Theme.accent : Theme.borderSoft
                                clip: true

                                ScreencopyView {
                                    anchors.fill: parent
                                    constraintSize.width: spCard.width
                                    constraintSize.height: spCard.height
                                    captureSource: (root.open && spCard.modelData && spCard.modelData.wayland) ? spCard.modelData.wayland : null
                                    live: root.open
                                }

                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    height: 20
                                    color: Theme.alpha(Theme.surface, 0.82)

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
