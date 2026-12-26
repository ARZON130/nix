import QtQuick
import ".."
import "../ui"
import "../services"

// Shared compact Wallpaper Filter Bar:
// - 13 clickable HSL hue swatches (12x30° chromatic wheel + Mono) with toggle-to-All
// - Compact Orientation (All / Wide / Tall) & Sort (Color / Recent / Res / A–Z) chips
// Zero idle cost, strict int font sizes, 180Hz-safe.
Item {
    id: root

    property int colorFilter: -1
    property string orientFilter: "all"
    property string sortMode: Prefs.wallpaperSortMode

    signal colorSelected(int bucket)
    signal orientCycled()
    signal sortCycled(int delta)

    readonly property bool reducedMotion: Theme.animScale <= 0.001 || HardwareService.gameMode
    readonly property var activeOrient: WallpaperService.orientInfo(root.orientFilter)
    readonly property var activeSort: WallpaperService.sortInfo(root.sortMode)

    implicitHeight: 26
    height: 26

    // Left: 13 clickable color swatches inside a compact rounded pill + active hue label
    Row {
        id: leftGroup
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        spacing: 6

        Rectangle {
            id: swatchPill
            anchors.verticalCenter: parent.verticalCenter
            height: 24
            width: swatchRow.implicitWidth + 12
            radius: Theme.radiusPill
            color: Theme.alpha(Theme.surfaceLow, 0.88)
            border.width: 1
            border.color: root.colorFilter !== -1 ? Theme.accentBorder : Theme.borderSoft

            Behavior on border.color {
                ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast }
            }

            Row {
                id: swatchRow
                anchors.centerIn: parent
                spacing: 3

                Repeater {
                    model: WallpaperService.colorBuckets

                    Item {
                        id: swItem
                        required property var modelData
                        readonly property int bucket: Math.round(Number(modelData.bucket))
                        readonly property bool isSelected: root.colorFilter === swItem.bucket
                        readonly property bool anyActive: root.colorFilter !== -1

                        width: 15
                        height: 20

                        // Subtle glow halo behind active swatch
                        Rectangle {
                            anchors.centerIn: parent
                            width: 16
                            height: 16
                            radius: 8
                            visible: swItem.isSelected
                            color: Theme.alpha(swItem.modelData.color, 0.36)
                        }

                        Rectangle {
                            anchors.centerIn: parent
                            width: 11
                            height: 11
                            radius: swItem.isSelected ? 4 : 6
                            color: swItem.modelData.color
                            border.width: swItem.isSelected ? 2 : (swMa.containsMouse ? 1 : 0)
                            border.color: Theme.text
                            opacity: (!swItem.anyActive || swItem.isSelected)
                                ? 1.0
                                : (swMa.containsMouse ? 0.90 : 0.42)
                            scale: swMa.pressed
                                ? 0.88
                                : (swItem.isSelected ? 1.24 : (swMa.containsMouse ? 1.16 : 1.0))

                            Behavior on scale {
                                NumberAnimation {
                                    duration: root.reducedMotion ? 0 : Math.round(120 * Theme.animScale)
                                    easing.type: Easing.OutCubic
                                }
                            }
                            Behavior on opacity {
                                NumberAnimation {
                                    duration: root.reducedMotion ? 0 : Math.round(120 * Theme.animScale)
                                    easing.type: Easing.OutCubic
                                }
                            }
                            Behavior on radius {
                                NumberAnimation {
                                    duration: root.reducedMotion ? 0 : Math.round(120 * Theme.animScale)
                                    easing.type: Easing.OutCubic
                                }
                            }
                        }

                        MouseArea {
                            id: swMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.colorSelected(swItem.isSelected ? -1 : swItem.bucket)
                        }
                    }
                }
            }
        }

        // Compact clear pill showing active hue name when filtering by color
        Rectangle {
            visible: root.colorFilter !== -1
            anchors.verticalCenter: parent.verticalCenter
            height: 22
            width: Math.round(hueBadgeRow.implicitWidth) + 12
            radius: Theme.radiusPill
            color: hueClearMa.containsMouse ? Theme.bgHover : Theme.accentTint
            border.width: 1
            border.color: Theme.accentBorder

            Behavior on color {
                ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast }
            }

            Row {
                id: hueBadgeRow
                anchors.centerIn: parent
                spacing: 4

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: WallpaperService.colorLabel(root.colorFilter)
                    font.family: Theme.fontSans
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    color: Theme.accent
                }

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "󰅖"
                    size: 10
                    color: Theme.accent
                }
            }

            MouseArea {
                id: hueClearMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.colorSelected(-1)
            }
        }
    }

    // Right: Compact Orientation & Sort chips
    Row {
        id: rightGroup
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 6

        Chip {
            anchors.verticalCenter: parent.verticalCenter
            icon: root.activeOrient.icon
            label: root.activeOrient.label
            active: root.orientFilter !== "all"
            chipHeight: 24
            iconSize: 11
            fontSize: 10
            padX: 8
            onClicked: root.orientCycled()
        }

        Chip {
            anchors.verticalCenter: parent.verticalCenter
            icon: root.activeSort.icon
            label: root.activeSort.label
            active: false
            chipHeight: 24
            iconSize: 11
            fontSize: 10
            padX: 8
            onClicked: root.sortCycled(1)
            onRightClicked: root.sortCycled(-1)
        }
    }
}
