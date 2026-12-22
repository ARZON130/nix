import QtQuick
import ".."
import "../ui"
import "../services"

Pill {
    id: root

    property string screenName: ""
    property int shownCount: 6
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

                width: isActive ? 26 : 22
                height: 22
                radius: Theme.radiusPill
                color: isActive ? Theme.accent
                     : (wsMa.containsMouse ? Theme.bgHover
                     : (isOccupied ? Theme.alpha(Theme.secondary, 0.18) : "transparent"))

                Behavior on width {
                    NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
                }
                Behavior on color {
                    ColorAnimation { duration: 150 }
                }

                Text {
                    anchors.centerIn: parent
                    text: String(wsChip.wsId)
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                    font.weight: wsChip.isActive ? Font.Bold : Font.Medium
                    color: wsChip.isActive ? Theme.fgAccent
                         : (wsChip.isOccupied ? Theme.text : Theme.alpha(Theme.subtext, 0.55))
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
