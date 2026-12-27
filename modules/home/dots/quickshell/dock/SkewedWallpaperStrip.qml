import QtQuick
import ".."
import "../ui"
import "../services"

// Shared Skewed Expanding Slices wallpaper carousel built on continuous-loop PathView (180Hz-safe, zero idle cost):
// - Mathematically locks the active expanded card at t = 0.5 (exact viewport center) at all times,
//   even during rapid navigation, while filling both sides seamlessly with zero empty edge holes.
// - Piecewise PathLine + PathPercent + PathAttribute guarantees a constant uniform diagonal gap (8px)
//   between the active card and neighboring slices at every intermediate frame of expansion/collapse.
Item {
    id: root

    property bool active: false
    property var items: []
    property int selectedIndex: 0
    property string activeBadgeText: "󰄬 Active"
    property color edgeFadeColor: Theme.bg
    property int sliceWidth: 112
    property int expandedWidth: 456
    property int skewOffset: 20
    property int diagonalGap: 8
    property int cornerRadius: Math.min(12, Math.max(6, Theme.radiusSm))
    property int footerHeight: 26

    signal itemFocused(int index)
    signal itemActivated(int index, string path)
    signal wheelStep(int delta)

    readonly property bool reducedMotion: Theme.animScale <= 0.001 || HardwareService.gameMode
    readonly property int moveDuration: root.reducedMotion ? 0 : Math.round(240 * Theme.animScale)
    readonly property int effectiveExpandedW: root.width > 0
        ? Math.max(240, Math.min(root.expandedWidth, Math.round(root.width * 0.56)))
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
        if (!root.active || slicePath.count <= 0)
            return;
        const clamped = Math.max(0, Math.min(slicePath.count - 1, Math.round(idx)));
        slicePath.positionViewAtIndex(clamped, PathView.Center);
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

    PathView {
        id: slicePath
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: stripFooter.top
        anchors.bottomMargin: 6
        clip: true
        interactive: false
        currentIndex: root.selectedIndex
        preferredHighlightBegin: 0.5
        preferredHighlightEnd: 0.5
        highlightRangeMode: PathView.StrictlyEnforceRange
        highlightMoveDuration: root.moveDuration
        pathItemCount: Math.max(1, Math.min(9, slicePath.count))
        cacheItemCount: 2
        model: (root.active && root.items && root.items.length > 0) ? root.items : []

        // Exact piecewise Path ensuring constant diagonal gap between every pair of slanted cards:
        // SkewedArt insets its parallelogram by 3px on each side (6px total per card), so:
        //   stepCenter = (E + S)/2 - skewOffset - 6 + diagonalGap
        //   stepSide   = S - skewOffset - 6 + diagonalGap
        path: Path {
            id: stripPath
            readonly property int n: Math.max(1, Math.min(9, slicePath.count))
            readonly property real stepT: n >= 3 ? (1.0 / n) : 0.48
            readonly property real tLeft1: Math.max(0.02, 0.5 - stepT)
            readonly property real tRight1: Math.min(0.98, 0.5 + stepT)
            readonly property real extraSteps: n >= 3 ? (n * 0.5 - 1.0) : 0.0
            readonly property real cx: slicePath.width * 0.5
            readonly property real cy: slicePath.height * 0.5
            readonly property real stepCenter: (root.effectiveExpandedW + root.sliceWidth) * 0.5 - root.skewOffset - 6.0 + root.diagonalGap
            readonly property real stepSide: root.sliceWidth - root.skewOffset - 6.0 + root.diagonalGap
            readonly property real outerOpacity: n >= 7 ? 0.0 : 0.88

            startX: stripPath.cx - stripPath.stepCenter - stripPath.extraSteps * stripPath.stepSide
            startY: stripPath.cy

            PathAttribute { name: "itemWidth"; value: root.sliceWidth }
            PathAttribute { name: "itemZ"; value: 2 }
            PathAttribute { name: "itemOpacity"; value: stripPath.outerOpacity }
            PathAttribute { name: "itemDim"; value: 0.46 }

            PathLine { x: stripPath.cx - stripPath.stepCenter; y: stripPath.cy }
            PathPercent { value: stripPath.tLeft1 }
            PathAttribute { name: "itemWidth"; value: root.sliceWidth }
            PathAttribute { name: "itemZ"; value: 45 }
            PathAttribute { name: "itemOpacity"; value: 1.0 }
            PathAttribute { name: "itemDim"; value: 0.36 }

            PathLine { x: stripPath.cx; y: stripPath.cy }
            PathPercent { value: 0.5 }
            PathAttribute { name: "itemWidth"; value: root.effectiveExpandedW }
            PathAttribute { name: "itemZ"; value: 100 }
            PathAttribute { name: "itemOpacity"; value: 1.0 }
            PathAttribute { name: "itemDim"; value: 0.0 }

            PathLine { x: stripPath.cx + stripPath.stepCenter; y: stripPath.cy }
            PathPercent { value: stripPath.tRight1 }
            PathAttribute { name: "itemWidth"; value: root.sliceWidth }
            PathAttribute { name: "itemZ"; value: 45 }
            PathAttribute { name: "itemOpacity"; value: 1.0 }
            PathAttribute { name: "itemDim"; value: 0.36 }

            PathLine { x: stripPath.cx + stripPath.stepCenter + stripPath.extraSteps * stripPath.stepSide; y: stripPath.cy }
            PathPercent { value: 1.0 }
            PathAttribute { name: "itemWidth"; value: root.sliceWidth }
            PathAttribute { name: "itemZ"; value: 2 }
            PathAttribute { name: "itemOpacity"; value: stripPath.outerOpacity }
            PathAttribute { name: "itemDim"; value: 0.46 }
        }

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

            readonly property real _pathW: PathView.itemWidth !== undefined ? PathView.itemWidth : root.sliceWidth
            readonly property real _pathZ: PathView.itemZ !== undefined ? PathView.itemZ : 2
            readonly property real _pathOp: PathView.itemOpacity !== undefined ? PathView.itemOpacity : 1.0
            readonly property real _pathDim: PathView.itemDim !== undefined ? PathView.itemDim : 0.36

            function pointInParallelogram(px, py, w, h) {
                const pad = 3.0;
                const innerW = w - pad * 2;
                const innerH = h - pad * 2;
                if (innerH <= 0 || innerW <= 0 || py < pad || py > h - pad)
                    return false;
                const sk = Math.min(Math.abs(root.skewOffset), Math.max(0, (innerW - 4) * 0.45));
                const topLeft = root.skewOffset >= 0 ? (pad + sk) : pad;
                const topRight = root.skewOffset >= 0 ? (w - pad) : (w - pad - sk);
                const botRight = root.skewOffset >= 0 ? (w - pad - sk) : (w - pad);
                const botLeft = root.skewOffset >= 0 ? pad : (pad + sk);
                const t = (py - pad) / innerH;
                const leftX = topLeft * (1.0 - t) + botLeft * t;
                const rightX = topRight * (1.0 - t) + botRight * t;
                return px >= leftX && px <= rightX;
            }

            width: Math.max(root.sliceWidth, Math.round(sliceDel._pathW))
            height: slicePath.height
            z: sliceDel.isSelected ? 120 : (sliceDel.isHovered ? 95 : Math.round(sliceDel._pathZ))
            opacity: sliceDel.isSelected ? 1.0 : sliceDel._pathOp

            containmentMask: Item {
                function contains(point) {
                    return sliceDel.pointInParallelogram(point.x, point.y, sliceDel.width, sliceDel.height);
                }
            }

            SkewedArt {
                id: sliceArt
                anchors.fill: parent
                anchors.topMargin: 4
                anchors.bottomMargin: 6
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
                showShadow: false
                showHalo: sliceDel.isSelected
                haloColor: Theme.accent
                dimOpacity: sliceDel.isSelected ? 0.0 : (sliceDel.isHovered ? 0.14 : sliceDel._pathDim)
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
                anchors.topMargin: 10
                anchors.leftMargin: root.skewOffset + 10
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
                visible: sliceDel.isActive && (sliceDel.isSelected || sliceDel.width >= 110)
                anchors.top: sliceArt.top
                anchors.right: sliceArt.right
                anchors.topMargin: 10
                anchors.rightMargin: 12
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
        anchors.left: slicePath.left
        anchors.top: slicePath.top
        anchors.bottom: slicePath.bottom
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
        anchors.right: slicePath.right
        anchors.top: slicePath.top
        anchors.bottom: slicePath.bottom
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
