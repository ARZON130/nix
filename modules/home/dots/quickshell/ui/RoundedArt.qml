import QtQuick
import QtQuick.Effects
import ".."

// True rounded-corner album art cover with themed musical-note fallback.
Rectangle {
    id: root

    property string source: ""
    property int iconSize: 18
    property string fallbackIcon: "󰎈"

    radius: Theme.radiusSm
    color: Theme.surfaceHigh
    border.width: 1
    border.color: Theme.borderSoft
    clip: true

    Icon {
        anchors.centerIn: parent
        text: root.fallbackIcon
        size: root.iconSize
        color: Theme.accent
        visible: artImg.status !== Image.Ready
    }

    Image {
        id: artImg
        anchors.fill: parent
        source: root.source
        sourceSize.width: Math.max(32, Math.min(256, Math.round(root.width * 2)))
        sourceSize.height: Math.max(32, Math.min(256, Math.round(root.height * 2)))
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
        smooth: true
        visible: false
    }

    Rectangle {
        id: artMask
        anchors.fill: parent
        radius: root.radius
        layer.enabled: true
        visible: false
    }

    MultiEffect {
        anchors.fill: parent
        source: artImg
        visible: artImg.status === Image.Ready
        maskEnabled: true
        maskSource: artMask
        maskThresholdMin: 0.5
        maskSpreadAtMin: 1.0
    }
}
