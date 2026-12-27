import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import ".."
import "../ui"
import "../services"

// On-demand MRU Window Switcher overlay (Alt-Tab style, Material 3 Expressive).
// - Mounted strictly under LazyLoader in ShellBody (0 MB / 0 mapped surfaces when closed).
// - Runs `hyprctl clients -j` strictly on demand when opened or after mutating actions (0 boot/idle polling).
// - Sorts by Hyprland focusHistoryID ascending and pre-selects index 1 (previous window) on open.
PanelWindow {
    id: root

    property bool open: false

    signal closeRequested()

    property bool _shown: false
    property bool _revealed: false
    property bool loading: false
    property bool currentWsOnly: false
    property string searchQuery: ""
    property int selectedIndex: 0
    property var rawWindows: []
    property bool _preserveOnNextLoad: false

    readonly property bool overlayVisible: root._shown
    readonly property bool reducedMotion: Theme.animScale <= 0.001 || HardwareService.gameMode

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
    readonly property int currentWsId: HyprService.workspaceOnScreen(root.screenName)
    readonly property int screenW: (root.targetScreenObj && root.targetScreenObj.width > 0)
        ? Math.round(root.targetScreenObj.width) : 1920
    readonly property int screenH: (root.targetScreenObj && root.targetScreenObj.height > 0)
        ? Math.round(root.targetScreenObj.height) : 1080

    readonly property int modalW: Math.min(680, Math.max(480, root.screenW - 96))
    readonly property int maxModalH: Math.min(580, Math.max(320, root.screenH - 120))

    readonly property var filteredWindows: {
        const src = root.rawWindows || [];
        const q = root.searchQuery.trim().toLowerCase();
        const wsOnly = root.currentWsOnly;
        const curWs = root.currentWsId;
        const out = [];
        for (let i = 0; i < src.length; i++) {
            const w = src[i];
            if (!w)
                continue;
            if (wsOnly && w.workspaceId !== curWs)
                continue;
            if (q !== "") {
                const hay = (
                    w.title + " " + w.appClass + " " + w.wsBadge + " ws" + w.workspaceId
                    + (w.floating ? " floating" : "")
                    + (w.fullscreen ? " fullscreen" : "")
                    + (w.pinned ? " pinned" : "")
                ).toLowerCase();
                if (hay.indexOf(q) === -1)
                    continue;
            }
            out.push(w);
        }
        return out;
    }

    readonly property int desiredListH: {
        const n = root.filteredWindows.length;
        if (n <= 0)
            return 84;
        return Math.min(390, n * 56 + Math.max(0, n - 1) * 4);
    }

    readonly property int desiredModalH: Math.min(root.maxModalH, 36 + 44 + 12 + root.desiredListH + 12 + 24)

    function _resolveAppIcon(cls, initialCls) {
        const tries = [cls, initialCls];
        for (let i = 0; i < tries.length; i++) {
            const raw = String(tries[i] || "").trim();
            if (!raw)
                continue;
            const entry = DesktopEntries.heuristicLookup(raw);
            if (entry && entry.icon) {
                const p = Quickshell.iconPath(String(entry.icon), true);
                if (p)
                    return p;
            }
            const dot = raw.lastIndexOf(".");
            if (dot >= 0 && dot < raw.length - 1) {
                const tail = raw.slice(dot + 1);
                const e2 = DesktopEntries.heuristicLookup(tail);
                if (e2 && e2.icon) {
                    const p2 = Quickshell.iconPath(String(e2.icon), true);
                    if (p2)
                        return p2;
                }
            }
            const direct = Quickshell.iconPath(raw.toLowerCase(), true);
            if (direct)
                return direct;
        }
        return "";
    }

    function _defaultSelectionIndex(list) {
        if (!list || list.length === 0)
            return 0;
        if (root.searchQuery.trim() === "" && list.length >= 2 && list[0].isCurrent)
            return 1;
        return 0;
    }

    function _parseClients(rawJson) {
        let parsed = [];
        try {
            const arr = JSON.parse(rawJson);
            if (Array.isArray(arr))
                parsed = arr;
        } catch (e) {
            parsed = [];
        }

        const out = [];
        for (let i = 0; i < parsed.length; i++) {
            const c = parsed[i];
            if (!c || c.mapped === false)
                continue;
            const addr = HyprService.normalizeAddress(c.address);
            if (!addr)
                continue;
            const appClass = String(c.class || c.initialClass || "").trim();
            const title = String(c.title || c.initialTitle || appClass).trim();
            if (!title && !appClass)
                continue;
            const wsId = (c.workspace && typeof c.workspace.id === "number") ? Math.round(c.workspace.id) : 0;
            const wsName = (c.workspace && c.workspace.name) ? String(c.workspace.name) : "";
            const isSpecial = wsId < 0 || wsName.indexOf("special:") === 0;
            const wsBadge = isSpecial
                ? (wsName.replace(/^special:/, "") || "Special")
                : (wsId > 0 ? ("WS " + wsId) : "WS");
            const fhid = (typeof c.focusHistoryID === "number") ? Math.round(c.focusHistoryID) : 9999;

            out.push({
                address: addr,
                title: title || appClass,
                appClass: appClass || "Window",
                workspaceId: wsId,
                workspaceName: wsName,
                isSpecial: isSpecial,
                wsBadge: wsBadge,
                floating: !!c.floating,
                pinned: !!c.pinned,
                fullscreen: Number(c.fullscreen || 0) !== 0,
                monitor: (typeof c.monitor === "number") ? Math.round(c.monitor) : -1,
                focusHistoryID: fhid,
                isCurrent: fhid === 0,
                iconPath: root._resolveAppIcon(c.class, c.initialClass)
            });
        }

        // True MRU order: focusHistoryID ascending (0 = current, 1 = previous, ...)
        out.sort((a, b) => {
            if (a.focusHistoryID !== b.focusHistoryID)
                return a.focusHistoryID - b.focusHistoryID;
            if (a.workspaceId !== b.workspaceId)
                return a.workspaceId - b.workspaceId;
            return a.title.localeCompare(b.title);
        });

        const prevIdx = root.selectedIndex;
        const keepSel = root._preserveOnNextLoad;
        root._preserveOnNextLoad = false;
        root.rawWindows = out;

        const filt = root.filteredWindows;
        if (keepSel) {
            root.selectedIndex = filt.length <= 0 ? 0 : Math.max(0, Math.min(filt.length - 1, prevIdx));
        } else {
            root.selectedIndex = root._defaultSelectionIndex(filt);
        }
        if (filt.length > 0)
            winList.positionViewAtIndex(root.selectedIndex, ListView.Contain);
    }

    function refreshSnapshot(preserveSelection) {
        root._preserveOnNextLoad = !!preserveSelection;
        if (clientsSnapProc.running)
            return;
        root.loading = true;
        clientsSnapProc.running = true;
    }

    function selectedWindow() {
        const list = root.filteredWindows;
        if (!list || list.length === 0)
            return null;
        const idx = Math.max(0, Math.min(list.length - 1, root.selectedIndex));
        return list[idx];
    }

    function moveSelection(delta) {
        const n = root.filteredWindows.length;
        if (n <= 0)
            return;
        root.selectedIndex = (root.selectedIndex + delta + n) % n;
        winList.positionViewAtIndex(root.selectedIndex, ListView.Contain);
    }

    function toggleScope() {
        root.currentWsOnly = !root.currentWsOnly;
        root.selectedIndex = root._defaultSelectionIndex(root.filteredWindows);
        if (root.filteredWindows.length > 0)
            winList.positionViewAtIndex(root.selectedIndex, ListView.Contain);
    }

    function focusWindowItem(win) {
        if (!win || !win.address)
            return;
        HyprService.focusWindow(win.address);
        root.closeRequested();
    }

    function pullWindowItem(win) {
        if (!win || !win.address)
            return;
        const targetWs = root.currentWsId;
        if (targetWs <= 0 || win.workspaceId === targetWs)
            return;
        HyprService.dispatch("movetoworkspacesilent " + targetWs + ",address:" + win.address);
        postMutateTimer.restart();
    }

    function toggleFloatItem(win) {
        if (!win || !win.address)
            return;
        HyprService.dispatch("togglefloating address:" + win.address);
        postMutateTimer.restart();
    }

    function closeWindowItem(win) {
        if (!win || !win.address)
            return;
        HyprService.closeWindow(win.address);
        const addr = win.address;
        const prevIdx = root.selectedIndex;
        root.rawWindows = root.rawWindows.filter((w) => w && w.address !== addr);
        const n = root.filteredWindows.length;
        root.selectedIndex = n <= 0 ? 0 : Math.min(prevIdx, n - 1);
        postMutateTimer.restart();
    }

    function _syncOpenState() {
        if (root.open) {
            closeTimer.stop();
            postMutateTimer.stop();
            root.currentWsOnly = false;
            root.searchQuery = "";
            searchInput.text = "";
            root.selectedIndex = 0;
            root.refreshSnapshot(false);
            if (root.reducedMotion) {
                openTimer.stop();
                root._shown = true;
                root._revealed = true;
            } else if (!root._shown) {
                root._revealed = false;
                root._shown = true;
                openTimer.restart();
            } else {
                root._revealed = true;
            }
            focusTimer.restart();
        } else {
            openTimer.stop();
            focusTimer.stop();
            postMutateTimer.stop();
            root._revealed = false;
            if (root._shown) {
                if (root.reducedMotion)
                    root._shown = false;
                else
                    closeTimer.restart();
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
        focusTimer.stop();
        postMutateTimer.stop();
        if (clientsSnapProc.running)
            clientsSnapProc.running = false;
    }

    onOpenChanged: root._syncOpenState()

    Process {
        id: clientsSnapProc
        command: ["hyprctl", "clients", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.loading = false;
                root._parseClients(text);
            }
        }
        onExited: (code) => {
            if (root.loading && code !== 0)
                root.loading = false;
        }
    }

    Timer {
        id: postMutateTimer
        interval: 140
        repeat: false
        onTriggered: {
            if (root.open)
                root.refreshSnapshot(true);
        }
    }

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
        interval: Math.max(20, Theme.animExit + 20)
        repeat: false
        onTriggered: {
            if (!root.open)
                root._shown = false;
        }
    }

    Timer {
        id: focusTimer
        interval: 35
        repeat: false
        onTriggered: {
            if (root.open)
                searchInput.forceActiveFocus();
        }
    }

    Binding {
        target: root
        property: "screen"
        value: root.targetScreenObj
        when: root.targetScreenObj !== null
    }

    visible: root._shown
    color: "transparent"

    WlrLayershell.namespace: "arzon-qs-switcher"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    exclusiveZone: 0

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    HyprlandFocusGrab {
        active: root.open && root._shown
        windows: [root]
        onCleared: {
            if (root.open)
                root.closeRequested();
        }
    }

    // Dimmed fullscreen backdrop
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, root._revealed ? 0.48 : 0.0)

        Behavior on color {
            ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast; easing.type: Easing.OutCubic }
        }

        MouseArea {
            anchors.fill: parent
            enabled: root.open
            onClicked: root.closeRequested()
        }
    }

    // Centered Material 3 modal card
    Item {
        id: stage
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.max(Prefs.barHeight + 44, Math.round((parent.height - root.maxModalH) * 0.34))
        width: root.modalW
        height: root.desiredModalH
        opacity: root._revealed ? 1.0 : 0.0
        scale: root._revealed ? 1.0 : 0.95
        transformOrigin: Item.Top

        Behavior on height {
            enabled: root._shown && !root.reducedMotion
            Anim { type: Anim.FastSpatial }
        }
        Behavior on opacity {
            enabled: root._shown && !root.reducedMotion
            Anim { type: Anim.FastEffects }
        }
        Behavior on scale {
            enabled: root._shown && !root.reducedMotion
            Anim { type: root._revealed ? Anim.DefaultSpatial : Anim.FastEffects }
        }

        // Subtle elevation shadow
        Rectangle {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 8
            width: parent.width + 20
            height: parent.height + 16
            radius: Theme.radius + 12
            color: Qt.rgba(0, 0, 0, 0.34)
        }

        Rectangle {
            id: surface
            anchors.fill: parent
            radius: Theme.radius + 6
            color: Theme.alpha(Theme.mix(Theme.surfaceContainer, Theme.primaryContainer, 0.06), 0.96)
            border.width: 1
            border.color: Theme.pillBorder
            clip: true

            MouseArea {
                anchors.fill: parent
            }

            // Inner specular top hairline
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 20
                anchors.rightMargin: 20
                y: 1
                height: 1
                color: Theme.alpha(Theme.text, 0.11)
            }

            Column {
                anchors.fill: parent
                anchors.margins: 18
                spacing: 12

                // === 1. SEARCH & SCOPE HEADER ===
                Rectangle {
                    width: parent.width
                    height: 44
                    radius: Theme.radius
                    color: Theme.alpha(Theme.surfaceLow, 0.94)
                    border.width: 1
                    border.color: searchInput.activeFocus ? Theme.accent : Theme.borderSoft

                    Behavior on border.color { ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast } }

                    Item {
                        anchors.fill: parent
                        anchors.leftMargin: 13
                        anchors.rightMargin: 9

                        Icon {
                            id: leadIco
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            text: "󰖯"
                            size: 17
                            color: Theme.accent
                        }

                        TextInput {
                            id: searchInput
                            anchors.left: leadIco.right
                            anchors.leftMargin: 10
                            anchors.right: rightMeta.left
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            font.family: Theme.fontSans
                            font.pixelSize: 14
                            font.weight: Font.Medium
                            color: Theme.text
                            selectionColor: Theme.accent
                            selectedTextColor: Theme.fgAccent
                            clip: true
                            onTextChanged: {
                                root.searchQuery = text;
                                root.selectedIndex = root._defaultSelectionIndex(root.filteredWindows);
                                if (root.filteredWindows.length > 0)
                                    winList.positionViewAtIndex(root.selectedIndex, ListView.Contain);
                            }

                            Keys.onPressed: (ev) => {
                                if (ev.key === Qt.Key_Escape) {
                                    if (searchInput.text !== "") {
                                        searchInput.text = "";
                                    } else if (root.currentWsOnly) {
                                        root.currentWsOnly = false;
                                        root.selectedIndex = root._defaultSelectionIndex(root.filteredWindows);
                                    } else {
                                        root.closeRequested();
                                    }
                                    ev.accepted = true;
                                } else if (ev.key === Qt.Key_Down || (ev.key === Qt.Key_J && (ev.modifiers & Qt.ControlModifier))) {
                                    root.moveSelection(1);
                                    ev.accepted = true;
                                } else if (ev.key === Qt.Key_Up || (ev.key === Qt.Key_K && (ev.modifiers & Qt.ControlModifier))) {
                                    root.moveSelection(-1);
                                    ev.accepted = true;
                                } else if (ev.key === Qt.Key_Tab || ev.key === Qt.Key_Backtab) {
                                    root.toggleScope();
                                    ev.accepted = true;
                                } else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) {
                                    root.focusWindowItem(root.selectedWindow());
                                    ev.accepted = true;
                                } else if ((ev.modifiers & Qt.AltModifier) && ev.key === Qt.Key_M) {
                                    root.pullWindowItem(root.selectedWindow());
                                    ev.accepted = true;
                                } else if ((ev.modifiers & Qt.AltModifier) && ev.key === Qt.Key_F) {
                                    root.toggleFloatItem(root.selectedWindow());
                                    ev.accepted = true;
                                } else if (((ev.modifiers & Qt.AltModifier) && ev.key === Qt.Key_W)
                                    || (ev.key === Qt.Key_Delete && ((ev.modifiers & Qt.ShiftModifier) || (searchInput.selectedText === "" && searchInput.cursorPosition === searchInput.text.length)))) {
                                    root.closeWindowItem(root.selectedWindow());
                                    ev.accepted = true;
                                }
                            }

                            Text {
                                visible: searchInput.text === ""
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width
                                text: "Search windows by title, app, or workspace..."
                                font.family: Theme.fontSans
                                font.pixelSize: 13
                                color: Theme.inkFaint
                                elide: Text.ElideRight
                            }
                        }

                        Row {
                            id: rightMeta
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 6

                            Chip {
                                visible: searchInput.text !== ""
                                anchors.verticalCenter: parent.verticalCenter
                                icon: "󰅖"
                                chipHeight: 24
                                padX: 6
                                iconSize: 11
                                onClicked: {
                                    searchInput.text = "";
                                    searchInput.forceActiveFocus();
                                }
                            }

                            // Scope pill: All Workspaces <-> Current WS
                            Chip {
                                anchors.verticalCenter: parent.verticalCenter
                                icon: root.currentWsOnly ? "󰕮" : "󰕰"
                                label: root.currentWsOnly ? ("WS " + root.currentWsId) : "All WS"
                                active: root.currentWsOnly
                                chipHeight: 24
                                iconSize: 11
                                fontSize: 10
                                padX: 8
                                onClicked: {
                                    root.toggleScope();
                                    searchInput.forceActiveFocus();
                                }
                            }

                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                height: 22
                                width: Math.round(cntTxt.implicitWidth) + 12
                                radius: Theme.radiusPill
                                color: Theme.accentTint
                                border.width: 1
                                border.color: Theme.accentBorder

                                Text {
                                    id: cntTxt
                                    anchors.centerIn: parent
                                    text: root.loading ? "..." : String(root.filteredWindows.length)
                                    font.family: Theme.fontMono
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    color: Theme.accent
                                }
                            }
                        }
                    }
                }

                // === 2. MRU WINDOW LIST ===
                Item {
                    width: parent.width
                    height: root.desiredListH

                    Text {
                        visible: !root.loading && root.filteredWindows.length === 0
                        anchors.centerIn: parent
                        text: root.searchQuery !== ""
                            ? ("No windows matching \"" + root.searchQuery + "\"")
                            : (root.currentWsOnly ? "No windows on this workspace" : "No open windows")
                        font.family: Theme.fontSans
                        font.pixelSize: 12
                        color: Theme.subtext
                    }

                    ListView {
                        id: winList
                        visible: root.filteredWindows.length > 0
                        anchors.fill: parent
                        spacing: 4
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: root.filteredWindows

                        delegate: Rectangle {
                            id: winRow
                            required property var modelData
                            required property int index

                            readonly property bool isSelected: index === root.selectedIndex
                            readonly property bool showActions: isSelected || rowMa.containsMouse
                            readonly property bool canPull: root.currentWsId > 0 && modelData.workspaceId !== root.currentWsId

                            width: ListView.view.width
                            height: 56
                            radius: Theme.radiusSm + 2
                            color: isSelected
                                ? Theme.accentTint
                                : (rowMa.containsMouse ? Theme.tint5 : Theme.alpha(Theme.surfaceLow, 0.56))
                            border.width: 1
                            border.color: isSelected ? Theme.accentBorder : Theme.borderSoft
                            clip: true

                            Behavior on color { ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast } }
                            Behavior on border.color { ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast } }

                            StateLayer {
                                id: rowState
                                autoRipple: false
                                hovered: rowMa.containsMouse
                                pressed: rowMa.pressed
                                radius: winRow.radius
                                tint: Theme.accent
                                z: 0
                            }

                            MouseArea {
                                id: rowMa
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                                cursorShape: Qt.PointingHandCursor
                                z: 1
                                onEntered: root.selectedIndex = winRow.index
                                onPressed: (mouse) => rowState.triggerRipple(mouse.x, mouse.y)
                                onClicked: (mouse) => {
                                    if (mouse.button === Qt.MiddleButton)
                                        root.closeWindowItem(winRow.modelData);
                                    else
                                        root.focusWindowItem(winRow.modelData);
                                }
                            }

                            Item {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                z: 2

                                // App icon (asynchronous, strict int 36x36 sourceSize, cache: false)
                                Rectangle {
                                    id: icoBox
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 36
                                    height: 36
                                    radius: Theme.radiusSm
                                    color: winRow.isSelected
                                        ? Theme.alpha(Theme.primaryContainer, 0.65)
                                        : Theme.alpha(Theme.surfaceHigh, 0.85)
                                    border.width: 1
                                    border.color: winRow.isSelected ? Theme.accentBorder : Theme.borderSoft

                                    Image {
                                        id: winIcoImg
                                        anchors.centerIn: parent
                                        width: 24
                                        height: 24
                                        visible: winRow.modelData.iconPath !== "" && status === Image.Ready
                                        source: winRow.modelData.iconPath
                                        sourceSize.width: 36
                                        sourceSize.height: 36
                                        asynchronous: true
                                        cache: false
                                        smooth: true
                                    }

                                    Icon {
                                        anchors.centerIn: parent
                                        visible: !winIcoImg.visible
                                        text: "󰖯"
                                        size: 16
                                        color: Theme.accent
                                    }
                                }

                                // Title + appClass subtitle
                                Column {
                                    anchors.left: icoBox.right
                                    anchors.leftMargin: 10
                                    anchors.right: trailingRow.left
                                    anchors.rightMargin: 10
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 2

                                    Text {
                                        width: parent.width
                                        text: winRow.modelData.title
                                        font.family: Theme.fontSans
                                        font.pixelSize: 13
                                        font.weight: winRow.isSelected ? Font.Bold : Font.DemiBold
                                        color: winRow.isSelected ? Theme.accent : Theme.text
                                        elide: Text.ElideRight
                                        maximumLineCount: 1
                                    }

                                    Text {
                                        width: parent.width
                                        text: winRow.modelData.appClass
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        color: Theme.inkMuted
                                        elide: Text.ElideRight
                                        maximumLineCount: 1
                                    }
                                }

                                // Right badges + subtle hover/selected action buttons
                                Row {
                                    id: trailingRow
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 5

                                    // Subtle action chips visible on hover or keyboard selection
                                    Row {
                                        visible: winRow.showActions
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 4

                                        Chip {
                                            visible: winRow.canPull
                                            icon: "󰆞"
                                            chipHeight: 24
                                            padX: 6
                                            iconSize: 12
                                            onClicked: {
                                                root.pullWindowItem(winRow.modelData);
                                                searchInput.forceActiveFocus();
                                            }
                                        }

                                        Chip {
                                            icon: "󰖲"
                                            active: winRow.modelData.floating
                                            chipHeight: 24
                                            padX: 6
                                            iconSize: 12
                                            onClicked: {
                                                root.toggleFloatItem(winRow.modelData);
                                                searchInput.forceActiveFocus();
                                            }
                                        }

                                        Chip {
                                            icon: "󰅖"
                                            danger: true
                                            chipHeight: 24
                                            padX: 6
                                            iconSize: 12
                                            onClicked: {
                                                root.closeWindowItem(winRow.modelData);
                                                searchInput.forceActiveFocus();
                                            }
                                        }
                                    }

                                    // Current window indicator (focusHistoryID === 0)
                                    Rectangle {
                                        visible: winRow.modelData.isCurrent
                                        anchors.verticalCenter: parent.verticalCenter
                                        height: 20
                                        width: Math.round(curTxt.implicitWidth) + 10
                                        radius: Theme.radiusPill
                                        color: Theme.accentTint
                                        border.width: 1
                                        border.color: Theme.accentBorder

                                        Text {
                                            id: curTxt
                                            anchors.centerIn: parent
                                            text: "Current"
                                            font.family: Theme.fontSans
                                            font.pixelSize: 9
                                            font.weight: Font.Bold
                                            color: Theme.accent
                                        }
                                    }

                                    // Floating / Fullscreen state badge
                                    Rectangle {
                                        visible: winRow.modelData.fullscreen || winRow.modelData.floating
                                        anchors.verticalCenter: parent.verticalCenter
                                        height: 20
                                        width: Math.round(stateTxt.implicitWidth) + 10
                                        radius: Theme.radiusPill
                                        color: Theme.alpha(Theme.tertiaryContainer, 0.45)
                                        border.width: 1
                                        border.color: Theme.alpha(Theme.tertiary, 0.40)

                                        Text {
                                            id: stateTxt
                                            anchors.centerIn: parent
                                            text: winRow.modelData.fullscreen ? "Full" : "Float"
                                            font.family: Theme.fontSans
                                            font.pixelSize: 9
                                            font.weight: Font.Bold
                                            color: Theme.tertiary
                                        }
                                    }

                                    // Workspace badge (WS N / Special)
                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        height: 20
                                        width: Math.round(wsTxt.implicitWidth) + 10
                                        radius: Theme.radiusPill
                                        color: Theme.alpha(Theme.surfaceHighest, 0.72)
                                        border.width: 1
                                        border.color: Theme.borderSoft

                                        Text {
                                            id: wsTxt
                                            anchors.centerIn: parent
                                            text: winRow.modelData.wsBadge
                                            font.family: Theme.fontMono
                                            font.pixelSize: 9
                                            font.weight: Font.Bold
                                            color: Theme.subtext
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // === 3. CLEAN FOOTER WITH KEYCAPS ===
                Row {
                    width: parent.width
                    height: 24
                    spacing: 10

                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4
                        KeyCap { label: "Enter"; pixelSize: 9; padX: 5; padY: 1 }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: "Focus"; font.family: Theme.fontSans; font.pixelSize: 10; color: Theme.inkFaint }
                    }

                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4
                        KeyCap { label: "Tab"; pixelSize: 9; padX: 5; padY: 1 }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: "Scope"; font.family: Theme.fontSans; font.pixelSize: 10; color: Theme.inkFaint }
                    }

                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 3
                        KeyCap { label: "Alt"; pixelSize: 9; padX: 5; padY: 1 }
                        KeyCap { label: "M"; pixelSize: 9; padX: 5; padY: 1 }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: "Pull"; font.family: Theme.fontSans; font.pixelSize: 10; color: Theme.inkFaint }
                    }

                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 3
                        KeyCap { label: "Alt"; pixelSize: 9; padX: 5; padY: 1 }
                        KeyCap { label: "F"; pixelSize: 9; padX: 5; padY: 1 }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: "Float"; font.family: Theme.fontSans; font.pixelSize: 10; color: Theme.inkFaint }
                    }

                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 3
                        KeyCap { label: "Alt"; pixelSize: 9; padX: 5; padY: 1 }
                        KeyCap { label: "W"; pixelSize: 9; padX: 5; padY: 1 }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: "Close"; font.family: Theme.fontSans; font.pixelSize: 10; color: Theme.inkFaint }
                    }

                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4
                        KeyCap { label: "Esc"; pixelSize: 9; padX: 5; padY: 1 }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: "Close"; font.family: Theme.fontSans; font.pixelSize: 10; color: Theme.inkFaint }
                    }
                }
            }
        }
    }
}
