import QtQuick
import ".."

// Material 3 tonal surface container for Control Center & popup cards.
Rectangle {
    id: root

    property int padX: 12
    property int padY: 12
    property bool elevated: false

    default property alias content: inner.data

    implicitHeight: inner.implicitHeight + root.padY * 2
    radius: Theme.radius
    color: root.elevated ? Theme.surfaceHigh : Theme.bgTile
    border.width: 1
    border.color: Theme.borderSoft

    Behavior on color {
        ColorAnimation { duration: 180 }
    }

    Item {
        id: inner
        anchors.fill: parent
        anchors.leftMargin: root.padX
        anchors.rightMargin: root.padX
        anchors.topMargin: root.padY
        anchors.bottomMargin: root.padY
        implicitWidth: childrenRect.width
        implicitHeight: childrenRect.height
    }
}
