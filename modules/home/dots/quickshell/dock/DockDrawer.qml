import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import ".."
import "../ui"
import "../services"

// Dynamic bottom Wallpaper Picker drawer with 3 switchable view modes (Carousel | Grid | List).
// Window geometry adapts tightly to the active mode with zero dead space and never reserves exclusiveZone.
PanelWindow {
    id: root

    property bool open: false

    signal closeRequested()

    property bool _shown: false
    property bool _revealed: false
    property bool favoritesOnly: false
    property int colorFilter: -1
    property string orientFilter: "all"

    readonly property string viewMode: Prefs.wallpaperViewMode
    readonly property int targetWidth: root.viewMode === "list" ? 740 : (root.viewMode === "grid" ? 960 : 940)
    readonly property int targetHeight: root.viewMode === "carousel" ? 310 : (root.viewMode === "grid" ? 558 : 446)
    readonly property int shadowPad: 12

    readonly property var modeModel: [
        { id: "carousel", label: "Carousel", icon: "󰕬" },
        { id: "grid",     label: "Grid",     icon: "󰕰" },
        { id: "list",     label: "List",     icon: "󰉹" }
    ]

    function _syncOpenState() {
        if (root.open) {
            closeTimer.stop();
            searchInput.text = "";
            drawerFilterBar.swatchesOpen = false;
            WallpaperService.refresh();
            wpView.syncActiveSelection();
            if (Prefs.animSpeed === "off") {
                openTimer.stop();
                root._shown = true;
                root._revealed = true;
            } else if (!root._shown) {
                root._revealed = false;
                root._shown = true;
                openTimer.restart();
            } else {
                root._revealed = true;
            }
            focusTimer.restart();
        } else {
            WallpaperService.commitLive();
            drawerFilterBar.swatchesOpen = false;
            openTimer.stop();
            focusTimer.stop();
            root._revealed = false;
            if (root._shown) {
                if (Prefs.animSpeed === "off")
                    root._shown = false;
                else
                    closeTimer.restart();
            }
        }
    }

    Component.onCompleted: {
        if (root.open)
            root._syncOpenState();
    }

    Component.onDestruction: {
        openTimer.stop();
        closeTimer.stop();
        focusTimer.stop();
    }

    onOpenChanged: root._syncOpenState()

    Timer {
        id: openTimer
        interval: 16
        repeat: false
        onTriggered: {
            if (root.open)
                root._revealed = true;
        }
    }

    Timer {
        id: closeTimer
        interval: Math.max(20, Theme.animExit + 20)
        repeat: false
        onTriggered: {
            if (!root.open)
                root._shown = false;
        }
    }

    Timer {
        id: focusTimer
        interval: 45
        repeat: false
        onTriggered: {
            if (root.open)
                searchInput.forceActiveFocus();
        }
    }

    visible: root._shown
    color: "transparent"

    WlrLayershell.namespace: "arzon-qs-drawer"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    exclusiveZone: 0

    anchors {
        bottom: true
    }

    margins {
        bottom: Prefs.barBottom ? (Prefs.barHeight + Prefs.effectiveTopMargin + 10) : 14
    }

    // Dynamic window size matching active mode (zero fixed Grid reservation in Carousel/List)
    implicitWidth: Math.round(stage.width) + root.shadowPad * 2
    implicitHeight: Math.round(stage.height) + root.shadowPad * 2

    HyprlandFocusGrab {
        active: root.open && root._shown
        windows: [root]
        onCleared: {
            if (root.open)
                root.closeRequested();
        }
    }

    Shortcut {
        sequence: "Escape"
        enabled: root.open
        onActivated: root.closeRequested()
    }

    // Animated stage for smooth dynamic height/width + slide-up + fade transitions
    Item {
        id: stage
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root._revealed ? root.shadowPad : -12
        width: root.targetWidth
        height: root.targetHeight
        opacity: root._revealed ? 1.0 : 0.0
        scale: root._revealed ? 1.0 : 0.97
        transformOrigin: Item.Bottom

        Behavior on width {
            enabled: root._shown
            Anim { type: Anim.FastSpatial }
        }
        Behavior on height {
            enabled: root._shown
            Anim { type: Anim.FastSpatial }
        }
        Behavior on anchors.bottomMargin {
            enabled: root._shown
            Anim { type: root._revealed ? Anim.DefaultSpatial : Anim.FastEffects }
        }
        Behavior on opacity {
            enabled: root._shown
            Anim { type: Anim.FastEffects }
        }
        Behavior on scale {
            enabled: root._shown
            Anim { type: root._revealed ? Anim.DefaultSpatial : Anim.FastEffects }
        }

        // Soft elevation halo
        Rectangle {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 3
            width: parent.width + 8
            height: parent.height + 6
            radius: Theme.radius + 7
            color: Theme.alpha(Theme.scrim, 0.24)
        }

        Rectangle {
            id: drawerBox
            anchors.fill: parent
            radius: Theme.radius + 4
            color: Theme.bg
            border.width: 1
            border.color: Theme.pillBorder
            clip: true

            MouseArea {
                anchors.fill: parent
            }

            // Subtle inner top specular rim
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 18
                anchors.rightMargin: 18
                y: 1
                height: 1
                color: Theme.alpha(Theme.text, 0.09)
            }

            Column {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 8

                // Top bar: Wallpapers title + Dynamic-width mode pills + Search + Refresh/Close
                Item {
                    width: parent.width
                    height: 36

                    Row {
                        id: leftTitle
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8

                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "󰸉"
                            size: 16
                            color: Theme.accent
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Wallpapers"
                            font.family: Theme.fontSans
                            font.pixelSize: 15
                            font.weight: Font.Bold
                            color: Theme.text
                        }
                    }

                    // Dynamic-width mode pills with animated sliding indicator
                    Rectangle {
                        id: modePillsBox
                        anchors.left: leftTitle.right
                        anchors.leftMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        width: modeRow.implicitWidth + 6
                        height: 32
                        radius: Theme.radiusPill
                        color: Theme.alpha(Theme.surfaceLow, 0.88)
                        border.width: 1
                        border.color: Theme.borderSoft

                        property real indicatorX: 3
                        property real indicatorW: 72

                        function syncIndicator() {
                            const ids = ["carousel", "grid", "list"];
                            for (let i = 0; i < ids.length && i < modeRep.count; i++) {
                                const it = modeRep.itemAt(i);
                                if (it && ids[i] === Prefs.wallpaperViewMode) {
                                    modePillsBox.indicatorX = it.x + 3;
                                    modePillsBox.indicatorW = it.width;
                                    return;
                                }
                            }
                        }

                        Connections {
                            target: Prefs
                            function onWallpaperViewModeChanged() { modePillsBox.syncIndicator(); }
                        }

                        Component.onCompleted: Qt.callLater(modePillsBox.syncIndicator)

                        Rectangle {
                            x: modePillsBox.indicatorX
                            y: 3
                            width: modePillsBox.indicatorW
                            height: parent.height - 6
                            radius: Theme.radiusPill
                            color: Theme.accent

                            Behavior on x { Anim { type: Anim.FastSpatial } }
                            Behavior on width { Anim { type: Anim.FastSpatial } }
                        }

                        Row {
                            id: modeRow
                            x: 3
                            y: 3
                            height: parent.height - 6
                            spacing: 2

                            Repeater {
                                id: modeRep
                                model: root.modeModel

                                Item {
                                    id: pillBtn
                                    required property var modelData
                                    readonly property string modeId: modelData.id
                                    readonly property bool isActive: Prefs.wallpaperViewMode === modeId

                                    width: pillContent.implicitWidth + 18
                                    height: parent.height

                                    onXChanged: if (isActive) modePillsBox.syncIndicator()
                                    onWidthChanged: if (isActive) modePillsBox.syncIndicator()

                                    Row {
                                        id: pillContent
                                        anchors.centerIn: parent
                                        spacing: 5

                                        Icon {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: pillBtn.modelData.icon
                                            size: 12
                                            color: pillBtn.isActive ? Theme.fgAccent : Theme.subtext
                                        }

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: pillBtn.modelData.label
                                            font.family: Theme.fontSans
                                            font.pixelSize: 11
                                            font.weight: pillBtn.isActive ? Font.Bold : Font.Medium
                                            color: pillBtn.isActive ? Theme.fgAccent : Theme.text
                                        }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            Prefs.set("wallpaperViewMode", pillBtn.modeId);
                                            modePillsBox.syncIndicator();
                                            searchInput.forceActiveFocus();
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Row {
                        id: rightActions
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6

                        Chip {
                            anchors.verticalCenter: parent.verticalCenter
                            icon: root.favoritesOnly ? "󰓎" : "󰓒"
                            label: WallpaperService.favoriteCount > 0 ? String(WallpaperService.favoriteCount) : ""
                            active: root.favoritesOnly
                            chipHeight: 32
                            fontSize: 11
                            padX: WallpaperService.favoriteCount > 0 ? 10 : 9
                            onClicked: root.favoritesOnly = !root.favoritesOnly
                        }

                        Chip {
                            anchors.verticalCenter: parent.verticalCenter
                            icon: Prefs.wallpaperLiveReload ? "󱐋" : "󰏤"
                            active: Prefs.wallpaperLiveReload
                            chipHeight: 32
                            padX: 9
                            onClicked: Prefs.set("wallpaperLiveReload", !Prefs.wallpaperLiveReload)
                        }

                        Chip {
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "󰑐"
                            chipHeight: 32
                            padX: 9
                            onClicked: WallpaperService.refresh()
                        }

                        Chip {
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "󰅖"
                            chipHeight: 32
                            padX: 9
                            onClicked: root.closeRequested()
                        }
                    }

                    // Live Search field filling exact space between mode pills and right actions
                    Rectangle {
                        anchors.left: modePillsBox.right
                        anchors.leftMargin: 10
                        anchors.right: rightActions.left
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        height: 32
                        radius: Theme.radiusPill
                        color: Theme.alpha(Theme.surfaceLow, 0.90)
                        border.width: 1
                        border.color: searchInput.activeFocus ? Theme.accent : Theme.borderSoft

                        Row {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 10
                            spacing: 8

                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "󰍉"
                                size: 14
                                color: Theme.accent
                            }

                            TextInput {
                                id: searchInput
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 26
                                font.family: Theme.fontSans
                                font.pixelSize: 13
                                color: Theme.text
                                selectionColor: Theme.accent
                                selectedTextColor: Theme.fgAccent
                                clip: true

                                Keys.onPressed: (ev) => {
                                    const emptyQuery = searchInput.text === "";
                                    if (ev.key === Qt.Key_Escape) {
                                        if (!emptyQuery) {
                                            searchInput.text = "";
                                        } else {
                                            WallpaperService.commitLive();
                                            root.closeRequested();
                                        }
                                        ev.accepted = true;
                                    } else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) {
                                        wpView.applySelected();
                                        ev.accepted = true;
                                    } else if ((ev.modifiers & Qt.ShiftModifier) && emptyQuery && ev.key === Qt.Key_Left) {
                                        drawerFilterBar.swatchesOpen = true;
                                        root.colorFilter = WallpaperService.cycleColorFilter(root.colorFilter, -1);
                                        ev.accepted = true;
                                    } else if ((ev.modifiers & Qt.ShiftModifier) && emptyQuery && ev.key === Qt.Key_Right) {
                                        drawerFilterBar.swatchesOpen = true;
                                        root.colorFilter = WallpaperService.cycleColorFilter(root.colorFilter, 1);
                                        ev.accepted = true;
                                    } else if ((ev.modifiers & Qt.AltModifier) && ev.key === Qt.Key_Left) {
                                        Prefs.set("wallpaperSortMode", WallpaperService.cycleSortMode(Prefs.wallpaperSortMode, -1));
                                        ev.accepted = true;
                                    } else if ((ev.modifiers & Qt.AltModifier) && ev.key === Qt.Key_Right) {
                                        Prefs.set("wallpaperSortMode", WallpaperService.cycleSortMode(Prefs.wallpaperSortMode, 1));
                                        ev.accepted = true;
                                    } else if (ev.key === Qt.Key_Left || (emptyQuery && ev.key === Qt.Key_H)) {
                                        wpView.moveSelection(-1);
                                        ev.accepted = true;
                                    } else if (ev.key === Qt.Key_Right || (emptyQuery && ev.key === Qt.Key_L)) {
                                        wpView.moveSelection(1);
                                        ev.accepted = true;
                                    } else if (ev.key === Qt.Key_Home && (emptyQuery || (ev.modifiers & Qt.ControlModifier))) {
                                        wpView.jumpTo(0, true);
                                        ev.accepted = true;
                                    } else if (ev.key === Qt.Key_End && (emptyQuery || (ev.modifiers & Qt.ControlModifier))) {
                                        wpView.jumpTo(wpView.filteredWallpapers.length - 1, true);
                                        ev.accepted = true;
                                    } else if ((emptyQuery && ev.key === Qt.Key_F) || ((ev.modifiers & Qt.ControlModifier) && ev.key === Qt.Key_F)) {
                                        wpView.toggleSelectedFavorite();
                                        ev.accepted = true;
                                    } else if ((emptyQuery && ev.key === Qt.Key_R) || ev.key === Qt.Key_F5 || ((ev.modifiers & Qt.ControlModifier) && ev.key === Qt.Key_R)) {
                                        WallpaperService.refresh();
                                        ev.accepted = true;
                                    } else if (ev.key === Qt.Key_Down) {
                                        wpView.moveSelection(wpView.rowStep);
                                        ev.accepted = true;
                                    } else if (ev.key === Qt.Key_Up) {
                                        wpView.moveSelection(-wpView.rowStep);
                                        ev.accepted = true;
                                    }
                                }

                                Text {
                                    visible: searchInput.text === ""
                                    text: "Search wallpapers..."
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    color: Theme.subtext
                                    elide: Text.ElideRight
                                    width: parent.width
                                }
                            }
                        }
                    }
                }

                // Minimal collapsible Palette + Orientation & Sort Strip
                WallpaperFilterBar {
                    id: drawerFilterBar
                    width: parent.width
                    colorFilter: root.colorFilter
                    orientFilter: root.orientFilter
                    sortMode: Prefs.wallpaperSortMode
                    onColorSelected: (bucket) => {
                        root.colorFilter = bucket;
                        searchInput.forceActiveFocus();
                    }
                    onOrientCycled: {
                        root.orientFilter = WallpaperService.cycleOrientMode(root.orientFilter);
                        searchInput.forceActiveFocus();
                    }
                    onSortCycled: (delta) => {
                        Prefs.set("wallpaperSortMode", WallpaperService.cycleSortMode(Prefs.wallpaperSortMode, delta));
                        searchInput.forceActiveFocus();
                    }
                }

                // Wallpaper View Container (Carousel | Grid | List)
                WallpaperCarouselView {
                    id: wpView
                    width: parent.width
                    height: Math.max(120, parent.height - 78)
                    active: root._shown
                    query: searchInput.text
                    favoritesOnly: root.favoritesOnly
                    colorFilter: root.colorFilter
                    orientFilter: root.orientFilter
                    sortMode: Prefs.wallpaperSortMode
                    viewMode: Prefs.wallpaperViewMode
                    onApplied: root.closeRequested()
                }
            }
        }
    }
}
