pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland

Singleton {
    id: root

    readonly property var workspaces: Hyprland.workspaces ? Hyprland.workspaces.values : []
    readonly property var monitors: Hyprland.monitors ? Hyprland.monitors.values : []
    readonly property var toplevels: Hyprland.toplevels ? Hyprland.toplevels.values : []

    readonly property string focusedMonitorName: {
        for (let i = 0; i < root.monitors.length; i++) {
            const m = root.monitors[i];
            if (m && m.focused)
                return m.name;
        }
        return root.monitors.length > 0 && root.monitors[0] ? root.monitors[0].name : "";
    }

    property int _fsRev: 0

    readonly property bool activeFullscreen: {
        void root._fsRev;
        const t = Hyprland.activeToplevel;
        if (!t || !t.lastIpcObject)
            return false;
        return !!t.lastIpcObject.fullscreen;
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

        const ipc = mon.lastIpcObject || {};
        const special = ipc.specialWorkspace;
        const specialName = (special && special.name) ? String(special.name) : "";
        if (specialName !== "") {
            for (let s = 0; s < root.toplevels.length; s++) {
                const st = root.toplevels[s];
                if (!st) continue;
                const sws = st.workspace || (st.lastIpcObject ? st.lastIpcObject.workspace : null);
                if (!sws || String(sws.name || "") !== specialName)
                    continue;
                const stipc = st.lastIpcObject || {};
                if ((Number(stipc.fullscreen) & 2) !== 0)
                    return true;
            }
            return false;
        }

        const ws = mon.activeWorkspace;
        if (!ws)
            return false;
        const wsId = ws.id;
        for (let k = 0; k < root.toplevels.length; k++) {
            const t = root.toplevels[k];
            if (!t) continue;
            const tid = t.workspace ? t.workspace.id : (t.lastIpcObject && t.lastIpcObject.workspace ? t.lastIpcObject.workspace.id : 0);
            if (tid !== wsId)
                continue;
            const tipc = t.lastIpcObject || {};
            if ((Number(tipc.fullscreen) & 2) !== 0)
                return true;
        }
        return false;
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            switch (event.name) {
            case "fullscreen":
            case "openwindow":
            case "closewindow":
            case "movewindowv2":
            case "activewindowv2":
            case "workspacev2":
            case "focusedmonv2":
            case "activespecial":
            case "activespecialv2":
                fsRefreshTimer.restart();
                break;
            }
        }
    }

    Timer {
        id: fsRefreshTimer
        interval: 80
        repeat: false
        onTriggered: {
            Hyprland.refreshMonitors();
            Hyprland.refreshWorkspaces();
            Hyprland.refreshToplevels();
            fsSettleTimer.restart();
        }
    }

    Timer {
        id: fsSettleTimer
        interval: 160
        repeat: false
        onTriggered: root._fsRev += 1
    }

    function toplevelsOnWorkspace(wsId) {
        const list = [];
        for (let i = 0; i < root.toplevels.length; i++) {
            const t = root.toplevels[i];
            if (!t)
                continue;
            const id = t.workspace ? t.workspace.id : (t.lastIpcObject && t.lastIpcObject.workspace ? t.lastIpcObject.workspace.id : 0);
            if (id === wsId)
                list.push(t);
        }
        return list;
    }

    function specialToplevels() {
        const list = [];
        for (let i = 0; i < root.toplevels.length; i++) {
            const t = root.toplevels[i];
            if (!t)
                continue;
            const ws = t.workspace || (t.lastIpcObject ? t.lastIpcObject.workspace : null);
            const id = ws ? ws.id : 0;
            const name = ws && ws.name ? String(ws.name) : "";
            if (id < 0 || name.indexOf("special:") === 0)
                list.push(t);
        }
        return list;
    }

    function focusWindow(addr) {
        if (!addr)
            return;
        const a = String(addr);
        Hyprland.dispatch("focuswindow address:" + (a.indexOf("0x") === 0 ? a : ("0x" + a)));
    }

    function closeWindow(addr) {
        if (!addr)
            return;
        const a = String(addr);
        Hyprland.dispatch("closewindow address:" + (a.indexOf("0x") === 0 ? a : ("0x" + a)));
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

    readonly property string activeWindowClass: {
        const t = Hyprland.activeToplevel;
        if (!t)
            return "Desktop";
        const o = t.lastIpcObject;
        const cls = (t.wayland && t.wayland.appId) || (o && o.class) || t.title || "Desktop";
        return String(cls).trim() !== "" ? String(cls) : "Desktop";
    }

    readonly property string activeWindowTitle: {
        const t = Hyprland.activeToplevel;
        if (!t)
            return "Desktop";
        const title = t.title || root.activeWindowClass;
        return String(title).trim() !== "" ? String(title) : "Desktop";
    }

    function isOccupied(wsId) {
        return root.occupiedMap[wsId] === true;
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
