import QtQuick
import ".."

// Tactile 3D mechanical keycap in pure QML (zero Shape / MultiEffect, strict Qt 6.11 int metrics).
// Visually distinguishes modifiers (Super/Shift/Ctrl/Alt), collapsed ranges (<1–9>, <Direction>),
// and standard keys with a crisp raised bottom bevel ledge.
Rectangle {
    id: root

    property string label: ""
    property int pixelSize: Theme.fs(10)
    property int padX: 7
    property int padY: 2
    property int borderWidth: 1
    property int extraBottomBorderWidth: 2
    property int capRadius: 5

    readonly property bool isModifier: {
        const t = root.label;
        return t === "Super" || t === "Shift" || t === "Ctrl" || t === "Alt" || t === "Meta";
    }
    readonly property bool isRange: root.label.length >= 3
        && root.label.charAt(0) === "<"
        && root.label.charAt(root.label.length - 1) === ">"

    readonly property color ledgeColor: root.isModifier
        ? Theme.alpha(Theme.accent, 0.58)
        : (root.isRange ? Theme.alpha(Theme.tertiary, 0.56) : Theme.alpha(Theme.outline, 0.65))
    readonly property color faceColor: root.isModifier
        ? Theme.mix(Theme.surfaceHighest, Theme.primaryContainer, 0.44)
        : (root.isRange
            ? Theme.mix(Theme.surfaceHigh, Theme.tertiaryContainer, 0.34)
            : Theme.surfaceHigh)
    readonly property color textColor: root.isModifier
        ? Theme.accent
        : (root.isRange ? Theme.tertiary : Theme.text)

    implicitWidth: Math.max(24, Math.ceil(keyText.implicitWidth) + root.padX * 2 + root.borderWidth * 2)
    implicitHeight: Math.ceil(keyText.implicitHeight) + root.padY * 2 + root.borderWidth * 2 + root.extraBottomBorderWidth
    width: implicitWidth
    height: implicitHeight
    radius: root.capRadius
    color: root.ledgeColor

    Rectangle {
        id: keyFace
        anchors.fill: parent
        anchors.topMargin: root.borderWidth
        anchors.leftMargin: root.borderWidth
        anchors.rightMargin: root.borderWidth
        anchors.bottomMargin: root.borderWidth + root.extraBottomBorderWidth
        radius: Math.max(2, root.capRadius - root.borderWidth)
        color: root.faceColor

        // Subtle top bevel highlight for mechanical keycap depth
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Math.max(2, parent.radius)
            anchors.rightMargin: Math.max(2, parent.radius)
            y: 0
            height: 1
            color: Theme.alpha(Theme.text, root.isModifier ? 0.16 : 0.10)
        }

        Text {
            id: keyText
            anchors.centerIn: parent
            text: root.label
            font.family: Theme.fontMono
            font.pixelSize: Math.round(root.pixelSize)
            font.weight: (root.isModifier || root.isRange) ? Font.Bold : Font.DemiBold
            color: root.textColor
        }
    }
}
