import QtQuick
import ".."
import "../ui"
import "../services"

// Multi-mode Wallpaper Viewer supporting:
// 1) "carousel" — horizontal scrolling strip
// 2) "grid"     — responsive multi-column square/16:10 grid
// 3) "list"     — vertical rows with thumbnail, name, format & resolution
// Distinct hover/focus ring vs Active badge; applies directly via WallpaperService (awww + ThemeBridge).
Item {
    id: root

    property bool active: true
    property string query: ""
    property string viewMode: Prefs.wallpaperViewMode
    property int selectedIndex: 0

    signal applied(string path)

    readonly property var filteredWallpapers: {
        const list = WallpaperService.wallpapers || [];
        const q = root.query.trim().toLowerCase();
        if (!q)
            return list;
        return list.filter((w) => String(w.name || "").toLowerCase().indexOf(q) !== -1);
    }

    readonly property int gridCols: Math.max(3, Math.floor(Math.max(1, root.width) / 228))
    readonly property int rowStep: root.viewMode === "grid" ? root.gridCols : 1

    onQueryChanged: root.selectedIndex = 0

    function moveSelection(delta) {
        const n = root.filteredWallpapers.length;
        if (n <= 0)
            return;
        root.selectedIndex = (root.selectedIndex + delta + n) % n;
        if (root.viewMode === "carousel")
            carouselView.positionViewAtIndex(root.selectedIndex, ListView.Center);
        else if (root.viewMode === "grid")
            gridView.positionViewAtIndex(root.selectedIndex, GridView.Contain);
        else
            listView.positionViewAtIndex(root.selectedIndex, ListView.Contain);
    }

    function applySelected() {
        if (root.filteredWallpapers.length <= 0)
            return;
        const idx = Math.max(0, Math.min(root.filteredWallpapers.length - 1, root.selectedIndex));
        const item = root.filteredWallpapers[idx];
        if (item && item.path) {
            WallpaperService.apply(item.path);
            root.applied(item.path);
        }
    }

    Text {
        visible: root.filteredWallpapers.length === 0
        anchors.centerIn: parent
        text: WallpaperService.scanning ? "Scanning wallpapers..." : "No wallpapers found in " + Prefs.wallpaperDir
        font.family: Theme.fontFamily
        font.pixelSize: 13
        color: Theme.subtext
    }

    // === MODE 1: HORIZONTAL CAROUSEL ===
    ListView {
        id: carouselView
        opacity: (root.viewMode === "carousel" && root.filteredWallpapers.length > 0) ? 1.0 : 0.0
        visible: opacity > 0.01
        anchors.fill: parent
        orientation: ListView.Horizontal
        spacing: 12
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        cacheBuffer: 540
        model: (root.active && root.viewMode === "carousel" && root.filteredWallpapers.length > 0) ? root.filteredWallpapers : []

        Behavior on opacity { Anim { type: Anim.FastEffects } }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.NoButton
            onWheel: (wheel) => {
                const delta = wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x;
                carouselView.contentX = Math.max(0, Math.min(Math.max(0, carouselView.contentWidth - carouselView.width), carouselView.contentX - delta * 1.4));
            }
        }

        delegate: Item {
            id: carDel
            required property var modelData
            required property int index

            width: 248
            height: carouselView.height

            readonly property bool isActive: carDel.modelData.path === WallpaperService.activePath
            readonly property bool isHovered: carMa.containsMouse
            readonly property bool isFocused: carDel.index === root.selectedIndex || isHovered

            Rectangle {
                anchors.fill: parent
                anchors.topMargin: 6
                anchors.bottomMargin: 6
                radius: Theme.radius
                color: Theme.surfaceHigh
                border.width: carDel.isFocused ? 2 : (carDel.isActive ? 2 : 1)
                border.color: carDel.isFocused ? Theme.accent
                            : (carDel.isActive ? Theme.secondary : Theme.borderSoft)
                scale: carDel.isFocused ? 1.02 : 1.0
                clip: true

                Behavior on scale { Anim { type: Anim.FastEffects } }
                Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

                RoundedArt {
                    anchors.fill: parent
                    anchors.margins: 2
                    radius: Math.max(0, parent.radius - 2)
                    borderWidth: 0
                    color: Theme.surfaceHigh
                    fallbackIcon: "󰸉"
                    iconSize: 22
                    maxSourceWidth: 420
                    maxSourceHeight: 240
                    source: "file://" + carDel.modelData.path
                }

                Rectangle {
                    visible: carDel.isActive
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.margins: 8
                    height: 22
                    width: carActLbl.implicitWidth + 14
                    radius: Theme.radiusPill
                    color: Theme.alpha(Theme.surface, 0.88)
                    border.width: 1
                    border.color: Theme.secondary

                    Text {
                        id: carActLbl
                        anchors.centerIn: parent
                        text: "󰄬 Active"
                        font.family: Theme.fontFamily
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        color: Theme.secondary
                    }
                }

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.leftMargin: 2
                    anchors.rightMargin: 2
                    anchors.bottomMargin: 2
                    height: 30
                    bottomLeftRadius: Math.max(0, parent.radius - 2)
                    bottomRightRadius: Math.max(0, parent.radius - 2)
                    color: Theme.alpha(Theme.surface, 0.82)

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        text: carDel.modelData.name || ""
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        font.weight: carDel.isFocused ? Font.Bold : Font.Medium
                        color: carDel.isFocused ? Theme.accent : Theme.text
                        elide: Text.ElideRight
                    }
                }

                MouseArea {
                    id: carMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: root.selectedIndex = carDel.index
                    onClicked: {
                        WallpaperService.apply(carDel.modelData.path);
                        root.applied(carDel.modelData.path);
                    }
                }
            }
        }
    }

    // === MODE 2: RESPONSIVE SQUARE / 16:10 GRID ===
    GridView {
        id: gridView
        opacity: (root.viewMode === "grid" && root.filteredWallpapers.length > 0) ? 1.0 : 0.0
        visible: opacity > 0.01
        anchors.fill: parent
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        cacheBuffer: 280
        cellWidth: Math.floor(width / root.gridCols)
        cellHeight: Math.round(cellWidth * 0.72)
        model: (root.active && root.viewMode === "grid" && root.filteredWallpapers.length > 0) ? root.filteredWallpapers : []

        Behavior on opacity { Anim { type: Anim.FastEffects } }

        delegate: Item {
            id: gridDel
            required property var modelData
            required property int index

            width: gridView.cellWidth
            height: gridView.cellHeight

            readonly property bool isActive: gridDel.modelData.path === WallpaperService.activePath
            readonly property bool isFocused: gridDel.index === root.selectedIndex || gridMa.containsMouse

            Rectangle {
                anchors.fill: parent
                anchors.margins: 6
                radius: Theme.radius
                color: Theme.surfaceHigh
                border.width: gridDel.isFocused ? 2 : (gridDel.isActive ? 2 : 1)
                border.color: gridDel.isFocused ? Theme.accent
                            : (gridDel.isActive ? Theme.secondary : Theme.borderSoft)
                scale: gridDel.isFocused ? 1.02 : 1.0
                clip: true

                Behavior on scale { Anim { type: Anim.FastEffects } }
                Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

                RoundedArt {
                    anchors.fill: parent
                    anchors.margins: 2
                    radius: Math.max(0, parent.radius - 2)
                    borderWidth: 0
                    color: Theme.surfaceHigh
                    fallbackIcon: "󰸉"
                    iconSize: 20
                    maxSourceWidth: 320
                    maxSourceHeight: 220
                    source: "file://" + gridDel.modelData.path
                }

                Rectangle {
                    visible: gridDel.isActive
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.margins: 7
                    height: 20
                    width: gActLbl.implicitWidth + 12
                    radius: Theme.radiusPill
                    color: Theme.alpha(Theme.surface, 0.88)
                    border.width: 1
                    border.color: Theme.secondary

                    Text {
                        id: gActLbl
                        anchors.centerIn: parent
                        text: "󰄬 Active"
                        font.family: Theme.fontFamily
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        color: Theme.secondary
                    }
                }

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.leftMargin: 2
                    anchors.rightMargin: 2
                    anchors.bottomMargin: 2
                    height: 26
                    bottomLeftRadius: Math.max(0, parent.radius - 2)
                    bottomRightRadius: Math.max(0, parent.radius - 2)
                    color: Theme.alpha(Theme.surface, 0.82)

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: 9
                        anchors.rightMargin: 9
                        text: gridDel.modelData.name || ""
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        font.weight: gridDel.isFocused ? Font.Bold : Font.Medium
                        color: gridDel.isFocused ? Theme.accent : Theme.text
                        elide: Text.ElideRight
                    }
                }

                MouseArea {
                    id: gridMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: root.selectedIndex = gridDel.index
                    onClicked: {
                        WallpaperService.apply(gridDel.modelData.path);
                        root.applied(gridDel.modelData.path);
                    }
                }
            }
        }
    }

    // === MODE 3: DETAILED HORIZONTAL LIST ===
    ListView {
        id: listView
        opacity: (root.viewMode === "list" && root.filteredWallpapers.length > 0) ? 1.0 : 0.0
        visible: opacity > 0.01
        anchors.fill: parent
        spacing: 7
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        cacheBuffer: 260
        model: (root.active && root.viewMode === "list" && root.filteredWallpapers.length > 0) ? root.filteredWallpapers : []

        Behavior on opacity { Anim { type: Anim.FastEffects } }

        delegate: Rectangle {
            id: listDel
            required property var modelData
            required property int index

            readonly property bool isActive: listDel.modelData.path === WallpaperService.activePath
            readonly property bool isFocused: listDel.index === root.selectedIndex || listMa.containsMouse

            width: listView.width
            height: 62
            radius: Theme.radiusSm
            color: listDel.isFocused ? Theme.bgHover : (listDel.isActive ? Theme.accentTint : Theme.bgTile)
            border.width: listDel.isFocused ? 2 : (listDel.isActive ? 1 : 1)
            border.color: listDel.isFocused ? Theme.accent
                        : (listDel.isActive ? Theme.secondary : Theme.borderSoft)

            Behavior on color { ColorAnimation { duration: 130 } }
            Behavior on border.color { ColorAnimation { duration: 130 } }

            Row {
                anchors.fill: parent
                anchors.margins: 7
                spacing: 12

                // 16:10 true rounded thumbnail
                RoundedArt {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 82
                    height: 48
                    radius: Math.max(4, Theme.radiusSm - 2)
                    borderWidth: 0
                    color: Theme.surfaceLow
                    fallbackIcon: "󰸉"
                    iconSize: 16
                    maxSourceWidth: 160
                    maxSourceHeight: 96
                    source: "file://" + listDel.modelData.path
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - (listDel.isActive ? 184 : 106)
                    spacing: 3

                    Text {
                        width: parent.width
                        text: listDel.modelData.name || ""
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        font.weight: (listDel.isFocused || listDel.isActive) ? Font.Bold : Font.Medium
                        color: listDel.isFocused ? Theme.accent : Theme.text
                        elide: Text.ElideRight
                    }

                    Row {
                        spacing: 8

                        Text {
                            visible: (listDel.modelData.dims || "") !== ""
                            text: "󰋩 " + (listDel.modelData.dims || "")
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            color: Theme.subtext
                        }

                        Text {
                            visible: (listDel.modelData.ext || "") !== ""
                            text: listDel.modelData.ext || ""
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: Theme.tertiary
                        }
                    }
                }

                Rectangle {
                    visible: listDel.isActive
                    anchors.verticalCenter: parent.verticalCenter
                    height: 24
                    width: lActLbl.implicitWidth + 14
                    radius: Theme.radiusPill
                    color: Theme.alpha(Theme.surface, 0.86)
                    border.width: 1
                    border.color: Theme.secondary

                    Text {
                        id: lActLbl
                        anchors.centerIn: parent
                        text: "󰄬 Active"
                        font.family: Theme.fontFamily
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        color: Theme.secondary
                    }
                }
            }

            MouseArea {
                id: listMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: root.selectedIndex = listDel.index
                onClicked: {
                    WallpaperService.apply(listDel.modelData.path);
                    root.applied(listDel.modelData.path);
                }
            }
        }
    }
}
