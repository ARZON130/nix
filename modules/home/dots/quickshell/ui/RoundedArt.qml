import QtQuick
import QtQuick.Effects
import ".."
import "../services"

// True rounded-corner image/art container for Qt 6.11:
// - Keeps artMask's layer.enabled statically true (visible: false) so MultiEffect always has a valid
//   mask texture when asynchronous Images finish loading (Qt omits hidden subtrees automatically).
// - Bounds VRAM decode via safe positive sourceSize and falls back to direct Image when radius <= 0.
// - Optional short crossfade on source changes (crossfade: true) respecting reducedMotion/gameMode.
Rectangle {
    id: root

    property string source: ""
    property string fallbackSource: ""
    property bool crossfade: false
    property bool fadeIn: false
    property bool cacheImage: true
    property int iconSize: 18
    property string fallbackIcon: "󰎈"
    property int maxSourceWidth: 256
    property int maxSourceHeight: 256
    property int borderWidth: 1
    property color borderColor: Theme.borderSoft

    property bool _useFallback: false
    readonly property string _resolvedSource: (root._useFallback && root.fallbackSource !== "")
        ? root.fallbackSource
        : (root.source !== "" ? root.source : root.fallbackSource)
    property string _displaySource: root._resolvedSource
    property real _artOpacity: 1.0

    onSourceChanged: root._useFallback = false
    onFallbackSourceChanged: {
        if (root.source === "")
            root._useFallback = false;
    }

    readonly property bool reducedMotion: Theme.animScale <= 0.001 || HardwareService.gameMode
    readonly property bool ready: artImg.status === Image.Ready
    property real _readyOpacity: root.fadeIn ? (root.ready ? 1.0 : 0.0) : 1.0
    readonly property int innerRad: Math.max(0, root.radius - root.borderWidth)
    readonly property bool useMask: root.ready && root.innerRad > 0 && artImg.width > 0 && artImg.height > 0

    Behavior on _readyOpacity {
        enabled: root.fadeIn && !root.reducedMotion && root.visible
        NumberAnimation {
            duration: Math.round(140 * Theme.animScale)
            easing.type: Easing.OutCubic
        }
    }

    radius: Theme.radiusSm
    color: Theme.surfaceHigh
    border.width: root.borderWidth
    border.color: root.borderColor
    clip: true

    Behavior on _displaySource {
        enabled: root.crossfade && !root.reducedMotion && root.visible
        SequentialAnimation {
            NumberAnimation {
                target: root
                property: "_artOpacity"
                to: 0.0
                duration: Math.round(90 * Theme.animScale)
                easing.type: Easing.OutCubic
            }
            PropertyAction {}
            NumberAnimation {
                target: root
                property: "_artOpacity"
                to: 1.0
                duration: Math.round(160 * Theme.animScale)
                easing.type: Easing.OutCubic
            }
        }
    }

    Icon {
        anchors.centerIn: parent
        text: root.fallbackIcon
        size: root.iconSize
        color: Theme.accent
        visible: !root.ready
    }

    Image {
        id: artImg
        anchors.fill: parent
        anchors.margins: root.borderWidth
        source: root._displaySource
        sourceSize.width: Math.max(32, Math.min(Math.max(32, root.maxSourceWidth), Math.round(Math.max(32, root.width) * 1.5)))
        sourceSize.height: Math.max(32, Math.min(Math.max(32, root.maxSourceHeight), Math.round(Math.max(32, root.height) * 1.5)))
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        retainWhileLoading: true
        cache: root.cacheImage
        smooth: true
        visible: root.ready && !root.useMask
        opacity: root._artOpacity * root._readyOpacity
        onStatusChanged: {
            if (status === Image.Error && !root._useFallback && root.fallbackSource !== "" && root.fallbackSource !== root.source)
                root._useFallback = true;
        }
    }

    Rectangle {
        id: artMask
        anchors.fill: artImg
        radius: root.innerRad
        color: "#ffffff"
        layer.enabled: true
        layer.smooth: true
        visible: false
    }

    MultiEffect {
        anchors.fill: artImg
        source: artImg
        visible: root.useMask
        opacity: root._artOpacity * root._readyOpacity
        maskEnabled: true
        maskSource: artMask
        maskThresholdMin: 0.5
        maskSpreadAtMin: 1.0
    }
}
