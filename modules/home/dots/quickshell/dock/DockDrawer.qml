import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import ".."
import "../ui"
import "../services"

// Dedicated bottom Wallpaper Picker drawer with 3 switchable view modes
// (Carrossel | Grade | Lista), animated dimensions, live search, and awww + ThemeBridge apply.
PanelWindow {
    id: root

    property bool open: false
    property string mode: "wallpapers"

    signal closeRequested()

    readonly property string viewMode: Prefs.wallpaperViewMode
    readonly property int targetWidth: root.viewMode === "list" ? 780 : (root.viewMode === "grid" ? 980 : 960)
    readonly property int targetHeight: root.viewMode === "carousel" ? 286 : (root.viewMode === "grid" ? 536 : 504)
    readonly property int maxDrawerW: 980
    readonly property int maxDrawerH: 540

    visible: root.open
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
        active: root.open && root.visible
        windows: [root]
        onCleared: root.closeRequested()
    }

    Shortcut {
        sequence: "Escape"
        enabled: root.open
        onActivated: root.closeRequested()
    }

    onOpenChanged: {
        if (root.open) {
            searchInput.text = "";
            WallpaperService.refresh();
            focusTimer.restart();
        }
    }

    Timer {
        id: focusTimer
        interval: 40
        repeat: false
        onTriggered: searchInput.forceActiveFocus()
    }

    // Dismiss when clicking transparent area outside the dynamically sized drawer box
    MouseArea {
        anchors.fill: parent
        onClicked: root.closeRequested()
    }

    // Soft elevation halo
    Rectangle {
        anchors.horizontalCenter: drawerBox.horizontalCenter
        y: drawerBox.y + 3
        width: drawerBox.width + 6
        height: drawerBox.height + 4
        radius: drawerBox.radius + 3
        color: Theme.alpha(Theme.scrim, 0.22)
    }

    Rectangle {
        id: drawerBox
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        width: root.targetWidth
        height: root.targetHeight
        radius: Theme.radius + 4
        color: Theme.bg
        border.width: 1
        border.color: Theme.pillBorder
        clip: true

        Behavior on width {
            NumberAnimation {
                duration: 280
                easing.type: Easing.Bezier
                easing.bezierCurve: [0.05, 0.7, 0.1, 1, 1, 1]
            }
        }
        Behavior on height {
            NumberAnimation {
                duration: 280
                easing.type: Easing.Bezier
                easing.bezierCurve: [0.05, 0.7, 0.1, 1, 1, 1]
            }
        }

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
                    width: 264
                    height: 32
                    currentId: Prefs.wallpaperViewMode
                    tabs: [
                        { id: "carousel", label: "Carrossel", icon: "󰕬" },
                        { id: "grid",     label: "Grade",     icon: "󰕰" },
                        { id: "list",     label: "Lista",     icon: "󰉹" }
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
                                text: "Filtrar wallpapers... (Enter: Aplicar)"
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

            // Wallpaper View Container (Carrossel | Grade | Lista)
            WallpaperCarouselView {
                id: wpView
                width: parent.width
                height: Math.max(120, parent.height - 48)
                query: searchInput.text
                viewMode: Prefs.wallpaperViewMode
                onApplied: {}
            }
        }
    }
}
