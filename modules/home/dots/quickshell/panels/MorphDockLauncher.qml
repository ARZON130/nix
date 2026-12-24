import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import ".."
import "../ui"
import "../launcher"
import "../services"

// Material 3 Glass Bottom-Center Morphing Dock & Hybrid Vertical Launcher.
// - Collapsed: floating bottom-center dock pill with App Drawer button + pinned apps & open windows.
// - Expanded (Super+Space or Drawer click): morphs smoothly upward into a ~440x540 vertical launcher
//   with scrollable results above and the search input anchored at the bottom where the pill sat.
// - Modes: "visible" (always visible outside fullscreen) | "smart" (auto-hides when workspace has windows,
//   exposing a 4px bottom-center peek trigger outside fullscreen).
// - 180Hz protection: completely unmapped with empty mask under true fullscreen windows.
PanelWindow {
    id: root

    property bool open: false

    signal openLauncherRequested()
    signal closeRequested()
    signal actionTriggered(string actionId)

    property int selectedIndex: 0
    property string armedConfirmId: ""
    property string toastText: ""
    property bool peekHover: false

    // Hover tooltip state for collapsed dock pill
    property bool tooltipVisible: false
    property string tooltipTitle: ""
    property string tooltipSub: ""
    property int tooltipCenterX: 0

    readonly property var filterModel: [
        { id: "all",     label: "All",     icon: "󰍉" },
        { id: "apps",    label: "Apps",    icon: "󰀻" },
        { id: "windows", label: "Windows", icon: "󰖯" },
        { id: "actions", label: "Actions", icon: "󱐋" }
    ]

    readonly property var defaultPinnedIds: [
        "firefox",
        "alacritty",
        "org.gnome.nautilus",
        "vesktop",
        "steam",
        "org.kde.kdeconnect.app"
    ]

    readonly property var targetScreenObj: {
        const list = Quickshell.screens || [];
        const focused = HyprService.focusedMonitorName;
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].name === focused)
                return list[i];
        }
        return list.length > 0 ? list[0] : null;
    }

    readonly property string screenName: root.targetScreenObj ? String(root.targetScreenObj.name || "") : ""
    readonly property int screenW: (root.targetScreenObj && root.targetScreenObj.width > 0)
        ? Math.round(root.targetScreenObj.width) : 1920
    readonly property int screenH: (root.targetScreenObj && root.targetScreenObj.height > 0)
        ? Math.round(root.targetScreenObj.height) : 1080
    readonly property int viewW: root.width > 0 ? Math.round(root.width) : root.screenW
    readonly property int viewH: root.height > 0 ? Math.round(root.height) : root.screenH

    readonly property bool expanded: root.open
    readonly property bool smartMode: Prefs.dockMode === "smart"
    readonly property int myWorkspaceId: HyprService.workspaceOnScreen(root.screenName)
    readonly property bool workspaceHasWindows: HyprService.clientsOnWorkspace(root.myWorkspaceId).length > 0
    // 180Hz protection: under true fullscreen on this monitor (when launcher is closed), unmap & clear mask
    readonly property bool underFullscreen: HyprService.fullscreenOnScreen(root.screenName) && !root.expanded
    readonly property bool dockHidden: !root.expanded && root.smartMode && root.workspaceHasWindows && !root.peekHover && !peekHoldTimer.running
    // Flush bottom-edge docking with external concave wings when top bar is active
    readonly property bool dockedToBottom: !Prefs.barBottom
    readonly property int concaveSize: root.dockedToBottom ? (root.expanded ? 20 : 16) : 0

    readonly property int baseBottomMargin: Prefs.barBottom ? (Prefs.barHeight + Prefs.effectiveTopMargin + 10) : 0
    readonly property int collapsedH: 54
    readonly property int collapsedW: Math.max(112, Math.min(root.viewW - 40, Math.round(dockRow.implicitWidth) + 20))
    readonly property int expandedW: Math.min(440, Math.max(340, root.viewW - 32))
    readonly property int expandedH: Math.min(540, Math.max(360, root.viewH - Prefs.barHeight - 52))
    property int _lastFilterIdx: 0
    property int _filterSlideDir: 1

    readonly property int activeFilterIdx: {
        const cur = dispatcher.filterTab;
        for (let i = 0; i < root.filterModel.length; i++) {
            if (root.filterModel[i].id === cur)
                return i;
        }
        return 0;
    }

    onActiveFilterIdxChanged: {
        if (root.expanded && !dispatcher.hasExplicitPrefix) {
            root._filterSlideDir = root.activeFilterIdx >= root._lastFilterIdx ? 1 : -1;
            root._lastFilterIdx = root.activeFilterIdx;
            listTabSwap.restart();
        } else {
            root._lastFilterIdx = root.activeFilterIdx;
        }
    }

    readonly property string modeGlyph: {
        const m = dispatcher.effectiveMode;
        if (m === "run") return "";
        if (m === "actions") return "󱐋";
        if (m === "files") return "󰈔";
        if (m === "windows") return "󰖯";
        if (m === "apps") return "󰀻";
        return "󰍉";
    }

    function normalizeKey(s) {
        return String(s || "").trim().toLowerCase().replace(/\.desktop$/, "");
    }

    function execBasename(execStr) {
        const raw = String(execStr || "").trim();
        if (!raw) return "";
        const tok = raw.split(/\s+/)[0] || "";
        const slash = tok.lastIndexOf("/");
        return (slash >= 0 ? tok.slice(slash + 1) : tok).toLowerCase();
    }

    // Reactive dock model: pinned DesktopEntries + active Hyprland windows merged cleanly
    readonly property var dockItems: {
        void HyprService._fsRev;
        const rawEntries = DesktopEntries.applications ? DesktopEntries.applications.values : [];
        const byId = {};
        const byStartup = {};
        const byExec = {};
        const byName = {};

        for (let i = 0; i < rawEntries.length; i++) {
            const e = rawEntries[i];
            if (!e || e.noDisplay)
                continue;
            const idKey = root.normalizeKey(e.id);
            const nameKey = root.normalizeKey(e.name);
            const wmKey = root.normalizeKey(e.startupClass);
            const exKey = root.execBasename(e.execString);
            if (idKey && !byId[idKey]) byId[idKey] = e;
            if (wmKey && !byStartup[wmKey]) byStartup[wmKey] = e;
            if (exKey && !byExec[exKey]) byExec[exKey] = e;
            if (nameKey && !byName[nameKey]) byName[nameKey] = e;
        }

        function resolveEntry(key) {
            const k = root.normalizeKey(key);
            if (!k) return null;
            if (byId[k]) return byId[k];
            if (byStartup[k]) return byStartup[k];
            if (byExec[k]) return byExec[k];
            if (byName[k]) return byName[k];
            const tail = k.indexOf(".") !== -1 ? k.slice(k.lastIndexOf(".") + 1) : k;
            if (tail && tail !== k) {
                if (byId[tail]) return byId[tail];
                if (byStartup[tail]) return byStartup[tail];
                if (byExec[tail]) return byExec[tail];
                if (byName[tail]) return byName[tail];
            }
            return null;
        }

        function entryMatchKeys(entry, fallbackKey) {
            const set = {};
            if (fallbackKey) set[root.normalizeKey(fallbackKey)] = true;
            if (!entry) return set;
            const idK = root.normalizeKey(entry.id);
            const wmK = root.normalizeKey(entry.startupClass);
            const exK = root.execBasename(entry.execString);
            const nmK = root.normalizeKey(entry.name);
            if (idK) {
                set[idK] = true;
                if (idK.indexOf(".") !== -1)
                    set[idK.slice(idK.lastIndexOf(".") + 1)] = true;
            }
            if (wmK) set[wmK] = true;
            if (exK) set[exK] = true;
            if (nmK) set[nmK] = true;
            return set;
        }

        const items = [];
        for (let p = 0; p < root.defaultPinnedIds.length; p++) {
            const pinKey = root.defaultPinnedIds[p];
            const ent = resolveEntry(pinKey);
            if (!ent)
                continue;
            items.push({
                key: root.normalizeKey(ent.id || pinKey),
                name: String(ent.name || pinKey),
                iconPath: ent.icon ? Quickshell.iconPath(ent.icon, true) : "",
                fallbackGlyph: "󰣆",
                entry: ent,
                matchKeys: entryMatchKeys(ent, pinKey),
                pinned: true,
                running: false,
                focused: false,
                windows: []
            });
        }

        const activeAddr = HyprService.normalizeAddress(
            HyprService.activeAddress || (HyprService.activeClient ? HyprService.activeClient.address : "")
        );

        const clients = HyprService.clients || [];
        for (let tIdx = 0; tIdx < clients.length; tIdx++) {
            const c = clients[tIdx];
            if (!c) continue;
            const addr = HyprService.normalizeAddress(c.address);
            if (!addr) continue;
            const clsRaw = String(c.class || c.initialClass || "").trim();
            const titleRaw = String(c.title || c.initialTitle || clsRaw || "Window").trim();
            const clsKey = root.normalizeKey(clsRaw);
            const tailKey = clsKey.indexOf(".") !== -1 ? clsKey.slice(clsKey.lastIndexOf(".") + 1) : clsKey;
            const isFocused = (activeAddr !== "" && addr === activeAddr);

            let targetItem = null;
            for (let j = 0; j < items.length; j++) {
                const mk = items[j].matchKeys;
                if ((clsKey && mk[clsKey]) || (tailKey && mk[tailKey])) {
                    targetItem = items[j];
                    break;
                }
            }

            if (targetItem) {
                targetItem.running = true;
                if (isFocused)
                    targetItem.focused = true;
                targetItem.windows.push({ address: addr, title: titleRaw, focused: isFocused });
            } else if (items.length < 14) {
                const matchedEntry = resolveEntry(clsRaw);
                const newItem = {
                    key: clsKey || ("win:" + addr),
                    name: matchedEntry ? String(matchedEntry.name || clsRaw || titleRaw) : (clsRaw || titleRaw),
                    iconPath: (matchedEntry && matchedEntry.icon) ? Quickshell.iconPath(matchedEntry.icon, true) : "",
                    fallbackGlyph: "󰖯",
                    entry: matchedEntry,
                    matchKeys: entryMatchKeys(matchedEntry, clsKey),
                    pinned: false,
                    running: true,
                    focused: isFocused,
                    windows: [{ address: addr, title: titleRaw, focused: isFocused }]
                };
                if (clsKey) newItem.matchKeys[clsKey] = true;
                if (tailKey) newItem.matchKeys[tailKey] = true;
                items.push(newItem);
            }
        }

        return items;
    }

    function activateDockItem(item, middleClick) {
        if (!item) return;
        if (middleClick) {
            if (item.entry)
                item.entry.execute();
            return;
        }
        if (item.running && item.windows && item.windows.length > 0) {
            let pickIdx = 0;
            if (item.windows.length > 1) {
                for (let i = 0; i < item.windows.length; i++) {
                    if (item.windows[i].focused) {
                        pickIdx = (i + 1) % item.windows.length;
                        break;
                    }
                }
            }
            HyprService.focusWindow(item.windows[pickIdx].address);
            return;
        }
        if (item.entry)
            item.entry.execute();
    }

    function showTooltipFor(targetItem, title, sub) {
        if (root.expanded || root.dockHidden || !targetItem) {
            root.tooltipVisible = false;
            return;
        }
        const p = targetItem.mapToItem(stage, targetItem.width / 2, 0);
        root.tooltipTitle = title;
        root.tooltipSub = sub || "";
        root.tooltipCenterX = Math.round(p.x);
        root.tooltipVisible = true;
    }

    function hideTooltip() {
        root.tooltipVisible = false;
    }

    function showToast(msg) {
        root.toastText = msg;
        toastTimer.restart();
    }

    function cycleModeTab() {
        const order = ["all", "apps", "windows", "actions"];
        if (dispatcher.hasExplicitPrefix)
            searchInput.text = dispatcher.searchTerm;
        const idx = order.indexOf(dispatcher.filterTab);
        dispatcher.filterTab = order[(idx + 1) % order.length];
        root.selectedIndex = 0;
        root.armedConfirmId = "";
        searchInput.forceActiveFocus();
    }

    function moveSelection(delta) {
        const n = dispatcher.results.length;
        if (n <= 0) return;
        root.selectedIndex = (root.selectedIndex + delta + n) % n;
        root.armedConfirmId = "";
        resultList.positionViewAtIndex(root.selectedIndex, ListView.Contain);
    }

    function runItemAt(idx, inTerminal) {
        const list = dispatcher.results;
        if (!list || idx < 0 || idx >= list.length)
            return;
        const item = list[idx];
        if (item.needsConfirm && root.armedConfirmId !== item.id) {
            root.armedConfirmId = item.id;
            root.showToast("Press Enter again to confirm " + item.title);
            return;
        }
        root.armedConfirmId = "";
        dispatcher.executeItem(item, !!inTerminal);
    }

    function handleEscape() {
        if (root.armedConfirmId !== "") {
            root.armedConfirmId = "";
            root.toastText = "";
            return;
        }
        if (searchInput.text !== "" || dispatcher.filterTab !== "all") {
            searchInput.text = "";
            dispatcher.filterTab = "all";
            root.selectedIndex = 0;
            searchInput.forceActiveFocus();
            return;
        }
        root.closeRequested();
    }

    function hintLabelFor(item, isArmed) {
        if (isArmed) return "↵ Confirm";
        if (!item) return "↵ Open";
        if (item.kind === "run" || item.kind === "action") return "↵ Run";
        if (item.kind === "window") return "↵ Focus";
        if (item.kind === "math") return "↵ Copy";
        return "↵ Open";
    }

    onOpenChanged: {
        if (root.open) {
            root.tooltipVisible = false;
            root.armedConfirmId = "";
            root.toastText = "";
            root.selectedIndex = 0;
            dispatcher.filterTab = "all";
            searchInput.text = "";
            focusTimer.restart();
        } else {
            focusTimer.stop();
            root.armedConfirmId = "";
            root.toastText = "";
            searchInput.focus = false;
        }
    }

    Component.onDestruction: {
        focusTimer.stop();
        toastTimer.stop();
        peekHoldTimer.stop();
    }

    LauncherDispatcher {
        id: dispatcher
        active: root.expanded
        showRestDashboard: false
        query: searchInput.text
        onRequestClose: root.closeRequested()
        onFeedback: (msg) => root.showToast(msg)
        onTriggerAction: (act) => root.actionTriggered(act)
        onResultsChanged: {
            root.selectedIndex = 0;
            root.armedConfirmId = "";
        }
    }

    Timer {
        id: focusTimer
        interval: 35
        repeat: false
        onTriggered: {
            if (root.expanded)
                searchInput.forceActiveFocus();
        }
    }

    Timer {
        id: toastTimer
        interval: 2600
        repeat: false
        onTriggered: root.toastText = ""
    }

    Timer {
        id: peekHoldTimer
        interval: 380
        repeat: false
    }

    Binding {
        target: root
        property: "screen"
        value: root.targetScreenObj
        when: root.targetScreenObj !== null
    }

    // Completely unmapped under real fullscreen to preserve 180Hz direct_scanout
    visible: !root.underFullscreen
    color: "transparent"

    WlrLayershell.namespace: "arzon-qs-launcher"
    WlrLayershell.layer: root.expanded ? WlrLayer.Overlay : WlrLayer.Top
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.keyboardFocus: root.expanded ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    exclusiveZone: 0

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    // Strict per-state input masks so non-dock areas pass 100% of clicks to apps underneath
    Region {
        id: emptyRegion
    }

    Region {
        id: fullScreenRegion
        item: stage
    }

    Region {
        id: dockCardRegion
        item: morphCard
    }

    Region {
        id: dockHitRegion
        item: dockHitBox
    }

    Region {
        id: peekStripRegion
        item: peekStrip
    }

    mask: {
        if (root.underFullscreen)
            return emptyRegion;
        if (root.expanded)
            return fullScreenRegion;
        if (root.dockHidden)
            return peekStripRegion;
        return root.smartMode ? dockHitRegion : dockCardRegion;
    }

    HyprlandFocusGrab {
        active: root.expanded && !root.underFullscreen
        windows: [root]
        onCleared: {
            if (root.open)
                root.closeRequested();
        }
    }

    // Full-monitor scene stage
    Item {
        id: stage
        anchors.fill: parent

        // Subtle click-outside backdrop when expanded (alpha < 0.2 keeps Hyprland blur scoped to card)
        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, root.expanded ? 0.16 : 0.0)

            Behavior on color {
                ColorAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic }
            }

            MouseArea {
                anchors.fill: parent
                enabled: root.expanded
                onClicked: root.closeRequested()
            }
        }

        // Minimalist 4px bottom-center peek trigger active ONLY in Smart Auto-Hide outside fullscreen
        Item {
            id: peekStrip
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            width: Math.max(220, Math.min(380, root.collapsedW))
            height: 4

            HoverHandler {
                enabled: root.smartMode && !root.expanded && !root.underFullscreen
                onHoveredChanged: {
                    if (hovered) {
                        peekHoldTimer.stop();
                        root.peekHover = true;
                    } else if (!dockHoverHandler.hovered) {
                        root.peekHover = false;
                        peekHoldTimer.restart();
                    }
                }
            }
        }

        // Seamless hover hit-box covering the dock pill + 10px bottom gap in Smart Auto-Hide
        Item {
            id: dockHitBox
            x: morphCard.x
            y: morphCard.y
            width: morphCard.width
            height: Math.max(4, stage.height - morphCard.y)

            HoverHandler {
                id: dockHoverHandler
                enabled: root.smartMode && !root.expanded && !root.underFullscreen && !root.dockHidden
                onHoveredChanged: {
                    if (hovered) {
                        peekHoldTimer.stop();
                        root.peekHover = true;
                    } else {
                        root.peekHover = false;
                        peekHoldTimer.restart();
                    }
                }
            }
        }

        // Floating hover tooltip above collapsed dock icons
        Rectangle {
            id: dockTooltip
            visible: opacity > 0.01
            opacity: (root.tooltipVisible && !root.expanded && !root.dockHidden) ? 1.0 : 0.0
            x: Math.max(12, Math.min(stage.width - width - 12, root.tooltipCenterX - Math.round(width / 2)))
            y: Math.round(morphCard.y - height - 8)
            width: tooltipCol.implicitWidth + 18
            height: tooltipCol.implicitHeight + 10
            radius: Theme.radiusSm
            color: Theme.alpha(Theme.surfaceContainer, 0.96)
            border.width: 1
            border.color: Theme.pillBorder

            Behavior on opacity { Anim { type: Anim.FastEffects } }
            Behavior on x { Anim { type: Anim.FastSpatial } }

            Column {
                id: tooltipCol
                anchors.centerIn: parent
                spacing: 1

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.tooltipTitle
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    color: Theme.text
                }

                Text {
                    visible: root.tooltipSub !== ""
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.tooltipSub
                    font.family: Theme.fontSans
                    font.pixelSize: 10
                    color: Theme.inkMuted
                }
            }
        }

        // Two-tier soft shadow following morphCard geometry smoothly
        Rectangle {
            x: morphCard.x - 6
            y: morphCard.y - 2
            width: morphCard.width + 12
            height: morphCard.height + (root.dockedToBottom ? 2 : 10)
            topLeftRadius: morphCard.topLeftRadius + 5
            topRightRadius: morphCard.topRightRadius + 5
            bottomLeftRadius: root.dockedToBottom ? 0 : (morphCard.bottomLeftRadius + 5)
            bottomRightRadius: root.dockedToBottom ? 0 : (morphCard.bottomRightRadius + 5)
            color: Qt.rgba(0, 0, 0, root.expanded ? 0.30 : 0.22)
            opacity: morphCard.opacity
        }
        Rectangle {
            x: morphCard.x - 2
            y: morphCard.y
            width: morphCard.width + 4
            height: morphCard.height + (root.dockedToBottom ? 0 : 4)
            topLeftRadius: morphCard.topLeftRadius + 2
            topRightRadius: morphCard.topRightRadius + 2
            bottomLeftRadius: root.dockedToBottom ? 0 : (morphCard.bottomLeftRadius + 2)
            bottomRightRadius: root.dockedToBottom ? 0 : (morphCard.bottomRightRadius + 2)
            color: Qt.rgba(0, 0, 0, root.expanded ? 0.36 : 0.26)
            opacity: morphCard.opacity
        }

        // External bottom-left & bottom-right concave corners welding morphCard smoothly into bottom edge
        ConcaveCorner {
            id: leftConcave
            visible: root.dockedToBottom && morphCard.opacity > 0.01 && !root.underFullscreen
            corner: "bottom-left"
            size: root.concaveSize
            depth: root.concaveSize
            x: Math.round(morphCard.x) - width
            y: Math.round(morphCard.y + morphCard.height) - height
            fillColor: morphCard.color
            strokeColor: morphCard.border.color
            opacity: morphCard.opacity
            z: 2

            Behavior on size { Anim { type: Anim.SpatialSpring } }
            Behavior on depth { Anim { type: Anim.SpatialSpring } }
        }

        ConcaveCorner {
            id: rightConcave
            visible: root.dockedToBottom && morphCard.opacity > 0.01 && !root.underFullscreen
            corner: "bottom-right"
            size: root.concaveSize
            depth: root.concaveSize
            x: Math.round(morphCard.x + morphCard.width)
            y: Math.round(morphCard.y + morphCard.height) - height
            fillColor: morphCard.color
            strokeColor: morphCard.border.color
            opacity: morphCard.opacity
            z: 2

            Behavior on size { Anim { type: Anim.SpatialSpring } }
            Behavior on depth { Anim { type: Anim.SpatialSpring } }
        }

        // === THE MORPHING GLASS CONTAINER (Dock Pill <-> Vertical Launcher) ===
        Rectangle {
            id: morphCard
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: root.dockHidden ? -(root.collapsedH + 14) : root.baseBottomMargin
            width: root.expanded ? root.expandedW : root.collapsedW
            height: root.expanded ? root.expandedH : root.collapsedH
            readonly property int topRad: root.expanded ? (Theme.radius + 8) : (root.dockedToBottom ? 22 : Math.round(root.collapsedH / 2))
            readonly property int botRad: root.dockedToBottom ? 0 : (root.expanded ? (Theme.radius + 8) : Math.round(root.collapsedH / 2))
            topLeftRadius: topRad
            topRightRadius: topRad
            bottomLeftRadius: botRad
            bottomRightRadius: botRad
            color: root.expanded
                ? Theme.alpha(Theme.mix(Theme.surfaceContainer, Theme.primaryContainer, 0.07), 0.94)
                : Theme.pillBg
            border.width: 1
            border.color: root.expanded ? Theme.pillBorder : Theme.border
            opacity: root.dockHidden ? 0.0 : 1.0
            clip: true
            z: 3

            Behavior on width {
                Anim { type: root.expanded ? Anim.SpatialSpring : Anim.FastSpatial }
            }
            Behavior on height {
                Anim { type: root.expanded ? Anim.SpatialSpring : Anim.FastSpatial }
            }
            Behavior on topLeftRadius { Anim { type: Anim.FastSpatial } }
            Behavior on topRightRadius { Anim { type: Anim.FastSpatial } }
            Behavior on bottomLeftRadius { Anim { type: Anim.FastSpatial } }
            Behavior on bottomRightRadius { Anim { type: Anim.FastSpatial } }
            Behavior on anchors.bottomMargin {
                Anim { type: root.dockHidden ? Anim.FastEffects : Anim.SpatialSpring }
            }
            Behavior on opacity {
                Anim { type: Anim.FastEffects }
            }
            Behavior on color {
                ColorAnimation { duration: Theme.animFast }
            }
            Behavior on border.color {
                ColorAnimation { duration: Theme.animFast }
            }

            // Swallow clicks inside the morphing card so backdrop doesn't close it
            MouseArea {
                anchors.fill: parent
            }

            // Seamless bottom-seam cover when flush-docked so bottom border melts into screen edge
            Rectangle {
                visible: root.dockedToBottom
                x: 0
                y: parent.height - 2
                width: parent.width
                height: 2
                color: morphCard.color
                z: 8
            }

            // Subtle inner top specular rim
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 18
                anchors.rightMargin: 18
                y: 1
                height: 1
                color: Theme.alpha(Theme.text, 0.11)
            }

            // ==================================================================
            // A. COLLAPSED CONTENT — BOTTOM DOCK PILL
            // ==================================================================
            Item {
                id: collapsedLayer
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: root.collapsedH
                opacity: root.expanded ? 0.0 : 1.0
                visible: opacity > 0.01
                enabled: !root.expanded

                Behavior on opacity {
                    Anim { type: Anim.FastEffects }
                }

                Row {
                    id: dockRow
                    anchors.centerIn: parent
                    spacing: 4

                    // 1. App Drawer / Launcher trigger button
                    Item {
                        id: drawerBtn
                        width: 40
                        height: 40
                        anchors.verticalCenter: parent.verticalCenter

                        Rectangle {
                            anchors.centerIn: parent
                            width: 36
                            height: 36
                            radius: 18
                            color: drawerMa.containsMouse ? Theme.accentTint : Theme.alpha(Theme.surfaceHighest, 0.58)
                            border.width: 1
                            border.color: drawerMa.containsMouse ? Theme.accentBorder : Theme.borderSoft
                            scale: drawerMa.pressed ? 0.93 : (drawerMa.containsMouse ? 1.05 : 1.0)

                            Behavior on color { ColorAnimation { duration: Theme.animFast } }
                            Behavior on scale { Anim { type: Anim.Jiggle } }

                            Icon {
                                anchors.centerIn: parent
                                text: "󰀻"
                                size: 17
                                color: Theme.accent
                            }
                        }

                        MouseArea {
                            id: drawerMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: root.showTooltipFor(drawerBtn, "App Launcher", "Super + Space")
                            onExited: root.hideTooltip()
                            onClicked: root.openLauncherRequested()
                        }
                    }

                    // 2. Discreet vertical separator
                    Item {
                        width: 9
                        height: 40
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.dockItems.length > 0

                        Rectangle {
                            anchors.centerIn: parent
                            width: 1
                            height: 22
                            radius: 1
                            color: Theme.border
                        }
                    }

                    // 3. Dynamic Pinned Apps + Open Windows
                    Repeater {
                        model: root.dockItems

                        Item {
                            id: dockTile
                            required property var modelData
                            required property int index

                            readonly property bool hovered: tileMa.containsMouse
                            readonly property bool running: !!modelData.running
                            readonly property bool focused: !!modelData.focused
                            readonly property int winCount: modelData.windows ? modelData.windows.length : 0

                            width: 42
                            height: 44
                            anchors.verticalCenter: parent.verticalCenter

                            Rectangle {
                                id: iconPlate
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: dockTile.hovered ? 0 : 2
                                width: 36
                                height: 36
                                radius: Theme.radiusSm + 2
                                color: dockTile.focused
                                    ? Theme.accentTint
                                    : (dockTile.hovered ? Theme.tint10 : "transparent")
                                border.width: (dockTile.focused || dockTile.hovered) ? 1 : 0
                                border.color: dockTile.focused ? Theme.accentBorder : Theme.borderSoft
                                scale: tileMa.pressed ? 0.92 : (dockTile.hovered ? 1.08 : 1.0)

                                Behavior on y { Anim { type: Anim.Jiggle } }
                                Behavior on scale { Anim { type: Anim.Jiggle } }
                                Behavior on color { ColorAnimation { duration: Theme.animFast } }

                                Image {
                                    id: dockAppImg
                                    anchors.centerIn: parent
                                    width: 24
                                    height: 24
                                    visible: dockTile.modelData.iconPath !== ""
                                    source: dockTile.modelData.iconPath
                                    sourceSize.width: 48
                                    sourceSize.height: 48
                                    asynchronous: true
                                    cache: true
                                    smooth: true
                                }

                                Icon {
                                    anchors.centerIn: parent
                                    visible: dockTile.modelData.iconPath === "" || dockAppImg.status !== Image.Ready
                                    text: dockTile.modelData.fallbackGlyph || "󰣆"
                                    size: 18
                                    color: dockTile.focused ? Theme.accent : Theme.text
                                }
                            }

                            // Running / focused indicator dot or pill underneath icon
                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 1
                                width: dockTile.focused ? 16 : (dockTile.running ? 6 : 0)
                                height: 3
                                radius: 2
                                opacity: dockTile.running ? 1.0 : 0.0
                                color: dockTile.focused ? Theme.accent : Theme.alpha(Theme.text, 0.72)

                                Behavior on width { Anim { type: Anim.FastSpatial } }
                                Behavior on opacity { Anim { type: Anim.FastEffects } }
                                Behavior on color { ColorAnimation { duration: Theme.animFast } }
                            }

                            MouseArea {
                                id: tileMa
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                                cursorShape: Qt.PointingHandCursor

                                onEntered: {
                                    const sub = dockTile.focused
                                        ? (dockTile.winCount > 1 ? ("Focused · " + dockTile.winCount + " windows") : "Focused · Middle-click new")
                                        : (dockTile.running
                                            ? (dockTile.winCount > 1 ? (dockTile.winCount + " open windows") : "Running · Click to focus")
                                            : "Click to launch");
                                    root.showTooltipFor(dockTile, dockTile.modelData.name, sub);
                                }
                                onExited: root.hideTooltip()
                                onClicked: (mouse) => root.activateDockItem(dockTile.modelData, mouse.button === Qt.MiddleButton)
                            }
                        }
                    }
                }
            }

            // ==================================================================
            // B. EXPANDED CONTENT — VERTICAL RESULTS LIST + BOTTOM SEARCH BAR
            // ==================================================================
            Item {
                id: expandedLayer
                anchors.fill: parent
                opacity: root.expanded ? 1.0 : 0.0
                visible: opacity > 0.01
                enabled: root.expanded

                Behavior on opacity {
                    Anim { type: Anim.FastEffects }
                }

                // 1. Top Filter Pills + Spring Sliding Indicator + Result Count Strip
                Item {
                    id: topStrip
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    anchors.topMargin: 12
                    height: 32

                    Rectangle {
                        id: filterCapsule
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        width: filterRow.implicitWidth + 6
                        height: 30
                        radius: Theme.radiusPill
                        color: Theme.alpha(Theme.surfaceLow, 0.85)
                        border.width: 1
                        border.color: Theme.borderSoft
                        visible: !dispatcher.hasExplicitPrefix

                        // Sliding spring highlight pill tracking active filter tab
                        Rectangle {
                            id: filterSlider
                            readonly property Item activeItem: filterRepeater.count > root.activeFilterIdx
                                ? filterRepeater.itemAt(root.activeFilterIdx) : null
                            x: activeItem ? (activeItem.x + 3) : 3
                            y: 3
                            width: activeItem ? activeItem.width : 48
                            height: parent.height - 6
                            radius: Theme.radiusPill
                            color: Theme.accent
                            z: 0

                            Behavior on x { Anim { type: Anim.SpatialSpring } }
                            Behavior on width { Anim { type: Anim.SpatialSpring } }
                        }

                        Row {
                            id: filterRow
                            anchors.centerIn: parent
                            spacing: 2
                            z: 1

                            Repeater {
                                id: filterRepeater
                                model: root.filterModel

                                Rectangle {
                                    id: fTab
                                    required property var modelData
                                    readonly property bool isActive: !dispatcher.hasExplicitPrefix && dispatcher.filterTab === modelData.id

                                    width: fTabRow.implicitWidth + 16
                                    height: 24
                                    radius: Theme.radiusPill
                                    color: (!isActive && fTabMa.containsMouse) ? Theme.bgHover : "transparent"
                                    scale: fTabMa.pressed ? 0.95 : (fTabMa.containsMouse && !isActive ? 1.03 : 1.0)

                                    Behavior on color { ColorAnimation { duration: Theme.animFast } }
                                    Behavior on scale { Anim { type: Anim.Jiggle } }

                                    Row {
                                        id: fTabRow
                                        anchors.centerIn: parent
                                        spacing: 5

                                        Icon {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: fTab.modelData.icon
                                            size: 11
                                            color: fTab.isActive ? Theme.fgAccent : Theme.accent
                                            Behavior on color { ColorAnimation { duration: Theme.animFast } }
                                        }

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: fTab.modelData.label
                                            font.family: Theme.fontSans
                                            font.pixelSize: 11
                                            font.weight: fTab.isActive ? Font.Bold : Font.DemiBold
                                            color: fTab.isActive ? Theme.fgAccent : Theme.text
                                            Behavior on color { ColorAnimation { duration: Theme.animFast } }
                                        }
                                    }

                                    MouseArea {
                                        id: fTabMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (dispatcher.hasExplicitPrefix)
                                                searchInput.text = dispatcher.searchTerm;
                                            dispatcher.filterTab = fTab.modelData.id;
                                            root.selectedIndex = 0;
                                            searchInput.forceActiveFocus();
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Chip {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        visible: dispatcher.hasExplicitPrefix
                        icon: dispatcher.effectiveMode === "files" ? "󰈔" : (dispatcher.effectiveMode === "run" ? "" : "󱐋")
                        label: dispatcher.effectiveMode === "files" ? "; Files" : (dispatcher.effectiveMode === "run" ? "> Run" : "/ Actions")
                        active: true
                        iconSize: 11
                        fontSize: 11
                        chipHeight: 26
                        padX: 9
                        onClicked: {
                            searchInput.text = "";
                            dispatcher.filterTab = "all";
                            searchInput.forceActiveFocus();
                        }
                    }

                    Rectangle {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        height: 22
                        width: resCountTxt.implicitWidth + 12
                        radius: Theme.radiusPill
                        color: Theme.accentTint
                        border.width: 1
                        border.color: Theme.accentBorder

                        Text {
                            id: resCountTxt
                            anchors.centerIn: parent
                            text: dispatcher.busy ? "..." : String(dispatcher.results.length)
                            font.family: Theme.fontMono
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: Theme.accent
                        }
                    }
                }

                // 2. Scrollable Results List (clipped cleanly above bottom search bar)
                Item {
                    id: listArea
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: topStrip.bottom
                    anchors.bottom: toastBanner.visible ? toastBanner.top : bottomSearchBar.top
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    anchors.topMargin: 10
                    anchors.bottomMargin: 8

                    Text {
                        visible: dispatcher.results.length === 0
                        anchors.centerIn: parent
                        width: parent.width - 24
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        text: dispatcher.emptyHint
                        font.family: Theme.fontSans
                        font.pixelSize: 12
                        color: Theme.subtext
                    }

                    // Smooth tab-filter swap animation (horizontal slide + fade + subtle elastic scale)
                    ParallelAnimation {
                        id: listTabSwap
                        NumberAnimation {
                            target: listTransitionWrap
                            property: "x"
                            from: root._filterSlideDir * 14
                            to: 0
                            duration: Theme.durSpatialSpring
                            easing.type: Easing.OutBack
                            easing.overshoot: 1.15
                        }
                        NumberAnimation {
                            target: listTransitionWrap
                            property: "opacity"
                            from: 0.45
                            to: 1.0
                            duration: Theme.durFastEffects
                            easing.type: Easing.OutCubic
                        }
                        NumberAnimation {
                            target: listTransitionWrap
                            property: "scale"
                            from: 0.98
                            to: 1.0
                            duration: Theme.durPopIn
                            easing.type: Easing.OutBack
                            easing.overshoot: 1.12
                        }
                    }

                    Item {
                        id: listTransitionWrap
                        width: parent.width
                        height: parent.height
                        transformOrigin: Item.Center

                    ListView {
                        id: resultList
                        visible: dispatcher.results.length > 0
                        anchors.fill: parent
                        spacing: 4
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: dispatcher.results

                        delegate: Rectangle {
                            id: rowItem
                            required property var modelData
                            required property int index

                            readonly property bool isSelected: index === root.selectedIndex
                            readonly property bool isArmed: root.armedConfirmId === modelData.id
                            readonly property bool isRun: modelData.kind === "run"

                            width: ListView.view.width
                            height: 50
                            radius: Theme.radius
                            color: isArmed
                                ? Theme.error
                                : (isSelected ? Theme.accent : (rowMa.containsMouse ? Theme.tint10 : "transparent"))
                            border.width: (isSelected || isArmed) ? 0 : (rowMa.containsMouse ? 1 : 0)
                            border.color: Theme.borderSoft
                            scale: rowMa.pressed ? 0.98 : (isSelected ? 1.0 : (rowMa.containsMouse ? 1.01 : 1.0))

                            Behavior on color { ColorAnimation { duration: Theme.animFast } }
                            Behavior on scale { Anim { type: Anim.Jiggle } }

                            Item {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10

                                Rectangle {
                                    id: leadBox
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 34
                                    height: 34
                                    radius: Theme.radiusSm
                                    color: (rowItem.isSelected || rowItem.isArmed)
                                        ? Theme.alpha(rowItem.isArmed ? Theme.fgError : Theme.accentText, 0.16)
                                        : Theme.alpha(Theme.surfaceHigh, 0.80)

                                    Image {
                                        id: rowAppImg
                                        anchors.centerIn: parent
                                        width: 22
                                        height: 22
                                        visible: rowItem.modelData.iconPath !== ""
                                        source: rowItem.modelData.iconPath
                                        sourceSize.width: 44
                                        sourceSize.height: 44
                                        asynchronous: true
                                        smooth: true
                                    }

                                    Icon {
                                        anchors.centerIn: parent
                                        visible: rowItem.modelData.iconPath === "" || rowAppImg.status !== Image.Ready
                                        text: rowItem.modelData.icon || "󰣆"
                                        size: 16
                                        color: rowItem.isArmed
                                            ? Theme.fgError
                                            : (rowItem.isSelected ? Theme.accentText : Theme.accent)
                                    }
                                }

                                Column {
                                    anchors.left: leadBox.right
                                    anchors.leftMargin: 10
                                    anchors.right: rightHint.left
                                    anchors.rightMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 1

                                    Text {
                                        width: parent.width
                                        text: rowItem.isArmed ? ("Confirm " + rowItem.modelData.title + "?") : rowItem.modelData.title
                                        font.family: rowItem.isRun ? Theme.fontMono : Theme.fontSans
                                        font.pixelSize: 13
                                        font.weight: (rowItem.isSelected || rowItem.isRun) ? Font.Bold : Font.DemiBold
                                        color: rowItem.isArmed
                                            ? Theme.fgError
                                            : (rowItem.isSelected ? Theme.accentText : Theme.text)
                                        elide: Text.ElideRight
                                        maximumLineCount: 1
                                    }

                                    Text {
                                        width: parent.width
                                        text: rowItem.isArmed ? "Press Enter again to execute · Esc to cancel" : rowItem.modelData.subtitle
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        color: rowItem.isArmed
                                            ? Theme.alpha(Theme.fgError, 0.85)
                                            : (rowItem.isSelected ? Theme.alpha(Theme.accentText, 0.82) : Theme.inkMuted)
                                        elide: Text.ElideRight
                                        maximumLineCount: 1
                                    }
                                }

                                Rectangle {
                                    id: rightHint
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    height: 22
                                    width: hintTxt.implicitWidth + 12
                                    radius: Theme.radiusPill
                                    color: (rowItem.isSelected || rowItem.isArmed)
                                        ? Theme.alpha(rowItem.isArmed ? Theme.fgError : Theme.accentText, 0.18)
                                        : Theme.alpha(Theme.surfaceHighest, 0.65)
                                    visible: rowItem.isSelected || rowItem.isArmed || rowItem.modelData.badge !== ""

                                    Text {
                                        id: hintTxt
                                        anchors.centerIn: parent
                                        text: (rowItem.isSelected || rowItem.isArmed)
                                            ? root.hintLabelFor(rowItem.modelData, rowItem.isArmed)
                                            : rowItem.modelData.badge
                                        font.family: Theme.fontSans
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                        color: rowItem.isArmed
                                            ? Theme.fgError
                                            : (rowItem.isSelected ? Theme.accentText : Theme.subtext)
                                    }
                                }
                            }

                            MouseArea {
                                id: rowMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onEntered: root.selectedIndex = rowItem.index
                                onClicked: (mouse) => root.runItemAt(rowItem.index, !!(mouse.modifiers & Qt.ShiftModifier))
                            }
                        }
                    }
                    }
                }

                // Optional inline toast banner (e.g. clipboard copy or confirm prompt)
                Rectangle {
                    id: toastBanner
                    visible: root.toastText !== ""
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: bottomSearchBar.top
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    anchors.bottomMargin: 6
                    height: 26
                    radius: Theme.radiusSm
                    color: root.armedConfirmId !== ""
                        ? Theme.alpha(Theme.error, 0.22)
                        : Theme.alpha(Theme.success, 0.18)
                    border.width: 1
                    border.color: root.armedConfirmId !== "" ? Theme.error : Theme.success

                    Text {
                        anchors.centerIn: parent
                        width: parent.width - 16
                        horizontalAlignment: Text.AlignHCenter
                        text: root.toastText
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        color: root.armedConfirmId !== "" ? Theme.error : Theme.success
                        elide: Text.ElideRight
                    }
                }

                // 3. Bottom-Anchored Search Bar (anchored in the exact spot of the collapsed dock pill)
                Rectangle {
                    id: bottomSearchBar
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: root.collapsedH
                    color: Theme.alpha(Theme.surfaceLow, 0.92)

                    // Top hairline divider
                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        height: 1
                        color: searchInput.activeFocus ? Theme.accentBorder : Theme.borderSoft

                        Behavior on color { ColorAnimation { duration: Theme.animFast } }
                    }

                    Item {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 12

                        Icon {
                            id: searchGlyph
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.modeGlyph
                            size: 18
                            color: Theme.accent
                        }

                        TextInput {
                            id: searchInput
                            anchors.left: searchGlyph.right
                            anchors.leftMargin: 10
                            anchors.right: searchTrailing.left
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            font.family: dispatcher.effectiveMode === "run" ? Theme.fontMono : Theme.fontSans
                            font.pixelSize: 14
                            font.weight: Font.Medium
                            color: Theme.text
                            selectionColor: Theme.accent
                            selectedTextColor: Theme.accentText
                            clip: true

                            Keys.onPressed: (ev) => {
                                if (ev.key === Qt.Key_Escape) {
                                    root.handleEscape();
                                    ev.accepted = true;
                                } else if (ev.key === Qt.Key_Down || (ev.key === Qt.Key_J && (ev.modifiers & Qt.ControlModifier))) {
                                    root.moveSelection(1);
                                    ev.accepted = true;
                                } else if (ev.key === Qt.Key_Up || (ev.key === Qt.Key_K && (ev.modifiers & Qt.ControlModifier))) {
                                    root.moveSelection(-1);
                                    ev.accepted = true;
                                } else if (ev.key === Qt.Key_Tab) {
                                    root.cycleModeTab();
                                    ev.accepted = true;
                                } else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) {
                                    const shiftHeld = !!(ev.modifiers & Qt.ShiftModifier);
                                    root.runItemAt(root.selectedIndex, shiftHeld);
                                    ev.accepted = true;
                                } else if ((ev.modifiers & Qt.AltModifier) && ev.key >= Qt.Key_1 && ev.key <= Qt.Key_9) {
                                    root.runItemAt(ev.key - Qt.Key_1, false);
                                    ev.accepted = true;
                                } else if ((ev.modifiers & Qt.ControlModifier) && ev.key === Qt.Key_C && searchInput.selectedText === "") {
                                    const list = dispatcher.results;
                                    if (list && root.selectedIndex >= 0 && root.selectedIndex < list.length) {
                                        if (dispatcher.copyItem(list[root.selectedIndex]))
                                            ev.accepted = true;
                                    }
                                }
                            }

                            Text {
                                visible: searchInput.text === ""
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width
                                text: "Search apps, files (;), cmds (>), actions (/)..."
                                font.family: Theme.fontSans
                                font.pixelSize: 13
                                color: Theme.inkFaint
                                elide: Text.ElideRight
                            }
                        }

                        Row {
                            id: searchTrailing
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 6

                            Chip {
                                visible: searchInput.text !== ""
                                anchors.verticalCenter: parent.verticalCenter
                                icon: "󰅖"
                                chipHeight: 24
                                padX: 6
                                onClicked: {
                                    searchInput.text = "";
                                    searchInput.forceActiveFocus();
                                }
                            }

                            Rectangle {
                                visible: searchInput.text === ""
                                anchors.verticalCenter: parent.verticalCenter
                                height: 22
                                width: escLbl.implicitWidth + 10
                                radius: 6
                                color: Theme.alpha(Theme.surfaceHighest, 0.70)
                                border.width: 1
                                border.color: Theme.borderSoft

                                Text {
                                    id: escLbl
                                    anchors.centerIn: parent
                                    text: "Esc"
                                    font.family: Theme.fontMono
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    color: Theme.inkFaint
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.closeRequested()
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
