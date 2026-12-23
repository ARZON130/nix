import QtQuick
import ".."

// Reusable bar island/capsule container adapting cleanly to Islands, Capsule (with concave edge blend),
// and Full styles with smooth width transitions and micro hover/press spring feedback.
Rectangle {
    id: pill

    property bool interactive: false
    property bool active: false
    property int horizontalPadding: 10
    default property alias content: inner.data

    signal clicked()
    signal rightClicked()
    signal middleClicked()
    signal wheeled(int deltaY)

    readonly property int targetWidth: inner.implicitWidth + pill.horizontalPadding * 2
    implicitWidth: pill.targetWidth
    implicitHeight: Prefs.barHeight

    Behavior on implicitWidth {
        NumberAnimation {
            duration: Theme.animNormal
            easing.type: Easing.Bezier
            easing.bezierCurve: Theme.curveEnter
        }
    }

    readonly property int pillRad: Prefs.barFull ? 0
          : (Prefs.barCapsule
             ? Math.min(Theme.radius + 2, Math.round(height * 0.46))
             : Math.min(Theme.radius + 2, Math.round(height / 2)))
    readonly property int flareSize: Prefs.barCapsule ? Math.min(11, Math.round(height * 0.32)) : 0

    topLeftRadius: (Prefs.barCapsule && !Prefs.barBottom) ? 0 : pill.pillRad
    topRightRadius: (Prefs.barCapsule && !Prefs.barBottom) ? 0 : pill.pillRad
    bottomLeftRadius: (Prefs.barCapsule && Prefs.barBottom) ? 0 : pill.pillRad
    bottomRightRadius: (Prefs.barCapsule && Prefs.barBottom) ? 0 : pill.pillRad

    color: Prefs.barFull ? "transparent"
         : (pill.active ? Theme.accentTint : Theme.pillBg)
    border.width: Prefs.barFull ? 0 : 1
    border.color: pill.active ? Theme.accentBorder
                : (pill.interactive && ma.containsMouse ? Theme.accentBorder : Theme.pillBorder)

    scale: pill.interactive ? (ma.pressed ? 0.96 : (ma.containsMouse ? 1.02 : 1.0)) : 1.0
    transformOrigin: Prefs.barCapsule ? (Prefs.barBottom ? Item.Bottom : Item.Top) : Item.Center

    Behavior on color {
        ColorAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic }
    }
    Behavior on border.color {
        ColorAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic }
    }
    Behavior on scale {
        NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic }
    }

    // Concave edge-blend fillets on left & right when Capsule mode meets screen top/bottom edge
    ConcaveFillet {
        visible: Prefs.barCapsule && !Prefs.barFull && pill.flareSize > 0
        size: pill.flareSize
        depth: pill.flareSize
        mirrored: false
        flipped: Prefs.barBottom
        x: -size
        y: Prefs.barBottom ? (pill.height - depth) : 0
        fillColor: pill.color
        strokeColor: pill.border.color
    }

    ConcaveFillet {
        visible: Prefs.barCapsule && !Prefs.barFull && pill.flareSize > 0
        size: pill.flareSize
        depth: pill.flareSize
        mirrored: true
        flipped: Prefs.barBottom
        x: pill.width
        y: Prefs.barBottom ? (pill.height - depth) : 0
        fillColor: pill.color
        strokeColor: pill.border.color
    }

    // Hide the 1px border touching the screen edge in Capsule mode so the notch feels fused
    Rectangle {
        visible: Prefs.barCapsule && !Prefs.barFull
        x: 0
        y: Prefs.barBottom ? (parent.height - 1) : 0
        width: parent.width
        height: 1
        color: pill.color
    }

    // Subtle specular glass highlight along the top edge in Islands mode
    Rectangle {
        visible: Prefs.barIslands && !Prefs.barFull
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: Math.max(8, pill.pillRad)
        anchors.rightMargin: Math.max(8, pill.pillRad)
        y: 1
        height: 1
        color: Theme.alpha(Theme.text, 0.08)
    }

    Item {
        id: inner
        anchors.centerIn: parent
        implicitWidth: childrenRect.width
        implicitHeight: childrenRect.height
        width: implicitWidth
        height: implicitHeight
    }

    StateLayer {
        visible: pill.interactive
        hovered: ma.containsMouse
        pressed: ma.pressed
        tint: pill.active ? Theme.accent : Theme.text
        topLeftRadius: pill.topLeftRadius
        topRightRadius: pill.topRightRadius
        bottomLeftRadius: pill.bottomLeftRadius
        bottomRightRadius: pill.bottomRightRadius
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        enabled: pill.interactive
        hoverEnabled: pill.interactive
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        cursorShape: pill.interactive ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: (mouse) => {
            if (mouse.button === Qt.RightButton)
                pill.rightClicked();
            else if (mouse.button === Qt.MiddleButton)
                pill.middleClicked();
            else
                pill.clicked();
        }
        onWheel: (wheel) => {
            pill.wheeled(wheel.angleDelta.y);
        }
    }
}
