import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import ".."
import "../ui"
import "../services"

// Polished Raycast/Orpheus-inspired native Hybrid Command Palette & Rest Dashboard.
// Fullscreen dimmed backdrop (rgba(0,0,0,0.48)), centered 680px card with 20px padding,
// compact dynamic filter pills, and prefixes: ";" Files, ">" Run Command, "/" Actions.
PanelWindow {
    id: root

    property bool open: false

    signal closeRequested()
    signal actionTriggered(string actionId)

    property bool _shown: false
    property bool _revealed: false
    property int selectedIndex: 0
    property string armedConfirmId: ""
    property bool wipeArmed: false
    property string toastText: ""
    readonly property bool clipboardModeActive: dispatcher.effectiveMode === "clipboard"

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

    readonly property int screenW: (root.targetScreenObj && root.targetScreenObj.width > 0)
        ? Math.round(root.targetScreenObj.width) : 1920
    readonly property int screenH: (root.targetScreenObj && root.targetScreenObj.height > 0)
        ? Math.round(root.targetScreenObj.height) : 1080

    readonly property int modalW: Math.min(680, Math.max(520, root.screenW - 80))
    readonly property int maxModalH: Math.min(580, Math.max(360, root.screenH - 140))

    readonly property bool showFilterStrip: !dispatcher.isRestState || searchInput.text !== ""

    readonly property int desiredModalH: {
        const pad = 40; // 20px top + 20px bottom
        const searchH = 46;
        const filterH = root.showFilterStrip ? 38 : 0;
        const footerH = 22;
        const gaps = root.showFilterStrip ? 34 : 24;
        if (dispatcher.isRestState) {
            return Math.min(root.maxModalH, pad + searchH + restDash.implicitHeight + footerH + gaps);
        }
        const n = dispatcher.results.length;
        const rowEst = dispatcher.effectiveMode === "clipboard" ? 64 : 52;
        const listH = n === 0 ? 74 : Math.min(360, n * rowEst + Math.max(0, n - 1) * 4);
        return Math.min(root.maxModalH, pad + searchH + filterH + listH + footerH + gaps);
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

    function showToast(msg) {
        root.toastText = msg;
        toastTimer.restart();
    }

    function _syncOpenState() {
        if (root.open) {
            closeTimer.stop();
            wipeResetTimer.stop();
            root.armedConfirmId = "";
            root.wipeArmed = false;
            root.toastText = "";
            root.selectedIndex = 0;
            dispatcher.filterTab = "all";
            searchInput.text = "";
            if (Prefs.animSpeed === "off") {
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
            wipeResetTimer.stop();
            root.armedConfirmId = "";
            root.wipeArmed = false;
            root._revealed = false;
            if (root._shown) {
                if (Prefs.animSpeed === "off")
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
        toastTimer.stop();
        wipeResetTimer.stop();
    }

    onOpenChanged: root._syncOpenState()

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

    LauncherDispatcher {
        id: dispatcher
        active: root.open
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

    Binding {
        target: root
        property: "screen"
        value: root.targetScreenObj
        when: root.targetScreenObj !== null
    }

    visible: root._shown
    color: "transparent"

    WlrLayershell.namespace: "arzon-qs-launcher"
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

    // Subtle full-screen dimmed backdrop (rgba(0,0,0,0.48)) — clicking anywhere outside closes palette
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, root._revealed ? 0.48 : 0.0)

        Behavior on color {
            ColorAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic }
        }

        MouseArea {
            anchors.fill: parent
            enabled: root.open
            onClicked: root.closeRequested()
        }
    }

    // === CENTERED 680px FLOATING PALETTE CARD ===
    Item {
        id: stage
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.max(Prefs.barHeight + 44, Math.round((parent.height - root.maxModalH) * 0.36))
        width: root.modalW
        height: root.desiredModalH
        opacity: root._revealed ? 1.0 : 0.0
        scale: root._revealed ? 1.0 : 0.95
        transformOrigin: Item.Top

        Behavior on height {
            enabled: root._shown
            Anim { type: Anim.FastSpatial }
        }
        Behavior on opacity {
            enabled: root._shown
            Anim { type: Anim.FastEffects }
        }
        Behavior on scale {
            enabled: root._shown
            Anim { type: root._revealed ? Anim.DefaultSpatial : Anim.FastEffects }
        }

        // Two-tier clean elevation shadow
        Rectangle {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 8
            width: parent.width + 20
            height: parent.height + 16
            radius: Theme.radius + 12
            color: Qt.rgba(0, 0, 0, 0.34)
        }
        Rectangle {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 3
            width: parent.width + 6
            height: parent.height + 6
            radius: Theme.radius + 7
            color: Qt.rgba(0, 0, 0, 0.42)
        }

        Rectangle {
            id: surface
            anchors.fill: parent
            radius: Theme.radius + 4
            color: Theme.alpha(Theme.mix(Theme.surfaceContainer, Theme.primaryContainer, 0.06), 0.96)
            border.width: 1
            border.color: Theme.pillBorder
            clip: true

            // Swallow clicks inside the palette card
            MouseArea {
                anchors.fill: parent
            }

            // Inner top specular rim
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
                anchors.margins: 20
                spacing: 12

                // === 1. SEARCH BAR ===
                Rectangle {
                    width: parent.width
                    height: 46
                    radius: Theme.radius
                    color: Theme.alpha(Theme.surfaceLow, 0.94)
                    border.width: 1
                    border.color: searchInput.activeFocus ? Theme.accent : Theme.borderSoft

                    Item {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 10

                        Icon {
                            id: leadGlyph
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.modeGlyph
                            size: 18
                            color: Theme.accent
                        }

                        TextInput {
                            id: searchInput
                            anchors.left: leadGlyph.right
                            anchors.leftMargin: 11
                            anchors.right: trailingMeta.left
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            font.family: dispatcher.effectiveMode === "run" ? Theme.fontMono : Theme.fontSans
                            font.pixelSize: 15
                            font.weight: Font.Medium
                            color: Theme.text
                            selectionColor: Theme.accent
                            selectedTextColor: Theme.fgAccent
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
                                text: "Search apps & windows... (; files · > cmd · / actions · : clip)"
                                font.family: Theme.fontSans
                                font.pixelSize: 13
                                color: Theme.inkFaint
                                elide: Text.ElideRight
                            }
                        }

                        Row {
                            id: trailingMeta
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 6

                            Chip {
                                anchors.verticalCenter: parent.verticalCenter
                                icon: "󰅌"
                                active: dispatcher.effectiveMode === "clipboard"
                                chipHeight: 24
                                padX: 7
                                onClicked: root.ensurePrefix(":")
                            }

                            Rectangle {
                                visible: !dispatcher.isRestState
                                anchors.verticalCenter: parent.verticalCenter
                                height: 22
                                width: cntTxt.implicitWidth + 12
                                radius: Theme.radiusPill
                                color: Theme.accentTint
                                border.width: 1
                                border.color: Theme.accentBorder

                                Text {
                                    id: cntTxt
                                    anchors.centerIn: parent
                                    text: String(dispatcher.results.length)
                                    font.family: Theme.fontMono
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    color: Theme.accent
                                }
                            }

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
                        }
                    }
                }

                // === 2. COMPACT DYNAMIC FILTER PILLS (hug text; prefixes appear dynamically) ===
                Item {
                    opacity: root.showFilterStrip ? 1.0 : 0.0
                    visible: root.showFilterStrip
                    width: parent.width
                    height: 26

                    Behavior on opacity { Anim { type: Anim.FastEffects } }

                    Row {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6

                        Repeater {
                            model: root.filterModel

                            Chip {
                                required property var modelData
                                readonly property bool isActive: !dispatcher.hasExplicitPrefix && dispatcher.filterTab === modelData.id
                                icon: modelData.icon
                                label: modelData.label
                                active: isActive
                                iconSize: 11
                                fontSize: 11
                                chipHeight: 26
                                padX: 10
                                onClicked: {
                                    if (dispatcher.hasExplicitPrefix)
                                        searchInput.text = dispatcher.searchTerm;
                                    dispatcher.filterTab = modelData.id;
                                    root.selectedIndex = 0;
                                    searchInput.forceActiveFocus();
                                }
                            }
                        }

                        // Dynamic active-prefix pill (only appears when user types ";", ">", "/", or ":")
                        Chip {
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
                            padX: 10
                            onClicked: {
                                root.wipeArmed = false;
                                wipeResetTimer.stop();
                                searchInput.text = "";
                                dispatcher.filterTab = "all";
                                searchInput.forceActiveFocus();
                            }
                        }
                    }

                    Chip {
                        visible: dispatcher.effectiveMode === "clipboard" && dispatcher.results.length > 0
                        anchors.right: parent.right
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
                }

                // === 3A. REST DASHBOARD (when search is empty & filter is All) ===
                RestDashboard {
                    id: restDash
                    opacity: dispatcher.isRestState ? 1.0 : 0.0
                    visible: dispatcher.isRestState
                    width: parent.width

                    Behavior on opacity { Anim { type: Anim.FastEffects } }
                }

                // === 3B. RESULTS LIST ===
                Item {
                    opacity: !dispatcher.isRestState ? 1.0 : 0.0
                    visible: !dispatcher.isRestState
                    width: parent.width
                    height: dispatcher.results.length === 0
                        ? 74
                        : Math.min(360, dispatcher.results.length * (dispatcher.effectiveMode === "clipboard" ? 64 : 52) + Math.max(0, dispatcher.results.length - 1) * 4)

                    Behavior on opacity { Anim { type: Anim.FastEffects } }

                    Text {
                        visible: dispatcher.results.length === 0
                        anchors.centerIn: parent
                        text: dispatcher.emptyHint
                        font.family: Theme.fontSans
                        font.pixelSize: 12
                        color: Theme.subtext
                    }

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
                            height: isClipImage ? 78 : (isClip ? 56 : 52)
                            radius: Theme.radiusSm
                            color: isArmed
                                ? Theme.alpha(Theme.error, 0.22)
                                : (isSelected ? Theme.accentTint : (rowMa.containsMouse ? Theme.tint5 : Theme.alpha(Theme.surfaceLow, 0.58)))
                            border.width: 1
                            border.color: isArmed
                                ? Theme.error
                                : (isSelected ? Theme.accentBorder : Theme.borderSoft)

                            Behavior on color { ColorAnimation { duration: Theme.animFast } }
                            Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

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

                                RoundedArt {
                                    id: clipThumbArt
                                    visible: rowItem.isClipImage
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 96
                                    height: 60
                                    radius: Theme.radiusSm
                                    source: rowItem.clipThumbSrc
                                    cacheImage: false
                                    fallbackIcon: "󰋩"
                                    iconSize: 18
                                    maxSourceWidth: 220
                                    maxSourceHeight: 120
                                    borderColor: rowItem.isSelected ? Theme.accentBorder : Theme.borderSoft
                                }

                                Rectangle {
                                    id: leadBox
                                    visible: !rowItem.isClipImage
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 34
                                    height: 34
                                    radius: Theme.radiusSm
                                    color: rowItem.isRun
                                        ? Theme.alpha(Theme.primary, 0.18)
                                        : (rowItem.isClipPinned ? Theme.accentTint : Theme.alpha(Theme.surfaceHigh, 0.85))
                                    border.width: 1
                                    border.color: (rowItem.isSelected || rowItem.isClipPinned) ? Theme.accentBorder : Theme.borderSoft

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
                                        color: rowItem.isArmed ? Theme.error : Theme.accent
                                    }
                                }

                                Column {
                                    anchors.left: rowItem.isClipImage ? clipThumbArt.right : leadBox.right
                                    anchors.leftMargin: 10
                                    anchors.right: rowItem.isClip ? clipActionsRow.left : rightBadges.left
                                    anchors.rightMargin: 10
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 2

                                    Text {
                                        width: parent.width
                                        text: rowItem.isArmed ? ("Confirm " + rowItem.modelData.title + "?") : rowItem.modelData.title
                                        font.family: rowItem.isRun ? Theme.fontMono : Theme.fontSans
                                        font.pixelSize: rowItem.isClip ? 12 : 13
                                        font.weight: (rowItem.isSelected || rowItem.isRun) ? Font.Bold : Font.DemiBold
                                        color: rowItem.isArmed ? Theme.error : (rowItem.isSelected ? Theme.accent : Theme.text)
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
                                            color: Theme.accentTint
                                            border.width: 1
                                            border.color: Theme.accentBorder

                                            Text {
                                                id: pinBadgeTxt
                                                anchors.centerIn: parent
                                                text: "Pinned"
                                                font.family: Theme.fontSans
                                                font.pixelSize: 9
                                                font.weight: Font.Bold
                                                color: Theme.accent
                                            }
                                        }

                                        Rectangle {
                                            visible: rowItem.isClipImage && rowItem.modelData.badge !== ""
                                            anchors.verticalCenter: parent.verticalCenter
                                            height: 16
                                            width: dimBadgeTxt.implicitWidth + 8
                                            radius: Theme.radiusPill
                                            color: Theme.alpha(Theme.surfaceHighest, 0.72)
                                            border.width: 1
                                            border.color: Theme.borderSoft

                                            Text {
                                                id: dimBadgeTxt
                                                anchors.centerIn: parent
                                                text: rowItem.modelData.badge
                                                font.family: Theme.fontMono
                                                font.pixelSize: 9
                                                font.weight: Font.Bold
                                                color: Theme.subtext
                                            }
                                        }

                                        Text {
                                            visible: !rowItem.isClip
                                            width: parent.width
                                            text: rowItem.isArmed ? "Press Enter again to execute · Esc to cancel" : rowItem.modelData.subtitle
                                            font.family: Theme.fontSans
                                            font.pixelSize: 11
                                            color: rowItem.isArmed ? Theme.error : Theme.inkMuted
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
                                    spacing: 5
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

                                Row {
                                    id: rightBadges
                                    visible: !rowItem.isClip
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 5

                                    Rectangle {
                                        visible: rowItem.modelData.badge !== ""
                                        anchors.verticalCenter: parent.verticalCenter
                                        height: 20
                                        width: badgeTxt.implicitWidth + 10
                                        radius: Theme.radiusPill
                                        color: rowItem.isArmed
                                            ? Theme.alpha(Theme.error, 0.24)
                                            : Theme.alpha(Theme.surfaceHighest, 0.72)
                                        border.width: 1
                                        border.color: rowItem.isArmed ? Theme.error : Theme.borderSoft

                                        Text {
                                            id: badgeTxt
                                            anchors.centerIn: parent
                                            text: rowItem.modelData.badge
                                            font.family: Theme.fontSans
                                            font.pixelSize: 9
                                            font.weight: Font.Bold
                                            color: rowItem.isArmed ? Theme.error : Theme.subtext
                                        }
                                    }

                                    Rectangle {
                                        visible: rowItem.index < 9
                                        anchors.verticalCenter: parent.verticalCenter
                                        height: 20
                                        width: altTxt.implicitWidth + 10
                                        radius: 5
                                        color: rowItem.isSelected
                                            ? Theme.alpha(Theme.primary, 0.24)
                                            : Theme.alpha(Theme.surfaceLow, 0.85)
                                        border.width: 1
                                        border.color: rowItem.isSelected ? Theme.accentBorder : Theme.borderSoft

                                        Text {
                                            id: altTxt
                                            anchors.centerIn: parent
                                            text: "Alt+" + (rowItem.index + 1)
                                            font.family: Theme.fontMono
                                            font.pixelSize: 9
                                            font.weight: Font.Bold
                                            color: rowItem.isSelected ? Theme.accent : Theme.inkFaint
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // === 4. FOOTER LEGEND / LIVE FEEDBACK ===
                Item {
                    width: parent.width
                    height: 18

                    Text {
                        anchors.left: parent.left
                        anchors.right: modeLabel.left
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.toastText !== ""
                            ? root.toastText
                            : (dispatcher.effectiveMode === "clipboard"
                               ? "↑↓ Move · ↵ Copy · Ctrl+P Pin · Shift+Del Remove · Esc Clear"
                               : (dispatcher.effectiveMode === "run"
                                  ? "↵ Run background · Shift+↵ Run in Alacritty · Esc Clear"
                                  : "↑↓ Move · ↵ Run · Tab Filter · Alt+1–9 Quick · Esc Clear/Close"))
                        font.family: Theme.fontSans
                        font.pixelSize: 10
                        font.weight: root.toastText !== "" ? Font.Bold : Font.Medium
                        color: root.toastText !== ""
                            ? (root.armedConfirmId !== "" ? Theme.error : Theme.success)
                            : Theme.inkFaint
                        elide: Text.ElideRight
                    }

                    Text {
                        id: modeLabel
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: dispatcher.busy ? "Searching..." : (dispatcher.isRestState ? "Arzon Palette" : dispatcher.effectiveMode.toUpperCase())
                        font.family: Theme.fontMono
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        color: Theme.accent
                    }
                }
            }
        }
    }
}
