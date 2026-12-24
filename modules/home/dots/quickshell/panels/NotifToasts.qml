import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."
import "../ui"
import "../services"

// Native Material 3 Glass notification toast deck on the focused monitor.
// - Generous clearance below top bar and from right screen edge so toasts never crowd bar pills.
// - Dynamic height strictly computed from content with WrapAtWordBoundaryOrAnywhere (long paths never clip).
// - Rounded urgency pill accent, circular hover close button, smooth 180Hz timeout bar pausing on hover.
// - Expressive slide + jiggle/spring entrance and exit; completely unmapped (visible: false) when empty
//   to preserve 180Hz direct_scanout under fullscreen games.
Variants {
    id: root
    model: Quickshell.screens

    PanelWindow {
        id: win
        required property var modelData

        readonly property string screenName: modelData ? String(modelData.name) : ""
        readonly property string targetName: {
            const focused = HyprService.focusedMonitorName;
            const list = Quickshell.screens || [];
            for (let i = 0; i < list.length; i++) {
                if (list[i] && String(list[i].name) === focused)
                    return focused;
            }
            return list.length > 0 && list[0] ? String(list[0].name) : "";
        }
        readonly property bool isTarget: win.screenName === win.targetName
        readonly property bool hasToasts: NotificationService.toasts.length > 0

        screen: modelData
        visible: win.isTarget && win.hasToasts
        color: "transparent"

        WlrLayershell.namespace: "arzon-qs-toasts"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusiveZone: 0

        anchors {
            top: !Prefs.barBottom
            bottom: Prefs.barBottom
            right: true
        }

        margins {
            top: Prefs.barBottom ? 0 : (Prefs.effectiveTopMargin + Prefs.barHeight + 16)
            bottom: Prefs.barBottom ? (Prefs.effectiveTopMargin + Prefs.barHeight + 16) : 0
            right: Math.max(16, Prefs.effectiveSideMargin)
        }

        // Slight horizontal headroom so entrance slide/spring & drop shadow never clip
        implicitWidth: 384
        implicitHeight: Math.max(1, Math.ceil(toastCol.implicitHeight) + 18)

        mask: Region {
            item: toastCol
        }

        HoverHandler {
            onHoveredChanged: NotificationService.hovered = hovered
        }

        Column {
            id: toastCol
            width: 364
            anchors.right: parent.right
            anchors.top: Prefs.barBottom ? undefined : parent.top
            anchors.bottom: Prefs.barBottom ? parent.bottom : undefined
            spacing: 10

            Repeater {
                model: win.isTarget ? NotificationService.toasts : []

                Item {
                    id: toastSlot
                    required property var modelData

                    readonly property int cardHeight: Math.ceil(cardBody.implicitHeight) + (hasTimeout ? 32 : 28)
                    readonly property bool hasTimeout: (modelData.durationMs !== undefined ? modelData.durationMs : 0) > 0
                    readonly property color accentCol: modelData.critical ? Theme.error
                        : (modelData.otpCode !== "" ? Theme.success : Theme.accent)

                    property bool entered: Prefs.animSpeed === "off"
                    property bool dismissing: false

                    width: toastCol.width
                    height: cardHeight

                    function dismissSmooth() {
                        if (toastSlot.dismissing)
                            return;
                        if (Prefs.animSpeed === "off") {
                            NotificationService.dismissToast(toastSlot.modelData.uid);
                            return;
                        }
                        toastSlot.dismissing = true;
                        dismissTimer.restart();
                    }

                    Component.onCompleted: {
                        if (Prefs.animSpeed !== "off")
                            enterTimer.restart();
                    }

                    Timer {
                        id: enterTimer
                        interval: 12
                        repeat: false
                        onTriggered: toastSlot.entered = true
                    }

                    Timer {
                        id: dismissTimer
                        interval: Math.max(20, Theme.durFastEffects + 10)
                        repeat: false
                        onTriggered: NotificationService.dismissToast(toastSlot.modelData.uid)
                    }

                    // Soft elevation shadow behind the toast card
                    Rectangle {
                        x: card.x - 2
                        y: card.y + 3
                        width: card.width + 4
                        height: card.height + 2
                        radius: card.radius + 2
                        color: Theme.alpha(Theme.scrim, 0.24)
                        opacity: card.opacity * 0.9
                        scale: card.scale
                    }

                    Rectangle {
                        id: card
                        width: toastSlot.width
                        height: toastSlot.cardHeight
                        x: toastSlot.dismissing ? 44 : (toastSlot.entered ? 0 : 48)
                        y: 0
                        opacity: toastSlot.dismissing ? 0.0 : (toastSlot.entered ? 1.0 : 0.0)
                        scale: toastSlot.dismissing ? 0.94 : (toastSlot.entered ? (cardHover.hovered ? 1.008 : 1.0) : 0.94)
                        transformOrigin: Item.Right

                        radius: Theme.radius + 4
                        color: Theme.alpha(Theme.mix(Theme.surfaceContainer, Theme.primaryContainer, 0.07), 0.96)
                        border.width: 1
                        border.color: toastSlot.modelData.critical ? Theme.error
                            : (toastSlot.modelData.otpCode !== "" ? Theme.success
                            : (cardHover.hovered ? Theme.accentBorder : Theme.pillBorder))
                        clip: true

                        Behavior on x {
                            Anim { type: toastSlot.dismissing ? Anim.FastEffects : Anim.PopIn }
                        }
                        Behavior on opacity {
                            Anim { type: Anim.FastEffects }
                        }
                        Behavior on scale {
                            Anim { type: toastSlot.dismissing ? Anim.FastEffects : Anim.Jiggle }
                        }
                        Behavior on border.color {
                            ColorAnimation { duration: Theme.animFast }
                        }

                        HoverHandler {
                            id: cardHover
                        }

                        // Subtle inner top specular rim
                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: 16
                            anchors.rightMargin: 16
                            y: 1
                            height: 1
                            color: Theme.alpha(Theme.text, 0.09)
                        }

                        // Prominent left vertical urgency accent pill bar (cleanly spaced from text & bottom timeout bar)
                        Rectangle {
                            id: leftAccentBar
                            anchors.left: parent.left
                            anchors.leftMargin: 8
                            anchors.top: parent.top
                            anchors.topMargin: 12
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: toastSlot.hasTimeout ? 15 : 12
                            width: 4
                            radius: 2
                            color: toastSlot.accentCol
                            z: 2
                        }

                        // Subtle ambient glow along the left accent bar clipped cleanly inside card corners
                        Rectangle {
                            anchors.left: parent.left
                            anchors.leftMargin: 1
                            anchors.top: parent.top
                            anchors.topMargin: 1
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: toastSlot.hasTimeout ? 11 : 1
                            width: 24
                            topLeftRadius: Math.max(0, card.radius - 1)
                            bottomLeftRadius: toastSlot.hasTimeout ? 0 : Math.max(0, card.radius - 1)
                            color: Theme.alpha(toastSlot.accentCol, toastSlot.modelData.critical ? 0.14 : 0.08)
                            z: 0
                        }

                        // Right-click anywhere on toast dismisses smoothly
                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.RightButton
                            onClicked: toastSlot.dismissSmooth()
                        }

                        Column {
                            id: cardBody
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.leftMargin: 22
                            anchors.rightMargin: 14
                            anchors.topMargin: 14
                            spacing: 6
                            z: 1

                            // Header: discreet app badge + close circle button
                            Item {
                                width: parent.width
                                height: 22

                                Row {
                                    anchors.left: parent.left
                                    anchors.right: closeBtn.left
                                    anchors.rightMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 7

                                    Image {
                                        id: appImg
                                        visible: toastSlot.modelData.iconPath !== "" && status === Image.Ready
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 16
                                        height: 16
                                        source: toastSlot.modelData.iconPath
                                        sourceSize.width: 32
                                        sourceSize.height: 32
                                        asynchronous: true
                                        smooth: true
                                    }

                                    Icon {
                                        visible: !appImg.visible
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: toastSlot.modelData.critical ? "󰀦" : (toastSlot.modelData.otpCode !== "" ? "󰌋" : "󰂚")
                                        size: 13
                                        color: toastSlot.accentCol
                                    }

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: Math.max(40, parent.width - 24)
                                        text: toastSlot.modelData.app || "System"
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                        color: toastSlot.modelData.critical ? Theme.error
                                            : (toastSlot.modelData.otpCode !== "" ? Theme.success : Theme.subtext)
                                        elide: Text.ElideRight
                                        maximumLineCount: 1
                                    }
                                }

                                // Circular hover close button with tactile micro-jiggle
                                Rectangle {
                                    id: closeBtn
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 22
                                    height: 22
                                    radius: 11
                                    color: closeMa.containsMouse ? Theme.alpha(Theme.error, 0.22) : Theme.alpha(Theme.surfaceHighest, 0.45)
                                    border.width: closeMa.containsMouse ? 1 : 0
                                    border.color: Theme.alpha(Theme.error, 0.55)
                                    scale: closeMa.pressed ? 0.90 : (closeMa.containsMouse ? 1.10 : 1.0)

                                    Behavior on color { ColorAnimation { duration: Theme.animFast } }
                                    Behavior on scale { Anim { type: Anim.Jiggle } }

                                    Text {
                                        anchors.centerIn: parent
                                        text: "×"
                                        font.family: Theme.fontSans
                                        font.pixelSize: 14
                                        font.weight: Font.Bold
                                        color: closeMa.containsMouse ? Theme.error : Theme.subtext
                                    }

                                    MouseArea {
                                        id: closeMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: toastSlot.dismissSmooth()
                                    }
                                }
                            }

                            // Summary: crisp, high-contrast headline
                            Text {
                                visible: !!toastSlot.modelData.summary && toastSlot.modelData.summary !== ""
                                width: parent.width
                                text: toastSlot.modelData.summary
                                font.family: Theme.fontSans
                                font.pixelSize: 13
                                font.weight: Font.Bold
                                color: Theme.text
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                                lineHeight: 1.2
                            }

                            // Body: readable contrast + WrapAtWordBoundaryOrAnywhere so long paths never clip
                            Text {
                                visible: !!toastSlot.modelData.body && toastSlot.modelData.body !== ""
                                width: parent.width
                                text: toastSlot.modelData.body
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                color: Theme.alpha(Theme.text, 0.84)
                                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                                maximumLineCount: 3
                                elide: Text.ElideRight
                                lineHeight: 1.25
                            }

                            // Action chips (1-click 2FA/OTP Copy Code + app-provided actions)
                            Flow {
                                visible: (toastSlot.modelData.otpCode !== "") || (toastSlot.modelData.actions && toastSlot.modelData.actions.length > 0)
                                width: parent.width
                                topPadding: 2
                                spacing: 6

                                Chip {
                                    visible: toastSlot.modelData.otpCode !== ""
                                    icon: "󰆏"
                                    label: "Copy " + toastSlot.modelData.otpCode
                                    active: true
                                    chipHeight: 26
                                    fontSize: 11
                                    padX: 10
                                    onClicked: NotificationService.copyOtp(toastSlot.modelData.uid, toastSlot.modelData.otpCode)
                                }

                                Repeater {
                                    model: toastSlot.modelData.actions || []

                                    Chip {
                                        required property var modelData
                                        label: modelData.text
                                        chipHeight: 26
                                        fontSize: 11
                                        padX: 10
                                        onClicked: NotificationService.invokeAction(toastSlot.modelData.uid, modelData.id)
                                    }
                                }
                            }
                        }

                        // Thin bottom timeout progress bar smoothly draining at 180Hz and pausing on hover
                        Item {
                            visible: toastSlot.hasTimeout
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            anchors.bottomMargin: 5
                            height: 3
                            z: 2

                            Rectangle {
                                anchors.fill: parent
                                radius: 2
                                color: Theme.alpha(Theme.outline, 0.18)
                            }

                            Rectangle {
                                id: progressBar
                                property real fraction: 1.0
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                width: Math.max(0, Math.round(parent.width * fraction))
                                radius: 2
                                color: toastSlot.accentCol
                                opacity: (NotificationService.hovered || cardHover.hovered) ? 0.55 : 0.90

                                Behavior on opacity { Anim { type: Anim.FastEffects } }

                                NumberAnimation on fraction {
                                    running: toastSlot.hasTimeout && !toastSlot.dismissing
                                    paused: NotificationService.hovered || cardHover.hovered
                                    from: 1.0
                                    to: 0.0
                                    duration: Math.max(100, toastSlot.modelData.durationMs || 6500)
                                    easing.type: Easing.Linear
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
