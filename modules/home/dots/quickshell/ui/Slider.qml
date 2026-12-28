import QtQuick
import QtQuick.Shapes
import ".."
import "../services"

// Material 3 Expressive split-track horizontal slider (180Hz-safe, zero idle cost).
// Features active track + 4px clean gaps around a vertical pill handle that grows subtly on drag
// + inactive track + M3 end stop-dot. Optional GPU-only wavy active track (`wavy: true`) for
// media progress: pre-built static sine Shape translated horizontally strictly while playing & visible,
// flattening smoothly into a straight line when paused, closed, or in Game Mode.
Item {
    id: root

    property real from: 0
    property real to: 100
    property real value: 0
    property real stepSize: 1
    property real wheelStep: 0
    property color accentColor: Theme.accent
    property color warningColor: Theme.error
    property real warningAbove: -1
    property int trackHeight: 6
    property int thumbSize: 16

    // Optional Material 3 wavy progress mode (disabled by default for volume/brightness sliders)
    property bool wavy: false
    property bool wavyActive: false
    property int waveLength: 24
    property real waveAmplitude: 2.8

    readonly property bool reducedMotion: Theme.animScale <= 0.001 || HardwareService.gameMode
    readonly property bool waveAnimating: root.wavy && root.wavyActive && root.visible && !root.reducedMotion
    property bool _dragging: false
    readonly property bool dragging: root._dragging
    readonly property real effectiveValue: root.dragging ? root._dragVal : root.value
    readonly property real span: Math.max(0.0001, root.to - root.from)
    readonly property real fraction: Math.max(0, Math.min(1, (root.effectiveValue - root.from) / root.span))
    readonly property bool inWarning: root.warningAbove >= 0 && root.effectiveValue > root.warningAbove
    readonly property color activeColor: root.inWarning ? root.warningColor : root.accentColor

    readonly property int handleWidth: 4
    readonly property int handleGap: 4
    readonly property int edgePad: 2
    readonly property int handleRestH: Math.max(16, Math.max(root.thumbSize, root.trackHeight + 10))
    readonly property int handleDragH: root.handleRestH + 4
    readonly property real trackSpan: Math.max(1, root.width - root.handleWidth - root.edgePad * 2)
    readonly property real handleX: root.edgePad + root.fraction * root.trackSpan
    readonly property int activeSegW: Math.max(0, Math.round(root.handleX - root.handleGap))

    property real _dragVal: 0
    property real _waveBlend: root.waveAnimating ? 1.0 : 0.0

    Behavior on _waveBlend {
        NumberAnimation {
            duration: root.reducedMotion ? 0 : Theme.durFastEffects
            easing.type: Easing.OutCubic
        }
    }

    signal moved(real newValue)
    signal committed(real newValue)

    implicitWidth: 200
    implicitHeight: Math.max(24, root.handleDragH + 4)
    opacity: root.enabled ? 1.0 : 0.45

    function valueForX(px) {
        const minX = root.edgePad + root.handleWidth * 0.5;
        const usable = Math.max(1, root.trackSpan);
        const clampedX = Math.max(0, Math.min(usable, px - minX));
        let raw = root.from + (clampedX / usable) * root.span;
        if (root.stepSize > 0)
            raw = Math.round(raw / root.stepSize) * root.stepSize;
        return Math.max(root.from, Math.min(root.to, raw));
    }

    function _buildSineSvg(totalW, wavelength, amp, centerY) {
        const wl = Math.max(12, wavelength);
        const half = wl * 0.5;
        const periods = Math.max(2, Math.ceil(totalW / wl) + 1);
        const kx = 0.4244 * half;
        const ky = 1.3333 * amp;
        let d = "M 0 " + centerY.toFixed(2);
        for (let i = 0; i < periods; i++) {
            const x0 = i * wl;
            const xm = x0 + half;
            const x1 = x0 + wl;
            d += " C " + (x0 + kx).toFixed(2) + " " + (centerY - ky).toFixed(2)
               + " " + (xm - kx).toFixed(2) + " " + (centerY - ky).toFixed(2)
               + " " + xm.toFixed(2) + " " + centerY.toFixed(2);
            d += " C " + (xm + kx).toFixed(2) + " " + (centerY + ky).toFixed(2)
               + " " + (x1 - kx).toFixed(2) + " " + (centerY + ky).toFixed(2)
               + " " + x1.toFixed(2) + " " + centerY.toFixed(2);
        }
        return d;
    }

    // Active track (straight M3 segment — full opacity when not wavy or when wavy is paused/flat)
    Rectangle {
        id: activeTrack
        anchors.verticalCenter: parent.verticalCenter
        x: 0
        width: root.activeSegW
        height: root.trackHeight
        topLeftRadius: Math.round(height / 2)
        bottomLeftRadius: Math.round(height / 2)
        topRightRadius: 2
        bottomRightRadius: 2
        color: root.activeColor
        opacity: root.wavy ? (1.0 - root._waveBlend) : 1.0
        visible: width > 1 && opacity > 0.01

        Behavior on color {
            ColorAnimation { duration: root.reducedMotion ? 0 : 140 }
        }
    }

    // Optional GPU-only wavy active track (lazy-loaded CurveRenderer Shape: zero allocation on normal/paused/hidden sliders)
    Item {
        id: wavyClip
        anchors.verticalCenter: parent.verticalCenter
        x: 0
        width: root.activeSegW
        height: Math.max(root.trackHeight + 4, Math.ceil(root.waveAmplitude * 2 + root.trackHeight + 4))
        clip: true
        visible: root.wavy && width > 1 && root._waveBlend > 0.01

        Loader {
            id: wavyLoader
            anchors.fill: parent
            active: root.wavy && root.visible && (root.wavyActive || root._waveBlend > 0.01) && !root.reducedMotion
            sourceComponent: wavyShapeComp
        }

        Component {
            id: wavyShapeComp

            Shape {
                id: wavyShape
                readonly property int shapeW: Math.max(root.waveLength * 3, Math.ceil(root.width) + root.waveLength * 2)
                readonly property real centerY: height * 0.5

                x: 0
                y: 0
                width: shapeW
                height: wavyClip.height
                opacity: root._waveBlend
                preferredRendererType: Shape.CurveRenderer
                antialiasing: true
                transform: Scale {
                    origin.x: 0
                    origin.y: wavyShape.centerY
                    yScale: 0.25 + 0.75 * root._waveBlend
                }

                NumberAnimation on x {
                    id: waveScrollAnim
                    running: root.waveAnimating
                    from: 0
                    to: -root.waveLength
                    duration: 1350
                    loops: Animation.Infinite
                }

                ShapePath {
                    fillColor: "transparent"
                    strokeColor: root.activeColor
                    strokeWidth: Math.max(3, Math.round(root.trackHeight * 0.68))
                    capStyle: ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin

                    PathSvg {
                        path: root._buildSineSvg(wavyShape.shapeW, root.waveLength, root.waveAmplitude, wavyShape.centerY)
                    }
                }
            }
        }
    }

    // Inactive track (right of handle with 4px gap)
    Rectangle {
        id: inactiveTrack
        anchors.verticalCenter: parent.verticalCenter
        x: Math.round(root.handleX + root.handleWidth + root.handleGap)
        width: Math.max(0, Math.round(root.width - x))
        height: root.trackHeight
        topLeftRadius: 2
        bottomLeftRadius: 2
        topRightRadius: Math.round(height / 2)
        bottomRightRadius: Math.round(height / 2)
        color: Theme.bgTrack
        visible: width > 1
        opacity: Math.min(1.0, width / 10.0)
    }

    // Material 3 end stop-dot
    Rectangle {
        anchors.right: parent.right
        anchors.rightMargin: Math.max(2, Math.round((root.trackHeight - 4) / 2) + 1)
        anchors.verticalCenter: parent.verticalCenter
        width: 4
        height: 4
        radius: 2
        color: root.activeColor
        opacity: inactiveTrack.width > 12 ? 0.85 : 0.0
        visible: opacity > 0.01

        Behavior on opacity {
            NumberAnimation { duration: root.reducedMotion ? 0 : 120; easing.type: Easing.OutCubic }
        }
        Behavior on color {
            ColorAnimation { duration: root.reducedMotion ? 0 : 140 }
        }
    }

    // Thin vertical pill handle (grows smoothly on hover/drag)
    Rectangle {
        id: handle
        anchors.verticalCenter: parent.verticalCenter
        x: Math.round(root.handleX)
        width: root.handleWidth
        implicitHeight: ma.pressed
            ? root.handleDragH
            : (ma.containsMouse ? (root.handleRestH + 2) : root.handleRestH)
        height: implicitHeight
        radius: 2
        color: root.activeColor

        Behavior on implicitHeight {
            NumberAnimation {
                duration: root.reducedMotion ? 0 : Theme.durFastEffects
                easing.type: Easing.OutCubic
            }
        }
        Behavior on color {
            ColorAnimation { duration: root.reducedMotion ? 0 : 140 }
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
            root._dragging = true;
            root.moved(root._dragVal);
        }
        onPositionChanged: (mouse) => {
            if (!root._dragging)
                return;
            const next = root.valueForX(mouse.x);
            if (next !== root._dragVal) {
                root._dragVal = next;
                root.moved(next);
            }
        }
        onReleased: (mouse) => {
            if (!root._dragging)
                return;
            const finalVal = root.valueForX(mouse.x);
            root._dragVal = finalVal;
            // Commit BEFORE clearing _dragging so bound `value` updates without a 1-frame snap-back
            root.committed(finalVal);
            root._dragging = false;
        }
        onCanceled: () => {
            root._dragging = false;
        }
        onWheel: (wheel) => {
            const step = root.wheelStep > 0
                ? root.wheelStep
                : (root.stepSize > 0 ? Math.max(root.stepSize, Math.round(root.span * 0.04)) : (root.span * 0.04));
            const delta = wheel.angleDelta.y > 0 ? step : -step;
            let next = Math.max(root.from, Math.min(root.to, root.value + delta));
            if (root.stepSize > 0)
                next = Math.round(next / root.stepSize) * root.stepSize;
            else
                next = Math.round(next * 100) / 100;
            next = Math.max(root.from, Math.min(root.to, next));
            root.moved(next);
            root.committed(next);
        }
    }
}
