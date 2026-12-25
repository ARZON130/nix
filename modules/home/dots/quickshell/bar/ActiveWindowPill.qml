import QtQuick
import ".."
import "../ui"
import "../services"

Pill {
    id: root

    property string displayedClass: HyprService.activeWindowClass

    horizontalPadding: 11
    interactive: false

    Connections {
        target: HyprService
        function onActiveWindowClassChanged() {
            if (HyprService.activeWindowClass !== root.displayedClass)
                swapAnim.restart();
        }
    }

    SequentialAnimation {
        id: swapAnim
        ParallelAnimation {
            NumberAnimation { target: titleTxt; property: "opacity"; to: 0.0; duration: 90; easing.type: Easing.OutCubic }
            NumberAnimation { target: titleTxt; property: "y"; to: -4; duration: 90; easing.type: Easing.OutCubic }
        }
        ScriptAction {
            script: {
                root.displayedClass = HyprService.activeWindowClass;
                titleTxt.y = 4;
            }
        }
        ParallelAnimation {
            NumberAnimation { target: titleTxt; property: "opacity"; to: 1.0; duration: 160; easing.type: Easing.OutCubic }
            NumberAnimation { target: titleTxt; property: "y"; to: 0; duration: 180; easing.type: Easing.OutCubic }
        }
    }

    Row {
        spacing: 7

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: 6
            height: 6
            radius: 3
            color: Theme.secondary

            Behavior on color { ColorAnimation { duration: 180 } }
        }

        Item {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(Math.ceil(titleTxt.implicitWidth), 180)
            height: Math.max(18, Math.ceil(titleTxt.implicitHeight))
            clip: true

            Behavior on width {
                NumberAnimation { duration: 220; easing.type: Easing.Bezier; easing.bezierCurve: [0.05, 0.7, 0.1, 1, 1, 1] }
            }

            Text {
                id: titleTxt
                width: parent.width
                height: parent.height
                verticalAlignment: Text.AlignVCenter
                text: root.displayedClass
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fs(12)
                font.weight: Font.Medium
                color: Theme.text
                elide: Text.ElideRight
                maximumLineCount: 1
            }
        }
    }
}
