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
    property bool favoritesOnly: false
    property int colorFilter: -1
    property string orientFilter: "all"
    property string sortMode: Prefs.wallpaperSortMode
    property string viewMode: Prefs.wallpaperViewMode
    property int selectedIndex: 0
    readonly property bool slicesMode: Prefs.wallpaperCarouselStyle !== "cards"

    signal applied(string path)

    readonly property var filteredWallpapers: WallpaperService.filterAndSort(WallpaperService.wallpapers, {
        query: root.query,
        favoritesOnly: root.favoritesOnly,
        favorites: Prefs.favoriteWallpapers,
        colorFilter: root.colorFilter,
        orientFilter: root.orientFilter,
        sortMode: root.sortMode
    })

    readonly property int gridCols: Math.max(3, Math.floor(Math.max(1, root.width) / 228))
    readonly property int rowStep: root.viewMode === "grid" ? root.gridCols : 1
    readonly property var currentItem: (root.filteredWallpapers.length > 0)
        ? root.filteredWallpapers[Math.max(0, Math.min(root.filteredWallpapers.length - 1, root.selectedIndex))]
        : null

    function _resetSelectionAndCenter() {
        root.selectedIndex = 0;
        Qt.callLater(function() {
            if (root.filteredWallpapers.length <= 0)
                return;
            if (root.viewMode === "carousel")
                root.centerCarousel(0);
            else if (root.viewMode === "grid")
                gridView.positionViewAtIndex(0, GridView.Contain);
            else
                listView.positionViewAtIndex(0, ListView.Contain);
        });
    }

    onQueryChanged: root.selectedIndex = 0
    onFavoritesOnlyChanged: root._resetSelectionAndCenter()
    onColorFilterChanged: root._resetSelectionAndCenter()
    onOrientFilterChanged: root._resetSelectionAndCenter()
    onSortModeChanged: root._resetSelectionAndCenter()
    onFilteredWallpapersChanged: {
        if (root.filteredWallpapers.length <= 0)
            root.selectedIndex = 0;
        else if (root.selectedIndex >= root.filteredWallpapers.length)
            root.selectedIndex = root.filteredWallpapers.length - 1;
    }

    function toggleSelectedFavorite() {
        const it = root.currentItem;
        if (it && it.path)
            WallpaperService.toggleFavorite(it.path);
    }

    function centerCarousel(idx) {
        if (root.slicesMode)
            skewedStrip.centerOn(idx);
        else
            carouselView.positionViewAtIndex(idx, ListView.Center);
    }

    onSlicesModeChanged: {
        if (root.active && root.viewMode === "carousel") {
            Qt.callLater(function() {
                root.centerCarousel(root.selectedIndex);
            });
        }
    }

    function syncActiveSelection() {
        const list = root.filteredWallpapers;
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].path === WallpaperService.activePath) {
                root.selectedIndex = i;
                Qt.callLater(function() {
                    if (root.viewMode === "carousel")
                        root.centerCarousel(root.selectedIndex);
                    else if (root.viewMode === "grid")
                        gridView.positionViewAtIndex(root.selectedIndex, GridView.Contain);
                    else
                        listView.positionViewAtIndex(root.selectedIndex, ListView.Contain);
                });
                return;
            }
        }
        root.selectedIndex = Math.max(0, Math.min(Math.max(0, list.length - 1), root.selectedIndex));
    }

    function jumpTo(targetIdx, triggerLive) {
        const list = root.filteredWallpapers;
        const n = list.length;
        if (n <= 0)
            return;
        const idx = Math.max(0, Math.min(n - 1, targetIdx));
        root.selectedIndex = idx;
        if (root.viewMode === "carousel")
            root.centerCarousel(idx);
        else if (root.viewMode === "grid")
            gridView.positionViewAtIndex(idx, GridView.Contain);
        else
            listView.positionViewAtIndex(idx, ListView.Contain);
        if (triggerLive && Prefs.wallpaperLiveReload && list[idx] && list[idx].path)
            WallpaperService.previewLive(list[idx].path);
    }

    function moveSelection(delta) {
        const n = root.filteredWallpapers.length;
        if (n <= 0)
            return;
        root.jumpTo((root.selectedIndex + delta + n) % n, true);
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
        text: WallpaperService.scanning
            ? "Scanning wallpapers..."
            : (root.favoritesOnly
                ? "No favorite wallpapers match · click ★ or press F to favorite"
                : ((root.colorFilter !== -1 || root.orientFilter !== "all")
                    ? "No wallpapers match active color/shape filters"
                    : ("No wallpapers found in " + Prefs.wallpaperDir)))
        font.family: Theme.fontFamily
        font.pixelSize: 13
        color: Theme.subtext
    }

    // === MODE 1: CENTERED 180Hz CAROUSEL (skwd-shell inspired strong center focus) ===
    Item {
        id: carouselWrap
        opacity: (root.viewMode === "carousel" && root.filteredWallpapers.length > 0) ? 1.0 : 0.0
        visible: opacity > 0.01
        anchors.fill: parent

        Behavior on opacity {
            NumberAnimation {
                duration: Prefs.animSpeed === "off" ? 0 : Math.round(180 * Theme.animScale)
                easing.type: Easing.OutCubic
            }
        }

        SkewedWallpaperStrip {
            id: skewedStrip
            anchors.fill: parent
            visible: root.slicesMode
            enabled: root.slicesMode
            active: root.active && root.viewMode === "carousel" && root.slicesMode && root.filteredWallpapers.length > 0
            items: root.filteredWallpapers
            selectedIndex: root.selectedIndex
            activeBadgeText: "󰄬 Active"
            edgeFadeColor: Theme.bg
            footerHeight: 24
            onWheelStep: (delta) => root.moveSelection(delta)
            onItemFocused: (idx) => root.jumpTo(idx, true)
            onItemActivated: (idx, path) => {
                WallpaperService.apply(path);
                root.applied(path);
            }
        }

        ListView {
            id: carouselView
            visible: !root.slicesMode
            enabled: !root.slicesMode
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: carFooter.top
            anchors.bottomMargin: 6
            orientation: ListView.Horizontal
            spacing: 16
            clip: true
            currentIndex: root.selectedIndex
            preferredHighlightBegin: Math.max(0, Math.round((width - 284) / 2))
            preferredHighlightEnd: Math.max(284, Math.round((width + 284) / 2))
            highlightRangeMode: ListView.StrictlyEnforceRange
            highlightMoveDuration: Prefs.animSpeed === "off" ? 0 : Math.max(140, Math.round(240 * Theme.animScale))
            boundsBehavior: Flickable.StopAtBounds
            cacheBuffer: 620
            model: (root.active && root.viewMode === "carousel" && !root.slicesMode && root.filteredWallpapers.length > 0) ? root.filteredWallpapers : []

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.NoButton
                onWheel: (wheel) => {
                    const delta = wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x;
                    if (delta > 0)
                        root.moveSelection(-1);
                    else if (delta < 0)
                        root.moveSelection(1);
                }
            }

            delegate: Item {
                id: carDel
                required property var modelData
                required property int index

                width: 284
                height: carouselView.height
                z: carDel.isSelected ? 4 : (carMa.containsMouse ? 2 : 1)

                readonly property bool isActive: carDel.modelData.path === WallpaperService.activePath
                readonly property bool isSelected: carDel.index === root.selectedIndex

                // Accent halo around focused center card
                Rectangle {
                    anchors.centerIn: carCard
                    width: carCard.width + 6
                    height: carCard.height + 6
                    radius: carCard.radius + 3
                    color: "transparent"
                    border.width: 2
                    border.color: Theme.alpha(Theme.accent, carDel.isSelected ? 0.34 : 0.0)
                    scale: carCard.scale

                    Behavior on border.color { ColorAnimation { duration: 150 } }
                }

                Rectangle {
                    id: carCard
                    anchors.centerIn: parent
                    width: parent.width
                    height: Math.max(110, parent.height - 12)
                    radius: Theme.radius + 2
                    color: Theme.surfaceHigh
                    border.width: carDel.isSelected ? 2 : (carDel.isActive ? 2 : 1)
                    border.color: carDel.isSelected ? Theme.accent
                                : (carDel.isActive ? Theme.secondary : Theme.borderSoft)
                    scale: carDel.isSelected ? (carMa.pressed ? 0.97 : 1.0) : (carMa.containsMouse ? 0.90 : 0.83)
                    opacity: carDel.isSelected ? 1.0 : (carMa.containsMouse ? 0.86 : 0.56)
                    clip: true

                    Behavior on scale {
                        NumberAnimation {
                            duration: Prefs.animSpeed === "off" ? 0 : Math.round(220 * Theme.animScale)
                            easing.type: Easing.OutQuint
                        }
                    }
                    Behavior on opacity {
                        NumberAnimation {
                            duration: Prefs.animSpeed === "off" ? 0 : Math.round(180 * Theme.animScale)
                            easing.type: Easing.OutCubic
                        }
                    }
                    Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

                    RoundedArt {
                        anchors.fill: parent
                        anchors.margins: 2
                        radius: Math.max(0, parent.radius - 2)
                        borderWidth: 0
                        color: Theme.surfaceHigh
                        fallbackIcon: "󰸉"
                        iconSize: 22
                        maxSourceWidth: 500
                        maxSourceHeight: 280
                        source: "file://" + (carDel.modelData.thumb || carDel.modelData.path)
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

                    MouseArea {
                        id: carMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.jumpTo(carDel.index, false);
                            WallpaperService.apply(carDel.modelData.path);
                            root.applied(carDel.modelData.path);
                        }
                    }

                    Rectangle {
                        readonly property bool isFav: WallpaperService.isFavorite(carDel.modelData.path)
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.margins: 8
                        width: 24
                        height: 24
                        radius: 12
                        z: 6
                        visible: isFav || carDel.isSelected || carMa.containsMouse || drawerCarFavMa.containsMouse
                        color: isFav ? Theme.alpha(Theme.surface, 0.88) : Theme.alpha(Theme.surface, 0.72)
                        border.width: 1
                        border.color: isFav ? Theme.warning : (drawerCarFavMa.containsMouse ? Theme.accentBorder : Theme.borderSoft)

                        Icon {
                            anchors.centerIn: parent
                            text: parent.isFav ? "󰓎" : "󰓒"
                            size: 13
                            color: parent.isFav ? Theme.warning : Theme.text
                        }

                        MouseArea {
                            id: drawerCarFavMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: WallpaperService.toggleFavorite(carDel.modelData.path)
                        }
                    }
                }
            }
        }

        // Discreet footer bar: filename + X / N counter + Active pill
        Item {
            id: carFooter
            visible: !root.slicesMode
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 24

            Row {
                anchors.centerIn: parent
                spacing: 10

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.currentItem ? (root.currentItem.name || "") : ""
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fs(12)
                    font.weight: Font.Bold
                    color: Theme.text
                    elide: Text.ElideRight
                    width: Math.min(implicitWidth, Math.max(120, carFooter.width - 220))
                }

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    height: 20
                    width: drawerCounterTxt.implicitWidth + 12
                    radius: Theme.radiusPill
                    color: Theme.alpha(Theme.surfaceHighest, 0.72)
                    border.width: 1
                    border.color: Theme.borderSoft

                    Text {
                        id: drawerCounterTxt
                        anchors.centerIn: parent
                        text: root.filteredWallpapers.length > 0
                            ? ((root.selectedIndex + 1) + " / " + root.filteredWallpapers.length)
                            : "0 / 0"
                        font.family: Theme.fontMono
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        color: Theme.subtext
                    }
                }

                Rectangle {
                    visible: root.currentItem !== null && root.currentItem.path === WallpaperService.activePath
                    anchors.verticalCenter: parent.verticalCenter
                    height: 20
                    width: drawerActBadge.implicitWidth + 14
                    radius: Theme.radiusPill
                    color: Theme.accentTint
                    border.width: 1
                    border.color: Theme.accentBorder

                    Text {
                        id: drawerActBadge
                        anchors.centerIn: parent
                        text: "󰄬 Active"
                        font.family: Theme.fontFamily
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        color: Theme.accent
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
                    source: "file://" + (gridDel.modelData.thumb || gridDel.modelData.path)
                }

                Rectangle {
                    readonly property bool isFav: WallpaperService.isFavorite(gridDel.modelData.path)
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.margins: 7
                    width: 22
                    height: 22
                    radius: 11
                    z: 8
                    visible: isFav || gridDel.isFocused || drawerGridFavMa.containsMouse
                    color: isFav ? Theme.alpha(Theme.surface, 0.90) : Theme.alpha(Theme.surface, 0.72)
                    border.width: 1
                    border.color: isFav ? Theme.warning : (drawerGridFavMa.containsMouse ? Theme.accentBorder : Theme.borderSoft)

                    Icon {
                        anchors.centerIn: parent
                        text: parent.isFav ? "󰓎" : "󰓒"
                        size: 12
                        color: parent.isFav ? Theme.warning : Theme.text
                    }

                    MouseArea {
                        id: drawerGridFavMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: WallpaperService.toggleFavorite(gridDel.modelData.path)
                    }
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
                    source: "file://" + (listDel.modelData.thumb || listDel.modelData.path)
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - (listDel.isActive ? 222 : 144)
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

            // List view 1-click favorite star button (isolated above listMa)
            Rectangle {
                readonly property bool isFav: WallpaperService.isFavorite(listDel.modelData.path)
                anchors.right: parent.right
                anchors.rightMargin: listDel.isActive ? 78 : 10
                anchors.verticalCenter: parent.verticalCenter
                width: 26
                height: 26
                radius: 13
                z: 6
                color: isFav ? Theme.alpha(Theme.warning, 0.18) : (listFavMa.containsMouse ? Theme.bgHover : "transparent")
                border.width: isFav ? 1 : 0
                border.color: Theme.warning

                Icon {
                    anchors.centerIn: parent
                    text: parent.isFav ? "󰓎" : "󰓒"
                    size: 14
                    color: parent.isFav ? Theme.warning : Theme.subtext
                }

                MouseArea {
                    id: listFavMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: WallpaperService.toggleFavorite(listDel.modelData.path)
                }
            }
        }
    }
}
