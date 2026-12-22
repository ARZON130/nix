import QtQuick
import ".."

// Pill toggle switch styled with dynamic Material 3 tokens.
Rectangle {
    id: root

    property bool checked: false
    property color activeColor: Theme.accent

    signal toggled()

    implicitWidth: 38
    implicitHeight: 22
    radius: Theme.radiusPill
    color: root.checked ? root.activeColor : Theme.bgTrack
    border.width: 1
    border.color: root.checked ? root.activeColor : Theme.borderSoft
    opacity: root.enabled ? 1.0 : 0.45

    Behavior on color {
        ColorAnimation { duration: 150 }
    }

    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        x: root.checked ? (root.width - width - 3) : 3
        width: 16
        height: 16
        radius: 8
        color: root.checked ? Theme.fgAccent : Theme.text

        Behavior on x {
            NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
        }
    }

    MouseArea {
        anchors.fill: parent
        enabled: root.enabled
        cursorShape: Qt.PointingHandCursor
        onClicked: root.toggled()
    }
}
