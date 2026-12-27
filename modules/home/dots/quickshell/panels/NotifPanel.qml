import QtQuick
import ".."
import "../ui"
import "../services"

// Notification history & delivery mode popup ("Popups" | "Panel Only" | "DND")
// backed directly by native NotificationService.
// Features app grouping with smooth expand/collapse, rounded image thumbnails with app badges,
// universal 1-click Copy with 1.5s confirmation check, horizontal swipe-to-dismiss with
// neighbor follow, middle-click dismiss, and full keyboard navigation.
PopupSurface {
    id: root

    align: "right"
    panelWidth: 386
    panelHeight: 512
    layerNamespace: "arzon-qs-notif"
    handleEscapeInternally: true

    readonly property bool reducedMotion: Theme.animScale <= 0.001 || HardwareService.gameMode

    property int focusedIdx: 0
    property var expandedGroups: ({})   // { "<appName>": true }
    property int dragIndex: -1
    property real dragDistance: 0

    function isGroupExpanded(appName) {
        const key = String(appName || "System");
        return !!(root.expandedGroups && root.expandedGroups[key]);
    }

    function toggleGroupExpanded(appName) {
        const key = String(appName || "System");
        const next = {};
        for (const k in root.expandedGroups) {
            if (root.expandedGroups[k])
                next[k] = true;
        }
        if (next[key])
            delete next[key];
        else
            next[key] = true;
        root.expandedGroups = next;
    }

    function resetListDrag() {
        root.dragIndex = -1;
        root.dragDistance = 0;
    }

    Component.onCompleted: {
        if (root.open) {
            NotificationService.panelOpen = true;
            root.focusedIdx = 0;
        }
    }

    Component.onDestruction: {
        NotificationService.panelOpen = false;
        root.resetListDrag();
    }

    onOpenChanged: {
        NotificationService.panelOpen = root.open;
        root.resetListDrag();
        if (root.open) {
            root.focusedIdx = 0;
        } else {
            root.expandedGroups = ({});
        }
    }

    Connections {
        target: NotificationService
        function onHistoryChanged() {
            root.resetListDrag();
            const n = (NotificationService.groupedHistory || []).length;
            if (n <= 0)
                root.focusedIdx = 0;
            else if (root.focusedIdx >= n)
                root.focusedIdx = n - 1;
        }
    }

    onPopupKeyPressed: (ev) => {
        if (ev.key === Qt.Key_Escape) {
            root.closeRequested();
            ev.accepted = true;
            return;
        }
        const modes = ["popups", "panel", "dnd"];
        if (ev.key === Qt.Key_Tab || ev.key === Qt.Key_Right || ev.key === Qt.Key_L) {
            root.kbNavActive = true;
            const mi = modes.indexOf(Prefs.notifMode);
            NotificationService.setMode(modes[(mi + 1 + modes.length) % modes.length]);
            ev.accepted = true;
            return;
        }
        if (ev.key === Qt.Key_Backtab || ev.key === Qt.Key_Left || ev.key === Qt.Key_H) {
            root.kbNavActive = true;
            const mi = modes.indexOf(Prefs.notifMode);
            NotificationService.setMode(modes[(mi - 1 + modes.length) % modes.length]);
            ev.accepted = true;
            return;
        }
        const groups = NotificationService.groupedHistory || [];
        const n = groups.length;
        if (ev.key === Qt.Key_D && (ev.modifiers & Qt.ShiftModifier)) {
            root.kbNavActive = true;
            root.expandedGroups = ({});
            NotificationService.clearAll();
            root.focusedIdx = 0;
            ev.accepted = true;
            return;
        }
        if (n <= 0)
            return;
        if (ev.key === Qt.Key_Down || ev.key === Qt.Key_J) {
            root.kbNavActive = true;
            root.focusedIdx = (root.focusedIdx + 1) % n;
            notifList.positionViewAtIndex(root.focusedIdx, ListView.Contain);
            ev.accepted = true;
        } else if (ev.key === Qt.Key_Up || ev.key === Qt.Key_K) {
            root.kbNavActive = true;
            root.focusedIdx = (root.focusedIdx - 1 + n) % n;
            notifList.positionViewAtIndex(root.focusedIdx, ListView.Contain);
            ev.accepted = true;
        } else if (ev.key === Qt.Key_Delete || (ev.key === Qt.Key_D && !(ev.modifiers & Qt.ShiftModifier))) {
            root.kbNavActive = true;
            const idx = Math.max(0, Math.min(n - 1, root.focusedIdx));
            const grp = groups[idx];
            if (grp) {
                if (grp.count > 1)
                    NotificationService.removeGroup(grp.appName);
                else if (grp.items && grp.items.length > 0)
                    NotificationService.removeHistory(grp.items[0].uid);
            }
            const nextLen = (NotificationService.groupedHistory || []).length;
            root.focusedIdx = nextLen <= 0 ? 0 : Math.min(nextLen - 1, idx);
            ev.accepted = true;
        } else if (ev.key === Qt.Key_C) {
            root.kbNavActive = true;
            const idx = Math.max(0, Math.min(n - 1, root.focusedIdx));
            const grp = groups[idx];
            const first = (grp && grp.items && grp.items.length > 0) ? grp.items[0] : null;
            if (first) {
                const payload = (first.body && first.body !== "") ? first.body : (first.summary || "");
                NotificationService.copyText(payload, true);
            }
            ev.accepted = true;
        } else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter || ev.key === Qt.Key_Space) {
            root.kbNavActive = true;
            const idx = Math.max(0, Math.min(n - 1, root.focusedIdx));
            const grp = groups[idx];
            if (grp) {
                if (grp.count > 1) {
                    root.toggleGroupExpanded(grp.appName);
                } else if (grp.items && grp.items.length > 0) {
                    const target = grp.items[0];
                    if (target.otpCode && target.otpCode !== "")
                        NotificationService.copyOtp(target.uid, target.otpCode);
                    else if (target.actions && target.actions.length > 0)
                        NotificationService.invokeAction(target.uid, target.actions[0].id);
                    else
                        NotificationService.copyText((target.body && target.body !== "") ? target.body : (target.summary || ""), true);
                }
            }
            ev.accepted = true;
        }
    }

    Column {
        anchors.fill: parent
        spacing: 10

        // Header
        Item {
            width: parent.width
            height: 28

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Prefs.notifMode === "dnd" ? "󰂛" : (Prefs.notifMode === "panel" ? "󰂞" : "󰂚")
                    size: 16
                    color: Prefs.notifMode === "dnd" ? Theme.warning : (Prefs.notifMode === "panel" ? Theme.tertiary : Theme.accent)
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Notifications"
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.fs(15)
                    font.weight: Font.Bold
                    color: Theme.text
                }

                Rectangle {
                    visible: NotificationService.count > 0
                    anchors.verticalCenter: parent.verticalCenter
                    height: 18
                    width: totalCntTxt.implicitWidth + 10
                    radius: Theme.radiusPill
                    color: Theme.accentTint
                    border.width: 1
                    border.color: Theme.accentBorder

                    Text {
                        id: totalCntTxt
                        anchors.centerIn: parent
                        text: String(NotificationService.count)
                        font.family: Theme.fontMono
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        color: Theme.accent
                    }
                }
            }

            Chip {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                icon: "󰎟"
                label: "Clear"
                fontSize: 11
                chipHeight: 26
                padX: 8
                onClicked: {
                    root.expandedGroups = ({});
                    NotificationService.clearAll();
                }
            }
        }

        // Delivery mode segmented switcher: Popups | Panel Only | DND
        Tabs {
            width: parent.width
            height: 32
            currentId: Prefs.notifMode
            tabs: [
                { id: "popups", label: "Popups",     icon: "󰂚" },
                { id: "panel",  label: "Panel Only", icon: "󰂞" },
                { id: "dnd",    label: "DND",        icon: "󰂛" }
            ]
            onSelected: (mode) => NotificationService.setMode(mode)
        }

        // Mode explanation hint
        Text {
            width: parent.width
            text: Prefs.notifMode === "popups"
                ? "Swipe or middle-click to dismiss · Right-click a group to expand."
                : (Prefs.notifMode === "panel"
                    ? "On-screen banners hidden; alerts stay logged here."
                    : "Do Not Disturb active: banners and sounds muted.")
            font.family: Theme.fontSans
            font.pixelSize: Theme.fs(10)
            color: Theme.subtext
            elide: Text.ElideRight
        }

        // Empty state
        Card {
            visible: NotificationService.groupedHistory.length === 0
            width: parent.width
            height: parent.height - 96
            padX: 16
            padY: 20

            Column {
                anchors.centerIn: parent
                spacing: 8

                Icon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Prefs.notifMode === "dnd" ? "󰂛" : (Prefs.notifMode === "panel" ? "󰂞" : "󰂚")
                    size: 28
                    color: Theme.subtext
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Prefs.notifMode === "dnd" ? "Do Not Disturb enabled"
                        : (Prefs.notifMode === "panel" ? "Silent on screen · No pending alerts" : "All caught up")
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.fs(13)
                    font.weight: Font.DemiBold
                    color: Theme.text
                }
            }
        }

        // Grouped Notification History ListView
        ListView {
            id: notifList
            visible: NotificationService.groupedHistory.length > 0
            width: parent.width
            height: parent.height - 96
            clip: true
            spacing: 8
            boundsBehavior: Flickable.StopAtBounds
            model: NotificationService.groupedHistory

            delegate: Item {
                id: groupSlot
                required property var modelData
                required property int index

                readonly property bool isMulti: (modelData.count || 0) > 1
                readonly property bool isExpanded: groupSlot.isMulti && root.isGroupExpanded(modelData.appName)
                readonly property bool kbFocused: root.kbNavActive && index === root.focusedIdx
                readonly property var visibleItems: groupSlot.isExpanded
                    ? (modelData.items || [])
                    : (modelData.items || []).slice(0, 2)

                property bool dismissing: false
                property int dismissDir: 1

                readonly property int dragDiffIdx: root.dragIndex >= 0 ? Math.abs(root.dragIndex - groupSlot.index) : 99
                readonly property real swipeX: {
                    if (root.dragIndex < 0)
                        return 0;
                    if (dragDiffIdx === 0)
                        return root.dragDistance;
                    if (Math.abs(root.dragDistance) > groupDrag.dragConfirmThreshold)
                        return 0;
                    if (dragDiffIdx === 1)
                        return root.dragDistance * 0.25;
                    if (dragDiffIdx === 2)
                        return root.dragDistance * 0.10;
                    return 0;
                }

                width: ListView.view.width
                height: groupCard.implicitHeight

                function dismissGroupSmooth(dir) {
                    if (groupSlot.dismissing)
                        return;
                    groupSlot.dismissDir = (dir === -1) ? -1 : 1;
                    groupDrag.resetDrag();
                    if (root.dragIndex === groupSlot.index)
                        root.resetListDrag();
                    if (root.reducedMotion) {
                        if (groupSlot.isMulti)
                            NotificationService.removeGroup(groupSlot.modelData.appName);
                        else if (groupSlot.modelData.items && groupSlot.modelData.items.length > 0)
                            NotificationService.removeHistory(groupSlot.modelData.items[0].uid);
                        return;
                    }
                    groupSlot.dismissing = true;
                    groupDismissTimer.restart();
                }

                Component.onDestruction: {
                    groupDismissTimer.stop();
                    if (root.dragIndex === groupSlot.index)
                        root.resetListDrag();
                }

                Timer {
                    id: groupDismissTimer
                    interval: Math.max(20, Theme.durFastEffects + 10)
                    repeat: false
                    onTriggered: {
                        if (groupSlot.isMulti)
                            NotificationService.removeGroup(groupSlot.modelData.appName);
                        else if (groupSlot.modelData.items && groupSlot.modelData.items.length > 0)
                            NotificationService.removeHistory(groupSlot.modelData.items[0].uid);
                    }
                }

                // Stationary swipe & middle/right-click surface for the whole group/card
                DragManager {
                    id: groupDrag
                    anchors.fill: parent
                    z: 0
                    interactive: !groupSlot.isExpanded && !groupSlot.dismissing
                    automaticallyReset: false
                    dragConfirmThreshold: 70

                    onDraggingChanged: {
                        if (dragging) {
                            root.dragIndex = groupSlot.index;
                        } else if (root.dragIndex === groupSlot.index && !groupSlot.dismissing) {
                            root.resetListDrag();
                        }
                    }

                    onDragMoved: (dx) => {
                        root.dragIndex = groupSlot.index;
                        root.dragDistance = dx;
                    }

                    onDragReleased: (dx) => {
                        if (Math.abs(dx) > groupDrag.dragConfirmThreshold) {
                            groupSlot.dismissGroupSmooth(dx < 0 ? -1 : 1);
                        } else {
                            groupDrag.resetDrag();
                            root.resetListDrag();
                        }
                    }

                    onLeftClicked: {
                        if (groupSlot.isMulti && !groupSlot.isExpanded)
                            root.toggleGroupExpanded(groupSlot.modelData.appName);
                    }
                    onMiddleClicked: groupSlot.dismissGroupSmooth(1)
                    onRightClicked: {
                        if (groupSlot.isMulti)
                            root.toggleGroupExpanded(groupSlot.modelData.appName);
                    }
                }

                Card {
                    id: groupCard
                    z: 1
                    width: groupSlot.width
                    x: groupSlot.dismissing
                        ? (groupSlot.dismissDir * (groupSlot.width + 24))
                        : Math.round(groupSlot.swipeX)
                    opacity: groupSlot.dismissing
                        ? 0.0
                        : Math.max(0.25, 1.0 - (groupDrag.dragging ? Math.abs(groupSlot.swipeX) / Math.max(180, groupSlot.width) : 0.0))
                    padX: 11
                    padY: 9
                    border.width: groupSlot.kbFocused ? 2 : 1
                    border.color: groupSlot.kbFocused
                        ? Theme.accent
                        : (groupSlot.modelData.hasUrgent ? Theme.error : (groupDrag.dragging ? Theme.accentBorder : Theme.borderSoft))

                    Behavior on x {
                        enabled: !groupDrag.dragging && !root.reducedMotion
                        Anim { type: groupSlot.dismissing ? Anim.FastEffects : Anim.FastSpatial }
                    }
                    Behavior on opacity {
                        enabled: !groupDrag.dragging && !root.reducedMotion
                        Anim { type: Anim.FastEffects }
                    }

                    Column {
                        width: parent.width
                        spacing: 7

                        // === Group Header ===
                        Item {
                            width: parent.width
                            height: 22

                            // Header click target when group is expanded (when collapsed, groupDrag handles click & swipe)
                            MouseArea {
                                anchors.fill: parent
                                enabled: groupSlot.isExpanded
                                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                                cursorShape: groupSlot.isExpanded ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: (mouse) => {
                                    if (mouse.button === Qt.MiddleButton) {
                                        groupSlot.dismissGroupSmooth(1);
                                    } else if (groupSlot.isMulti && (mouse.button === Qt.LeftButton || mouse.button === Qt.RightButton)) {
                                        root.toggleGroupExpanded(groupSlot.modelData.appName);
                                    }
                                }
                            }

                            Row {
                                anchors.left: parent.left
                                anchors.right: headerRightRow.left
                                anchors.rightMargin: 6
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 6

                                Image {
                                    id: grpAppImg
                                    visible: !!groupSlot.modelData.appIcon && groupSlot.modelData.appIcon !== "" && status === Image.Ready
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 15
                                    height: 15
                                    source: groupSlot.modelData.appIcon || ""
                                    sourceSize.width: 30
                                    sourceSize.height: 30
                                    asynchronous: true
                                    cache: false
                                    smooth: true
                                }

                                Icon {
                                    visible: !grpAppImg.visible
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: groupSlot.modelData.hasUrgent ? "󰀦" : "󰂚"
                                    size: 13
                                    color: groupSlot.modelData.hasUrgent ? Theme.error : Theme.accent
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: groupSlot.modelData.appName || "System"
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.fs(11)
                                    font.weight: Font.Bold
                                    color: groupSlot.modelData.hasUrgent ? Theme.error : Theme.accent
                                    elide: Text.ElideRight
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "· " + NotificationService.formatAge(groupSlot.modelData.latestTime)
                                    font.family: Theme.fontMono
                                    font.pixelSize: Theme.fs(9)
                                    color: Theme.inkFaint
                                }
                            }

                            Row {
                                id: headerRightRow
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 5
                                z: 2

                                // Multi-notification expand/collapse pill with N counter & rotating chevron
                                Rectangle {
                                    visible: groupSlot.isMulti
                                    anchors.verticalCenter: parent.verticalCenter
                                    height: 20
                                    width: expandRow.implicitWidth + 12
                                    radius: Theme.radiusPill
                                    color: groupSlot.isExpanded ? Theme.accent : Theme.accentTint
                                    border.width: 1
                                    border.color: Theme.accentBorder
                                    clip: true

                                    Behavior on color { ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast } }

                                    StateLayer {
                                        id: expandStateLayer
                                        anchors.fill: parent
                                        radius: parent.radius
                                        tint: groupSlot.isExpanded ? Theme.fgAccent : Theme.accent
                                        hovered: expandMa.containsMouse
                                        pressed: expandMa.pressed
                                    }

                                    MouseArea {
                                        id: expandMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onPressed: (mouse) => expandStateLayer.triggerRipple(mouse.x, mouse.y)
                                        onClicked: root.toggleGroupExpanded(groupSlot.modelData.appName)
                                    }

                                    Row {
                                        id: expandRow
                                        anchors.centerIn: parent
                                        spacing: 3

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: String(groupSlot.modelData.count || 0)
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                            font.weight: Font.Bold
                                            color: groupSlot.isExpanded ? Theme.fgAccent : Theme.accent
                                        }

                                        Icon {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "󰅀"
                                            size: 12
                                            color: groupSlot.isExpanded ? Theme.fgAccent : Theme.accent
                                            rotation: groupSlot.isExpanded ? 180 : 0

                                            Behavior on rotation {
                                                enabled: !root.reducedMotion
                                                Anim { type: Anim.FastEffects }
                                            }
                                        }
                                    }
                                }

                                // Dismiss single notification or entire group
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 20
                                    height: 20
                                    radius: 10
                                    color: grpCloseMa.containsMouse ? Theme.alpha(Theme.error, 0.22) : Theme.alpha(Theme.surfaceHighest, 0.45)

                                    Behavior on color { ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast } }

                                    Icon {
                                        anchors.centerIn: parent
                                        text: "󰅖"
                                        size: 11
                                        color: grpCloseMa.containsMouse ? Theme.error : Theme.subtext
                                    }

                                    MouseArea {
                                        id: grpCloseMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: groupSlot.dismissGroupSmooth(1)
                                    }
                                }
                            }
                        }

                        // === Notification Items inside this App Group ===
                        Column {
                            width: parent.width
                            spacing: groupSlot.isExpanded ? 8 : 5

                            Repeater {
                                model: groupSlot.visibleItems

                                Item {
                                    id: itemSlot
                                    required property var modelData
                                    required property int index

                                    readonly property bool compactPreview: groupSlot.isMulti && !groupSlot.isExpanded
                                    readonly property bool hasImage: !!modelData.image && modelData.image !== ""
                                    readonly property string copyPayload: {
                                        const b = String(modelData.body || "").trim();
                                        if (b !== "") return b;
                                        const s = String(modelData.summary || "").trim();
                                        if (s !== "") return s;
                                        return String(modelData.appName || groupSlot.modelData.appName || "").trim();
                                    }

                                    property bool copiedFeedback: false
                                    property bool itemDismissing: false
                                    property int itemDismissDir: 1

                                    width: parent.width
                                    height: itemCard.height
                                    opacity: itemSlot.itemDismissing
                                        ? 0.0
                                        : (itemSlot.compactPreview && itemSlot.index === 1 ? 0.55 : 1.0)

                                    function dismissItemSmooth(dir) {
                                        if (itemSlot.itemDismissing)
                                            return;
                                        itemSlot.itemDismissDir = (dir === -1) ? -1 : 1;
                                        itemDrag.resetDrag();
                                        if (root.reducedMotion) {
                                            NotificationService.removeHistory(itemSlot.modelData.uid);
                                            return;
                                        }
                                        itemSlot.itemDismissing = true;
                                        itemDismissTimer.restart();
                                    }

                                    Connections {
                                        target: root
                                        function onOpenChanged() {
                                            if (!root.open) {
                                                copyTimer.stop();
                                                itemSlot.copiedFeedback = false;
                                            }
                                        }
                                    }

                                    Component.onDestruction: {
                                        copyTimer.stop();
                                        itemDismissTimer.stop();
                                    }

                                    Timer {
                                        id: copyTimer
                                        interval: 1500
                                        repeat: false
                                        onTriggered: itemSlot.copiedFeedback = false
                                    }

                                    Timer {
                                        id: itemDismissTimer
                                        interval: Math.max(20, Theme.durFastEffects + 10)
                                        repeat: false
                                        onTriggered: NotificationService.removeHistory(itemSlot.modelData.uid)
                                    }

                                    // Per-item swipe & middle-click when group is expanded
                                    DragManager {
                                        id: itemDrag
                                        anchors.fill: parent
                                        z: 0
                                        visible: groupSlot.isExpanded
                                        interactive: groupSlot.isExpanded && !itemSlot.itemDismissing
                                        automaticallyReset: false
                                        dragConfirmThreshold: 70

                                        onDragReleased: (dx) => {
                                            if (Math.abs(dx) > itemDrag.dragConfirmThreshold) {
                                                itemSlot.dismissItemSmooth(dx < 0 ? -1 : 1);
                                            } else {
                                                itemDrag.resetDrag();
                                            }
                                        }
                                        onMiddleClicked: itemSlot.dismissItemSmooth(1)
                                        onRightClicked: root.toggleGroupExpanded(groupSlot.modelData.appName)
                                    }

                                    Rectangle {
                                        id: itemCard
                                        z: 1
                                        readonly property int pad: groupSlot.isExpanded ? 8 : 0
                                        width: parent.width
                                        height: itemCol.implicitHeight + pad * 2
                                        x: itemSlot.itemDismissing
                                            ? (itemSlot.itemDismissDir * (itemSlot.width + 24))
                                            : (itemDrag.dragging ? Math.round(itemDrag.dragDiffX) : 0)
                                        radius: groupSlot.isExpanded ? Theme.radiusSm : 0
                                        color: groupSlot.isExpanded ? Theme.alpha(Theme.surfaceLow, 0.62) : "transparent"
                                        border.width: groupSlot.isExpanded ? 1 : 0
                                        border.color: Theme.alpha(Theme.borderSoft, 0.72)

                                        Behavior on x {
                                            enabled: !itemDrag.dragging && !root.reducedMotion
                                            Anim { type: itemSlot.itemDismissing ? Anim.FastEffects : Anim.FastSpatial }
                                        }

                                        Column {
                                            id: itemCol
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            anchors.margins: itemCard.pad
                                            spacing: itemSlot.compactPreview ? 2 : 6

                                        // Content row: optional RoundedArt thumbnail + corner app badge | summary + body
                                        Row {
                                            width: parent.width
                                            spacing: (itemSlot.hasImage && (!itemSlot.compactPreview || itemSlot.index === 0)) ? 10 : 0

                                            Item {
                                                visible: itemSlot.hasImage && (!itemSlot.compactPreview || itemSlot.index === 0)
                                                width: itemSlot.compactPreview ? 48 : 60
                                                height: itemSlot.compactPreview ? 38 : 46
                                                anchors.top: parent.top

                                                RoundedArt {
                                                    anchors.fill: parent
                                                    source: itemSlot.modelData.image || ""
                                                    cacheImage: false
                                                    radius: Theme.radiusSm
                                                    maxSourceWidth: 160
                                                    maxSourceHeight: 120
                                                    fallbackIcon: "󰋩"
                                                    iconSize: 16
                                                }

                                                MouseArea {
                                                    anchors.fill: parent
                                                    enabled: !itemSlot.compactPreview && itemSlot.modelData.actions && itemSlot.modelData.actions.length > 0
                                                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                                    onClicked: {
                                                        if (itemSlot.modelData.actions && itemSlot.modelData.actions.length > 0)
                                                            NotificationService.invokeAction(itemSlot.modelData.uid, itemSlot.modelData.actions[0].id);
                                                    }
                                                }

                                                Rectangle {
                                                    visible: Prefs.notifCornerBadge && !!itemSlot.modelData.appIcon && itemSlot.modelData.appIcon !== "" && itemCornerImg.status === Image.Ready
                                                    anchors.right: parent.right
                                                    anchors.bottom: parent.bottom
                                                    anchors.rightMargin: -2
                                                    anchors.bottomMargin: -2
                                                    width: 18
                                                    height: 18
                                                    radius: 9
                                                    color: Theme.surfaceContainer
                                                    border.width: 1
                                                    border.color: Theme.borderSoft

                                                    Image {
                                                        id: itemCornerImg
                                                        anchors.centerIn: parent
                                                        width: 12
                                                        height: 12
                                                        source: Prefs.notifCornerBadge ? (itemSlot.modelData.appIcon || "") : ""
                                                        sourceSize.width: 24
                                                        sourceSize.height: 24
                                                        asynchronous: true
                                                        cache: false
                                                        smooth: true
                                                    }
                                                }
                                            }

                                            Column {
                                                readonly property int thumbSpace: (itemSlot.hasImage && (!itemSlot.compactPreview || itemSlot.index === 0))
                                                    ? (itemSlot.compactPreview ? 58 : 70) : 0
                                                width: Math.max(80, parent.width - thumbSpace)
                                                spacing: 2

                                                // Expanded per-item summary + age + individual remove button
                                                Item {
                                                    visible: (!!itemSlot.modelData.summary && itemSlot.modelData.summary !== "") || groupSlot.isExpanded
                                                    width: parent.width
                                                    height: Math.max(summaryTxt.implicitHeight, groupSlot.isExpanded ? 16 : 0)

                                                    Text {
                                                        id: summaryTxt
                                                        anchors.left: parent.left
                                                        anchors.right: groupSlot.isExpanded ? itemMetaRow.left : parent.right
                                                        anchors.rightMargin: groupSlot.isExpanded ? 6 : 0
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        text: itemSlot.modelData.summary || ""
                                                        font.family: Theme.fontSans
                                                        font.pixelSize: Theme.fs(12)
                                                        font.weight: Font.Bold
                                                        color: Theme.text
                                                        wrapMode: Text.WordWrap
                                                        maximumLineCount: itemSlot.compactPreview ? 1 : 2
                                                        elide: Text.ElideRight
                                                    }

                                                    Row {
                                                        id: itemMetaRow
                                                        visible: groupSlot.isExpanded
                                                        anchors.right: parent.right
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        spacing: 5

                                                        Text {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            text: NotificationService.formatAge(itemSlot.modelData.ts)
                                                            font.family: Theme.fontMono
                                                            font.pixelSize: Theme.fs(9)
                                                            color: Theme.inkFaint
                                                        }

                                                        Icon {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            text: "󰅖"
                                                            size: 11
                                                            color: itemRmMa.containsMouse ? Theme.error : Theme.subtext

                                                            MouseArea {
                                                                id: itemRmMa
                                                                anchors.fill: parent
                                                                hoverEnabled: true
                                                                cursorShape: Qt.PointingHandCursor
                                                                onClicked: itemSlot.dismissItemSmooth(1)
                                                            }
                                                        }
                                                    }
                                                }

                                                Text {
                                                    visible: !!itemSlot.modelData.body && itemSlot.modelData.body !== ""
                                                    width: parent.width
                                                    text: itemSlot.modelData.body || ""
                                                    font.family: Theme.fontSans
                                                    font.pixelSize: Theme.fs(11)
                                                    color: Theme.inkMuted
                                                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                                                    maximumLineCount: itemSlot.compactPreview ? 1 : 3
                                                    elide: Text.ElideRight
                                                }
                                            }
                                        }

                                            // Action chips (Copy OTP + App Actions + Universal 1-click Copy)
                                            Flow {
                                                visible: !itemSlot.compactPreview && (
                                                    (itemSlot.modelData.otpCode && itemSlot.modelData.otpCode !== "")
                                                    || (itemSlot.modelData.actions && itemSlot.modelData.actions.length > 0)
                                                    || (itemSlot.copyPayload !== "")
                                                )
                                                width: parent.width
                                                topPadding: 2
                                                spacing: 6

                                                Chip {
                                                    visible: !!itemSlot.modelData.otpCode && itemSlot.modelData.otpCode !== ""
                                                    icon: "󰆏"
                                                    label: "Copy " + (itemSlot.modelData.otpCode || "")
                                                    active: true
                                                    chipHeight: 24
                                                    fontSize: 10
                                                    padX: 8
                                                    onClicked: NotificationService.copyOtp(itemSlot.modelData.uid, itemSlot.modelData.otpCode)
                                                }

                                                Repeater {
                                                    model: itemSlot.modelData.actions || []

                                                    Chip {
                                                        required property var modelData
                                                        icon: modelData.icon || ""
                                                        label: modelData.text
                                                        active: !!modelData.active
                                                        chipHeight: 24
                                                        fontSize: 10
                                                        padX: 8
                                                        onClicked: NotificationService.invokeAction(itemSlot.modelData.uid, modelData.id)
                                                    }
                                                }

                                                Chip {
                                                    visible: itemSlot.copyPayload !== ""
                                                    icon: itemSlot.copiedFeedback ? "󰄬" : "󰆏"
                                                    label: itemSlot.copiedFeedback ? "Copied" : "Copy"
                                                    active: itemSlot.copiedFeedback
                                                    chipHeight: 24
                                                    fontSize: 10
                                                    padX: 8
                                                    onClicked: {
                                                        if (NotificationService.copyText(itemSlot.copyPayload, false)) {
                                                            itemSlot.copiedFeedback = true;
                                                            copyTimer.restart();
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Subtle "+N more" indicator when collapsed with 3+ items
                            Text {
                                visible: groupSlot.isMulti && !groupSlot.isExpanded && (groupSlot.modelData.count || 0) > 2
                                width: parent.width
                                text: "+" + ((groupSlot.modelData.count || 0) - 2) + " more · click to expand"
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.fs(9)
                                font.weight: Font.Medium
                                color: Theme.inkFaint
                            }
                        }
                    }
                }
            }
        }
    }
}
