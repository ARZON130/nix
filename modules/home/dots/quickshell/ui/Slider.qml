import QtQuick
import ".."

// Clean Material 3 horizontal slider with dynamic theme palette (zero hardcoded white/black).
// Emits moved(val) during drag and committed(val) on release; shields against polling jitter while dragging.
Item {
    id: root

    property real from: 0
    property real to: 100
    property real value: 0
    property real stepSize: 1
    property color accentColor: Theme.accent
    property color warningColor: Theme.error
    property real warningAbove: -1
    property int trackHeight: 6
    property int thumbSize: 16

    readonly property bool dragging: ma.pressed
    readonly property real effectiveValue: root.dragging ? root._dragVal : root.value
    readonly property real span: Math.max(0.0001, root.to - root.from)
    readonly property real fraction: Math.max(0, Math.min(1, (root.effectiveValue - root.from) / root.span))
    readonly property bool inWarning: root.warningAbove >= 0 && root.effectiveValue > root.warningAbove
    readonly property color activeColor: root.inWarning ? root.warningColor : root.accentColor

    property real _dragVal: 0

    signal moved(real newValue)
    signal committed(real newValue)

    implicitWidth: 200
    implicitHeight: Math.max(24, root.thumbSize + 8)
    opacity: root.enabled ? 1.0 : 0.45

    function valueForX(px) {
        const usable = Math.max(1, root.width - root.thumbSize);
        const clampedX = Math.max(0, Math.min(usable, px - root.thumbSize / 2));
        let raw = root.from + (clampedX / usable) * root.span;
        if (root.stepSize > 0)
            raw = Math.round(raw / root.stepSize) * root.stepSize;
        return Math.max(root.from, Math.min(root.to, raw));
    }

    // Background track
    Rectangle {
        id: track
        anchors.verticalCenter: parent.verticalCenter
        x: Math.round(root.thumbSize / 2)
        width: Math.max(1, root.width - root.thumbSize)
        height: root.trackHeight
        radius: Math.round(root.trackHeight / 2)
        color: Theme.bgTrack

        // Filled active portion
        Rectangle {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: Math.max(0, Math.min(parent.width, Math.round(parent.width * root.fraction)))
            radius: parent.radius
            color: root.activeColor

            Behavior on color {
                ColorAnimation { duration: 140 }
            }
        }
    }

    // Circular thumb colored from dynamic palette
    Rectangle {
        id: thumb
        anchors.verticalCenter: parent.verticalCenter
        x: Math.round(root.fraction * Math.max(0, root.width - root.thumbSize))
        width: root.thumbSize
        height: root.thumbSize
        radius: Math.round(root.thumbSize / 2)
        color: root.activeColor
        border.width: 2
        border.color: Theme.surfaceContainer
        scale: ma.pressed ? 1.16 : (ma.containsMouse ? 1.08 : 1.0)

        Behavior on scale {
            NumberAnimation { duration: 110; easing.type: Easing.OutCubic }
        }
        Behavior on color {
            ColorAnimation { duration: 140 }
        }
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        enabled: root.enabled
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        preventStealing: true

        onPressed: (mouse) => {
            root._dragVal = root.valueForX(mouse.x);
            root.moved(root._dragVal);
        }
        onPositionChanged: (mouse) => {
            if (!pressed)
                return;
            const next = root.valueForX(mouse.x);
            if (next !== root._dragVal) {
                root._dragVal = next;
                root.moved(next);
            }
        }
        onReleased: () => {
            root.committed(root._dragVal);
        }
        onWheel: (wheel) => {
            const step = root.stepSize > 0 ? Math.max(root.stepSize, Math.round(root.span * 0.04)) : (root.span * 0.04);
            const delta = wheel.angleDelta.y > 0 ? step : -step;
            const next = Math.max(root.from, Math.min(root.to, root.value + delta));
            root.moved(next);
            root.committed(next);
        }
    }
}
