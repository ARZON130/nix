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
    property bool fadeIn: true
    property int zoomDuration: Theme.animScale <= 0.001 ? 0 : Math.round(240 * Theme.animScale)

    readonly property bool ready: artImg.status === Image.Ready
    readonly property bool useMask: root.ready && root.width > 8 && root.height > 8

    // Symmetric inset (3px on all 4 sides) so 2px border and 4px focus halo stay 100% inside bounds
    // without clipping any edge or corner on either side.
    readonly property real _pad: 3.0
    readonly property real _w: Math.max(8, root.width)
    readonly property real _h: Math.max(8, root.height)
    readonly property real _x0: _pad
    readonly property real _y0: _pad
    readonly property real _x1: Math.max(_pad + 2, _w - _pad)
    readonly property real _y1: Math.max(_pad + 2, _h - _pad)
    readonly property real _innerW: _x1 - _x0
    readonly property real _innerH: _y1 - _y0
    readonly property real _skAbs: Math.min(Math.abs(root.skewOffset), Math.max(0, (_innerW - 4) * 0.45))
    readonly property real _topLeft: root.skewOffset >= 0 ? (_x0 + _skAbs) : _x0
    readonly property real _topRight: root.skewOffset >= 0 ? _x1 : (_x1 - _skAbs)
    readonly property real _botRight: root.skewOffset >= 0 ? (_x1 - _skAbs) : _x1
    readonly property real _botLeft: root.skewOffset >= 0 ? _x0 : (_x0 + _skAbs)
    readonly property real _slantSx: _botLeft - _topLeft
    readonly property real _slantLen: Math.max(0.001, Math.sqrt(_slantSx * _slantSx + _innerH * _innerH))
    readonly property real _flatW: Math.max(0.001, _topRight - _topLeft)
    readonly property real _rEff: Math.max(0, Math.min(root.cornerRadius, _flatW * 0.5 - 1, _slantLen * 0.5 - 1))
    readonly property real _rUx: _rEff * _slantSx / _slantLen
    readonly property real _rUy: _rEff * _innerH / _slantLen
    readonly property real _tlInX: _topLeft + _rUx
    readonly property real _tlInY: _y0 + _rUy
    readonly property real _tlOutX: _topLeft + _rEff
    readonly property real _trInX: _topRight - _rEff
    readonly property real _trOutX: _topRight + _rUx
    readonly property real _trOutY: _y0 + _rUy
    readonly property real _brInX: _botRight - _rUx
    readonly property real _brInY: _y1 - _rUy
    readonly property real _brOutX: _botRight - _rEff
    readonly property real _blInX: _botLeft + _rEff
    readonly property real _blOutX: _botLeft - _rUx
    readonly property real _blOutY: _y1 - _rUy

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
            startY: root._y0
            PathLine { x: root._trInX; y: root._y0 }
            PathQuad { x: root._trOutX; y: root._trOutY; controlX: root._topRight; controlY: root._y0 }
            PathLine { x: root._brInX; y: root._brInY }
            PathQuad { x: root._brOutX; y: root._y1; controlX: root._botRight; controlY: root._y1 }
            PathLine { x: root._blInX; y: root._y1 }
            PathQuad { x: root._blOutX; y: root._blOutY; controlX: root._botLeft; controlY: root._y1 }
            PathLine { x: root._tlInX; y: root._tlInY }
            PathQuad { x: root._tlOutX; y: root._y0; controlX: root._topLeft; controlY: root._y0 }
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
            strokeColor: Theme.alpha(root.haloColor, 0.24)
            strokeWidth: 4
            startX: root._tlOutX
            startY: root._y0
            PathLine { x: root._trInX; y: root._y0 }
            PathQuad { x: root._trOutX; y: root._trOutY; controlX: root._topRight; controlY: root._y0 }
            PathLine { x: root._brInX; y: root._brInY }
            PathQuad { x: root._brOutX; y: root._y1; controlX: root._botRight; controlY: root._y1 }
            PathLine { x: root._blInX; y: root._y1 }
            PathQuad { x: root._blOutX; y: root._blOutY; controlX: root._botLeft; controlY: root._y1 }
            PathLine { x: root._tlInX; y: root._tlInY }
            PathQuad { x: root._tlOutX; y: root._y0; controlX: root._topLeft; controlY: root._y0 }
        }
    }

    // Parallelogram backdrop while loading or fading in (hides once masked art is opaque)
    Shape {
        anchors.fill: parent
        visible: artFx.opacity < 0.99
        antialiasing: true
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            fillColor: root.fillColor
            strokeColor: "transparent"
            strokeWidth: 0
            startX: root._tlOutX
            startY: root._y0
            PathLine { x: root._trInX; y: root._y0 }
            PathQuad { x: root._trOutX; y: root._trOutY; controlX: root._topRight; controlY: root._y0 }
            PathLine { x: root._brInX; y: root._brInY }
            PathQuad { x: root._brOutX; y: root._y1; controlX: root._botRight; controlY: root._y1 }
            PathLine { x: root._blInX; y: root._y1 }
            PathQuad { x: root._blOutX; y: root._blOutY; controlX: root._botLeft; controlY: root._y1 }
            PathLine { x: root._tlInX; y: root._tlInY }
            PathQuad { x: root._tlOutX; y: root._y0; controlX: root._topLeft; controlY: root._y0 }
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
            sourceSize: Qt.size(Math.max(32, Math.round(root.sourceWidth)), Math.max(32, Math.round(root.sourceHeight)))
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            retainWhileLoading: true
            cache: false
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

    // MultiEffect applied exclusively to the image wrapper with short smooth ready fade-in
    MultiEffect {
        id: artFx
        anchors.fill: artSource
        source: artSource
        visible: root.useMask
        opacity: root.useMask ? 1.0 : 0.0
        maskEnabled: true
        maskSource: skewMask
        maskThresholdMin: 0.5
        maskSpreadAtMin: 0.15

        Behavior on opacity {
            enabled: root.fadeIn && root.zoomDuration > 0
            NumberAnimation {
                duration: Math.min(160, Math.round(140 * Theme.animScale))
                easing.type: Easing.OutCubic
            }
        }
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
            startY: root._y0
            PathLine { x: root._trInX; y: root._y0 }
            PathQuad { x: root._trOutX; y: root._trOutY; controlX: root._topRight; controlY: root._y0 }
            PathLine { x: root._brInX; y: root._brInY }
            PathQuad { x: root._brOutX; y: root._y1; controlX: root._botRight; controlY: root._y1 }
            PathLine { x: root._blInX; y: root._y1 }
            PathQuad { x: root._blOutX; y: root._blOutY; controlX: root._botLeft; controlY: root._y1 }
            PathLine { x: root._tlInX; y: root._tlInY }
            PathQuad { x: root._tlOutX; y: root._y0; controlX: root._topLeft; controlY: root._y0 }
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
            startY: root._y0
            PathLine { x: root._trInX; y: root._y0 }
            PathQuad { x: root._trOutX; y: root._trOutY; controlX: root._topRight; controlY: root._y0 }
            PathLine { x: root._brInX; y: root._brInY }
            PathQuad { x: root._brOutX; y: root._y1; controlX: root._botRight; controlY: root._y1 }
            PathLine { x: root._blInX; y: root._y1 }
            PathQuad { x: root._blOutX; y: root._blOutY; controlX: root._botLeft; controlY: root._y1 }
            PathLine { x: root._tlInX; y: root._tlInY }
            PathQuad { x: root._tlOutX; y: root._y0; controlX: root._topLeft; controlY: root._y0 }
        }
    }
}
