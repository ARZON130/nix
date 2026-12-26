import QtQuick
import ".."
import "../ui"
import "../services"

// System status cluster: live PipeWire volume (Boost-aware) + Control Center + Power trigger
// with smooth hover/press micro-animations.
Pill {
    id: root

    property string activePanel: ""

    signal openAudio()
    signal openControl()
    signal openSettings()
    signal openPower()

    readonly property bool reducedMotion: Theme.animScale <= 0.001 || HardwareService.gameMode
    readonly property bool muted: AudioService.masterMuted
    readonly property int volPct: AudioService.masterVolumePct
    readonly property bool over100: AudioService.over100

    horizontalPadding: 8
    interactive: false

    Row {
        spacing: 5

        // Volume chip (click opens Audio Mixer, right/middle-click toggles mute, wheel adjusts volume)
        Rectangle {
            id: volChip
            anchors.verticalCenter: parent.verticalCenter
            width: Math.ceil(volRow.implicitWidth) + 12
            height: 24
            radius: Theme.radiusPill
            color: (root.activePanel === "audio" || volMa.pressed) ? Theme.accentTint : (volMa.containsMouse ? Theme.bgHover : "transparent")
            border.width: root.activePanel === "audio" ? 1 : 0
            border.color: Theme.accentBorder
            scale: volMa.pressed ? 0.94 : (volMa.containsMouse ? 1.05 : (root.activePanel === "audio" ? 1.02 : 1.0))
            clip: true

            Behavior on width { enabled: !root.reducedMotion; Anim { type: Anim.FastSpatial } }
            Behavior on color { ColorAnimation { duration: root.reducedMotion ? 0 : 140 } }
            Behavior on scale { enabled: !root.reducedMotion; Anim { type: Anim.Jiggle } }

            StateLayer {
                id: volState
                autoRipple: false
                hovered: volMa.containsMouse
                pressed: volMa.pressed
                radius: volChip.radius
                tint: (root.muted || root.over100) ? Theme.error : Theme.accent
            }

            Row {
                id: volRow
                anchors.centerIn: parent
                spacing: 5

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    size: 14
                    color: root.muted || root.over100 ? Theme.error : Theme.tertiary
                    text: root.muted ? "󰝟" : (root.volPct < 35 ? "󰕿" : (root.volPct < 75 ? "󰖀" : "󰕾"))
                    Behavior on color { ColorAnimation { duration: root.reducedMotion ? 0 : 150 } }
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.muted ? "MUTE" : (root.volPct + "%")
                    font.family: Theme.fontMono
                    font.pixelSize: Theme.fs(12)
                    font.weight: Font.DemiBold
                    color: root.muted || root.over100 ? Theme.error : Theme.text
                    Behavior on color { ColorAnimation { duration: root.reducedMotion ? 0 : 150 } }
                }
            }

            MouseArea {
                id: volMa
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                cursorShape: Qt.PointingHandCursor
                onPressed: (mouse) => volState.triggerRipple(mouse.x, mouse.y)
                onClicked: (mouse) => {
                    if (mouse.button === Qt.RightButton || mouse.button === Qt.MiddleButton)
                        AudioService.toggleMasterMute();
                    else
                        root.openAudio();
                }
                onWheel: (wheel) => {
                    AudioService.stepMaster(wheel.angleDelta.y > 0 ? 5 : -5);
                }
            }
        }

        // Control Center / Hub chip
        Rectangle {
            id: ccChip
            anchors.verticalCenter: parent.verticalCenter
            width: 26
            height: 24
            radius: Theme.radiusPill
            color: (root.activePanel === "control" || ccMa.pressed) ? Theme.accentTint : (ccMa.containsMouse ? Theme.bgHover : "transparent")
            border.width: root.activePanel === "control" ? 1 : 0
            border.color: Theme.accentBorder
            scale: ccMa.pressed ? 0.92 : (ccMa.containsMouse ? 1.08 : (root.activePanel === "control" ? 1.04 : 1.0))
            clip: true

            Behavior on color { ColorAnimation { duration: root.reducedMotion ? 0 : 140 } }
            Behavior on scale { enabled: !root.reducedMotion; Anim { type: Anim.Jiggle } }

            StateLayer {
                id: ccState
                autoRipple: false
                hovered: ccMa.containsMouse
                pressed: ccMa.pressed
                radius: ccChip.radius
                tint: Theme.accent
            }

            Icon {
                anchors.centerIn: parent
                text: "󰕮"
                size: 14
                color: Theme.accent
            }

            MouseArea {
                id: ccMa
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onPressed: (mouse) => ccState.triggerRipple(mouse.x, mouse.y)
                onClicked: (mouse) => {
                    if (mouse.button === Qt.RightButton)
                        root.openSettings();
                    else
                        root.openControl();
                }
            }
        }

        // Power chip
        Rectangle {
            id: pwrChip
            anchors.verticalCenter: parent.verticalCenter
            width: 26
            height: 24
            radius: Theme.radiusPill
            color: (root.activePanel === "power" || pwrMa.pressed) ? Theme.alpha(Theme.error, 0.34) : (pwrMa.containsMouse ? Theme.alpha(Theme.error, 0.22) : "transparent")
            border.width: root.activePanel === "power" ? 1 : 0
            border.color: Theme.error
            scale: pwrMa.pressed ? 0.92 : (pwrMa.containsMouse ? 1.08 : (root.activePanel === "power" ? 1.04 : 1.0))
            clip: true

            Behavior on color { ColorAnimation { duration: root.reducedMotion ? 0 : 140 } }
            Behavior on scale { enabled: !root.reducedMotion; Anim { type: Anim.Jiggle } }

            StateLayer {
                id: pwrState
                autoRipple: false
                hovered: pwrMa.containsMouse
                pressed: pwrMa.pressed
                radius: pwrChip.radius
                tint: Theme.error
            }

            Icon {
                anchors.centerIn: parent
                text: "⏻"
                size: 14
                color: Theme.error
            }

            MouseArea {
                id: pwrMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onPressed: (mouse) => pwrState.triggerRipple(mouse.x, mouse.y)
                onClicked: root.openPower()
            }
        }
    }
}
