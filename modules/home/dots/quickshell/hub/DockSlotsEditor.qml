import QtQuick
import ".."
import "../ui"

// Compact Drag-and-Drop editor for Workspace & Dock App Slots (Super + Alt + 1..9).
// Shows only configured (non-empty) slots cleanly + an "+ Add Slot" button for the next free slot,
// avoiding empty-row clutter while preserving drag-to-swap, inline editing, and custom commands.
Item {
    id: root

    property int editingSlot: -1
    property int pendingAddSlot: -1
    property int dragSourceIdx: -1
    property int dragTargetIdx: -1
    property real dragX: 0
    property real dragY: 0
    property string dragLabel: ""
    property string dragIcon: ""

    readonly property bool dragging: root.dragSourceIdx >= 0

    readonly property var visibleSlotIndices: {
        const list = Prefs.dockPinnedIds || [];
        const out = [];
        for (let i = 0; i < 9; i++) {
            const val = (i < list.length) ? String(list[i] || "").trim() : "";
            if (val !== "" || i === root.pendingAddSlot || i === root.editingSlot)
                out.push(i);
        }
        return out;
    }

    readonly property int activeSlotCount: {
        const list = Prefs.dockPinnedIds || [];
        let c = 0;
        for (let i = 0; i < 9; i++) {
            if (i < list.length && String(list[i] || "").trim() !== "")
                c += 1;
        }
        return c;
    }

    readonly property int firstEmptySlot: {
        const list = Prefs.dockPinnedIds || [];
        for (let i = 0; i < 9; i++) {
            const val = (i < list.length) ? String(list[i] || "").trim() : "";
            if (val === "")
                return i;
        }
        return -1;
    }

    onVisibleChanged: {
        if (!visible) {
            if (root.dragging)
                root.cancelDrag();
            root.pendingAddSlot = -1;
            root.editingSlot = -1;
        }
    }

    implicitHeight: editorCol.implicitHeight
    height: implicitHeight

    readonly property var appOptions: [
        { id: "steam",                  label: "Steam",            icon: "󰓓" },
        { id: "vesktop",                label: "Vesktop",          icon: "󰙯" },
        { id: "firefox",                label: "Firefox",          icon: "󰈹" },
        { id: "alacritty",              label: "Alacritty",        icon: "" },
        { id: "org.gnome.nautilus",     label: "Files (Nautilus)", icon: "󰉋" },
        { id: "org.kde.kdeconnect.app", label: "KDE Connect",      icon: "󰄜" }
    ]

    function slotMeta(rawVal) {
        const s = String(rawVal || "").trim();
        if (!s)
            return { icon: "󰐕", label: "Choose an app...", isEmpty: true, isCustom: false, customText: "" };
        for (let i = 0; i < root.appOptions.length; i++) {
            if (root.appOptions[i].id === s)
                return { icon: root.appOptions[i].icon, label: root.appOptions[i].label, isEmpty: false, isCustom: false, customText: "" };
        }
        if (s.indexOf("custom:") === 0) {
            const payload = s.slice(7);
            const sep = payload.indexOf("|");
            const cls = (sep >= 0 ? payload.slice(0, sep) : payload).trim();
            const cmd = (sep >= 0 ? payload.slice(sep + 1) : payload).trim();
            return { icon: "󰏫", label: "Custom · " + (cls || cmd), isEmpty: false, isCustom: true, customText: cls + " | " + cmd };
        }
        return { icon: "󰣆", label: s, isEmpty: false, isCustom: true, customText: s + " | " + s };
    }

    function hitTestSlot(localY) {
        const vis = root.visibleSlotIndices;
        if (!vis || vis.length === 0)
            return -1;
        for (let i = 0; i < slotRepeater.count; i++) {
            const item = slotRepeater.itemAt(i);
            if (!item)
                continue;
            const topP = item.mapToItem(root, 0, 0);
            if (localY >= topP.y && localY <= topP.y + item.height)
                return item.slotIdx;
        }
        const first = slotRepeater.itemAt(0);
        if (first && localY < first.mapToItem(root, 0, 0).y)
            return first.slotIdx;
        const last = slotRepeater.itemAt(slotRepeater.count - 1);
        return last ? last.slotIdx : -1;
    }

    function beginDrag(slotIdx, ptX, ptY) {
        root.editingSlot = -1;
        root.pendingAddSlot = -1;
        const val = (Prefs.dockPinnedIds && Prefs.dockPinnedIds.length > slotIdx)
            ? String(Prefs.dockPinnedIds[slotIdx] || "") : "";
        const m = root.slotMeta(val);
        root.dragSourceIdx = slotIdx;
        root.dragTargetIdx = slotIdx;
        root.dragX = ptX;
        root.dragY = ptY;
        root.dragLabel = m.label;
        root.dragIcon = m.icon;
    }

    function updateDrag(ptX, ptY) {
        if (root.dragSourceIdx < 0)
            return;
        root.dragX = ptX;
        root.dragY = ptY;
        const first = slotRepeater.itemAt(0);
        const last = slotRepeater.itemAt(slotRepeater.count - 1);
        const minY = first ? (first.mapToItem(root, 0, 0).y - 24) : 0;
        const maxY = last ? (last.mapToItem(root, 0, last.height).y + 24) : root.height;
        if (ptX < -24 || ptX > root.width + 24 || ptY < minY || ptY > maxY) {
            root.dragTargetIdx = -1;
            return;
        }
        root.dragTargetIdx = root.hitTestSlot(ptY);
    }

    function finishDrag() {
        const src = root.dragSourceIdx;
        const dst = root.dragTargetIdx;
        root.dragSourceIdx = -1;
        root.dragTargetIdx = -1;
        if (src >= 0 && dst >= 0 && src !== dst)
            Prefs.swapDockSlots(src, dst);
    }

    function cancelDrag() {
        root.dragSourceIdx = -1;
        root.dragTargetIdx = -1;
    }

    Column {
        id: editorCol
        width: parent.width
        spacing: 8

        Item {
            width: parent.width
            height: 26

            Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: root.activeSlotCount > 0
                    ? "Drag handle to reorder · Click a slot to edit"
                    : "No app slots configured yet"
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fs(11)
                color: Theme.subtext
            }

            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6

                Chip {
                    visible: root.firstEmptySlot >= 0
                    icon: "󰐕"
                    label: "Add Slot #" + (root.firstEmptySlot + 1)
                    active: true
                    fontSize: 10
                    iconSize: 11
                    chipHeight: 24
                    padX: 9
                    onClicked: {
                        const freeIdx = root.firstEmptySlot;
                        if (freeIdx >= 0) {
                            root.pendingAddSlot = freeIdx;
                            root.editingSlot = freeIdx;
                        }
                    }
                }

                Chip {
                    icon: "󰑐"
                    label: "Reset"
                    fontSize: 10
                    iconSize: 11
                    chipHeight: 24
                    padX: 8
                    onClicked: {
                        Prefs.resetDockSlots();
                        root.pendingAddSlot = -1;
                        root.editingSlot = -1;
                    }
                }
            }
        }

        Rectangle {
            visible: root.visibleSlotIndices.length > 0
            width: parent.width
            height: slotsListCol.implicitHeight + 6
            radius: Theme.radiusSm
            color: Theme.alpha(Theme.surfaceLow, 0.56)
            border.width: 1
            border.color: Theme.borderSoft

            Column {
                id: slotsListCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.topMargin: 3
                spacing: 0

                Repeater {
                    id: slotRepeater
                    model: root.visibleSlotIndices

                    Item {
                        id: slotRow
                        required property int modelData
                        required property int index
                        readonly property int slotIdx: modelData
                        readonly property string slotVal: (Prefs.dockPinnedIds && Prefs.dockPinnedIds.length > slotIdx)
                            ? String(Prefs.dockPinnedIds[slotIdx] || "") : ""
                        readonly property var meta: root.slotMeta(slotRow.slotVal)
                        readonly property bool expanded: root.editingSlot === slotIdx && !root.dragging
                        readonly property bool isDragSource: root.dragSourceIdx === slotIdx
                        readonly property bool isDropTarget: root.dragging && root.dragTargetIdx === slotIdx && root.dragSourceIdx !== slotIdx
                        readonly property bool rowHovered: rowHover.hovered || gripMa.containsMouse || selMa.containsMouse || clearMa.containsMouse

                        width: parent.width
                        height: slotInnerCol.implicitHeight + 10

                        HoverHandler {
                            id: rowHover
                        }

                        Rectangle {
                            anchors.fill: parent
                            anchors.leftMargin: 4
                            anchors.rightMargin: 4
                            anchors.topMargin: 1
                            anchors.bottomMargin: 1
                            radius: Theme.radiusSm
                            color: slotRow.isDropTarget
                                ? Theme.accentTint
                                : (slotRow.expanded
                                    ? Theme.alpha(Theme.surfaceContainer, 0.85)
                                    : (slotRow.rowHovered && !root.dragging ? Theme.alpha(Theme.surfaceHigh, 0.45) : "transparent"))
                            border.width: slotRow.isDropTarget ? 2 : (slotRow.expanded ? 1 : 0)
                            border.color: slotRow.isDropTarget ? Theme.accent : Theme.accentBorder
                            opacity: slotRow.isDragSource ? 0.35 : 1.0

                            Behavior on color { ColorAnimation { duration: Theme.animFast } }
                            Behavior on opacity { Anim { type: Anim.FastEffects } }
                        }

                        Rectangle {
                            visible: slotRow.index > 0 && !slotRow.isDropTarget && !slotRow.expanded
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            height: 1
                            color: Theme.alpha(Theme.borderSoft, 0.45)
                        }

                        Column {
                            id: slotInnerCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 5
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            spacing: 8
                            opacity: slotRow.isDragSource ? 0.35 : 1.0

                            Item {
                                width: parent.width
                                height: 28

                                Item {
                                    id: gripHandle
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 22
                                    height: 26

                                    Icon {
                                        anchors.centerIn: parent
                                        text: "󰇜"
                                        size: 14
                                        color: (gripMa.containsMouse || slotRow.isDragSource) ? Theme.accent : Theme.inkFaint
                                    }

                                    MouseArea {
                                        id: gripMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        preventStealing: true
                                        cursorShape: root.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor

                                        property real startX: 0
                                        property real startY: 0
                                        property bool held: false
                                        property bool moved: false

                                        onPressed: (mouse) => {
                                            const p = gripMa.mapToItem(root, mouse.x, mouse.y);
                                            startX = p.x;
                                            startY = p.y;
                                            held = true;
                                            moved = false;
                                        }

                                        onPositionChanged: (mouse) => {
                                            if (!held)
                                                return;
                                            const p = gripMa.mapToItem(root, mouse.x, mouse.y);
                                            if (!moved && Math.hypot(p.x - startX, p.y - startY) >= 4) {
                                                moved = true;
                                                root.beginDrag(slotRow.slotIdx, p.x, p.y);
                                            }
                                            if (moved)
                                                root.updateDrag(p.x, p.y);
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
                                }

                                Rectangle {
                                    id: keyBadge
                                    anchors.left: gripHandle.right
                                    anchors.leftMargin: 4
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 102
                                    height: 24
                                    radius: Theme.radiusSm
                                    color: slotRow.meta.isEmpty ? Theme.alpha(Theme.surfaceHighest, 0.38) : Theme.accentTint
                                    border.width: 1
                                    border.color: slotRow.meta.isEmpty ? Theme.alpha(Theme.borderSoft, 0.65) : Theme.accentBorder

                                    Text {
                                        anchors.centerIn: parent
                                        text: "Super + Alt + " + (slotRow.slotIdx + 1)
                                        font.family: Theme.fontMono
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                        color: slotRow.meta.isEmpty ? Theme.subtext : Theme.accent
                                    }
                                }

                                Rectangle {
                                    anchors.left: keyBadge.right
                                    anchors.leftMargin: 8
                                    anchors.right: clearBtn.left
                                    anchors.rightMargin: 6
                                    anchors.verticalCenter: parent.verticalCenter
                                    height: 26
                                    radius: Theme.radiusSm
                                    color: selMa.containsMouse ? Theme.bgHover : Theme.alpha(Theme.surfaceHigh, 0.42)
                                    border.width: slotRow.expanded ? 1 : 0
                                    border.color: Theme.accent

                                    Row {
                                        anchors.fill: parent
                                        anchors.leftMargin: 9
                                        anchors.rightMargin: 9
                                        spacing: 7

                                        Icon {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: slotRow.meta.icon
                                            size: 13
                                            color: slotRow.meta.isEmpty ? Theme.subtext : Theme.accent
                                        }

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: parent.width - 38
                                            text: slotRow.isDropTarget
                                                ? ("Drop to swap with #" + (slotRow.slotIdx + 1))
                                                : slotRow.meta.label
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fs(11)
                                            font.weight: (slotRow.meta.isEmpty && !slotRow.isDropTarget) ? Font.Normal : Font.DemiBold
                                            color: slotRow.isDropTarget ? Theme.accent : (slotRow.meta.isEmpty ? Theme.subtext : Theme.text)
                                            elide: Text.ElideRight
                                        }

                                        Icon {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: slotRow.expanded ? "󰅃" : "󰅀"
                                            size: 12
                                            color: Theme.subtext
                                        }
                                    }

                                    MouseArea {
                                        id: selMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        preventStealing: true
                                        cursorShape: root.dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor

                                        property real startX: 0
                                        property real startY: 0
                                        property bool held: false
                                        property bool startedDrag: false

                                        onPressed: (mouse) => {
                                            const p = selMa.mapToItem(root, mouse.x, mouse.y);
                                            startX = p.x;
                                            startY = p.y;
                                            held = true;
                                            startedDrag = false;
                                        }

                                        onPositionChanged: (mouse) => {
                                            if (!held)
                                                return;
                                            const p = selMa.mapToItem(root, mouse.x, mouse.y);
                                            if (!startedDrag && Math.hypot(p.x - startX, p.y - startY) >= 8) {
                                                startedDrag = true;
                                                root.beginDrag(slotRow.slotIdx, p.x, p.y);
                                            }
                                            if (startedDrag)
                                                root.updateDrag(p.x, p.y);
                                        }

                                        onReleased: {
                                            if (!held)
                                                return;
                                            held = false;
                                            if (startedDrag) {
                                                startedDrag = false;
                                                root.finishDrag();
                                            } else {
                                                if (slotRow.expanded) {
                                                    root.editingSlot = -1;
                                                    if (root.pendingAddSlot === slotRow.slotIdx)
                                                        root.pendingAddSlot = -1;
                                                } else {
                                                    root.editingSlot = slotRow.slotIdx;
                                                }
                                            }
                                        }

                                        onCanceled: {
                                            held = false;
                                            if (startedDrag) {
                                                startedDrag = false;
                                                root.cancelDrag();
                                            }
                                        }
                                    }
                                }

                                Rectangle {
                                    id: clearBtn
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 24
                                    height: 24
                                    radius: Theme.radiusPill
                                    opacity: clearMa.containsMouse ? 1.0 : (slotRow.rowHovered ? 0.85 : 0.45)
                                    color: clearMa.containsMouse ? Theme.alpha(Theme.error, 0.22) : "transparent"

                                    Behavior on opacity { Anim { type: Anim.FastEffects } }

                                    Icon {
                                        anchors.centerIn: parent
                                        text: "󰅖"
                                        size: 12
                                        color: clearMa.containsMouse ? Theme.error : Theme.subtext
                                    }

                                    MouseArea {
                                        id: clearMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (root.pendingAddSlot === slotRow.slotIdx)
                                                root.pendingAddSlot = -1;
                                            if (root.editingSlot === slotRow.slotIdx)
                                                root.editingSlot = -1;
                                            Prefs.clearDockSlot(slotRow.slotIdx);
                                        }
                                    }
                                }
                            }

                            Column {
                                visible: slotRow.expanded
                                width: parent.width
                                spacing: 7
                                leftPadding: 26
                                rightPadding: 4
                                bottomPadding: 4

                                Flow {
                                    width: parent.width - 30
                                    spacing: 6

                                    Repeater {
                                        model: root.appOptions

                                        Chip {
                                            required property var modelData
                                            icon: modelData.icon
                                            label: modelData.label
                                            active: slotRow.slotVal === modelData.id
                                            fontSize: 10
                                            iconSize: 11
                                            chipHeight: 24
                                            padX: 8
                                            onClicked: {
                                                Prefs.setDockSlot(slotRow.slotIdx, modelData.id);
                                                root.pendingAddSlot = -1;
                                                root.editingSlot = -1;
                                            }
                                        }
                                    }
                                }

                                Row {
                                    width: parent.width - 30
                                    spacing: 6

                                    Rectangle {
                                        width: parent.width - 74
                                        height: 28
                                        radius: Theme.radiusSm
                                        color: Theme.surfaceLow
                                        border.width: 1
                                        border.color: customSlotInput.activeFocus ? Theme.accent : Theme.borderSoft

                                        TextInput {
                                            id: customSlotInput
                                            anchors.fill: parent
                                            anchors.leftMargin: 8
                                            anchors.rightMargin: 8
                                            verticalAlignment: Text.AlignVCenter
                                            font.family: Theme.fontMono
                                            font.pixelSize: 11
                                            color: Theme.text
                                            clip: true
                                            text: slotRow.meta.isCustom ? slotRow.meta.customText : ""

                                            Text {
                                                visible: customSlotInput.text === ""
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "Custom: class | command (e.g. krita | krita)"
                                                font.family: Theme.fontMono
                                                font.pixelSize: 10
                                                color: Theme.subtext
                                                elide: Text.ElideRight
                                                width: parent.width
                                            }
                                        }
                                    }

                                    Chip {
                                        width: 68
                                        icon: "󰄬"
                                        label: "Set"
                                        active: customSlotInput.text.trim() !== ""
                                        fontSize: 10
                                        iconSize: 11
                                        chipHeight: 28
                                        padX: 8
                                        onClicked: {
                                            const raw = customSlotInput.text.trim();
                                            if (!raw)
                                                return;
                                            const val = raw.indexOf("custom:") === 0 ? raw : ("custom:" + raw);
                                            Prefs.setDockSlot(slotRow.slotIdx, val);
                                            root.pendingAddSlot = -1;
                                            root.editingSlot = -1;
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Floating drag ghost following cursor
    Rectangle {
        visible: root.dragging
        x: Math.max(4, Math.min(root.width - width - 4, Math.round(root.dragX - width / 2)))
        y: Math.max(24, Math.min(root.height - height - 4, Math.round(root.dragY - height / 2)))
        width: Math.min(280, Math.max(190, Math.round(root.width * 0.52)))
        height: 34
        radius: Theme.radiusSm
        color: Theme.alpha(Theme.surfaceContainer, 0.96)
        border.width: 2
        border.color: Theme.accent
        z: 100

        Row {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            spacing: 8

            Icon {
                anchors.verticalCenter: parent.verticalCenter
                text: "󰇜"
                size: 13
                color: Theme.accent
            }

            Icon {
                anchors.verticalCenter: parent.verticalCenter
                text: root.dragIcon
                size: 13
                color: Theme.accent
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(40, parent.width - 118)
                text: root.dragLabel
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fs(11)
                font.weight: Font.Bold
                color: Theme.text
                elide: Text.ElideRight
            }

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 62
                height: 20
                radius: Theme.radiusPill
                color: Theme.accent

                Text {
                    anchors.centerIn: parent
                    text: root.dragTargetIdx >= 0 ? ("→ Slot " + (root.dragTargetIdx + 1)) : ""
                    font.family: Theme.fontMono
                    font.pixelSize: 9
                    font.weight: Font.Bold
                    color: Theme.fgAccent
                }
            }
        }
    }
}
