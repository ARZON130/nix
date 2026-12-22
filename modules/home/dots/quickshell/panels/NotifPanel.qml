import QtQuick
import ".."
import "../ui"
import "../services"

// Notification history & Do Not Disturb popup backed by dunstctl / notif-ctl.sh.
PopupSurface {
    id: root

    align: "right"
    panelWidth: 360
    panelHeight: 460
    layerNamespace: "arzon-qs-notif"

    onOpenChanged: HardwareService.notifOpen = root.open

    Column {
        anchors.fill: parent
        spacing: 10

        // Header
        Row {
            width: parent.width
            height: 28
            spacing: 8

            Icon {
                anchors.verticalCenter: parent.verticalCenter
                text: HardwareService.dndPaused ? "󰂛" : "󰂚"
                size: 16
                color: HardwareService.dndPaused ? Theme.warning : Theme.accent
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "Notifications"
                font.family: Theme.fontFamily
                font.pixelSize: 15
                font.weight: Font.Bold
                color: Theme.text
            }

            Item {
                width: Math.max(8, parent.width - 252)
                height: 1
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "DND"
                font.family: Theme.fontFamily
                font.pixelSize: 11
                font.weight: Font.DemiBold
                color: Theme.subtext
            }

            Switch {
                anchors.verticalCenter: parent.verticalCenter
                checked: HardwareService.dndPaused
                activeColor: Theme.warning
                onToggled: HardwareService.toggleDnd()
            }

            Chip {
                anchors.verticalCenter: parent.verticalCenter
                icon: "󰎟"
                chipHeight: 26
                padX: 7
                onClicked: HardwareService.clearNotifs()
            }
        }

        // Empty state
        Card {
            visible: HardwareService.notifications.length === 0
            width: parent.width
            height: parent.height - 42
            padX: 16
            padY: 20

            Column {
                anchors.centerIn: parent
                spacing: 8

                Icon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: HardwareService.dndPaused ? "󰂛" : "󰂚"
                    size: 28
                    color: Theme.subtext
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: HardwareService.dndPaused ? "Do Not Disturb enabled" : "All caught up"
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    color: Theme.text
                }
            }
        }

        // Notification History ListView
        ListView {
            visible: HardwareService.notifications.length > 0
            width: parent.width
            height: parent.height - 42
            clip: true
            spacing: 7
            boundsBehavior: Flickable.StopAtBounds
            model: HardwareService.notifications

            delegate: Card {
                required property var modelData
                width: ListView.view.width
                padX: 11
                padY: 9

                Column {
                    width: parent.width
                    spacing: 4

                    Row {
                        width: parent.width
                        spacing: 6

                        Text {
                            width: parent.width - 26
                            text: modelData.app || "System"
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: modelData.urgency === "CRITICAL" ? Theme.error : Theme.accent
                            elide: Text.ElideRight
                        }

                        Icon {
                            text: "󰅖"
                            size: 12
                            color: Theme.subtext

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: HardwareService.removeNotif(modelData.id)
                            }
                        }
                    }

                    Text {
                        visible: !!modelData.summary && modelData.summary !== ""
                        width: parent.width
                        text: modelData.summary || ""
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        color: Theme.text
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }

                    Text {
                        visible: !!modelData.body && modelData.body !== ""
                        width: parent.width
                        text: modelData.body || ""
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        color: Theme.subtext
                        wrapMode: Text.WordWrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }
}
