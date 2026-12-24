import QtQuick
import ".."
import "../ui"
import "../services"

// Top bar Notifications pill: bell icon reflecting 3 modes (Popups | Panel-only | DND)
// backed directly by native NotificationService. Left-click opens panel; right-click cycles; middle-click DND.
Pill {
    id: root

    signal openNotifs()

    readonly property bool isDnd: Prefs.notifMode === "dnd"
    readonly property bool isPanelOnly: Prefs.notifMode === "panel"
    readonly property bool showBadge: NotificationService.count > 0 && !root.isDnd

    horizontalPadding: 9
    interactive: true
    onClicked: root.openNotifs()
    onRightClicked: NotificationService.cycleMode()
    onMiddleClicked: NotificationService.toggleDnd(true)

    Row {
        spacing: root.showBadge ? 5 : 0

        Icon {
            anchors.verticalCenter: parent.verticalCenter
            size: 14
            text: root.isDnd ? "󰂛" : (root.isPanelOnly ? "󰂞" : "󰂚")
            color: root.isDnd ? Theme.warning
                 : (root.isPanelOnly ? Theme.tertiary
                 : (NotificationService.count > 0 ? Theme.accent : Theme.secondary))

            Behavior on color { ColorAnimation { duration: Theme.animFast } }
        }

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            height: 16
            width: root.showBadge ? Math.max(16, countTxt.implicitWidth + 8) : 0
            opacity: root.showBadge ? 1.0 : 0.0
            scale: root.showBadge ? 1.0 : 0.7
            visible: width > 0.5 || opacity > 0.01
            clip: true
            radius: Theme.radiusPill
            color: root.isPanelOnly ? Theme.alpha(Theme.tertiary, 0.20) : Theme.accentTint
            border.width: 1
            border.color: root.isPanelOnly ? Theme.alpha(Theme.tertiary, 0.56) : Theme.accentBorder

            Behavior on width { Anim { type: Anim.FastSpatial } }
            Behavior on opacity { Anim { type: Anim.FastEffects } }
            Behavior on scale { Anim { type: Anim.FastEffects } }

            Text {
                id: countTxt
                anchors.centerIn: parent
                text: NotificationService.count > 9 ? "9+" : String(NotificationService.count)
                font.family: Theme.fontMono
                font.pixelSize: 10
                font.weight: Font.Bold
                color: root.isPanelOnly ? Theme.tertiary : Theme.accent
            }
        }
    }
}
