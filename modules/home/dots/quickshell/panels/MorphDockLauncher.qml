import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import ".."
import "../ui"
import "../dock"
import "../launcher"
import "../services"

// Material 3 Glass Bottom-Center Unified Morphing Dock, Launcher & Wallpaper Picker.
// Single continuous bottom surface with GPU external ConcaveCorner wings morphing across 3 states:
// - "dock":      floating/flush bottom dock pill (App Drawer + Wallpapers + pinned/open apps).
// - "launcher":  ~440x540 vertical launcher with filter tabs & bottom-anchored search bar.
// - "wallpaper": wide bottom wallpaper drawer (~960x336) with left vertical rail (Carousel | Grid),
//                centered fluid Carousel / scrollable Grid, metadata & bottom filter bar.
// - 180Hz protection: completely unmapped with empty mask under true fullscreen windows.
PanelWindow {
    id: root

    // Unified 3-state mode: "dock" | "launcher" | "wallpaper"
    property string mode: "dock"
    property bool activeExperience: true
    readonly property bool open: root.mode !== "dock"

    signal openLauncherRequested()
    signal openWallpaperRequested()
    signal closeRequested()
    signal actionTriggered(string actionId)

    property int selectedIndex: 0
    property string armedConfirmId: ""
    property bool wipeArmed: false
    property string toastText: ""
    property bool dockRevealed: false
    readonly property bool clipboardModeActive: dispatcher.effectiveMode === "clipboard"

    // Unified Wallpaper Picker state
    property string wpQuery: ""
    property bool wpFavoritesOnly: false
    property int wpColorFilter: -1
    property string wpOrientFilter: "all"
    property int wpSelectedIndex: 0
    readonly property string wpViewMode: Prefs.wallpaperViewMode === "grid" ? "grid" : "carousel"
    readonly property bool wpSlicesMode: Prefs.wallpaperCarouselStyle !== "cards"
    readonly property var wpFiltered: WallpaperService.filterAndSort(WallpaperService.wallpapers, {
        query: root.wpQuery,
        favoritesOnly: root.wpFavoritesOnly,
        favorites: Prefs.favoriteWallpapers,
        colorFilter: root.wpColorFilter,
        orientFilter: root.wpOrientFilter,
        sortMode: Prefs.wallpaperSortMode
    })
    readonly property var wpCurrentItem: (root.wpFiltered.length > 0)
        ? root.wpFiltered[Math.max(0, Math.min(root.wpFiltered.length - 1, root.wpSelectedIndex))]
        : null

    function _resetWpSelectionAndCenter() {
        root.wpSelectedIndex = 0;
        Qt.callLater(function() {
            if (root.wpFiltered.length > 0) {
                if (root.wpViewMode === "carousel")
                    root.centerWpCarousel(0);
                else
                    wpGrid.positionViewAtIndex(0, GridView.Contain);
            }
        });
    }

    onWpFavoritesOnlyChanged: root._resetWpSelectionAndCenter()
    onWpColorFilterChanged: root._resetWpSelectionAndCenter()
    onWpOrientFilterChanged: root._resetWpSelectionAndCenter()

    onWpSlicesModeChanged: {
        if (root.wallpaperActive && root.wpViewMode === "carousel") {
            Qt.callLater(function() {
                root.centerWpCarousel(root.wpSelectedIndex);
            });
        }
    }

    onWpFilteredChanged: {
        if (root.wpFiltered.length <= 0)
            root.wpSelectedIndex = 0;
        else if (root.wpSelectedIndex >= root.wpFiltered.length)
            root.wpSelectedIndex = root.wpFiltered.length - 1;
    }

    function toggleSelectedFavorite() {
        const it = root.wpCurrentItem;
        if (it && it.path)
            WallpaperService.toggleFavorite(it.path);
    }

    // Hover tooltip state for collapsed dock pill
    property bool tooltipVisible: false
    property string tooltipTitle: ""
    property string tooltipSub: ""
    property int tooltipCenterX: 0

    readonly property var wpModeModel: [
        { id: "carousel", label: "Carousel", icon: "󰕬" },
        { id: "grid",     label: "Grid",     icon: "󰕰" }
    ]

    readonly property var filterModel: [
        { id: "all",     label: "All",     icon: "󰍉" },
        { id: "apps",    label: "Apps",    icon: "󰀻" },
        { id: "windows", label: "Windows", icon: "󰖯" },
        { id: "actions", label: "Actions", icon: "󱐋" }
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

    readonly property bool expanded: root.mode !== "dock"
    readonly property bool launcherActive: root.mode === "launcher"
    readonly property bool wallpaperActive: root.mode === "wallpaper"
    readonly property bool smartMode: Prefs.dockPillMode !== "always"
    // 180Hz protection: under true fullscreen on this monitor (when closed), unmap & clear mask
    readonly property bool underFullscreen: HyprService.fullscreenOnScreen(root.screenName) && !root.expanded
    readonly property bool dockHidden: !root.expanded && root.smartMode && !root.dockRevealed
    // Flush bottom-edge docking with external concave wings when top bar is active
    readonly property bool dockedToBottom: !Prefs.barBottom
    readonly property int concaveSize: root.dockedToBottom ? (root.wallpaperActive ? 22 : (root.expanded ? 20 : 16)) : 0

    readonly property int baseBottomMargin: Prefs.barBottom ? (Prefs.barHeight + Prefs.effectiveTopMargin + 10) : 0
    readonly property int collapsedH: 54
    readonly property int collapsedW: Math.max(112, Math.min(root.viewW - 40, Math.round(dockRow.implicitWidth) + 20))
    readonly property int expandedW: Math.min(440, Math.max(340, root.viewW - 32))
    readonly property int expandedH: Math.min(540, Math.max(360, root.viewH - Prefs.barHeight - 52))
    readonly property int wallpaperW: Math.min(1020, Math.max(740, root.viewW - 48))
    readonly property int wallpaperH: root.wpViewMode === "grid"
        ? Math.min(390, Math.max(356, Math.round(root.viewH * 0.36)))
        : Math.min(360, Math.max(336, Math.round(root.viewH * 0.33)))
    readonly property int targetCardW: root.wallpaperActive ? root.wallpaperW : (root.launcherActive ? root.expandedW : root.collapsedW)
    readonly property int targetCardH: root.wallpaperActive ? root.wallpaperH : (root.launcherActive ? root.expandedH : root.collapsedH)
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
        if (m === "clipboard") return "󰅌";
        if (m === "run") return "";
        if (m === "actions") return "󱐋";
        if (m === "files") return "󰈔";
        if (m === "windows") return "󰖯";
        if (m === "apps") return "󰀻";
        return "󰍉";
    }

    function ensurePrefix(prefix) {
        const term = dispatcher.searchTerm;
        if (dispatcher.leadingChar === prefix) {
            searchInput.text = term;
        } else {
            searchInput.text = prefix + term;
        }
        searchInput.cursorPosition = searchInput.text.length;
        root.selectedIndex = 0;
        root.armedConfirmId = "";
        root.wipeArmed = false;
        wipeResetTimer.stop();
        searchInput.forceActiveFocus();
    }

    function openClipboard() {
        root.armedConfirmId = "";
        root.wipeArmed = false;
        wipeResetTimer.stop();
        root.toastText = "";
        root.selectedIndex = 0;
        dispatcher.filterTab = "all";
        searchInput.text = ":";
        searchInput.cursorPosition = 1;
        wpSearchInput.focus = false;
        focusTimer.restart();
    }

    function handleWipeClick() {
        if (!root.wipeArmed) {
            root.wipeArmed = true;
            wipeResetTimer.restart();
            return;
        }
        wipeResetTimer.stop();
        root.wipeArmed = false;
        ClipboardService.wipe();
        root.selectedIndex = 0;
        root.showToast("Clipboard history cleared");
        searchInput.forceActiveFocus();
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
        const pins = (Prefs.dockPinnedIds && Prefs.dockPinnedIds.length > 0)
            ? Prefs.dockPinnedIds
            : Prefs.defaultDockPinnedIds;
        for (let p = 0; p < Math.min(9, pins.length); p++) {
            const pinKey = String(pins[p] || "").trim();
            if (!pinKey)
                continue;
            const slotNum = p + 1;
            if (pinKey.indexOf("custom:") === 0) {
                const payload = pinKey.slice(7);
                const sep = payload.indexOf("|");
                const clsPart = (sep >= 0 ? payload.slice(0, sep) : payload).trim();
                const cmdPart = (sep >= 0 ? payload.slice(sep + 1) : payload).trim();
                if (!cmdPart)
                    continue;
                const ent = resolveEntry(clsPart) || resolveEntry(root.execBasename(cmdPart));
                const mk = entryMatchKeys(ent, clsPart || root.execBasename(cmdPart));
                if (clsPart) {
                    const cn = root.normalizeKey(clsPart);
                    mk[cn] = true;
                }
                items.push({
                    key: "custom:" + slotNum + ":" + root.normalizeKey(clsPart || cmdPart),
                    name: ent ? String(ent.name || clsPart || cmdPart) : (clsPart || cmdPart),
                    iconPath: (ent && ent.icon) ? Quickshell.iconPath(ent.icon, true) : "",
                    fallbackGlyph: "󰏫",
                    entry: ent,
                    customCmd: cmdPart,
                    slotNumber: slotNum,
                    matchKeys: mk,
                    pinned: true,
                    running: false,
                    focused: false,
                    windows: []
                });
                continue;
            }
            const ent = resolveEntry(pinKey);
            if (!ent)
                continue;
            items.push({
                key: root.normalizeKey(ent.id || pinKey),
                name: String(ent.name || pinKey),
                iconPath: ent.icon ? Quickshell.iconPath(ent.icon, true) : "",
                fallbackGlyph: "󰣆",
                entry: ent,
                customCmd: "",
                slotNumber: slotNum,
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
                    customCmd: "",
                    slotNumber: 0,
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

    function _launchDockEntry(item) {
        if (!item)
            return;
        if (item.customCmd && item.customCmd !== "") {
            Quickshell.execDetached(["sh", "-c", item.customCmd]);
        } else if (item.entry) {
            item.entry.execute();
        }
    }

    function activateDockItem(item, middleClick) {
        if (!item) return;
        if (middleClick) {
            root._launchDockEntry(item);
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
        if (Prefs.dockLaunchOnWorkspace && item.pinned && item.slotNumber >= 1 && item.slotNumber <= 9) {
            Quickshell.execDetached(["hyprctl", "dispatch", "workspace", String(item.slotNumber)]);
        }
        root._launchDockEntry(item);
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
        if (root.wipeArmed) {
            root.wipeArmed = false;
            wipeResetTimer.stop();
            return;
        }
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
        if (item.kind === "clipboard") return "↵ Copy";
        if (item.kind === "run" || item.kind === "action") return "↵ Run";
        if (item.kind === "window") return "↵ Focus";
        if (item.kind === "math") return "↵ Copy";
        return "↵ Open";
    }

    function centerWpCarousel(idx) {
        if (root.wpSlicesMode)
            wpSkewedStrip.centerOn(idx);
        else
            wpCarousel.positionViewAtIndex(idx, ListView.Center);
    }

    function jumpWpSelection(targetIdx, triggerLive) {
        const list = root.wpFiltered;
        const n = list.length;
        if (n <= 0)
            return;
        const clamped = Math.max(0, Math.min(n - 1, targetIdx));
        root.wpSelectedIndex = clamped;
        if (root.wpViewMode === "carousel")
            root.centerWpCarousel(clamped);
        else
            wpGrid.positionViewAtIndex(clamped, GridView.Contain);
        if (triggerLive && Prefs.wallpaperLiveReload && list[clamped] && list[clamped].path)
            WallpaperService.previewLive(list[clamped].path);
    }

    function moveWpSelection(delta) {
        const n = root.wpFiltered.length;
        if (n <= 0)
            return;
        const next = (root.wpSelectedIndex + delta + n) % n;
        root.jumpWpSelection(next, true);
    }

    function applySelectedWallpaper() {
        const it = root.wpCurrentItem;
        if (it && it.path) {
            WallpaperService.apply(it.path);
            root.closeRequested();
        }
    }

    function applyRandomWallpaper() {
        const list = root.wpFiltered;
        if (!list || list.length === 0)
            return;
        let idx = Math.floor(Math.random() * list.length);
        if (list.length > 1 && list[idx].path === WallpaperService.activePath)
            idx = (idx + 1) % list.length;
        root.wpSelectedIndex = idx;
        if (root.wpViewMode === "carousel")
            root.centerWpCarousel(idx);
        else
            wpGrid.positionViewAtIndex(idx, GridView.Contain);
        WallpaperService.apply(list[idx].path);
    }

    function syncActiveWallpaperSelection() {
        const list = root.wpFiltered;
        if (!list || list.length === 0) {
            root.wpSelectedIndex = 0;
            return;
        }
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].path === WallpaperService.activePath) {
                root.wpSelectedIndex = i;
                Qt.callLater(function() {
                    if (root.wpViewMode === "carousel")
                        root.centerWpCarousel(root.wpSelectedIndex);
                    else
                        wpGrid.positionViewAtIndex(root.wpSelectedIndex, GridView.Contain);
                });
                return;
            }
        }
        root.wpSelectedIndex = Math.max(0, Math.min(list.length - 1, root.wpSelectedIndex));
    }

    onWpQueryChanged: root.wpSelectedIndex = 0

    onModeChanged: {
        root.tooltipVisible = false;
        if (root.mode === "launcher") {
            root.armedConfirmId = "";
            root.wipeArmed = false;
            wipeResetTimer.stop();
            root.toastText = "";
            root.selectedIndex = 0;
            dispatcher.filterTab = "all";
            searchInput.text = "";
            wpSearchInput.focus = false;
            focusTimer.restart();
        } else if (root.mode === "wallpaper") {
            root.armedConfirmId = "";
            root.wipeArmed = false;
            wipeResetTimer.stop();
            root.toastText = "";
            root.wpQuery = "";
            wpSearchInput.text = "";
            searchInput.focus = false;
            WallpaperService.refresh();
            root.syncActiveWallpaperSelection();
            focusTimer.restart();
        } else {
            WallpaperService.commitLive();
            focusTimer.stop();
            wipeResetTimer.stop();
            root.armedConfirmId = "";
            root.wipeArmed = false;
            root.toastText = "";
            searchInput.focus = false;
            wpSearchInput.focus = false;
            if (root.smartMode) {
                peekHoldTimer.stop();
                root.dockRevealed = dockHoverHandler.hovered || peekEdgeHover.hovered;
            }
        }
    }

    onUnderFullscreenChanged: {
        if (root.underFullscreen) {
            peekHoldTimer.stop();
            root.dockRevealed = false;
            root.tooltipVisible = false;
        }
    }

    onScreenNameChanged: {
        peekHoldTimer.stop();
        root.dockRevealed = false;
        root.tooltipVisible = false;
    }

    onActiveExperienceChanged: {
        if (!root.activeExperience) {
            peekHoldTimer.stop();
            root.dockRevealed = false;
            root.tooltipVisible = false;
        }
    }

    Connections {
        target: HyprService
        function onScreenLockedChanged() {
            if (HyprService.screenLocked) {
                peekHoldTimer.stop();
                root.dockRevealed = false;
                root.tooltipVisible = false;
            }
        }
    }

    Connections {
        target: Prefs
        function onDockPillModeChanged() {
            peekHoldTimer.stop();
            if (Prefs.dockPillMode === "always") {
                root.dockRevealed = false;
            } else if (!root.expanded) {
                root.dockRevealed = dockHoverHandler.hovered || peekEdgeHover.hovered;
            }
        }
        function onWallpaperSortModeChanged() {
            if (root.wallpaperActive)
                root._resetWpSelectionAndCenter();
        }
    }

    Component.onDestruction: {
        focusTimer.stop();
        toastTimer.stop();
        peekHoldTimer.stop();
        wipeResetTimer.stop();
    }

    LauncherDispatcher {
        id: dispatcher
        active: root.launcherActive
        showRestDashboard: false
        query: searchInput.text
        onRequestClose: root.closeRequested()
        onFeedback: (msg) => root.showToast(msg)
        onTriggerAction: (act) => root.actionTriggered(act)
        onResultsChanged: {
            if (dispatcher.effectiveMode === "clipboard") {
                const len = dispatcher.results.length;
                root.selectedIndex = len <= 0 ? 0 : Math.min(root.selectedIndex, len - 1);
            } else {
                root.selectedIndex = 0;
            }
            root.armedConfirmId = "";
        }
    }

    Timer {
        id: focusTimer
        interval: 35
        repeat: false
        onTriggered: {
            if (root.launcherActive)
                searchInput.forceActiveFocus();
            else if (root.wallpaperActive)
                wpSearchInput.forceActiveFocus();
        }
    }

    Timer {
        id: toastTimer
        interval: 2600
        repeat: false
        onTriggered: root.toastText = ""
    }

    Timer {
        id: wipeResetTimer
        interval: 3000
        repeat: false
        onTriggered: root.wipeArmed = false
    }

    Timer {
        id: peekHoldTimer
        interval: 450
        repeat: false
        onTriggered: {
            if (!peekEdgeHover.hovered && !dockHoverHandler.hovered)
                root.dockRevealed = false;
        }
    }

    Binding {
        target: root
        property: "screen"
        value: root.targetScreenObj
        when: root.targetScreenObj !== null
    }

    // Completely unmapped under real fullscreen or when another launcher experience is active
    visible: root.activeExperience && !root.underFullscreen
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
        if (!root.activeExperience || root.underFullscreen)
            return emptyRegion;
        if (root.expanded)
            return fullScreenRegion;
        if (root.dockHidden)
            return peekStripRegion;
        return (root.smartMode || root.dockedToBottom) ? dockHitRegion : dockCardRegion;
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
            width: Math.max(300, Math.min(560, root.collapsedW + 80))
            height: 4
            z: 21

            HoverHandler {
                id: peekEdgeHover
                enabled: root.smartMode && !root.expanded && !root.underFullscreen
                blocking: false
                onHoveredChanged: {
                    if (hovered) {
                        peekHoldTimer.stop();
                        root.dockRevealed = true;
                    } else if (!dockHoverHandler.hovered) {
                        peekHoldTimer.restart();
                    }
                }
            }
        }

        // Passive top-layer hover hit-box covering morphCard + concave wings + bottom edge
        Item {
            id: dockHitBox
            readonly property int wingW: root.dockedToBottom ? root.concaveSize : 0
            readonly property int boxW: Math.round(Math.max(morphCard.width, root.collapsedW)) + wingW * 2
            readonly property int targetTopY: Math.round(stage.height - root.collapsedH - root.baseBottomMargin)
            x: Math.round((stage.width - boxW) / 2)
            y: Math.min(Math.round(morphCard.y), targetTopY)
            width: boxW
            height: Math.max(4, stage.height - y)
            z: 20

            HoverHandler {
                id: dockHoverHandler
                enabled: root.smartMode && !root.expanded && !root.underFullscreen
                blocking: false
                onHoveredChanged: {
                    if (hovered) {
                        peekHoldTimer.stop();
                        root.dockRevealed = true;
                    } else if (!peekEdgeHover.hovered) {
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

        // Two-tier soft shadow following morphCard geometry cleanly (never extends behind ConcaveCorners)
        Rectangle {
            visible: morphCard.opacity > 0.01
            x: morphCard.x - 6
            y: morphCard.y - 2
            width: morphCard.width + 12
            height: Math.max(0, morphCard.height + (root.dockedToBottom ? (2 - leftConcave.height) : 10))
            topLeftRadius: morphCard.topLeftRadius + 5
            topRightRadius: morphCard.topRightRadius + 5
            bottomLeftRadius: root.dockedToBottom ? 0 : (morphCard.bottomLeftRadius + 5)
            bottomRightRadius: root.dockedToBottom ? 0 : (morphCard.bottomRightRadius + 5)
            color: Qt.rgba(0, 0, 0, root.expanded ? 0.28 : 0.20)
            opacity: morphCard.opacity
            z: 1
        }
        Rectangle {
            visible: morphCard.opacity > 0.01
            x: morphCard.x - 2
            y: morphCard.y
            width: morphCard.width + 4
            height: Math.max(0, morphCard.height - (root.dockedToBottom ? leftConcave.height : -4))
            topLeftRadius: morphCard.topLeftRadius + 2
            topRightRadius: morphCard.topRightRadius + 2
            bottomLeftRadius: root.dockedToBottom ? 0 : (morphCard.bottomLeftRadius + 2)
            bottomRightRadius: root.dockedToBottom ? 0 : (morphCard.bottomRightRadius + 2)
            color: Qt.rgba(0, 0, 0, root.expanded ? 0.32 : 0.22)
            opacity: morphCard.opacity
            z: 1
        }

        // External bottom-left & bottom-right concave corners welding morphCard smoothly into bottom edge
        // Exact subpixel abutment to morphCard.x / morphCard.x + morphCard.width eliminates 0.5px hairlines
        ConcaveCorner {
            id: leftConcave
            visible: root.dockedToBottom && morphCard.opacity > 0.01 && !root.underFullscreen
            corner: "bottom-left"
            size: root.concaveSize
            depth: root.concaveSize
            x: morphCard.x - width
            y: morphCard.y + morphCard.height - height
            fillColor: morphCard.color
            strokeColor: morphCard.borderCol
            opacity: morphCard.opacity
            z: 3

            Behavior on size { Anim { type: Anim.SpatialSpring } }
            Behavior on depth { Anim { type: Anim.SpatialSpring } }
        }

        ConcaveCorner {
            id: rightConcave
            visible: root.dockedToBottom && morphCard.opacity > 0.01 && !root.underFullscreen
            corner: "bottom-right"
            size: root.concaveSize
            depth: root.concaveSize
            x: morphCard.x + morphCard.width
            y: morphCard.y + morphCard.height - height
            fillColor: morphCard.color
            strokeColor: morphCard.borderCol
            opacity: morphCard.opacity
            z: 3

            Behavior on size { Anim { type: Anim.SpatialSpring } }
            Behavior on depth { Anim { type: Anim.SpatialSpring } }
        }

        // === THE MORPHING GLASS CONTAINER (Dock Pill <-> Vertical Launcher <-> Wide Wallpaper Drawer) ===
        Rectangle {
            id: morphCard
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: root.dockHidden ? -(root.collapsedH + 22) : root.baseBottomMargin
            width: root.targetCardW
            height: root.targetCardH
            readonly property int topRad: root.expanded ? (Theme.radius + 8) : (root.dockedToBottom ? 22 : Math.round(root.collapsedH / 2))
            readonly property int botRad: root.dockedToBottom ? 0 : (root.expanded ? (Theme.radius + 8) : Math.round(root.collapsedH / 2))
            property color borderCol: root.expanded ? Theme.pillBorder : Theme.border
            topLeftRadius: topRad
            topRightRadius: topRad
            bottomLeftRadius: botRad
            bottomRightRadius: botRad
            color: root.expanded
                ? Theme.alpha(Theme.mix(Theme.surfaceContainer, Theme.primaryContainer, 0.07), 0.94)
                : Theme.pillBg
            border.width: root.dockedToBottom ? 0 : 1
            border.color: morphCard.borderCol
            opacity: root.dockHidden ? 0.0 : 1.0
            clip: true
            z: 3

            Behavior on width {
                Anim { type: root.expanded ? Anim.SpatialSpring : Anim.FastSpatial; duration: root.expanded ? Theme.durSpatialSpring : Theme.animExit }
            }
            Behavior on height {
                Anim { type: root.expanded ? Anim.SpatialSpring : Anim.FastSpatial; duration: root.expanded ? Theme.durSpatialSpring : Theme.animExit }
            }
            Behavior on topLeftRadius { Anim { type: Anim.FastSpatial } }
            Behavior on topRightRadius { Anim { type: Anim.FastSpatial } }
            Behavior on bottomLeftRadius { Anim { type: Anim.FastSpatial } }
            Behavior on bottomRightRadius { Anim { type: Anim.FastSpatial } }
            Behavior on anchors.bottomMargin {
                Anim { type: root.dockHidden ? Anim.Emphasized : Anim.SpatialSpring }
            }
            Behavior on opacity {
                Anim { type: root.dockHidden ? Anim.Emphasized : Anim.FastEffects }
            }
            Behavior on color {
                ColorAnimation { duration: Theme.animFast }
            }
            Behavior on borderCol {
                ColorAnimation { duration: Theme.animFast }
            }

            // Swallow clicks inside the morphing card so backdrop doesn't close it
            MouseArea {
                anchors.fill: parent
            }

            // Continuous open vector border when flush-docked: stops cleanly at the exact top of
            // leftConcave and rightConcave so zero straight vertical line cuts through the concave curve
            Shape {
                id: dockedBorder
                anchors.fill: parent
                visible: root.dockedToBottom && morphCard.width > 8 && morphCard.height > 8 && morphCard.opacity > 0.01
                antialiasing: true
                preferredRendererType: Shape.CurveRenderer
                z: 9

                readonly property real w: morphCard.width
                readonly property real h: morphCard.height
                readonly property real cs: Math.min(Math.max(0, leftConcave.height), Math.max(0, h - 2))
                readonly property real tr: Math.max(0, Math.min(morphCard.topLeftRadius, w / 2 - 1, Math.max(0, h - cs - 1)))

                ShapePath {
                    fillColor: "transparent"
                    strokeColor: morphCard.borderCol
                    strokeWidth: 1
                    capStyle: ShapePath.FlatCap

                    startX: 0.5
                    startY: Math.max(dockedBorder.tr, dockedBorder.h - dockedBorder.cs)
                    PathLine { x: 0.5; y: dockedBorder.tr }
                    PathArc {
                        x: dockedBorder.tr
                        y: 0.5
                        radiusX: Math.max(0.5, dockedBorder.tr - 0.5)
                        radiusY: Math.max(0.5, dockedBorder.tr - 0.5)
                        direction: PathArc.Clockwise
                    }
                    PathLine { x: Math.max(dockedBorder.tr, dockedBorder.w - dockedBorder.tr); y: 0.5 }
                    PathArc {
                        x: dockedBorder.w - 0.5
                        y: dockedBorder.tr
                        radiusX: Math.max(0.5, dockedBorder.tr - 0.5)
                        radiusY: Math.max(0.5, dockedBorder.tr - 0.5)
                        direction: PathArc.Clockwise
                    }
                    PathLine { x: dockedBorder.w - 0.5; y: Math.max(dockedBorder.tr, dockedBorder.h - dockedBorder.cs) }
                }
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

                                // Discreet numeric shortcut badge showing real slot number (1-9 for Super + Alt + 1..9)
                                Rectangle {
                                    visible: Prefs.dockShortcutBadges && !!dockTile.modelData.pinned && dockTile.modelData.slotNumber >= 1 && dockTile.modelData.slotNumber <= 9
                                    anchors.top: parent.top
                                    anchors.right: parent.right
                                    anchors.topMargin: -2
                                    anchors.rightMargin: -2
                                    width: 13
                                    height: 13
                                    radius: 4
                                    color: dockTile.focused ? Theme.accent : Theme.alpha(Theme.surface, 0.88)
                                    border.width: 1
                                    border.color: dockTile.focused ? Theme.accent : Theme.borderSoft

                                    Text {
                                        anchors.centerIn: parent
                                        text: String(dockTile.modelData.slotNumber)
                                        font.family: Theme.fontMono
                                        font.pixelSize: 9
                                        font.weight: Font.Bold
                                        color: dockTile.focused ? Theme.fgAccent : Theme.subtext
                                    }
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
                                    const sn = dockTile.modelData.slotNumber || 0;
                                    const bindHint = (!!dockTile.modelData.pinned && sn >= 1 && sn <= 9)
                                        ? (" · Super+Alt+" + sn) : "";
                                    const sub = (dockTile.focused
                                        ? (dockTile.winCount > 1 ? ("Focused · " + dockTile.winCount + " windows") : "Focused · Middle-click new")
                                        : (dockTile.running
                                            ? (dockTile.winCount > 1 ? (dockTile.winCount + " open windows") : "Running · Click to focus")
                                            : "Click to launch")) + bindHint;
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
            // B. EXPANDED CONTENT — VERTICAL LAUNCHER (RESULTS + BOTTOM SEARCH)
            // ==================================================================
            Item {
                id: expandedLayer
                anchors.fill: parent
                opacity: root.launcherActive ? 1.0 : 0.0
                visible: opacity > 0.01
                enabled: root.launcherActive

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
                        icon: dispatcher.effectiveMode === "clipboard"
                            ? "󰅌"
                            : (dispatcher.effectiveMode === "files" ? "󰈔" : (dispatcher.effectiveMode === "run" ? "" : "󱐋"))
                        label: dispatcher.effectiveMode === "clipboard"
                            ? ": Clipboard"
                            : (dispatcher.effectiveMode === "files" ? "; Files" : (dispatcher.effectiveMode === "run" ? "> Run" : "/ Actions"))
                        active: true
                        iconSize: 11
                        fontSize: 11
                        chipHeight: 26
                        padX: 9
                        onClicked: {
                            root.wipeArmed = false;
                            wipeResetTimer.stop();
                            searchInput.text = "";
                            dispatcher.filterTab = "all";
                            searchInput.forceActiveFocus();
                        }
                    }

                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6

                        Chip {
                            visible: dispatcher.effectiveMode === "clipboard" && dispatcher.results.length > 0
                            anchors.verticalCenter: parent.verticalCenter
                            icon: root.wipeArmed ? "󰀦" : "󰆴"
                            label: root.wipeArmed ? "Confirm?" : "Wipe"
                            danger: root.wipeArmed
                            active: root.wipeArmed
                            iconSize: 11
                            fontSize: 10
                            chipHeight: 24
                            padX: 8
                            onClicked: root.handleWipeClick()
                        }

                        Rectangle {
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
                            easing.type: Theme.bounceIntensity > 0.001 ? Easing.OutBack : Easing.OutCubic
                            easing.overshoot: Theme.overshootSpatial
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
                            easing.type: Theme.bounceIntensity > 0.001 ? Easing.OutBack : Easing.OutCubic
                            easing.overshoot: Theme.overshootPopIn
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
                            readonly property bool isClip: modelData.kind === "clipboard"
                            readonly property var clipEntry: isClip && modelData.payload ? modelData.payload.entry : null
                            readonly property bool isClipImage: !!(clipEntry && clipEntry.isImage)
                            readonly property bool isClipPinned: !!(clipEntry && clipEntry.pinned)
                            readonly property string clipThumbSrc: isClipImage ? ClipboardService.thumbSourceFor(clipEntry) : ""

                            Component.onCompleted: {
                                if (rowItem.isClipImage && rowItem.clipEntry)
                                    ClipboardService.ensureThumb(rowItem.clipEntry);
                            }
                            onClipEntryChanged: {
                                if (rowItem.isClipImage && rowItem.clipEntry)
                                    ClipboardService.ensureThumb(rowItem.clipEntry);
                            }

                            width: ListView.view.width
                            height: isClipImage ? 76 : (isClip ? 54 : 50)
                            radius: Theme.radius
                            color: isArmed
                                ? Theme.error
                                : (isSelected ? Theme.accent : (rowMa.containsMouse ? Theme.tint10 : "transparent"))
                            border.width: (isSelected || isArmed) ? 0 : (rowMa.containsMouse ? 1 : 0)
                            border.color: Theme.borderSoft
                            scale: rowMa.pressed ? 0.98 : (isSelected ? 1.0 : (rowMa.containsMouse ? 1.01 : 1.0))

                            Behavior on color { ColorAnimation { duration: Theme.animFast } }
                            Behavior on scale { Anim { type: Anim.Jiggle } }

                            MouseArea {
                                id: rowMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onEntered: root.selectedIndex = rowItem.index
                                onClicked: (mouse) => root.runItemAt(rowItem.index, !!(mouse.modifiers & Qt.ShiftModifier))
                            }

                            Item {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10

                                // Lazy rounded image thumbnail for clipboard image entries (Qt6 MultiEffect)
                                RoundedArt {
                                    id: clipThumbArt
                                    visible: rowItem.isClipImage
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 92
                                    height: 58
                                    radius: Theme.radiusSm
                                    source: rowItem.clipThumbSrc
                                    fallbackIcon: "󰋩"
                                    iconSize: 18
                                    maxSourceWidth: 220
                                    maxSourceHeight: 120
                                    borderColor: rowItem.isSelected ? Theme.alpha(Theme.accentText, 0.35) : Theme.borderSoft
                                }

                                Rectangle {
                                    id: leadBox
                                    visible: !rowItem.isClipImage
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 34
                                    height: 34
                                    radius: Theme.radiusSm
                                    color: (rowItem.isSelected || rowItem.isArmed)
                                        ? Theme.alpha(rowItem.isArmed ? Theme.fgError : Theme.accentText, 0.16)
                                        : (rowItem.isClipPinned ? Theme.accentTint : Theme.alpha(Theme.surfaceHigh, 0.80))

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
                                    anchors.left: rowItem.isClipImage ? clipThumbArt.right : leadBox.right
                                    anchors.leftMargin: 10
                                    anchors.right: rowItem.isClip ? clipActionsRow.left : rightHint.left
                                    anchors.rightMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 2

                                    Text {
                                        width: parent.width
                                        text: rowItem.isArmed ? ("Confirm " + rowItem.modelData.title + "?") : rowItem.modelData.title
                                        font.family: rowItem.isRun ? Theme.fontMono : Theme.fontSans
                                        font.pixelSize: rowItem.isClip ? 12 : 13
                                        font.weight: (rowItem.isSelected || rowItem.isRun) ? Font.Bold : Font.DemiBold
                                        color: rowItem.isArmed
                                            ? Theme.fgError
                                            : (rowItem.isSelected ? Theme.accentText : Theme.text)
                                        elide: Text.ElideRight
                                        wrapMode: rowItem.isClip && !rowItem.isClipImage ? Text.Wrap : Text.NoWrap
                                        maximumLineCount: rowItem.isClip && !rowItem.isClipImage ? 2 : 1
                                    }

                                    Row {
                                        visible: rowItem.isClipImage || rowItem.isClipPinned || !rowItem.isClip
                                        width: parent.width
                                        spacing: 6

                                        Rectangle {
                                            visible: rowItem.isClipPinned
                                            anchors.verticalCenter: parent.verticalCenter
                                            height: 16
                                            width: pinBadgeTxt.implicitWidth + 8
                                            radius: Theme.radiusPill
                                            color: rowItem.isSelected
                                                ? Theme.alpha(Theme.accentText, 0.22)
                                                : Theme.accentTint

                                            Text {
                                                id: pinBadgeTxt
                                                anchors.centerIn: parent
                                                text: "Pinned"
                                                font.family: Theme.fontSans
                                                font.pixelSize: 9
                                                font.weight: Font.Bold
                                                color: rowItem.isSelected ? Theme.accentText : Theme.accent
                                            }
                                        }

                                        Rectangle {
                                            visible: rowItem.isClipImage && rowItem.modelData.badge !== ""
                                            anchors.verticalCenter: parent.verticalCenter
                                            height: 16
                                            width: dimBadgeTxt.implicitWidth + 8
                                            radius: Theme.radiusPill
                                            color: rowItem.isSelected
                                                ? Theme.alpha(Theme.accentText, 0.20)
                                                : Theme.alpha(Theme.surfaceHighest, 0.78)

                                            Text {
                                                id: dimBadgeTxt
                                                anchors.centerIn: parent
                                                text: rowItem.modelData.badge
                                                font.family: Theme.fontMono
                                                font.pixelSize: 9
                                                font.weight: Font.Bold
                                                color: rowItem.isSelected ? Theme.accentText : Theme.subtext
                                            }
                                        }

                                        Text {
                                            visible: !rowItem.isClip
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
                                }

                                Row {
                                    id: clipActionsRow
                                    visible: rowItem.isClip
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 4
                                    z: 2

                                    Chip {
                                        icon: "󰐃"
                                        active: rowItem.isClipPinned
                                        chipHeight: 24
                                        padX: 6
                                        iconSize: 12
                                        onClicked: {
                                            dispatcher.togglePinClipboardItem(rowItem.modelData);
                                            searchInput.forceActiveFocus();
                                        }
                                    }

                                    Chip {
                                        icon: "󰆴"
                                        danger: true
                                        chipHeight: 24
                                        padX: 6
                                        iconSize: 12
                                        onClicked: {
                                            dispatcher.deleteClipboardItem(rowItem.modelData);
                                            searchInput.forceActiveFocus();
                                        }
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
                                    visible: !rowItem.isClip && (rowItem.isSelected || rowItem.isArmed || rowItem.modelData.badge !== "")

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

                // 3. Bottom-Anchored Search Bar (transparent so morphCard flows seamlessly into ConcaveCorners)
                Rectangle {
                    id: bottomSearchBar
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: root.collapsedH
                    color: "transparent"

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
                                } else if ((ev.modifiers & Qt.ControlModifier) && ev.key === Qt.Key_P && dispatcher.effectiveMode === "clipboard") {
                                    const list = dispatcher.results;
                                    if (list && root.selectedIndex >= 0 && root.selectedIndex < list.length) {
                                        if (dispatcher.togglePinClipboardItem(list[root.selectedIndex]))
                                            ev.accepted = true;
                                    }
                                } else if (ev.key === Qt.Key_Delete && dispatcher.effectiveMode === "clipboard" && ((ev.modifiers & Qt.ShiftModifier) || (searchInput.selectedText === "" && searchInput.cursorPosition === searchInput.text.length))) {
                                    const list = dispatcher.results;
                                    if (list && root.selectedIndex >= 0 && root.selectedIndex < list.length) {
                                        if (dispatcher.deleteClipboardItem(list[root.selectedIndex]))
                                            ev.accepted = true;
                                    }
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
                                text: "Search apps, files (;), cmds (>), actions (/), clip (:)..."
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

                            Chip {
                                anchors.verticalCenter: parent.verticalCenter
                                icon: "󰅌"
                                active: dispatcher.effectiveMode === "clipboard"
                                chipHeight: 24
                                padX: 7
                                onClicked: root.ensurePrefix(":")
                            }

                            Chip {
                                anchors.verticalCenter: parent.verticalCenter
                                icon: "󰸉"
                                chipHeight: 24
                                padX: 7
                                onClicked: root.openWallpaperRequested()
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

            // ==================================================================
            // C. EXPANDED CONTENT — UNIFIED WIDE WALLPAPER PICKER
            // ==================================================================
            Item {
                id: wallpaperLayer
                anchors.fill: parent
                opacity: root.wallpaperActive ? 1.0 : 0.0
                visible: opacity > 0.01
                enabled: root.wallpaperActive

                Behavior on opacity {
                    Anim { type: Anim.FastEffects }
                }

                // Main upper area: Narrow Left Vertical Rail + Centered Carousel / Grid Viewport
                Item {
                    id: wpMainArea
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.bottom: wpBottomBar.top
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    anchors.topMargin: 14
                    anchors.bottomMargin: 10

                    // Narrow left vertical mode rail (Carousel | Grid + Favs, Live, Random & Refresh)
                    Column {
                        id: wpLeftRail
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: 112
                        spacing: 7

                        // Vertical rounded pill selector with gliding active highlight
                        Rectangle {
                            id: wpModeRail
                            width: parent.width
                            height: 76
                            radius: Theme.radius + 2
                            color: Theme.alpha(Theme.surfaceLow, 0.88)
                            border.width: 1
                            border.color: Theme.borderSoft

                            Rectangle {
                                x: 4
                                y: root.wpViewMode === "grid" ? 40 : 4
                                width: parent.width - 8
                                height: 32
                                radius: Theme.radiusPill
                                color: Theme.accent

                                Behavior on y { Anim { type: Anim.SpatialSpring } }
                            }

                            Column {
                                anchors.fill: parent
                                anchors.margins: 4
                                spacing: 4

                                Repeater {
                                    model: root.wpModeModel

                                    Rectangle {
                                        id: wpModeTab
                                        required property var modelData
                                        readonly property bool isActive: root.wpViewMode === modelData.id

                                        width: parent.width
                                        height: 32
                                        radius: Theme.radiusPill
                                        color: (!isActive && wpTabMa.containsMouse) ? Theme.bgHover : "transparent"
                                        scale: wpTabMa.pressed ? 0.96 : (wpTabMa.containsMouse && !isActive ? 1.03 : 1.0)

                                        Behavior on color { ColorAnimation { duration: Theme.animFast } }
                                        Behavior on scale { Anim { type: Anim.Jiggle } }

                                        Row {
                                            anchors.centerIn: parent
                                            spacing: 6

                                            Icon {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: wpModeTab.modelData.icon
                                                size: 12
                                                color: wpModeTab.isActive ? Theme.fgAccent : Theme.subtext
                                                Behavior on color { ColorAnimation { duration: Theme.animFast } }
                                            }

                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: wpModeTab.modelData.label
                                                font.family: Theme.fontSans
                                                font.pixelSize: 11
                                                font.weight: wpModeTab.isActive ? Font.Bold : Font.Medium
                                                color: wpModeTab.isActive ? Theme.fgAccent : Theme.text
                                                Behavior on color { ColorAnimation { duration: Theme.animFast } }
                                            }
                                        }

                                        MouseArea {
                                            id: wpTabMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                Prefs.set("wallpaperViewMode", wpModeTab.modelData.id);
                                                wpSearchInput.forceActiveFocus();
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Compact Favorites, Live-Reload, Random & Refresh actions
                        Chip {
                            width: parent.width
                            icon: "󰓎"
                            label: "Favs · " + WallpaperService.favoriteCount
                            active: root.wpFavoritesOnly
                            chipHeight: 28
                            fontSize: 11
                            padX: 10
                            onClicked: root.wpFavoritesOnly = !root.wpFavoritesOnly
                        }

                        Chip {
                            width: parent.width
                            icon: Prefs.wallpaperLiveReload ? "󱐋" : "󰏤"
                            label: Prefs.wallpaperLiveReload ? "Live: On" : "Live: Off"
                            active: Prefs.wallpaperLiveReload
                            chipHeight: 28
                            fontSize: 11
                            padX: 10
                            onClicked: Prefs.set("wallpaperLiveReload", !Prefs.wallpaperLiveReload)
                        }

                        Chip {
                            width: parent.width
                            icon: "󰒟"
                            label: "Random"
                            chipHeight: 28
                            fontSize: 11
                            padX: 10
                            onClicked: root.applyRandomWallpaper()
                        }

                        Chip {
                            width: parent.width
                            icon: "󰑐"
                            label: WallpaperService.scanning ? "Scanning" : "Refresh"
                            chipHeight: 28
                            fontSize: 11
                            padX: 10
                            onClicked: WallpaperService.refresh()
                        }
                    }

                    // Right Preview Stage (Compact Color/Sort Filter Bar + Carousel & Grid)
                    Item {
                        id: wpPreviewStage
                        anchors.left: wpLeftRail.right
                        anchors.leftMargin: 14
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        clip: true

                        WallpaperFilterBar {
                            id: wpFilterBar
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            colorFilter: root.wpColorFilter
                            orientFilter: root.wpOrientFilter
                            sortMode: Prefs.wallpaperSortMode
                            onColorSelected: (bucket) => {
                                root.wpColorFilter = bucket;
                                wpSearchInput.forceActiveFocus();
                            }
                            onOrientCycled: {
                                root.wpOrientFilter = WallpaperService.cycleOrientMode(root.wpOrientFilter);
                                wpSearchInput.forceActiveFocus();
                            }
                            onSortCycled: (delta) => {
                                Prefs.set("wallpaperSortMode", WallpaperService.cycleSortMode(Prefs.wallpaperSortMode, delta));
                                wpSearchInput.forceActiveFocus();
                            }
                        }

                        Item {
                            id: wpStageContent
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: wpFilterBar.bottom
                            anchors.topMargin: 6
                            anchors.bottom: parent.bottom

                            Text {
                                visible: root.wpFiltered.length === 0
                                anchors.centerIn: parent
                                text: WallpaperService.scanning
                                    ? "Scanning wallpapers..."
                                    : (root.wpFavoritesOnly
                                        ? "No favorite wallpapers match · click ★ or press F to favorite"
                                        : ((root.wpColorFilter !== -1 || root.wpOrientFilter !== "all")
                                            ? "No wallpapers match active color/shape filters"
                                            : ("No wallpapers found in " + Prefs.wallpaperDir)))
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                color: Theme.subtext
                            }

                            // MODE 1: CENTERED FLUID CAROUSEL + METADATA FOOTER
                            Item {
                                id: carouselPane
                                anchors.fill: parent
                                opacity: (root.wpViewMode === "carousel" && root.wpFiltered.length > 0) ? 1.0 : 0.0
                                visible: opacity > 0.01
                                enabled: root.wpViewMode === "carousel"

                            Behavior on opacity { Anim { type: Anim.FastEffects } }

                            SkewedWallpaperStrip {
                                id: wpSkewedStrip
                                anchors.fill: parent
                                visible: root.wpSlicesMode
                                enabled: root.wpSlicesMode
                                active: root.wallpaperActive && root.wpViewMode === "carousel" && root.wpSlicesMode
                                items: root.wpFiltered
                                selectedIndex: root.wpSelectedIndex
                                activeBadgeText: "󰄬 On this desktop"
                                edgeFadeColor: morphCard.color
                                onWheelStep: (delta) => root.moveWpSelection(delta)
                                onItemFocused: (idx) => root.jumpWpSelection(idx, true)
                                onItemActivated: (idx, path) => {
                                    WallpaperService.apply(path);
                                    root.closeRequested();
                                }
                            }

                            ListView {
                                id: wpCarousel
                                visible: !root.wpSlicesMode
                                enabled: !root.wpSlicesMode
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.bottom: wpMetaBar.top
                                anchors.bottomMargin: 8
                                orientation: ListView.Horizontal
                                spacing: 16
                                clip: true
                                currentIndex: root.wpSelectedIndex
                                preferredHighlightBegin: Math.max(0, Math.round((width - 296) / 2))
                                preferredHighlightEnd: Math.max(296, Math.round((width + 296) / 2))
                                highlightRangeMode: ListView.StrictlyEnforceRange
                                highlightMoveDuration: Prefs.animSpeed === "off" ? 0 : Math.max(140, Math.round(240 * Theme.animScale))
                                boundsBehavior: Flickable.StopAtBounds
                                cacheBuffer: 660
                                model: (root.wallpaperActive && root.wpViewMode === "carousel" && !root.wpSlicesMode) ? root.wpFiltered : []

                                MouseArea {
                                    anchors.fill: parent
                                    acceptedButtons: Qt.NoButton
                                    onWheel: (wheel) => {
                                        const d = wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x;
                                        if (d > 0)
                                            root.moveWpSelection(-1);
                                        else if (d < 0)
                                            root.moveWpSelection(1);
                                    }
                                }

                                delegate: Item {
                                    id: carItem
                                    required property var modelData
                                    required property int index

                                    readonly property bool isSelected: carItem.index === root.wpSelectedIndex
                                    readonly property bool isDesktop: carItem.modelData.path === WallpaperService.activePath

                                    width: 296
                                    height: wpCarousel.height
                                    z: carItem.isSelected ? 4 : (carItemMa.containsMouse ? 2 : 1)

                                    // Crisp subtle accent halo around centered selected card
                                    Rectangle {
                                        anchors.centerIn: cardRect
                                        width: cardRect.width + 6
                                        height: cardRect.height + 6
                                        radius: cardRect.radius + 3
                                        color: "transparent"
                                        border.width: 2
                                        border.color: Theme.alpha(Theme.accent, carItem.isSelected ? 0.34 : 0.0)
                                        scale: cardRect.scale

                                        Behavior on border.color { ColorAnimation { duration: 150 } }
                                    }

                                    Rectangle {
                                        id: cardRect
                                        anchors.centerIn: parent
                                        width: parent.width
                                        height: Math.max(114, parent.height - 14)
                                        radius: Theme.radius + 2
                                        color: Theme.surfaceHigh
                                        border.width: carItem.isSelected ? 2 : (carItem.isDesktop ? 2 : 1)
                                        border.color: carItem.isSelected ? Theme.accent
                                            : (carItem.isDesktop ? Theme.secondary : Theme.borderSoft)
                                        scale: carItem.isSelected ? (carItemMa.pressed ? 0.97 : 1.0) : (carItemMa.containsMouse ? 0.90 : 0.83)
                                        opacity: carItem.isSelected ? 1.0 : (carItemMa.containsMouse ? 0.86 : 0.56)
                                        clip: true

                                        Behavior on scale {
                                            NumberAnimation {
                                                duration: Prefs.animSpeed === "off" ? 0 : Math.round(220 * Theme.animScale)
                                                easing.type: Easing.OutQuint
                                            }
                                        }
                                        Behavior on opacity {
                                            NumberAnimation {
                                                duration: Prefs.animSpeed === "off" ? 0 : Math.round(180 * Theme.animScale)
                                                easing.type: Easing.OutCubic
                                            }
                                        }
                                        Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

                                        RoundedArt {
                                            anchors.fill: parent
                                            anchors.margins: 2
                                            radius: Math.max(0, parent.radius - 2)
                                            borderWidth: 0
                                            color: Theme.surfaceHigh
                                            fallbackIcon: "󰸉"
                                            iconSize: 24
                                            maxSourceWidth: 520
                                            maxSourceHeight: 300
                                            source: "file://" + (carItem.modelData.thumb || carItem.modelData.path)
                                        }

                                        MouseArea {
                                            id: carItemMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (carItem.index !== root.wpSelectedIndex) {
                                                    root.jumpWpSelection(carItem.index, false);
                                                }
                                                WallpaperService.apply(carItem.modelData.path);
                                            }
                                        }

                                        // Discreet 1-click favorite star (isolated MouseArea so it never triggers apply)
                                        Rectangle {
                                            readonly property bool isFav: WallpaperService.isFavorite(carItem.modelData.path)
                                            anchors.top: parent.top
                                            anchors.left: parent.left
                                            anchors.margins: 8
                                            width: 24
                                            height: 24
                                            radius: 12
                                            z: 6
                                            visible: isFav || carItem.isSelected || carItemMa.containsMouse || carFavMa.containsMouse
                                            color: isFav ? Theme.alpha(Theme.surface, 0.88) : Theme.alpha(Theme.surface, 0.72)
                                            border.width: 1
                                            border.color: isFav ? Theme.warning : (carFavMa.containsMouse ? Theme.accentBorder : Theme.borderSoft)
                                            scale: carFavMa.pressed ? 0.88 : (carFavMa.containsMouse ? 1.10 : 1.0)

                                            Behavior on scale {
                                                NumberAnimation {
                                                    duration: Prefs.animSpeed === "off" ? 0 : Math.round(120 * Theme.animScale)
                                                    easing.type: Easing.OutCubic
                                                }
                                            }

                                            Icon {
                                                anchors.centerIn: parent
                                                text: parent.isFav ? "󰓎" : "󰓒"
                                                size: 13
                                                color: parent.isFav ? Theme.warning : Theme.text
                                            }

                                            MouseArea {
                                                id: carFavMa
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: WallpaperService.toggleFavorite(carItem.modelData.path)
                                            }
                                        }
                                    }
                                }
                            }

                            // Carousel Footer Metadata: Filename + Counter (12 / 43) + On this desktop badge
                            Item {
                                id: wpMetaBar
                                visible: !root.wpSlicesMode
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                height: 26

                                Row {
                                    anchors.centerIn: parent
                                    spacing: 10

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: root.wpCurrentItem ? (root.wpCurrentItem.name || "") : ""
                                        font.family: Theme.fontSans
                                        font.pixelSize: 13
                                        font.weight: Font.Bold
                                        color: Theme.text
                                        elide: Text.ElideRight
                                        width: Math.min(implicitWidth, Math.max(120, wpMetaBar.width - 240))
                                    }

                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        height: 20
                                        width: wpCounterTxt.implicitWidth + 12
                                        radius: Theme.radiusPill
                                        color: Theme.alpha(Theme.surfaceHighest, 0.72)
                                        border.width: 1
                                        border.color: Theme.borderSoft

                                        Text {
                                            id: wpCounterTxt
                                            anchors.centerIn: parent
                                            text: root.wpFiltered.length > 0
                                                ? ((root.wpSelectedIndex + 1) + " / " + root.wpFiltered.length)
                                                : "0 / 0"
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                            font.weight: Font.Bold
                                            color: Theme.subtext
                                        }
                                    }

                                    Rectangle {
                                        visible: root.wpCurrentItem !== null && root.wpCurrentItem.path === WallpaperService.activePath
                                        anchors.verticalCenter: parent.verticalCenter
                                        height: 20
                                        width: desktopBadgeTxt.implicitWidth + 14
                                        radius: Theme.radiusPill
                                        color: Theme.accentTint
                                        border.width: 1
                                        border.color: Theme.accentBorder

                                        Text {
                                            id: desktopBadgeTxt
                                            anchors.centerIn: parent
                                            text: "󰄬 On this desktop"
                                            font.family: Theme.fontSans
                                            font.pixelSize: 10
                                            font.weight: Font.Bold
                                            color: Theme.accent
                                        }
                                    }
                                }
                            }
                        }

                        // MODE 2: CLEAN SCROLLABLE GRID
                        GridView {
                            id: wpGrid
                            anchors.fill: parent
                            opacity: (root.wpViewMode === "grid" && root.wpFiltered.length > 0) ? 1.0 : 0.0
                            visible: opacity > 0.01
                            enabled: root.wpViewMode === "grid"
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            cacheBuffer: 280
                            readonly property int cols: Math.max(3, Math.floor(Math.max(1, width) / 184))
                            cellWidth: Math.floor(width / cols)
                            cellHeight: Math.round(cellWidth * 0.64)
                            model: (root.wallpaperActive && root.wpViewMode === "grid") ? root.wpFiltered : []

                            Behavior on opacity { Anim { type: Anim.FastEffects } }

                            delegate: Item {
                                id: wpGridTile
                                required property var modelData
                                required property int index

                                readonly property bool isDesktop: wpGridTile.modelData.path === WallpaperService.activePath
                                readonly property bool isFocused: wpGridTile.index === root.wpSelectedIndex || wpGridMa.containsMouse

                                width: wpGrid.cellWidth
                                height: wpGrid.cellHeight

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 5
                                    radius: Theme.radiusSm + 2
                                    color: Theme.surfaceHigh
                                    border.width: wpGridTile.isFocused ? 2 : (wpGridTile.isDesktop ? 2 : 1)
                                    border.color: wpGridTile.isFocused ? Theme.accent
                                        : (wpGridTile.isDesktop ? Theme.secondary : Theme.borderSoft)
                                    scale: wpGridMa.pressed ? 0.96 : (wpGridTile.isFocused ? 1.03 : 1.0)
                                    clip: true

                                    Behavior on scale { Anim { type: Anim.Jiggle } }
                                    Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

                                    RoundedArt {
                                        anchors.fill: parent
                                        anchors.margins: 2
                                        radius: Math.max(0, parent.radius - 2)
                                        borderWidth: 0
                                        color: Theme.surfaceHigh
                                        fallbackIcon: "󰸉"
                                        iconSize: 20
                                        maxSourceWidth: 320
                                        maxSourceHeight: 200
                                        source: "file://" + (wpGridTile.modelData.thumb || wpGridTile.modelData.path)
                                    }

                                    // Grid star toggle (placed above grid MouseArea via z)
                                    Rectangle {
                                        readonly property bool isFav: WallpaperService.isFavorite(wpGridTile.modelData.path)
                                        anchors.top: parent.top
                                        anchors.left: parent.left
                                        anchors.margins: 6
                                        width: 22
                                        height: 22
                                        radius: 11
                                        z: 8
                                        visible: isFav || wpGridTile.isFocused || wpGridFavMa.containsMouse
                                        color: isFav ? Theme.alpha(Theme.surface, 0.90) : Theme.alpha(Theme.surface, 0.72)
                                        border.width: 1
                                        border.color: isFav ? Theme.warning : (wpGridFavMa.containsMouse ? Theme.accentBorder : Theme.borderSoft)

                                        Icon {
                                            anchors.centerIn: parent
                                            text: parent.isFav ? "󰓎" : "󰓒"
                                            size: 12
                                            color: parent.isFav ? Theme.warning : Theme.text
                                        }

                                        MouseArea {
                                            id: wpGridFavMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: WallpaperService.toggleFavorite(wpGridTile.modelData.path)
                                        }
                                    }

                                    Rectangle {
                                        visible: wpGridTile.isDesktop
                                        anchors.top: parent.top
                                        anchors.right: parent.right
                                        anchors.margins: 6
                                        height: 18
                                        width: gDeskLbl.implicitWidth + 10
                                        radius: Theme.radiusPill
                                        color: Theme.alpha(Theme.surface, 0.90)
                                        border.width: 1
                                        border.color: Theme.secondary

                                        Text {
                                            id: gDeskLbl
                                            anchors.centerIn: parent
                                            text: "󰄬 Active"
                                            font.family: Theme.fontSans
                                            font.pixelSize: 9
                                            font.weight: Font.Bold
                                            color: Theme.secondary
                                        }
                                    }

                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        anchors.leftMargin: 2
                                        anchors.rightMargin: 2
                                        anchors.bottomMargin: 2
                                        height: 22
                                        bottomLeftRadius: Math.max(0, parent.radius - 2)
                                        bottomRightRadius: Math.max(0, parent.radius - 2)
                                        color: Theme.alpha(Theme.surface, 0.84)

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.leftMargin: 7
                                            anchors.rightMargin: 7
                                            text: wpGridTile.modelData.name || ""
                                            font.family: Theme.fontSans
                                            font.pixelSize: 10
                                            font.weight: wpGridTile.isFocused ? Font.Bold : Font.Medium
                                            color: wpGridTile.isFocused ? Theme.accent : Theme.text
                                            elide: Text.ElideRight
                                        }
                                    }

                                    MouseArea {
                                        id: wpGridMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onEntered: root.wpSelectedIndex = wpGridTile.index
                                        onClicked: WallpaperService.apply(wpGridTile.modelData.path)
                                    }
                                }
                            }
                        }
                        }
                    }
                }

                // Unified Bottom Bar (transparent so morphCard flows seamlessly into ConcaveCorners)
                Rectangle {
                    id: wpBottomBar
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: root.collapsedH
                    color: "transparent"

                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        height: 1
                        color: wpSearchInput.activeFocus ? Theme.accentBorder : Theme.borderSoft
                        Behavior on color { ColorAnimation { duration: Theme.animFast } }
                    }

                    Item {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12

                        Chip {
                            id: wpBackBtn
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "󰁍"
                            label: "Launcher"
                            chipHeight: 30
                            fontSize: 11
                            padX: 10
                            onClicked: root.openLauncherRequested()
                        }

                        Icon {
                            id: wpSearchIcon
                            anchors.left: wpBackBtn.right
                            anchors.leftMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            text: "󰸉"
                            size: 16
                            color: Theme.accent
                        }

                        TextInput {
                            id: wpSearchInput
                            anchors.left: wpSearchIcon.right
                            anchors.leftMargin: 8
                            anchors.right: wpRightCtrls.left
                            anchors.rightMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            font.family: Theme.fontSans
                            font.pixelSize: 14
                            font.weight: Font.Medium
                            color: Theme.text
                            selectionColor: Theme.accent
                            selectedTextColor: Theme.accentText
                            clip: true
                            onTextChanged: root.wpQuery = text

                            Keys.onPressed: (ev) => {
                                const emptyQuery = wpSearchInput.text === "";
                                if (ev.key === Qt.Key_Escape) {
                                    if (!emptyQuery) {
                                        wpSearchInput.text = "";
                                    } else {
                                        WallpaperService.commitLive();
                                        root.closeRequested();
                                    }
                                    ev.accepted = true;
                                } else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) {
                                    root.applySelectedWallpaper();
                                    ev.accepted = true;
                                } else if ((ev.modifiers & Qt.ShiftModifier) && emptyQuery && ev.key === Qt.Key_Left) {
                                    root.wpColorFilter = WallpaperService.cycleColorFilter(root.wpColorFilter, -1);
                                    ev.accepted = true;
                                } else if ((ev.modifiers & Qt.ShiftModifier) && emptyQuery && ev.key === Qt.Key_Right) {
                                    root.wpColorFilter = WallpaperService.cycleColorFilter(root.wpColorFilter, 1);
                                    ev.accepted = true;
                                } else if ((ev.modifiers & Qt.AltModifier) && ev.key === Qt.Key_Left) {
                                    Prefs.set("wallpaperSortMode", WallpaperService.cycleSortMode(Prefs.wallpaperSortMode, -1));
                                    ev.accepted = true;
                                } else if ((ev.modifiers & Qt.AltModifier) && ev.key === Qt.Key_Right) {
                                    Prefs.set("wallpaperSortMode", WallpaperService.cycleSortMode(Prefs.wallpaperSortMode, 1));
                                    ev.accepted = true;
                                } else if (ev.key === Qt.Key_Left || (emptyQuery && ev.key === Qt.Key_H)) {
                                    root.moveWpSelection(-1);
                                    ev.accepted = true;
                                } else if (ev.key === Qt.Key_Right || (emptyQuery && ev.key === Qt.Key_L)) {
                                    root.moveWpSelection(1);
                                    ev.accepted = true;
                                } else if (ev.key === Qt.Key_Home && (emptyQuery || (ev.modifiers & Qt.ControlModifier))) {
                                    root.jumpWpSelection(0, true);
                                    ev.accepted = true;
                                } else if (ev.key === Qt.Key_End && (emptyQuery || (ev.modifiers & Qt.ControlModifier))) {
                                    root.jumpWpSelection(root.wpFiltered.length - 1, true);
                                    ev.accepted = true;
                                } else if ((emptyQuery && ev.key === Qt.Key_F) || ((ev.modifiers & Qt.ControlModifier) && ev.key === Qt.Key_F)) {
                                    root.toggleSelectedFavorite();
                                    ev.accepted = true;
                                } else if ((emptyQuery && ev.key === Qt.Key_R) || ev.key === Qt.Key_F5 || ((ev.modifiers & Qt.ControlModifier) && ev.key === Qt.Key_R)) {
                                    WallpaperService.refresh();
                                    ev.accepted = true;
                                } else if (ev.key === Qt.Key_Down) {
                                    root.moveWpSelection(root.wpViewMode === "grid" ? wpGrid.cols : 1);
                                    ev.accepted = true;
                                } else if (ev.key === Qt.Key_Up) {
                                    root.moveWpSelection(root.wpViewMode === "grid" ? -wpGrid.cols : -1);
                                    ev.accepted = true;
                                }
                            }

                            Text {
                                visible: wpSearchInput.text === ""
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width
                                text: "Filter wallpapers... (←/→ · Shift+←/→ color · Alt+←/→ sort · f fav)"
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                color: Theme.inkFaint
                                elide: Text.ElideRight
                            }
                        }

                        Row {
                            id: wpRightCtrls
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 6

                            Chip {
                                visible: wpSearchInput.text !== ""
                                anchors.verticalCenter: parent.verticalCenter
                                icon: "󰅖"
                                chipHeight: 26
                                padX: 7
                                onClicked: {
                                    wpSearchInput.text = "";
                                    wpSearchInput.forceActiveFocus();
                                }
                            }

                            Chip {
                                anchors.verticalCenter: parent.verticalCenter
                                icon: "󰅖"
                                chipHeight: 30
                                padX: 9
                                onClicked: root.closeRequested()
                            }
                        }
                    }
                }
            }
        }
    }
}
