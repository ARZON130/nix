import QtQuick
import ".."
import "../ui"
import "../services"

Pill {
    id: root

    property string screenName: ""
    property int shownCount: Prefs.workspaceCount
    signal overviewRequested()

    readonly property int activeId: HyprService.workspaceOnScreen(root.screenName)
    readonly property int highestOccupied: {
        let m = root.shownCount;
        for (let i = 1; i <= 10; i++) {
            if (HyprService.isOccupied(i) || i === root.activeId)
                m = Math.max(m, i);
        }
        return m;
    }

    horizontalPadding: 8
    interactive: false

    Row {
        spacing: 4

        Repeater {
            model: root.highestOccupied

            delegate: Rectangle {
                id: wsChip

                required property int index
                readonly property int wsId: index + 1
                readonly property bool isActive: root.activeId === wsId
                readonly property bool isOccupied: HyprService.isOccupied(wsId)

                width: isActive ? 28 : 22
                height: 22
                radius: Theme.radiusPill
                scale: wsMa.pressed ? 0.90 : (wsMa.containsMouse && !isActive ? 1.08 : 1.0)
                color: isActive ? Theme.accent
                     : (wsMa.containsMouse ? Theme.bgHover
                     : (isOccupied ? Theme.alpha(Theme.secondary, 0.22) : "transparent"))
                border.width: (!isActive && isOccupied) ? 1 : 0
                border.color: Theme.alpha(Theme.secondary, 0.35)

                Behavior on width {
                    NumberAnimation { duration: Theme.animNormal; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveEnter }
                }
                Behavior on scale {
                    NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic }
                }
                Behavior on color {
                    ColorAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic }
                }

                Text {
                    anchors.centerIn: parent
                    text: String(wsChip.wsId)
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                    font.weight: wsChip.isActive ? Font.Bold : Font.Medium
                    color: wsChip.isActive ? Theme.fgAccent
                         : (wsChip.isOccupied ? Theme.text : Theme.alpha(Theme.subtext, 0.55))

                    Behavior on color {
                        ColorAnimation { duration: 150 }
                    }
                }

                // Subtle occupancy pip under inactive occupied workspaces
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 2
                    width: wsChip.isOccupied && !wsChip.isActive ? 4 : 0
                    height: 2
                    radius: 1
                    color: Theme.accent
                    opacity: wsChip.isOccupied && !wsChip.isActive ? 0.85 : 0.0

                    Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                }

                MouseArea {
                    id: wsMa
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: (mouse) => {
                        if (mouse.button === Qt.RightButton)
                            root.overviewRequested();
                        else if (wsChip.isActive)
                            root.overviewRequested();
                        else
                            HyprService.focusWorkspace(wsChip.wsId);
                    }
                    onWheel: (wheel) => {
                        HyprService.stepWorkspace(wheel.angleDelta.y > 0 ? 1 : -1);
                    }
                }
            }
        }
    }
}
