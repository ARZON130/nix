import QtQuick
import QtQuick.Shapes
import ".."

// Vector inverted concave corner (fillet/ear) rendered via QtQuick.Shapes CurveRenderer
// for crisp, zero-aliasing curves at 180Hz with zero CPU Canvas repaints.
// Bridges a vertical card edge seamlessly into a top or bottom screen/bar edge.
Item {
    id: root

    // Corner orientation: "bottom-left" | "bottom-right" | "top-left" | "top-right"
    // Or set mirrored/flipped directly (matching ConcaveFillet API).
    property string corner: "bottom-left"
    property bool mirrored: corner === "bottom-right" || corner === "top-right"
    property bool flipped: corner === "bottom-left" || corner === "bottom-right"

    property int size: 16
    property int depth: size
    property color fillColor: Theme.bg
    property color strokeColor: "transparent"
    property real strokeWidth: 1.0

    readonly property real w: Math.max(0, root.width)
    readonly property real h: Math.max(0, root.height)
    readonly property real k: 0.55228475

    // Map canonical bottom-left coordinates into any of the 4 orientations:
    // Canonical bottom-left: (w, 0) along card left wall -> concave curve -> (0, h) along bottom edge -> (w, h) corner.
    function px(u) {
        return root.mirrored ? (root.w - u) : u;
    }
    function py(v) {
        return root.flipped ? v : (root.h - v);
    }

    implicitWidth: Math.max(0, root.size)
    implicitHeight: Math.max(0, root.depth)
    width: implicitWidth
    height: implicitHeight
    visible: root.size > 0 && root.depth > 0

    Shape {
        id: shape
        anchors.fill: parent
        visible: root.w > 0.5 && root.h > 0.5
        antialiasing: true
        preferredRendererType: Shape.CurveRenderer

        // Solid concave fill wedge
        ShapePath {
            fillColor: root.fillColor
            strokeColor: "transparent"
            strokeWidth: -1

            startX: root.px(root.w)
            startY: root.py(0)

            PathCubic {
                control1X: root.px(root.w)
                control1Y: root.py(root.h * root.k)
                control2X: root.px(root.w * root.k)
                control2Y: root.py(root.h)
                x: root.px(0)
                y: root.py(root.h)
            }
            PathLine {
                x: root.px(root.w)
                y: root.py(root.h)
            }
            PathLine {
                x: root.px(root.w)
                y: root.py(0)
            }
        }

        // Crisp 1px border rim following only the concave arc to continue card borders cleanly
        ShapePath {
            id: rimPath
            fillColor: "transparent"
            strokeColor: root.strokeColor
            strokeWidth: root.strokeColor.a > 0.01 ? root.strokeWidth : -1
            capStyle: ShapePath.FlatCap

            readonly property real inset: root.strokeWidth * 0.5
            readonly property real rw: Math.max(0, root.w - inset)
            readonly property real rh: Math.max(0, root.h - inset)

            startX: root.px(rimPath.rw)
            startY: root.py(0)

            PathCubic {
                control1X: root.px(rimPath.rw)
                control1Y: root.py(rimPath.rh * root.k)
                control2X: root.px(rimPath.rw * root.k)
                control2Y: root.py(rimPath.rh)
                x: root.px(0)
                y: root.py(rimPath.rh)
            }
        }
    }
}
