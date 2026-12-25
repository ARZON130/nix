import QtQuick
import ".."

// Compact pill chip button with active/warning styling.
Rectangle {
    id: root

    property string icon: ""
    property string label: ""
    property bool active: false
    property bool danger: false
    property int iconSize: 13
    property int fontSize: 12
    property int padX: 10
    property int chipHeight: 28

    signal clicked()
    signal rightClicked()

    implicitWidth: contentRow.implicitWidth + root.padX * 2
    implicitHeight: root.chipHeight
    radius: Theme.radiusPill

    color: {
        if (root.active)
            return root.danger ? Theme.error : Theme.accent;
        if (ma.containsMouse)
            return root.danger ? Theme.alpha(Theme.error, 0.20) : Theme.bgHover;
        return Theme.alpha(Theme.surfaceHighest, 0.55);
    }

    border.width: 1
    border.color: {
        if (root.active)
            return root.danger ? Theme.error : Theme.accent;
        return ma.containsMouse ? Theme.accentBorder : Theme.borderSoft;
    }

    scale: ma.pressed ? 0.95 : (ma.containsMouse ? 1.03 : 1.0)

    Behavior on color {
        ColorAnimation { duration: 130 }
    }
    Behavior on border.color {
        ColorAnimation { duration: 130 }
    }
    Behavior on scale {
        Anim { type: Anim.Jiggle }
    }

    Row {
        id: contentRow
        anchors.centerIn: parent
        spacing: (root.icon !== "" && root.label !== "") ? 6 : 0

        Icon {
            visible: root.icon !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: root.icon
            size: root.iconSize
            color: root.active ? (root.danger ? Theme.fgError : Theme.fgAccent)
                 : (root.danger ? Theme.error : Theme.accent)
        }

        Text {
            visible: root.label !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: root.label
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fs(root.fontSize)
            font.weight: root.active ? Font.Bold : Font.DemiBold
            color: root.active ? (root.danger ? Theme.fgError : Theme.fgAccent) : Theme.text
        }
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: (mouse) => {
            if (mouse.button === Qt.RightButton)
                root.rightClicked();
            else
                root.clicked();
        }
    }
}
