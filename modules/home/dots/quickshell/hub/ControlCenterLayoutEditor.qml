import QtQuick
import ".."
import "../ui"
import "../services"

// Interactive Side-by-Side Control Center Layout Editor:
// - Left: faithful interactive miniature of ControlCenter.qml (header, 2 mini sliders,
//   2-column tile grid respecting odd-last-tile full-width span) with pointer drag reordering
//   and hover-reveal remove (`×`).
// - Right: Available Tiles tray supporting direct drag-into-slot onto the miniature,
//   drop-to-hide from the miniature, or quick `+` add.
// Exposes `dragging` so the parent Flickable disables scrolling during pointer drag.
Item {
    id: root

    // Active drag state
    property string dragTileId: ""
    property bool dragFromActive: false
    property real dragX: 0
    property real dragY: 0
    // "none" | "mini" | "tray"
    property string dropZone: "none"
    property int dropIndex: -1

    readonly property bool dragging: root.dragTileId !== ""

    onVisibleChanged: {
        if (!visible && root.dragging)
            root.cancelDrag();
    }

    readonly property var activeTileIds: Prefs.enabledCcTiles()
    readonly property var inactiveTileIds: {
        const list = Prefs.ccTiles || [];
        const out = [];
        for (let i = 0; i < list.length; i++) {
            const it = list[i];
            if (it && !it.enabled)
                out.push(it.id);
        }
        return out;
    }

    implicitHeight: layoutCol.implicitHeight
    height: implicitHeight

    function tileMeta(tileId) {
        switch (tileId) {
        case "network":
            return {
                icon: NetworkService.connectionType === "wifi" ? "󰤨" : (NetworkService.connected ? "󰈀" : "󰤭"),
                label: NetworkService.connectionType === "wifi" ? "Wi-Fi" : "Network",
                sub: NetworkService.connected
                    ? NetworkService.activeConnName
                    : (NetworkService.hasWifiRadio && NetworkService.wifiEnabled ? "Not connected" : "Offline")
            };
        case "bluetooth":
            return { icon: "󰂯", label: "Bluetooth", sub: BluetoothService.summary || "Ready" };
        case "rec":
            return {
                icon: HardwareService.recOn ? "󰻃" : "󰑋",
                label: "Screen Rec",
                sub: HardwareService.recOn ? "Recording" : HardwareService.recSub
            };
        case "nightlight":
            return {
                icon: "󰖔",
                label: "Night Light",
                sub: HardwareService.nightLightOn ? HardwareService.nightLightLabel : "Off"
            };
        case "dnd":
            return {
                icon: Prefs.notifMode === "dnd" ? "󰂛" : (Prefs.notifMode === "panel" ? "󰂞" : "󰂚"),
                label: "Do Not Disturb",
                sub: Prefs.notifMode === "dnd" ? "Silenced" : (Prefs.notifMode === "panel" ? "Panel only" : "Active")
            };
        case "huion":
            return {
                icon: "󰏫",
                label: HardwareService.drawingMode ? "Drawing Mode" : "Huion Tablet",
                sub: HardwareService.drawingMode ? "Active · DND" : HardwareService.huionStatus
            };
        case "tailscale":
            return {
                icon: "󰖂",
                label: "VPN",
                sub: !TailscaleService.available ? "Unavailable" : (TailscaleService.connected ? "Connected" : "Disconnected")
            };
        case "awake":
            return {
                icon: IdleService.stayAwake ? "󰅶" : "󰛊",
                label: "Keep Awake",
                sub: IdleService.stayAwake ? "Display awake" : "Auto sleep"
            };
        case "gamemode":
            return {
                icon: "󰊗",
                label: "Game Mode",
                sub: HardwareService.gameMode ? "FX paused" : "Off"
            };
        default:
            return { icon: "󰕮", label: String(tileId || ""), sub: "" };
        }
    }

    function addTile(tileId) {
        const cur = root.activeTileIds.slice();
        if (cur.indexOf(tileId) !== -1)
            return;
        cur.push(tileId);
        Prefs.applyCcTileOrder(cur);
    }

    function removeTile(tileId) {
        const cur = root.activeTileIds.filter((id) => id !== tileId);
        Prefs.applyCcTileOrder(cur);
    }

    function beginDrag(tileId, fromActive, ptX, ptY) {
        root.dragTileId = tileId;
        root.dragFromActive = fromActive;
        root.dragX = ptX;
        root.dragY = ptY;
        root.updateDropTarget(ptX, ptY);
    }

    function updateDropTarget(ptX, ptY) {
        if (!root.dragging)
            return;
        root.dragX = ptX;
        root.dragY = ptY;

        // Check right-hand Available Tiles tray first
        const trayPt = root.mapToItem(trayBox, ptX, ptY);
        if (trayPt.x >= 0 && trayPt.x <= trayBox.width && trayPt.y >= 0 && trayPt.y <= trayBox.height) {
            root.dropZone = "tray";
            root.dropIndex = -1;
            return;
        }

        // Check left-hand miniature panel
        const miniPt = root.mapToItem(miniFrame, ptX, ptY);
        if (miniPt.x >= 0 && miniPt.x <= miniFrame.width && miniPt.y >= 0 && miniPt.y <= miniFrame.height) {
            root.dropZone = "mini";
            const n = root.activeTileIds.length;
            if (n === 0) {
                root.dropIndex = 0;
                return;
            }
            // Hit-test each rendered mini tile by nearest center
            let bestIdx = n - 1;
            let bestDist = 1e9;
            for (let i = 0; i < miniRepeater.count; i++) {
                const tileItem = miniRepeater.itemAt(i);
                if (!tileItem)
                    continue;
                const tl = tileItem.mapToItem(root, 0, 0);
                if (ptX >= tl.x && ptX <= tl.x + tileItem.width && ptY >= tl.y && ptY <= tl.y + tileItem.height) {
                    root.dropIndex = i;
                    return;
                }
                const cx = tl.x + tileItem.width * 0.5;
                const cy = tl.y + tileItem.height * 0.5;
                const d = Math.hypot(ptX - cx, ptY - cy);
                if (d < bestDist) {
                    bestDist = d;
                    bestIdx = i;
                }
            }
            // If dragging from tray below the last row, allow appending cleanly at end
            const lastItem = miniRepeater.itemAt(n - 1);
            if (!root.dragFromActive && lastItem) {
                const lastBot = lastItem.mapToItem(root, 0, lastItem.height).y;
                if (ptY > lastBot - 4) {
                    root.dropIndex = n;
                    return;
                }
            }
            root.dropIndex = bestIdx;
            return;
        }

        root.dropZone = "none";
        root.dropIndex = -1;
    }

    function finishDrag() {
        const id = root.dragTileId;
        const fromActive = root.dragFromActive;
        const zone = root.dropZone;
        const idx = root.dropIndex;

        root.dragTileId = "";
        root.dragFromActive = false;
        root.dropZone = "none";
        root.dropIndex = -1;

        if (!id || zone === "none")
            return;

        if (zone === "tray") {
            if (fromActive)
                root.removeTile(id);
            return;
        }

        if (zone === "mini") {
            const cur = root.activeTileIds.slice();
            const existingIdx = cur.indexOf(id);
            if (existingIdx >= 0) {
                if (idx >= 0 && idx < cur.length && idx !== existingIdx) {
                    cur.splice(existingIdx, 1);
                    cur.splice(idx, 0, id);
                    Prefs.applyCcTileOrder(cur);
                }
            } else {
                const insertAt = (idx >= 0 && idx <= cur.length) ? idx : cur.length;
                cur.splice(insertAt, 0, id);
                Prefs.applyCcTileOrder(cur);
            }
        }
    }

    function cancelDrag() {
        root.dragTileId = "";
        root.dragFromActive = false;
        root.dropZone = "none";
        root.dropIndex = -1;
    }

    Column {
        id: layoutCol
        width: parent.width
        spacing: 10

        Item {
            width: parent.width
            height: 24

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 7

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "󰕮"
                    size: 13
                    color: Theme.accent
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "CONTROL CENTER LAYOUT"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fs(11)
                    font.weight: Font.Bold
                    font.letterSpacing: 0.8
                    color: Theme.subtext
                }
            }

            Chip {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                icon: "󰑐"
                label: "Reset Default"
                fontSize: 10
                chipHeight: 24
                padX: 8
                onClicked: Prefs.resetCcTiles()
            }
        }

        Text {
            width: parent.width
            text: "Drag tiles inside the preview to reorder, drag from Available Tiles to place at any slot, or drag out to hide."
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fs(11)
            color: Theme.subtext
            wrapMode: Text.WordWrap
        }

        Row {
            id: splitRow
            width: parent.width
            spacing: 12

            readonly property int miniW: Math.max(250, Math.floor((width - 12) * 0.58))
            readonly property int trayW: Math.max(170, width - 12 - miniW)

            // === LEFT COLUMN: Interactive Control Center Miniature ===
            Rectangle {
                id: miniFrame
                width: splitRow.miniW
                height: Math.max(250, miniInnerCol.implicitHeight + 22)
                radius: Theme.radius + 2
                color: Theme.bg
                border.width: (root.dragging && root.dropZone === "mini") ? 2 : 1
                border.color: (root.dragging && root.dropZone === "mini") ? Theme.accent : Theme.pillBorder

                Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

                Column {
                    id: miniInnerCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 11
                    spacing: 8

                    // Decorative mini Control Center header (matches ControlCenter.qml)
                    Item {
                        width: parent.width
                        height: 20

                        Row {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 5

                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "󰕮"
                                size: 12
                                color: Theme.accent
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Control Center"
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                color: Theme.text
                            }
                        }

                        Row {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 5

                            Rectangle {
                                width: 18
                                height: 18
                                radius: 9
                                color: Theme.alpha(Theme.surfaceHigh, 0.85)
                                Icon { anchors.centerIn: parent; text: "󰒓"; size: 10; color: Theme.subtext }
                            }

                            Rectangle {
                                width: 18
                                height: 18
                                radius: 9
                                color: Theme.alpha(Theme.surfaceHigh, 0.85)
                                Icon { anchors.centerIn: parent; text: "󰐥"; size: 10; color: Theme.subtext }
                            }
                        }
                    }

                    // Decorative 2 mini sliders (Volume & Brightness)
                    Rectangle {
                        width: parent.width
                        height: 44
                        radius: Theme.radiusSm
                        color: Theme.alpha(Theme.surfaceLow, 0.80)
                        border.width: 1
                        border.color: Theme.alpha(Theme.borderSoft, 0.65)

                        Column {
                            anchors.fill: parent
                            anchors.margins: 7
                            spacing: 6

                            // Mini Volume bar
                            Item {
                                width: parent.width
                                height: 12

                                Icon {
                                    id: miniVolIc
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "󰕾"
                                    size: 11
                                    color: Theme.accent
                                }

                                Rectangle {
                                    anchors.left: miniVolIc.right
                                    anchors.leftMargin: 7
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    height: 5
                                    radius: 3
                                    color: Theme.bgTrack

                                    Rectangle {
                                        width: Math.round(parent.width * 0.68)
                                        height: parent.height
                                        radius: 3
                                        color: Theme.accent
                                    }
                                }
                            }

                            // Mini Brightness bar
                            Item {
                                width: parent.width
                                height: 12

                                Icon {
                                    id: miniBriIc
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "󰃟"
                                    size: 11
                                    color: Theme.tertiary
                                }

                                Rectangle {
                                    anchors.left: miniBriIc.right
                                    anchors.leftMargin: 7
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    height: 5
                                    radius: 3
                                    color: Theme.bgTrack

                                    Rectangle {
                                        width: Math.round(parent.width * 0.82)
                                        height: parent.height
                                        radius: 3
                                        color: Theme.tertiary
                                    }
                                }
                            }
                        }
                    }

                    // Empty drop target if all tiles are hidden
                    Rectangle {
                        visible: root.activeTileIds.length === 0
                        width: parent.width
                        height: 84
                        radius: Theme.radiusSm
                        color: (root.dragging && root.dropZone === "mini") ? Theme.accentTint : Theme.alpha(Theme.surfaceLow, 0.55)
                        border.width: 1
                        border.color: (root.dragging && root.dropZone === "mini") ? Theme.accent : Theme.borderSoft

                        Text {
                            anchors.centerIn: parent
                            text: "Drop tiles here"
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fs(11)
                            color: (root.dragging && root.dropZone === "mini") ? Theme.accent : Theme.subtext
                        }
                    }

                    // Interactive 2-column tile grid (matches ControlCenter.qml odd-last-tile full width)
                    Flow {
                        id: miniGrid
                        visible: root.activeTileIds.length > 0
                        width: parent.width
                        spacing: 6

                        readonly property int halfW: Math.floor((width - 6) / 2)

                        Repeater {
                            id: miniRepeater
                            model: root.activeTileIds

                            Rectangle {
                                id: miniTile
                                required property string modelData
                                required property int index

                                readonly property var meta: root.tileMeta(modelData)
                                readonly property bool isLastOdd: (root.activeTileIds.length % 2 === 1)
                                    && (index === root.activeTileIds.length - 1)
                                readonly property bool isBeingDragged: root.dragging && root.dragTileId === modelData
                                readonly property bool isDropHere: root.dragging && root.dropZone === "mini"
                                    && root.dropIndex === index && root.dragTileId !== modelData
                                readonly property bool tileHovered: tileHover.hovered || tileDragMa.containsMouse || tileRemMa.containsMouse

                                width: isLastOdd ? miniGrid.width : miniGrid.halfW
                                height: 42
                                radius: Theme.radiusSm
                                color: isDropHere
                                    ? Theme.accentTint
                                    : (tileHovered && !root.dragging ? Theme.bgHover : Theme.bgTile)
                                border.width: isDropHere ? 2 : 1
                                border.color: isDropHere ? Theme.accent : (tileHovered ? Theme.accentBorder : Theme.borderSoft)
                                opacity: isBeingDragged ? 0.32 : 1.0

                                Behavior on opacity { Anim { type: Anim.FastEffects } }
                                Behavior on color { ColorAnimation { duration: Theme.animFast } }

                                HoverHandler {
                                    id: tileHover
                                }

                                Row {
                                    anchors.fill: parent
                                    anchors.leftMargin: 8
                                    anchors.rightMargin: 24
                                    spacing: 7

                                    Icon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: miniTile.meta.icon
                                        size: 14
                                        color: Theme.accent
                                    }

                                    Column {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: Math.max(24, parent.width - 22)
                                        spacing: 1

                                        Text {
                                            width: parent.width
                                            text: miniTile.meta.label
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            font.weight: Font.DemiBold
                                            color: Theme.text
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            width: parent.width
                                            text: miniTile.isDropHere ? "Place here" : miniTile.meta.sub
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 9
                                            color: miniTile.isDropHere ? Theme.accent : Theme.subtext
                                            elide: Text.ElideRight
                                        }
                                    }
                                }

                                // Drag area covering the mini tile body
                                MouseArea {
                                    id: tileDragMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    preventStealing: true
                                    cursorShape: root.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor

                                    property real startX: 0
                                    property real startY: 0
                                    property bool held: false
                                    property bool moved: false

                                    onPressed: (mouse) => {
                                        const p = tileDragMa.mapToItem(root, mouse.x, mouse.y);
                                        startX = p.x;
                                        startY = p.y;
                                        held = true;
                                        moved = false;
                                    }

                                    onPositionChanged: (mouse) => {
                                        if (!held)
                                            return;
                                        const p = tileDragMa.mapToItem(root, mouse.x, mouse.y);
                                        if (!moved && Math.hypot(p.x - startX, p.y - startY) >= 4) {
                                            moved = true;
                                            root.beginDrag(miniTile.modelData, true, p.x, p.y);
                                        }
                                        if (moved)
                                            root.updateDropTarget(p.x, p.y);
                                    }

                                    onReleased: {
                                        held = false;
                                        if (moved) {
                                            moved = false;
                                            root.finishDrag();
                                        }
                                    }

                                    onCanceled: {
                                        held = false;
                                        if (moved) {
                                            moved = false;
                                            root.cancelDrag();
                                        }
                                    }
                                }

                                // Discreet hover-reveal remove button (`×`)
                                Rectangle {
                                    anchors.top: parent.top
                                    anchors.right: parent.right
                                    anchors.margins: 4
                                    width: 18
                                    height: 18
                                    radius: 9
                                    z: 4
                                    visible: !root.dragging
                                    opacity: tileRemMa.containsMouse ? 1.0 : (miniTile.tileHovered ? 0.85 : 0.0)
                                    color: tileRemMa.containsMouse ? Theme.alpha(Theme.error, 0.28) : Theme.alpha(Theme.surface, 0.85)

                                    Behavior on opacity { Anim { type: Anim.FastEffects } }

                                    Icon {
                                        anchors.centerIn: parent
                                        text: "󰅖"
                                        size: 10
                                        color: tileRemMa.containsMouse ? Theme.error : Theme.subtext
                                    }

                                    MouseArea {
                                        id: tileRemMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.removeTile(miniTile.modelData)
                                    }
                                }
                            }
                        }
                    }

                    // Append indicator when dragging from tray below the last row
                    Rectangle {
                        visible: root.dragging && !root.dragFromActive && root.dropZone === "mini" && root.dropIndex === root.activeTileIds.length && root.activeTileIds.length > 0
                        width: parent.width
                        height: 28
                        radius: Theme.radiusSm
                        color: Theme.accentTint
                        border.width: 2
                        border.color: Theme.accent

                        Text {
                            anchors.centerIn: parent
                            text: "+ Place at bottom"
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: Theme.accent
                        }
                    }
                }
            }

            // === RIGHT COLUMN: Available Tiles Tray ===
            Rectangle {
                id: trayBox
                width: splitRow.trayW
                height: Math.max(miniFrame.height, trayCol.implicitHeight + 20)
                radius: Theme.radiusSm
                color: (root.dragging && root.dragFromActive && root.dropZone === "tray")
                    ? Theme.alpha(Theme.error, 0.14)
                    : Theme.alpha(Theme.surfaceLow, 0.56)
                border.width: (root.dragging && root.dragFromActive && root.dropZone === "tray") ? 2 : 1
                border.color: (root.dragging && root.dragFromActive && root.dropZone === "tray") ? Theme.error : Theme.borderSoft

                Behavior on color { ColorAnimation { duration: Theme.animFast } }
                Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

                Column {
                    id: trayCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 10
                    spacing: 8

                    Item {
                        width: parent.width
                        height: 20

                        Text {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            text: (root.dragging && root.dragFromActive && root.dropZone === "tray")
                                ? "Drop to Hide"
                                : "Available Tiles"
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fs(11)
                            font.weight: Font.Bold
                            color: (root.dragging && root.dragFromActive && root.dropZone === "tray") ? Theme.error : Theme.text
                        }

                        Rectangle {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            width: 22
                            height: 18
                            radius: Theme.radiusPill
                            color: Theme.alpha(Theme.surfaceHighest, 0.80)

                            Text {
                                anchors.centerIn: parent
                                text: String(root.inactiveTileIds.length)
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: Theme.subtext
                            }
                        }
                    }

                    // Empty state when all tiles are active
                    Item {
                        visible: root.inactiveTileIds.length === 0
                        width: parent.width
                        height: Math.max(96, miniFrame.height - 64)

                        Column {
                            anchors.centerIn: parent
                            spacing: 6

                            Icon {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: (root.dragging && root.dragFromActive && root.dropZone === "tray") ? "󰛑" : "󰄬"
                                size: 20
                                color: (root.dragging && root.dragFromActive && root.dropZone === "tray") ? Theme.error : Theme.accent
                            }

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: (root.dragging && root.dragFromActive && root.dropZone === "tray")
                                    ? "Release to hide tile"
                                    : "All tiles active"
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fs(11)
                                font.weight: Font.DemiBold
                                color: (root.dragging && root.dragFromActive && root.dropZone === "tray") ? Theme.error : Theme.subtext
                            }
                        }
                    }

                    Column {
                        visible: root.inactiveTileIds.length > 0
                        width: parent.width
                        spacing: 6

                        Repeater {
                            model: root.inactiveTileIds

                            Rectangle {
                                id: availRow
                                required property string modelData
                                readonly property var meta: root.tileMeta(modelData)
                                readonly property bool isBeingDragged: root.dragging && root.dragTileId === modelData

                                width: parent.width
                                height: 34
                                radius: Theme.radiusSm
                                color: availDragMa.containsMouse ? Theme.bgHover : Theme.alpha(Theme.surfaceContainer, 0.72)
                                border.width: 1
                                border.color: availDragMa.containsMouse ? Theme.accentBorder : Theme.alpha(Theme.borderSoft, 0.75)
                                opacity: isBeingDragged ? 0.35 : 1.0

                                Behavior on opacity { Anim { type: Anim.FastEffects } }

                                Row {
                                    anchors.left: parent.left
                                    anchors.right: addBtn.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.leftMargin: 8
                                    anchors.rightMargin: 6
                                    spacing: 7

                                    Icon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "󰇜"
                                        size: 12
                                        color: Theme.inkFaint
                                    }

                                    Icon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: availRow.meta.icon
                                        size: 13
                                        color: Theme.subtext
                                    }

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: Math.max(24, parent.width - 36)
                                        text: availRow.meta.label
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fs(11)
                                        font.weight: Font.Medium
                                        color: Theme.text
                                        elide: Text.ElideRight
                                    }
                                }

                                MouseArea {
                                    id: availDragMa
                                    anchors.left: parent.left
                                    anchors.top: parent.top
                                    anchors.bottom: parent.bottom
                                    anchors.right: addBtn.left
                                    hoverEnabled: true
                                    preventStealing: true
                                    cursorShape: root.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor

                                    property real startX: 0
                                    property real startY: 0
                                    property bool held: false
                                    property bool moved: false

                                    onPressed: (mouse) => {
                                        const p = availDragMa.mapToItem(root, mouse.x, mouse.y);
                                        startX = p.x;
                                        startY = p.y;
                                        held = true;
                                        moved = false;
                                    }

                                    onPositionChanged: (mouse) => {
                                        if (!held)
                                            return;
                                        const p = availDragMa.mapToItem(root, mouse.x, mouse.y);
                                        if (!moved && Math.hypot(p.x - startX, p.y - startY) >= 4) {
                                            moved = true;
                                            root.beginDrag(availRow.modelData, false, p.x, p.y);
                                        }
                                        if (moved)
                                            root.updateDropTarget(p.x, p.y);
                                    }

                                    onReleased: {
                                        held = false;
                                        if (moved) {
                                            moved = false;
                                            root.finishDrag();
                                        }
                                    }

                                    onCanceled: {
                                        held = false;
                                        if (moved) {
                                            moved = false;
                                            root.cancelDrag();
                                        }
                                    }
                                }

                                // Quick `+` button to append tile directly to grid
                                Rectangle {
                                    id: addBtn
                                    anchors.right: parent.right
                                    anchors.rightMargin: 5
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 24
                                    height: 24
                                    radius: Theme.radiusPill
                                    color: addMa.containsMouse ? Theme.accent : Theme.alpha(Theme.surfaceHighest, 0.72)

                                    Icon {
                                        anchors.centerIn: parent
                                        text: "󰐕"
                                        size: 12
                                        color: addMa.containsMouse ? Theme.fgAccent : Theme.accent
                                    }

                                    MouseArea {
                                        id: addMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.addTile(availRow.modelData)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Floating tile drag preview following cursor
    Rectangle {
        id: dragGhost
        visible: root.dragging
        x: Math.max(4, Math.min(root.width - width - 4, Math.round(root.dragX - width / 2)))
        y: Math.max(20, Math.min(root.height - height - 4, Math.round(root.dragY - height / 2)))
        width: 146
        height: 38
        radius: Theme.radiusSm
        color: Theme.alpha(Theme.surfaceContainer, 0.96)
        border.width: 2
        border.color: (root.dragFromActive && root.dropZone === "tray") ? Theme.error : Theme.accent
        z: 100

        readonly property var meta: root.tileMeta(root.dragTileId)

        Row {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            spacing: 7

            Icon {
                anchors.verticalCenter: parent.verticalCenter
                text: dragGhost.meta.icon
                size: 14
                color: (root.dragFromActive && root.dropZone === "tray") ? Theme.error : Theme.accent
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(40, parent.width - 26)
                text: (root.dragFromActive && root.dropZone === "tray")
                    ? ("Hide " + dragGhost.meta.label)
                    : dragGhost.meta.label
                font.family: Theme.fontFamily
                font.pixelSize: 11
                font.weight: Font.Bold
                color: (root.dragFromActive && root.dropZone === "tray") ? Theme.error : Theme.text
                elide: Text.ElideRight
            }
        }
    }
}
