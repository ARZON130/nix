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

    align: "right"
    panelWidth: 264
    panelHeight: 298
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

    onOpenChanged: {
        if (root.open) {
            root.altHeld = false;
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
                    readonly property bool useAlt: root.altHeld && modelData.altId !== ""
                    readonly property string effId: useAlt ? modelData.altId : modelData.id
                    readonly property string effIcon: useAlt ? modelData.altIcon : modelData.icon
                    readonly property string effLabel: useAlt ? modelData.altLabel : modelData.label
                    readonly property string effSub: useAlt ? modelData.altSub : ""
                    readonly property bool effDanger: !useAlt && modelData.danger

                    width: parent.width
                    height: 38
                    radius: Theme.radiusSm
                    color: {
                        if (actRow.useAlt)
                            return actMa.containsMouse ? Theme.alpha(Theme.accent, 0.28) : Theme.accentTint;
                        if (actMa.containsMouse)
                            return actRow.effDanger ? Theme.alpha(Theme.error, 0.22) : Theme.bgHover;
                        return Theme.bgTile;
                    }
                    border.width: 1
                    border.color: {
                        if (actRow.useAlt)
                            return Theme.accentBorder;
                        if (actMa.containsMouse)
                            return actRow.effDanger ? Theme.error : Theme.accentBorder;
                        return Theme.borderSoft;
                    }
                    scale: actMa.pressed ? 0.97 : (actMa.containsMouse ? 1.02 : 1.0)

                    Behavior on color { ColorAnimation { duration: Theme.animFast } }
                    Behavior on border.color { ColorAnimation { duration: Theme.animFast } }
                    Behavior on scale { Anim { type: Anim.Jiggle } }

                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 10
                        spacing: 10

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
                                font.weight: Font.DemiBold
                                color: actRow.useAlt ? Theme.accent : Theme.text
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

            // Discreet footer hint for contextual Alt modifier
            Item {
                width: parent.width
                height: 18

                Text {
                    anchors.centerIn: parent
                    text: root.altHeld ? "Alt active · Release for standard actions" : "Hold Alt for BIOS / Reload"
                    font.family: Theme.fontSans
                    font.pixelSize: 10
                    font.weight: root.altHeld ? Font.DemiBold : Font.Normal
                    color: root.altHeld ? Theme.accent : Theme.inkFaint
                }
            }
        }
    }
}
