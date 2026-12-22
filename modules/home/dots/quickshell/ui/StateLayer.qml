import QtQuick
import ".."

// Material 3 hover/press state overlay
Rectangle {
    id: layer

    property bool hovered: false
    property bool pressed: false
    property color tint: Theme.text

    anchors.fill: parent
    radius: parent ? (parent.radius || 0) : 0
    color: layer.tint
    opacity: layer.pressed ? 0.16 : (layer.hovered ? 0.09 : 0.0)

    Behavior on opacity {
        NumberAnimation {
            duration: 120
            easing.type: Easing.OutCubic
        }
    }
}
