import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import ".."
import "../ui"
import "../services"

// Dedicated bottom Wallpaper Picker drawer with 3 switchable view modes
// (Carousel | Grid | List), smooth open/close & layout transitions, live search,
// and direct awww + ThemeBridge wallpaper application.
PanelWindow {
    id: root

    property bool open: false

    signal closeRequested()

    property bool _shown: false
    property bool _revealed: false

    readonly property string viewMode: Prefs.wallpaperViewMode
    readonly property int targetWidth: root.viewMode === "list" ? 780 : (root.viewMode === "grid" ? 980 : 960)
    readonly property int targetHeight: root.viewMode === "carousel" ? 286 : (root.viewMode === "grid" ? 536 : 504)
    readonly property int maxDrawerW: 992
    readonly property int maxDrawerH: 556

    function _syncOpenState() {
        if (root.open) {
            closeTimer.stop();
            searchInput.text = "";
            WallpaperService.refresh();
            if (!root._shown) {
                root._revealed = false;
                root._shown = true;
                openTimer.restart();
            } else {
                root._revealed = true;
            }
            focusTimer.restart();
        } else {
            openTimer.stop();
            focusTimer.stop();
            root._revealed = false;
            if (root._shown)
                closeTimer.restart();
        }
    }

    Component.onCompleted: {
        if (root.open)
            root._syncOpenState();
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
        interval: Theme.animExit + 20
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
    WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    anchors {
        bottom: true
    }

    margins {
        bottom: Prefs.barBottom ? (Prefs.barHeight + Prefs.effectiveTopMargin + 10) : 14
    }

    implicitWidth: root.maxDrawerW
    implicitHeight: root.maxDrawerH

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

    // Dismiss when clicking transparent area outside the dynamically sized drawer box
    MouseArea {
        anchors.fill: parent
        enabled: root.open
        onClicked: root.closeRequested()
    }

    // Animated stage for smooth slide-up + fade + scale open/close
    Item {
        id: stage
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root._revealed ? 6 : -14
        width: root.targetWidth
        height: root.targetHeight
        opacity: root._revealed ? 1.0 : 0.0
        scale: root._revealed ? 1.0 : 0.97
        transformOrigin: Item.Bottom

        Behavior on width {
            NumberAnimation {
                duration: Theme.animEnter
                easing.type: Easing.Bezier
                easing.bezierCurve: Theme.curveEnter
            }
        }
        Behavior on height {
            NumberAnimation {
                duration: Theme.animEnter
                easing.type: Easing.Bezier
                easing.bezierCurve: Theme.curveEnter
            }
        }
        Behavior on anchors.bottomMargin {
            NumberAnimation {
                duration: root._revealed ? Theme.animEnter : Theme.animExit
                easing.type: Easing.Bezier
                easing.bezierCurve: root._revealed ? Theme.curveEnter : Theme.curveExit
            }
        }
        Behavior on opacity {
            NumberAnimation {
                duration: root._revealed ? Theme.animNormal : Theme.animExit
                easing.type: Easing.OutCubic
            }
        }
        Behavior on scale {
            NumberAnimation {
                duration: root._revealed ? Theme.animEnter : Theme.animExit
                easing.type: Easing.Bezier
                easing.bezierCurve: root._revealed ? Theme.curveEnter : Theme.curveExit
            }
        }

        // Soft elevation halo
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 3
            width: parent.width + 6
            height: parent.height + 4
            radius: Theme.radius + 7
            color: Theme.alpha(Theme.scrim, 0.22)
        }

        Rectangle {
            id: drawerBox
            anchors.fill: parent
            radius: Theme.radius + 4
            color: Theme.bg
            border.width: 1
            border.color: Theme.pillBorder
            clip: true

            // Prevent clicks inside drawer from dismissing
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
                spacing: 12

                // Top bar: Wallpapers title + View Mode segmented picker + Search + Refresh/Close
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
                            font.family: Theme.fontFamily
                            font.pixelSize: 15
                            font.weight: Font.Bold
                            color: Theme.text
                        }
                    }

                    // Segmented view mode switcher (persisted in Prefs.wallpaperViewMode)
                    Tabs {
                        id: viewTabs
                        anchors.left: leftTitle.right
                        anchors.leftMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        width: 256
                        height: 32
                        currentId: Prefs.wallpaperViewMode
                        tabs: [
                            { id: "carousel", label: "Carousel", icon: "󰕬" },
                            { id: "grid",     label: "Grid",     icon: "󰕰" },
                            { id: "list",     label: "List",     icon: "󰉹" }
                        ]
                        onSelected: (m) => {
                            Prefs.set("wallpaperViewMode", m);
                            searchInput.forceActiveFocus();
                        }
                    }

                    Row {
                        id: rightActions
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6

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

                    // Live Search field filling exact space between viewTabs and rightActions
                    Rectangle {
                        anchors.left: viewTabs.right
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
                                font.family: Theme.fontFamily
                                font.pixelSize: 13
                                color: Theme.text
                                selectionColor: Theme.accent
                                selectedTextColor: Theme.fgAccent
                                clip: true

                                Keys.onPressed: (ev) => {
                                    if (ev.key === Qt.Key_Escape) {
                                        root.closeRequested();
                                        ev.accepted = true;
                                    } else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) {
                                        wpView.applySelected();
                                        ev.accepted = true;
                                    } else if (ev.key === Qt.Key_Left) {
                                        wpView.moveSelection(-1);
                                        ev.accepted = true;
                                    } else if (ev.key === Qt.Key_Right) {
                                        wpView.moveSelection(1);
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
                                    text: "Filter wallpapers... (Enter: Apply)"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    color: Theme.subtext
                                    elide: Text.ElideRight
                                    width: parent.width
                                }
                            }
                        }
                    }
                }

                // Wallpaper View Container (Carousel | Grid | List)
                WallpaperCarouselView {
                    id: wpView
                    width: parent.width
                    height: Math.max(120, parent.height - 48)
                    active: root._shown
                    query: searchInput.text
                    viewMode: Prefs.wallpaperViewMode
                    onApplied: {}
                }
            }
        }
    }
}
