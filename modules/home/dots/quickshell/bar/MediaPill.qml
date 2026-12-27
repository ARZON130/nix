import QtQuick
import ".."
import "../ui"
import "../services"

// Top bar Music pill: shows live playback title/state with smooth track-change text transition,
// click opens Media Player, right/middle click toggles play-pause, mouse wheel skips tracks.
Pill {
    id: root

    property string displayedTitle: MediaService.title
    readonly property bool reducedMotion: Theme.animScale <= 0.001 || HardwareService.gameMode
    readonly property string artFallback: MediaService.ytFallbackArt(MediaService.trackId)
    readonly property bool hasArt: MediaService.hasPlayer && (MediaService.art !== "" || root.artFallback !== "")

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
            if (MediaService.title !== root.displayedTitle) {
                if (root.reducedMotion) {
                    titleSwap.stop();
                    root.displayedTitle = MediaService.title;
                    mediaTitleTxt.opacity = 1.0;
                    mediaTitleTxt.y = 0;
                } else {
                    titleSwap.restart();
                }
            }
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
            visible: root.hasArt
            anchors.verticalCenter: parent.verticalCenter
            width: 18
            height: 18
            radius: 5
            source: MediaService.art
            fallbackSource: root.artFallback
            iconSize: 10
        }

        Icon {
            visible: !root.hasArt
            anchors.verticalCenter: parent.verticalCenter
            size: 13
            color: (MediaService.playing || MediaService.buffering) ? Theme.accent : Theme.tertiary
            text: MediaService.buffering ? "󰑐" : (MediaService.playing ? "󰎈" : (MediaService.hasPlayer ? "󰏤" : "󰝚"))

            Behavior on color { enabled: !root.reducedMotion; ColorAnimation { duration: 180 } }
        }

        Item {
            visible: MediaService.hasPlayer
            anchors.verticalCenter: parent.verticalCenter
            width: MediaService.hasPlayer ? Math.min(Math.ceil(mediaTitleTxt.implicitWidth), 170) : 0
            height: Math.max(18, Math.ceil(mediaTitleTxt.implicitHeight))
            clip: true

            Behavior on width {
                enabled: !root.reducedMotion
                Anim { type: Anim.SpatialSpring }
            }

            Text {
                id: mediaTitleTxt
                width: parent.width
                height: parent.height
                verticalAlignment: Text.AlignVCenter
                text: root.displayedTitle
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fs(12)
                font.weight: MediaService.playing ? Font.DemiBold : Font.Normal
                color: Theme.text
                elide: Text.ElideRight
                maximumLineCount: 1
            }
        }
    }
}
