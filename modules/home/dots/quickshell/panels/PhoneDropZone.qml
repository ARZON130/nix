import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."
import "../ui"
import "../services"

// Freely draggable floating Phone Drop Zone modal on a fullscreen transparent PanelWindow
// with mask strictly bound to dropCard so clicks outside pass 100% through to underlying apps
// and file/link/text drags from Nautilus or browsers land directly on DropArea.
PanelWindow {
    id: root

    property bool open: false
    signal closeRequested()

    property bool _shown: false
    property bool _revealed: false
    property bool dragging: false
    property int cardX: 0
    property int cardY: 0
    property bool _posReady: false
    property string statusText: "Ready · Drag title to move · Esc to close"
    property string statusState: "idle"   // "idle" | "sending" | "ok" | "error"
    property int dragFileCount: 0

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
    readonly property int viewW: root.width > 0 ? Math.round(root.width) : root.screenW
    readonly property int viewH: root.height > 0 ? Math.round(root.height) : root.screenH

    readonly property int cardW: 380
    readonly property int cardH: Math.max(276, bodyCol.implicitHeight + 36)

    readonly property int minX: 12
    readonly property int maxX: Math.max(12, root.viewW - root.cardW - 12)
    readonly property int topSafeMargin: Prefs.barBottom ? 12 : (Prefs.barHeight + Prefs.effectiveTopMargin + 12)
    readonly property int bottomSafeMargin: Prefs.barBottom ? (Prefs.barHeight + Prefs.effectiveTopMargin + 12) : 12
    readonly property int minY: root.topSafeMargin
    readonly property int maxY: Math.max(root.minY, root.viewH - root.cardH - root.bottomSafeMargin)

    readonly property bool deviceConnected: KdeConnectService.onlineCount > 0
    readonly property string deviceName: KdeConnectService.activeDeviceName || "Phone"
    readonly property string deviceSubtitle: root.deviceConnected
        ? ("Connected · " + root.deviceName)
        : "Disconnected · No device"

    function clampedX(v) {
        return Math.max(root.minX, Math.min(root.maxX, Math.round(v)));
    }

    function clampedY(v) {
        return Math.max(root.minY, Math.min(root.maxY, Math.round(v)));
    }

    function centeredX() {
        return root.clampedX((root.viewW - root.cardW) / 2);
    }

    function centeredY() {
        return root.clampedY((root.viewH - root.cardH) / 2);
    }

    function syncPositionFromPrefs() {
        root.cardX = Prefs.dropZoneX >= 0 ? root.clampedX(Prefs.dropZoneX) : root.centeredX();
        root.cardY = Prefs.dropZoneY >= 0 ? root.clampedY(Prefs.dropZoneY) : root.centeredY();
        root._posReady = true;
    }

    function recenter() {
        root.dragging = false;
        Prefs.set("dropZoneX", -1);
        Prefs.set("dropZoneY", -1);
        root.cardX = root.centeredX();
        root.cardY = root.centeredY();
        root.statusState = "idle";
        root.statusText = "Centered · Drag title to move";
        statusResetTimer.restart();
    }

    function _syncOpenState() {
        KdeConnectService.dropZoneOpen = root.open;
        if (root.open) {
            closeTimer.stop();
            statusResetTimer.stop();
            root.dragging = false;
            root.syncPositionFromPrefs();
            root.statusState = "idle";
            root.statusText = "Ready · Drag title to move · Esc to close";
            root.dragFileCount = 0;
            KdeConnectService.refreshFast();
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
        } else {
            openTimer.stop();
            root.dragging = false;
            root._revealed = false;
            if (root._shown) {
                if (Prefs.animSpeed === "off")
                    root._shown = false;
                else
                    closeTimer.restart();
            }
        }
    }

    onViewWChanged: if (!root.dragging) root.syncPositionFromPrefs()
    onViewHChanged: if (!root.dragging) root.syncPositionFromPrefs()
    onCardHChanged: if (!root.dragging && root._posReady) root.cardY = root.clampedY(root.cardY)

    Component.onCompleted: {
        root.syncPositionFromPrefs();
        if (root.open)
            root._syncOpenState();
        else
            KdeConnectService.refreshFast();
    }

    Component.onDestruction: {
        KdeConnectService.dropZoneOpen = false;
        openTimer.stop();
        closeTimer.stop();
        statusResetTimer.stop();
    }

    onOpenChanged: root._syncOpenState()

    Connections {
        target: KdeConnectService
        function onTransferStatus(state, message) {
            if (!root._shown)
                return;
            root.statusState = state;
            root.statusText = message;
            if (state === "ok" || state === "error")
                statusResetTimer.restart();
            else
                statusResetTimer.stop();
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
        id: statusResetTimer
        interval: 4200
        repeat: false
        onTriggered: {
            root.statusState = "idle";
            root.statusText = "Ready · Drag title to move · Esc to close";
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

    WlrLayershell.namespace: "arzon-qs-dropzone"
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

    // Strict input mask limited exclusively to dropCard — clicks outside pass through 100%
    Region {
        id: emptyRegion
    }

    Region {
        id: cardRegion
        item: dropCard
    }

    mask: (root._shown && root.open) ? cardRegion : emptyRegion

    Shortcut {
        sequence: "Escape"
        enabled: root.open
        onActivated: root.closeRequested()
    }

    // Full-monitor coordinate canvas for smooth jitter-free dragging
    Item {
        id: dragCanvas
        anchors.fill: parent

        // Main floating draggable glass modal card
        Rectangle {
            id: dropCard
            x: root.cardX
            y: root.cardY
            width: root.cardW
            height: root.cardH
            radius: Theme.radius + 4
            color: Theme.alpha(Theme.mix(Theme.surfaceContainer, Theme.primaryContainer, 0.08), 0.96)
            border.width: dropArea.containsDrag ? 2 : 1
            border.color: dropArea.containsDrag
                ? Theme.success
                : (root.dragging ? Theme.accent : Theme.pillBorder)
            clip: true
            opacity: root._revealed ? 1.0 : 0.0
            scale: root._revealed ? (root.dragging ? 1.015 : 1.0) : 0.93

            Behavior on x {
                enabled: !root.dragging && root._shown && root._revealed
                Anim { type: Anim.SpatialSpring }
            }
            Behavior on y {
                enabled: !root.dragging && root._shown && root._revealed
                Anim { type: Anim.SpatialSpring }
            }
            Behavior on opacity {
                Anim { type: Anim.FastEffects }
            }
            Behavior on scale {
                Anim { type: root._revealed ? Anim.PopIn : Anim.FastEffects }
            }
            Behavior on border.color {
                ColorAnimation { duration: Theme.animFast }
            }

            // Subtle top specular highlight
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 18
                anchors.rightMargin: 18
                y: 1
                height: 1
                color: Theme.alpha(Theme.text, 0.10)
            }

            // Subtle centered grip pill indicator at top of card
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 7
                width: root.dragging ? 44 : (titleDragMa.containsMouse ? 38 : 30)
                height: 3
                radius: 2
                color: root.dragging
                    ? Theme.accent
                    : (titleDragMa.containsMouse ? Theme.alpha(Theme.text, 0.45) : Theme.alpha(Theme.subtext, 0.30))

                Behavior on width { Anim { type: Anim.FastSpatial } }
                Behavior on color { ColorAnimation { duration: Theme.animFast } }
            }

            Column {
                id: bodyCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                anchors.topMargin: 18
                anchors.bottomMargin: 16
                spacing: 12

                // === DRAGGABLE HEADER (double-click to recenter) ===
                Item {
                    width: parent.width
                    height: 36

                    // Drag handle covering left title region (leaves refresh & close buttons interactive)
                    Item {
                        id: titleDragZone
                        anchors.left: parent.left
                        anchors.right: hdrBtns.left
                        anchors.rightMargin: 8
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom

                        Row {
                            anchors.fill: parent
                            spacing: 10

                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 34
                                height: 34
                                radius: 17
                                color: root.deviceConnected ? Theme.accentTint : Theme.alpha(Theme.surfaceHighest, 0.75)
                                border.width: 1
                                border.color: root.deviceConnected ? Theme.accentBorder : Theme.borderSoft

                                Icon {
                                    anchors.centerIn: parent
                                    text: "󰄜"
                                    size: 16
                                    color: root.deviceConnected ? Theme.primary : Theme.subtext
                                }
                            }

                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.max(80, parent.width - 66)
                                spacing: 1

                                Text {
                                    width: parent.width
                                    text: "Phone Drop Zone"
                                    font.family: Theme.fontSans
                                    font.pixelSize: 14
                                    font.weight: Font.Bold
                                    color: Theme.text
                                    elide: Text.ElideRight
                                }

                                Text {
                                    width: parent.width
                                    text: root.deviceSubtitle
                                    font.family: Theme.fontSans
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                    color: root.deviceConnected ? Theme.success : Theme.subtext
                                    elide: Text.ElideRight
                                }
                            }

                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "󰇙"
                                size: 14
                                color: root.dragging
                                    ? Theme.accent
                                    : (titleDragMa.containsMouse ? Theme.text : Theme.inkFaint)
                            }
                        }

                        MouseArea {
                            id: titleDragMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: root.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor

                            property real dragStartX: 0
                            property real dragStartY: 0
                            property int cardStartX: 0
                            property int cardStartY: 0
                            property bool hasMoved: false

                            onPressed: (mouse) => {
                                const p = titleDragMa.mapToItem(dragCanvas, mouse.x, mouse.y);
                                dragStartX = p.x;
                                dragStartY = p.y;
                                cardStartX = root.cardX;
                                cardStartY = root.cardY;
                                hasMoved = false;
                                root.dragging = true;
                            }

                            onPositionChanged: (mouse) => {
                                if (!root.dragging)
                                    return;
                                const p = titleDragMa.mapToItem(dragCanvas, mouse.x, mouse.y);
                                const dx = p.x - dragStartX;
                                const dy = p.y - dragStartY;
                                if (Math.abs(dx) > 2 || Math.abs(dy) > 2)
                                    hasMoved = true;
                                root.cardX = root.clampedX(cardStartX + dx);
                                root.cardY = root.clampedY(cardStartY + dy);
                            }

                            onReleased: {
                                if (root.dragging) {
                                    root.dragging = false;
                                    if (hasMoved) {
                                        Prefs.set("dropZoneX", root.cardX);
                                        Prefs.set("dropZoneY", root.cardY);
                                    }
                                }
                            }

                            onCanceled: root.dragging = false

                            onDoubleClicked: root.recenter()
                        }
                    }

                    Row {
                        id: hdrBtns
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6

                        // Quick Refresh button
                        Rectangle {
                            width: 28
                            height: 28
                            radius: Theme.radiusSm
                            color: refMa.containsMouse ? Theme.bgHover : Theme.alpha(Theme.surfaceHighest, 0.65)
                            border.width: 1
                            border.color: refMa.containsMouse ? Theme.accentBorder : Theme.borderSoft

                            Icon {
                                anchors.centerIn: parent
                                text: "󰑐"
                                size: 13
                                color: KdeConnectService.busy ? Theme.primary : Theme.subtext
                            }

                            MouseArea {
                                id: refMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: KdeConnectService.refresh(true)
                            }
                        }

                        // Close button (×)
                        Rectangle {
                            width: 28
                            height: 28
                            radius: Theme.radiusSm
                            color: closeMa.containsMouse ? Theme.alpha(Theme.error, 0.22) : Theme.alpha(Theme.surfaceHighest, 0.65)
                            border.width: 1
                            border.color: closeMa.containsMouse ? Theme.error : Theme.borderSoft

                            Behavior on color { ColorAnimation { duration: Theme.animFast } }
                            Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

                            Text {
                                anchors.centerIn: parent
                                text: "×"
                                font.family: Theme.fontSans
                                font.pixelSize: 16
                                font.weight: Font.Bold
                                color: closeMa.containsMouse ? Theme.error : Theme.subtext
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

                // === CENTRAL DRAG & DROP AREA ===
                Rectangle {
                    id: dropBox
                    width: parent.width
                    height: 152
                    radius: Theme.radius
                    color: dropArea.containsDrag
                        ? Theme.alpha(Theme.success, 0.16)
                        : Theme.alpha(Theme.surfaceLow, 0.78)

                    Behavior on color { ColorAnimation { duration: Theme.animFast } }

                    // Rounded dashed border highlighting in success/primary during drag
                    Canvas {
                        id: dashedBorder
                        anchors.fill: parent
                        property bool highlighted: dropArea.containsDrag
                        property color strokeCol: highlighted ? Theme.success : Theme.border

                        onHighlightedChanged: requestPaint()
                        onStrokeColChanged: requestPaint()
                        onWidthChanged: requestPaint()
                        onHeightChanged: requestPaint()

                        Connections {
                            target: Theme
                            function onRecoloured() { dashedBorder.requestPaint(); }
                        }

                        onPaint: {
                            const ctx = getContext("2d");
                            ctx.reset();
                            const w = width;
                            const h = height;
                            if (w <= 4 || h <= 4)
                                return;
                            const lw = highlighted ? 2.2 : 1.5;
                            const inset = lw;
                            const r = Math.min(Theme.radius, (h - inset * 2) / 2);
                            ctx.strokeStyle = strokeCol;
                            ctx.lineWidth = lw;
                            if (typeof ctx.setLineDash === "function")
                                ctx.setLineDash([7, 5]);
                            ctx.beginPath();
                            ctx.moveTo(inset + r, inset);
                            ctx.lineTo(w - inset - r, inset);
                            ctx.arcTo(w - inset, inset, w - inset, inset + r, r);
                            ctx.lineTo(w - inset, h - inset - r);
                            ctx.arcTo(w - inset, h - inset, w - inset - r, h - inset, r);
                            ctx.lineTo(inset + r, h - inset);
                            ctx.arcTo(inset, h - inset, inset, h - inset - r, r);
                            ctx.lineTo(inset, inset + r);
                            ctx.arcTo(inset, inset, inset + r, inset, r);
                            ctx.closePath();
                            ctx.stroke();
                        }
                    }

                    Column {
                        anchors.centerIn: parent
                        width: parent.width - 28
                        spacing: 7

                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 46
                            height: 46
                            radius: 23
                            color: dropArea.containsDrag
                                ? Theme.alpha(Theme.success, 0.24)
                                : Theme.alpha(Theme.surfaceHigh, 0.85)
                            border.width: 1
                            border.color: dropArea.containsDrag ? Theme.success : Theme.borderSoft
                            scale: dropArea.containsDrag ? 1.10 : 1.0

                            Behavior on scale { Anim { type: Anim.FastSpatial } }

                            Icon {
                                anchors.centerIn: parent
                                text: "󰕒"
                                size: 22
                                color: dropArea.containsDrag ? Theme.success : Theme.accent
                            }
                        }

                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: {
                                if (!dropArea.containsDrag)
                                    return "Drop files, links, or text here";
                                if (root.dragFileCount > 0) {
                                    const unit = root.dragFileCount === 1 ? "file" : "files";
                                    return "Release to send " + root.dragFileCount + " " + unit + " to " + root.deviceName;
                                }
                                return "Release to send to " + root.deviceName;
                            }
                            font.family: Theme.fontSans
                            font.pixelSize: 13
                            font.weight: Font.Bold
                            color: dropArea.containsDrag ? Theme.success : Theme.text
                            elide: Text.ElideRight
                        }

                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: root.statusText
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            font.weight: (root.statusState === "ok" || root.statusState === "error") ? Font.Bold : Font.Medium
                            color: root.statusState === "ok" ? Theme.success
                                 : (root.statusState === "error" ? Theme.error
                                 : (root.statusState === "sending" ? Theme.primary : Theme.subtext))
                            elide: Text.ElideRight
                        }
                    }

                    DropArea {
                        id: dropArea
                        anchors.fill: parent

                        onEntered: (drag) => {
                            if (drag.hasUrls && drag.urls && drag.urls.length > 0) {
                                root.dragFileCount = drag.urls.length;
                                drag.accept(Qt.CopyAction);
                            } else if (drag.hasText) {
                                root.dragFileCount = 0;
                                drag.accept(Qt.CopyAction);
                            }
                        }

                        onExited: root.dragFileCount = 0

                        onDropped: (drop) => {
                            root.dragFileCount = 0;
                            if (drop.hasUrls && drop.urls && drop.urls.length > 0) {
                                const list = [];
                                for (let i = 0; i < drop.urls.length; i++)
                                    list.push(String(drop.urls[i]));
                                drop.accept(Qt.CopyAction);
                                KdeConnectService.shareUrls(list);
                                return;
                            }
                            if (drop.hasText && drop.text && drop.text.trim() !== "") {
                                drop.accept(Qt.CopyAction);
                                KdeConnectService.shareText(drop.text);
                                return;
                            }
                        }
                    }
                }

                // === FULL-WIDTH BOTTOM BUTTON: SEND COPIED FILES ===
                Chip {
                    width: parent.width
                    icon: "󰆏"
                    label: KdeConnectService.sending ? "Sending..." : "Send Copied Files"
                    active: root.deviceConnected && !KdeConnectService.sending
                    chipHeight: 34
                    fontSize: 12
                    padX: 12
                    onClicked: KdeConnectService.sendCopiedFromClipboard()
                }
            }
        }
    }
}
