import QtQuick
import ".."
import "../ui"
import "../services"

Pill {
    id: root

    horizontalPadding: 11
    interactive: false

    Row {
        spacing: 6

        Text {
            id: titleTxt
            text: HyprService.activeWindowClass
            font.family: Theme.fontFamily
            font.pixelSize: 12
            font.weight: Font.Medium
            color: Theme.subtext
            elide: Text.ElideRight
            maximumLineCount: 1
            width: Math.min(implicitWidth, 180)
        }
    }
}
