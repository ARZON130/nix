import QtQuick
import Quickshell
import Quickshell.Services.Pipewire
import ".."
import "../ui"

// System status cluster: live PipeWire volume + Control Center + Power trigger.
Pill {
    id: root

    signal openControl()
    signal openSettings()
    signal openPower()

    readonly property var sink: Pipewire.defaultAudioSink
    readonly property bool sinkReady: !!root.sink && !!root.sink.audio
    readonly property bool muted: root.sinkReady ? (root.sink.audio.muted === true) : false
    readonly property int volPct: root.sinkReady ? Math.round((root.sink.audio.volume || 0) * 100) : 0
    readonly property bool over100: root.volPct > 100

    PwObjectTracker {
        objects: root.sink ? [root.sink] : []
    }

    horizontalPadding: 10
    interactive: false

    Row {
        spacing: 8

        // Volume chip (scroll to adjust, click/middle-click to mute)
        Rectangle {
            width: volRow.implicitWidth + 12
            height: 24
            radius: Theme.radiusPill
            color: volMa.containsMouse ? Theme.bgHover : "transparent"

            Row {
                id: volRow
                anchors.centerIn: parent
                spacing: 5

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    size: 14
                    color: root.muted || root.over100 ? Theme.error : Theme.accent
                    text: root.muted ? "󰝟" : (root.volPct < 35 ? "󰕿" : (root.volPct < 75 ? "󰖀" : "󰕾"))
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.muted ? "MUTE" : (root.volPct + "%")
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    color: root.muted || root.over100 ? Theme.error : Theme.text
                }
            }

            MouseArea {
                id: volMa
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                cursorShape: Qt.PointingHandCursor
                onClicked: (mouse) => {
                    if (mouse.button === Qt.RightButton || mouse.button === Qt.MiddleButton) {
                        Quickshell.execDetached([Quickshell.env("HOME") + "/.config/eww-wayland/scripts/audio-ctl.sh", "master-mute"]);
                    } else {
                        root.openControl();
                    }
                }
                onWheel: (wheel) => {
                    const act = wheel.angleDelta.y > 0 ? "step-up" : "step-down";
                    Quickshell.execDetached([Quickshell.env("HOME") + "/.config/eww-wayland/scripts/audio-ctl.sh", act, "5"]);
                }
            }
        }

        // Control Center / Hub chip
        Rectangle {
            width: 26
            height: 24
            radius: Theme.radiusPill
            color: ccMa.containsMouse ? Theme.bgHover : "transparent"

            Icon {
                anchors.centerIn: parent
                text: "󰕮"
                size: 14
                color: ccMa.containsMouse ? Theme.accent : Theme.text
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
            color: pwrMa.containsMouse ? Theme.alpha(Theme.error, 0.22) : "transparent"

            Icon {
                anchors.centerIn: parent
                text: "⏻"
                size: 14
                color: pwrMa.containsMouse ? Theme.error : Theme.subtext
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
