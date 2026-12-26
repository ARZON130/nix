import QtQuick
import ".."
import "../ui"
import "../services"

// Minimalist gallery-first Wallpaper top control strip:
// - Left: collapsible Palette button (hides the 13 HSL+Mono swatches by default; shows active hue dot + clear)
//   + inline expandable swatch tray + discreet Orientation & Sort pills.
// - Right (optional via showActions: true): discreet icon actions for Carousel/Grid, Favorites, Live, Random, Refresh.
// Zero idle cost, strict int font sizes, 180Hz-safe.
Item {
    id: root

    property int colorFilter: -1
    property string orientFilter: "all"
    property string sortMode: Prefs.wallpaperSortMode
    property bool swatchesOpen: false

    // Optional unified gallery actions (used by MorphDockLauncher to replace the heavy left rail)
    property bool showActions: false
    property string viewMode: "carousel"
    property bool favoritesOnly: false
    property bool liveReload: true
    property bool scanning: false
    property int favoriteCount: 0

    signal colorSelected(int bucket)
    signal orientCycled()
    signal sortCycled(int delta)
    signal viewModeSelected(string mode)
    signal favoritesToggled()
    signal liveToggled()
    signal randomRequested()
    signal refreshRequested()

    readonly property bool reducedMotion: Theme.animScale <= 0.001 || HardwareService.gameMode
    readonly property var activeOrient: WallpaperService.orientInfo(root.orientFilter)
    readonly property var activeSort: WallpaperService.sortInfo(root.sortMode)

    readonly property string activeSwatchHex: {
        const list = WallpaperService.colorBuckets || [];
        for (let i = 0; i < list.length; i++) {
            if (Math.round(Number(list[i].bucket)) === root.colorFilter)
                return String(list[i].color || Theme.accent);
        }
        return "";
    }

    implicitHeight: 28
    height: 28

    // === LEFT: Collapsible Palette Swatches + Discreet Orientation & Sort ===
    Row {
        id: leftGroup
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        spacing: 6

        // Compact Palette Toggle Pill (neutral icon in All mode; colored dot + x clear when active)
        Rectangle {
            id: paletteBtn
            anchors.verticalCenter: parent.verticalCenter
            height: 24
            width: Math.round(palRow.implicitWidth) + 14
            radius: Theme.radiusPill
            color: (root.swatchesOpen || root.colorFilter !== -1)
                ? Theme.accentTint
                : (palMa.containsMouse ? Theme.bgHover : Theme.alpha(Theme.surfaceLow, 0.72))
            border.width: 1
            border.color: (root.swatchesOpen || root.colorFilter !== -1)
                ? Theme.accentBorder
                : (palMa.containsMouse ? Theme.border : Theme.borderSoft)
            clip: true

            Behavior on color { ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast } }
            Behavior on border.color { ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast } }

            StateLayer {
                id: palState
                autoRipple: false
                hovered: palMa.containsMouse
                pressed: palMa.pressed
                radius: paletteBtn.radius
                tint: Theme.accent
            }

            MouseArea {
                id: palMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                z: 1
                onPressed: (mouse) => palState.triggerRipple(mouse.x, mouse.y)
                onClicked: root.swatchesOpen = !root.swatchesOpen
            }

            Row {
                id: palRow
                anchors.centerIn: parent
                spacing: 5
                z: 2

                // Neutral palette glyph when no color filter is active
                Icon {
                    visible: root.colorFilter === -1
                    anchors.verticalCenter: parent.verticalCenter
                    text: "󰏘"
                    size: 13
                    color: root.swatchesOpen ? Theme.accent : Theme.subtext
                }

                // Active hue dot when a color filter is selected
                Rectangle {
                    visible: root.colorFilter !== -1
                    anchors.verticalCenter: parent.verticalCenter
                    width: 10
                    height: 10
                    radius: 5
                    color: root.activeSwatchHex !== "" ? root.activeSwatchHex : Theme.accent
                    border.width: 1
                    border.color: Theme.alpha(Theme.text, 0.7)
                }

                Text {
                    visible: root.colorFilter !== -1
                    anchors.verticalCenter: parent.verticalCenter
                    text: WallpaperService.colorLabel(root.colorFilter)
                    font.family: Theme.fontSans
                    font.pixelSize: 10
                    font.weight: Font.DemiBold
                    color: Theme.text
                }

                // Inline quick-clear "x" only when a color filter is active
                Item {
                    visible: root.colorFilter !== -1
                    anchors.verticalCenter: parent.verticalCenter
                    width: 14
                    height: 16

                    Icon {
                        anchors.centerIn: parent
                        text: "󰅖"
                        size: 10
                        color: clearHueMa.containsMouse ? Theme.error : Theme.subtext
                    }

                    MouseArea {
                        id: clearHueMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.colorSelected(-1)
                    }
                }
            }
        }

        // Inline collapsible 13-swatch tray (collapsed by default for gallery-first minimalism)
        Rectangle {
            id: swatchTray
            anchors.verticalCenter: parent.verticalCenter
            height: 24
            width: root.swatchesOpen ? (Math.round(swatchRow.implicitWidth) + 12) : 0
            opacity: root.swatchesOpen ? 1.0 : 0.0
            visible: width > 1
            radius: Theme.radiusPill
            color: Theme.alpha(Theme.surfaceLow, 0.88)
            border.width: width > 8 ? 1 : 0
            border.color: Theme.borderSoft
            clip: true

            Behavior on width {
                enabled: !root.reducedMotion
                Anim { type: Anim.FastSpatial }
            }
            Behavior on opacity {
                enabled: !root.reducedMotion
                Anim { type: Anim.FastEffects }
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

                        width: 14
                        height: 20

                        Rectangle {
                            anchors.centerIn: parent
                            width: 15
                            height: 15
                            radius: 8
                            visible: swItem.isSelected
                            color: Theme.alpha(swItem.modelData.color, 0.36)
                        }

                        Rectangle {
                            anchors.centerIn: parent
                            width: 10
                            height: 10
                            radius: swItem.isSelected ? 4 : 5
                            color: swItem.modelData.color
                            border.width: swItem.isSelected ? 2 : (swMa.containsMouse ? 1 : 0)
                            border.color: Theme.text
                            opacity: (!swItem.anyActive || swItem.isSelected)
                                ? 1.0
                                : (swMa.containsMouse ? 0.90 : 0.45)
                            scale: swMa.pressed
                                ? 0.88
                                : (swItem.isSelected ? 1.22 : (swMa.containsMouse ? 1.14 : 1.0))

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

        // Discreet Orientation pill (subtle highlight only when Wide/Tall is active)
        Rectangle {
            id: orientBtn
            anchors.verticalCenter: parent.verticalCenter
            height: 24
            width: Math.round(orientRow.implicitWidth) + 14
            radius: Theme.radiusPill
            color: root.orientFilter !== "all"
                ? Theme.accentTint
                : (orientMa.containsMouse ? Theme.bgHover : Theme.alpha(Theme.surfaceLow, 0.64))
            border.width: 1
            border.color: root.orientFilter !== "all" ? Theme.accentBorder : Theme.borderSoft
            clip: true

            Behavior on color { ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast } }

            StateLayer {
                id: orientState
                autoRipple: false
                hovered: orientMa.containsMouse
                pressed: orientMa.pressed
                radius: orientBtn.radius
                tint: Theme.accent
            }

            Row {
                id: orientRow
                anchors.centerIn: parent
                spacing: 4

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.activeOrient.icon
                    size: 11
                    color: root.orientFilter !== "all" ? Theme.accent : Theme.subtext
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.activeOrient.label
                    font.family: Theme.fontSans
                    font.pixelSize: 10
                    font.weight: root.orientFilter !== "all" ? Font.DemiBold : Font.Medium
                    color: root.orientFilter !== "all" ? Theme.text : Theme.subtext
                }
            }

            MouseArea {
                id: orientMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onPressed: (mouse) => orientState.triggerRipple(mouse.x, mouse.y)
                onClicked: root.orientCycled()
            }
        }

        // Discreet Sort pill (left-click forward, right-click backward)
        Rectangle {
            id: sortBtn
            anchors.verticalCenter: parent.verticalCenter
            height: 24
            width: Math.round(sortRow.implicitWidth) + 14
            radius: Theme.radiusPill
            color: sortMa.containsMouse ? Theme.bgHover : Theme.alpha(Theme.surfaceLow, 0.64)
            border.width: 1
            border.color: Theme.borderSoft
            clip: true

            Behavior on color { ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast } }

            StateLayer {
                id: sortState
                autoRipple: false
                hovered: sortMa.containsMouse
                pressed: sortMa.pressed
                radius: sortBtn.radius
                tint: Theme.accent
            }

            Row {
                id: sortRow
                anchors.centerIn: parent
                spacing: 4

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.activeSort.icon
                    size: 11
                    color: Theme.subtext
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.activeSort.label
                    font.family: Theme.fontSans
                    font.pixelSize: 10
                    font.weight: Font.Medium
                    color: Theme.subtext
                }
            }

            MouseArea {
                id: sortMa
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onPressed: (mouse) => sortState.triggerRipple(mouse.x, mouse.y)
                onClicked: (mouse) => root.sortCycled(mouse.button === Qt.RightButton ? -1 : 1)
            }
        }
    }

    // === RIGHT: Discreet Icon Actions (Carousel/Grid, Favorites, Live, Random, Refresh) ===
    Row {
        id: rightActions
        visible: root.showActions
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 5

        // Compact Carousel / Grid segmented icon toggle
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            height: 24
            width: 52
            radius: Theme.radiusPill
            color: Theme.alpha(Theme.surfaceLow, 0.72)
            border.width: 1
            border.color: Theme.borderSoft

            Row {
                anchors.centerIn: parent
                spacing: 2

                // Carousel icon
                Rectangle {
                    id: carBtn
                    width: 22
                    height: 18
                    radius: 9
                    color: root.viewMode === "carousel"
                        ? Theme.accentTint
                        : (carMa.containsMouse ? Theme.bgHover : "transparent")
                    clip: true

                    StateLayer {
                        id: carState
                        autoRipple: false
                        hovered: carMa.containsMouse
                        pressed: carMa.pressed
                        radius: carBtn.radius
                        tint: Theme.accent
                    }

                    Icon {
                        anchors.centerIn: parent
                        text: "󰕬"
                        size: 12
                        color: root.viewMode === "carousel" ? Theme.accent : Theme.subtext
                    }

                    MouseArea {
                        id: carMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onPressed: (mouse) => carState.triggerRipple(mouse.x, mouse.y)
                        onClicked: root.viewModeSelected("carousel")
                    }
                }

                // Grid icon
                Rectangle {
                    id: grdBtn
                    width: 22
                    height: 18
                    radius: 9
                    color: root.viewMode === "grid"
                        ? Theme.accentTint
                        : (grdMa.containsMouse ? Theme.bgHover : "transparent")
                    clip: true

                    StateLayer {
                        id: grdState
                        autoRipple: false
                        hovered: grdMa.containsMouse
                        pressed: grdMa.pressed
                        radius: grdBtn.radius
                        tint: Theme.accent
                    }

                    Icon {
                        anchors.centerIn: parent
                        text: "󰕰"
                        size: 12
                        color: root.viewMode === "grid" ? Theme.accent : Theme.subtext
                    }

                    MouseArea {
                        id: grdMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onPressed: (mouse) => grdState.triggerRipple(mouse.x, mouse.y)
                        onClicked: root.viewModeSelected("grid")
                    }
                }
            }
        }

        // Favorites icon button (shows count strictly when favoriteCount > 0)
        Rectangle {
            id: favBtn
            anchors.verticalCenter: parent.verticalCenter
            height: 24
            width: root.favoriteCount > 0 ? (Math.round(favRow.implicitWidth) + 12) : 26
            radius: Theme.radiusPill
            color: root.favoritesOnly
                ? Theme.accentTint
                : (favMa.containsMouse ? Theme.bgHover : Theme.alpha(Theme.surfaceLow, 0.64))
            border.width: 1
            border.color: root.favoritesOnly ? Theme.accentBorder : Theme.borderSoft
            clip: true

            StateLayer {
                id: favState
                autoRipple: false
                hovered: favMa.containsMouse
                pressed: favMa.pressed
                radius: favBtn.radius
                tint: Theme.warning
            }

            Row {
                id: favRow
                anchors.centerIn: parent
                spacing: 4

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.favoritesOnly ? "󰓎" : "󰓒"
                    size: 12
                    color: root.favoritesOnly ? Theme.warning : Theme.subtext
                }

                Text {
                    visible: root.favoriteCount > 0
                    anchors.verticalCenter: parent.verticalCenter
                    text: String(root.favoriteCount)
                    font.family: Theme.fontMono
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    color: root.favoritesOnly ? Theme.warning : Theme.subtext
                }
            }

            MouseArea {
                id: favMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onPressed: (mouse) => favState.triggerRipple(mouse.x, mouse.y)
                onClicked: root.favoritesToggled()
            }
        }

        // Live preview toggle (discreet icon)
        Rectangle {
            id: liveBtn
            anchors.verticalCenter: parent.verticalCenter
            width: 26
            height: 24
            radius: Theme.radiusPill
            color: root.liveReload
                ? Theme.accentTint
                : (liveMa.containsMouse ? Theme.bgHover : Theme.alpha(Theme.surfaceLow, 0.64))
            border.width: 1
            border.color: root.liveReload ? Theme.accentBorder : Theme.borderSoft
            clip: true

            StateLayer {
                id: liveState
                autoRipple: false
                hovered: liveMa.containsMouse
                pressed: liveMa.pressed
                radius: liveBtn.radius
                tint: Theme.accent
            }

            Icon {
                anchors.centerIn: parent
                text: root.liveReload ? "󱐋" : "󰏤"
                size: 12
                color: root.liveReload ? Theme.accent : Theme.subtext
            }

            MouseArea {
                id: liveMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onPressed: (mouse) => liveState.triggerRipple(mouse.x, mouse.y)
                onClicked: root.liveToggled()
            }
        }

        // Random wallpaper icon
        Rectangle {
            id: randBtn
            anchors.verticalCenter: parent.verticalCenter
            width: 26
            height: 24
            radius: Theme.radiusPill
            color: randMa.containsMouse ? Theme.bgHover : Theme.alpha(Theme.surfaceLow, 0.64)
            border.width: 1
            border.color: Theme.borderSoft
            clip: true

            StateLayer {
                id: randState
                autoRipple: false
                hovered: randMa.containsMouse
                pressed: randMa.pressed
                radius: randBtn.radius
                tint: Theme.accent
            }

            Icon {
                anchors.centerIn: parent
                text: "󰒟"
                size: 12
                color: randMa.containsMouse ? Theme.text : Theme.subtext
            }

            MouseArea {
                id: randMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onPressed: (mouse) => randState.triggerRipple(mouse.x, mouse.y)
                onClicked: root.randomRequested()
            }
        }

        // Refresh wallpapers icon
        Rectangle {
            id: refBtn
            anchors.verticalCenter: parent.verticalCenter
            width: 26
            height: 24
            radius: Theme.radiusPill
            color: root.scanning
                ? Theme.accentTint
                : (refMa.containsMouse ? Theme.bgHover : Theme.alpha(Theme.surfaceLow, 0.64))
            border.width: 1
            border.color: root.scanning ? Theme.accentBorder : Theme.borderSoft
            clip: true

            StateLayer {
                id: refState
                autoRipple: false
                hovered: refMa.containsMouse
                pressed: refMa.pressed
                radius: refBtn.radius
                tint: Theme.accent
            }

            Icon {
                anchors.centerIn: parent
                text: "󰑐"
                size: 12
                color: root.scanning ? Theme.accent : (refMa.containsMouse ? Theme.text : Theme.subtext)
            }

            MouseArea {
                id: refMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onPressed: (mouse) => refState.triggerRipple(mouse.x, mouse.y)
                onClicked: root.refreshRequested()
            }
        }
    }
}
