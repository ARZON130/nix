import QtQuick
import QtQuick.Shapes
import ".."

// Vector inverted concave corner (fillet/ear) rendered via QtQuick.Shapes CurveRenderer
// for crisp, zero-aliasing curves at 180Hz with zero idle repaints.
// Bridges a vertical card edge seamlessly into a top or bottom screen/bar edge:
// - Fill abuts card edge at exact x = cardX (zero double-alpha seam on translucent glass).
// - 1px concave rim stroke meets the card's open border path at exact (cardX ± 0.5, edgeY)
//   for a 100% continuous vector silhouette with no straight vertical seam cutting through.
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
    // Aligns rim centerline with a card's 1px inner border at x = w + 0.5 (zero horizontal step)
    property bool flushStroke: true
    // Aligns horizontal rim end with an abutting card's 1px inner border at y = h + 0.5 (zero vertical step)
    property bool flushEndY: false

    readonly property real w: Math.max(0, root.width)
    readonly property real h: Math.max(0, root.height)
    readonly property real k: 0.55228475

    // Canonical bottom-left mapping: (w, 0) card wall -> concave curve -> (0, h) screen edge -> (w, h) corner.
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
        visible: root.visible && root.w > 0.5 && root.h > 0.5
        antialiasing: true
        preferredRendererType: Shape.CurveRenderer

        // Solid concave fill wedge abutting the card edge cleanly (no double-alpha overlap)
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

        // Crisp 1px concave arc continuing the card's outer border seamlessly to the screen edge
        ShapePath {
            id: rimPath
            fillColor: "transparent"
            strokeColor: root.strokeColor
            strokeWidth: root.strokeColor.a > 0.01 ? root.strokeWidth : -1
            capStyle: ShapePath.FlatCap

            readonly property real inset: root.strokeWidth * 0.5
            readonly property real startEdgeX: root.flushStroke ? (root.w + inset) : Math.max(0, root.w - inset)
            readonly property real endEdgeY: root.flushEndY ? (root.h + inset) : Math.max(0, root.h - inset)

            startX: root.px(rimPath.startEdgeX)
            startY: root.py(0)

            PathCubic {
                control1X: root.px(rimPath.startEdgeX)
                control1Y: root.py(rimPath.endEdgeY * root.k)
                control2X: root.px(rimPath.startEdgeX * root.k)
                control2Y: root.py(rimPath.endEdgeY)
                x: root.px(0)
                y: root.py(rimPath.endEdgeY)
            }
        }
    }
}
