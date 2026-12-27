pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import ".."

// Strictly on-demand live Hyprland keybind catalog backed by `hyprctl binds -j`.
// - Zero boot or idle cost: only queries Hyprland when ensureLoaded() / refresh() is called.
// - Automatically refreshes on HyprService.configReloaded ONLY if already loaded.
// - Collapses repetitive numeric (1..9 / 1..0) and directional (H/J/K/L, Arrows) bind families
//   into scannable <1–9>, <1–0>, and <Direction> rows while preserving native bindd descriptions.
Singleton {
    id: root

    property bool loaded: false
    property bool loading: false
    property int rawCount: 0
    property int collapsedCount: 0
    property var items: []          // [{ id, category, keys, keysText, desc, submap }]
    property var categories: []     // [{ name, count, items }]

    readonly property var categoryOrder: [
        "Apps & Shell",
        "Windows & Layout",
        "Workspaces",
        "Screenshots & Recording",
        "Media & Audio",
        "Devices & Share",
        "System"
    ]

    function ensureLoaded() {
        if (!root.loaded && !root.loading)
            root.refresh();
    }

    function refresh() {
        if (bindsProc.running)
            return;
        root.loading = true;
        bindsProc.running = true;
    }

    // Decode Hyprland XKB modmask bitmask: 64=Super, 4=Ctrl, 8=Alt, 1=Shift
    function decodeModifiers(modmask) {
        const m = Math.round(Number(modmask) || 0);
        const out = [];
        if ((m & 64) !== 0) out.push("Super");
        if ((m & 4) !== 0)  out.push("Ctrl");
        if ((m & 8) !== 0)  out.push("Alt");
        if ((m & 1) !== 0)  out.push("Shift");
        return out;
    }

    function friendlyKey(rawKey, keycode) {
        const k = String(rawKey || "").trim();
        if (k === "") {
            const code = Math.round(Number(keycode) || 0);
            if (code === 49) return "'";
            if (code === 34) return "´";
            if (code === 48) return "~";
            if (code > 0) return "Key " + code;
            return "";
        }
        if (k === "Return") return "Enter";
        if (k === "space") return "Space";
        if (k === "Escape") return "Esc";
        if (k === "BackSpace") return "Bksp";
        if (k === "Tab") return "Tab";
        if (k === "Print") return "Print";
        if (k === "bracketleft") return "[";
        if (k === "bracketright") return "]";
        if (k === "comma") return ",";
        if (k === "period") return ".";
        if (k === "slash") return "/";
        if (k === "minus") return "-";
        if (k === "equal") return "=";
        if (k === "Caps_Lock") return "Caps";
        if (k === "Num_Lock") return "Num";
        if (k === "mouse:272") return "LMB";
        if (k === "mouse:273") return "RMB";
        if (k === "mouse:274") return "MMB";
        if (k === "mouse_down") return "Scroll↓";
        if (k === "mouse_up") return "Scroll↑";
        if (k === "XF86AudioRaiseVolume") return "Vol+";
        if (k === "XF86AudioLowerVolume") return "Vol-";
        if (k === "XF86AudioMute") return "Mute";
        if (k === "XF86AudioMicMute") return "Mic";
        if (k === "XF86MonBrightnessUp") return "Bri+";
        if (k === "XF86MonBrightnessDown") return "Bri-";
        if (k === "XF86AudioPlay") return "Play";
        if (k === "XF86AudioNext") return "Next";
        if (k === "XF86AudioPrev") return "Prev";
        if (k.length === 1) return k.toUpperCase();
        return k;
    }

    function _extractScriptArg(argStr) {
        const s = String(argStr || "").trim();
        const idx = s.indexOf("' _ ");
        if (idx >= 0)
            return s.slice(idx + 4).trim();
        return s;
    }

    function describeBind(dispatcher, arg, nativeDesc) {
        const d = String(dispatcher || "").trim();
        const a = String(arg || "").trim();
        const low = a.toLowerCase();
        const tail = root._extractScriptArg(a).toLowerCase();
        const descRaw = String(nativeDesc || "").trim();

        // Prioritize explicit Hyprland bindd description when present
        if (descRaw !== "") {
            const colon = descRaw.indexOf(":");
            if (colon > 0 && colon < 28) {
                return {
                    cat: descRaw.slice(0, colon).trim(),
                    desc: descRaw.slice(colon + 1).trim()
                };
            }
            return { cat: "Apps & Shell", desc: descRaw };
        }

        if (d === "exec") {
            // Shell IPC actions (expanded shell-ipc.sh or $shellIpc)
            if (low.indexOf("shell-ipc.sh") !== -1 || low.indexOf("shellipc") !== -1) {
                if (tail === "launcher") return { cat: "Apps & Shell", desc: "Open App Launcher" };
                if (tail === "wallpaper") return { cat: "Apps & Shell", desc: "Toggle Wallpaper Picker" };
                if (tail === "settings") return { cat: "Apps & Shell", desc: "Toggle Arzon Hub" };
                if (tail === "control") return { cat: "Apps & Shell", desc: "Toggle Control Center" };
                if (tail === "bluetooth") return { cat: "Devices & Share", desc: "Open Bluetooth Panel" };
                if (tail === "themes") return { cat: "Apps & Shell", desc: "Open Theme Settings" };
                if (tail === "overview") return { cat: "Workspaces", desc: "Toggle Workspace Overview" };
                if (tail === "hyprspace") return { cat: "Workspaces", desc: "Toggle Hyprspace Overview" };
                if (tail === "edit") return { cat: "Apps & Shell", desc: "Toggle Desktop Widget Editor" };
                if (tail === "close") return { cat: "Apps & Shell", desc: "Close Active Shell Popup" };
                if (tail === "power") return { cat: "System", desc: "Toggle Power & Session Menu" };
                if (tail === "lock") return { cat: "System", desc: "Lock Screen (PAM)" };
                if (tail === "reload") return { cat: "System", desc: "Restart Quickshell Daemon" };
                if (tail === "clipboard") return { cat: "Apps & Shell", desc: "Open Clipboard History" };
                if (tail === "keybinds" || tail === "cheatsheet") return { cat: "Apps & Shell", desc: "Open Keybinds Cheat Sheet" };
                if (tail === "windows" || tail === "switcher") return { cat: "Windows & Layout", desc: "Open Window Switcher" };
                if (tail === "audio" || tail === "mixer") return { cat: "Media & Audio", desc: "Toggle Audio Mixer" };
                if (tail === "colorpicker" || tail === "pick") return { cat: "Apps & Shell", desc: "Color Picker (#HEX)" };
                if (tail === "notif-act") return { cat: "Apps & Shell", desc: "Act on / Dismiss Latest Notification" };
                if (tail === "notif-clear") return { cat: "Apps & Shell", desc: "Clear All Notifications" };
                if (tail === "notif-dnd") return { cat: "Apps & Shell", desc: "Toggle Do Not Disturb" };
                if (tail === "dropzone") return { cat: "Devices & Share", desc: "Toggle Phone Drop Zone" };
                if (tail === "kdeconnect") return { cat: "Devices & Share", desc: "Open KDE Connect / Drop Zone" };
                if (tail.indexOf("huion") !== -1) return { cat: "Devices & Share", desc: "Toggle Huion Stylus Output" };
                if (tail === "screenshot-smart") return { cat: "Screenshots & Recording", desc: "Frozen Area Screenshot & Annotate" };
                if (tail === "screenshot-instant") return { cat: "Screenshots & Recording", desc: "Instant Fullscreen Screenshot" };
                if (tail === "screenshot-menu") return { cat: "Screenshots & Recording", desc: "Open Screenshot Overlay" };
                if (tail === "pin-tracing") return { cat: "Screenshots & Recording", desc: "Toggle Pin Tracing (Click-Through)" };
                if (tail === "pin-hide") return { cat: "Screenshots & Recording", desc: "Hide / Show Reference Pins" };
                if (tail === "pin-close") return { cat: "Screenshots & Recording", desc: "Close All Reference Pins" };
                if (tail === "osd-vol-up") return { cat: "Media & Audio", desc: "Volume Up" };
                if (tail === "osd-vol-down") return { cat: "Media & Audio", desc: "Volume Down" };
                if (tail === "osd-vol-mute") return { cat: "Media & Audio", desc: "Toggle Audio Mute" };
                if (tail === "osd-mic-mute") return { cat: "Media & Audio", desc: "Toggle Microphone Mute" };
                if (tail === "osd-bright-up") return { cat: "Media & Audio", desc: "Brightness Up" };
                if (tail === "osd-bright-down") return { cat: "Media & Audio", desc: "Brightness Down" };
                if (tail === "audio-cycle") return { cat: "Media & Audio", desc: "Cycle Audio Output Device" };
                if (tail === "osd-caps") return { cat: "System", desc: "Caps Lock OSD Indicator" };
                if (tail === "osd-num") return { cat: "System", desc: "Num Lock OSD Indicator" };
            }

            if (low.indexOf("screenshot.sh") !== -1) {
                if (tail === "active-window") return { cat: "Screenshots & Recording", desc: "Capture Active Window" };
                if (tail === "pick-window") return { cat: "Screenshots & Recording", desc: "Pick Window to Capture" };
                if (tail === "annotate") return { cat: "Screenshots & Recording", desc: "Area Capture into Annotator" };
                if (tail === "delay") return { cat: "Screenshots & Recording", desc: "3s Delayed Fullscreen Capture" };
                if (tail === "all") return { cat: "Screenshots & Recording", desc: "Capture All Monitors Combined" };
                return { cat: "Screenshots & Recording", desc: "Screenshot (" + (tail || "menu") + ")" };
            }

            if (low.indexOf("replay-ctl.sh") !== -1 || low.indexOf("replay") !== -1)
                return { cat: "Screenshots & Recording", desc: "Toggle Screen Recording" };
            if (low.indexOf("clipboard-picker.sh") !== -1 || low.indexOf("qsclip") !== -1)
                return { cat: "Apps & Shell", desc: "Open Clipboard History" };
            if (low.indexOf("kdeconnect-share") !== -1)
                return { cat: "Devices & Share", desc: "Quick Share File(s) to Phone" };
            if (low.indexOf("cwd-launch.sh") !== -1) {
                if (tail === "terminal") return { cat: "Apps & Shell", desc: "Open Terminal (Active CWD)" };
                if (tail === "files") return { cat: "Apps & Shell", desc: "Open Files (Active CWD)" };
            }
            if (low.indexOf("dock-launch.sh") !== -1)
                return { cat: "Apps & Shell", desc: "Dock Pinned App #" + tail + " (Launch or Focus)" };
            if (low.indexOf("launch-or-focus.sh") !== -1) {
                const isNew = tail.indexOf("--new") !== -1;
                if (tail.indexOf("firefox") !== -1) return { cat: "Apps & Shell", desc: isNew ? "Open New Firefox Window" : "Launch or Focus Firefox" };
                if (tail.indexOf("nautilus") !== -1) return { cat: "Apps & Shell", desc: "Launch or Focus Files (Nautilus)" };
                if (tail.indexOf("steam") !== -1) return { cat: "Apps & Shell", desc: isNew ? "Force Launch Steam" : "Launch or Focus Steam" };
            }
            if (low.indexOf("scratchpad-term") !== -1) return { cat: "Apps & Shell", desc: "Toggle Terminal Scratchpad" };
            if (low === "alacritty") return { cat: "Apps & Shell", desc: "Open Fresh Terminal (Home)" };
            if (low.indexOf("whatsapp") !== -1) return { cat: "Apps & Shell", desc: "Open WhatsApp Web" };
            if (low.indexOf("workspace-layout-cycle") !== -1) return { cat: "Windows & Layout", desc: "Cycle Workspace Layout" };
            if (low.indexOf("window-pop.sh") !== -1) return { cat: "Windows & Layout", desc: "Pop Window Out (Float & Pin)" };
            if (low.indexOf("window-opacity-toggle.sh") !== -1) {
                return { cat: "Windows & Layout", desc: tail === "opaque" ? "Toggle Forced Solid Opaque" : "Toggle Window Translucency" };
            }
            if (low.indexOf("passthrough") !== -1) return { cat: "System", desc: "Toggle VM Keybind Passthrough" };
            if (low.indexOf("hyprctl reload") !== -1) return { cat: "System", desc: "Reload Hyprland Config" };
            if (low.indexOf("playerctl play-pause") !== -1) return { cat: "Media & Audio", desc: "Media Play / Pause" };
            if (low.indexOf("playerctl next") !== -1) return { cat: "Media & Audio", desc: "Next Media Track" };
            if (low.indexOf("playerctl previous") !== -1) return { cat: "Media & Audio", desc: "Previous Media Track" };
            if (low.indexOf("notify-send") !== -1) return { cat: "Apps & Shell", desc: "Send Test Notification" };
            return { cat: "Apps & Shell", desc: tail.length > 52 ? (tail.slice(0, 51) + "…") : (tail || a) };
        }

        if (d === "killactive") return { cat: "Windows & Layout", desc: "Close Active Window" };
        if (d === "forcekillactive") return { cat: "Windows & Layout", desc: "Force Kill Active Window" };
        if (d === "fullscreen") return { cat: "Windows & Layout", desc: a === "1" ? "Maximize Window (Keep Bar)" : "Toggle True Fullscreen" };
        if (d === "togglefloating") return { cat: "Windows & Layout", desc: "Toggle Floating Window" };
        if (d === "settiled") return { cat: "Windows & Layout", desc: "Tile Active Window" };
        if (d === "pseudo") return { cat: "Windows & Layout", desc: "Toggle Pseudo-Tiling" };
        if (d === "pin") return { cat: "Windows & Layout", desc: "Pin Floating Window" };
        if (d === "layoutmsg") {
            if (a === "swapsplit") return { cat: "Windows & Layout", desc: "Swap Split Panes" };
            if (a === "togglesplit") return { cat: "Windows & Layout", desc: "Toggle Split Orientation" };
            if (a.indexOf("preselect") === 0) return { cat: "Windows & Layout", desc: "Preselect Split (" + a.replace("preselect ", "").toUpperCase() + ")" };
            return { cat: "Windows & Layout", desc: "Layout: " + a };
        }
        if (d === "movefocus") return { cat: "Windows & Layout", desc: "Move Focus (" + a.toUpperCase() + ")" };
        if (d === "swapwindow") return { cat: "Windows & Layout", desc: "Swap Window (" + a.toUpperCase() + ")" };
        if (d === "cyclenext") return { cat: "Windows & Layout", desc: a === "prev" ? "Focus Previous Window" : "Focus Next Window" };
        if (d === "focuscurrentorlast") return { cat: "Windows & Layout", desc: "Focus Last Window" };
        if (d === "resizeactive") return { cat: "Windows & Layout", desc: "Resize Active Window" };
        if (d === "moveactive") return { cat: "Windows & Layout", desc: "Move Floating Window" };
        if (d === "mouse" || d === "movewindow" || d === "resizewindow") {
            if (a === "movewindow" || d === "movewindow") return { cat: "Windows & Layout", desc: "Drag to Move Window" };
            if (a === "resizewindow" || d === "resizewindow") return { cat: "Windows & Layout", desc: "Drag to Resize Window" };
        }
        if (d === "workspace") {
            if (a === "m-1") return { cat: "Workspaces", desc: "Previous Workspace on Monitor" };
            if (a === "m+1") return { cat: "Workspaces", desc: "Next Workspace on Monitor" };
            if (a === "previous") return { cat: "Workspaces", desc: "Return to Previous Workspace" };
            return { cat: "Workspaces", desc: "Switch to Workspace " + a };
        }
        if (d === "movetoworkspace") return { cat: "Workspaces", desc: "Move Window to Workspace " + a };
        if (d === "movetoworkspacesilent") return { cat: "Workspaces", desc: "Move Window Silently to Workspace " + a };
        if (d === "exit") return { cat: "System", desc: "Exit Hyprland Session" };
        return { cat: "System", desc: d + (a ? (" " + a) : "") };
    }

    // Identify whether a bind belongs to a collapsible numeric or directional family
    function _collapseMeta(bind) {
        const d = String(bind.dispatcher || "").trim();
        const a = String(bind.arg || "").trim();
        const k = String(bind.key || "").trim();
        const mods = Math.round(Number(bind.modmask) || 0);
        const sub = String(bind.submap || "");

        // 1) Numeric sequences (1..9 or 1..0)
        if (/^[0-9]$/.test(k)) {
            if (d === "workspace" && /^\d+$/.test(a)) {
                return { groupKey: "num:" + mods + ":" + sub + ":workspace", kind: "num", digit: k, cat: "Workspaces", baseDesc: "Switch to Workspace" };
            }
            if (d === "movetoworkspace" && /^\d+$/.test(a)) {
                return { groupKey: "num:" + mods + ":" + sub + ":movetoworkspace", kind: "num", digit: k, cat: "Workspaces", baseDesc: "Move Window to Workspace" };
            }
            if (d === "movetoworkspacesilent" && /^\d+$/.test(a)) {
                return { groupKey: "num:" + mods + ":" + sub + ":movetoworkspacesilent", kind: "num", digit: k, cat: "Workspaces", baseDesc: "Move Window Silently to Workspace" };
            }
            if (d === "exec" && a.toLowerCase().indexOf("dock-launch.sh") !== -1) {
                return { groupKey: "num:" + mods + ":" + sub + ":dock-launch", kind: "num", digit: k, cat: "Apps & Shell", baseDesc: "Dock Pinned App (Launch or Focus)" };
            }
        }

        // 2) Directional sequences (Arrows or HJKL)
        const isArrow = (k === "Left" || k === "Right" || k === "Up" || k === "Down");
        const isVim = (k === "H" || k === "J" || k === "K" || k === "L" || k === "h" || k === "j" || k === "k" || k === "l");
        if (isArrow || isVim) {
            const setTag = isArrow ? "arrow" : "vim";
            if (d === "movefocus") {
                return { groupKey: "dir:" + mods + ":" + sub + ":movefocus:" + setTag, kind: "dir", cat: "Windows & Layout", baseDesc: "Focus Window" };
            }
            if (d === "swapwindow") {
                return { groupKey: "dir:" + mods + ":" + sub + ":swapwindow:" + setTag, kind: "dir", cat: "Windows & Layout", baseDesc: "Swap Window" };
            }
            if (d === "layoutmsg" && a.indexOf("preselect ") === 0) {
                return { groupKey: "dir:" + mods + ":" + sub + ":preselect:" + setTag, kind: "dir", cat: "Windows & Layout", baseDesc: "Preselect Split Direction" };
            }
            if (d === "resizeactive") {
                const inverse = (mods & 1) !== 0; // Shift+Alt shrinks/inverses
                return { groupKey: "dir:" + mods + ":" + sub + ":resizeactive:" + setTag, kind: "dir", cat: "Windows & Layout", baseDesc: inverse ? "Resize Window (Inverse)" : "Resize Active Window" };
            }
            if (d === "moveactive") {
                return { groupKey: "dir:" + mods + ":" + sub + ":moveactive:" + setTag, kind: "dir", cat: "Windows & Layout", baseDesc: "Move Floating Window" };
            }
        }
        return null;
    }

    function _parseBindsJson(rawJson) {
        let rawList = [];
        try {
            const parsed = JSON.parse(rawJson);
            if (Array.isArray(parsed))
                rawList = parsed;
        } catch (e) {
            rawList = [];
        }

        root.rawCount = rawList.length;

        // First pass: collect collapsible groups
        const groupBuckets = {};
        for (let i = 0; i < rawList.length; i++) {
            const b = rawList[i];
            if (!b) continue;
            const meta = root._collapseMeta(b);
            if (!meta) continue;
            if (!groupBuckets[meta.groupKey])
                groupBuckets[meta.groupKey] = { meta: meta, members: [] };
            groupBuckets[meta.groupKey].members.push(b);
        }

        const collapsedEntries = [];
        const emittedGroups = {};
        const seenSigs = {};

        for (let i = 0; i < rawList.length; i++) {
            const b = rawList[i];
            if (!b) continue;
            const d = String(b.dispatcher || "").trim();
            const sub = String(b.submap || "").trim();

            // Skip internal submap switch noise (passthrough toggle is already shown once)
            if (d === "submap" || sub === "passthrough")
                continue;

            const mods = root.decodeModifiers(b.modmask);
            const meta = root._collapseMeta(b);

            if (meta && groupBuckets[meta.groupKey] && groupBuckets[meta.groupKey].members.length >= 3) {
                if (emittedGroups[meta.groupKey])
                    continue;
                emittedGroups[meta.groupKey] = true;

                const members = groupBuckets[meta.groupKey].members;
                let rangeCap = "<Direction>";
                let desc = meta.baseDesc;
                if (meta.kind === "num") {
                    const hasZero = members.some((m) => String(m.key || "") === "0");
                    rangeCap = hasZero ? "<1–0>" : "<1–9>";
                    const suffix = hasZero ? " 1–10" : " 1–9";
                    if (meta.baseDesc.indexOf("Workspace") !== -1)
                        desc = meta.baseDesc + suffix;
                    else if (meta.baseDesc.indexOf("Dock Pinned") !== -1)
                        desc = "Dock Pinned App 1–9 (Launch or Focus)";
                }

                const keys = mods.concat([rangeCap]);
                const keysText = keys.join(" + ");
                const sig = keysText + "|" + desc;
                if (seenSigs[sig])
                    continue;
                seenSigs[sig] = true;

                collapsedEntries.push({
                    id: "kb_" + collapsedEntries.length,
                    category: meta.cat,
                    keys: keys,
                    keysText: keysText,
                    desc: desc,
                    submap: sub,
                    collapsedFrom: members.length
                });
                continue;
            }

            const keyLbl = root.friendlyKey(b.key, b.keycode);
            if (!keyLbl)
                continue;
            const keys = mods.concat([keyLbl]);
            const keysText = keys.join(" + ");
            const info = root.describeBind(d, b.arg, b.has_description ? b.description : "");
            const sig = keysText + "|" + info.desc;
            if (seenSigs[sig])
                continue;
            seenSigs[sig] = true;

            collapsedEntries.push({
                id: "kb_" + collapsedEntries.length,
                category: info.cat,
                keys: keys,
                keysText: keysText,
                desc: info.desc,
                submap: sub,
                collapsedFrom: 1
            });
        }

        // Group into ordered categories
        const byCat = {};
        for (let i = 0; i < collapsedEntries.length; i++) {
            const it = collapsedEntries[i];
            if (!byCat[it.category])
                byCat[it.category] = [];
            byCat[it.category].push(it);
        }

        const catNames = Object.keys(byCat);
        catNames.sort((a, b) => {
            const ia = root.categoryOrder.indexOf(a);
            const ib = root.categoryOrder.indexOf(b);
            if (ia !== ib) return (ia === -1 ? 99 : ia) - (ib === -1 ? 99 : ib);
            return a.localeCompare(b);
        });

        const cats = [];
        const orderedFlat = [];
        for (let c = 0; c < catNames.length; c++) {
            const cname = catNames[c];
            const list = byCat[cname];
            cats.push({
                name: cname,
                count: list.length,
                items: list
            });
            for (let j = 0; j < list.length; j++)
                orderedFlat.push(list[j]);
        }

        root.items = orderedFlat;
        root.categories = cats;
        root.collapsedCount = orderedFlat.length;
        root.loaded = true;
    }

    function filterCategories(query, categoryFilter) {
        const q = String(query || "").trim().toLowerCase();
        const cat = String(categoryFilter || "all");
        const src = root.categories || [];
        const out = [];
        for (let i = 0; i < src.length; i++) {
            const grp = src[i];
            if (!grp) continue;
            if (cat !== "all" && grp.name !== cat)
                continue;
            if (q === "") {
                out.push(grp);
                continue;
            }
            const matched = [];
            for (let j = 0; j < grp.items.length; j++) {
                const it = grp.items[j];
                const hay = (it.category + " " + it.keysText + " " + it.desc).toLowerCase();
                if (hay.indexOf(q) !== -1)
                    matched.push(it);
            }
            if (matched.length > 0) {
                out.push({
                    name: grp.name,
                    count: matched.length,
                    items: matched
                });
            }
        }
        return out;
    }

    function filterFlat(query, categoryFilter) {
        const cats = root.filterCategories(query, categoryFilter);
        const out = [];
        for (let i = 0; i < cats.length; i++) {
            const list = cats[i].items || [];
            for (let j = 0; j < list.length; j++)
                out.push(list[j]);
        }
        return out;
    }

    Connections {
        target: HyprService
        function onConfigReloaded() {
            if (root.loaded)
                root.refresh();
        }
    }

    Process {
        id: bindsProc
        command: ["hyprctl", "binds", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.loading = false;
                root._parseBindsJson(text);
            }
        }
        onExited: (code) => {
            if (root.loading && code !== 0)
                root.loading = false;
        }
    }

    Component.onDestruction: {
        if (bindsProc.running)
            bindsProc.running = false;
    }
}
