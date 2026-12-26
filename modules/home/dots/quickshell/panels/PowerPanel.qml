import QtQuick
import Quickshell
import ".."
import "../ui"
import "../services"

// Clean session & power menu with contextual Alt-key modifiers:
// Hold Alt -> "Reboot" becomes "Reboot to BIOS" (UEFI) and "Log Out" becomes "Reload Shell".
PopupSurface {
    id: root

    signal lockRequested()
    signal reloadShellRequested()

    property bool altHeld: false
    property int focusedIndex: 0
    readonly property bool reducedMotion: Theme.animScale <= 0.001 || HardwareService.gameMode

    align: "right"
    panelWidth: 268
    panelHeight: 300
    layerNamespace: "arzon-qs-power"

    readonly property var actions: [
        { id: "lock",     icon: "󰌾", label: "Lock Screen", danger: false, altId: "",       altIcon: "",   altLabel: "",               altSub: "" },
        { id: "suspend",  icon: "󰤄", label: "Suspend",     danger: false, altId: "",       altIcon: "",   altLabel: "",               altSub: "" },
        { id: "logout",   icon: "󰍃", label: "Log Out",     danger: false, altId: "reload", altIcon: "󰑐", altLabel: "Reload Shell",   altSub: "Restart Quickshell" },
        { id: "reboot",   icon: "󰜉", label: "Reboot",      danger: true,  altId: "bios",   altIcon: "󰘚", altLabel: "Reboot to BIOS", altSub: "UEFI firmware setup" },
        { id: "shutdown", icon: "⏻", label: "Shut Down",   danger: true,  altId: "",       altIcon: "",   altLabel: "",               altSub: "" }
    ]

    function executeAction(actionId) {
        root.altHeld = false;
        root.closeRequested();
        if (actionId === "lock") {
            root.lockRequested();
        } else if (actionId === "reload") {
            root.reloadShellRequested();
        } else if (actionId === "bios") {
            Quickshell.execDetached(["systemctl", "reboot", "--firmware-setup"]);
        } else {
            HardwareService.powerAction(actionId);
        }
    }

    function moveFocus(delta) {
        const n = root.actions.length;
        if (n <= 0)
            return;
        const cur = root.focusedIndex >= 0 ? root.focusedIndex : 0;
        root.focusedIndex = (cur + delta + n) % n;
    }

    function executeFocused(withAltModifier) {
        const n = root.actions.length;
        if (n <= 0)
            return;
        const idx = Math.max(0, Math.min(n - 1, root.focusedIndex));
        const item = root.actions[idx];
        const useAlt = (root.altHeld || !!withAltModifier) && item.altId !== "";
        root.executeAction(useAlt ? item.altId : item.id);
    }

    Component.onCompleted: {
        if (root.open) {
            root.altHeld = false;
            root.focusedIndex = 0;
            focusTimer.restart();
        }
    }

    Component.onDestruction: focusTimer.stop()

    onOpenChanged: {
        if (root.open) {
            root.altHeld = false;
            root.focusedIndex = 0;
            focusTimer.restart();
        } else {
            focusTimer.stop();
            root.altHeld = false;
        }
    }

    Timer {
        id: focusTimer
        interval: 25
        repeat: false
        onTriggered: {
            if (root.open)
                keyCatcher.forceActiveFocus();
        }
    }

    Item {
        id: keyCatcher
        anchors.fill: parent
        focus: root.open

        onActiveFocusChanged: {
            if (!activeFocus)
                root.altHeld = false;
        }

        Keys.onPressed: (ev) => {
            if (ev.key === Qt.Key_Alt) {
                root.altHeld = true;
                ev.accepted = true;
            } else if (ev.key === Qt.Key_Escape) {
                root.altHeld = false;
                root.closeRequested();
                ev.accepted = true;
            } else if (ev.key === Qt.Key_Down || ev.key === Qt.Key_J
                || (ev.key === Qt.Key_Tab && !(ev.modifiers & Qt.ShiftModifier))) {
                root.moveFocus(1);
                ev.accepted = true;
            } else if (ev.key === Qt.Key_Up || ev.key === Qt.Key_K
                || ev.key === Qt.Key_Backtab
                || (ev.key === Qt.Key_Tab && (ev.modifiers & Qt.ShiftModifier))) {
                root.moveFocus(-1);
                ev.accepted = true;
            } else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) {
                root.executeFocused(!!(ev.modifiers & Qt.AltModifier));
                ev.accepted = true;
            }
        }

        Keys.onReleased: (ev) => {
            if (ev.key === Qt.Key_Alt) {
                root.altHeld = false;
                ev.accepted = true;
            }
        }

        Column {
            anchors.fill: parent
            spacing: 6

            Item {
                width: parent.width
                height: 26

                Row {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8

                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.altHeld ? "󰘚" : "⏻"
                        size: 15
                        color: root.altHeld ? Theme.accent : Theme.error
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.altHeld ? "Advanced Power" : "Session & Power"
                        font.family: Theme.fontSans
                        font.pixelSize: 14
                        font.weight: Font.Bold
                        color: Theme.text
                    }
                }

                Rectangle {
                    visible: root.altHeld
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    height: 18
                    width: altBadgeTxt.implicitWidth + 10
                    radius: Theme.radiusPill
                    color: Theme.accentTint
                    border.width: 1
                    border.color: Theme.accentBorder

                    Text {
                        id: altBadgeTxt
                        anchors.centerIn: parent
                        text: "ALT"
                        font.family: Theme.fontMono
                        font.pixelSize: 9
                        font.weight: Font.Bold
                        color: Theme.accent
                    }
                }
            }

            Repeater {
                model: root.actions

                Rectangle {
                    id: actRow
                    required property var modelData
                    required property int index
                    readonly property bool isFocused: actRow.index === root.focusedIndex
                    readonly property bool isHighlighted: actRow.isFocused || actMa.containsMouse
                    readonly property bool useAlt: root.altHeld && modelData.altId !== ""
                    readonly property string effId: useAlt ? modelData.altId : modelData.id
                    readonly property string effIcon: useAlt ? modelData.altIcon : modelData.icon
                    readonly property string effLabel: useAlt ? modelData.altLabel : modelData.label
                    readonly property string effSub: useAlt ? modelData.altSub : ""
                    readonly property bool effDanger: !useAlt && modelData.danger

                    width: parent.width
                    height: 38
                    radius: actMa.pressed
                        ? Math.max(4, Theme.radiusSm - 3)
                        : (actRow.isFocused ? Math.round(height / 2) : Theme.radiusSm)
                    color: {
                        if (actRow.useAlt)
                            return actRow.isHighlighted ? Theme.alpha(Theme.accent, 0.30) : Theme.accentTint;
                        if (actRow.isHighlighted)
                            return actRow.effDanger ? Theme.alpha(Theme.error, 0.22) : Theme.accentTint;
                        return Theme.bgTile;
                    }
                    border.width: actRow.isFocused ? 2 : 1
                    border.color: {
                        if (actRow.useAlt)
                            return actRow.isFocused ? Theme.accent : Theme.accentBorder;
                        if (actRow.isFocused)
                            return actRow.effDanger ? Theme.error : Theme.accent;
                        if (actMa.containsMouse)
                            return actRow.effDanger ? Theme.error : Theme.accentBorder;
                        return Theme.borderSoft;
                    }
                    scale: actMa.pressed ? 0.97 : (actRow.isHighlighted ? 1.02 : 1.0)

                    Behavior on radius {
                        NumberAnimation {
                            duration: root.reducedMotion ? 0 : Theme.durFastEffects
                            easing.type: Easing.OutCubic
                        }
                    }
                    Behavior on color { ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast } }
                    Behavior on border.color { ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast } }
                    Behavior on scale { Anim { type: Anim.Jiggle } }

                    StateLayer {
                        id: rowState
                        autoRipple: false
                        hovered: actMa.containsMouse
                        pressed: actMa.pressed
                        radius: actRow.radius
                        tint: actRow.effDanger ? Theme.error : Theme.accent
                        z: 1
                    }

                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 10
                        spacing: 10
                        z: 2

                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            text: actRow.effIcon
                            size: 15
                            color: actRow.useAlt ? Theme.accent : (actRow.effDanger ? Theme.error : Theme.accent)
                        }

                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 28
                            spacing: 0

                            Text {
                                width: parent.width
                                text: actRow.effLabel
                                font.family: Theme.fontSans
                                font.pixelSize: 13
                                font.weight: actRow.isFocused ? Font.Bold : Font.DemiBold
                                color: actRow.useAlt ? Theme.accent : (actRow.isFocused && actRow.effDanger ? Theme.error : Theme.text)
                                elide: Text.ElideRight
                            }

                            Text {
                                visible: actRow.effSub !== ""
                                width: parent.width
                                text: actRow.effSub
                                font.family: Theme.fontSans
                                font.pixelSize: 9
                                color: Theme.inkMuted
                                elide: Text.ElideRight
                            }
                        }
                    }

                    MouseArea {
                        id: actMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: root.focusedIndex = actRow.index
                        onPressed: (mouse) => {
                            root.focusedIndex = actRow.index;
                            rowState.triggerRipple(mouse.x, mouse.y);
                        }
                        onClicked: (mouse) => {
                            const withAlt = root.altHeld || !!(mouse.modifiers & Qt.AltModifier);
                            const targetId = (withAlt && actRow.modelData.altId !== "")
                                ? actRow.modelData.altId
                                : actRow.modelData.id;
                            root.executeAction(targetId);
                        }
                    }
                }
            }

            // Discreet footer hint for keyboard navigation & Alt modifier
            Item {
                width: parent.width
                height: 18

                Text {
                    anchors.centerIn: parent
                    text: root.altHeld ? "Alt active · Release for standard actions" : "↑/↓ select · Enter run · Alt for BIOS/Reload"
                    font.family: Theme.fontSans
                    font.pixelSize: 10
                    font.weight: root.altHeld ? Font.DemiBold : Font.Normal
                    color: root.altHeld ? Theme.accent : Theme.inkFaint
                }
            }
        }
    }
}
