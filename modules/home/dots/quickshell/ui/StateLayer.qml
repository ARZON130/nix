import QtQuick
import QtQuick.Shapes
import ".."
import "../services"

// Material 3 Expressive hover/press state overlay with lazy-loaded GPU radial ripple (QtQuick.Shapes).
// Zero idle RAM/VRAM/CPU cost: the CurveRenderer Shape is only instantiated while a ripple is actively
// animating and torn down immediately once rippleOpacity reaches 0. Disabled under reduced motion or Game Mode.
Item {
    id: root

    property bool hovered: false
    property bool pressed: false
    property color tint: Theme.text
    property bool autoRipple: true

    property real radius: 0
    property real topLeftRadius: radius
    property real topRightRadius: radius
    property real bottomLeftRadius: radius
    property real bottomRightRadius: radius

    property real pressX: width * 0.5
    property real pressY: height * 0.5
    property real circleRadius: 1.0
    property real endRadius: 1.0
    property real rippleOpacity: 0.0
    property bool _rippleActive: false

    readonly property bool reducedMotion: Theme.animScale <= 0.001 || HardwareService.gameMode

    anchors.fill: parent
    enabled: false

    function _clampCorner(r) {
        const w = Math.max(0, root.width);
        const h = Math.max(0, root.height);
        return Math.max(0, Math.min(Number(r) || 0, w * 0.5, h * 0.5));
    }

    function _maxCornerDist(px, py) {
        const w = Math.max(1, root.width);
        const h = Math.max(1, root.height);
        const d1 = px * px + py * py;
        const d2 = (w - px) * (w - px) + py * py;
        const d3 = px * px + (h - py) * (h - py);
        const d4 = (w - px) * (w - px) + (h - py) * (h - py);
        return Math.max(1.0, Math.sqrt(Math.max(d1, d2, d3, d4)) * 1.18);
    }

    function triggerRipple(px, py) {
        if (root.reducedMotion || root.width <= 1 || root.height <= 1)
            return;
        const cx = Math.max(0, Math.min(root.width, px));
        const cy = Math.max(0, Math.min(root.height, py));
        root.pressX = cx;
        root.pressY = cy;
        root.endRadius = root._maxCornerDist(cx, cy);
        fadeAnim.stop();
        rippleAnim.stop();
        root.circleRadius = 1.0;
        root.rippleOpacity = 0.16;
        root._rippleActive = true;
        rippleAnim.restart();
    }

    onReducedMotionChanged: {
        if (root.reducedMotion) {
            rippleAnim.stop();
            fadeAnim.stop();
            root.rippleOpacity = 0.0;
            root._rippleActive = false;
        }
    }

    onPressedChanged: {
        if (root.pressed) {
            if (root.autoRipple)
                root.triggerRipple(root.width * 0.5, root.height * 0.5);
        } else {
            if (!rippleAnim.running && root.rippleOpacity > 0.001)
                fadeAnim.restart();
        }
    }

    NumberAnimation {
        id: rippleAnim
        target: root
        property: "circleRadius"
        from: 1.0
        to: root.endRadius
        duration: root.reducedMotion ? 0 : Math.round(320 * Theme.animScale)
        easing.type: Easing.OutCubic
        alwaysRunToEnd: true
        onFinished: {
            if (!root.pressed && root.rippleOpacity > 0.001)
                fadeAnim.restart();
        }
    }

    Anim {
        id: fadeAnim
        target: root
        property: "rippleOpacity"
        to: 0.0
        type: Anim.FastEffects
        onFinished: {
            if (!rippleAnim.running && root.rippleOpacity <= 0.001)
                root._rippleActive = false;
        }
    }

    // Subtle M3 hover / fallback press tint layer
    Rectangle {
        id: base
        anchors.fill: parent
        color: root.tint
        radius: root.radius
        topLeftRadius: root.topLeftRadius
        topRightRadius: root.topRightRadius
        bottomLeftRadius: root.bottomLeftRadius
        bottomRightRadius: root.bottomRightRadius
        opacity: root.pressed
            ? (root.reducedMotion ? 0.16 : 0.10)
            : (root.hovered ? 0.08 : 0.0)

        Behavior on opacity {
            NumberAnimation {
                duration: root.reducedMotion ? 0 : Theme.animFast
                easing.type: Easing.OutCubic
            }
        }
    }

    // Lazy-loaded GPU radial ripple: zero CurveRenderer nodes allocated while idle
    Loader {
        id: rippleLoader
        anchors.fill: parent
        active: root._rippleActive && !root.reducedMotion && root.width > 1 && root.height > 1
        sourceComponent: rippleShapeComp
    }

    Component {
        id: rippleShapeComp

        Shape {
            id: circle
            anchors.fill: parent
            enabled: false
            opacity: root.rippleOpacity
            visible: opacity > 0.001
            preferredRendererType: Shape.CurveRenderer

            readonly property real tl: root._clampCorner(root.topLeftRadius)
            readonly property real tr: root._clampCorner(root.topRightRadius)
            readonly property real br: root._clampCorner(root.bottomRightRadius)
            readonly property real bl: root._clampCorner(root.bottomLeftRadius)

            ShapePath {
                strokeWidth: 0
                strokeColor: "transparent"
                fillColor: root.tint
                fillGradient: RadialGradient {
                    centerX: root.pressX
                    centerY: root.pressY
                    centerRadius: Math.max(1.0, root.circleRadius)
                    focalX: root.pressX
                    focalY: root.pressY

                    GradientStop {
                        position: 0.0
                        color: Theme.alpha(root.tint, 1.0)
                    }
                    GradientStop {
                        position: Math.max(0.01, Math.min(0.99, 1.0 - 0.22 * root.endRadius / Math.max(1.0, root.circleRadius)))
                        color: Theme.alpha(root.tint, 1.0)
                    }
                    GradientStop {
                        position: 1.0
                        color: Theme.alpha(root.tint, Math.max(0.0, Math.min(1.0, (root.circleRadius / Math.max(1.0, root.endRadius) - 0.88) / 0.12)))
                    }
                }

                startX: circle.tl
                startY: 0

                PathLine {
                    x: Math.max(circle.tl, root.width - circle.tr)
                    y: 0
                }
                PathArc {
                    relativeX: circle.tr
                    relativeY: circle.tr
                    radiusX: circle.tr
                    radiusY: circle.tr
                }
                PathLine {
                    x: root.width
                    y: Math.max(circle.tr, root.height - circle.br)
                }
                PathArc {
                    relativeX: -circle.br
                    relativeY: circle.br
                    radiusX: circle.br
                    radiusY: circle.br
                }
                PathLine {
                    x: circle.bl
                    y: root.height
                }
                PathArc {
                    relativeX: -circle.bl
                    relativeY: -circle.bl
                    radiusX: circle.bl
                    radiusY: circle.bl
                }
                PathLine {
                    x: 0
                    y: circle.tl
                }
                PathArc {
                    relativeX: circle.tl
                    relativeY: -circle.tl
                    radiusX: circle.tl
                    radiusY: circle.tl
                }
            }
        }
    }
}
