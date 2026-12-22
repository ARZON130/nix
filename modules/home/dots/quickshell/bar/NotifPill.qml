import QtQuick
import ".."
import "../ui"
import "../services"

// Top bar Notifications pill: bell icon + DND indicator + history counter badge.
// Left-click opens notification center; right-click toggles Do Not Disturb.
Pill {
    id: root

    signal openNotifs()

    horizontalPadding: 9
    interactive: true
    onClicked: root.openNotifs()
    onRightClicked: HardwareService.toggleDnd()

    Row {
        spacing: 5

        Icon {
            anchors.verticalCenter: parent.verticalCenter
            size: 14
            text: HardwareService.dndPaused ? "󰂛" : "󰂚"
            color: HardwareService.dndPaused ? Theme.warning
                 : (HardwareService.notifCount > 0 ? Theme.accent : Theme.secondary)
        }

        Rectangle {
            visible: HardwareService.notifCount > 0 && !HardwareService.dndPaused
            anchors.verticalCenter: parent.verticalCenter
            height: 16
            width: Math.max(16, countTxt.implicitWidth + 8)
            radius: Theme.radiusPill
            color: Theme.accentTint
            border.width: 1
            border.color: Theme.accentBorder

            Text {
                id: countTxt
                anchors.centerIn: parent
                text: HardwareService.notifCount > 9 ? "9+" : String(HardwareService.notifCount)
                font.family: Theme.fontFamily
                font.pixelSize: 10
                font.weight: Font.Bold
                color: Theme.accent
            }
        }
    }
}
