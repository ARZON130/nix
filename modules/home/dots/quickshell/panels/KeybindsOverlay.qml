import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import ".."
import "../ui"
import "../services"

// Instant multi-column Hyprland Keybinds Cheat Sheet modal overlay.
// - Mounted strictly under LazyLoader in ShellBody (0 MB / 0% CPU when closed).
// - Queries `hyprctl binds -j` strictly on demand via KeybindsService.ensureLoaded().
// - Balances category cards across 2–3 scannable columns with tactile 3D KeyCap badges.
PanelWindow {
    id: root

    property bool open: false

    signal closeRequested()

    property bool _shown: false
    property bool _revealed: false
    property string searchQuery: ""
    property string activeCategory: "all"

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

    readonly property int screenW: (root.targetScreenObj && root.targetScreenObj.width > 0)
        ? Math.round(root.targetScreenObj.width) : 1920
    readonly property int screenH: (root.targetScreenObj && root.targetScreenObj.height > 0)
        ? Math.round(root.targetScreenObj.height) : 1080

    readonly property int modalW: Math.min(1260, Math.max(720, root.screenW - 110))
    readonly property int modalH: Math.min(780, Math.max(460, root.screenH - 110))
    readonly property int colCount: root.modalW >= 1060 ? 3 : 2

    readonly property var allCategoryNames: {
        const out = ["all"];
        const cats = KeybindsService.categories || [];
        for (let i = 0; i < cats.length; i++) {
            if (cats[i] && cats[i].name)
                out.push(cats[i].name);
        }
        return out;
    }

    readonly property var filteredCategories: KeybindsService.filterCategories(root.searchQuery, root.activeCategory)

    readonly property int visibleShortcutCount: {
        let total = 0;
        const cats = root.filteredCategories || [];
        for (let i = 0; i < cats.length; i++)
            total += cats[i].count || 0;
        return total;
    }

    // Greedy height-balanced distribution of category cards across colCount columns
    readonly property var balancedColumns: {
        const nCols = root.activeCategory !== "all" ? 1 : root.colCount;
        const cols = [];
        const weights = [];
        for (let c = 0; c < nCols; c++) {
            cols.push([]);
            weights.push(0);
        }
        const cats = root.filteredCategories || [];
        for (let i = 0; i < cats.length; i++) {
            const cat = cats[i];
            let best = 0;
            for (let c = 1; c < nCols; c++) {
                if (weights[c] < weights[best])
                    best = c;
            }
            cols[best].push(cat);
            weights[best] += (cat.items ? cat.items.length : 0) + 2;
        }
        return cols;
    }

    function categoryIcon(name) {
        if (name === "Apps & Shell") return "󰀻";
        if (name === "Windows & Layout") return "󰖯";
        if (name === "Workspaces") return "󰕮";
        if (name === "Screenshots & Recording") return "󰹑";
        if (name === "Media & Audio") return "󰕾";
        if (name === "Devices & Share") return "󰄜";
        if (name === "System") return "⏻";
        return "󰌌";
    }

    function cycleCategory(delta) {
        const list = root.allCategoryNames;
        if (list.length <= 1)
            return;
        const idx = Math.max(0, list.indexOf(root.activeCategory));
        root.activeCategory = list[(idx + delta + list.length) % list.length];
        scrollArea.contentY = 0;
    }

    function scrollBy(deltaPx) {
        const maxY = Math.max(0, scrollArea.contentHeight - scrollArea.height);
        scrollArea.contentY = Math.max(0, Math.min(maxY, scrollArea.contentY + deltaPx));
    }

    function _syncOpenState() {
        if (root.open) {
            closeTimer.stop();
            root.searchQuery = "";
            root.activeCategory = "all";
            kbSearchInput.text = "";
            scrollArea.contentY = 0;
            KeybindsService.ensureLoaded();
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
                overlayKeyScope.forceActiveFocus();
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

    WlrLayershell.namespace: "arzon-qs-keybinds"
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

    // Fullscreen dimmed backdrop
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, root._revealed ? 0.52 : 0.0)

        Behavior on color {
            ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast; easing.type: Easing.OutCubic }
        }

        MouseArea {
            anchors.fill: parent
            enabled: root.open
            onClicked: root.closeRequested()
        }
    }

    // Centered modal card
    Item {
        id: stage
        anchors.centerIn: parent
        width: root.modalW
        height: root.modalH
        opacity: root._revealed ? 1.0 : 0.0
        scale: root._revealed ? 1.0 : 0.95
        transformOrigin: Item.Center

        Behavior on opacity {
            enabled: root._shown && !root.reducedMotion
            Anim { type: Anim.FastEffects }
        }
        Behavior on scale {
            enabled: root._shown && !root.reducedMotion
            Anim { type: root._revealed ? Anim.DefaultSpatial : Anim.FastEffects }
        }

        // Clean elevation shadow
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
            color: Theme.alpha(Theme.mix(Theme.surfaceContainer, Theme.primaryContainer, 0.05), 0.96)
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
                anchors.leftMargin: 24
                anchors.rightMargin: 24
                y: 1
                height: 1
                color: Theme.alpha(Theme.text, 0.11)
            }

            FocusScope {
                id: overlayKeyScope
                anchors.fill: parent
                focus: root.open

                Keys.onPressed: (ev) => {
                    if (kbSearchInput.activeFocus) {
                        if (ev.key === Qt.Key_Escape) {
                            if (kbSearchInput.text !== "") {
                                kbSearchInput.text = "";
                            } else {
                                overlayKeyScope.forceActiveFocus();
                            }
                            ev.accepted = true;
                        } else if (ev.key === Qt.Key_Tab) {
                            root.cycleCategory(1);
                            ev.accepted = true;
                        } else if (ev.key === Qt.Key_Backtab) {
                            root.cycleCategory(-1);
                            ev.accepted = true;
                        }
                        return;
                    }

                    if (ev.key === Qt.Key_Escape) {
                        if (root.searchQuery !== "" || root.activeCategory !== "all") {
                            kbSearchInput.text = "";
                            root.searchQuery = "";
                            root.activeCategory = "all";
                            scrollArea.contentY = 0;
                        } else {
                            root.closeRequested();
                        }
                        ev.accepted = true;
                    } else if (ev.key === Qt.Key_Slash || ((ev.modifiers & Qt.ControlModifier) && ev.key === Qt.Key_F)) {
                        kbSearchInput.forceActiveFocus();
                        ev.accepted = true;
                    } else if (ev.key === Qt.Key_Tab) {
                        root.cycleCategory(1);
                        ev.accepted = true;
                    } else if (ev.key === Qt.Key_Backtab) {
                        root.cycleCategory(-1);
                        ev.accepted = true;
                    } else if (ev.key === Qt.Key_Down || ev.key === Qt.Key_J) {
                        root.scrollBy(64);
                        ev.accepted = true;
                    } else if (ev.key === Qt.Key_Up || ev.key === Qt.Key_K) {
                        root.scrollBy(-64);
                        ev.accepted = true;
                    } else if (ev.key === Qt.Key_PageDown) {
                        root.scrollBy(Math.round(scrollArea.height * 0.75));
                        ev.accepted = true;
                    } else if (ev.key === Qt.Key_PageUp) {
                        root.scrollBy(-Math.round(scrollArea.height * 0.75));
                        ev.accepted = true;
                    } else if (ev.key === Qt.Key_Home) {
                        scrollArea.contentY = 0;
                        ev.accepted = true;
                    } else if (ev.key === Qt.Key_End) {
                        scrollArea.contentY = Math.max(0, scrollArea.contentHeight - scrollArea.height);
                        ev.accepted = true;
                    }
                }

                Item {
                    anchors.fill: parent
                    anchors.margins: 18

                    // === 1. COMPACT HEADER ===
                    Item {
                        id: headerRow
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        height: 36

                        Row {
                            id: titleCluster
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 9

                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 30
                                height: 30
                                radius: Theme.radiusSm
                                color: Theme.accentTint
                                border.width: 1
                                border.color: Theme.accentBorder

                                Icon {
                                    anchors.centerIn: parent
                                    text: "󰌌"
                                    size: 16
                                    color: Theme.accent
                                }
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Keybinds"
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.fs(17)
                                font.weight: Font.Bold
                                color: Theme.text
                            }

                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                height: 20
                                width: Math.round(cntPillTxt.implicitWidth) + 12
                                radius: Theme.radiusPill
                                color: Theme.alpha(Theme.surfaceHighest, 0.72)
                                border.width: 1
                                border.color: Theme.borderSoft

                                Text {
                                    id: cntPillTxt
                                    anchors.centerIn: parent
                                    text: KeybindsService.loading
                                        ? "Loading..."
                                        : (root.visibleShortcutCount + " shortcuts"
                                            + (root.searchQuery === "" && root.activeCategory === "all" && KeybindsService.rawCount > KeybindsService.collapsedCount
                                                ? (" · " + KeybindsService.rawCount + " raw")
                                                : ""))
                                    font.family: Theme.fontMono
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    color: Theme.subtext
                                }
                            }
                        }

                        Row {
                            id: headerRight
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 6

                            Chip {
                                anchors.verticalCenter: parent.verticalCenter
                                icon: "󰑐"
                                chipHeight: 30
                                padX: 9
                                onClicked: KeybindsService.refresh()
                            }

                            Chip {
                                anchors.verticalCenter: parent.verticalCenter
                                icon: "󰅖"
                                chipHeight: 30
                                padX: 9
                                onClicked: root.closeRequested()
                            }
                        }

                        // Instant search input in header center-right
                        Rectangle {
                            anchors.left: titleCluster.right
                            anchors.leftMargin: 18
                            anchors.right: headerRight.left
                            anchors.rightMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            height: 32
                            radius: Theme.radiusPill
                            color: Theme.alpha(Theme.surfaceLow, 0.92)
                            border.width: 1
                            border.color: kbSearchInput.activeFocus ? Theme.accent : Theme.borderSoft

                            Behavior on border.color { ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast } }

                            Item {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 8

                                Icon {
                                    id: searchIco
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "󰍉"
                                    size: 14
                                    color: kbSearchInput.activeFocus ? Theme.accent : Theme.subtext
                                }

                                TextInput {
                                    id: kbSearchInput
                                    anchors.left: searchIco.right
                                    anchors.leftMargin: 8
                                    anchors.right: clearSearchBtn.visible ? clearSearchBtn.left : parent.right
                                    anchors.rightMargin: 6
                                    anchors.verticalCenter: parent.verticalCenter
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    color: Theme.text
                                    selectionColor: Theme.accent
                                    selectedTextColor: Theme.fgAccent
                                    clip: true
                                    onTextChanged: {
                                        root.searchQuery = text;
                                        scrollArea.contentY = 0;
                                    }

                                    Text {
                                        visible: kbSearchInput.text === ""
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width
                                        text: "Search shortcuts, keys, or actions..."
                                        font.family: Theme.fontSans
                                        font.pixelSize: 12
                                        color: Theme.inkFaint
                                        elide: Text.ElideRight
                                    }
                                }

                                Chip {
                                    id: clearSearchBtn
                                    visible: kbSearchInput.text !== ""
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    icon: "󰅖"
                                    chipHeight: 22
                                    padX: 5
                                    iconSize: 11
                                    onClicked: {
                                        kbSearchInput.text = "";
                                        kbSearchInput.forceActiveFocus();
                                    }
                                }
                            }
                        }
                    }

                    // === 2. CATEGORY FILTER PILLS ===
                    Flickable {
                        id: catStrip
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: headerRow.bottom
                        anchors.topMargin: 10
                        height: 28
                        contentWidth: catRow.implicitWidth
                        contentHeight: height
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        Row {
                            id: catRow
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 6

                            Repeater {
                                model: root.allCategoryNames

                                Chip {
                                    required property string modelData
                                    readonly property bool isAll: modelData === "all"
                                    icon: isAll ? "󰕰" : root.categoryIcon(modelData)
                                    label: isAll ? "All" : modelData
                                    active: root.activeCategory === modelData
                                    chipHeight: 25
                                    iconSize: 11
                                    fontSize: 10
                                    padX: 9
                                    onClicked: {
                                        root.activeCategory = modelData;
                                        scrollArea.contentY = 0;
                                        overlayKeyScope.forceActiveFocus();
                                    }
                                }
                            }
                        }
                    }

                    // === 3. MULTI-COLUMN SCROLLABLE CHEAT SHEET GRID ===
                    Flickable {
                        id: scrollArea
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: catStrip.bottom
                        anchors.topMargin: 12
                        anchors.bottom: footerRow.top
                        anchors.bottomMargin: 10
                        contentWidth: width
                        contentHeight: Math.max(height, multiColRow.implicitHeight)
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        Text {
                            visible: !KeybindsService.loading && root.filteredCategories.length === 0
                            anchors.centerIn: parent
                            text: root.searchQuery !== ""
                                ? ("No shortcuts matching \"" + root.searchQuery + "\"")
                                : "No Hyprland keybinds found"
                            font.family: Theme.fontSans
                            font.pixelSize: 13
                            color: Theme.subtext
                        }

                        Row {
                            id: multiColRow
                            visible: root.filteredCategories.length > 0
                            width: scrollArea.width
                            spacing: 12

                            readonly property int numCols: Math.max(1, root.balancedColumns.length)
                            readonly property int colW: Math.floor((width - spacing * (numCols - 1)) / numCols)

                            Repeater {
                                model: root.balancedColumns

                                Column {
                                    id: colStack
                                    required property var modelData
                                    width: multiColRow.colW
                                    spacing: 12

                                    Repeater {
                                        model: colStack.modelData

                                        // Category Card
                                        Rectangle {
                                            id: catCard
                                            required property var modelData
                                            width: colStack.width
                                            height: Math.ceil(catInnerCol.implicitHeight) + 22
                                            radius: Theme.radius
                                            color: Theme.alpha(Theme.surfaceLow, 0.78)
                                            border.width: 1
                                            border.color: Theme.borderSoft

                                            readonly property int targetKeyW: root.activeCategory !== "all" ? 210 : 138

                                            Column {
                                                id: catInnerCol
                                                anchors.left: parent.left
                                                anchors.right: parent.right
                                                anchors.top: parent.top
                                                anchors.margins: 11
                                                spacing: 6

                                                // Category Title + Count
                                                Item {
                                                    width: parent.width
                                                    height: 22

                                                    Row {
                                                        anchors.left: parent.left
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        spacing: 6

                                                        Icon {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            text: root.categoryIcon(catCard.modelData.name)
                                                            size: 13
                                                            color: Theme.accent
                                                        }

                                                        Text {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            text: catCard.modelData.name
                                                            font.family: Theme.fontSans
                                                            font.pixelSize: 12
                                                            font.weight: Font.Bold
                                                            color: Theme.accent
                                                        }
                                                    }

                                                    Rectangle {
                                                        anchors.right: parent.right
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        height: 18
                                                        width: Math.round(catCnt.implicitWidth) + 10
                                                        radius: Theme.radiusPill
                                                        color: Theme.accentTint

                                                        Text {
                                                            id: catCnt
                                                            anchors.centerIn: parent
                                                            text: String(catCard.modelData.count || 0)
                                                            font.family: Theme.fontMono
                                                            font.pixelSize: 9
                                                            font.weight: Font.Bold
                                                            color: Theme.accent
                                                        }
                                                    }
                                                }

                                                Rectangle {
                                                    width: parent.width
                                                    height: 1
                                                    color: Theme.alpha(Theme.borderSoft, 0.8)
                                                }

                                                // Shortcut rows inside this category
                                                Repeater {
                                                    model: catCard.modelData.items || []

                                                    Item {
                                                        id: bindRow
                                                        required property var modelData
                                                        width: parent.width
                                                        height: Math.max(26, Math.ceil(Math.max(keyWrap.implicitHeight, descTxt.implicitHeight)) + 4)

                                                        // Subtle alternating row readability tint
                                                        Rectangle {
                                                            anchors.fill: parent
                                                            anchors.leftMargin: -4
                                                            anchors.rightMargin: -4
                                                            radius: 6
                                                            color: bindMa.containsMouse ? Theme.tint5 : "transparent"
                                                        }

                                                        MouseArea {
                                                            id: bindMa
                                                            anchors.fill: parent
                                                            hoverEnabled: true
                                                            acceptedButtons: Qt.NoButton
                                                        }

                                                        Item {
                                                            id: keyWrap
                                                            anchors.left: parent.left
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            width: Math.max(Math.ceil(keyCapsRow.implicitWidth), catCard.targetKeyW)
                                                            implicitHeight: keyCapsRow.implicitHeight
                                                            height: implicitHeight

                                                            Row {
                                                                id: keyCapsRow
                                                                anchors.left: parent.left
                                                                anchors.verticalCenter: parent.verticalCenter
                                                                spacing: 3

                                                                Repeater {
                                                                    model: bindRow.modelData.keys || []

                                                                    Row {
                                                                        required property string modelData
                                                                        required property int index
                                                                        anchors.verticalCenter: parent.verticalCenter
                                                                        spacing: 3

                                                                        Text {
                                                                            visible: index > 0
                                                                            anchors.verticalCenter: parent.verticalCenter
                                                                            text: "+"
                                                                            font.family: Theme.fontMono
                                                                            font.pixelSize: 9
                                                                            font.weight: Font.Bold
                                                                            color: Theme.inkFaint
                                                                        }

                                                                        KeyCap {
                                                                            anchors.verticalCenter: parent.verticalCenter
                                                                            label: modelData
                                                                            pixelSize: 10
                                                                            padX: 6
                                                                            padY: 1
                                                                        }
                                                                    }
                                                                }
                                                            }
                                                        }

                                                        Text {
                                                            id: descTxt
                                                            anchors.left: keyWrap.right
                                                            anchors.leftMargin: 10
                                                            anchors.right: parent.right
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            text: bindRow.modelData.desc || ""
                                                            font.family: Theme.fontSans
                                                            font.pixelSize: 11
                                                            font.weight: Font.Medium
                                                            color: Theme.text
                                                            wrapMode: Text.WordWrap
                                                            maximumLineCount: 2
                                                            elide: Text.ElideRight
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // === 4. FOOTER LEGEND ===
                    Item {
                        id: footerRow
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: 18

                        Text {
                            anchors.left: parent.left
                            anchors.right: liveSrcLabel.left
                            anchors.rightMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            text: "/ Search · Tab Category · ↑↓ / PgUp-PgDn Scroll · Esc Clear/Close"
                            font.family: Theme.fontSans
                            font.pixelSize: 10
                            color: Theme.inkFaint
                            elide: Text.ElideRight
                        }

                        Text {
                            id: liveSrcLabel
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Live · hyprctl binds -j"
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
}
