import QtQuick
import ".."
import "../services"

// Compact pill chip button with Material 3 Expressive radius morphing & radial ripple.
Rectangle {
    id: root

    property string icon: ""
    property string label: ""
    property bool active: false
    property bool danger: false
    property bool radiusMorph: true
    property int iconSize: 13
    property int fontSize: 12
    property int padX: 10
    property int chipHeight: 28

    readonly property bool reducedMotion: Theme.animScale <= 0.001 || HardwareService.gameMode
    readonly property int pillRadius: Math.max(6, Math.round(root.chipHeight / 2))
    readonly property int activeRadius: Math.max(6, Math.round(root.chipHeight * 0.36))
    readonly property int pressedRadius: Math.max(4, Math.round(root.chipHeight * 0.24))

    signal clicked()
    signal rightClicked()

    implicitWidth: Math.round(contentRow.implicitWidth) + root.padX * 2
    implicitHeight: root.chipHeight
    radius: {
        if (!root.radiusMorph)
            return root.pillRadius;
        if (ma.pressed)
            return root.pressedRadius;
        if (root.active)
            return root.activeRadius;
        return root.pillRadius;
    }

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

    scale: ma.pressed ? 0.96 : (ma.containsMouse ? 1.02 : 1.0)

    Behavior on radius {
        NumberAnimation {
            duration: root.reducedMotion ? 0 : Theme.durFastEffects
            easing.type: Easing.OutCubic
        }
    }
    Behavior on color {
        ColorAnimation { duration: root.reducedMotion ? 0 : 130 }
    }
    Behavior on border.color {
        ColorAnimation { duration: root.reducedMotion ? 0 : 130 }
    }
    Behavior on scale {
        Anim { type: Anim.Jiggle }
    }

    StateLayer {
        id: chipState
        autoRipple: false
        hovered: ma.containsMouse
        pressed: ma.pressed
        radius: root.radius
        tint: root.active
            ? (root.danger ? Theme.fgError : Theme.fgAccent)
            : (root.danger ? Theme.error : Theme.accent)
        z: 1
    }

    Row {
        id: contentRow
        anchors.centerIn: parent
        spacing: (root.icon !== "" && root.label !== "") ? 6 : 0
        z: 2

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
        onPressed: (mouse) => chipState.triggerRipple(mouse.x, mouse.y)
        onClicked: (mouse) => {
            if (mouse.button === Qt.RightButton)
                root.rightClicked();
            else
                root.clicked();
        }
    }
}
