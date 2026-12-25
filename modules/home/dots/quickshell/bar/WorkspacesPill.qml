import QtQuick
import ".."
import "../ui"
import "../services"

// Unified Workspaces pill: displays active & occupied workspaces and opens
// Workspace Overview directly on any left-click anywhere on the pill.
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

    horizontalPadding: 9
    interactive: true
    onClicked: root.overviewRequested()
    onRightClicked: root.overviewRequested()
    onWheeled: (deltaY) => {
        HyprService.stepWorkspace(deltaY > 0 ? 1 : -1);
    }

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

                anchors.verticalCenter: parent.verticalCenter
                width: isActive ? 28 : 22
                height: 22
                radius: Theme.radiusPill
                color: isActive ? Theme.accent
                     : (isOccupied ? Theme.alpha(Theme.secondary, 0.22) : "transparent")
                border.width: (!isActive && isOccupied) ? 1 : 0
                border.color: Theme.alpha(Theme.secondary, 0.35)

                Behavior on width {
                    Anim { type: Anim.FastSpatial }
                }
                Behavior on color {
                    ColorAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic }
                }

                Text {
                    anchors.centerIn: parent
                    text: String(wsChip.wsId)
                    font.family: Theme.fontMono
                    font.pixelSize: Theme.fs(12)
                    font.weight: wsChip.isActive ? Font.Bold : Font.Medium
                    color: wsChip.isActive ? Theme.fgAccent
                         : (wsChip.isOccupied ? Theme.text : Theme.inkFaint)

                    Behavior on color {
                        ColorAnimation { duration: Theme.animFast }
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

                    Behavior on width { Anim { type: Anim.FastSpatial } }
                    Behavior on opacity { Anim { type: Anim.FastEffects } }
                }
            }
        }

        // Discreet overview cue glyph at the trailing edge of the pill
        Icon {
            anchors.verticalCenter: parent.verticalCenter
            leftPadding: 2
            text: "󰕰"
            size: 12
            color: Theme.inkFaint
        }
    }
}
