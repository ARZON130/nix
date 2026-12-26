import QtQuick
import ".."
import "../services"

// Reusable bar island/capsule container adapting cleanly to Islands, Capsule (with concave edge blend),
// and Full styles with smooth width transitions and micro hover/press spring feedback.
Rectangle {
    id: pill

    property bool interactive: false
    property bool active: false
    property int horizontalPadding: 10
    default property alias content: inner.data

    readonly property bool reducedMotion: Theme.animScale <= 0.001 || HardwareService.gameMode

    signal clicked()
    signal rightClicked()
    signal middleClicked()
    signal wheeled(int deltaY)

    readonly property int targetWidth: Math.ceil(inner.implicitWidth) + pill.horizontalPadding * 2
    implicitWidth: pill.targetWidth
    implicitHeight: Prefs.barHeight

    Behavior on implicitWidth {
        enabled: !pill.reducedMotion
        Anim { type: Anim.FastSpatial }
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

    color: Prefs.barFull ? (pill.active ? Theme.accentTint : "transparent")
         : (pill.active ? Theme.accentTint : Theme.pillBg)
    border.width: Prefs.barFull ? (pill.active ? 1 : 0) : 1
    border.color: pill.active ? Theme.accentBorder
                : (pill.interactive && ma.containsMouse ? Theme.accentBorder : Theme.pillBorder)

    scale: pill.interactive
        ? (ma.pressed ? 0.96 : (ma.containsMouse ? 1.03 : (pill.active ? 1.02 : 1.0)))
        : (pill.active ? 1.015 : 1.0)
    transformOrigin: Prefs.barCapsule ? (Prefs.barBottom ? Item.Bottom : Item.Top) : Item.Center

    Behavior on color {
        ColorAnimation { duration: pill.reducedMotion ? 0 : Theme.animNormal; easing.type: Easing.OutCubic }
    }
    Behavior on border.color {
        ColorAnimation { duration: pill.reducedMotion ? 0 : Theme.animNormal; easing.type: Easing.OutCubic }
    }
    Behavior on scale {
        enabled: !pill.reducedMotion
        Anim { type: Anim.Jiggle }
    }

    // Active pill-morph connector accent bar facing the anchored popup.
    // Uses explicit x/y (never toggling anchors.top/bottom with undefined) so Qt never stretches
    // it across the pill height when barPosition/barStyle/barHeight changes.
    Rectangle {
        id: activeConnector
        visible: opacity > 0.01 && pill.height > 6
        x: Math.round((pill.width - width) / 2)
        y: Prefs.barBottom ? 1 : Math.max(0, pill.height - height - 1)
        width: pill.active ? Math.max(18, Math.round(pill.width * 0.42)) : 0
        height: 2
        radius: 1
        color: Theme.accent
        opacity: pill.active ? 0.92 : 0.0
        z: 2

        Behavior on width { enabled: !pill.reducedMotion; Anim { type: Anim.SpatialSpring } }
        Behavior on opacity { enabled: !pill.reducedMotion; Anim { type: Anim.FastEffects } }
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
        z: 3
    }

    StateLayer {
        id: pillState
        visible: pill.interactive
        autoRipple: false
        hovered: ma.containsMouse
        pressed: ma.pressed
        tint: pill.active ? Theme.accent : Theme.text
        topLeftRadius: pill.topLeftRadius
        topRightRadius: pill.topRightRadius
        bottomLeftRadius: pill.bottomLeftRadius
        bottomRightRadius: pill.bottomRightRadius
        z: 1
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        enabled: pill.interactive
        hoverEnabled: pill.interactive
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        cursorShape: pill.interactive ? Qt.PointingHandCursor : Qt.ArrowCursor
        onPressed: (mouse) => pillState.triggerRipple(mouse.x, mouse.y)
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
