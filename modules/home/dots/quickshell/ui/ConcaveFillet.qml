import QtQuick
import ".."

// Inverted concave corner fillet (Lucid BarFlare-style edge blend) for Capsule pills and docked popups.
// Draws an exact quarter-ellipse concave flare where a surface meets the top or bottom screen edge.
Item {
    id: flare

    property int size: 12
    property int depth: 12
    property bool mirrored: false     // false: left wing, true: right wing
    property bool flipped: false      // false: top edge, true: bottom edge
    property color fillColor: Theme.pillBg
    property color strokeColor: "transparent"

    implicitWidth: Math.max(0, flare.size)
    implicitHeight: Math.max(0, flare.depth)
    width: implicitWidth
    height: implicitHeight
    visible: flare.size > 0 && flare.depth > 0

    function repaint() {
        if (flare.visible && flare.width > 0.5 && flare.height > 0.5)
            canvas.requestPaint();
    }

    onVisibleChanged: flare.repaint()
    onSizeChanged: flare.repaint()
    onDepthChanged: flare.repaint()
    onMirroredChanged: flare.repaint()
    onFlippedChanged: flare.repaint()
    onFillColorChanged: flare.repaint()
    onStrokeColorChanged: flare.repaint()

    Connections {
        target: Theme
        function onRecoloured() { flare.repaint(); }
    }

    Canvas {
        id: canvas
        anchors.fill: parent
        antialiasing: true

        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            const w = width;
            const h = height;
            if (w <= 0.5 || h <= 0.5)
                return;

            const k = 0.55228475;
            ctx.save();
            ctx.translate(flare.mirrored ? w : 0, flare.flipped ? h : 0);
            ctx.scale(flare.mirrored ? -1 : 1, flare.flipped ? -1 : 1);

            // Concave filled wing bridging (0,0) along screen edge to (w,h) along side edge
            ctx.beginPath();
            ctx.moveTo(0, 0);
            ctx.lineTo(w, 0);
            ctx.lineTo(w, h);
            ctx.bezierCurveTo(w, h * (1 - k), w * (1 - k), 0, 0, 0);
            ctx.closePath();
            ctx.fillStyle = flare.fillColor;
            ctx.fill();

            // Subtle 1px rim along only the concave curve so it continues the surface border seamlessly
            if (flare.strokeColor.a > 0.01) {
                ctx.beginPath();
                ctx.moveTo(w - 0.5, h);
                ctx.bezierCurveTo(w - 0.5, h * (1 - k), w * (1 - k), 0.5, 0, 0.5);
                ctx.strokeStyle = flare.strokeColor;
                ctx.lineWidth = 1;
                ctx.stroke();
            }

            ctx.restore();
        }
    }
}
