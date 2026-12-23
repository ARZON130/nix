import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import ".."
import "../ui"
import "../services"

// Native Quickshell floating Phone Drop Zone modal for KDE Connect.
// Supports dragging & dropping files/links/text onto the dashed DropArea and
// one-click sending of clipboard files/images/links/text via wl-paste + kdeconnect-cli.
PanelWindow {
    id: root

    property bool open: false
    signal closeRequested()

    property bool _shown: false
    property bool _revealed: false
    property string statusText: "Ready · Esc or × to close"
    property string statusState: "idle"   // "idle" | "sending" | "ok" | "error"

    readonly property int cardW: 368
    readonly property int cardH: 278
    readonly property int shadowPad: 14
    readonly property int winW: root.cardW + root.shadowPad * 2
    readonly property int winH: root.cardH + root.shadowPad * 2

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

    readonly property bool deviceConnected: KdeConnectService.onlineCount > 0
    readonly property string deviceSubtitle: root.deviceConnected
        ? ("Connected · " + KdeConnectService.activeDeviceName)
        : "Disconnected · No device"

    function _syncOpenState() {
        KdeConnectService.dropZoneOpen = root.open;
        if (root.open) {
            closeTimer.stop();
            statusResetTimer.stop();
            root.statusState = "idle";
            root.statusText = "Ready · Esc or × to close";
            KdeConnectService.refresh(false);
            if (!root._shown) {
                root._revealed = false;
                root._shown = true;
                openTimer.restart();
            } else {
                root._revealed = true;
            }
        } else {
            openTimer.stop();
            root._revealed = false;
            if (root._shown)
                closeTimer.restart();
        }
    }

    Component.onCompleted: {
        if (root.open)
            root._syncOpenState();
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
            root.statusText = "Ready · Esc or × to close";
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
    WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    anchors {
        top: true
        left: true
    }

    margins {
        left: Math.max(12, Math.round((root.screenW - root.winW) / 2))
        top: Math.max(Prefs.barHeight + 24, Math.round((root.screenH - root.winH) / 2))
    }

    implicitWidth: root.winW
    implicitHeight: root.winH

    HyprlandFocusGrab {
        active: root.open && root._shown && !dropArea.containsDrag
        windows: [root]
        onCleared: {
            if (root.open && !dropArea.containsDrag)
                root.closeRequested();
        }
    }

    Shortcut {
        sequence: "Escape"
        enabled: root.open
        onActivated: root.closeRequested()
    }

    // Clicking transparent shadow margin outside modal card dismisses
    MouseArea {
        anchors.fill: parent
        enabled: root.open
        onClicked: root.closeRequested()
    }

    // Animated modal stage
    Item {
        id: stage
        anchors.centerIn: parent
        width: root.cardW
        height: root.cardH
        opacity: root._revealed ? 1.0 : 0.0
        scale: root._revealed ? 1.0 : 0.94

        Behavior on opacity {
            NumberAnimation {
                duration: root._revealed ? Theme.animNormal : Theme.animExit
                easing.type: Easing.OutCubic
            }
        }
        Behavior on scale {
            NumberAnimation {
                duration: root._revealed ? Theme.animEnter : Theme.animExit
                easing.type: Easing.Bezier
                easing.bezierCurve: root._revealed ? Theme.curveEnter : Theme.curveExit
            }
        }

        // Soft two-tier elevation shadow
        Rectangle {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 4
            width: parent.width + 10
            height: parent.height + 8
            radius: Theme.radius + 9
            color: Theme.alpha(Theme.scrim, 0.24)
        }
        Rectangle {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 2
            width: parent.width + 4
            height: parent.height + 3
            radius: Theme.radius + 6
            color: Theme.alpha(Theme.scrim, 0.30)
        }

        // Main glass modal frame
        Rectangle {
            id: card
            anchors.fill: parent
            radius: Theme.radius + 4
            color: Theme.alpha(Theme.mix(Theme.surfaceContainer, Theme.primaryContainer, 0.08), 0.96)
            border.width: 1
            border.color: dropArea.containsDrag ? Theme.primary : Theme.pillBorder
            clip: true

            Behavior on border.color {
                ColorAnimation { duration: Theme.animFast }
            }

            // Swallow clicks inside the card so backdrop MouseArea does not close it
            MouseArea {
                anchors.fill: parent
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

            Column {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 12

                // === HEADER ===
                Item {
                    width: parent.width
                    height: 36

                    Row {
                        anchors.left: parent.left
                        anchors.right: closeBtn.left
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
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
                            width: parent.width - 44
                            spacing: 1

                            Text {
                                width: parent.width
                                text: "Phone Drop Zone"
                                font.family: Theme.fontFamily
                                font.pixelSize: 14
                                font.weight: Font.Bold
                                color: Theme.text
                                elide: Text.ElideRight
                            }

                            Text {
                                width: parent.width
                                text: root.deviceSubtitle
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.Medium
                                color: root.deviceConnected ? Theme.primary : Theme.subtext
                                elide: Text.ElideRight
                            }
                        }
                    }

                    // Close button (×)
                    Rectangle {
                        id: closeBtn
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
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
                            font.family: Theme.fontFamily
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

                // === CENTRAL DRAG & DROP AREA ===
                Rectangle {
                    id: dropBox
                    width: parent.width
                    height: 150
                    radius: Theme.radius
                    color: dropArea.containsDrag
                        ? Theme.alpha(Theme.primary, 0.16)
                        : Theme.alpha(Theme.surfaceLow, 0.78)

                    Behavior on color { ColorAnimation { duration: Theme.animFast } }

                    // Crisp rounded dashed border painted via Canvas
                    Canvas {
                        id: dashedBorder
                        anchors.fill: parent
                        property bool highlighted: dropArea.containsDrag
                        property color strokeCol: highlighted ? Theme.primary : Theme.border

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
                            const lw = highlighted ? 2.0 : 1.5;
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
                                ? Theme.alpha(Theme.primary, 0.24)
                                : Theme.alpha(Theme.surfaceHigh, 0.85)
                            border.width: 1
                            border.color: dropArea.containsDrag ? Theme.primary : Theme.borderSoft
                            scale: dropArea.containsDrag ? 1.08 : 1.0

                            Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }

                            Icon {
                                anchors.centerIn: parent
                                text: "󰕒"
                                size: 22
                                color: dropArea.containsDrag ? Theme.primary : Theme.accent
                            }
                        }

                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: dropArea.containsDrag ? "Release to send to phone" : "Drop files, links, or text here"
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            font.weight: Font.Bold
                            color: dropArea.containsDrag ? Theme.primary : Theme.text
                            elide: Text.ElideRight
                        }

                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: root.statusText
                            font.family: Theme.fontFamily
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
                            if (drag.hasUrls || drag.hasText)
                                drag.accept(Qt.CopyAction);
                        }

                        onDropped: (drop) => {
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
