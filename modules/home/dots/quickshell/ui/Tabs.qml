import QtQuick
import ".."

// Segmented Material 3 tab selector (used by Clock Today/Calendar and Media Player/My Music).
Rectangle {
    id: root

    property var tabs: []
    property string currentId: ""

    signal selected(string tabId)

    implicitHeight: 34
    radius: Theme.radiusPill
    color: Theme.alpha(Theme.surfaceLow, 0.85)
    border.width: 1
    border.color: Theme.borderSoft

    Row {
        anchors.fill: parent
        anchors.margins: 3
        spacing: 3

        Repeater {
            model: root.tabs

            Rectangle {
                required property var modelData
                readonly property bool isActive: modelData.id === root.currentId

                width: Math.max(40, Math.floor((root.width - 6 - Math.max(0, root.tabs.length - 1) * 3) / Math.max(1, root.tabs.length)))
                height: parent.height
                radius: Theme.radiusPill
                color: isActive ? Theme.accent : (tabMa.containsMouse ? Theme.bgHover : "transparent")

                Behavior on color {
                    ColorAnimation { duration: 140 }
                }

                Row {
                    anchors.centerIn: parent
                    spacing: (modelData.icon && modelData.icon !== "") ? 6 : 0

                    Icon {
                        visible: !!modelData.icon && modelData.icon !== ""
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData.icon || ""
                        size: 13
                        color: isActive ? Theme.fgAccent : Theme.subtext
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData.label || ""
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        font.weight: isActive ? Font.Bold : Font.Medium
                        color: isActive ? Theme.fgAccent : Theme.text
                    }
                }

                MouseArea {
                    id: tabMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.selected(modelData.id)
                }
            }
        }
    }
}
