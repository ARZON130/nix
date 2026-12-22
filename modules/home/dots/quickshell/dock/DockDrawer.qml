import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import ".."
import "../ui"
import "../services"

// Unified bottom drawer (Lucid/Caelestia style) switching seamlessly between
// App Launcher and Horizontal Wallpaper Carousel with live search.
PanelWindow {
    id: root

    property bool open: false
    property string mode: "apps"   // "apps" | "wallpapers"

    signal closeRequested()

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

    implicitWidth: 920
    implicitHeight: root.mode === "wallpapers" ? 268 : 340

    BackgroundEffect.blurRegion: Theme.blurAmount > 0 ? drawerBlur : null

    Region {
        id: drawerBlur
        x: 0
        y: 0
        width: root.width
        height: root.height
        radius: Theme.radius + 4
    }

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
            if (root.mode === "wallpapers")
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

    Rectangle {
        anchors.fill: parent
        radius: Theme.radius + 4
        color: Theme.bg
        border.width: 1
        border.color: Theme.pillBorder
        clip: true

        Column {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 12

            // Top bar: Mode Tabs + Search Input + Refresh/Close
            Row {
                width: parent.width
                height: 36
                spacing: 10

                Tabs {
                    width: 248
                    height: 34
                    currentId: root.mode
                    tabs: [
                        { id: "apps",       label: "Apps",       icon: "󰀻" },
                        { id: "wallpapers", label: "Wallpapers", icon: "󰸉" }
                    ]
                    onSelected: (tid) => {
                        root.mode = tid;
                        searchInput.text = "";
                        if (tid === "wallpapers")
                            WallpaperService.refresh();
                        searchInput.forceActiveFocus();
                    }
                }

                // Live Search field
                Rectangle {
                    width: parent.width - 332
                    height: 34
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
                                    if (root.mode === "apps")
                                        appsView.launchSelected();
                                    else
                                        wpView.applySelected();
                                    ev.accepted = true;
                                } else if (ev.key === Qt.Key_Left) {
                                    if (root.mode === "wallpapers") {
                                        wpView.moveSelection(-1);
                                        ev.accepted = true;
                                    } else if (searchInput.text === "") {
                                        appsView.moveSelection(-1);
                                        ev.accepted = true;
                                    }
                                } else if (ev.key === Qt.Key_Right) {
                                    if (root.mode === "wallpapers") {
                                        wpView.moveSelection(1);
                                        ev.accepted = true;
                                    } else if (searchInput.text === "") {
                                        appsView.moveSelection(1);
                                        ev.accepted = true;
                                    }
                                } else if (ev.key === Qt.Key_Down) {
                                    if (root.mode === "apps")
                                        appsView.moveSelection(4);
                                    else
                                        wpView.moveSelection(1);
                                    ev.accepted = true;
                                } else if (ev.key === Qt.Key_Up) {
                                    if (root.mode === "apps")
                                        appsView.moveSelection(-4);
                                    else
                                        wpView.moveSelection(-1);
                                    ev.accepted = true;
                                } else if (ev.key === Qt.Key_Tab) {
                                    root.mode = (root.mode === "apps") ? "wallpapers" : "apps";
                                    if (root.mode === "wallpapers")
                                        WallpaperService.refresh();
                                    ev.accepted = true;
                                }
                            }

                            Text {
                                visible: searchInput.text === ""
                                text: root.mode === "apps" ? "Search applications... (Tab: Wallpapers)" : "Filter wallpapers... (Enter: Apply · Tab: Apps)"
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                color: Theme.subtext
                            }
                        }
                    }
                }

                Chip {
                    visible: root.mode === "wallpapers"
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

            // Content area
            Item {
                width: parent.width
                height: parent.height - 48

                AppLauncherView {
                    id: appsView
                    visible: root.mode === "apps"
                    anchors.fill: parent
                    query: searchInput.text
                    onLaunched: root.closeRequested()
                }

                WallpaperCarouselView {
                    id: wpView
                    visible: root.mode === "wallpapers"
                    anchors.fill: parent
                    query: searchInput.text
                    onApplied: {}
                }
            }
        }
    }
}
