import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Services.SystemTray
import ".."
import "../ui"

// Native SystemTray bar pill with optional Compact Pile mode (overlapped icon stack)
// and right-click inline Material 3 DBus menu trigger. Auto-hides completely when empty.
Pill {
    id: root

    property bool pileExpanded: false

    signal menuRequested(var trayItem, string itemName, string itemIcon)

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

    onTrayCountChanged: {
        if (root.trayCount <= 2)
            root.pileExpanded = false;
    }

    Connections {
        target: Prefs
        function onTrayCompactPileChanged() {
            if (!Prefs.trayCompactPile)
                root.pileExpanded = false;
        }
    }

    visible: Prefs.showTray && root.trayCount > 0
    horizontalPadding: root.showAsPile ? 10 : 6
    interactive: root.showAsPile

    onClicked: {
        if (root.showAsPile)
            root.pileExpanded = true;
    }

    onRightClicked: {
        if (root.showAsPile && root.orderedItems.length > 0) {
            const first = root.orderedItems[0];
            root.menuRequested(first, root.itemName(first), root.iconSource(first.icon));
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
                    readonly property bool needsAttention: !!trayObj && trayObj.status === Status.NeedsAttention
                    readonly property bool symbolic: src.indexOf("-symbolic") !== -1

                    width: root.slotPx
                    height: root.slotPx
                    anchors.verticalCenter: parent.verticalCenter

                    Rectangle {
                        anchors.fill: parent
                        radius: Math.max(6, Math.round(root.slotPx * 0.34))
                        color: slotMa.pressed
                            ? Theme.alpha(Theme.accent, 0.22)
                            : (slotMa.containsMouse ? Theme.tint10 : "transparent")
                        scale: slotMa.pressed ? 0.90 : (slotMa.containsMouse ? 1.06 : 1.0)

                        Behavior on color { ColorAnimation { duration: 130 } }
                        Behavior on scale { Anim { type: Anim.Jiggle } }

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
                        onClicked: (mouse) => {
                            if (!slot.trayObj)
                                return;
                            if (mouse.button === Qt.RightButton) {
                                root.menuRequested(slot.trayObj, slot.name, slot.src);
                            } else if (mouse.button === Qt.MiddleButton) {
                                slot.trayObj.secondaryActivate();
                            } else {
                                if (slot.trayObj.onlyMenu)
                                    root.menuRequested(slot.trayObj, slot.name, slot.src);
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
                    anchors.fill: parent
                    radius: Math.max(5, Math.round(root.slotPx * 0.30))
                    color: collapseMa.containsMouse ? Theme.tint10 : "transparent"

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
                    onClicked: root.pileExpanded = false
                }
            }
        }
    }
}
