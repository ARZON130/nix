import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import ".."
import "../ui"
import "../services"

// Workspace Overview (Workspaces 1-10 + Scratchpads):
// - Safe live window previews via Wayland `ToplevelManager` + `ScreencopyView` (zero Hyprland
//   j/clients IPC calls, preventing Qt 6.11.3 SIGSEGV) paired 1-to-1 with `HyprService.clients`,
//   with rich styled card fallback when a preview frame is unavailable.
// - Proportional monitor geometry with 2px inner inset so adjacent tiled windows never overlap hitboxes.
// - Hover status readout showing full App — Window Title, plus exact per-window mouse drag-and-drop
//   across Workspaces 1-10 and Scratchpads (click focuses, middle-click closes).
PanelWindow {
    id: root

    property bool open: false
    signal closeRequested()

    property bool _shown: false
    property bool _revealed: false
    readonly property bool reducedMotion: Theme.animScale <= 0.001 || HardwareService.gameMode

    // Hovered window full identity for crisp status readout
    property string hoveredApp: ""
    property string hoveredTitle: ""

    // Mouse drag-and-drop state (overviewFrame coordinates)
    property bool draggingWin: false
    property string dragAddr: ""
    property int dragSourceWs: 0
    property bool dragFromSpecial: false
    property string dragClass: ""
    property string dragTitle: ""
    property string dragIcon: ""
    readonly property var dragWlHandle: root.draggingWin ? root.waylandHandleFor(root.dragAddr) : null
    property int dragGhostW: 176
    property int dragGhostH: 96
    property real dragOverlayX: 0
    property real dragOverlayY: 0
    // 1..10 = workspace target, -1 = scratchpads target, 0 = none
    property int dragHoverTarget: 0

    function clearDragState() {
        root.draggingWin = false;
        root.dragAddr = "";
        root.dragSourceWs = 0;
        root.dragFromSpecial = false;
        root.dragClass = "";
        root.dragTitle = "";
        root.dragIcon = "";
        root.dragHoverTarget = 0;
    }

    function setHoverInfo(appName, winTitle) {
        root.hoveredApp = appName || "";
        root.hoveredTitle = winTitle || "";
    }

    function clearHoverInfo(winTitle) {
        if (!winTitle || root.hoveredTitle === winTitle) {
            root.hoveredApp = "";
            root.hoveredTitle = "";
        }
    }

    function _syncOpenState() {
        if (root.open) {
            // Mutual exclusion: ensure Hyprspace is closed before showing Quickshell overview
            if (HyprService.hyprspaceOpen || HyprService.hyprspaceLoaded)
                HyprService.closeHyprspace();
            closeTimer.stop();
            root.clearDragState();
            root.hoveredApp = "";
            root.hoveredTitle = "";
            HyprService.refreshClients();
            if (Prefs.animSpeed === "off") {
                openTimer.stop();
                root._shown = true;
                root._revealed = true;
            } else if (!root._shown) {
                root._revealed = false;
                root._shown = true;
                Qt.callLater(function() {
                    if (root.open && root._shown)
                        openTimer.restart();
                });
            } else {
                root._revealed = true;
            }
        } else {
            openTimer.stop();
            root.clearDragState();
            root.hoveredApp = "";
            root.hoveredTitle = "";
            root._revealed = false;
            if (root._shown) {
                if (Prefs.animSpeed === "off")
                    root._shown = false;
                else {
                    closeTimer.interval = Math.max(25, Theme.animExit + 30);
                    closeTimer.restart();
                }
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
        postDropRefresh.stop();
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
        interval: Math.max(25, Theme.animExit + 30)
        repeat: false
        onTriggered: {
            if (!root.open)
                root._shown = false;
        }
    }

    Timer {
        id: postDropRefresh
        interval: 110
        repeat: false
        onTriggered: HyprService.refreshClients()
    }

    visible: root._shown
    color: "transparent"

    WlrLayershell.namespace: "arzon-qs-overview"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    exclusiveZone: 0

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    margins {
        top: 0
        bottom: 0
        left: 0
        right: 0
    }

    readonly property var targetScreenObj: {
        const list = Quickshell.screens || [];
        const focused = HyprService.focusedMonitorName;
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].name === focused)
                return list[i];
        }
        return list.length > 0 ? list[0] : null;
    }
    readonly property int screenW: (root.targetScreenObj && root.targetScreenObj.width > 0)
        ? Math.round(root.targetScreenObj.width) : 1920
    readonly property int screenH: (root.targetScreenObj && root.targetScreenObj.height > 0)
        ? Math.round(root.targetScreenObj.height) : 1080
    readonly property int frameW: Math.min(1160, Math.max(760, root.screenW - 64))
    readonly property int cardW: Math.floor((root.frameW - 32 - 40) / 5)
    readonly property int previewW: Math.max(88, root.cardW - 12)
    readonly property int previewH: Math.max(80, Math.min(132, Math.round(root.previewW * root.screenH / Math.max(1, root.screenW))))
    readonly property int cardH: 28 + root.previewH + 6
    readonly property int frameH: Math.min(root.screenH - 64, 16 + 30 + 12 + (root.cardH * 2 + 10) + 12 + 118 + 16)

    Binding {
        target: root
        property: "screen"
        value: root.targetScreenObj
        when: root.targetScreenObj !== null
    }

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
        onActivated: {
            if (root.draggingWin)
                root.clearDragState();
            else
                root.closeRequested();
        }
    }

    readonly property var scratchpadWindows: root._shown ? HyprService.specialClients() : []

    // Safe 1-to-1 Wayland foreign-toplevel matching (pure zwlr_foreign_toplevel_management_v1,
    // completely decoupled from Hyprland's crashing IPC toplevel cache; evaluated only while open).
    readonly property var waylandHandleMap: {
        if (!root._shown)
            return ({});
        void HyprService._fsRev;
        const clients = HyprService.clients || [];
        const wlList = (ToplevelManager.toplevels && ToplevelManager.toplevels.values)
            ? ToplevelManager.toplevels.values : [];
        if (clients.length === 0 || wlList.length === 0)
            return ({});

        const map = ({});
        const used = ({});

        function norm(s) {
            return String(s || "").trim().toLowerCase();
        }

        // Pass 1: exact (appId/class + title) match so multiple terminals distinguish accurately
        for (let i = 0; i < clients.length; i++) {
            const c = clients[i];
            if (!c) continue;
            const addr = HyprService.normalizeAddress(c.address);
            if (!addr || map[addr]) continue;
            const cCls = norm(c.class || c.initialClass);
            const cTitle = String(c.title || "").trim();
            for (let j = 0; j < wlList.length; j++) {
                if (used[j]) continue;
                const tl = wlList[j];
                if (!tl) continue;
                if (norm(tl.appId) === cCls && String(tl.title || "").trim() === cTitle) {
                    map[addr] = tl;
                    used[j] = true;
                    break;
                }
            }
        }

        // Pass 2: exact title match (handles XWayland / minor appId variance)
        for (let i2 = 0; i2 < clients.length; i2++) {
            const c2 = clients[i2];
            if (!c2) continue;
            const addr2 = HyprService.normalizeAddress(c2.address);
            if (!addr2 || map[addr2]) continue;
            const cTitle2 = String(c2.title || "").trim();
            if (!cTitle2) continue;
            for (let j2 = 0; j2 < wlList.length; j2++) {
                if (used[j2]) continue;
                const tl2 = wlList[j2];
                if (!tl2) continue;
                if (String(tl2.title || "").trim() === cTitle2) {
                    map[addr2] = tl2;
                    used[j2] = true;
                    break;
                }
            }
        }

        // Pass 3: class / appId fallback for remaining unmatched windows
        for (let i3 = 0; i3 < clients.length; i3++) {
            const c3 = clients[i3];
            if (!c3) continue;
            const addr3 = HyprService.normalizeAddress(c3.address);
            if (!addr3 || map[addr3]) continue;
            const cCls3 = norm(c3.class || c3.initialClass);
            if (!cCls3) continue;
            for (let j3 = 0; j3 < wlList.length; j3++) {
                if (used[j3]) continue;
                const tl3 = wlList[j3];
                if (!tl3) continue;
                if (norm(tl3.appId) === cCls3) {
                    map[addr3] = tl3;
                    used[j3] = true;
                    break;
                }
            }
        }

        return map;
    }

    function waylandHandleFor(addr) {
        const key = HyprService.normalizeAddress(addr);
        if (!key)
            return null;
        return root.waylandHandleMap[key] || null;
    }

    function resolveIconForClass(cls) {
        const key = String(cls || "").trim();
        if (!key)
            return "";
        const entry = DesktopEntries.heuristicLookup(key);
        if (entry && entry.icon)
            return Quickshell.iconPath(entry.icon, true);
        return "";
    }

    // Lookup monitor origin & logical dimensions for proportional window placement
    function monitorBoundsFor(monId) {
        const mons = HyprService.monitors || [];
        for (let i = 0; i < mons.length; i++) {
            const m = mons[i];
            if (!m)
                continue;
            const ipc = m.lastIpcObject || {};
            const id = (typeof m.id === "number") ? m.id : (typeof ipc.id === "number" ? ipc.id : -1);
            if (id === monId) {
                const scale = (typeof m.scale === "number" && m.scale > 0) ? m.scale : 1.0;
                const w = (typeof m.width === "number" && m.width > 0) ? Math.round(m.width / scale) : 1920;
                const h = (typeof m.height === "number" && m.height > 0) ? Math.round(m.height / scale) : 1080;
                const x = (typeof m.x === "number") ? m.x : (typeof ipc.x === "number" ? ipc.x : 0);
                const y = (typeof m.y === "number") ? m.y : (typeof ipc.y === "number" ? ipc.y : 0);
                return { x: x, y: y, w: Math.max(320, w), h: Math.max(240, h) };
            }
        }
        return { x: 0, y: 0, w: Math.max(800, root.screenW), h: 1080 };
    }

    // Hit-test cursor point in overviewFrame space against workspace cards 1..10 & scratchpads zone
    function hitTestTarget(fx, fy) {
        for (let i = 0; i < wsRepeater.count; i++) {
            const card = wsRepeater.itemAt(i);
            if (!card)
                continue;
            const p = overviewFrame.mapToItem(card, fx, fy);
            if (p.x >= 0 && p.x <= card.width && p.y >= 0 && p.y <= card.height)
                return i + 1;
        }
        const sp = overviewFrame.mapToItem(scratchpadCard, fx, fy);
        if (sp.x >= 0 && sp.x <= scratchpadCard.width && sp.y >= 0 && sp.y <= scratchpadCard.height)
            return -1;
        return 0;
    }

    function updateDragPosition(fx, fy) {
        root.dragOverlayX = fx;
        root.dragOverlayY = fy;
        root.dragHoverTarget = root.hitTestTarget(fx, fy);
    }

    function commitDrop() {
        const addr = HyprService.normalizeAddress(root.dragAddr);
        const target = root.dragHoverTarget;
        const srcWs = root.dragSourceWs;
        const fromSp = root.dragFromSpecial;
        root.clearDragState();

        if (!addr || target === 0)
            return;

        if (target >= 1 && target <= 10) {
            if (fromSp || target !== srcWs) {
                HyprService.dispatch("movetoworkspacesilent " + target + ",address:" + addr);
                HyprService.refreshClients();
                postDropRefresh.restart();
            }
            return;
        }

        if (target === -1 && !fromSp) {
            HyprService.dispatch("movetoworkspacesilent special:term,address:" + addr);
            HyprService.refreshClients();
            postDropRefresh.restart();
        }
    }

    // Compute clean, non-overlapping miniature rectangles for a workspace's windows.
    // Preserves real proportional Hyprland geometry whenever windows do not bury each other,
    // and automatically upgrades stacked/floating/overlapping windows into a clean tiled mini-grid.
    function layoutWindowsFor(wins, areaW, areaH) {
        const list = Array.isArray(wins) ? wins : [];
        const n = list.length;
        const wTotal = Math.max(40, Math.round(areaW));
        const hTotal = Math.max(32, Math.round(areaH));
        if (n === 0)
            return [];

        const gap = 3;
        const prop = [];
        for (let i = 0; i < n; i++) {
            const m = list[i];
            const mb = root.monitorBoundsFor(m && typeof m.monitor === "number" ? m.monitor : 0);
            const rx = (m && Array.isArray(m.at) && m.at.length >= 2)
                ? Math.max(0.0, Math.min(0.95, (m.at[0] - mb.x) / mb.w)) : 0.0;
            const ry = (m && Array.isArray(m.at) && m.at.length >= 2)
                ? Math.max(0.0, Math.min(0.95, (m.at[1] - mb.y) / mb.h)) : 0.0;
            const rw = (m && Array.isArray(m.size) && m.size.length >= 2 && m.size[0] > 0)
                ? Math.max(0.14, Math.min(1.0, m.size[0] / mb.w)) : 1.0;
            const rh = (m && Array.isArray(m.size) && m.size.length >= 2 && m.size[1] > 0)
                ? Math.max(0.18, Math.min(1.0, m.size[1] / mb.h)) : 1.0;

            const cw = Math.max(30, Math.min(wTotal - gap * 2, Math.round(rw * wTotal) - gap * 2));
            const ch = Math.max(24, Math.min(hTotal - gap * 2, Math.round(rh * hTotal) - gap * 2));
            const cx = Math.max(gap, Math.min(Math.max(gap, wTotal - cw - gap), Math.round(rx * wTotal) + gap));
            const cy = Math.max(gap, Math.min(Math.max(gap, hTotal - ch - gap), Math.round(ry * hTotal) + gap));
            prop.push({ x: cx, y: cy, w: cw, h: ch });
        }

        if (n === 1)
            return prop;

        let hasOverlap = false;
        for (let a = 0; a < n && !hasOverlap; a++) {
            for (let b = a + 1; b < n; b++) {
                const A = prop[a];
                const B = prop[b];
                const ix = Math.max(0, Math.min(A.x + A.w, B.x + B.w) - Math.max(A.x, B.x));
                const iy = Math.max(0, Math.min(A.y + A.h, B.y + B.h) - Math.max(A.y, B.y));
                const inter = ix * iy;
                const minArea = Math.max(1, Math.min(A.w * A.h, B.w * B.h));
                if (inter / minArea > 0.22) {
                    hasOverlap = true;
                    break;
                }
            }
        }

        if (!hasOverlap)
            return prop;

        // Clean non-overlapping grid fallback when stacked / monocle / floating windows overlap
        const cols = n <= 2 ? 2 : (n <= 4 ? 2 : 3);
        const rows = Math.ceil(n / cols);
        const g = 4;
        const out = [];
        for (let idx = 0; idx < n; idx++) {
            const r = Math.floor(idx / cols);
            const c = idx % cols;
            const rowCount = (r === rows - 1) ? (n - r * cols) : cols;
            const cellW = Math.max(28, Math.floor((wTotal - g * (rowCount + 1)) / Math.max(1, rowCount)));
            const cellH = Math.max(24, Math.floor((hTotal - g * (rows + 1)) / Math.max(1, rows)));
            out.push({
                x: g + c * (cellW + g),
                y: g + r * (cellH + g),
                w: cellW,
                h: cellH
            });
        }
        return out;
    }

    // Soft dimmed backdrop scrim behind the centered Overview panel
    Rectangle {
        id: backdropScrim
        anchors.fill: parent
        color: Theme.alpha(Theme.scrim, root._revealed ? 0.56 : 0.0)
        z: 0

        Behavior on color {
            enabled: !root.reducedMotion
            ColorAnimation { duration: root._revealed ? Theme.durFastEffects : Theme.animExit; easing.type: Easing.OutCubic }
        }

        MouseArea {
            anchors.fill: parent
            enabled: root.open && !root.draggingWin
            onClicked: root.closeRequested()
        }
    }

    Rectangle {
        id: overviewFrame
        x: Math.round((parent.width - width) / 2)
        y: Math.round((parent.height - height) / 2) + (root._revealed ? 0 : 12)
        width: root.frameW
        height: root.frameH
        radius: Theme.radius + 8
        color: Theme.alpha(Theme.mix(Theme.surfaceContainer, Theme.surfaceLow, 0.22), 0.95)
        border.width: 1
        border.color: Theme.pillBorder
        clip: true
        opacity: root._revealed ? 1.0 : 0.0
        scale: root._revealed ? 1.0 : 0.95
        transformOrigin: Item.Center
        z: 1

        Behavior on y {
            enabled: !root.reducedMotion
            Anim { type: root._revealed ? Anim.SpatialSpring : Anim.FastEffects; duration: root._revealed ? Theme.durSpatialSpring : Theme.animExit }
        }
        Behavior on opacity {
            enabled: !root.reducedMotion
            Anim { type: Anim.FastEffects; duration: root._revealed ? Theme.durFastEffects : Theme.animExit }
        }
        Behavior on scale {
            enabled: !root.reducedMotion
            Anim { type: root._revealed ? Anim.PopIn : Anim.FastEffects; duration: root._revealed ? Theme.durPopIn : Theme.animExit }
        }

        Column {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12

            // Header with live hovered window identity & never-clipped Close chip
            RowLayout {
                width: parent.width
                height: 30
                spacing: 8

                Icon {
                    Layout.alignment: Qt.AlignVCenter
                    text: "󰕰"
                    size: 16
                    color: Theme.accent
                }

                Text {
                    Layout.alignment: Qt.AlignVCenter
                    text: "Workspace Overview"
                    font.family: Theme.fontFamily
                    font.pixelSize: 15
                    font.weight: Font.Bold
                    color: Theme.text
                }

                // Dynamic hover / drag status readout showing exact window App — Full Title
                Rectangle {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.fillWidth: true
                    height: 24
                    radius: Theme.radiusPill
                    color: (root.draggingWin || root.hoveredTitle !== "")
                        ? Theme.alpha(Theme.surfaceLow, 0.90)
                        : "transparent"
                    border.width: (root.draggingWin || root.hoveredTitle !== "") ? 1 : 0
                    border.color: root.draggingWin ? Theme.accent : Theme.borderSoft

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: (root.draggingWin || root.hoveredTitle !== "") ? 10 : 2
                        anchors.rightMargin: 10
                        text: {
                            if (root.draggingWin) {
                                const tgt = root.dragHoverTarget >= 1
                                    ? (" → Workspace " + root.dragHoverTarget)
                                    : (root.dragHoverTarget === -1 ? " → Scratchpad" : "");
                                return "Moving: " + root.dragClass + " — " + root.dragTitle + tgt;
                            }
                            if (root.hoveredTitle !== "")
                                return root.hoveredApp + " — " + root.hoveredTitle;
                            return "· Drag any window to move · Click to focus · Middle-click to close";
                        }
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        font.weight: (root.draggingWin || root.hoveredTitle !== "") ? Font.DemiBold : Font.Normal
                        color: root.draggingWin ? Theme.accent : (root.hoveredTitle !== "" ? Theme.text : Theme.subtext)
                        elide: Text.ElideRight
                    }
                }

                Chip {
                    id: closeOverviewBtn
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredWidth: implicitWidth
                    icon: "󰅖"
                    label: "Close"
                    chipHeight: 28
                    padX: 11
                    onClicked: root.closeRequested()
                }
            }

            // 2x5 Workspaces 1..10 grid with live ScreencopyView / rich fallback miniatures
            Grid {
                id: wsGrid
                width: parent.width
                columns: 5
                columnSpacing: 10
                rowSpacing: 10

                readonly property int cardW: root.cardW
                readonly property int cardH: root.cardH

                Repeater {
                    id: wsRepeater
                    model: root._shown ? 10 : 0

                    Rectangle {
                        id: wsCard
                        required property int index
                        readonly property int wsId: index + 1
                        readonly property bool isActive: HyprService.activeWorkspaceId === wsId
                        readonly property bool isDropTarget: root.draggingWin && root.dragHoverTarget === wsId
                            && (root.dragFromSpecial || root.dragSourceWs !== wsId)
                        readonly property var wins: root._shown ? HyprService.clientsOnWorkspace(wsId) : []

                        width: wsGrid.cardW
                        height: wsGrid.cardH
                        radius: Theme.radius
                        color: isDropTarget
                            ? Theme.accentTint
                            : (isActive ? Theme.alpha(Theme.primaryContainer, 0.34)
                            : (wsCardMa.containsMouse && !root.draggingWin ? Theme.bgHover : Theme.bgTile))
                        border.width: (isDropTarget || isActive) ? 2 : 1
                        border.color: isDropTarget
                            ? Theme.accent
                            : (isActive ? Theme.accent : (wsCardMa.containsMouse && !root.draggingWin ? Theme.accentBorder : Theme.borderSoft))
                        clip: true
                        scale: isDropTarget ? 1.03 : (wsCardMa.pressed && !root.draggingWin ? 0.97 : (wsCardMa.containsMouse && !root.draggingWin ? 1.015 : 1.0))

                        Behavior on color { ColorAnimation { duration: Theme.animFast } }
                        Behavior on border.color { ColorAnimation { duration: Theme.animFast } }
                        Behavior on scale { Anim { type: Anim.Jiggle } }

                        MouseArea {
                            id: wsCardMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: root.draggingWin ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                            z: 0
                            onClicked: {
                                if (!root.draggingWin) {
                                    HyprService.focusWorkspace(wsCard.wsId);
                                    root.closeRequested();
                                }
                            }
                        }

                        // Workspace header badge
                        Row {
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.margins: 7
                            spacing: 6
                            z: 30

                            Rectangle {
                                width: 22
                                height: 18
                                radius: Theme.radiusPill
                                color: (wsCard.isActive || wsCard.isDropTarget) ? Theme.accent : Theme.alpha(Theme.surfaceHighest, 0.9)

                                Text {
                                    anchors.centerIn: parent
                                    text: String(wsCard.wsId)
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                    color: (wsCard.isActive || wsCard.isDropTarget) ? Theme.fgAccent : Theme.text
                                }
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: wsCard.isDropTarget
                                    ? ("Drop → WS " + wsCard.wsId)
                                    : (wsCard.wins.length > 0 ? (wsCard.wins.length + (wsCard.wins.length === 1 ? " window" : " windows")) : "Empty")
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                font.weight: wsCard.isDropTarget ? Font.Bold : Font.Normal
                                color: (wsCard.isActive || wsCard.isDropTarget) ? Theme.accent : Theme.subtext
                            }
                        }

                        // Empty indicator
                        Text {
                            visible: wsCard.wins.length === 0
                            anchors.centerIn: parent
                            text: String(wsCard.wsId)
                            font.family: Theme.fontFamily
                            font.pixelSize: 28
                            font.weight: Font.Bold
                            color: wsCard.isDropTarget ? Theme.alpha(Theme.accent, 0.45) : Theme.alpha(Theme.subtext, 0.22)
                        }

                        // Proportional monitor canvas with automatic non-overlapping fallback for stacked/floating windows
                        Item {
                            id: previewArea
                            visible: wsCard.wins.length > 0
                            anchors.fill: parent
                            anchors.topMargin: 28
                            anchors.leftMargin: 6
                            anchors.rightMargin: 6
                            anchors.bottomMargin: 6
                            z: 5

                            readonly property var tileLayouts: root.layoutWindowsFor(wsCard.wins, width, height)

                            Repeater {
                                model: wsCard.wins

                                Rectangle {
                                    id: winTile
                                    required property var modelData
                                    required property int index

                                    readonly property string winAddr: modelData && modelData.address ? String(modelData.address) : ""
                                    readonly property string normAddr: HyprService.normalizeAddress(winAddr)
                                    readonly property string winClass: modelData ? String(modelData.class || modelData.initialClass || modelData.title || "Window") : "Window"
                                    readonly property string winTitle: modelData ? String(modelData.title || modelData.initialTitle || winClass) : winClass
                                    readonly property string winIcon: root.resolveIconForClass(winClass)
                                    readonly property var wlHandle: root.waylandHandleFor(winAddr)
                                    readonly property bool isFloating: !!(modelData && modelData.floating)
                                    readonly property bool isFocusedWin: normAddr !== "" && normAddr === HyprService.activeAddress
                                    readonly property bool isBeingDragged: root.draggingWin && normAddr !== "" && normAddr === HyprService.normalizeAddress(root.dragAddr)
                                    readonly property bool isHoveredWin: !root.draggingWin && winMa.containsMouse
                                    readonly property var tileRect: (previewArea.tileLayouts && previewArea.tileLayouts[index])
                                        ? previewArea.tileLayouts[index]
                                        : ({ x: 3, y: 3, w: Math.max(28, Math.round(previewArea.width) - 6), h: Math.max(24, Math.round(previewArea.height) - 6) })

                                    x: tileRect.x
                                    y: tileRect.y
                                    width: tileRect.w
                                    height: tileRect.h
                                    z: isHoveredWin ? 20 : (isFocusedWin ? 12 : (isFloating ? 8 + index : index + 1))

                                    radius: 7
                                    color: isFocusedWin
                                        ? Theme.alpha(Theme.primaryContainer, 0.62)
                                        : Theme.alpha(Theme.surfaceHigh, 0.92)
                                    border.width: (isHoveredWin || isFocusedWin) ? 2 : 1
                                    border.color: isHoveredWin ? Theme.accent : (isFocusedWin ? Theme.accentBorder : Theme.borderSoft)
                                    opacity: isBeingDragged ? 0.35 : 1.0
                                    clip: true

                                    Behavior on opacity { Anim { type: Anim.FastEffects } }
                                    Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

                                    // Rich fallback card underneath live capture (shown when capture is not yet ready)
                                    Item {
                                        anchors.fill: parent
                                        visible: !scView.visible || !scView.hasContent

                                        // Mini faux titlebar header for instant app readability
                                        Rectangle {
                                            visible: winTile.height >= 44
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            height: 14
                                            color: Theme.alpha(Theme.surfaceHighest, 0.72)

                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                anchors.left: parent.left
                                                anchors.right: parent.right
                                                anchors.leftMargin: 5
                                                anchors.rightMargin: 5
                                                text: winTile.winClass
                                                font.family: Theme.fontSans
                                                font.pixelSize: 8
                                                font.weight: Font.Bold
                                                color: Theme.subtext
                                                elide: Text.ElideRight
                                            }
                                        }

                                        Image {
                                            id: tileIconImg
                                            anchors.centerIn: parent
                                            anchors.verticalCenterOffset: titleBar.visible ? -4 : 0
                                            width: Math.min(28, Math.max(14, Math.round(Math.min(parent.width, parent.height) * 0.48)))
                                            height: width
                                            visible: winTile.winIcon !== ""
                                            source: winTile.winIcon
                                            sourceSize.width: 48
                                            sourceSize.height: 48
                                            asynchronous: true
                                            cache: true
                                            smooth: true
                                        }

                                        Icon {
                                            anchors.centerIn: parent
                                            anchors.verticalCenterOffset: titleBar.visible ? -4 : 0
                                            visible: winTile.winIcon === "" || tileIconImg.status !== Image.Ready
                                            text: winTile.isFloating ? "󰖲" : "󰖯"
                                            size: 16
                                            color: winTile.isFocusedWin ? Theme.accent : Theme.subtext
                                        }
                                    }

                                    // Safe live preview via Wayland foreign-toplevel (aspect-ratio preserved, active only while open)
                                    ScreencopyView {
                                        id: scView
                                        anchors.centerIn: parent
                                        readonly property int availW: Math.max(16, Math.round(winTile.width) - 2)
                                        readonly property int availH: Math.max(16, Math.round(winTile.height) - 2)
                                        readonly property real winAspect: {
                                            if (hasContent && sourceSize.width > 0 && sourceSize.height > 0)
                                                return sourceSize.width / sourceSize.height;
                                            if (winTile.modelData && Array.isArray(winTile.modelData.size) && winTile.modelData.size.length >= 2 && winTile.modelData.size[0] > 0 && winTile.modelData.size[1] > 0)
                                                return winTile.modelData.size[0] / winTile.modelData.size[1];
                                            return availW / Math.max(1, availH);
                                        }
                                        readonly property bool fitByWidth: (availW / Math.max(1, availH)) <= winAspect
                                        width: Math.max(16, fitByWidth ? availW : Math.round(availH * winAspect))
                                        height: Math.max(16, fitByWidth ? Math.round(availW / Math.max(0.05, winAspect)) : availH)
                                        constraintSize.width: availW
                                        constraintSize.height: availH
                                        captureSource: (root.open && winTile.wlHandle) ? winTile.wlHandle : null
                                        live: root.open && !HardwareService.gameMode
                                        visible: root.open && winTile.wlHandle !== null
                                    }

                                    // Compact frosted bottom identity pill (mini app icon + short window title)
                                    Rectangle {
                                        id: titleBar
                                        visible: winTile.height >= 34
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        anchors.leftMargin: 1
                                        anchors.rightMargin: 1
                                        anchors.bottomMargin: 1
                                        height: 18
                                        bottomLeftRadius: 5
                                        bottomRightRadius: 5
                                        color: Theme.alpha(Theme.surface, 0.86)

                                        Row {
                                            anchors.fill: parent
                                            anchors.leftMargin: 4
                                            anchors.rightMargin: 4
                                            spacing: 4

                                            Image {
                                                id: miniAppImg
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: 11
                                                height: 11
                                                visible: winTile.winIcon !== "" && winTile.width >= 54
                                                source: winTile.winIcon
                                                sourceSize.width: 24
                                                sourceSize.height: 24
                                                asynchronous: true
                                                cache: true
                                                smooth: true
                                            }

                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: Math.max(12, parent.width - (miniAppImg.visible ? 15 : 0))
                                                text: winTile.winTitle
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 9
                                                font.weight: (winTile.isHoveredWin || winTile.isFocusedWin) ? Font.Bold : Font.Medium
                                                color: (winTile.isHoveredWin || winTile.isFocusedWin) ? Theme.accent : Theme.text
                                                elide: Text.ElideRight
                                            }
                                        }
                                    }

                                    MouseArea {
                                        id: winMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        preventStealing: true
                                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                                        cursorShape: root.draggingWin ? Qt.ClosedHandCursor : Qt.OpenHandCursor

                                        property real pressX: 0
                                        property real pressY: 0
                                        property bool leftHeld: false
                                        property bool startedDrag: false

                                        onEntered: root.setHoverInfo(winTile.winClass, winTile.winTitle)
                                        onExited: root.clearHoverInfo(winTile.winTitle)

                                        onPressed: (mouse) => {
                                            if (mouse.button === Qt.LeftButton) {
                                                const p = winMa.mapToItem(overviewFrame, mouse.x, mouse.y);
                                                pressX = p.x;
                                                pressY = p.y;
                                                leftHeld = true;
                                                startedDrag = false;
                                            }
                                        }

                                        onPositionChanged: (mouse) => {
                                            if (!leftHeld)
                                                return;
                                            const p = winMa.mapToItem(overviewFrame, mouse.x, mouse.y);
                                            const dist = Math.hypot(p.x - pressX, p.y - pressY);
                                            if (!startedDrag && dist >= 5) {
                                                startedDrag = true;
                                                root.dragAddr = winTile.winAddr;
                                                root.dragSourceWs = wsCard.wsId;
                                                root.dragFromSpecial = false;
                                                root.dragClass = winTile.winClass;
                                                root.dragTitle = winTile.winTitle;
                                                root.dragIcon = winTile.winIcon;
                                                root.dragGhostW = Math.max(118, Math.min(220, Math.round(winTile.width * 1.25)));
                                                root.dragGhostH = Math.max(66, Math.min(136, Math.round(winTile.height * 1.25)));
                                                root.draggingWin = true;
                                            }
                                            if (startedDrag)
                                                root.updateDragPosition(p.x, p.y);
                                        }

                                        onReleased: (mouse) => {
                                            if (mouse.button === Qt.MiddleButton) {
                                                HyprService.closeWindow(winTile.winAddr);
                                                HyprService.refreshClients();
                                                postDropRefresh.restart();
                                                return;
                                            }
                                            if (leftHeld) {
                                                leftHeld = false;
                                                if (startedDrag) {
                                                    startedDrag = false;
                                                    root.commitDrop();
                                                } else {
                                                    HyprService.focusWindow(winTile.winAddr);
                                                    root.closeRequested();
                                                }
                                            }
                                        }

                                        onCanceled: {
                                            leftHeld = false;
                                            if (startedDrag) {
                                                startedDrag = false;
                                                root.clearDragState();
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Scratchpads section underneath (drop target & drag source)
            Card {
                id: scratchpadCard
                width: parent.width
                height: 118
                padX: 12
                padY: 10
                readonly property bool isDropTarget: root.draggingWin && root.dragHoverTarget === -1 && !root.dragFromSpecial
                color: isDropTarget ? Theme.alpha(Theme.tertiary, 0.20) : Theme.bgTile
                border.width: isDropTarget ? 2 : 1
                border.color: isDropTarget ? Theme.tertiary : Theme.borderSoft

                Behavior on color { ColorAnimation { duration: Theme.animFast } }
                Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

                Column {
                    width: parent.width
                    spacing: 8

                    RowLayout {
                        width: parent.width
                        spacing: 8

                        Icon {
                            Layout.alignment: Qt.AlignVCenter
                            text: "󰆍"
                            size: 14
                            color: Theme.tertiary
                        }

                        Text {
                            Layout.alignment: Qt.AlignVCenter
                            Layout.fillWidth: true
                            text: scratchpadCard.isDropTarget ? "DROP TO MOVE TO SCRATCHPAD (special:term)" : "SCRATCHPADS"
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            color: scratchpadCard.isDropTarget ? Theme.tertiary : Theme.subtext
                            elide: Text.ElideRight
                        }

                        Chip {
                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: implicitWidth
                            icon: "󰆍"
                            label: "Toggle Term"
                            chipHeight: 24
                            padX: 10
                            fontSize: 11
                            onClicked: {
                                HyprService.toggleSpecial("term");
                                root.closeRequested();
                            }
                        }
                    }

                    Text {
                        visible: root.scratchpadWindows.length === 0
                        text: scratchpadCard.isDropTarget
                            ? "Release to move window into special:term scratchpad."
                            : "No hidden scratchpad windows right now — drag a window here or press Super+Shift+Return."
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        color: scratchpadCard.isDropTarget ? Theme.text : Theme.subtext
                    }

                    Row {
                        visible: root.scratchpadWindows.length > 0
                        spacing: 8

                        Repeater {
                            model: root.scratchpadWindows.slice(0, 6)

                            Rectangle {
                                id: spCard
                                required property var modelData
                                readonly property string spAddr: modelData && modelData.address ? String(modelData.address) : ""
                                readonly property string normAddr: HyprService.normalizeAddress(spAddr)
                                readonly property string spWs: (modelData && modelData.workspace && modelData.workspace.name)
                                    ? String(modelData.workspace.name) : "special:term"
                                readonly property string spClass: modelData ? String(modelData.class || modelData.initialClass || spWs) : spWs
                                readonly property string spTitle: (modelData && modelData.title) ? String(modelData.title) : spClass
                                readonly property string spIcon: root.resolveIconForClass(spClass)
                                readonly property var spWlHandle: root.waylandHandleFor(spAddr)
                                readonly property bool isBeingDragged: root.draggingWin && normAddr !== "" && normAddr === HyprService.normalizeAddress(root.dragAddr)

                                width: 170
                                height: 64
                                radius: Theme.radiusSm
                                color: Theme.surfaceLow
                                border.width: spMa.containsMouse ? 2 : 1
                                border.color: spMa.containsMouse ? Theme.accent : Theme.borderSoft
                                opacity: isBeingDragged ? 0.35 : 1.0
                                scale: (!root.draggingWin && spMa.containsMouse) ? 1.03 : 1.0
                                clip: true

                                Behavior on opacity { Anim { type: Anim.FastEffects } }
                                Behavior on scale { Anim { type: Anim.Jiggle } }

                                Item {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.bottom: spBar.top
                                    visible: !spScView.visible || !spScView.hasContent

                                    Image {
                                        id: spIconImg
                                        anchors.centerIn: parent
                                        width: 24
                                        height: 24
                                        visible: spCard.spIcon !== ""
                                        source: spCard.spIcon
                                        sourceSize.width: 48
                                        sourceSize.height: 48
                                        asynchronous: true
                                        cache: true
                                        smooth: true
                                    }

                                    Icon {
                                        anchors.centerIn: parent
                                        visible: spCard.spIcon === "" || spIconImg.status !== Image.Ready
                                        text: "󰆍"
                                        size: 16
                                        color: Theme.tertiary
                                    }
                                }

                                ScreencopyView {
                                    id: spScView
                                    anchors.centerIn: parent
                                    readonly property int availW: Math.max(16, spCard.width - 2)
                                    readonly property int availH: Math.max(16, spCard.height - 2)
                                    readonly property real spAspect: {
                                        if (hasContent && sourceSize.width > 0 && sourceSize.height > 0)
                                            return sourceSize.width / sourceSize.height;
                                        if (spCard.modelData && Array.isArray(spCard.modelData.size) && spCard.modelData.size.length >= 2 && spCard.modelData.size[0] > 0 && spCard.modelData.size[1] > 0)
                                            return spCard.modelData.size[0] / spCard.modelData.size[1];
                                        return 16.0 / 9.0;
                                    }
                                    readonly property bool fitByWidth: (availW / Math.max(1, availH)) <= spAspect
                                    width: Math.max(16, fitByWidth ? availW : Math.round(availH * spAspect))
                                    height: Math.max(16, fitByWidth ? Math.round(availW / Math.max(0.05, spAspect)) : availH)
                                    constraintSize.width: availW
                                    constraintSize.height: availH
                                    captureSource: (root.open && spCard.spWlHandle) ? spCard.spWlHandle : null
                                    live: root.open && !HardwareService.gameMode
                                    visible: root.open && spCard.spWlHandle !== null
                                }

                                Rectangle {
                                    id: spBar
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    height: 20
                                    color: Theme.alpha(Theme.surface, 0.86)

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.leftMargin: 6
                                        anchors.rightMargin: 6
                                        text: spCard.spTitle
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                        color: spMa.containsMouse ? Theme.accent : Theme.text
                                        elide: Text.ElideRight
                                    }
                                }

                                MouseArea {
                                    id: spMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    preventStealing: true
                                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                                    cursorShape: root.draggingWin ? Qt.ClosedHandCursor : Qt.OpenHandCursor

                                    property real pressX: 0
                                    property real pressY: 0
                                    property bool leftHeld: false
                                    property bool startedDrag: false

                                    onEntered: root.setHoverInfo(spCard.spClass, spCard.spTitle)
                                    onExited: root.clearHoverInfo(spCard.spTitle)

                                    onPressed: (mouse) => {
                                        if (mouse.button === Qt.LeftButton) {
                                            const p = spMa.mapToItem(overviewFrame, mouse.x, mouse.y);
                                            pressX = p.x;
                                            pressY = p.y;
                                            leftHeld = true;
                                            startedDrag = false;
                                        }
                                    }

                                    onPositionChanged: (mouse) => {
                                        if (!leftHeld)
                                            return;
                                        const p = spMa.mapToItem(overviewFrame, mouse.x, mouse.y);
                                        if (!startedDrag && Math.hypot(p.x - pressX, p.y - pressY) >= 5) {
                                            startedDrag = true;
                                            root.dragAddr = spCard.spAddr;
                                            root.dragSourceWs = -1;
                                            root.dragFromSpecial = true;
                                            root.dragClass = spCard.spClass;
                                            root.dragTitle = spCard.spTitle;
                                            root.dragIcon = spCard.spIcon;
                                            root.dragGhostW = 176;
                                            root.dragGhostH = 74;
                                            root.draggingWin = true;
                                        }
                                        if (startedDrag)
                                            root.updateDragPosition(p.x, p.y);
                                    }

                                    onReleased: (mouse) => {
                                        if (mouse.button === Qt.MiddleButton) {
                                            HyprService.closeWindow(spCard.spAddr);
                                            HyprService.refreshClients();
                                            postDropRefresh.restart();
                                            return;
                                        }
                                        if (leftHeld) {
                                            leftHeld = false;
                                            if (startedDrag) {
                                                startedDrag = false;
                                                root.commitDrop();
                                            } else {
                                                HyprService.toggleSpecial(spCard.spWs);
                                                root.closeRequested();
                                            }
                                        }
                                    }

                                    onCanceled: {
                                        leftHeld = false;
                                        if (startedDrag) {
                                            startedDrag = false;
                                            root.clearDragState();
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // Proportional Floating Drag Ghost Overlay with live preview + target badge
        Item {
            id: dragGhostWrap
            visible: root.draggingWin
            x: Math.round(root.dragOverlayX - width / 2)
            y: Math.round(root.dragOverlayY - height / 2)
            width: root.dragGhostW
            height: root.dragGhostH
            z: 100

            // Soft elevation shadow
            Rectangle {
                anchors.fill: parent
                anchors.margins: -3
                anchors.topMargin: 3
                radius: Theme.radius + 2
                color: Theme.alpha(Theme.scrim, 0.38)
                scale: 1.06
            }

            Rectangle {
                anchors.fill: parent
                radius: Theme.radius
                color: Theme.alpha(Theme.surfaceContainer, 0.96)
                border.width: 2
                border.color: Theme.accent
                scale: 1.06
                clip: true

                ScreencopyView {
                    id: ghostSc
                    anchors.centerIn: parent
                    readonly property int availW: Math.max(16, root.dragGhostW - 2)
                    readonly property int availH: Math.max(16, root.dragGhostH - 2)
                    readonly property real ghostAspect: (hasContent && sourceSize.width > 0 && sourceSize.height > 0)
                        ? (sourceSize.width / sourceSize.height)
                        : (availW / Math.max(1, availH))
                    readonly property bool fitByWidth: (availW / Math.max(1, availH)) <= ghostAspect
                    width: Math.max(16, fitByWidth ? availW : Math.round(availH * ghostAspect))
                    height: Math.max(16, fitByWidth ? Math.round(availW / Math.max(0.05, ghostAspect)) : availH)
                    constraintSize.width: availW
                    constraintSize.height: availH
                    captureSource: (root.draggingWin && root.dragWlHandle) ? root.dragWlHandle : null
                    live: false
                    visible: root.draggingWin && root.dragWlHandle !== null
                }

                // Fallback icon when capture isn't ready
                Item {
                    anchors.fill: parent
                    anchors.bottomMargin: 22
                    visible: !ghostSc.visible || !ghostSc.hasContent

                    Image {
                        id: ghostImg
                        anchors.centerIn: parent
                        width: 26
                        height: 26
                        visible: root.dragIcon !== ""
                        source: root.dragIcon
                        sourceSize.width: 48
                        sourceSize.height: 48
                        asynchronous: true
                        smooth: true
                    }

                    Icon {
                        anchors.centerIn: parent
                        visible: root.dragIcon === "" || ghostImg.status !== Image.Ready
                        text: "󰖯"
                        size: 18
                        color: Theme.accent
                    }
                }

                // Target badge pill top-right
                Rectangle {
                    visible: root.dragHoverTarget !== 0
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.margins: 5
                    height: 18
                    width: ghostBadgeTxt.implicitWidth + 10
                    radius: Theme.radiusPill
                    color: Theme.accent

                    Text {
                        id: ghostBadgeTxt
                        anchors.centerIn: parent
                        text: root.dragHoverTarget >= 1 ? ("→ WS " + root.dragHoverTarget) : "→ Scratchpad"
                        font.family: Theme.fontMono
                        font.pixelSize: 9
                        font.weight: Font.Bold
                        color: Theme.fgAccent
                    }
                }

                // Bottom title strip
                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 22
                    color: Theme.alpha(Theme.surface, 0.90)

                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: 6
                        anchors.rightMargin: 6
                        spacing: 5

                        Image {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 12
                            height: 12
                            visible: root.dragIcon !== ""
                            source: root.dragIcon
                            sourceSize.width: 24
                            sourceSize.height: 24
                            asynchronous: true
                            smooth: true
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(20, parent.width - (root.dragIcon !== "" ? 17 : 0))
                            text: root.dragTitle || root.dragClass
                            font.family: Theme.fontSans
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: Theme.text
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }
    }
}
