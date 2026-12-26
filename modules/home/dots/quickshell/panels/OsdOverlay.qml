import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."
import "../ui"
import "../services"

// Native click-through Material 3 Expressive Glass OSD overlay (mask: Region {}).
// - Progress modes (volume, brightness): Android 16 / M3 Expressive thick filled capsule
//   with a high-contrast gliding handle that pop-swaps between numeric readout and icon.
// - Message modes (Caps Lock, Game Mode, DND, Audio Output, Mic): compact icon + text pill.
// - Strictly unmapped when hidden so it never interferes with 180Hz games / direct_scanout.
PanelWindow {
    id: root

    property bool _shown: false
    property bool _revealed: false
    property bool _showNumeric: false
    property bool _displayNumeric: root._showNumeric

    readonly property bool reducedMotion: Theme.animScale <= 0.001 || HardwareService.gameMode

    readonly property var targetScreenObj: {
        const list = Quickshell.screens || [];
        const focused = HyprService.focusedMonitorName;
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].name === focused)
                return list[i];
        }
        return list.length > 0 ? list[0] : null;
    }

    readonly property int padX: OsdService.hasProgress ? 10 : 16
    readonly property int maxLabelWidth: 240
    readonly property int capsuleW: 240
    readonly property int capsuleH: 28
    readonly property int handleW: 40
    readonly property int handleH: 24

    readonly property int iconColW: Math.max(22, Math.ceil(widestIconMetrics.tightBoundingRect.width))
    readonly property int msgColW: Math.min(root.maxLabelWidth, Math.ceil(Math.max(labelMetrics.advanceWidth, detailMetrics.advanceWidth)))

    readonly property int contentW: OsdService.hasProgress
        ? root.capsuleW
        : (OsdService.label === "" ? root.iconColW : (root.iconColW + 11 + root.msgColW))

    readonly property int cardW: root.padX * 2 + root.contentW
    readonly property int cardH: OsdService.hasProgress
        ? (root.capsuleH + 18)
        : ((OsdService.detail !== "" && !OsdService.hasProgress) ? 54 : 46)

    readonly property real progressFrac: Math.max(0.0, Math.min(1.0, OsdService.value / Math.max(1, OsdService.maxValue)))
    property real animFrac: root.progressFrac

    readonly property color toneFillColor: OsdService.danger
        ? Theme.error
        : (OsdService.warning ? Theme.warning : Theme.accent)
    readonly property color handleBgColor: OsdService.danger
        ? Theme.fgError
        : Theme.text
    readonly property color handleFgColor: OsdService.danger
        ? Theme.error
        : Theme.surface

    function _triggerNumericPop() {
        if (!OsdService.open || !OsdService.hasProgress) {
            popSwapTimer.stop();
            root._showNumeric = false;
            return;
        }
        if (OsdService.danger) {
            popSwapTimer.stop();
            root._showNumeric = false;
            return;
        }
        root._showNumeric = true;
        popSwapTimer.restart();
    }

    Behavior on animFrac {
        enabled: root._revealed && !root.reducedMotion
        Anim { type: Anim.FastEffects }
    }

    Behavior on _displayNumeric {
        enabled: root._shown && !root.reducedMotion
        SequentialAnimation {
            NumberAnimation {
                target: handleFace
                property: "scale"
                to: 0.3
                duration: Math.round(90 * Theme.animScale)
                easing.type: Easing.InCubic
            }
            PropertyAction {}
            NumberAnimation {
                target: handleFace
                property: "scale"
                to: 1.0
                duration: Math.round(90 * Theme.animScale)
                easing.type: Easing.OutCubic
            }
        }
    }

    Connections {
        target: OsdService
        function onOpenChanged() {
            if (OsdService.open) {
                closeTimer.stop();
                root._triggerNumericPop();
                if (Prefs.animSpeed === "off") {
                    openTimer.stop();
                    root._shown = true;
                    root._revealed = true;
                } else if (!root._shown) {
                    root._revealed = false;
                    root._shown = true;
                    openTimer.restart();
                } else {
                    root._revealed = true;
                }
            } else {
                openTimer.stop();
                popSwapTimer.stop();
                root._revealed = false;
                if (root._shown) {
                    if (Prefs.animSpeed === "off") {
                        root._shown = false;
                        root._showNumeric = false;
                    } else {
                        closeTimer.restart();
                    }
                }
            }
        }
        function onValueChanged() {
            root._triggerNumericPop();
        }
        function onDangerChanged() {
            root._triggerNumericPop();
        }
        function onHasProgressChanged() {
            root._triggerNumericPop();
        }
    }

    Component.onDestruction: {
        openTimer.stop();
        closeTimer.stop();
        popSwapTimer.stop();
    }

    Timer {
        id: openTimer
        interval: 16
        repeat: false
        onTriggered: {
            if (OsdService.open)
                root._revealed = true;
        }
    }

    Timer {
        id: closeTimer
        interval: Math.max(20, Theme.animExit + 20)
        repeat: false
        onTriggered: {
            if (!OsdService.open) {
                root._shown = false;
                root._showNumeric = false;
            }
        }
    }

    Timer {
        id: popSwapTimer
        interval: 500
        repeat: false
        onTriggered: root._showNumeric = false
    }

    TextMetrics {
        id: widestIconMetrics
        font.family: Theme.iconFont
        font.pixelSize: 20
        text: "󰕾"
    }

    TextMetrics {
        id: labelMetrics
        font.family: Theme.fontSans
        font.pixelSize: 13
        font.weight: Font.Bold
        text: OsdService.label
    }

    TextMetrics {
        id: detailMetrics
        font.family: Theme.fontSans
        font.pixelSize: 10
        font.weight: Font.Medium
        text: OsdService.detail
    }

    Binding {
        target: root
        property: "screen"
        value: root.targetScreenObj
        when: root.targetScreenObj !== null
    }

    visible: root._shown
    color: "transparent"

    WlrLayershell.namespace: "arzon-qs-osd"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusiveZone: 0

    // Empty input mask: 100% click-through, never blocks clicks or steals focus
    mask: Region {}

    anchors {
        bottom: true
    }

    margins {
        bottom: Prefs.barBottom ? (Prefs.barHeight + Prefs.effectiveTopMargin + 22) : 64
    }

    implicitWidth: root.cardW + 24
    implicitHeight: root.cardH + 24

    Item {
        id: stage
        anchors.centerIn: parent
        width: root.cardW
        height: root.cardH
        opacity: root._revealed ? 1.0 : 0.0
        scale: root._revealed ? 1.0 : 0.92
        transformOrigin: Item.Bottom

        Behavior on width {
            enabled: root._shown
            Anim { type: Anim.FastSpatial }
        }
        Behavior on opacity {
            enabled: root._shown
            Anim { type: Anim.FastEffects }
        }
        Behavior on scale {
            enabled: root._shown
            Anim { type: root._revealed ? Anim.FastSpatial : Anim.FastEffects }
        }

        // Subtle elevation halo
        Rectangle {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 3
            width: parent.width + 8
            height: parent.height + 6
            radius: Theme.radiusPill
            color: Theme.alpha(Theme.scrim, 0.28)
        }

        Rectangle {
            anchors.fill: parent
            radius: Theme.radiusPill
            color: Theme.alpha(Theme.mix(Theme.surfaceContainer, Theme.primaryContainer, 0.10), 0.94)
            border.width: 1
            border.color: OsdService.danger
                ? Theme.error
                : (OsdService.warning
                    ? Theme.warning
                    : (OsdService.swatchColor !== "" ? OsdService.swatchColor : Theme.pillBorder))

            Behavior on border.color { ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast } }

            // MODE A: Android 16 / M3 Expressive Thick Filled Capsule with Pop-Swap Handle
            Rectangle {
                id: filledCapsule
                visible: OsdService.hasProgress
                anchors.centerIn: parent
                width: root.capsuleW
                height: root.capsuleH
                radius: Math.round(height / 2)
                color: Theme.bgTrack
                clip: true

                readonly property int handleX: 2 + Math.round((width - root.handleW - 4) * root.animFrac)

                // Continuous filled progress track coupled to gliding handle
                Rectangle {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: Math.max(root.handleW + 4, Math.min(parent.width, filledCapsule.handleX + root.handleW + 2))
                    radius: Math.round(height / 2)
                    color: root.toneFillColor

                    Behavior on color { ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast } }
                }

                // Discreet Muted / Boost status hint in the open track area when relevant
                Text {
                    visible: OsdService.danger && OsdService.detail !== ""
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: capsuleHandle.right
                    anchors.right: parent.right
                    anchors.leftMargin: 10
                    anchors.rightMargin: 12
                    horizontalAlignment: Text.AlignHCenter
                    text: OsdService.detail
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    color: Theme.error
                    elide: Text.ElideRight
                }

                // High-contrast gliding capsule handle with Icon <-> Percentage pop-swap
                Rectangle {
                    id: capsuleHandle
                    x: filledCapsule.handleX
                    anchors.verticalCenter: parent.verticalCenter
                    width: root.handleW
                    height: root.handleH
                    radius: Math.round(height / 2)
                    color: root.handleBgColor
                    border.width: OsdService.warning ? 1 : 0
                    border.color: Theme.warning

                    Behavior on color { ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast } }

                    Item {
                        id: handleFace
                        anchors.centerIn: parent
                        width: parent.width
                        height: parent.height
                        scale: 1.0

                        Icon {
                            visible: !root._displayNumeric
                            anchors.centerIn: parent
                            text: OsdService.icon
                            size: 14
                            color: root.handleFgColor
                        }

                        Text {
                            visible: root._displayNumeric
                            anchors.centerIn: parent
                            text: OsdService.label
                            font.family: Theme.fontMono
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: root.handleFgColor
                        }
                    }
                }
            }

            // MODE B: Message + optional detail (Caps Lock, Game Mode, Mic, Audio Output, etc.)
            Row {
                visible: !OsdService.hasProgress
                anchors.centerIn: parent
                spacing: 11

                // Stabilized icon / color swatch column
                Item {
                    width: root.iconColW
                    height: 24
                    anchors.verticalCenter: parent.verticalCenter

                    Rectangle {
                        visible: OsdService.swatchColor !== ""
                        anchors.centerIn: parent
                        width: 20
                        height: 20
                        radius: 10
                        color: OsdService.swatchColor !== "" ? OsdService.swatchColor : "transparent"
                        border.width: 2
                        border.color: Theme.alpha(Theme.text, 0.35)
                    }

                    Icon {
                        visible: OsdService.swatchColor === ""
                        anchors.centerIn: parent
                        text: OsdService.icon
                        size: 20
                        color: OsdService.danger ? Theme.error : (OsdService.warning ? Theme.warning : Theme.accent)
                    }
                }

                Column {
                    visible: OsdService.label !== ""
                    anchors.verticalCenter: parent.verticalCenter
                    width: root.msgColW
                    spacing: 1

                    Text {
                        width: parent.width
                        text: OsdService.label
                        font.family: Theme.fontSans
                        font.pixelSize: 13
                        font.weight: Font.Bold
                        color: OsdService.danger ? Theme.error : (OsdService.warning ? Theme.warning : Theme.text)
                        elide: Text.ElideRight
                        maximumLineCount: 1
                    }

                    Text {
                        visible: OsdService.detail !== ""
                        width: parent.width
                        text: OsdService.detail
                        font.family: Theme.fontSans
                        font.pixelSize: 10
                        font.weight: Font.Medium
                        color: Theme.inkMuted
                        elide: Text.ElideRight
                        maximumLineCount: 1
                    }
                }
            }
        }
    }
}
