import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."
import "../ui"
import "../services"

// Per-monitor transparent overlay hosting floating reference pins.
// Unmapped (visible: false + empty Region mask) when idle, hidden, under fullscreen games, or in Game Mode
// to preserve 100% direct_scanout at 180Hz. Pins in Tracing Mode are excluded from the input mask
// so stylus strokes on the Huion Kamvas 13 pass directly through to the canvas beneath.
PanelWindow {
    id: pinWin

    property var targetScreen: null
    property var manager: null
    property var pinsModel: null
    property int rev: 0
    property bool allHidden: false
    property int manipulateCount: 0
    property int topZ: 1

    readonly property string screenName: pinWin.targetScreen ? String(pinWin.targetScreen.name || "") : ""
    readonly property bool anyManipulating: pinWin.manipulateCount > 0

    readonly property int mineCount: {
        void pinWin.rev;
        if (!pinWin.pinsModel)
            return 0;
        let n = 0;
        for (let i = 0; i < pinWin.pinsModel.count; i++) {
            if (pinWin.pinsModel.get(i).screenName === pinWin.screenName)
                n += 1;
        }
        return n;
    }

    readonly property bool allLocalTracing: {
        void pinWin.rev;
        if (!pinWin.pinsModel || pinWin.mineCount === 0)
            return true;
        for (let i = 0; i < pinWin.pinsModel.count; i++) {
            const it = pinWin.pinsModel.get(i);
            if (it.screenName === pinWin.screenName && !it.tracing)
                return false;
        }
        return true;
    }

    // Strict 180Hz direct_scanout gate: auto-hide under fullscreen games, Game Mode, or LockScreen
    readonly property bool suppressed: pinWin.mineCount === 0
        || pinWin.allHidden
        || HyprService.fullscreenOnScreen(pinWin.screenName)
        || HardwareService.gameMode
        || HyprService.screenLocked

    function slotItem(idx) {
        void pinWin.rev;
        void pinRep.count;
        if (pinWin.suppressed || idx < 0 || idx >= pinRep.count)
            return null;
        const item = pinRep.itemAt(idx);
        if (!item || !item.interactiveActive)
            return null;
        return item;
    }

    readonly property Item s0: pinWin.slotItem(0)
    readonly property Item s1: pinWin.slotItem(1)
    readonly property Item s2: pinWin.slotItem(2)
    readonly property Item s3: pinWin.slotItem(3)
    readonly property Item s4: pinWin.slotItem(4)
    readonly property Item s5: pinWin.slotItem(5)
    readonly property Item s6: pinWin.slotItem(6)
    readonly property Item s7: pinWin.slotItem(7)
    readonly property Item s8: pinWin.slotItem(8)
    readonly property Item s9: pinWin.slotItem(9)
    readonly property Item s10: pinWin.slotItem(10)
    readonly property Item s11: pinWin.slotItem(11)

    screen: pinWin.targetScreen
    visible: !pinWin.suppressed
    color: "transparent"

    WlrLayershell.namespace: "arzon-qs-pin"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    margins {
        top: 0
        bottom: 0
        left: 0
        right: 0
    }

    Region {
        id: emptyMask
    }

    Region {
        id: activeMask
        x: 0
        y: 0
        width: pinWin.anyManipulating ? pinWin.width : 0
        height: pinWin.anyManipulating ? pinWin.height : 0

        Region { x: pinWin.s0 ? Math.round(pinWin.s0.x) : 0; y: pinWin.s0 ? Math.round(pinWin.s0.y) : 0; width: pinWin.s0 ? Math.round(pinWin.s0.width) : 0; height: pinWin.s0 ? Math.round(pinWin.s0.height) : 0 }
        Region { x: pinWin.s1 ? Math.round(pinWin.s1.x) : 0; y: pinWin.s1 ? Math.round(pinWin.s1.y) : 0; width: pinWin.s1 ? Math.round(pinWin.s1.width) : 0; height: pinWin.s1 ? Math.round(pinWin.s1.height) : 0 }
        Region { x: pinWin.s2 ? Math.round(pinWin.s2.x) : 0; y: pinWin.s2 ? Math.round(pinWin.s2.y) : 0; width: pinWin.s2 ? Math.round(pinWin.s2.width) : 0; height: pinWin.s2 ? Math.round(pinWin.s2.height) : 0 }
        Region { x: pinWin.s3 ? Math.round(pinWin.s3.x) : 0; y: pinWin.s3 ? Math.round(pinWin.s3.y) : 0; width: pinWin.s3 ? Math.round(pinWin.s3.width) : 0; height: pinWin.s3 ? Math.round(pinWin.s3.height) : 0 }
        Region { x: pinWin.s4 ? Math.round(pinWin.s4.x) : 0; y: pinWin.s4 ? Math.round(pinWin.s4.y) : 0; width: pinWin.s4 ? Math.round(pinWin.s4.width) : 0; height: pinWin.s4 ? Math.round(pinWin.s4.height) : 0 }
        Region { x: pinWin.s5 ? Math.round(pinWin.s5.x) : 0; y: pinWin.s5 ? Math.round(pinWin.s5.y) : 0; width: pinWin.s5 ? Math.round(pinWin.s5.width) : 0; height: pinWin.s5 ? Math.round(pinWin.s5.height) : 0 }
        Region { x: pinWin.s6 ? Math.round(pinWin.s6.x) : 0; y: pinWin.s6 ? Math.round(pinWin.s6.y) : 0; width: pinWin.s6 ? Math.round(pinWin.s6.width) : 0; height: pinWin.s6 ? Math.round(pinWin.s6.height) : 0 }
        Region { x: pinWin.s7 ? Math.round(pinWin.s7.x) : 0; y: pinWin.s7 ? Math.round(pinWin.s7.y) : 0; width: pinWin.s7 ? Math.round(pinWin.s7.width) : 0; height: pinWin.s7 ? Math.round(pinWin.s7.height) : 0 }
        Region { x: pinWin.s8 ? Math.round(pinWin.s8.x) : 0; y: pinWin.s8 ? Math.round(pinWin.s8.y) : 0; width: pinWin.s8 ? Math.round(pinWin.s8.width) : 0; height: pinWin.s8 ? Math.round(pinWin.s8.height) : 0 }
        Region { x: pinWin.s9 ? Math.round(pinWin.s9.x) : 0; y: pinWin.s9 ? Math.round(pinWin.s9.y) : 0; width: pinWin.s9 ? Math.round(pinWin.s9.width) : 0; height: pinWin.s9 ? Math.round(pinWin.s9.height) : 0 }
        Region { x: pinWin.s10 ? Math.round(pinWin.s10.x) : 0; y: pinWin.s10 ? Math.round(pinWin.s10.y) : 0; width: pinWin.s10 ? Math.round(pinWin.s10.width) : 0; height: pinWin.s10 ? Math.round(pinWin.s10.height) : 0 }
        Region { x: pinWin.s11 ? Math.round(pinWin.s11.x) : 0; y: pinWin.s11 ? Math.round(pinWin.s11.y) : 0; width: pinWin.s11 ? Math.round(pinWin.s11.width) : 0; height: pinWin.s11 ? Math.round(pinWin.s11.height) : 0 }
    }

    mask: (pinWin.suppressed || pinWin.allLocalTracing) ? emptyMask : activeMask

    Repeater {
        id: pinRep
        model: pinWin.pinsModel

        Item {
            id: pinItem

            required property int index
            required property int pid
            required property string file
            required property string screenName
            required property int px
            required property int py
            required property int pw
            required property int ph
            required property real opacityVal
            required property bool flipped
            required property bool tracing

            readonly property bool onThisScreen: pinItem.screenName === pinWin.screenName
            readonly property bool interactiveActive: pinItem.onThisScreen && !pinItem.tracing && !pinWin.suppressed
            readonly property real aspect: pinItem.pw / Math.max(1, pinItem.ph)
            readonly property bool hovered: pinHover.hovered && !pinItem.tracing

            property real zoom: 1.0
            property bool dragging: false
            property bool resizing: false
            property bool slidingOpacity: false
            readonly property bool manipulating: pinItem.dragging || pinItem.resizing || pinItem.slidingOpacity
            property string badgeText: ""

            onManipulatingChanged: {
                if (pinItem.manipulating)
                    pinWin.manipulateCount += 1;
                else
                    pinWin.manipulateCount = Math.max(0, pinWin.manipulateCount - 1);
            }

            Component.onDestruction: {
                if (pinItem.manipulating)
                    pinWin.manipulateCount = Math.max(0, pinWin.manipulateCount - 1);
            }

            function flashBadge(txt) {
                pinItem.badgeText = txt;
                badgeTimer.restart();
            }

            function clampPosition() {
                const pad = 40;
                const minX = -pinItem.width + pad;
                const maxX = Math.max(0, pinWin.width - pad);
                const minY = -pinItem.height + pad;
                const maxY = Math.max(0, pinWin.height - pad);
                pinItem.x = Math.round(Math.max(minX, Math.min(maxX, pinItem.x)));
                pinItem.y = Math.round(Math.max(minY, Math.min(maxY, pinItem.y)));
            }

            function applyZoom(factor, cx, cy) {
                const minZ = Math.max(0.15, 64 / Math.max(1, Math.min(pinItem.pw, pinItem.ph)));
                const maxZ = 4.0;
                const nextZ = Math.max(minZ, Math.min(maxZ, pinItem.zoom * factor));
                const ratio = nextZ / Math.max(0.01, pinItem.zoom);
                pinItem.x = Math.round(pinItem.x + cx * (1 - ratio));
                pinItem.y = Math.round(pinItem.y + cy * (1 - ratio));
                pinItem.zoom = nextZ;
                pinItem.clampPosition();
                pinItem.flashBadge(Math.round(pinItem.zoom * 100) + "%");
            }

            function adjustOpacity(val) {
                const clamped = Math.max(0.15, Math.min(1.0, val));
                if (pinWin.manager)
                    pinWin.manager.setPinOpacity(pinItem.pid, clamped);
                pinItem.flashBadge("Opacity " + Math.round(clamped * 100) + "%");
            }

            visible: pinItem.onThisScreen
            x: pinItem.px
            y: pinItem.py
            width: Math.max(64, Math.round(pinItem.pw * pinItem.zoom))
            height: Math.max(64, Math.round(pinItem.ph * pinItem.zoom))

            Timer {
                id: badgeTimer
                interval: 900
                repeat: false
            }

            HoverHandler {
                id: pinHover
                enabled: !pinItem.tracing
            }

            // Soft drop frame + clipped reference image
            Rectangle {
                id: frameBg
                anchors.fill: parent
                radius: Theme.radiusSm
                color: "transparent"
                opacity: pinItem.opacityVal
                clip: true

                Image {
                    id: pinImage
                    anchors.fill: parent
                    source: pinItem.onThisScreen ? ("file://" + pinItem.file) : ""
                    fillMode: Image.Stretch
                    smooth: true
                    mipmap: pinItem.zoom < 0.95
                    cache: false
                    asynchronous: true

                    transform: Scale {
                        origin.x: pinImage.width / 2
                        origin.y: pinImage.height / 2
                        xScale: pinItem.flipped ? -1 : 1
                        yScale: 1
                    }
                }
            }

            // Crisp border (subtle accent hint in Tracing Mode, stronger on hover)
            Rectangle {
                anchors.fill: parent
                radius: Theme.radiusSm
                color: "transparent"
                border.width: pinItem.hovered ? 2 : 1
                border.color: pinItem.tracing
                    ? Theme.alpha(Theme.accent, 0.38)
                    : (pinItem.hovered ? Theme.accent : Theme.alpha(Theme.text, 0.24))

                Behavior on border.color {
                    ColorAnimation { duration: 140 }
                }
            }

            // Main body interaction: drag to move, scroll to zoom, Shift+scroll for opacity, middle-click to close
            MouseArea {
                id: bodyMa
                anchors.fill: parent
                enabled: !pinItem.tracing
                acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                cursorShape: pinItem.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                preventStealing: true

                property point pressGlobal: Qt.point(0, 0)
                property real startX: 0
                property real startY: 0

                onPressed: (mouse) => {
                    if (mouse.button === Qt.MiddleButton) {
                        if (pinWin.manager)
                            pinWin.manager.removePin(pinItem.pid);
                        return;
                    }
                    pinWin.topZ += 1;
                    pinItem.z = pinWin.topZ;
                    bodyMa.pressGlobal = bodyMa.mapToItem(null, mouse.x, mouse.y);
                    bodyMa.startX = pinItem.x;
                    bodyMa.startY = pinItem.y;
                    pinItem.dragging = true;
                }

                onPositionChanged: (mouse) => {
                    if (!pinItem.dragging)
                        return;
                    const cur = bodyMa.mapToItem(null, mouse.x, mouse.y);
                    pinItem.x = Math.round(bodyMa.startX + (cur.x - bodyMa.pressGlobal.x));
                    pinItem.y = Math.round(bodyMa.startY + (cur.y - bodyMa.pressGlobal.y));
                    pinItem.clampPosition();
                }

                onReleased: () => {
                    pinItem.dragging = false;
                }

                onCanceled: () => {
                    pinItem.dragging = false;
                }

                onWheel: (wheel) => {
                    const dy = wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.pixelDelta.y * 2;
                    if (dy === 0)
                        return;
                    if (wheel.modifiers & Qt.ShiftModifier) {
                        const step = dy > 0 ? 0.05 : -0.05;
                        pinItem.adjustOpacity(pinItem.opacityVal + step);
                    } else {
                        const k = dy > 0 ? 1.10 : (1.0 / 1.10);
                        pinItem.applyZoom(k, wheel.x, wheel.y);
                    }
                    wheel.accepted = true;
                }
            }

            // Floating hover control bar (Flip H, Tracing Mode, Opacity slider, Copy, Close)
            Rectangle {
                id: hoverBar
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.topMargin: 8
                anchors.rightMargin: 8
                width: Math.min(Math.max(120, pinItem.width - 16), hoverRow.implicitWidth + 14)
                height: 34
                radius: Theme.radiusPill
                color: Theme.alpha(Theme.surfaceContainer, 0.92)
                border.width: 1
                border.color: Theme.accentBorder
                opacity: (pinItem.hovered || pinItem.slidingOpacity) && !pinItem.dragging && !pinItem.resizing ? 1.0 : 0.0
                visible: opacity > 0.01 && !pinItem.tracing
                clip: true
                z: 4

                Behavior on opacity {
                    Anim { type: Anim.FastEffects }
                }

                Row {
                    id: hoverRow
                    anchors.centerIn: parent
                    spacing: 5

                    // Mini opacity slider (15% - 100%) visible when pin is wide enough
                    Item {
                        visible: pinItem.width >= 210
                        anchors.verticalCenter: parent.verticalCenter
                        width: 66
                        height: 22

                        Rectangle {
                            id: opTrack
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width
                            height: 5
                            radius: 3
                            color: Theme.bgTrack

                            Rectangle {
                                width: Math.max(4, Math.round(parent.width * ((pinItem.opacityVal - 0.15) / 0.85)))
                                height: parent.height
                                radius: 3
                                color: Theme.accent
                            }
                        }

                        Rectangle {
                            width: 11
                            height: 11
                            radius: 6
                            anchors.verticalCenter: parent.verticalCenter
                            x: Math.max(0, Math.min(parent.width - width, Math.round(parent.width * ((pinItem.opacityVal - 0.15) / 0.85) - width / 2)))
                            color: Theme.text
                            border.width: 2
                            border.color: Theme.accent
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            preventStealing: true

                            function updateFromX(mx) {
                                const t = Math.max(0, Math.min(1, mx / Math.max(1, width)));
                                pinItem.adjustOpacity(0.15 + t * 0.85);
                            }

                            onPressed: (mouse) => {
                                pinItem.slidingOpacity = true;
                                updateFromX(mouse.x);
                            }
                            onPositionChanged: (mouse) => {
                                if (pressed)
                                    updateFromX(mouse.x);
                            }
                            onReleased: pinItem.slidingOpacity = false
                            onCanceled: pinItem.slidingOpacity = false
                        }
                    }

                    // Flip Horizontal (anatomy / drawing check)
                    Chip {
                        icon: "󰯌"
                        label: pinItem.width >= 270 ? "Flip" : ""
                        active: pinItem.flipped
                        chipHeight: 24
                        padX: 6
                        iconSize: 12
                        fontSize: 10
                        onClicked: {
                            if (pinWin.manager)
                                pinWin.manager.setPinFlipped(pinItem.pid, !pinItem.flipped);
                            pinItem.flashBadge(pinItem.flipped ? "Unflipped" : "Flipped H");
                        }
                    }

                    // Tracing Mode (100% click-through)
                    Chip {
                        icon: "󰈈"
                        label: pinItem.width >= 240 ? "Trace" : ""
                        chipHeight: 24
                        padX: 6
                        iconSize: 12
                        fontSize: 10
                        onClicked: {
                            if (pinWin.manager)
                                pinWin.manager.setTracing(pinItem.pid, true);
                        }
                    }

                    // Copy to clipboard
                    Chip {
                        icon: "󰆏"
                        chipHeight: 24
                        padX: 6
                        iconSize: 12
                        onClicked: {
                            if (pinWin.manager)
                                pinWin.manager.copyPin(pinItem.file);
                        }
                    }

                    // Close pin
                    Chip {
                        icon: "󰅖"
                        danger: true
                        chipHeight: 24
                        padX: 6
                        iconSize: 12
                        onClicked: {
                            if (pinWin.manager)
                                pinWin.manager.removePin(pinItem.pid);
                        }
                    }
                }
            }

            // Bottom-right corner resize grip (proportional scaling)
            Rectangle {
                id: resizeHandle
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 4
                width: 22
                height: 22
                radius: 6
                color: Theme.alpha(Theme.surfaceContainer, 0.88)
                border.width: 1
                border.color: resizeMa.containsMouse || pinItem.resizing ? Theme.accent : Theme.borderSoft
                opacity: (pinItem.hovered || pinItem.resizing) && !pinItem.dragging ? 1.0 : 0.0
                visible: opacity > 0.01 && !pinItem.tracing
                z: 4

                Behavior on opacity {
                    Anim { type: Anim.FastEffects }
                }

                Icon {
                    anchors.centerIn: parent
                    text: "󰩨"
                    size: 12
                    color: resizeMa.containsMouse || pinItem.resizing ? Theme.accent : Theme.subtext
                }

                MouseArea {
                    id: resizeMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.SizeFDiagCursor
                    preventStealing: true

                    property point pressGlobal: Qt.point(0, 0)
                    property real startW: 100

                    onPressed: (mouse) => {
                        resizeMa.pressGlobal = resizeMa.mapToItem(null, mouse.x, mouse.y);
                        resizeMa.startW = pinItem.width;
                        pinItem.resizing = true;
                    }

                    onPositionChanged: (mouse) => {
                        if (!pinItem.resizing)
                            return;
                        const cur = resizeMa.mapToItem(null, mouse.x, mouse.y);
                        const dx = cur.x - resizeMa.pressGlobal.x;
                        const dy = cur.y - resizeMa.pressGlobal.y;
                        const delta = Math.abs(dx) >= Math.abs(dy * pinItem.aspect) ? dx : (dy * pinItem.aspect);
                        const targetW = Math.max(64, Math.min(pinWin.width * 1.5, resizeMa.startW + delta));
                        pinItem.zoom = Math.max(0.15, Math.min(4.0, targetW / Math.max(1, pinItem.pw)));
                        pinItem.flashBadge(Math.round(pinItem.zoom * 100) + "% · " + pinItem.width + "×" + pinItem.height);
                    }

                    onReleased: pinItem.resizing = false
                    onCanceled: pinItem.resizing = false
                }
            }

            // Transient zoom / opacity feedback badge
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 10
                width: badgeTxt.implicitWidth + 16
                height: 24
                radius: Theme.radiusPill
                color: Theme.alpha(Theme.surfaceContainer, 0.92)
                border.width: 1
                border.color: Theme.accentBorder
                opacity: badgeTimer.running ? 1.0 : 0.0
                visible: opacity > 0.01
                z: 5

                Behavior on opacity {
                    Anim { type: Anim.FastEffects }
                }

                Text {
                    id: badgeTxt
                    anchors.centerIn: parent
                    text: pinItem.badgeText
                    font.family: Theme.fontMono
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    color: Theme.text
                }
            }
        }
    }
}
