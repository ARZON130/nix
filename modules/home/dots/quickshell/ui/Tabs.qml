import QtQuick
import ".."

// Segmented Material 3 tab selector with a single spring-gliding active indicator pill
// (used by Clock Today/Calendar, Media Player/My Music, and Notifications modes).
Rectangle {
    id: root

    property var tabs: []
    property string currentId: ""

    signal selected(string tabId)

    readonly property int tabCount: Math.max(1, root.tabs ? root.tabs.length : 1)
    readonly property int activeIndex: {
        if (!root.tabs) return 0;
        for (let i = 0; i < root.tabs.length; i++) {
            if (root.tabs[i] && root.tabs[i].id === root.currentId)
                return i;
        }
        return -1;
    }
    readonly property int tabSpacing: 3
    readonly property int innerW: Math.max(40, root.width - 6)
    readonly property int cellW: Math.max(40, Math.floor((root.innerW - Math.max(0, root.tabCount - 1) * root.tabSpacing) / root.tabCount))

    implicitHeight: 34
    radius: Theme.radiusPill
    color: Theme.alpha(Theme.surfaceLow, 0.85)
    border.width: 1
    border.color: Theme.borderSoft

    Item {
        id: track
        anchors.fill: parent
        anchors.margins: 3

        // Single sliding active pill with 180Hz spatial spring / jiggle
        Rectangle {
            id: activePill
            visible: root.activeIndex >= 0
            x: Math.max(0, root.activeIndex) * (root.cellW + root.tabSpacing)
            y: 0
            width: root.cellW
            height: track.height
            radius: Theme.radiusPill
            color: Theme.accent
            z: 0

            Behavior on x {
                Anim { type: Anim.SpatialSpring }
            }
            Behavior on width {
                Anim { type: Anim.FastSpatial }
            }
            Behavior on color {
                ColorAnimation { duration: Theme.animFast }
            }
        }

        Row {
            anchors.fill: parent
            spacing: root.tabSpacing
            z: 1

            Repeater {
                model: root.tabs

                Rectangle {
                    id: tabItem
                    required property var modelData
                    readonly property bool isActive: modelData.id === root.currentId

                    width: root.cellW
                    height: parent.height
                    radius: Theme.radiusPill
                    color: (!isActive && tabMa.containsMouse) ? Theme.bgHover : "transparent"
                    scale: tabMa.pressed ? 0.96 : (tabMa.containsMouse && !isActive ? 1.02 : 1.0)

                    Behavior on color {
                        ColorAnimation { duration: Theme.animFast }
                    }
                    Behavior on scale {
                        Anim { type: Anim.Jiggle }
                    }

                    Row {
                        anchors.centerIn: parent
                        spacing: (tabItem.modelData.icon && tabItem.modelData.icon !== "") ? 6 : 0

                        Icon {
                            visible: !!tabItem.modelData.icon && tabItem.modelData.icon !== ""
                            anchors.verticalCenter: parent.verticalCenter
                            text: tabItem.modelData.icon || ""
                            size: 13
                            color: tabItem.isActive ? Theme.fgAccent : Theme.subtext

                            Behavior on color { ColorAnimation { duration: Theme.animFast } }
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: tabItem.modelData.label || ""
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fs(12)
                            font.weight: tabItem.isActive ? Font.Bold : Font.Medium
                            color: tabItem.isActive ? Theme.fgAccent : Theme.text

                            Behavior on color { ColorAnimation { duration: Theme.animFast } }
                        }
                    }

                    MouseArea {
                        id: tabMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.selected(tabItem.modelData.id)
                    }
                }
            }
        }
    }
}
