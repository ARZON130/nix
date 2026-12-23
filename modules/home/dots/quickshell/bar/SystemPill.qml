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

    readonly property bool muted: AudioService.masterMuted
    readonly property int volPct: AudioService.masterVolumePct
    readonly property bool over100: AudioService.over100

    horizontalPadding: 10
    interactive: false

    Row {
        spacing: 6

        // Volume chip (click opens Audio Mixer, right/middle-click toggles mute, wheel adjusts volume)
        Rectangle {
            width: volRow.implicitWidth + 12
            height: 24
            radius: Theme.radiusPill
            color: (root.activePanel === "audio" || volMa.pressed) ? Theme.accentTint : (volMa.containsMouse ? Theme.bgHover : "transparent")
            border.width: root.activePanel === "audio" ? 1 : 0
            border.color: Theme.accentBorder
            scale: volMa.pressed ? 0.93 : (volMa.containsMouse ? 1.04 : 1.0)

            Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            Behavior on color { ColorAnimation { duration: 140 } }
            Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }

            Row {
                id: volRow
                anchors.centerIn: parent
                spacing: 5

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    size: 14
                    color: root.muted || root.over100 ? Theme.error : Theme.tertiary
                    text: root.muted ? "󰝟" : (root.volPct < 35 ? "󰕿" : (root.volPct < 75 ? "󰖀" : "󰕾"))
                    Behavior on color { ColorAnimation { duration: 150 } }
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.muted ? "MUTE" : (root.volPct + "%")
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    color: root.muted || root.over100 ? Theme.error : Theme.text
                    Behavior on color { ColorAnimation { duration: 150 } }
                }
            }

            MouseArea {
                id: volMa
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                cursorShape: Qt.PointingHandCursor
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
            width: 26
            height: 24
            radius: Theme.radiusPill
            color: (root.activePanel === "control" || ccMa.pressed) ? Theme.accentTint : (ccMa.containsMouse ? Theme.bgHover : "transparent")
            border.width: root.activePanel === "control" ? 1 : 0
            border.color: Theme.accentBorder
            scale: ccMa.pressed ? 0.90 : (ccMa.containsMouse ? 1.08 : 1.0)

            Behavior on color { ColorAnimation { duration: 140 } }
            Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }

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
            width: 26
            height: 24
            radius: Theme.radiusPill
            color: (root.activePanel === "power" || pwrMa.pressed) ? Theme.alpha(Theme.error, 0.34) : (pwrMa.containsMouse ? Theme.alpha(Theme.error, 0.22) : "transparent")
            border.width: root.activePanel === "power" ? 1 : 0
            border.color: Theme.error
            scale: pwrMa.pressed ? 0.90 : (pwrMa.containsMouse ? 1.08 : 1.0)

            Behavior on color { ColorAnimation { duration: 140 } }
            Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }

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
                onClicked: root.openPower()
            }
        }
    }
}
