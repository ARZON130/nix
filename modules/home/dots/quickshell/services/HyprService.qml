pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import ".."

// Event-driven Hyprland state bridge.
// Uses an async, non-overlapping `hyprctl clients -j` Process triggered strictly by
// Hyprland.rawEvent with debounce instead of Quickshell's built-in Hyprland client IPC
// (which hits a SIGSEGV in Qt 6.11.3 Qt::endPropertyUpdateGroup during early-init).
Singleton {
    id: root

    readonly property var workspaces: Hyprland.workspaces ? Hyprland.workspaces.values : []
    readonly property var monitors: Hyprland.monitors ? Hyprland.monitors.values : []

    // Plain JS objects parsed from `hyprctl clients -j` (mapped windows only)
    property var clients: []
    property string activeAddress: ""
    property string _eventActiveClass: ""
    property string _eventActiveTitle: ""
    property bool _hasLiveFocusEvent: false
    property bool screenLocked: false
    property bool _pendingClientsRefresh: false
    property int _fsRev: 0
    property var _urgentWsMap: ({})

    // Hyprspace plugin state (detected once at startup & on configreloaded; zero idle polling)
    property bool hyprspaceLoaded: false
    property bool hyprspaceOpen: false
    property double _hyprspaceOpenedAtMs: 0

    signal configReloaded()

    function normalizeAddress(addr) {
        const s = String(addr || "").trim().toLowerCase();
        if (!s || s === "0x0")
            return "";
        return s.indexOf("0x") === 0 ? s : ("0x" + s);
    }

    function setScreenLocked(locked) {
        const next = !!locked;
        if (root.screenLocked === next)
            return;
        root.screenLocked = next;
        if (!next) {
            // Restore fresh state right after unlocking / DPMS wake
            clientsDebounce.restart();
            monWsDebounce.restart();
        } else {
            if (root.hyprspaceOpen)
                root.closeHyprspace();
            clientsDebounce.stop();
            monWsDebounce.stop();
            root._pendingClientsRefresh = false;
        }
    }

    function _colorToHyprRgba(col, alphaHex) {
        const c = Qt.color(col);
        const r = Math.max(0, Math.min(255, Math.round(c.r * 255))).toString(16).padStart(2, "0");
        const g = Math.max(0, Math.min(255, Math.round(c.g * 255))).toString(16).padStart(2, "0");
        const b = Math.max(0, Math.min(255, Math.round(c.b * 255))).toString(16).padStart(2, "0");
        return "rgba(" + r + g + b + alphaHex + ")";
    }

    function syncHyprspaceTheme() {
        if (!root.hyprspaceLoaded)
            return;
        const batch = [
            "keyword plugin:overview:panelColor " + root._colorToHyprRgba(Theme.bg, "e8"),
            "keyword plugin:overview:panelBorderColor " + root._colorToHyprRgba(Theme.outline, "55"),
            "keyword plugin:overview:workspaceActiveBackground " + root._colorToHyprRgba(Theme.surfaceHigh, "cc"),
            "keyword plugin:overview:workspaceActiveBorder " + root._colorToHyprRgba(Theme.accent, "ff"),
            "keyword plugin:overview:workspaceInactiveBackground " + root._colorToHyprRgba(Theme.surface, "99"),
            "keyword plugin:overview:workspaceInactiveBorder " + root._colorToHyprRgba(Theme.surfaceHighest, "99")
        ].join("; ");
        Quickshell.execDetached(["hyprctl", "--batch", batch]);
    }

    function _bumpFocusHistory(normAddr) {
        const list = root.clients || [];
        let target = null;
        for (let i = 0; i < list.length; i++) {
            const c = list[i];
            if (c && c._normAddr === normAddr) {
                target = c;
                break;
            }
        }
        if (!target)
            return false;
        const prevId = (typeof target.focusHistoryID === "number") ? target.focusHistoryID : 9999;
        if (prevId !== 0) {
            for (let j = 0; j < list.length; j++) {
                const c = list[j];
                if (!c || c === target)
                    continue;
                if (typeof c.focusHistoryID === "number" && c.focusHistoryID < prevId)
                    c.focusHistoryID += 1;
            }
            target.focusHistoryID = 0;
        }
        root._fsRev += 1;
        return true;
    }

    function refreshPlugins() {
        if (pluginsProc.running)
            return;
        pluginsProc.running = true;
    }

    function openHyprspace() {
        if (!root.hyprspaceLoaded || root.screenLocked || HardwareService.gameMode)
            return false;
        root._hyprspaceOpenedAtMs = Date.now();
        root.hyprspaceOpen = true;
        hyprspaceGuardTimer.restart();
        Hyprland.dispatch("overview:open");
        return true;
    }

    function closeHyprspace() {
        hyprspaceGuardTimer.stop();
        root.hyprspaceOpen = false;
        if (root.hyprspaceLoaded)
            Hyprland.dispatch("overview:close");
    }

    function toggleHyprspace() {
        if (root.hyprspaceOpen) {
            root.closeHyprspace();
            return true;
        }
        return root.openHyprspace();
    }

    function _maybeClearHyprspaceFromEvent() {
        if (!root.hyprspaceOpen)
            return;
        // Brief 260ms open-grace prevents Hyprspace's own focus release on open from clearing state
        if ((Date.now() - root._hyprspaceOpenedAtMs) < 260)
            return;
        hyprspaceGuardTimer.stop();
        root.hyprspaceOpen = false;
    }

    function refreshClients() {
        if (root.screenLocked)
            return;
        if (clientsProc.running) {
            root._pendingClientsRefresh = true;
            return;
        }
        root._pendingClientsRefresh = false;
        clientsProc.running = true;
    }

    Component.onCompleted: {
        root.refreshPlugins();
    }

    readonly property string focusedMonitorName: {
        for (let i = 0; i < root.monitors.length; i++) {
            const m = root.monitors[i];
            if (m && m.focused)
                return m.name;
        }
        return root.monitors.length > 0 && root.monitors[0] ? root.monitors[0].name : "";
    }

    readonly property var activeClient: {
        void root._fsRev;
        const list = root.clients || [];
        const targetAddr = root.activeAddress;
        if (targetAddr !== "") {
            for (let i = 0; i < list.length; i++) {
                const c = list[i];
                if (c && c._normAddr === targetAddr)
                    return c;
            }
            return null;
        }
        if (root._hasLiveFocusEvent)
            return null;
        for (let j = 0; j < list.length; j++) {
            const c = list[j];
            if (c && c.focusHistoryID === 0)
                return c;
        }
        return null;
    }

    readonly property bool activeFullscreen: {
        void root._fsRev;
        const c = root.activeClient;
        if (!c)
            return false;
        return Number(c.fullscreen || 0) !== 0;
    }

    readonly property string activeWindowClass: {
        const c = root.activeClient;
        if (c) {
            const cls = String(c.class || c.initialClass || c.title || "").trim();
            if (cls !== "")
                return cls;
        }
        if (root._eventActiveClass !== "")
            return root._eventActiveClass;
        return "Desktop";
    }

    readonly property string activeWindowTitle: {
        const c = root.activeClient;
        if (c) {
            const title = String(c.title || c.class || "").trim();
            if (title !== "")
                return title;
        }
        if (root._eventActiveTitle !== "")
            return root._eventActiveTitle;
        return root.activeWindowClass;
    }

    // Per-monitor true fullscreen check (bit 2 of Hyprland's fullscreen mode, excluding maximized mode 1).
    // Respects special workspaces covering a normal workspace on the same monitor.
    function fullscreenOnScreen(screenName) {
        void root._fsRev;
        const name = String(screenName || "");
        if (!name)
            return false;
        let mon = null;
        for (let i = 0; i < root.monitors.length; i++) {
            const m = root.monitors[i];
            if (m && m.name === name) {
                mon = m;
                break;
            }
        }
        if (!mon)
            return false;

        const list = root.clients || [];
        const ipc = mon.lastIpcObject || {};
        const special = ipc.specialWorkspace;
        const specialName = (special && special.name) ? String(special.name) : "";
        if (specialName !== "") {
            for (let s = 0; s < list.length; s++) {
                const sc = list[s];
                if (!sc || !sc.workspace)
                    continue;
                if (String(sc.workspace.name || "") !== specialName)
                    continue;
                if ((Number(sc.fullscreen || 0) & 2) !== 0)
                    return true;
            }
            return false;
        }

        const ws = mon.activeWorkspace;
        if (!ws)
            return false;
        const wsId = ws.id;
        for (let k = 0; k < list.length; k++) {
            const c = list[k];
            if (!c || !c.workspace)
                continue;
            if (Number(c.workspace.id) !== wsId)
                continue;
            if ((Number(c.fullscreen || 0) & 2) !== 0)
                return true;
        }
        return false;
    }

    function clientsOnWorkspace(wsId) {
        void root._fsRev;
        const out = [];
        const list = root.clients || [];
        for (let i = 0; i < list.length; i++) {
            const c = list[i];
            if (!c || !c.workspace)
                continue;
            if (Number(c.workspace.id) === wsId)
                out.push(c);
        }
        return out;
    }

    function clientsByClass(className) {
        void root._fsRev;
        const q = String(className || "").trim().toLowerCase();
        if (!q)
            return [];
        const out = [];
        const list = root.clients || [];
        for (let i = 0; i < list.length; i++) {
            const c = list[i];
            if (!c)
                continue;
            const cls = String(c.class || c.initialClass || "").trim().toLowerCase();
            if (cls === q)
                out.push(c);
        }
        return out;
    }

    function specialClients() {
        void root._fsRev;
        const out = [];
        const list = root.clients || [];
        for (let i = 0; i < list.length; i++) {
            const c = list[i];
            if (!c || !c.workspace)
                continue;
            const id = Number(c.workspace.id || 0);
            const name = String(c.workspace.name || "");
            if (id < 0 || name.indexOf("special:") === 0)
                out.push(c);
        }
        return out;
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (!event || root.screenLocked)
                return;
            const name = String(event.name || "");
            const data = String(event.data || "");

            if (name === "configreloaded") {
                if (root.hyprspaceOpen)
                    root.hyprspaceOpen = false;
                pluginsRefreshDebounce.restart();
                root.configReloaded();
                return;
            }

            if (name === "urgent") {
                const addr = root.normalizeAddress(data);
                if (addr !== "") {
                    const list = root.clients || [];
                    for (let i = 0; i < list.length; i++) {
                        const c = list[i];
                        if (c && c._normAddr === addr && c.workspace && Number(c.workspace.id) > 0) {
                            const wid = Number(c.workspace.id);
                            if (wid !== root.activeWorkspaceId) {
                                const nextU = {};
                                for (const k in root._urgentWsMap)
                                    nextU[k] = root._urgentWsMap[k];
                                nextU[wid] = true;
                                root._urgentWsMap = nextU;
                            }
                            break;
                        }
                    }
                }
                return;
            }

            if (name === "workspace" || name === "workspacev2") {
                const rawId = name === "workspacev2" ? data.split(",")[0] : data;
                const wid = parseInt(rawId, 10) || 0;
                if (wid > 0 && root._urgentWsMap && root._urgentWsMap[wid]) {
                    const nextU = {};
                    for (const k in root._urgentWsMap) {
                        if (Number(k) !== wid)
                            nextU[k] = root._urgentWsMap[k];
                    }
                    root._urgentWsMap = nextU;
                }
            }

            if (name === "activewindowv2") {
                root._hasLiveFocusEvent = true;
                root.activeAddress = root.normalizeAddress(data);
                if (root.activeAddress === "") {
                    root._eventActiveClass = "";
                    root._eventActiveTitle = "";
                }
                root._maybeClearHyprspaceFromEvent();
                // Avoid spawning `hyprctl clients -j` on every hover/focus switch when client is already cached;
                // update focusHistoryID in-memory and refresh only if the focused window is not yet known.
                if (root.activeAddress !== "" && !root._bumpFocusHistory(root.activeAddress))
                    clientsDebounce.restart();
                return;
            }

            if (name === "activewindow") {
                const comma = data.indexOf(",");
                if (comma >= 0) {
                    root._eventActiveClass = data.slice(0, comma).trim();
                    root._eventActiveTitle = data.slice(comma + 1).trim();
                } else {
                    root._eventActiveClass = "";
                    root._eventActiveTitle = "";
                }
                root._maybeClearHyprspaceFromEvent();
                if (root.clients.length === 0 && (root._eventActiveClass !== "" || root._eventActiveTitle !== ""))
                    clientsDebounce.restart();
                return;
            }

            switch (name) {
            case "openwindow":
            case "closewindow":
                root._maybeClearHyprspaceFromEvent();
                clientsDebounce.restart();
                break;
            case "movewindow":
            case "movewindowv2":
            case "windowtitle":
            case "windowtitlev2":
            case "changefloatingmode":
            case "minimized":
            case "pin":
                clientsDebounce.restart();
                break;
            case "fullscreen":
            case "workspace":
            case "workspacev2":
            case "focusedmon":
            case "focusedmonv2":
            case "moveworkspace":
            case "moveworkspacev2":
            case "activespecial":
            case "activespecialv2":
                root._maybeClearHyprspaceFromEvent();
                clientsDebounce.restart();
                monWsDebounce.restart();
                break;
            }
        }
    }

    Timer {
        id: clientsDebounce
        interval: 70
        repeat: false
        onTriggered: root.refreshClients()
    }

    Timer {
        id: monWsDebounce
        interval: 80
        repeat: false
        onTriggered: {
            if (root.screenLocked)
                return;
            Hyprland.refreshMonitors();
            Hyprland.refreshWorkspaces();
        }
    }

    Timer {
        id: pluginsRefreshDebounce
        interval: 220
        repeat: false
        onTriggered: root.refreshPlugins()
    }

    Timer {
        id: hyprspaceThemeDebounce
        interval: 120
        repeat: false
        onTriggered: root.syncHyprspaceTheme()
    }

    // One-shot fail-safe (zero idle cost when closed): guarantees WidgetLayer never stays
    // hidden if Hyprspace is dismissed on an empty workspace via Esc without an IPC focus event.
    Timer {
        id: hyprspaceGuardTimer
        interval: 12000
        repeat: false
        onTriggered: {
            if (root.hyprspaceOpen)
                root.hyprspaceOpen = false;
        }
    }

    Connections {
        target: Theme
        function onAccentChanged() { hyprspaceThemeDebounce.restart(); }
        function onBgChanged() { hyprspaceThemeDebounce.restart(); }
        function onPaletteLoadedChanged() { hyprspaceThemeDebounce.restart(); }
    }

    Connections {
        target: HardwareService
        function onGameModeChanged() {
            if (HardwareService.gameMode && root.hyprspaceOpen)
                root.closeHyprspace();
        }
    }

    Process {
        id: pluginsProc
        command: ["hyprctl", "plugins", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                const loaded = text.toLowerCase().indexOf("hyprspace") !== -1;
                root.hyprspaceLoaded = loaded;
                if (!loaded && root.hyprspaceOpen)
                    root.hyprspaceOpen = false;
                if (loaded)
                    hyprspaceThemeDebounce.restart();
            }
        }
    }

    Process {
        id: clientsProc
        command: ["hyprctl", "clients", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = text.trim();
                if (!raw) {
                    root.clients = [];
                    root._fsRev += 1;
                    return;
                }
                try {
                    const parsed = JSON.parse(raw);
                    if (Array.isArray(parsed)) {
                        const clean = [];
                        for (let i = 0; i < parsed.length; i++) {
                            const c = parsed[i];
                            if (!c || c.mapped === false)
                                continue;
                            c._normAddr = root.normalizeAddress(c.address);
                            clean.push(c);
                        }
                        root.clients = clean;
                        root._fsRev += 1;
                    }
                } catch (e) {
                }
            }
        }
        onExited: {
            if (root._pendingClientsRefresh && !root.screenLocked) {
                root._pendingClientsRefresh = false;
                clientsDebounce.restart();
            }
        }
    }

    function focusWindow(addr) {
        const a = root.normalizeAddress(addr);
        if (!a)
            return;
        Hyprland.dispatch("focuswindow address:" + a);
    }

    function closeWindow(addr) {
        const a = root.normalizeAddress(addr);
        if (!a)
            return;
        Hyprland.dispatch("closewindow address:" + a);
    }

    function toggleSpecial(name) {
        const clean = String(name || "term").replace(/^special:/, "");
        Hyprland.dispatch("togglespecialworkspace " + clean);
    }

    readonly property int activeWorkspaceId: {
        let fallback = 1;
        for (let i = 0; i < root.workspaces.length; i++) {
            const ws = root.workspaces[i];
            if (!ws || ws.id <= 0)
                continue;
            if (ws.focused)
                return ws.id;
            if (ws.active)
                fallback = ws.id;
        }
        return fallback;
    }

    readonly property var occupiedMap: {
        const m = ({});
        for (let i = 0; i < root.workspaces.length; i++) {
            const ws = root.workspaces[i];
            if (ws && ws.id > 0)
                m[ws.id] = true;
        }
        return m;
    }

    function isOccupied(wsId) {
        return root.occupiedMap[wsId] === true;
    }

    function isUrgent(wsId) {
        if (root._urgentWsMap && root._urgentWsMap[wsId] === true)
            return true;
        for (let i = 0; i < root.workspaces.length; i++) {
            const ws = root.workspaces[i];
            if (ws && ws.id === wsId && ws.urgent === true)
                return true;
        }
        return false;
    }

    function workspaceOnScreen(screenName) {
        for (let i = 0; i < root.monitors.length; i++) {
            const mon = root.monitors[i];
            if (mon && mon.name === screenName && mon.activeWorkspace)
                return mon.activeWorkspace.id;
        }
        return root.activeWorkspaceId;
    }

    function focusWorkspace(wsId) {
        Hyprland.dispatch("workspace " + wsId);
    }

    function stepWorkspace(delta) {
        Hyprland.dispatch(delta > 0 ? "workspace m+1" : "workspace m-1");
    }

    function dispatch(cmd) {
        Hyprland.dispatch(cmd);
    }
}
