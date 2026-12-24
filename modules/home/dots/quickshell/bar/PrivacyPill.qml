import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."
import "../ui"
import "../services"

// Reactive PipeWire privacy indicator pill (Microphone / Camera / Screen Share).
// Completely hidden (0px, visible: false) when idle; shows color-coded icons when active,
// a click-through hover tooltip, and opens PrivacyPopup on click for details & quick controls.
Pill {
    id: root

    property var targetScreen: null

    signal openPrivacy()

    readonly property bool anyActive: PrivacyService.anyActive
    readonly property bool showTooltip: hoverCheck.hovered && !root.active && root.anyActive && !HyprService.activeFullscreen

    visible: Prefs.showPrivacy && root.anyActive
    horizontalPadding: 9
    interactive: true
    onClicked: root.openPrivacy()

    Row {
        id: iconRow
        spacing: 6

        Text {
            visible: PrivacyService.micActive
            anchors.verticalCenter: parent.verticalCenter
            text: "󰍬"
            font.family: Theme.iconFont
            font.pixelSize: 14
            color: Theme.warning
        }

        Text {
            visible: PrivacyService.cameraActive
            anchors.verticalCenter: parent.verticalCenter
            text: "󰄀"
            font.family: Theme.iconFont
            font.pixelSize: 14
            color: Theme.success
        }

        Text {
            visible: PrivacyService.screenActive
            anchors.verticalCenter: parent.verticalCenter
            text: "󰍹"
            font.family: Theme.iconFont
            font.pixelSize: 14
            color: Theme.error
        }
    }

    HoverHandler {
        id: hoverCheck
    }

    // Lightweight click-through hover tooltip (unmapped when not hovered -> zero 180Hz impact)
    Loader {
        active: root.showTooltip

        sourceComponent: PanelWindow {
            id: tipWin

            Binding {
                target: tipWin
                property: "screen"
                value: root.targetScreen
                when: root.targetScreen !== null
            }

            visible: true
            color: "transparent"
            WlrLayershell.namespace: "arzon-qs-osd"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

            Region { id: emptyMask }
            mask: emptyMask

            anchors {
                top: !Prefs.barBottom
                bottom: Prefs.barBottom
                right: true
            }

            margins {
                top: Prefs.barBottom ? 0 : (Prefs.effectiveTopMargin + Prefs.barHeight + 6)
                bottom: Prefs.barBottom ? (Prefs.effectiveTopMargin + Prefs.barHeight + 6) : 0
                right: Math.max(12, Prefs.effectiveSideMargin + 120)
            }

            implicitWidth: tipCard.implicitWidth
            implicitHeight: tipCard.implicitHeight

            Rectangle {
                id: tipCard
                implicitWidth: Math.min(280, Math.max(140, tipCol.implicitWidth + 20))
                implicitHeight: tipCol.implicitHeight + 14
                radius: Theme.radiusSm + 2
                color: Theme.bg
                border.width: 1
                border.color: Theme.pillBorder

                Column {
                    id: tipCol
                    anchors.centerIn: parent
                    spacing: 4

                    Repeater {
                        model: PrivacyService.rows

                        Row {
                            required property var modelData
                            spacing: 6

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.icon
                                font.family: Theme.iconFont
                                font.pixelSize: 12
                                color: modelData.kind === "screen" ? Theme.error
                                     : (modelData.kind === "camera" ? Theme.success : Theme.warning)
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.title + ": " + (modelData.apps || []).join(", ")
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.Medium
                                color: Theme.text
                            }
                        }
                    }
                }
            }
        }
    }
}
