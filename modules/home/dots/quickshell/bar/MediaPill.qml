import QtQuick
import ".."
import "../ui"
import "../services"

// Top bar Music pill: shows live playback title/state, click opens Media Player,
// right/middle click toggles play-pause, mouse wheel skips next/prev track.
Pill {
    id: root

    signal openMedia()

    horizontalPadding: MediaService.hasPlayer ? 10 : 9
    interactive: true

    onClicked: root.openMedia()
    onRightClicked: MediaService.playPause()

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.MiddleButton
        propagateComposedEvents: true
        onClicked: MediaService.playPause()
        onWheel: (wheel) => {
            if (wheel.angleDelta.y > 0)
                MediaService.next();
            else
                MediaService.prev();
        }
    }

    Row {
        spacing: MediaService.hasPlayer ? 6 : 0

        Icon {
            anchors.verticalCenter: parent.verticalCenter
            size: 13
            color: MediaService.playing ? Theme.accent : Theme.subtext
            text: MediaService.playing ? "󰎈" : (MediaService.hasPlayer ? "󰏤" : "󰝚")
        }

        Text {
            visible: MediaService.hasPlayer
            anchors.verticalCenter: parent.verticalCenter
            text: MediaService.title
            font.family: Theme.fontFamily
            font.pixelSize: 12
            font.weight: MediaService.playing ? Font.DemiBold : Font.Normal
            color: MediaService.playing ? Theme.text : Theme.subtext
            elide: Text.ElideRight
            maximumLineCount: 1
            width: Math.min(implicitWidth, 170)
        }
    }
}
