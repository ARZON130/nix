import QtQuick
import ".."

Text {
    id: icon

    property int size: 14

    font.family: Theme.iconFont
    font.pixelSize: icon.size
    color: Theme.text
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
    renderType: Text.QtRendering
}
