import QtQuick
import ".."
import "../ui"
import "../services"

// Pro Workspaces bar pill with continuous sliding active-workspace capsule indicator:
// - Background sliding pill glides smoothly (x + width via Anim.FastSpatial, zero binding loops
//   even as highestOccupied grows/shrinks).
// - Left-click a workspace number to switch directly; right-click or click the overview icon to open Overview;
//   mouse wheel cycles ±1 workspace on the active monitor.
Pill {
    id: root

    property string screenName: ""
    property int shownCount: Prefs.workspaceCount
    signal overviewRequested()

    readonly property bool reducedMotion: Theme.animScale <= 0.001 || HardwareService.gameMode
    readonly property int activeId: HyprService.workspaceOnScreen(root.screenName)
    readonly property int highestOccupied: {
        let m = Math.max(1, root.shownCount);
        for (let i = 1; i <= 10; i++) {
            if (HyprService.isOccupied(i) || HyprService.isUrgent(i) || i === root.activeId)
                m = Math.max(m, i);
        }
        return m;
    }

    readonly property int inactiveW: 22
    readonly property int activeW: 30
    readonly property int slotH: 22
    readonly property int slotSpacing: 4
    readonly property int activeIdx: Math.max(0, Math.min(root.highestOccupied - 1, root.activeId - 1))
    readonly property bool hasValidActive: root.activeId >= 1 && root.activeId <= root.highestOccupied

    horizontalPadding: 7
    interactive: false

    Row {
        id: outerRow
        spacing: 4

        // Track containing the continuous sliding active indicator behind the workspace slots
        Item {
            id: wsTrack
            anchors.verticalCenter: parent.verticalCenter
            width: Math.ceil(wsRow.implicitWidth)
            height: root.slotH

            // Continuous gliding active pill (deterministic x = activeIdx * (inactiveW + slotSpacing))
            Rectangle {
                id: activeIndicator
                z: 0
                visible: root.hasValidActive
                x: root.activeIdx * (root.inactiveW + root.slotSpacing)
                y: 0
                width: root.activeW
                height: root.slotH
                radius: Theme.radiusPill
                color: Theme.accent

                Behavior on x {
                    enabled: !root.reducedMotion
                    Anim { type: Anim.FastSpatial }
                }
                Behavior on width {
                    enabled: !root.reducedMotion
                    Anim { type: Anim.FastSpatial }
                }
            }

            Row {
                id: wsRow
                z: 1
                spacing: root.slotSpacing
                height: root.slotH

                Repeater {
                    model: root.highestOccupied

                    delegate: Rectangle {
                        id: wsChip

                        required property int index
                        readonly property int wsId: index + 1
                        readonly property bool isActive: root.activeId === wsId
                        readonly property bool isOccupied: HyprService.isOccupied(wsId)
                        readonly property bool isUrgent: HyprService.isUrgent(wsId) && !isActive

                        anchors.verticalCenter: parent.verticalCenter
                        width: isActive ? root.activeW : root.inactiveW
                        height: root.slotH
                        radius: Theme.radiusPill
                        color: isActive
                            ? "transparent"
                            : (isUrgent
                                ? Theme.alpha(Theme.error, 0.22)
                                : (wsMa.containsMouse
                                    ? Theme.bgHover
                                    : (isOccupied ? Theme.alpha(Theme.secondary, 0.20) : "transparent")))
                        border.width: (!isActive && (isUrgent || isOccupied)) ? 1 : 0
                        border.color: isUrgent
                            ? Theme.error
                            : (wsMa.containsMouse ? Theme.accentBorder : Theme.alpha(Theme.secondary, 0.34))
                        clip: true

                        Behavior on width {
                            enabled: !root.reducedMotion
                            Anim { type: Anim.FastSpatial }
                        }
                        Behavior on color {
                            ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast; easing.type: Easing.OutCubic }
                        }

                        StateLayer {
                            id: wsState
                            autoRipple: false
                            hovered: wsMa.containsMouse
                            pressed: wsMa.pressed
                            radius: wsChip.radius
                            tint: wsChip.isActive ? Theme.fgAccent : (wsChip.isUrgent ? Theme.error : Theme.accent)
                            z: 1
                        }

                        Text {
                            anchors.centerIn: parent
                            z: 2
                            text: String(wsChip.wsId)
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.fs(12)
                            font.weight: (wsChip.isActive || wsChip.isUrgent)
                                ? Font.Bold
                                : (wsChip.isOccupied ? Font.DemiBold : Font.Medium)
                            color: wsChip.isActive
                                ? Theme.fgAccent
                                : (wsChip.isUrgent
                                    ? Theme.error
                                    : (wsChip.isOccupied
                                        ? Theme.text
                                        : Theme.alpha(Theme.text, wsMa.containsMouse ? 0.96 : 0.72)))

                            Behavior on color {
                                ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast }
                            }
                        }

                        // Subtle occupancy / urgent pip under inactive workspaces
                        Rectangle {
                            z: 2
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 2
                            width: (!wsChip.isActive && (wsChip.isOccupied || wsChip.isUrgent)) ? (wsChip.isUrgent ? 6 : 4) : 0
                            height: 2
                            radius: 1
                            color: wsChip.isUrgent ? Theme.error : Theme.accent
                            opacity: (!wsChip.isActive && (wsChip.isOccupied || wsChip.isUrgent)) ? 0.88 : 0.0

                            Behavior on width { enabled: !root.reducedMotion; Anim { type: Anim.FastSpatial } }
                            Behavior on opacity { enabled: !root.reducedMotion; Anim { type: Anim.FastEffects } }
                        }

                        MouseArea {
                            id: wsMa
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            cursorShape: Qt.PointingHandCursor
                            onPressed: (mouse) => {
                                if (mouse.button === Qt.LeftButton)
                                    wsState.triggerRipple(mouse.x, mouse.y);
                            }
                            onClicked: (mouse) => {
                                if (mouse.button === Qt.RightButton)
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

        // Discreet interactive Overview trigger button at the trailing edge
        Rectangle {
            id: ovBtn
            anchors.verticalCenter: parent.verticalCenter
            width: 22
            height: root.slotH
            radius: Theme.radiusPill
            color: ovMa.pressed ? Theme.accentTint : (ovMa.containsMouse ? Theme.bgHover : "transparent")
            clip: true

            Behavior on color {
                ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast }
            }

            StateLayer {
                id: ovState
                autoRipple: false
                hovered: ovMa.containsMouse
                pressed: ovMa.pressed
                radius: ovBtn.radius
                tint: Theme.accent
            }

            Icon {
                anchors.centerIn: parent
                text: "󰕰"
                size: 12
                color: ovMa.containsMouse ? Theme.accent : Theme.alpha(Theme.text, 0.74)
            }

            MouseArea {
                id: ovMa
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onPressed: (mouse) => ovState.triggerRipple(mouse.x, mouse.y)
                onClicked: root.overviewRequested()
                onWheel: (wheel) => {
                    HyprService.stepWorkspace(wheel.angleDelta.y > 0 ? 1 : -1);
                }
            }
        }
    }
}
