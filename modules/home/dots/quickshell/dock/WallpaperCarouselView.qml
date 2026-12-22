import QtQuick
import ".."
import "../ui"
import "../services"

// Horizontal wallpaper carousel with live hover highlight, active badge, search filter,
// and direct awww + apply-palette.sh application (never relaunches legacy Waybar).
Item {
    id: root

    property string query: ""
    property int selectedIndex: 0

    signal applied(string path)

    readonly property var filteredWallpapers: {
        const list = WallpaperService.wallpapers || [];
        const q = root.query.trim().toLowerCase();
        if (!q)
            return list;
        return list.filter((w) => String(w.name || "").toLowerCase().indexOf(q) !== -1);
    }

    onQueryChanged: root.selectedIndex = 0

    function moveSelection(delta) {
        const n = root.filteredWallpapers.length;
        if (n <= 0)
            return;
        root.selectedIndex = (root.selectedIndex + delta + n) % n;
        carousel.positionViewAtIndex(root.selectedIndex, ListView.Center);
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

    ListView {
        id: carousel
        anchors.fill: parent
        orientation: ListView.Horizontal
        spacing: 12
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: root.filteredWallpapers

        // Smooth horizontal scroll with mouse wheel
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.NoButton
            onWheel: (wheel) => {
                const delta = wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x;
                carousel.contentX = Math.max(0, Math.min(Math.max(0, carousel.contentWidth - carousel.width), carousel.contentX - delta * 1.4));
            }
        }

        delegate: Item {
            required property var modelData
            required property int index

            width: 248
            height: carousel.height

            readonly property bool isActive: modelData.path === WallpaperService.activePath
            readonly property bool isFocused: index === root.selectedIndex || wpMa.containsMouse

            Rectangle {
                id: card
                anchors.fill: parent
                anchors.topMargin: 6
                anchors.bottomMargin: 6
                radius: Theme.radius
                color: Theme.surfaceHigh
                border.width: isFocused ? 2 : (isActive ? 2 : 1)
                border.color: isFocused ? Theme.accent
                            : (isActive ? Theme.secondary : Theme.borderSoft)
                scale: isFocused ? 1.02 : 1.0
                clip: true

                Behavior on scale {
                    NumberAnimation { duration: 130; easing.type: Easing.OutCubic }
                }
                Behavior on border.color {
                    ColorAnimation { duration: 130 }
                }

                Image {
                    id: thumb
                    anchors.fill: parent
                    anchors.margins: 2
                    source: "file://" + modelData.path
                    sourceSize.width: 380
                    sourceSize.height: 220
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: true
                }

                // Active wallpaper badge (distinct from hover/keyboard focus ring)
                Rectangle {
                    visible: isActive
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.margins: 8
                    height: 22
                    width: activeLbl.implicitWidth + 14
                    radius: Theme.radiusPill
                    color: Theme.alpha(Theme.surface, 0.86)
                    border.width: 1
                    border.color: Theme.secondary

                    Text {
                        id: activeLbl
                        anchors.centerIn: parent
                        text: "󰄬 Active"
                        font.family: Theme.fontFamily
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        color: Theme.secondary
                    }
                }

                // Bottom caption overlay
                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 32
                    color: Theme.alpha(Theme.surface, 0.80)

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        text: modelData.name || ""
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        font.weight: isFocused ? Font.Bold : Font.Medium
                        color: isFocused ? Theme.accent : Theme.text
                        elide: Text.ElideRight
                    }
                }

                MouseArea {
                    id: wpMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: root.selectedIndex = index
                    onClicked: {
                        WallpaperService.apply(modelData.path);
                        root.applied(modelData.path);
                    }
                }
            }
        }
    }
}
