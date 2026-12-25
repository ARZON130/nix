import QtQuick
import ".."
import "../ui"
import "../services"

// Animated screen recording indicator pill (inspired by Lucid Clock recChip):
// Only visible while HardwareService.recOn is true; enters/exits with smooth width, scale & opacity.
// Displays a pulsing alert dot + live MM:SS timer. Left-click stops recording; right-click opens Control Center.
Item {
    id: root

    property bool active: HardwareService.recOn
    property bool dimmed: false

    signal stopRequested()
    signal openControlRequested()

    readonly property int targetWidth: pillBg.implicitWidth

    implicitWidth: root.active ? root.targetWidth : 0
    implicitHeight: Prefs.barHeight
    width: implicitWidth
    height: implicitHeight
    clip: true

    opacity: (root.active && !root.dimmed) ? 1.0 : 0.0
    scale: root.active ? 1.0 : 0.86
    transformOrigin: Item.Center
    visible: opacity > 0.01 || implicitWidth > 0.5

    Behavior on implicitWidth {
        Anim { type: root.active ? Anim.SpatialSpring : Anim.FastEffects; duration: root.active ? Theme.durSpatialSpring : Theme.animExit }
    }

    Behavior on opacity {
        Anim { type: Anim.FastEffects }
    }

    Behavior on scale {
        Anim { type: root.active ? Anim.PopIn : Anim.FastEffects }
    }

    Rectangle {
        id: pillBg

        anchors.verticalCenter: parent.verticalCenter
        anchors.right: parent.right
        implicitWidth: recRow.implicitWidth + 20
        implicitHeight: Prefs.barFull ? Math.max(24, Prefs.barHeight - 10) : Prefs.barHeight
        width: implicitWidth
        height: implicitHeight

        readonly property int pillRad: Prefs.barFull
            ? Math.round(height / 2)
            : (Prefs.barCapsule
                ? Math.min(Theme.radius, Math.round(height * 0.42))
                : Math.min(Theme.radius, Math.round(height / 2)))

        topLeftRadius: (Prefs.barCapsule && !Prefs.barBottom) ? 0 : pillRad
        topRightRadius: (Prefs.barCapsule && !Prefs.barBottom) ? 0 : pillRad
        bottomLeftRadius: (Prefs.barCapsule && Prefs.barBottom) ? 0 : pillRad
        bottomRightRadius: (Prefs.barCapsule && Prefs.barBottom) ? 0 : pillRad

        color: ma.containsMouse
            ? Theme.alpha(Theme.error, 0.30)
            : Theme.alpha(Theme.error, 0.18)
        border.width: 1
        border.color: ma.containsMouse
            ? Theme.error
            : Theme.alpha(Theme.error, 0.62)
        scale: ma.pressed ? 0.94 : (ma.containsMouse ? 1.04 : 1.0)

        Behavior on color {
            ColorAnimation { duration: 150 }
        }
        Behavior on border.color {
            ColorAnimation { duration: 150 }
        }
        Behavior on scale {
            Anim { type: Anim.Jiggle }
        }

        Row {
            id: recRow
            anchors.centerIn: parent
            spacing: 6

            // Pulsing recording dot (Lucid-style)
            Rectangle {
                id: pulseDot
                anchors.verticalCenter: parent.verticalCenter
                width: 8
                height: 8
                radius: 4
                color: Theme.error

                SequentialAnimation on opacity {
                    running: root.active && root.visible && !HyprService.activeFullscreen && !HardwareService.gameMode && !HyprService.screenLocked
                    loops: Animation.Infinite
                    onRunningChanged: {
                        if (!running)
                            pulseDot.opacity = 1.0;
                    }

                    NumberAnimation {
                        to: 0.25
                        duration: 700
                        easing.type: Easing.InOutSine
                    }

                    NumberAnimation {
                        to: 1.0
                        duration: 700
                        easing.type: Easing.InOutSine
                    }
                }
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "REC"
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fs(10)
                font.weight: Font.Bold
                color: Theme.error
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: HardwareService.recElapsed
                font.family: Theme.fontMono
                font.pixelSize: Theme.fs(12)
                font.weight: Font.Bold
                color: Theme.text
            }
        }

        StateLayer {
            hovered: ma.containsMouse
            pressed: ma.pressed
            tint: Theme.error
            topLeftRadius: pillBg.topLeftRadius
            topRightRadius: pillBg.topRightRadius
            bottomLeftRadius: pillBg.bottomLeftRadius
            bottomRightRadius: pillBg.bottomRightRadius
        }

        MouseArea {
            id: ma
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            onClicked: (mouse) => {
                if (mouse.button === Qt.RightButton)
                    root.openControlRequested();
                else
                    root.stopRequested();
            }
        }
    }
}
