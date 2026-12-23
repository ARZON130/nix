import QtQuick
import ".."
import "../ui"
import "../services"

// Top bar Music pill: shows live playback title/state with smooth track-change text transition,
// click opens Media Player, right/middle click toggles play-pause, mouse wheel skips tracks.
Pill {
    id: root

    property string displayedTitle: MediaService.title

    signal openMedia()

    horizontalPadding: MediaService.hasPlayer ? 10 : 9
    interactive: true

    onClicked: root.openMedia()
    onRightClicked: MediaService.playPause()
    onMiddleClicked: MediaService.playPause()
    onWheeled: (deltaY) => {
        if (deltaY > 0)
            MediaService.next();
        else
            MediaService.prev();
    }

    Connections {
        target: MediaService
        function onTitleChanged() {
            if (MediaService.title !== root.displayedTitle)
                titleSwap.restart();
        }
    }

    SequentialAnimation {
        id: titleSwap
        ParallelAnimation {
            NumberAnimation { target: mediaTitleTxt; property: "opacity"; to: 0.0; duration: 90; easing.type: Easing.OutCubic }
            NumberAnimation { target: mediaTitleTxt; property: "y"; to: -4; duration: 90; easing.type: Easing.OutCubic }
        }
        ScriptAction {
            script: {
                root.displayedTitle = MediaService.title;
                mediaTitleTxt.y = 4;
            }
        }
        ParallelAnimation {
            NumberAnimation { target: mediaTitleTxt; property: "opacity"; to: 1.0; duration: 170; easing.type: Easing.OutCubic }
            NumberAnimation { target: mediaTitleTxt; property: "y"; to: 0; duration: 190; easing.type: Easing.OutCubic }
        }
    }

    Row {
        spacing: MediaService.hasPlayer ? 6 : 0

        RoundedArt {
            visible: MediaService.hasPlayer && MediaService.art !== ""
            anchors.verticalCenter: parent.verticalCenter
            width: 18
            height: 18
            radius: 5
            source: MediaService.art
            iconSize: 10
        }

        Icon {
            visible: !MediaService.hasPlayer || MediaService.art === ""
            anchors.verticalCenter: parent.verticalCenter
            size: 13
            color: MediaService.playing ? Theme.accent : Theme.tertiary
            text: MediaService.playing ? "󰎈" : (MediaService.hasPlayer ? "󰏤" : "󰝚")

            Behavior on color { ColorAnimation { duration: 180 } }
        }

        Item {
            visible: MediaService.hasPlayer
            anchors.verticalCenter: parent.verticalCenter
            width: MediaService.hasPlayer ? Math.min(Math.ceil(mediaTitleTxt.implicitWidth), 170) : 0
            height: 18
            clip: true

            Behavior on width {
                NumberAnimation { duration: 240; easing.type: Easing.Bezier; easing.bezierCurve: [0.05, 0.7, 0.1, 1, 1, 1] }
            }

            Text {
                id: mediaTitleTxt
                width: parent.width
                height: parent.height
                verticalAlignment: Text.AlignVCenter
                text: root.displayedTitle
                font.family: Theme.fontFamily
                font.pixelSize: 12
                font.weight: MediaService.playing ? Font.DemiBold : Font.Normal
                color: Theme.text
                elide: Text.ElideRight
                maximumLineCount: 1
            }
        }
    }
}
