import QtQuick
import ".."
import "../ui"
import "../services"

// Clean session & power menu (Lock, Suspend, Log Out, Reboot, Shut Down).
PopupSurface {
    id: root

    signal lockRequested()

    align: "right"
    panelWidth: 250
    panelHeight: 274
    layerNamespace: "arzon-qs-power"

    readonly property var actions: [
        { id: "lock",     icon: "󰌾", label: "Lock Screen", danger: false },
        { id: "suspend",  icon: "󰤄", label: "Suspend",     danger: false },
        { id: "logout",   icon: "󰍃", label: "Log Out",     danger: false },
        { id: "reboot",   icon: "󰜉", label: "Reboot",      danger: true  },
        { id: "shutdown", icon: "⏻", label: "Shut Down",   danger: true  }
    ]

    Column {
        anchors.fill: parent
        spacing: 6

        Row {
            width: parent.width
            height: 26
            spacing: 8

            Icon {
                anchors.verticalCenter: parent.verticalCenter
                text: "⏻"
                size: 15
                color: Theme.error
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "Session & Power"
                font.family: Theme.fontFamily
                font.pixelSize: 14
                font.weight: Font.Bold
                color: Theme.text
            }
        }

        Repeater {
            model: root.actions

            Rectangle {
                required property var modelData
                width: parent.width
                height: 38
                radius: Theme.radiusSm
                color: actMa.containsMouse
                     ? (modelData.danger ? Theme.alpha(Theme.error, 0.22) : Theme.bgHover)
                     : Theme.bgTile
                border.width: 1
                border.color: actMa.containsMouse
                            ? (modelData.danger ? Theme.error : Theme.accentBorder)
                            : Theme.borderSoft

                Row {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 10

                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData.icon
                        size: 15
                        color: modelData.danger ? Theme.error : Theme.accent
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData.label
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        color: Theme.text
                    }
                }

                MouseArea {
                    id: actMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.closeRequested();
                        if (modelData.id === "lock")
                            root.lockRequested();
                        else
                            HardwareService.powerAction(modelData.id);
                    }
                }
            }
        }
    }
}
