import QtQuick
import QtQuick.Shapes
import ".."
import "../services"

// Material 3 Expressive hover/press state overlay with lazy-loaded GPU radial ripple (QtQuick.Shapes).
// Zero idle RAM/VRAM/CPU cost: the CurveRenderer Shape is only instantiated while a ripple is actively
// animating and torn down immediately once rippleOpacity reaches 0. Disabled under reduced motion or Game Mode.
Item {
    id: layer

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
        const w = Math.max(0, layer.width);
        const h = Math.max(0, layer.height);
        return Math.max(0, Math.min(r, w * 0.5, h * 0.5));
    }

    function _maxCornerDist(px, py) {
        const w = Math.max(1, layer.width);
        const h = Math.max(1, layer.height);
        const d1 = px * px + py * py;
        const d2 = (w - px) * (w - px) + py * py;
        const d3 = px * px + (h - py) * (h - py);
        const d4 = (w - px) * (w - px) + (h - py) * (h - py);
        return Math.max(1.0, Math.sqrt(Math.max(d1, d2, d3, d4)) * 1.18);
    }

    function triggerRipple(px, py) {
        if (layer.reducedMotion || layer.width <= 1 || layer.height <= 1)
            return;
        const cx = Math.max(0, Math.min(layer.width, px));
        const cy = Math.max(0, Math.min(layer.height, py));
        layer.pressX = cx;
        layer.pressY = cy;
        layer.endRadius = layer._maxCornerDist(cx, cy);
        fadeAnim.stop();
        rippleAnim.stop();
        layer.circleRadius = 1.0;
        layer.rippleOpacity = 0.16;
        layer._rippleActive = true;
        rippleAnim.restart();
    }

    onReducedMotionChanged: {
        if (layer.reducedMotion) {
            rippleAnim.stop();
            fadeAnim.stop();
            layer.rippleOpacity = 0.0;
            layer._rippleActive = false;
        }
    }

    onPressedChanged: {
        if (layer.pressed) {
            if (layer.autoRipple)
                layer.triggerRipple(layer.width * 0.5, layer.height * 0.5);
        } else {
            if (!rippleAnim.running && layer.rippleOpacity > 0.001)
                fadeAnim.restart();
        }
    }

    NumberAnimation {
        id: rippleAnim
        target: layer
        property: "circleRadius"
        from: 1.0
        to: layer.endRadius
        duration: layer.reducedMotion ? 0 : Math.round(320 * Theme.animScale)
        easing.type: Easing.OutCubic
        alwaysRunToEnd: true
        onFinished: {
            if (!layer.pressed && layer.rippleOpacity > 0.001)
                fadeAnim.restart();
        }
    }

    Anim {
        id: fadeAnim
        target: layer
        property: "rippleOpacity"
        to: 0.0
        type: Anim.FastEffects
        onFinished: {
            if (!rippleAnim.running && layer.rippleOpacity <= 0.001)
                layer._rippleActive = false;
        }
    }

    // Subtle M3 hover / fallback press tint layer
    Rectangle {
        id: base
        anchors.fill: parent
        color: layer.tint
        radius: layer.radius
        topLeftRadius: layer.topLeftRadius
        topRightRadius: layer.topRightRadius
        bottomLeftRadius: layer.bottomLeftRadius
        bottomRightRadius: layer.bottomRightRadius
        opacity: layer.pressed
            ? (layer.reducedMotion ? 0.16 : 0.10)
            : (layer.hovered ? 0.08 : 0.0)

        Behavior on opacity {
            NumberAnimation {
                duration: layer.reducedMotion ? 0 : Theme.animFast
                easing.type: Easing.OutCubic
            }
        }
    }

    // Lazy-loaded GPU radial ripple: zero CurveRenderer nodes allocated while idle
    Loader {
        id: rippleLoader
        anchors.fill: parent
        active: layer._rippleActive && !layer.reducedMotion && layer.width > 1 && layer.height > 1
        sourceComponent: rippleShapeComp
    }

    Component {
        id: rippleShapeComp

        Shape {
            id: circle
            anchors.fill: parent
            enabled: false
            opacity: layer.rippleOpacity
            visible: opacity > 0.001
            preferredRendererType: Shape.CurveRenderer

            readonly property real tl: layer._clampCorner(layer.topLeftRadius)
            readonly property real tr: layer._clampCorner(layer.topRightRadius)
            readonly property real br: layer._clampCorner(layer.bottomRightRadius)
            readonly property real bl: layer._clampCorner(layer.bottomLeftRadius)

            ShapePath {
                strokeWidth: 0
                strokeColor: "transparent"
                fillColor: layer.tint
                fillGradient: RadialGradient {
                    centerX: layer.pressX
                    centerY: layer.pressY
                    centerRadius: Math.max(1.0, layer.circleRadius)
                    focalX: layer.pressX
                    focalY: layer.pressY

                    GradientStop {
                        position: 0.0
                        color: Theme.alpha(layer.tint, 1.0)
                    }
                    GradientStop {
                        position: Math.max(0.01, Math.min(0.99, 1.0 - 0.22 * layer.endRadius / Math.max(1.0, layer.circleRadius)))
                        color: Theme.alpha(layer.tint, 1.0)
                    }
                    GradientStop {
                        position: 1.0
                        color: Theme.alpha(layer.tint, Math.max(0.0, Math.min(1.0, (layer.circleRadius / Math.max(1.0, layer.endRadius) - 0.88) / 0.12)))
                    }
                }

                startX: circle.tl
                startY: 0

                PathLine {
                    x: Math.max(circle.tl, layer.width - circle.tr)
                    y: 0
                }
                PathArc {
                    relativeX: circle.tr
                    relativeY: circle.tr
                    radiusX: circle.tr
                    radiusY: circle.tr
                }
                PathLine {
                    x: layer.width
                    y: Math.max(circle.tr, layer.height - circle.br)
                }
                PathArc {
                    relativeX: -circle.br
                    relativeY: circle.br
                    radiusX: circle.br
                    radiusY: circle.br
                }
                PathLine {
                    x: circle.bl
                    y: layer.height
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
                    x: circle.tl
                    y: 0
                    radiusX: circle.tl
                    radiusY: circle.tl
                }
            }
        }
    }
}
