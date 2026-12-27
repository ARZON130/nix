import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."
import "../ui"
import "../services"

// Native Material 3 Glass notification toast deck on the focused monitor.
// - Generous clearance below top bar and from right screen edge so toasts never crowd bar pills.
// - Dynamic height strictly computed from content with WrapAtWordBoundaryOrAnywhere (long paths never clip).
// - Supports horizontal swipe-to-dismiss with subtle neighbor follow, middle/right-click dismiss,
//   rounded image preview with app-icon corner badge, universal 1-click Copy, and 180Hz timeout bar.
// - Completely unmapped (visible: false) when empty to preserve 180Hz direct_scanout under fullscreen games.
Variants {
    id: root
    model: Quickshell.screens

    PanelWindow {
        id: win
        required property var modelData

        readonly property bool reducedMotion: Theme.animScale <= 0.001 || HardwareService.gameMode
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

        // Horizontal headroom so entrance/swipe & drop shadow never clip
        implicitWidth: 388
        implicitHeight: Math.max(1, Math.ceil(toastCol.implicitHeight) + 18)

        mask: Region {
            item: toastCol
        }

        HoverHandler {
            onHoveredChanged: NotificationService.hovered = hovered
        }

        Connections {
            target: NotificationService
            function onToastsChanged() {
                toastCol.resetDeckDrag();
            }
        }

        Column {
            id: toastCol
            width: 364
            anchors.right: parent.right
            anchors.top: Prefs.barBottom ? undefined : parent.top
            anchors.bottom: Prefs.barBottom ? parent.bottom : undefined
            spacing: 10

            property int dragIndex: -1
            property real dragDistance: 0

            function resetDeckDrag() {
                toastCol.dragIndex = -1;
                toastCol.dragDistance = 0;
            }

            Repeater {
                model: win.isTarget ? NotificationService.toasts : []

                Item {
                    id: toastSlot
                    required property var modelData
                    required property int index

                    readonly property int cardHeight: Math.ceil(cardBody.implicitHeight) + (hasTimeout ? 32 : 28)
                    readonly property bool hasTimeout: (modelData.durationMs !== undefined ? modelData.durationMs : 0) > 0
                    readonly property bool hasImage: !!modelData.image && modelData.image !== ""
                    readonly property string copyPayload: {
                        const b = String(modelData.body || "").trim();
                        if (b !== "") return b;
                        return String(modelData.summary || "").trim();
                    }
                    readonly property color accentCol: modelData.critical ? Theme.error
                        : (modelData.otpCode !== "" ? Theme.success : Theme.accent)

                    property bool entered: win.reducedMotion
                    property bool dismissing: false
                    property int dismissDir: 1
                    property bool copiedFeedback: false

                    readonly property int dragDiffIdx: toastCol.dragIndex >= 0 ? Math.abs(toastCol.dragIndex - toastSlot.index) : 99
                    readonly property real swipeX: {
                        if (toastCol.dragIndex < 0)
                            return 0;
                        if (dragDiffIdx === 0)
                            return toastCol.dragDistance;
                        if (Math.abs(toastCol.dragDistance) > dragMgr.dragConfirmThreshold)
                            return 0;
                        if (dragDiffIdx === 1)
                            return toastCol.dragDistance * 0.25;
                        if (dragDiffIdx === 2)
                            return toastCol.dragDistance * 0.10;
                        return 0;
                    }

                    width: toastCol.width
                    height: cardHeight

                    function dismissSmooth(dir) {
                        if (toastSlot.dismissing)
                            return;
                        toastSlot.dismissDir = (dir === -1) ? -1 : 1;
                        dragMgr.resetDrag();
                        if (toastCol.dragIndex === toastSlot.index)
                            toastCol.resetDeckDrag();
                        if (win.reducedMotion) {
                            NotificationService.dismissToast(toastSlot.modelData.uid);
                            return;
                        }
                        toastSlot.dismissing = true;
                        dismissTimer.restart();
                    }

                    Component.onCompleted: {
                        if (!win.reducedMotion)
                            enterTimer.restart();
                    }

                    Component.onDestruction: {
                        enterTimer.stop();
                        dismissTimer.stop();
                        copyFeedbackTimer.stop();
                        if (toastCol.dragIndex === toastSlot.index)
                            toastCol.resetDeckDrag();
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

                    Timer {
                        id: copyFeedbackTimer
                        interval: 1500
                        repeat: false
                        onTriggered: toastSlot.copiedFeedback = false
                    }

                    // Stationary drag & middle/right-click gesture surface (zero coordinate jitter at 180Hz)
                    DragManager {
                        id: dragMgr
                        anchors.fill: parent
                        z: 0
                        interactive: !toastSlot.dismissing
                        automaticallyReset: false
                        dragConfirmThreshold: 70

                        onDraggingChanged: {
                            if (dragging) {
                                toastCol.dragIndex = toastSlot.index;
                            } else if (toastCol.dragIndex === toastSlot.index && !toastSlot.dismissing) {
                                toastCol.resetDeckDrag();
                            }
                        }

                        onDragMoved: (dx) => {
                            toastCol.dragIndex = toastSlot.index;
                            toastCol.dragDistance = dx;
                        }

                        onDragReleased: (dx) => {
                            if (Math.abs(dx) > dragMgr.dragConfirmThreshold) {
                                toastSlot.dismissSmooth(dx < 0 ? -1 : 1);
                            } else {
                                dragMgr.resetDrag();
                                toastCol.resetDeckDrag();
                            }
                        }

                        onMiddleClicked: toastSlot.dismissSmooth(1)
                        onRightClicked: toastSlot.dismissSmooth(1)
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
                        z: 0
                    }

                    Rectangle {
                        id: card
                        z: 1
                        width: toastSlot.width
                        height: toastSlot.cardHeight
                        x: toastSlot.dismissing
                            ? (toastSlot.dismissDir * (toastSlot.width + 24))
                            : (toastSlot.entered ? Math.round(toastSlot.swipeX) : 48)
                        y: 0
                        opacity: toastSlot.dismissing
                            ? 0.0
                            : (toastSlot.entered
                                ? Math.max(0.25, 1.0 - (dragMgr.dragging ? Math.abs(toastSlot.swipeX) / Math.max(180, toastSlot.width) : 0.0))
                                : 0.0)
                        scale: toastSlot.dismissing ? 0.94 : (toastSlot.entered ? ((cardHover.hovered && !dragMgr.dragging) ? 1.008 : 1.0) : 0.94)
                        transformOrigin: Item.Right

                        radius: Theme.radius + 4
                        color: Theme.alpha(Theme.mix(Theme.surfaceContainer, Theme.primaryContainer, 0.07), 0.96)
                        border.width: 1
                        border.color: toastSlot.modelData.critical ? Theme.error
                            : (toastSlot.modelData.otpCode !== "" ? Theme.success
                            : ((cardHover.hovered || dragMgr.dragging) ? Theme.accentBorder : Theme.pillBorder))
                        clip: true

                        Behavior on x {
                            enabled: !dragMgr.dragging && !win.reducedMotion
                            Anim { type: toastSlot.dismissing ? Anim.FastEffects : Anim.FastSpatial }
                        }
                        Behavior on opacity {
                            enabled: !dragMgr.dragging && !win.reducedMotion
                            Anim { type: Anim.FastEffects }
                        }
                        Behavior on scale {
                            enabled: !dragMgr.dragging && !win.reducedMotion
                            Anim { type: toastSlot.dismissing ? Anim.FastEffects : Anim.Jiggle }
                        }
                        Behavior on border.color {
                            ColorAnimation { duration: win.reducedMotion ? 0 : Theme.animFast }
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

                        Column {
                            id: cardBody
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            anchors.topMargin: 14
                            spacing: 6
                            z: 2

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
                                        visible: !toastSlot.hasImage && toastSlot.modelData.appIcon !== "" && status === Image.Ready
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 16
                                        height: 16
                                        source: toastSlot.modelData.appIcon || ""
                                        sourceSize.width: 32
                                        sourceSize.height: 32
                                        asynchronous: true
                                        cache: false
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
                                        font.pixelSize: Theme.fs(11)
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

                                    Behavior on color { ColorAnimation { duration: win.reducedMotion ? 0 : Theme.animFast } }
                                    Behavior on scale { enabled: !win.reducedMotion; Anim { type: Anim.Jiggle } }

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
                                        onClicked: toastSlot.dismissSmooth(1)
                                    }
                                }
                            }

                            // Optional image thumbnail with corner app-icon badge + Summary/Body
                            Row {
                                width: parent.width
                                spacing: toastSlot.hasImage ? 10 : 0

                                Item {
                                    visible: toastSlot.hasImage
                                    width: 64
                                    height: 48
                                    anchors.top: parent.top

                                    RoundedArt {
                                        anchors.fill: parent
                                        source: toastSlot.modelData.image || ""
                                        cacheImage: false
                                        radius: Theme.radiusSm
                                        maxSourceWidth: 160
                                        maxSourceHeight: 120
                                        fallbackIcon: "󰋩"
                                        iconSize: 18
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        enabled: toastSlot.modelData.actions && toastSlot.modelData.actions.length > 0
                                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                        onClicked: {
                                            if (toastSlot.modelData.actions && toastSlot.modelData.actions.length > 0)
                                                NotificationService.invokeAction(toastSlot.modelData.uid, toastSlot.modelData.actions[0].id);
                                        }
                                    }

                                    Rectangle {
                                        visible: Prefs.notifCornerBadge && !!toastSlot.modelData.appIcon && toastSlot.modelData.appIcon !== "" && cornerBadgeImg.status === Image.Ready
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        anchors.rightMargin: -2
                                        anchors.bottomMargin: -2
                                        width: 18
                                        height: 18
                                        radius: 9
                                        color: Theme.surfaceContainer
                                        border.width: 1
                                        border.color: Theme.borderSoft

                                        Image {
                                            id: cornerBadgeImg
                                            anchors.centerIn: parent
                                            width: 12
                                            height: 12
                                            source: Prefs.notifCornerBadge ? (toastSlot.modelData.appIcon || "") : ""
                                            sourceSize.width: 24
                                            sourceSize.height: 24
                                            asynchronous: true
                                            cache: false
                                            smooth: true
                                        }
                                    }
                                }

                                Column {
                                    width: toastSlot.hasImage ? Math.max(80, parent.width - 74) : parent.width
                                    spacing: 4

                                    Text {
                                        visible: !!toastSlot.modelData.summary && toastSlot.modelData.summary !== ""
                                        width: parent.width
                                        text: toastSlot.modelData.summary
                                        font.family: Theme.fontSans
                                        font.pixelSize: Theme.fs(13)
                                        font.weight: Font.Bold
                                        color: Theme.text
                                        wrapMode: Text.Wrap
                                        maximumLineCount: 2
                                        elide: Text.ElideRight
                                        lineHeight: 1.2
                                    }

                                    Text {
                                        visible: !!toastSlot.modelData.body && toastSlot.modelData.body !== ""
                                        width: parent.width
                                        text: toastSlot.modelData.body
                                        font.family: Theme.fontSans
                                        font.pixelSize: Theme.fs(12)
                                        color: Theme.alpha(Theme.text, 0.84)
                                        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                                        maximumLineCount: 3
                                        elide: Text.ElideRight
                                        lineHeight: 1.25
                                    }
                                }
                            }

                            // Action chips (1-click 2FA/OTP Copy Code + app-provided actions + universal Copy)
                            Flow {
                                visible: (toastSlot.modelData.otpCode !== "")
                                      || (toastSlot.modelData.actions && toastSlot.modelData.actions.length > 0)
                                      || (toastSlot.copyPayload !== "")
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
                                        icon: modelData.icon || ""
                                        label: modelData.text
                                        active: !!modelData.active
                                        chipHeight: 26
                                        fontSize: 11
                                        padX: 10
                                        onClicked: NotificationService.invokeAction(toastSlot.modelData.uid, modelData.id)
                                    }
                                }

                                Chip {
                                    visible: toastSlot.copyPayload !== ""
                                    icon: toastSlot.copiedFeedback ? "󰄬" : "󰆏"
                                    label: toastSlot.copiedFeedback ? "Copied" : "Copy"
                                    active: toastSlot.copiedFeedback
                                    chipHeight: 26
                                    fontSize: 11
                                    padX: 9
                                    onClicked: {
                                        if (NotificationService.copyText(toastSlot.copyPayload, false)) {
                                            toastSlot.copiedFeedback = true;
                                            copyFeedbackTimer.restart();
                                        }
                                    }
                                }
                            }
                        }

                        // Thin bottom timeout progress bar smoothly draining at 180Hz and pausing on hover/drag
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
                                opacity: (NotificationService.hovered || cardHover.hovered || dragMgr.dragging) ? 0.55 : 0.90

                                Behavior on opacity { enabled: !win.reducedMotion; Anim { type: Anim.FastEffects } }

                                NumberAnimation on fraction {
                                    running: toastSlot.hasTimeout && !toastSlot.dismissing
                                    paused: NotificationService.hovered || cardHover.hovered || dragMgr.dragging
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
