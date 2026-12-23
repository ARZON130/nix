import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import ".."

// Reusable Glass Material 3 popup window with Lucid-style pill->panel morph animation,
// concave edge-blend fillets in Capsule mode, soft elevation shadow, HyprlandFocusGrab dismissal,
// and dynamic panelHeight support.
PanelWindow {
    id: root

    property bool open: false
    property string align: "right"      // "left" | "center" | "right"
    property int panelWidth: 380
    property int panelHeight: 480
    property int edgeMargin: 12
    property string layerNamespace: "arzon-qs-popup"

    // Pill anchor geometry passed from BarWindow -> shell.qml
    property var targetScreen: null
    property int anchorX: -1
    property int anchorWidth: 0
    property int anchorHeight: 0
    property int screenWidth: 1920

    // Exposed morph state so BarWindow can hide only the source pill & truly overlapped neighbors
    readonly property bool morphVisible: root._shown
    readonly property bool morphActive: root._shown && (root.open || root._closing)
    readonly property int panelLeft: root.targetX
    readonly property int panelRight: root.targetX + root.panelWidth
    readonly property real morphLeft: root.winX + frame.x
    readonly property real morphRight: root.winX + frame.x + frame.width

    default property alias content: body.data

    signal closeRequested()

    // Internal 2-phase lifecycle: mount at exact pill rect -> next frame expand -> on close collapse -> hide
    property bool _shown: false
    property bool morphOpen: false
    property bool _closing: false

    // Lucid BarPill timing & easing curves
    readonly property int enterDuration: 320
    readonly property int exitDuration: 200
    readonly property var enterCurve: [0.05, 0.7, 0.1, 1, 1, 1]
    readonly property var exitCurve: [0.4, 0, 0.2, 1, 1, 1]
    readonly property int morphDuration: root.morphOpen ? root.enterDuration : root.exitDuration
    readonly property var morphCurve: root.morphOpen ? root.enterCurve : root.exitCurve

    // Concave edge-blend flare size in Capsule mode + soft elevation halo pad
    readonly property int flareSize: Prefs.barCapsule ? 14 : 0
    readonly property int shadowPad: 10
    readonly property int sideExtra: Math.max(root.flareSize, root.shadowPad)

    // Screen & pill geometry calculations
    readonly property int sw: (root.targetScreen && root.targetScreen.width > 0)
        ? Math.round(root.targetScreen.width)
        : (root.screen && root.screen.width > 0 ? Math.round(root.screen.width) : Math.max(800, root.screenWidth))
    readonly property int sidePad: Prefs.barFull ? 10 : Math.max(root.edgeMargin, Prefs.effectiveSideMargin + (Prefs.barCapsule ? 10 : 0))
    readonly property bool hasAnchor: root.anchorX >= 0 && root.anchorWidth > 0

    readonly property int pillW: root.hasAnchor
        ? Math.max(28, Math.min(root.panelWidth, root.anchorWidth))
        : Math.min(root.panelWidth, root.align === "center" ? 160 : 140)
    readonly property int pillH: Math.max(24, root.anchorHeight > 0 ? root.anchorHeight : Prefs.barHeight)
    readonly property int pillX: {
        if (root.hasAnchor)
            return Math.max(0, Math.min(root.sw - root.pillW, root.anchorX));
        if (root.align === "left")
            return root.sidePad;
        if (root.align === "center")
            return Math.round((root.sw - root.pillW) / 2);
        return root.sw - root.sidePad - root.pillW;
    }

    readonly property int targetX: {
        let raw = root.pillX;
        if (root.align === "right")
            raw = root.pillX + root.pillW - root.panelWidth;
        else if (root.align === "center")
            raw = Math.round(root.pillX + root.pillW / 2 - root.panelWidth / 2);
        return Math.max(root.sidePad, Math.min(root.sw - root.sidePad - root.panelWidth, raw));
    }

    // Surface bounds expanded cleanly by sideExtra/shadowPad so concave fillets & shadows never clip
    readonly property int rawMinX: Math.min(root.pillX, root.targetX)
    readonly property int rawMaxX: Math.max(root.pillX + root.pillW, root.targetX + root.panelWidth)
    readonly property int winX: Math.max(0, root.rawMinX - root.sideExtra)
    readonly property int winRight: Math.min(root.sw, root.rawMaxX + root.sideExtra)
    readonly property int winW: Math.max(root.panelWidth, root.winRight - root.winX)
    readonly property int winH: Math.max(root.panelHeight, Math.ceil(frame.height)) + root.shadowPad

    readonly property int pillLocalX: root.pillX - root.winX
    readonly property int targetLocalX: root.targetX - root.winX

    // Corner radii adapting to Islands | Capsule | Full and Top | Bottom bar positions
    readonly property int pillRad: Prefs.barFull
        ? 0
        : (Prefs.barCapsule
            ? Math.min(Theme.radius + 2, Math.round(root.pillH * 0.46))
            : Math.min(Theme.radius + 2, Math.round(root.pillH / 2)))
    readonly property int expandedRad: Prefs.barIslands ? (Theme.radius + 4) : (Theme.radius + 2)
    readonly property int activeRad: root.morphOpen ? root.expandedRad : root.pillRad
    readonly property bool flushTop: (Prefs.barCapsule || Prefs.barFull) && !Prefs.barBottom
    readonly property bool flushBottom: (Prefs.barCapsule || Prefs.barFull) && Prefs.barBottom

    onOpenChanged: {
        if (root.open) {
            closeHideTimer.stop();
            root._closing = false;
            if (!root._shown) {
                root.morphOpen = false;
                root._shown = true;
                openMorphTimer.restart();
            } else {
                openMorphTimer.stop();
                root.morphOpen = true;
            }
        } else {
            openMorphTimer.stop();
            if (root._shown) {
                root._closing = true;
                root.morphOpen = false;
                closeHideTimer.restart();
            } else {
                root.morphOpen = false;
                root._closing = false;
            }
        }
    }

    Timer {
        id: openMorphTimer
        interval: 16
        repeat: false
        onTriggered: {
            if (root.open)
                root.morphOpen = true;
        }
    }

    Timer {
        id: closeHideTimer
        interval: root.exitDuration + 20
        repeat: false
        onTriggered: {
            if (!root.open) {
                root._shown = false;
                root._closing = false;
            }
        }
    }

    Binding {
        target: root
        property: "screen"
        value: root.targetScreen
        when: root.targetScreen !== null
    }

    visible: root._shown
    color: "transparent"

    WlrLayershell.namespace: root.layerNamespace
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    anchors {
        top: !Prefs.barBottom
        bottom: Prefs.barBottom
        left: true
    }

    margins {
        top: Prefs.barBottom ? 0 : (Prefs.barFull ? Prefs.barHeight : Prefs.effectiveTopMargin)
        bottom: Prefs.barBottom ? (Prefs.barFull ? Prefs.barHeight : Prefs.effectiveTopMargin) : 0
        left: root.winX
    }

    implicitWidth: root.winW
    implicitHeight: root.winH

    HyprlandFocusGrab {
        active: root.open && root._shown
        windows: [root]
        onCleared: {
            if (root.open)
                root.closeRequested();
        }
    }

    Shortcut {
        sequence: "Escape"
        enabled: root.open
        onActivated: root.closeRequested()
    }

    // Clicking any transparent overhang outside the morphing frame dismisses the popup
    MouseArea {
        anchors.fill: parent
        enabled: root.open
        onClicked: root.closeRequested()
    }

    // Soft two-tier elevation shadow behind the glass frame (adds depth without flat-box look)
    Rectangle {
        visible: frame.height > 12 && frame.opacity > 0.05
        x: frame.x - 4
        y: frame.y + (Prefs.barBottom ? -4 : 4)
        width: frame.width + 8
        height: frame.height + 4
        topLeftRadius: frame.topLeftRadius > 0 ? frame.topLeftRadius + 4 : 0
        topRightRadius: frame.topRightRadius > 0 ? frame.topRightRadius + 4 : 0
        bottomLeftRadius: frame.bottomLeftRadius > 0 ? frame.bottomLeftRadius + 4 : 0
        bottomRightRadius: frame.bottomRightRadius > 0 ? frame.bottomRightRadius + 4 : 0
        color: Theme.alpha(Theme.scrim, 0.14)
        opacity: root.morphOpen ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
    }

    Rectangle {
        visible: frame.height > 12 && frame.opacity > 0.05
        x: frame.x - 1
        y: frame.y + (Prefs.barBottom ? -2 : 2)
        width: frame.width + 2
        height: frame.height + 2
        topLeftRadius: frame.topLeftRadius > 0 ? frame.topLeftRadius + 1 : 0
        topRightRadius: frame.topRightRadius > 0 ? frame.topRightRadius + 1 : 0
        bottomLeftRadius: frame.bottomLeftRadius > 0 ? frame.bottomLeftRadius + 1 : 0
        bottomRightRadius: frame.bottomRightRadius > 0 ? frame.bottomRightRadius + 1 : 0
        color: Theme.alpha(Theme.scrim, 0.22)
        opacity: root.morphOpen ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
    }

    // Concave edge-blend wings following frame in Capsule mode (eliminates 90-degree corners at screen edge)
    ConcaveFillet {
        visible: Prefs.barCapsule && !Prefs.barFull && frame.height > 4
        size: root.flareSize
        depth: Math.min(root.flareSize, Math.round(frame.height))
        mirrored: false
        flipped: Prefs.barBottom
        x: frame.x - size
        y: Prefs.barBottom ? (frame.y + frame.height - depth) : frame.y
        fillColor: frame.color
        strokeColor: frame.border.color
        z: 2
    }

    ConcaveFillet {
        visible: Prefs.barCapsule && !Prefs.barFull && frame.height > 4
        size: root.flareSize
        depth: Math.min(root.flareSize, Math.round(frame.height))
        mirrored: true
        flipped: Prefs.barBottom
        x: frame.x + frame.width
        y: Prefs.barBottom ? (frame.y + frame.height - depth) : frame.y
        fillColor: frame.color
        strokeColor: frame.border.color
        z: 2
    }

    // Morphing Glass surface: expands directly out of the bar pill into the panel
    Rectangle {
        id: frame

        x: root.morphOpen ? root.targetLocalX : root.pillLocalX
        y: Prefs.barBottom ? (root.winH - root.shadowPad - height) : 0
        width: root.morphOpen ? root.panelWidth : root.pillW
        height: root.morphOpen ? root.panelHeight : (Prefs.barFull ? 0 : root.pillH)
        opacity: Prefs.barFull ? (root.morphOpen ? 1.0 : 0.0) : 1.0

        topLeftRadius: root.flushTop ? 0 : root.activeRad
        topRightRadius: root.flushTop ? 0 : root.activeRad
        bottomLeftRadius: root.flushBottom ? 0 : root.activeRad
        bottomRightRadius: root.flushBottom ? 0 : root.activeRad

        color: root.morphOpen ? Theme.bg : (Prefs.barFull ? Theme.bg : Theme.pillBg)
        border.width: 1
        border.color: root.morphOpen ? Theme.pillBorder : (Prefs.barFull ? Theme.border : Theme.pillBorder)
        clip: true
        z: 3

        Behavior on x {
            enabled: root._shown
            NumberAnimation {
                duration: root.morphDuration
                easing.type: Easing.Bezier
                easing.bezierCurve: root.morphCurve
            }
        }

        Behavior on width {
            enabled: root._shown
            NumberAnimation {
                duration: root.morphDuration
                easing.type: Easing.Bezier
                easing.bezierCurve: root.morphCurve
            }
        }

        Behavior on height {
            enabled: root._shown
            NumberAnimation {
                duration: root.morphDuration
                easing.type: Easing.Bezier
                easing.bezierCurve: root.morphCurve
            }
        }

        Behavior on opacity {
            enabled: root._shown && Prefs.barFull
            NumberAnimation {
                duration: root.morphOpen ? 140 : 150
                easing.type: Easing.OutCubic
            }
        }

        Behavior on topLeftRadius {
            enabled: root._shown
            NumberAnimation { duration: root.morphDuration; easing.type: Easing.OutCubic }
        }
        Behavior on topRightRadius {
            enabled: root._shown
            NumberAnimation { duration: root.morphDuration; easing.type: Easing.OutCubic }
        }
        Behavior on bottomLeftRadius {
            enabled: root._shown
            NumberAnimation { duration: root.morphDuration; easing.type: Easing.OutCubic }
        }
        Behavior on bottomRightRadius {
            enabled: root._shown
            NumberAnimation { duration: root.morphDuration; easing.type: Easing.OutCubic }
        }

        Behavior on color {
            ColorAnimation { duration: 200; easing.type: Easing.OutCubic }
        }
        Behavior on border.color {
            ColorAnimation { duration: 200; easing.type: Easing.OutCubic }
        }

        // Seamless edge-fusion mask in Full & Capsule modes (removes harsh double border on bar/screen edge)
        Rectangle {
            visible: (Prefs.barFull || Prefs.barCapsule) && frame.height > 2
            x: 1
            y: Prefs.barBottom ? (frame.height - 2) : 0
            width: Math.max(0, frame.width - 2)
            height: 2
            color: frame.color
            z: 5
        }

        // Subtle inner top specular rim in Islands mode for layered glass depth
        Rectangle {
            visible: Prefs.barIslands && frame.height > 24
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Math.max(12, root.activeRad)
            anchors.rightMargin: Math.max(12, root.activeRad)
            y: 1
            height: 1
            color: Theme.alpha(Theme.text, 0.10)
            z: 5
        }

        // Panel content kept at crisp target size (zero reflow jitter during morph), revealed with Lucid staggered fade
        Item {
            id: body
            width: Math.max(0, root.panelWidth - 28)
            height: Math.max(0, root.panelHeight - 28)
            x: Math.round((frame.width - width) / 2)
            y: Prefs.barBottom ? Math.round(frame.height - height - 14) : 14

            opacity: root.morphOpen ? 1.0 : 0.0
            scale: root.morphOpen ? 1.0 : 0.96
            transformOrigin: Prefs.barBottom ? Item.Bottom : Item.Top
            visible: opacity > 0.01

            Behavior on opacity {
                SequentialAnimation {
                    PauseAnimation {
                        duration: root.morphOpen ? 75 : 0
                    }
                    NumberAnimation {
                        duration: root.morphOpen ? 210 : 110
                        easing.type: Easing.OutCubic
                    }
                }
            }

            Behavior on scale {
                SequentialAnimation {
                    PauseAnimation {
                        duration: root.morphOpen ? 60 : 0
                    }
                    NumberAnimation {
                        duration: root.morphOpen ? 240 : 120
                        easing.type: Easing.Bezier
                        easing.bezierCurve: root.morphOpen ? root.enterCurve : root.exitCurve
                    }
                }
            }
        }
    }
}
