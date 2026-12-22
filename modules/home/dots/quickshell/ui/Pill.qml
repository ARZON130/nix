import QtQuick
import ".."

// Reusable bar island/capsule container adapting cleanly to Islands, Capsule, and Full styles.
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

    implicitWidth: inner.implicitWidth + pill.horizontalPadding * 2
    implicitHeight: Prefs.barHeight

    radius: Prefs.barFull ? 0
          : (Prefs.barCapsule ? Math.min(Theme.radius, Math.round(height * 0.42)) : Math.min(Theme.radius, Math.round(height / 2)))

    color: Prefs.barFull ? "transparent"
         : (pill.active ? Theme.accentTint : Theme.pillBg)
    border.width: Prefs.barFull ? 0 : 1
    border.color: pill.active ? Theme.accentBorder
                : (pill.interactive && ma.containsMouse ? Theme.accentBorder : Theme.pillBorder)

    // For Capsule (notch) style, square off the edge touching the screen border
    Rectangle {
        visible: Prefs.barCapsule && !Prefs.barBottom
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: pill.radius
        color: pill.color
    }
    Rectangle {
        visible: Prefs.barCapsule && Prefs.barBottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        height: pill.radius
        color: pill.color
    }

    Behavior on color {
        ColorAnimation { duration: 180 }
    }
    Behavior on border.color {
        ColorAnimation { duration: 180 }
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
