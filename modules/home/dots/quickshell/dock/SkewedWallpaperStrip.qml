import QtQuick
import ".."
import "../ui"
import "../services"

// Shared Skewed Expanding Slices wallpaper carousel (180Hz-safe, zero idle cost).
// Reused by both MorphDockLauncher and WallpaperCarouselView (DockDrawer).
Item {
    id: root

    property bool active: false
    property var items: []
    property int selectedIndex: 0
    property string activeBadgeText: "󰄬 Active"
    property color edgeFadeColor: Theme.bg
    property int sliceWidth: 112
    property int expandedWidth: 456
    property int skewOffset: 26
    property int sliceSpacing: -16
    property int cornerRadius: Math.min(12, Math.max(6, Theme.radiusSm))
    property int footerHeight: 26

    signal itemFocused(int index)
    signal itemActivated(int index, string path)
    signal wheelStep(int delta)

    readonly property bool reducedMotion: Theme.animScale <= 0.001 || HardwareService.gameMode
    readonly property int moveDuration: root.reducedMotion ? 0 : Math.round(240 * Theme.animScale)
    readonly property int effectiveExpandedW: root.width > 0
        ? Math.max(240, Math.min(root.expandedWidth, Math.round(root.width * 0.60)))
        : root.expandedWidth
    readonly property int edgeVignetteW: Math.max(36, Math.min(68, Math.round(root.width * 0.08)))
    readonly property var currentItem: (root.items && root.items.length > 0)
        ? root.items[Math.max(0, Math.min(root.items.length - 1, root.selectedIndex))]
        : null
    readonly property string currentTitle: root.cleanTitle(root.currentItem ? root.currentItem.name : "")

    function cleanTitle(rawName) {
        return String(rawName || "").replace(/\.(jpe?g|png|webp|avif|bmp)$/i, "");
    }

    function centerOn(idx) {
        if (!root.active || sliceList.count <= 0)
            return;
        const clamped = Math.max(0, Math.min(sliceList.count - 1, Math.round(idx)));
        sliceList.positionViewAtIndex(clamped, ListView.Center);
    }

    function jumpToActiveOrFirst() {
        const list = root.items || [];
        if (list.length <= 0)
            return;
        let targetIdx = 0;
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].path === WallpaperService.activePath) {
                targetIdx = i;
                break;
            }
        }
        root.itemFocused(targetIdx);
    }

    onActiveChanged: {
        if (root.active) {
            Qt.callLater(function() {
                root.centerOn(root.selectedIndex);
            });
        }
    }

    ListView {
        id: sliceList
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: stripFooter.top
        anchors.bottomMargin: 6
        orientation: ListView.Horizontal
        spacing: root.sliceSpacing
        clip: true
        currentIndex: root.selectedIndex

        readonly property int sidePad: Math.max(0, Math.round((width - root.effectiveExpandedW) / 2))

        preferredHighlightBegin: sidePad
        preferredHighlightEnd: sidePad + root.effectiveExpandedW
        highlightRangeMode: ListView.StrictlyEnforceRange
        highlightFollowsCurrentItem: true
        highlightMoveDuration: root.moveDuration
        boundsBehavior: Flickable.StopAtBounds
        cacheBuffer: 480
        model: (root.active && root.items && root.items.length > 0) ? root.items : []

        header: Item { width: sliceList.sidePad; height: 1 }
        footer: Item { width: sliceList.sidePad; height: 1 }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.NoButton
            onWheel: (wheel) => {
                const d = wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x;
                if (d > 0)
                    root.wheelStep(-1);
                else if (d < 0)
                    root.wheelStep(1);
            }
        }

        delegate: Item {
            id: sliceDel
            required property var modelData
            required property int index

            readonly property bool isSelected: sliceDel.index === root.selectedIndex
            readonly property bool isActive: sliceDel.modelData.path === WallpaperService.activePath
            readonly property bool isFav: WallpaperService.isFavorite(sliceDel.modelData.path)
            readonly property bool isHovered: sliceMa.containsMouse || sliceFavMa.containsMouse

            function pointInParallelogram(px, py, w, h) {
                if (h <= 0 || w <= 0 || py < 0 || py > h)
                    return false;
                const sk = Math.min(Math.abs(root.skewOffset), Math.max(0, (w - 4) * 0.45));
                const topLeft = root.skewOffset >= 0 ? sk : 0;
                const topRight = root.skewOffset >= 0 ? w : w - sk;
                const botRight = root.skewOffset >= 0 ? w - sk : w;
                const botLeft = root.skewOffset >= 0 ? 0 : sk;
                const t = py / h;
                const leftX = topLeft * (1.0 - t) + botLeft * t;
                const rightX = topRight * (1.0 - t) + botRight * t;
                return px >= leftX && px <= rightX;
            }

            width: sliceDel.isSelected ? root.effectiveExpandedW : root.sliceWidth
            height: sliceList.height
            z: sliceDel.isSelected
                ? 100
                : (sliceDel.isHovered
                    ? 90
                    : Math.max(1, 50 - Math.min(49, Math.abs(sliceDel.index - root.selectedIndex))))

            // Smoothstep lateral fade starting early so slanted edges dissolve organically before viewport bounds
            readonly property real viewCenterX: sliceList.contentX + sliceList.width * 0.5
            readonly property real itemCenterX: sliceDel.x + sliceDel.width * 0.5
            readonly property real halfView: Math.max(1, sliceList.width * 0.5)
            readonly property real normDist: Math.abs(itemCenterX - viewCenterX) / halfView
            readonly property real _fadeT: Math.max(0.0, Math.min(1.0, (normDist - 0.46) / 0.48))
            readonly property real edgeOpacity: 1.0 - (_fadeT * _fadeT * (3.0 - 2.0 * _fadeT))
            opacity: sliceDel.isSelected ? 1.0 : sliceDel.edgeOpacity

            Behavior on width {
                NumberAnimation {
                    duration: root.moveDuration
                    easing.type: Easing.OutCubic
                }
            }

            containmentMask: Item {
                function contains(point) {
                    return sliceDel.pointInParallelogram(point.x, point.y, sliceDel.width, sliceDel.height);
                }
            }

            SkewedArt {
                id: sliceArt
                anchors.fill: parent
                anchors.topMargin: 5
                anchors.bottomMargin: 9
                source: "file://" + (sliceDel.modelData.thumb || sliceDel.modelData.path)
                focused: sliceDel.isSelected
                zoomDuration: root.moveDuration
                skewOffset: root.skewOffset
                cornerRadius: root.cornerRadius
                sourceWidth: 480
                sourceHeight: 270
                fallbackIcon: "󰸉"
                iconSize: 22
                fillColor: Theme.surfaceHigh
                showShadow: true
                shadowOffsetX: sliceDel.isSelected ? 3 : 2
                shadowOffsetY: sliceDel.isSelected ? 6 : 3
                shadowOpacity: sliceDel.isSelected ? 0.34 : 0.16
                showHalo: sliceDel.isSelected
                haloColor: Theme.accent
                dimOpacity: sliceDel.isSelected ? 0.0 : (sliceDel.isHovered ? 0.14 : 0.42)
                showBorder: true
                borderWidth: sliceDel.isSelected ? 2 : (sliceDel.isActive ? 2 : 1)
                borderColor: sliceDel.isSelected
                    ? Theme.accent
                    : (sliceDel.isHovered
                        ? Theme.accentBorder
                        : (sliceDel.isActive ? Theme.secondary : Theme.borderSoft))

                Behavior on borderColor {
                    ColorAnimation {
                        duration: root.reducedMotion ? 0 : Theme.animFast
                    }
                }
            }

            // Geometric parallelogram hit area:
            // - Left-click inactive slice: focus/center
            // - Left-click focused slice: apply & close (Enter parity)
            // - Right-click any slice: toggle favorite immediately
            // - Hover: visual highlight only (never changes selection or triggers live preview)
            MouseArea {
                id: sliceMa
                anchors.fill: sliceArt
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                containmentMask: Item {
                    function contains(point) {
                        return sliceDel.pointInParallelogram(point.x, point.y, sliceMa.width, sliceMa.height);
                    }
                }
                onClicked: (mouse) => {
                    if (mouse.button === Qt.RightButton) {
                        WallpaperService.toggleFavorite(sliceDel.modelData.path);
                    } else if (sliceDel.isSelected) {
                        root.itemActivated(sliceDel.index, sliceDel.modelData.path);
                    } else {
                        root.itemFocused(sliceDel.index);
                    }
                }
            }

            // 1-click Favorite star offset past the top-left skew slant (isolated above sliceMa)
            Rectangle {
                id: sliceFavBtn
                anchors.top: sliceArt.top
                anchors.left: sliceArt.left
                anchors.topMargin: 8
                anchors.leftMargin: root.skewOffset + 8
                width: 24
                height: 24
                radius: 12
                z: 6
                visible: sliceDel.isFav || sliceDel.isSelected || sliceDel.isHovered
                color: sliceDel.isFav ? Theme.alpha(Theme.surface, 0.90) : Theme.alpha(Theme.surface, 0.74)
                border.width: 1
                border.color: sliceDel.isFav
                    ? Theme.warning
                    : (sliceFavMa.containsMouse ? Theme.accentBorder : Theme.borderSoft)
                scale: sliceFavMa.pressed ? 0.88 : (sliceFavMa.containsMouse ? 1.10 : 1.0)

                Behavior on scale {
                    NumberAnimation {
                        duration: root.reducedMotion ? 0 : Math.round(120 * Theme.animScale)
                        easing.type: Easing.OutCubic
                    }
                }

                Icon {
                    anchors.centerIn: parent
                    text: sliceDel.isFav ? "󰓎" : "󰓒"
                    size: 13
                    color: sliceDel.isFav ? Theme.warning : Theme.text
                }

                MouseArea {
                    id: sliceFavMa
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: WallpaperService.toggleFavorite(sliceDel.modelData.path)
                }
            }

            // Active wallpaper pill in top-right corner
            Rectangle {
                visible: sliceDel.isActive && (sliceDel.isSelected || sliceDel.width >= 100)
                anchors.top: sliceArt.top
                anchors.right: sliceArt.right
                anchors.topMargin: 8
                anchors.rightMargin: 10
                height: 20
                width: Math.round(sliceActLbl.implicitWidth) + 12
                radius: Theme.radiusPill
                z: 5
                color: Theme.alpha(Theme.surface, 0.88)
                border.width: 1
                border.color: Theme.secondary

                Text {
                    id: sliceActLbl
                    anchors.centerIn: parent
                    text: "󰄬 Active"
                    font.family: Theme.fontSans
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    color: Theme.secondary
                }
            }
        }
    }

    // Soft passive lateral edge vignettes so outer slices melt smoothly into the panel surface
    Rectangle {
        anchors.left: sliceList.left
        anchors.top: sliceList.top
        anchors.bottom: sliceList.bottom
        width: root.edgeVignetteW
        z: 150
        enabled: false
        visible: root.active
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: root.edgeFadeColor }
            GradientStop { position: 0.55; color: Theme.alpha(root.edgeFadeColor, 0.42) }
            GradientStop { position: 1.0; color: "transparent" }
        }
    }

    Rectangle {
        anchors.right: sliceList.right
        anchors.top: sliceList.top
        anchors.bottom: sliceList.bottom
        width: root.edgeVignetteW
        z: 150
        enabled: false
        visible: root.active
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 0.45; color: Theme.alpha(root.edgeFadeColor, 0.42) }
            GradientStop { position: 1.0; color: root.edgeFadeColor }
        }
    }

    // Discreet footer bar: clean wallpaper title + clickable X / N counter + Active pill
    Item {
        id: stripFooter
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: root.footerHeight

        readonly property bool showActiveBadge: root.currentItem !== null && root.currentItem.path === WallpaperService.activePath
        readonly property int badgeReserve: showActiveBadge ? (Math.round(stripActBadge.implicitWidth) + 26) : 0
        readonly property int counterReserve: Math.round(stripCounterTxt.implicitWidth) + 26
        readonly property int maxTitleW: Math.max(220, Math.min(440, Math.round(stripFooter.width) - counterReserve - badgeReserve - 32))

        TextMetrics {
            id: titleMetrics
            font: stripTitleTxt.font
            text: root.currentTitle
        }

        Row {
            anchors.centerIn: parent
            spacing: 10

            Text {
                id: stripTitleTxt
                anchors.verticalCenter: parent.verticalCenter
                text: root.currentTitle
                font.family: Theme.fontSans
                font.pixelSize: 13
                font.weight: Font.Bold
                color: Theme.text
                elide: Text.ElideMiddle
                width: Math.min(Math.ceil(titleMetrics.width) + 2, stripFooter.maxTitleW)
            }

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                height: 20
                width: Math.round(stripCounterTxt.implicitWidth) + 14
                radius: Theme.radiusPill
                color: counterMa.pressed
                    ? Theme.accentTint
                    : (counterMa.containsMouse ? Theme.bgHover : Theme.alpha(Theme.surfaceHighest, 0.72))
                border.width: 1
                border.color: counterMa.containsMouse ? Theme.accentBorder : Theme.borderSoft
                scale: counterMa.pressed ? 0.94 : 1.0

                Behavior on color { ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast } }
                Behavior on border.color { ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast } }
                Behavior on scale {
                    NumberAnimation {
                        duration: root.reducedMotion ? 0 : Math.round(110 * Theme.animScale)
                        easing.type: Easing.OutCubic
                    }
                }

                Text {
                    id: stripCounterTxt
                    anchors.centerIn: parent
                    text: (root.items && root.items.length > 0)
                        ? ((root.selectedIndex + 1) + " / " + root.items.length)
                        : "0 / 0"
                    font.family: Theme.fontMono
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    color: counterMa.containsMouse ? Theme.text : Theme.subtext
                }

                MouseArea {
                    id: counterMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.jumpToActiveOrFirst()
                }
            }

            Rectangle {
                visible: stripFooter.showActiveBadge && root.activeBadgeText !== ""
                anchors.verticalCenter: parent.verticalCenter
                height: 20
                width: Math.round(stripActBadge.implicitWidth) + 14
                radius: Theme.radiusPill
                color: Theme.accentTint
                border.width: 1
                border.color: Theme.accentBorder

                Text {
                    id: stripActBadge
                    anchors.centerIn: parent
                    text: root.activeBadgeText
                    font.family: Theme.fontSans
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    color: Theme.accent
                }
            }
        }
    }
}
