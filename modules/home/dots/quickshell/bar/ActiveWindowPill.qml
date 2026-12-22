import QtQuick
import ".."
import "../ui"
import "../services"

Pill {
    id: root

    horizontalPadding: 11
    interactive: false

    Row {
        spacing: 7

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: 6
            height: 6
            radius: 3
            color: Theme.secondary
        }

        Text {
            id: titleTxt
            anchors.verticalCenter: parent.verticalCenter
            text: HyprService.activeWindowClass
            font.family: Theme.fontFamily
            font.pixelSize: 12
            font.weight: Font.Medium
            color: Theme.text
            elide: Text.ElideRight
            maximumLineCount: 1
            width: Math.min(implicitWidth, 180)
        }
    }
}
