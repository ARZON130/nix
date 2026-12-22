pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland

Singleton {
    id: root

    readonly property var workspaces: Hyprland.workspaces ? Hyprland.workspaces.values : []
    readonly property var monitors: Hyprland.monitors ? Hyprland.monitors.values : []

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
