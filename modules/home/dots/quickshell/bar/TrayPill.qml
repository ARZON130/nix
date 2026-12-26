import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Services.SystemTray
import ".."
import "../ui"
import "../services"

// Native SystemTray bar pill with optional Compact Pile mode, per-icon anchored
// Material 3 DBus context menu, tactile lazy StateLayers, and on-demand hover tooltip.
// Auto-hides completely when empty; zero idle timers or mapped popup surfaces.
Pill {
    id: root

    property bool pileExpanded: false
    property bool suppressTooltip: false

    property Item _hoveredSlot: null
    property string _hoveredTitle: ""
    property bool _tooltipVisible: false

    signal menuRequested(var trayItem, string itemName, string itemIcon, var anchorItem)

    readonly property bool reducedMotion: Theme.animScale <= 0.001 || HardwareService.gameMode

    readonly property var orderedItems: {
        const raw = (SystemTray.items && SystemTray.items.values) ? SystemTray.items.values : [];
        const list = [];
        for (let i = 0; i < raw.length; i++) {
            if (raw[i])
                list.push(raw[i]);
        }
        list.sort((a, b) => {
            const ra = (a.status === Status.NeedsAttention) ? 0 : (a.status === Status.Passive ? 2 : 1);
            const rb = (b.status === Status.NeedsAttention) ? 0 : (b.status === Status.Passive ? 2 : 1);
            if (ra !== rb)
                return ra - rb;
            return root.itemName(a).toLowerCase().localeCompare(root.itemName(b).toLowerCase());
        });
        return list;
    }

    readonly property int trayCount: root.orderedItems.length
    readonly property bool hasAttention: root.orderedItems.some((it) => it && it.status === Status.NeedsAttention)
    readonly property bool showAsPile: Prefs.trayCompactPile && root.trayCount > 2 && !root.pileExpanded
    readonly property int pileMax: 3
    readonly property int iconPx: Math.max(14, Math.min(20, Math.round(Prefs.barHeight * 0.48)))
    readonly property int slotPx: Math.max(22, Prefs.barHeight - 8)
    readonly property int pileStep: Math.max(10, Math.round(root.iconPx * 0.72))
    readonly property int pileShown: Math.min(root.trayCount, root.pileMax)
    readonly property int moreCount: Math.max(0, root.trayCount - root.pileMax)

    function isElectron(item) {
        return !!item && /^chrome_status_icon/.test(String(item.id || ""));
    }

    function itemName(item) {
        if (!item)
            return "App";
        const elec = root.isElectron(item);
        const raw = String((elec ? (item.tooltipTitle || item.title) : (item.title || item.tooltipTitle)) || item.id || "").trim();
        const tries = elec ? [raw] : [String(item.id || ""), String(item.title || ""), raw];
        for (let i = 0; i < tries.length; i++) {
            const t = tries[i];
            if (!t)
                continue;
            const entry = DesktopEntries.heuristicLookup(t);
            if (entry && entry.name)
                return String(entry.name);
        }
        if (raw === "")
            return "App";
        return raw === raw.toLowerCase() ? (raw.charAt(0).toUpperCase() + raw.slice(1)) : raw;
    }

    function itemTooltip(item) {
        if (!item)
            return "";
        const tt = String(item.tooltipTitle || "").trim();
        const t = String(item.title || "").trim();
        const idStr = String(item.id || "").trim();
        return tt || t || root.itemName(item) || idStr;
    }

    function iconSource(raw) {
        if (!raw)
            return "";
        const s = String(raw);
        const q = s.indexOf("?path=");
        if (q === -1)
            return s;
        const name = s.substring(0, q);
        return "file://" + s.substring(q + 6) + "/" + name.substring(name.lastIndexOf("/") + 1);
    }

    function _beginHover(slotItem, text) {
        if (root.suppressTooltip || HardwareService.gameMode || !slotItem || !text)
            return;
        root._hoveredSlot = slotItem;
        root._hoveredTitle = text;
        if (!root._tooltipVisible)
            tooltipDelayTimer.restart();
    }

    function _endHover(slotItem) {
        if (slotItem && root._hoveredSlot !== slotItem)
            return;
        tooltipDelayTimer.stop();
        root._tooltipVisible = false;
        root._hoveredSlot = null;
        root._hoveredTitle = "";
    }

    onSuppressTooltipChanged: {
        if (root.suppressTooltip)
            root._endHover(null);
    }

    onTrayCountChanged: {
        if (root.trayCount <= 2)
            root.pileExpanded = false;
        root._endHover(null);
    }

    Connections {
        target: Prefs
        function onTrayCompactPileChanged() {
            if (!Prefs.trayCompactPile)
                root.pileExpanded = false;
        }
    }

    Component.onDestruction: tooltipDelayTimer.stop()

    Timer {
        id: tooltipDelayTimer
        interval: 400
        repeat: false
        onTriggered: {
            if (root._hoveredSlot && !root.suppressTooltip && !HardwareService.gameMode)
                root._tooltipVisible = true;
        }
    }

    // On-demand click-through tooltip PopupWindow (0 mapped surfaces when not hovering)
    Loader {
        id: tooltipLoader
        active: root._tooltipVisible && root._hoveredSlot !== null && !root.suppressTooltip && !HardwareService.gameMode

        sourceComponent: PopupWindow {
            visible: true
            color: "transparent"
            anchor {
                window: root.QsWindow.window
                item: root._hoveredSlot
                edges: Prefs.barBottom ? Edges.Top : Edges.Bottom
                gravity: Prefs.barBottom ? Edges.Top : Edges.Bottom
            }
            mask: Region {}

            implicitWidth: Math.ceil(tipCard.implicitWidth) + 8
            implicitHeight: Math.ceil(tipCard.implicitHeight) + 12

            Rectangle {
                id: tipCard
                anchors.horizontalCenter: parent.horizontalCenter
                y: Prefs.barBottom ? 2 : 6
                implicitWidth: Math.min(240, Math.ceil(tipTxt.implicitWidth) + 18)
                implicitHeight: Math.ceil(tipTxt.implicitHeight) + 10
                width: implicitWidth
                height: implicitHeight
                radius: Theme.radiusPill
                color: Theme.alpha(Theme.surfaceContainer, 0.96)
                border.width: 1
                border.color: Theme.pillBorder

                Text {
                    id: tipTxt
                    anchors.centerIn: parent
                    width: Math.min(implicitWidth, 222)
                    text: root._hoveredTitle
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.fs(11)
                    font.weight: Font.Medium
                    color: Theme.text
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
            }
        }
    }

    visible: Prefs.showTray && root.trayCount > 0
    horizontalPadding: root.showAsPile ? 10 : 6
    interactive: root.showAsPile

    onClicked: {
        root._endHover(null);
        if (root.showAsPile)
            root.pileExpanded = true;
    }

    onRightClicked: {
        root._endHover(null);
        if (root.showAsPile && root.orderedItems.length > 0) {
            const first = root.orderedItems[0];
            root.menuRequested(first, root.itemName(first), root.iconSource(first.icon), root);
        }
    }

    Row {
        id: trayContainer
        spacing: 2
        height: root.slotPx

        // === Mode 1: Compact Overlapping Icon Pile ===
        Row {
            id: pileRow
            visible: root.showAsPile
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6

            Item {
                id: pileStack
                anchors.verticalCenter: parent.verticalCenter
                width: root.pileShown > 0 ? (root.iconPx + (root.pileShown - 1) * root.pileStep) : 0
                height: root.iconPx

                Repeater {
                    model: root.showAsPile ? root.pileShown : 0

                    Item {
                        id: pileSlot
                        required property int index
                        readonly property var trayObj: (index < root.orderedItems.length) ? root.orderedItems[index] : null
                        readonly property string src: trayObj ? root.iconSource(trayObj.icon) : ""
                        readonly property string letter: trayObj ? root.itemName(trayObj).charAt(0).toUpperCase() : "?"

                        x: index * root.pileStep
                        y: 0
                        width: root.iconPx
                        height: root.iconPx
                        z: root.pileMax - index

                        Item {
                            anchors.fill: parent
                            layer.enabled: pileSlot.index > 0
                            layer.smooth: true

                            Image {
                                id: pileImg
                                anchors.fill: parent
                                source: pileSlot.src
                                sourceSize.width: root.iconPx * 2
                                sourceSize.height: root.iconPx * 2
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                                mipmap: true
                                asynchronous: false
                                visible: status === Image.Ready
                            }

                            Rectangle {
                                anchors.fill: parent
                                radius: Math.round(width / 2)
                                color: Theme.alpha(Theme.text, 0.14)
                                visible: pileImg.status !== Image.Ready

                                Text {
                                    anchors.centerIn: parent
                                    text: pileSlot.letter
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Math.max(9, Math.round(root.iconPx * 0.54))
                                    font.weight: Font.Bold
                                    color: Theme.subtext
                                }
                            }

                            layer.effect: MultiEffect {
                                maskEnabled: true
                                maskInverted: true
                                maskSource: pileCutout
                                maskThresholdMin: 0.5
                                maskSpreadAtMin: 1.0
                            }
                        }

                        Item {
                            id: pileCutout
                            width: root.iconPx
                            height: root.iconPx
                            visible: false
                            layer.enabled: true
                            layer.smooth: true

                            Rectangle {
                                x: -root.pileStep - 2
                                y: -2
                                width: root.iconPx + 4
                                height: root.iconPx + 4
                                radius: Math.max(4, Math.round(width * 0.32))
                                color: "black"
                            }
                        }
                    }
                }
            }

            Text {
                visible: root.moreCount > 0
                anchors.verticalCenter: parent.verticalCenter
                text: "+" + root.moreCount
                font.family: Theme.fontFamily
                font.pixelSize: 11
                font.weight: Font.DemiBold
                color: root.hasAttention ? Theme.accent : Theme.subtext
            }
        }

        // === Mode 2: Direct Interactive Tray Slots ===
        Row {
            id: slotsRow
            visible: !root.showAsPile
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2

            Repeater {
                model: root.showAsPile ? [] : root.orderedItems

                Item {
                    id: slot
                    required property var modelData
                    readonly property var trayObj: slot.modelData
                    readonly property string src: trayObj ? root.iconSource(trayObj.icon) : ""
                    readonly property string name: root.itemName(trayObj)
                    readonly property string tipText: root.itemTooltip(trayObj)
                    readonly property bool needsAttention: !!trayObj && trayObj.status === Status.NeedsAttention
                    readonly property bool symbolic: src.indexOf("-symbolic") !== -1

                    width: root.slotPx
                    height: root.slotPx
                    anchors.verticalCenter: parent.verticalCenter

                    Component.onDestruction: root._endHover(slot)

                    Rectangle {
                        id: slotBg
                        anchors.fill: parent
                        radius: Math.max(6, Math.round(root.slotPx * 0.34))
                        color: slotMa.pressed
                            ? Theme.alpha(Theme.accent, 0.22)
                            : (slotMa.containsMouse ? Theme.tint10 : "transparent")
                        scale: slotMa.pressed ? 0.90 : (slotMa.containsMouse ? 1.06 : 1.0)
                        clip: true

                        Behavior on color { ColorAnimation { duration: root.reducedMotion ? 0 : 130 } }
                        Behavior on scale { enabled: !root.reducedMotion; Anim { type: Anim.Jiggle } }

                        StateLayer {
                            id: slotState
                            autoRipple: false
                            hovered: slotMa.containsMouse
                            pressed: slotMa.pressed
                            radius: slotBg.radius
                            tint: Theme.accent
                        }

                        Image {
                            id: slotImg
                            anchors.centerIn: parent
                            width: root.iconPx
                            height: root.iconPx
                            source: slot.src
                            sourceSize.width: root.iconPx * 2
                            sourceSize.height: root.iconPx * 2
                            fillMode: Image.PreserveAspectFit
                            smooth: true
                            mipmap: true
                            asynchronous: false
                            visible: status === Image.Ready
                            layer.enabled: slot.symbolic

                            layer.effect: MultiEffect {
                                brightness: 1.0
                                colorization: 1.0
                                colorizationColor: Theme.text
                            }
                        }

                        Rectangle {
                            anchors.centerIn: parent
                            width: root.iconPx
                            height: root.iconPx
                            radius: Math.round(width / 2)
                            color: Theme.alpha(Theme.text, 0.14)
                            visible: slotImg.status !== Image.Ready

                            Text {
                                anchors.centerIn: parent
                                text: slot.name.charAt(0).toUpperCase()
                                font.family: Theme.fontFamily
                                font.pixelSize: Math.max(9, Math.round(root.iconPx * 0.54))
                                font.weight: Font.Bold
                                color: Theme.subtext
                            }
                        }

                        // Subtle attention indicator dot
                        Rectangle {
                            visible: slot.needsAttention
                            width: 5
                            height: 5
                            radius: 3
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.margins: 2
                            color: Theme.accent
                        }
                    }

                    MouseArea {
                        id: slotMa
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onEntered: root._beginHover(slot, slot.tipText)
                        onExited: root._endHover(slot)
                        onPressed: (mouse) => {
                            root._endHover(slot);
                            slotState.triggerRipple(mouse.x, mouse.y);
                        }
                        onClicked: (mouse) => {
                            root._endHover(slot);
                            if (!slot.trayObj)
                                return;
                            if (mouse.button === Qt.RightButton) {
                                root.menuRequested(slot.trayObj, slot.name, slot.src, slot);
                            } else if (mouse.button === Qt.MiddleButton) {
                                slot.trayObj.secondaryActivate();
                            } else {
                                if (slot.trayObj.onlyMenu)
                                    root.menuRequested(slot.trayObj, slot.name, slot.src, slot);
                                else
                                    slot.trayObj.activate();
                            }
                        }
                    }
                }
            }

            // Collapse handle when expanded from Compact Pile mode
            Item {
                visible: Prefs.trayCompactPile && root.trayCount > 2 && root.pileExpanded
                width: visible ? 18 : 0
                height: root.slotPx
                anchors.verticalCenter: parent.verticalCenter

                Rectangle {
                    id: collapseBg
                    anchors.fill: parent
                    radius: Math.max(5, Math.round(root.slotPx * 0.30))
                    color: collapseMa.containsMouse ? Theme.tint10 : "transparent"
                    clip: true

                    StateLayer {
                        id: collapseState
                        autoRipple: false
                        hovered: collapseMa.containsMouse
                        pressed: collapseMa.pressed
                        radius: collapseBg.radius
                        tint: Theme.accent
                    }

                    Text {
                        anchors.centerIn: parent
                        text: "󰅂"
                        font.family: Theme.iconFont
                        font.pixelSize: 13
                        color: collapseMa.containsMouse ? Theme.accent : Theme.subtext
                    }
                }

                MouseArea {
                    id: collapseMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onPressed: (mouse) => collapseState.triggerRipple(mouse.x, mouse.y)
                    onClicked: root.pileExpanded = false
                }
            }
        }
    }
}
