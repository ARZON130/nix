import QtQuick
import ".."
import "../ui"

// Discrete top-bar reference pin indicator & safe click-through escape control.
// Hidden completely (visible: false) when zero pins are active.
// Provides 1-click actions: exit/toggle click-through Tracing Mode, hide/show all pins, or close all pins.
Pill {
    id: root

    property int pinCount: 0
    property bool anyTracing: false
    property bool pinsHidden: false

    signal toggleTracingRequested()
    signal toggleHideRequested()
    signal closeAllRequested()

    visible: root.pinCount > 0
    active: root.anyTracing
    horizontalPadding: 8
    interactive: false

    Row {
        id: row
        spacing: 5

        // Primary 1-click badge: immediately disables Tracing click-through when active, or toggles Tracing
        Rectangle {
            id: mainBtn
            anchors.verticalCenter: parent.verticalCenter
            height: Math.max(20, Prefs.barHeight - 8)
            width: mainRow.implicitWidth + 10
            radius: Theme.radiusPill
            color: root.anyTracing
                ? (mainMa.containsMouse ? Theme.alpha(Theme.warning, 0.34) : Theme.alpha(Theme.warning, 0.22))
                : (mainMa.containsMouse ? Theme.bgHover : "transparent")
            border.width: root.anyTracing ? 1 : 0
            border.color: Theme.alpha(Theme.warning, 0.72)

            Behavior on color {
                ColorAnimation { duration: 130 }
            }

            Row {
                id: mainRow
                anchors.centerIn: parent
                spacing: 5

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.anyTracing ? "󰈈" : "󰐃"
                    font.family: Theme.iconFont
                    font.pixelSize: 13
                    color: root.anyTracing ? Theme.warning : (root.pinsHidden ? Theme.inkMuted : Theme.accent)
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.anyTracing
                        ? ("Tracing (" + root.pinCount + ")")
                        : (root.pinsHidden ? ("Hidden (" + root.pinCount + ")") : String(root.pinCount))
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fs(11)
                    font.weight: Font.Bold
                    color: root.anyTracing ? Theme.warning : (root.pinsHidden ? Theme.inkMuted : Theme.text)
                }
            }

            MouseArea {
                id: mainMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.toggleTracingRequested()
            }
        }

        // 1-click Hide / Show all pins
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: 20
            height: 20
            radius: 10
            color: hideMa.containsMouse ? Theme.bgHover : "transparent"

            Text {
                anchors.centerIn: parent
                text: root.pinsHidden ? "󰈉" : "󰈈"
                font.family: Theme.iconFont
                font.pixelSize: 12
                color: root.pinsHidden ? Theme.accent : Theme.subtext
            }

            MouseArea {
                id: hideMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.toggleHideRequested()
            }
        }

        // 1-click Close all pins
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: 20
            height: 20
            radius: 10
            color: closeMa.containsMouse ? Theme.alpha(Theme.error, 0.24) : "transparent"

            Text {
                anchors.centerIn: parent
                text: "󰅖"
                font.family: Theme.iconFont
                font.pixelSize: 12
                color: closeMa.containsMouse ? Theme.error : Theme.subtext
            }

            MouseArea {
                id: closeMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.closeAllRequested()
            }
        }
    }
}
