import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."
import "../ui"
import "../services"

// Native Material 3 Glass notification toast deck on the focused monitor.
// Completely unmaps (visible: false) whenever there are no active toasts so Hyprland's
// direct_scanout on 180Hz fullscreen games is never blocked by an idle overlay surface.
Variants {
    id: root
    model: Quickshell.screens

    PanelWindow {
        id: win
        required property var modelData

        readonly property string screenName: modelData ? String(modelData.name) : ""
        readonly property string targetName: {
            const focused = HyprService.focusedMonitorName;
            const list = Quickshell.screens || [];
            for (let i = 0; i < list.length; i++) {
                if (list[i] && String(list[i].name) === focused)
                    return focused;
            }
            return list.length > 0 && list[0] ? String(list[0].name) : "";
        }
        readonly property bool isTarget: win.screenName === win.targetName
        readonly property bool hasToasts: NotificationService.toasts.length > 0

        screen: modelData
        visible: win.isTarget && win.hasToasts
        color: "transparent"

        WlrLayershell.namespace: "arzon-qs-toasts"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusiveZone: 0

        anchors {
            top: !Prefs.barBottom
            bottom: Prefs.barBottom
            right: true
        }

        margins {
            top: Prefs.barBottom ? 0 : (Prefs.effectiveTopMargin + Prefs.barHeight + 10)
            bottom: Prefs.barBottom ? (Prefs.effectiveTopMargin + Prefs.barHeight + 10) : 0
            right: Math.max(12, Prefs.effectiveSideMargin)
        }

        implicitWidth: 376
        implicitHeight: Math.max(1, toastCol.implicitHeight + 12)

        mask: Region {
            item: toastCol
        }

        HoverHandler {
            onHoveredChanged: NotificationService.hovered = hovered
        }

        Column {
            id: toastCol
            width: 364
            anchors.right: parent.right
            anchors.top: Prefs.barBottom ? undefined : parent.top
            anchors.bottom: Prefs.barBottom ? parent.bottom : undefined
            spacing: 8

            Repeater {
                model: win.isTarget ? NotificationService.toasts : []

                Rectangle {
                    id: card
                    required property var modelData

                    width: toastCol.width
                    height: cardBody.implicitHeight + 22
                    radius: Theme.radius + 2
                    color: Theme.alpha(Theme.mix(Theme.surfaceContainer, Theme.primaryContainer, 0.08), 0.95)
                    border.width: 1
                    border.color: modelData.critical ? Theme.error : (modelData.otpCode !== "" ? Theme.accent : Theme.pillBorder)
                    clip: true

                    // Left urgency/accent indicator strip
                    Rectangle {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: 3
                        color: card.modelData.critical ? Theme.error
                             : (card.modelData.otpCode !== "" ? Theme.success : Theme.accent)
                    }

                    // Right-click anywhere on toast dismisses immediately
                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.RightButton
                        onClicked: NotificationService.dismissToast(card.modelData.uid)
                    }

                    Column {
                        id: cardBody
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.leftMargin: 14
                        anchors.rightMargin: 12
                        anchors.topMargin: 11
                        spacing: 6

                        // Header: App icon/name + Close button
                        Item {
                            width: parent.width
                            height: 20

                            Row {
                                anchors.left: parent.left
                                anchors.right: closeBtn.left
                                anchors.rightMargin: 6
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 7

                                Image {
                                    id: appImg
                                    visible: card.modelData.iconPath !== "" && status === Image.Ready
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 16
                                    height: 16
                                    source: card.modelData.iconPath
                                    asynchronous: true
                                    smooth: true
                                }

                                Icon {
                                    visible: !appImg.visible
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: card.modelData.critical ? "󰀦" : (card.modelData.otpCode !== "" ? "󰌋" : "󰂚")
                                    size: 13
                                    color: card.modelData.critical ? Theme.error
                                         : (card.modelData.otpCode !== "" ? Theme.success : Theme.accent)
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - 24
                                    text: card.modelData.app || "System"
                                    font.family: Theme.fontSans
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                    color: card.modelData.critical ? Theme.error : Theme.accent
                                    elide: Text.ElideRight
                                }
                            }

                            Rectangle {
                                id: closeBtn
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                width: 20
                                height: 20
                                radius: 10
                                color: closeMa.containsMouse ? Theme.alpha(Theme.error, 0.22) : "transparent"

                                Icon {
                                    anchors.centerIn: parent
                                    text: "󰅖"
                                    size: 11
                                    color: closeMa.containsMouse ? Theme.error : Theme.subtext
                                }

                                MouseArea {
                                    id: closeMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: NotificationService.dismissToast(card.modelData.uid)
                                }
                            }
                        }

                        // Summary
                        Text {
                            visible: !!card.modelData.summary && card.modelData.summary !== ""
                            width: parent.width
                            text: card.modelData.summary
                            font.family: Theme.fontSans
                            font.pixelSize: 13
                            font.weight: Font.Bold
                            color: Theme.text
                            wrapMode: Text.WordWrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }

                        // Body
                        Text {
                            visible: !!card.modelData.body && card.modelData.body !== ""
                            width: parent.width
                            text: card.modelData.body
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            color: Theme.inkMuted
                            wrapMode: Text.WordWrap
                            maximumLineCount: 4
                            elide: Text.ElideRight
                        }

                        // Action chips (1-click 2FA/OTP Copy Code + app-provided actions)
                        Flow {
                            visible: (card.modelData.otpCode !== "") || (card.modelData.actions && card.modelData.actions.length > 0)
                            width: parent.width
                            spacing: 6

                            Chip {
                                visible: card.modelData.otpCode !== ""
                                icon: "󰆏"
                                label: "Copy " + card.modelData.otpCode
                                active: true
                                chipHeight: 26
                                fontSize: 11
                                padX: 10
                                onClicked: NotificationService.copyOtp(card.modelData.uid, card.modelData.otpCode)
                            }

                            Repeater {
                                model: card.modelData.actions || []

                                Chip {
                                    required property var modelData
                                    label: modelData.text
                                    chipHeight: 26
                                    fontSize: 11
                                    padX: 10
                                    onClicked: NotificationService.invokeAction(card.modelData.uid, modelData.id)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
