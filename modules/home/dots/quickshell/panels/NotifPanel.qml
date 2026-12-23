import QtQuick
import ".."
import "../ui"
import "../services"

// Notification history & delivery mode popup ("Popups" | "Panel Only" | "DND")
// backed by dunstctl with OSD spam filtering.
PopupSurface {
    id: root

    align: "right"
    panelWidth: 372
    panelHeight: 492
    layerNamespace: "arzon-qs-notif"

    onOpenChanged: HardwareService.notifOpen = root.open

    Column {
        anchors.fill: parent
        spacing: 10

        // Header
        Item {
            width: parent.width
            height: 28

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Prefs.notifMode === "dnd" ? "󰂛" : (Prefs.notifMode === "panel" ? "󰂞" : "󰂚")
                    size: 16
                    color: Prefs.notifMode === "dnd" ? Theme.warning : (Prefs.notifMode === "panel" ? Theme.tertiary : Theme.accent)
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Notifications"
                    font.family: Theme.fontFamily
                    font.pixelSize: 15
                    font.weight: Font.Bold
                    color: Theme.text
                }
            }

            Chip {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                icon: "󰎟"
                label: "Clear"
                fontSize: 11
                chipHeight: 26
                padX: 8
                onClicked: HardwareService.clearNotifs()
            }
        }

        // Delivery mode segmented switcher: Popups | Panel Only | DND
        Tabs {
            width: parent.width
            height: 32
            currentId: Prefs.notifMode
            tabs: [
                { id: "popups", label: "Popups",     icon: "󰂚" },
                { id: "panel",  label: "Panel Only", icon: "󰂞" },
                { id: "dnd",    label: "DND",        icon: "󰂛" }
            ]
            onSelected: (mode) => HardwareService.setNotifMode(mode)
        }

        // Mode explanation hint
        Text {
            width: parent.width
            text: Prefs.notifMode === "popups"
                ? "Banners show on screen and stay saved here."
                : (Prefs.notifMode === "panel"
                    ? "On-screen banners hidden; alerts stay logged here."
                    : "Do Not Disturb active: banners and sounds muted.")
            font.family: Theme.fontFamily
            font.pixelSize: 10
            color: Theme.subtext
            elide: Text.ElideRight
        }

        // Empty state
        Card {
            visible: HardwareService.notifications.length === 0
            width: parent.width
            height: parent.height - 96
            padX: 16
            padY: 20

            Column {
                anchors.centerIn: parent
                spacing: 8

                Icon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Prefs.notifMode === "dnd" ? "󰂛" : (Prefs.notifMode === "panel" ? "󰂞" : "󰂚")
                    size: 28
                    color: Theme.subtext
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Prefs.notifMode === "dnd" ? "Do Not Disturb enabled"
                        : (Prefs.notifMode === "panel" ? "Silent on screen · No pending alerts" : "All caught up")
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
            height: parent.height - 96
            clip: true
            spacing: 7
            boundsBehavior: Flickable.StopAtBounds
            model: HardwareService.notifications

            delegate: Card {
                id: notifCard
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
                            text: notifCard.modelData.app || "System"
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: notifCard.modelData.urgency === "CRITICAL" ? Theme.error : Theme.accent
                            elide: Text.ElideRight
                        }

                        Icon {
                            text: "󰅖"
                            size: 12
                            color: Theme.subtext

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: HardwareService.removeNotif(notifCard.modelData.id)
                            }
                        }
                    }

                    Text {
                        visible: !!notifCard.modelData.summary && notifCard.modelData.summary !== ""
                        width: parent.width
                        text: notifCard.modelData.summary || ""
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        color: Theme.text
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }

                    Text {
                        visible: !!notifCard.modelData.body && notifCard.modelData.body !== ""
                        width: parent.width
                        text: notifCard.modelData.body || ""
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
