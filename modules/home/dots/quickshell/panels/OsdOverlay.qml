import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."
import "../ui"
import "../services"

// Native click-through Material 3 Glass OSD overlay (mask: Region {}).
// Unmapped when hidden so it never interferes with direct_scanout on 180Hz games;
// stabilized icon & readout columns via TextMetrics prevent horizontal jitter.
PanelWindow {
    id: root

    property bool _shown: false
    property bool _revealed: false

    readonly property var targetScreenObj: {
        const list = Quickshell.screens || [];
        const focused = HyprService.focusedMonitorName;
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].name === focused)
                return list[i];
        }
        return list.length > 0 ? list[0] : null;
    }

    readonly property int padX: 16
    readonly property int padY: 12
    readonly property int gap: 14
    readonly property int barWidth: 156
    readonly property int maxLabelWidth: 240

    readonly property int iconColW: Math.max(22, Math.ceil(widestIconMetrics.tightBoundingRect.width))
    readonly property int pctColW: Math.max(40, Math.ceil(pctMetrics.advanceWidth))
    readonly property int msgColW: Math.min(root.maxLabelWidth, Math.ceil(Math.max(labelMetrics.advanceWidth, detailMetrics.advanceWidth)))

    readonly property int contentW: OsdService.hasProgress
        ? (root.iconColW + root.gap + root.barWidth + root.gap + root.pctColW)
        : (OsdService.label === "" ? root.iconColW : (root.iconColW + 11 + root.msgColW))

    readonly property int cardW: root.padX * 2 + root.contentW
    readonly property int cardH: (OsdService.detail !== "" && !OsdService.hasProgress) ? 54 : 46

    Connections {
        target: OsdService
        function onOpenChanged() {
            if (OsdService.open) {
                closeTimer.stop();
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
                root._revealed = false;
                if (root._shown) {
                    if (Prefs.animSpeed === "off")
                        root._shown = false;
                    else
                        closeTimer.restart();
                }
            }
        }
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
            if (!OsdService.open)
                root._shown = false;
        }
    }

    TextMetrics {
        id: widestIconMetrics
        font.family: Theme.iconFont
        font.pixelSize: 20
        text: "󰕾"
    }

    TextMetrics {
        id: pctMetrics
        font.family: Theme.fontMono
        font.pixelSize: 13
        font.weight: Font.Bold
        text: "150%"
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
            border.color: OsdService.danger ? Theme.error : (OsdService.warning ? Theme.warning : Theme.pillBorder)

            Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

            Row {
                anchors.centerIn: parent
                spacing: OsdService.hasProgress ? root.gap : 11

                // Stabilized icon column
                Item {
                    width: root.iconColW
                    height: 24
                    anchors.verticalCenter: parent.verticalCenter

                    Icon {
                        anchors.centerIn: parent
                        text: OsdService.icon
                        size: 20
                        color: OsdService.danger ? Theme.error : (OsdService.warning ? Theme.warning : Theme.accent)
                    }
                }

                // Progress bar (Volume / Brightness)
                Rectangle {
                    visible: OsdService.hasProgress
                    anchors.verticalCenter: parent.verticalCenter
                    width: root.barWidth
                    height: 7
                    radius: Theme.radiusPill
                    color: Theme.bgTrack
                    clip: true

                    Rectangle {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: Math.max(0, Math.min(parent.width, Math.round(parent.width * (OsdService.value / Math.max(1, OsdService.maxValue)))))
                        radius: Theme.radiusPill
                        color: OsdService.danger ? Theme.error : (OsdService.warning ? Theme.warning : Theme.accent)

                        Behavior on width {
                            enabled: root._revealed
                            Anim { type: Anim.FastEffects }
                        }
                        Behavior on color { ColorAnimation { duration: Theme.animFast } }
                    }
                }

                // Percentage readout (progress mode)
                Text {
                    visible: OsdService.hasProgress
                    anchors.verticalCenter: parent.verticalCenter
                    width: root.pctColW
                    horizontalAlignment: Text.AlignRight
                    text: OsdService.label
                    font.family: Theme.fontMono
                    font.pixelSize: 13
                    font.weight: Font.Bold
                    color: OsdService.danger ? Theme.error : (OsdService.warning ? Theme.warning : Theme.text)
                }

                // Message + optional detail (message mode)
                Column {
                    visible: !OsdService.hasProgress && OsdService.label !== ""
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
