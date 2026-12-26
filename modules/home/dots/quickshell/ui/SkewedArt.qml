import QtQuick
import QtQuick.Shapes
import QtQuick.Effects
import ".."

// Skewed parallelogram art container for Qt 6.11 (180Hz-safe, zero Canvas):
// - Keeps skewMask's and artSource's layer.enabled statically true (visible: false) so MultiEffect
//   always has valid textures when asynchronous Images finish loading.
// - Applies MultiEffect exclusively to the Image wrapper (never an outer container with overlays),
//   enabling smooth internal micro-zoom (1.06 -> 1.0) inside the parallelogram mask.
// - Uses fixed strict-int sourceSize (480x270) matching wp-thumbs.sh WebP thumbnails 1:1.
Item {
    id: root

    property string source: ""
    property bool focused: false
    property int skewOffset: 26
    property int cornerRadius: 10
    property int iconSize: 22
    property string fallbackIcon: "󰸉"
    property int sourceWidth: 480
    property int sourceHeight: 270
    property color fillColor: Theme.surfaceHigh
    property bool showBorder: true
    property color borderColor: Theme.borderSoft
    property int borderWidth: 1
    property bool showHalo: false
    property color haloColor: Theme.accent
    property real dimOpacity: 0.0
    property bool showShadow: false
    property int shadowOffsetX: 3
    property int shadowOffsetY: 6
    property real shadowOpacity: 0.30
    property int zoomDuration: Theme.animScale <= 0.001 ? 0 : Math.round(240 * Theme.animScale)

    readonly property bool ready: artImg.status === Image.Ready
    readonly property bool useMask: root.ready && root.width > 4 && root.height > 4

    // Parallelogram geometry with rounded corners along slanted edges
    readonly property real _w: Math.max(2, root.width)
    readonly property real _h: Math.max(2, root.height)
    readonly property real _skAbs: Math.min(Math.abs(root.skewOffset), Math.max(0, (_w - 4) * 0.45))
    readonly property real _topLeft: root.skewOffset >= 0 ? _skAbs : 0
    readonly property real _topRight: root.skewOffset >= 0 ? _w : _w - _skAbs
    readonly property real _botRight: root.skewOffset >= 0 ? _w - _skAbs : _w
    readonly property real _botLeft: root.skewOffset >= 0 ? 0 : _skAbs
    readonly property real _slantSx: _botLeft - _topLeft
    readonly property real _slantLen: Math.max(0.001, Math.sqrt(_slantSx * _slantSx + _h * _h))
    readonly property real _flatW: Math.max(0.001, _topRight - _topLeft)
    readonly property real _rEff: Math.max(0, Math.min(root.cornerRadius, _flatW * 0.5 - 1, _slantLen * 0.5 - 1))
    readonly property real _rUx: _rEff * _slantSx / _slantLen
    readonly property real _rUy: _rEff * _h / _slantLen
    readonly property real _tlInX: _topLeft + _rUx
    readonly property real _tlInY: _rUy
    readonly property real _tlOutX: _topLeft + _rEff
    readonly property real _trInX: _topRight - _rEff
    readonly property real _trOutX: _topRight + _rUx
    readonly property real _trOutY: _rUy
    readonly property real _brInX: _botRight - _rUx
    readonly property real _brInY: _h - _rUy
    readonly property real _brOutX: _botRight - _rEff
    readonly property real _blInX: _botLeft + _rEff
    readonly property real _blOutX: _botLeft - _rUx
    readonly property real _blOutY: _h - _rUy

    // Lightweight GPU-vector elevation shadow (zero Canvas, zero FBO)
    Shape {
        visible: root.showShadow && root.shadowOpacity > 0.005
        z: -2
        x: root.shadowOffsetX
        y: root.shadowOffsetY
        width: root.width
        height: root.height
        opacity: root.shadowOpacity
        antialiasing: true
        preferredRendererType: Shape.CurveRenderer

        Behavior on x { NumberAnimation { duration: root.zoomDuration; easing.type: Easing.OutCubic } }
        Behavior on y { NumberAnimation { duration: root.zoomDuration; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: root.zoomDuration; easing.type: Easing.OutCubic } }

        ShapePath {
            fillColor: Theme.scrim
            strokeColor: "transparent"
            strokeWidth: 0
            startX: root._tlOutX
            startY: 0
            PathLine { x: root._trInX; y: 0 }
            PathQuad { x: root._trOutX; y: root._trOutY; controlX: root._topRight; controlY: 0 }
            PathLine { x: root._brInX; y: root._brInY }
            PathQuad { x: root._brOutX; y: root._h; controlX: root._botRight; controlY: root._h }
            PathLine { x: root._blInX; y: root._h }
            PathQuad { x: root._blOutX; y: root._blOutY; controlX: root._botLeft; controlY: root._h }
            PathLine { x: root._tlInX; y: root._tlInY }
            PathQuad { x: root._tlOutX; y: 0; controlX: root._topLeft; controlY: 0 }
        }
    }

    // Subtle GPU-vector outer focus halo in Theme.accent (zero Canvas, zero blur)
    Shape {
        id: focusHalo
        anchors.fill: parent
        z: -1
        opacity: root.showHalo ? 1.0 : 0.0
        visible: opacity > 0.01
        antialiasing: true
        preferredRendererType: Shape.CurveRenderer

        Behavior on opacity {
            NumberAnimation {
                duration: root.zoomDuration
                easing.type: Easing.OutCubic
            }
        }

        ShapePath {
            fillColor: "transparent"
            strokeColor: Theme.alpha(root.haloColor, 0.22)
            strokeWidth: 7
            startX: root._tlOutX
            startY: 0
            PathLine { x: root._trInX; y: 0 }
            PathQuad { x: root._trOutX; y: root._trOutY; controlX: root._topRight; controlY: 0 }
            PathLine { x: root._brInX; y: root._brInY }
            PathQuad { x: root._brOutX; y: root._h; controlX: root._botRight; controlY: root._h }
            PathLine { x: root._blInX; y: root._h }
            PathQuad { x: root._blOutX; y: root._blOutY; controlX: root._botLeft; controlY: root._h }
            PathLine { x: root._tlInX; y: root._tlInY }
            PathQuad { x: root._tlOutX; y: 0; controlX: root._topLeft; controlY: 0 }
        }
    }

    // Parallelogram backdrop while loading or when image is unavailable
    Shape {
        anchors.fill: parent
        antialiasing: true
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            fillColor: root.fillColor
            strokeColor: "transparent"
            strokeWidth: 0
            startX: root._tlOutX
            startY: 0
            PathLine { x: root._trInX; y: 0 }
            PathQuad { x: root._trOutX; y: root._trOutY; controlX: root._topRight; controlY: 0 }
            PathLine { x: root._brInX; y: root._brInY }
            PathQuad { x: root._brOutX; y: root._h; controlX: root._botRight; controlY: root._h }
            PathLine { x: root._blInX; y: root._h }
            PathQuad { x: root._blOutX; y: root._blOutY; controlX: root._botLeft; controlY: root._h }
            PathLine { x: root._tlInX; y: root._tlInY }
            PathQuad { x: root._tlOutX; y: 0; controlX: root._topLeft; controlY: 0 }
        }
    }

    Icon {
        anchors.centerIn: parent
        text: root.fallbackIcon
        size: root.iconSize
        color: Theme.accent
        visible: !root.ready
    }

    // Dedicated image-only source wrapper enabling internal micro-zoom inside the parallelogram mask
    Item {
        id: artSource
        anchors.fill: parent
        clip: true
        visible: false
        layer.enabled: true
        layer.smooth: true

        Image {
            id: artImg
            anchors.fill: parent
            source: root.source
            sourceSize: Qt.size(root.sourceWidth, root.sourceHeight)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            retainWhileLoading: true
            cache: true
            smooth: true
            transformOrigin: Item.Center
            scale: root.focused ? 1.0 : 1.06

            Behavior on scale {
                NumberAnimation {
                    duration: root.zoomDuration
                    easing.type: Easing.OutCubic
                }
            }
        }
    }

    // Static layer.enabled: true guarantees a valid mask texture on Qt 6.11
    Item {
        id: skewMask
        anchors.fill: artSource
        visible: false
        layer.enabled: true
        layer.smooth: true

        Shape {
            anchors.fill: parent
            antialiasing: true
            preferredRendererType: Shape.CurveRenderer

            ShapePath {
                fillColor: "#ffffff"
                strokeColor: "transparent"
                strokeWidth: 0
                startX: root._tlOutX
                startY: 0
                PathLine { x: root._trInX; y: 0 }
                PathQuad { x: root._trOutX; y: root._trOutY; controlX: root._topRight; controlY: 0 }
                PathLine { x: root._brInX; y: root._brInY }
                PathQuad { x: root._brOutX; y: root._h; controlX: root._botRight; controlY: root._h }
                PathLine { x: root._blInX; y: root._h }
                PathQuad { x: root._blOutX; y: root._blOutY; controlX: root._botLeft; controlY: root._h }
                PathLine { x: root._tlInX; y: root._tlInY }
                PathQuad { x: root._tlOutX; y: 0; controlX: root._topLeft; controlY: 0 }
            }
        }
    }

    // MultiEffect applied exclusively to the image wrapper
    MultiEffect {
        anchors.fill: artSource
        source: artSource
        visible: root.useMask
        maskEnabled: true
        maskSource: skewMask
        maskThresholdMin: 0.4
        maskSpreadAtMin: 0.6
    }

    // Selective GPU-vector dim layer matching the exact parallelogram silhouette
    Shape {
        anchors.fill: parent
        visible: root.dimOpacity > 0.005
        opacity: root.dimOpacity
        antialiasing: true
        preferredRendererType: Shape.CurveRenderer

        Behavior on opacity {
            NumberAnimation {
                duration: root.zoomDuration
                easing.type: Easing.OutCubic
            }
        }

        ShapePath {
            fillColor: "#000000"
            strokeColor: "transparent"
            strokeWidth: 0
            startX: root._tlOutX
            startY: 0
            PathLine { x: root._trInX; y: 0 }
            PathQuad { x: root._trOutX; y: root._trOutY; controlX: root._topRight; controlY: 0 }
            PathLine { x: root._brInX; y: root._brInY }
            PathQuad { x: root._brOutX; y: root._h; controlX: root._botRight; controlY: root._h }
            PathLine { x: root._blInX; y: root._h }
            PathQuad { x: root._blOutX; y: root._blOutY; controlX: root._botLeft; controlY: root._h }
            PathLine { x: root._tlInX; y: root._tlInY }
            PathQuad { x: root._tlOutX; y: 0; controlX: root._topLeft; controlY: 0 }
        }
    }

    // Crisp vector outline tracing the parallelogram edges
    Shape {
        anchors.fill: parent
        visible: root.showBorder && root.borderWidth > 0
        antialiasing: true
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            fillColor: "transparent"
            strokeColor: root.borderColor
            strokeWidth: root.borderWidth
            startX: root._tlOutX
            startY: 0
            PathLine { x: root._trInX; y: 0 }
            PathQuad { x: root._trOutX; y: root._trOutY; controlX: root._topRight; controlY: 0 }
            PathLine { x: root._brInX; y: root._brInY }
            PathQuad { x: root._brOutX; y: root._h; controlX: root._botRight; controlY: root._h }
            PathLine { x: root._blInX; y: root._h }
            PathQuad { x: root._blOutX; y: root._blOutY; controlX: root._botLeft; controlY: root._h }
            PathLine { x: root._tlInX; y: root._tlInY }
            PathQuad { x: root._tlOutX; y: 0; controlX: root._topLeft; controlY: 0 }
        }
    }
}
