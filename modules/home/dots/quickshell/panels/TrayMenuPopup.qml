import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Services.SystemTray
import ".."
import "../ui"
import "../services"

// Inline Material 3 DBus context menu for SystemTray items.
// Mounted strictly under LazyLoader in ShellBody (0 MB / 0 mapped surfaces when closed),
// instantiates QsMenuOpener strictly while open, supports icons, separators, checkboxes/radios,
// sliding submenus with Back navigation, lazy StateLayer ripples, and full keyboard navigation.
PopupSurface {
    id: root

    property var trayItem: null
    property string itemName: "App"
    property string itemIcon: ""

    readonly property bool reducedMotion: Theme.animScale <= 0.001 || HardwareService.gameMode

    align: "right"
    layerNamespace: "arzon-qs-tray"
    handleEscapeInternally: true
    panelWidth: 278
    panelHeight: Math.max(118, Math.min(440, menuLoader.item ? (menuLoader.item.desiredHeight + 28) : 164))

    onPopupKeyPressed: (ev) => {
        const host = menuLoader.item;
        if (ev.key === Qt.Key_Escape) {
            if (host && host.shown > 0)
                host.goBack();
            else
                root.closeRequested();
            ev.accepted = true;
            return;
        }
        if (!host)
            return;
        if (ev.key === Qt.Key_Backspace || ev.key === Qt.Key_Left || ev.key === Qt.Key_H) {
            if (host.shown > 0) {
                root.kbNavActive = true;
                host.goBack();
                ev.accepted = true;
            }
        } else if (ev.key === Qt.Key_Down || ev.key === Qt.Key_J) {
            root.kbNavActive = true;
            host.moveKbSelection(1);
            ev.accepted = true;
        } else if (ev.key === Qt.Key_Up || ev.key === Qt.Key_K) {
            root.kbNavActive = true;
            host.moveKbSelection(-1);
            ev.accepted = true;
        } else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter || ev.key === Qt.Key_Space || ev.key === Qt.Key_Right || ev.key === Qt.Key_L) {
            root.kbNavActive = true;
            host.activateKbSelection(ev.key === Qt.Key_Right || ev.key === Qt.Key_L);
            ev.accepted = true;
        }
    }

    function openFor(item, name, iconSrc) {
        root.trayItem = item || null;
        root.itemName = (name && String(name).trim() !== "") ? String(name).trim() : "App";
        root.itemIcon = String(iconSrc || "");
    }

    function cleanLabel(text) {
        return String(text || "")
            .replace(/__/g, "\u0001")
            .replace(/_/g, "")
            .replace(/\u0001/g, "_")
            .trim();
    }

    function resolveIcon(raw) {
        if (!raw)
            return "";
        const s = String(raw);
        const q = s.indexOf("?path=");
        if (q === -1)
            return s;
        const name = s.substring(0, q);
        return "file://" + s.substring(q + 6) + "/" + name.substring(name.lastIndexOf("/") + 1);
    }

    function isSeparatorEntry(entry) {
        return !entry || entry.isSeparator || (String(entry.text || "").trim() === "" && String(entry.icon || "") === "");
    }

    onOpenChanged: {
        if (root.open && menuLoader.item)
            menuLoader.item.resetMenu();
    }

    onTrayItemChanged: {
        if (menuLoader.item)
            menuLoader.item.resetMenu();
        if (root.open && !root.trayItem)
            root.closeRequested();
    }

    // Instantiated strictly while the popup surface is visible
    Loader {
        id: menuLoader
        anchors.fill: parent
        active: root.morphVisible && root.trayItem !== null

        sourceComponent: Item {
            id: menuHost
            anchors.fill: parent

            property var trail: []
            property int shown: 0
            property bool sliding: false
            property bool graceOver: false
            property int kbEntryIdx: -1

            readonly property Item activePage: (menuHost.shown >= 0 && menuHost.shown < pagesRep.count)
                ? pagesRep.itemAt(menuHost.shown)
                : null
            readonly property int activePageHeight: menuHost.activePage ? menuHost.activePage.contentHeight : 40
            readonly property bool noMenuEntries: !root.trayItem || !root.trayItem.hasMenu
                || (menuHost.graceOver && menuHost.shown === 0 && menuHost.activePage && menuHost.activePage.entryCount === 0)
            readonly property int bodyTargetHeight: menuHost.noMenuEntries ? 42 : Math.max(40, menuHost.activePageHeight)
            // Pure bottom-up height (never depends on parent height -> zero binding loops)
            readonly property int desiredHeight: 38 + 9 + Math.min(358, menuHost.bodyTargetHeight)

            function resetMenu() {
                slideTimer.stop();
                menuHost.sliding = false;
                menuHost.graceOver = false;
                menuHost.kbEntryIdx = -1;
                graceTimer.restart();
                menuHost.shown = 0;
                menuHost.trail = [];
                pagesModel.clear();
                pagesModel.append({ depth: 0 });
            }

            function _selectableIndices() {
                const pg = menuHost.activePage;
                if (!pg || !pg.cleanEntries)
                    return [];
                const out = [];
                for (let i = 0; i < pg.cleanEntries.length; i++) {
                    const e = pg.cleanEntries[i];
                    if (e && !root.isSeparatorEntry(e) && e.enabled)
                        out.push(i);
                }
                return out;
            }

            function moveKbSelection(delta) {
                const list = menuHost._selectableIndices();
                if (list.length === 0) {
                    menuHost.kbEntryIdx = -1;
                    return;
                }
                const curPos = list.indexOf(menuHost.kbEntryIdx);
                const nextPos = curPos < 0
                    ? (delta >= 0 ? 0 : list.length - 1)
                    : ((curPos + delta + list.length) % list.length);
                menuHost.kbEntryIdx = list[nextPos];
            }

            function activateKbSelection(submenuOnly) {
                const pg = menuHost.activePage;
                if (!pg || !pg.cleanEntries)
                    return;
                const idx = menuHost.kbEntryIdx;
                if (idx < 0 || idx >= pg.cleanEntries.length)
                    return;
                const e = pg.cleanEntries[idx];
                if (!e || root.isSeparatorEntry(e) || !e.enabled)
                    return;
                if (e.hasChildren) {
                    menuHost.pushSubmenu(e);
                } else if (!submenuOnly) {
                    e.triggered();
                    root.closeRequested();
                }
            }

            function pushSubmenu(entry) {
                if (!entry)
                    return;
                while (pagesModel.count > menuHost.shown + 1)
                    pagesModel.remove(pagesModel.count - 1);
                menuHost.trail = menuHost.trail.slice(0, menuHost.shown).concat([entry]);
                pagesModel.append({ depth: menuHost.trail.length });
                menuHost.kbEntryIdx = -1;
                menuHost.sliding = !root.reducedMotion;
                if (menuHost.sliding)
                    slideTimer.restart();
                menuHost.shown = menuHost.trail.length;
            }

            function goBack() {
                if (menuHost.shown <= 0)
                    return;
                menuHost.kbEntryIdx = -1;
                menuHost.sliding = !root.reducedMotion;
                if (menuHost.sliding)
                    slideTimer.restart();
                menuHost.shown = menuHost.shown - 1;
                if (!menuHost.sliding) {
                    while (pagesModel.count > menuHost.shown + 1)
                        pagesModel.remove(pagesModel.count - 1);
                    menuHost.trail = menuHost.trail.slice(0, menuHost.shown);
                }
            }

            Component.onCompleted: menuHost.resetMenu()
            Component.onDestruction: {
                graceTimer.stop();
                slideTimer.stop();
            }

            Timer {
                id: graceTimer
                interval: 320
                repeat: false
                onTriggered: menuHost.graceOver = true
            }

            Timer {
                id: slideTimer
                interval: Math.max(120, Theme.durEmphasized + 30)
                repeat: false
                onTriggered: {
                    menuHost.sliding = false;
                    while (pagesModel.count > menuHost.shown + 1)
                        pagesModel.remove(pagesModel.count - 1);
                    menuHost.trail = menuHost.trail.slice(0, menuHost.shown);
                }
            }

            ListModel {
                id: pagesModel
            }

            // === Header ===
            Item {
                id: headerBar
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: 36

                Row {
                    anchors.left: parent.left
                    anchors.right: headerActions.left
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 9

                    Item {
                        width: 22
                        height: 22
                        anchors.verticalCenter: parent.verticalCenter

                        Image {
                            id: hdrImg
                            anchors.centerIn: parent
                            width: 18
                            height: 18
                            source: root.itemIcon
                            sourceSize.width: 36
                            sourceSize.height: 36
                            fillMode: Image.PreserveAspectFit
                            smooth: true
                            mipmap: true
                            asynchronous: false
                            cache: false
                            visible: status === Image.Ready
                        }

                        Rectangle {
                            anchors.fill: parent
                            radius: 11
                            color: Theme.accentTint
                            visible: hdrImg.status !== Image.Ready

                            Text {
                                anchors.centerIn: parent
                                text: root.itemName.charAt(0).toUpperCase()
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                color: Theme.accent
                            }
                        }
                    }

                    Text {
                        width: Math.max(40, parent.width - 31)
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.itemName
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        font.weight: Font.Bold
                        color: Theme.text
                        elide: Text.ElideRight
                    }
                }

                Row {
                    id: headerActions
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4

                    // Quick Activate button when item supports primary click
                    Rectangle {
                        visible: !!root.trayItem && !root.trayItem.onlyMenu
                        width: 26
                        height: 26
                        radius: 8
                        color: actMa.containsMouse ? Theme.tint10 : "transparent"

                        Text {
                            anchors.centerIn: parent
                            text: "󰏌"
                            font.family: Theme.iconFont
                            font.pixelSize: 14
                            color: actMa.containsMouse ? Theme.accent : Theme.subtext
                        }

                        MouseArea {
                            id: actMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (root.trayItem)
                                    root.trayItem.activate();
                                root.closeRequested();
                            }
                        }
                    }

                    Rectangle {
                        width: 26
                        height: 26
                        radius: 8
                        color: closeMa.containsMouse ? Theme.tint10 : "transparent"

                        Text {
                            anchors.centerIn: parent
                            text: "󰅖"
                            font.family: Theme.iconFont
                            font.pixelSize: 13
                            color: closeMa.containsMouse ? Theme.text : Theme.subtext
                        }

                        MouseArea {
                            id: closeMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.closeRequested()
                        }
                    }
                }
            }

            Rectangle {
                id: headerDivider
                anchors.top: headerBar.bottom
                anchors.topMargin: 4
                anchors.left: parent.left
                anchors.right: parent.right
                height: 1
                color: Theme.borderSoft
            }

            // === Sliding Recursive Menu Viewport ===
            Item {
                id: viewport
                anchors.top: headerDivider.bottom
                anchors.topMargin: 6
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                clip: true

                // Fallback single action row when app exposes no DBus menu entries
                Rectangle {
                    id: fallbackRow
                    visible: menuHost.noMenuEntries
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: 36
                    radius: fbMa.containsMouse ? Theme.radiusSm : Math.max(4, Theme.radiusSm - 2)
                    color: fbMa.pressed ? Theme.accentTint : (fbMa.containsMouse ? Theme.tint10 : "transparent")

                    Behavior on color { ColorAnimation { duration: 120 } }

                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 10

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "󰏌"
                            font.family: Theme.iconFont
                            font.pixelSize: 15
                            color: Theme.accent
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Open " + root.itemName
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: Theme.text
                            elide: Text.ElideRight
                        }
                    }

                    MouseArea {
                        id: fbMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (root.trayItem)
                                root.trayItem.activate();
                            root.closeRequested();
                        }
                    }
                }

                // Menu pages stack (depth 0 = root menu, depth > 0 = pushed submenus)
                Repeater {
                    id: pagesRep
                    model: pagesModel

                    Flickable {
                        id: pageFlick
                        required property int index

                        readonly property var parentEntry: (index > 0 && (index - 1) < menuHost.trail.length)
                            ? menuHost.trail[index - 1]
                            : null
                        readonly property var menuHandle: (index === 0)
                            ? (root.trayItem ? root.trayItem.menu : null)
                            : pageFlick.parentEntry

                        readonly property var cleanEntries: {
                            const raw = (opener.children && opener.children.values) ? opener.children.values : [];
                            const out = [];
                            for (let i = 0; i < raw.length; i++) {
                                const e = raw[i];
                                if (!e)
                                    continue;
                                if (root.isSeparatorEntry(e) && (out.length === 0 || root.isSeparatorEntry(out[out.length - 1])))
                                    continue;
                                out.push(e);
                            }
                            while (out.length > 0 && root.isSeparatorEntry(out[out.length - 1]))
                                out.pop();
                            return out;
                        }

                        readonly property int entryCount: pageFlick.cleanEntries.length
                        readonly property bool hasLeadingCol: pageFlick.cleanEntries.some((e) => {
                            return !root.isSeparatorEntry(e)
                                && (String(e.icon || "") !== "" || e.buttonType !== QsMenuButtonType.None);
                        })
                        readonly property int contentHeight: Math.round(pageCol.implicitHeight)

                        x: (pageFlick.index - menuHost.shown) * viewport.width
                        y: 0
                        width: viewport.width
                        height: viewport.height
                        contentWidth: viewport.width
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        visible: !menuHost.noMenuEntries && (pageFlick.index === menuHost.shown || menuHost.sliding)

                        Behavior on x {
                            enabled: menuHost.sliding
                            Anim { type: Anim.Emphasized }
                        }

                        QsMenuOpener {
                            id: opener
                            menu: pageFlick.menuHandle
                        }

                        Column {
                            id: pageCol
                            width: pageFlick.width
                            spacing: 2

                            // Submenu Back navigation row
                            Item {
                                visible: pageFlick.index > 0
                                width: parent.width
                                height: visible ? 42 : 0

                                Rectangle {
                                    anchors.top: parent.top
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    height: 34
                                    radius: backMa.containsMouse ? Theme.radiusSm : Math.max(4, Theme.radiusSm - 2)
                                    color: backMa.pressed ? Theme.accentTint : (backMa.containsMouse ? Theme.tint10 : "transparent")

                                    Behavior on color { ColorAnimation { duration: 120 } }

                                    Row {
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 10
                                        spacing: 8

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "󰁍"
                                            font.family: Theme.iconFont
                                            font.pixelSize: 14
                                            color: Theme.accent
                                        }

                                        Text {
                                            width: Math.max(40, parent.width - 24)
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: pageFlick.parentEntry ? root.cleanLabel(pageFlick.parentEntry.text) : "Back"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 12
                                            font.weight: Font.DemiBold
                                            color: Theme.subtext
                                            elide: Text.ElideRight
                                        }
                                    }

                                    MouseArea {
                                        id: backMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: menuHost.goBack()
                                    }
                                }

                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.leftMargin: 8
                                    anchors.rightMargin: 8
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: 3
                                    height: 1
                                    color: Theme.borderSoft
                                }
                            }

                            // Menu entries
                            Repeater {
                                model: pageFlick.cleanEntries

                                Item {
                                    id: entryRow
                                    required property var modelData
                                    required property int index
                                    readonly property var entry: entryRow.modelData
                                    readonly property bool isSep: root.isSeparatorEntry(entryRow.entry)
                                    readonly property bool isDisabled: !entryRow.isSep && !!entryRow.entry && !entryRow.entry.enabled
                                    readonly property bool isSubmenu: !entryRow.isSep && !!entryRow.entry && !!entryRow.entry.hasChildren
                                    readonly property bool isCheck: !entryRow.isSep && !!entryRow.entry && entryRow.entry.buttonType === QsMenuButtonType.CheckBox
                                    readonly property bool isRadio: !entryRow.isSep && !!entryRow.entry && entryRow.entry.buttonType === QsMenuButtonType.RadioButton
                                    readonly property bool isChecked: (entryRow.isCheck || entryRow.isRadio) && !!entryRow.entry && entryRow.entry.checkState !== Qt.Unchecked
                                    readonly property string labelText: (entryRow.isSep || !entryRow.entry) ? "" : root.cleanLabel(entryRow.entry.text)
                                    readonly property string iconSrc: (entryRow.isSep || !entryRow.entry) ? "" : root.resolveIcon(entryRow.entry.icon)
                                    readonly property bool symbolic: entryRow.iconSrc.indexOf("symbolic") !== -1

                                    width: pageCol.width
                                    height: entryRow.isSep ? 9 : 34

                                    // Separator
                                    Rectangle {
                                        visible: entryRow.isSep
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.leftMargin: 8
                                        anchors.rightMargin: 8
                                        height: 1
                                        color: Theme.borderSoft
                                    }

                                    // Interactive entry row
                                    Rectangle {
                                        id: entryBg
                                        readonly property bool kbFocused: root.kbNavActive && pageFlick.index === menuHost.shown && entryRow.index === menuHost.kbEntryIdx
                                        visible: !entryRow.isSep
                                        anchors.fill: parent
                                        radius: (entryMa.containsMouse || entryRow.isChecked || kbFocused) ? Theme.radiusSm : Math.max(4, Theme.radiusSm - 2)
                                        color: entryRow.isDisabled
                                            ? "transparent"
                                            : (entryMa.pressed
                                                ? Theme.alpha(Theme.accent, 0.24)
                                                : ((entryRow.isChecked || kbFocused)
                                                    ? Theme.accentTint
                                                    : (entryMa.containsMouse ? Theme.tint10 : "transparent")))
                                        border.width: kbFocused ? 1 : 0
                                        border.color: Theme.accent
                                        clip: true

                                        Behavior on color { ColorAnimation { duration: root.reducedMotion ? 0 : 120 } }

                                        StateLayer {
                                            id: entryState
                                            visible: !entryRow.isDisabled
                                            autoRipple: false
                                            hovered: entryMa.containsMouse
                                            pressed: entryMa.pressed
                                            radius: entryBg.radius
                                            tint: Theme.accent
                                        }

                                        // Leading icon or checkbox/radio glyph
                                        Item {
                                            id: leadBox
                                            visible: pageFlick.hasLeadingCol
                                            anchors.left: parent.left
                                            anchors.leftMargin: 9
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: 18
                                            height: 18
                                            opacity: entryRow.isDisabled ? 0.38 : 1.0

                                            Text {
                                                visible: entryRow.isCheck || entryRow.isRadio
                                                anchors.centerIn: parent
                                                text: entryRow.isRadio
                                                    ? (entryRow.isChecked ? "󰄴" : "󰄰")
                                                    : (entryRow.isChecked ? "󰄲" : "󰄱")
                                                font.family: Theme.iconFont
                                                font.pixelSize: 15
                                                color: entryRow.isChecked ? Theme.accent : Theme.subtext
                                            }

                                            Image {
                                                visible: !entryRow.isCheck && !entryRow.isRadio && entryRow.iconSrc !== "" && status === Image.Ready
                                                anchors.centerIn: parent
                                                width: 16
                                                height: 16
                                                source: entryRow.iconSrc
                                                sourceSize.width: 32
                                                sourceSize.height: 32
                                                fillMode: Image.PreserveAspectFit
                                                smooth: true
                                                mipmap: true
                                                asynchronous: false
                                                cache: false
                                                layer.enabled: entryRow.symbolic

                                                layer.effect: MultiEffect {
                                                    brightness: 1.0
                                                    colorization: 1.0
                                                    colorizationColor: Theme.subtext
                                                }
                                            }
                                        }

                                        Text {
                                            anchors.left: parent.left
                                            anchors.leftMargin: pageFlick.hasLeadingCol ? 35 : 11
                                            anchors.right: subChevron.visible ? subChevron.left : parent.right
                                            anchors.rightMargin: subChevron.visible ? 4 : 10
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: entryRow.labelText
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 12
                                            font.weight: entryRow.isChecked ? Font.DemiBold : Font.Medium
                                            color: entryRow.isChecked ? Theme.accent : Theme.text
                                            opacity: entryRow.isDisabled ? 0.38 : 1.0
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            id: subChevron
                                            visible: entryRow.isSubmenu
                                            anchors.right: parent.right
                                            anchors.rightMargin: 8
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "󰅂"
                                            font.family: Theme.iconFont
                                            font.pixelSize: 14
                                            color: Theme.subtext
                                            opacity: entryRow.isDisabled ? 0.38 : 1.0
                                        }

                                        MouseArea {
                                            id: entryMa
                                            anchors.fill: parent
                                            enabled: !entryRow.isDisabled
                                            hoverEnabled: !entryRow.isDisabled
                                            cursorShape: entryRow.isDisabled ? Qt.ArrowCursor : Qt.PointingHandCursor
                                            onPressed: (mouse) => entryState.triggerRipple(mouse.x, mouse.y)
                                            onClicked: {
                                                if (!entryRow.entry)
                                                    return;
                                                if (entryRow.isSubmenu) {
                                                    menuHost.pushSubmenu(entryRow.entry);
                                                    return;
                                                }
                                                entryRow.entry.triggered();
                                                root.closeRequested();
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
    }
}
