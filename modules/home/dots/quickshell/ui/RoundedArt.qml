import QtQuick
import QtQuick.Effects
import ".."

// True rounded-corner image/art container for Qt 6.11:
// - Keeps artMask's layer.enabled statically true (visible: false) so MultiEffect always has a valid
//   mask texture when asynchronous Images finish loading (Qt omits hidden subtrees automatically).
// - Bounds VRAM decode via safe positive sourceSize and falls back to direct Image when radius <= 0.
Rectangle {
    id: root

    property string source: ""
    property int iconSize: 18
    property string fallbackIcon: "󰎈"
    property int maxSourceWidth: 256
    property int maxSourceHeight: 256
    property int borderWidth: 1
    property color borderColor: Theme.borderSoft

    readonly property bool ready: artImg.status === Image.Ready
    readonly property int innerRad: Math.max(0, root.radius - root.borderWidth)
    readonly property bool useMask: root.ready && root.innerRad > 0 && artImg.width > 0 && artImg.height > 0

    radius: Theme.radiusSm
    color: Theme.surfaceHigh
    border.width: root.borderWidth
    border.color: root.borderColor
    clip: true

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
        source: root.source
        sourceSize.width: Math.max(32, Math.min(Math.max(32, root.maxSourceWidth), Math.round(Math.max(32, root.width) * 1.5)))
        sourceSize.height: Math.max(32, Math.min(Math.max(32, root.maxSourceHeight), Math.round(Math.max(32, root.height) * 1.5)))
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        retainWhileLoading: true
        cache: true
        smooth: true
        visible: root.ready && !root.useMask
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
        maskEnabled: true
        maskSource: artMask
        maskThresholdMin: 0.5
        maskSpreadAtMin: 1.0
    }
}
