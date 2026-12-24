import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import ".."
import "../services"

// Reusable Material 3 Glass popup window with expressive 180Hz Pill-to-Panel Morph:
// - Anchors visually right below/above the triggering bar pill (Clock, Media, Notif, Tray, Privacy, Control/Audio/Power)
//   without hiding or covering any bar pills.
// - Expands from the pill's exact width/capsule shape into the full rounded panel using 180Hz
//   SpatialSpring physics (Easing.OutBack), with dynamic GPU BarFlare concave junctions (Full bar flush wings
//   or Islands/Capsule pill-to-card concave bridge when Prefs.barPopupJoin is enabled),
//   static Wayland surface headroom (zero resize jitter/binding loops), and HyprlandFocusGrab dismissal.
PanelWindow {
    id: root

    property bool open: false
    property string align: "right"      // "left" | "center" | "right"
    property int panelWidth: 380
    property int panelHeight: 480
    property int edgeMargin: 12
    property string layerNamespace: "arzon-qs-popup"

    // Pill anchor geometry passed from BarWindow -> ShellBody
    property var targetScreen: null
    property int anchorX: -1
    property int anchorWidth: 0
    property int anchorHeight: 0
    property int screenWidth: 1920

    readonly property bool morphVisible: root._shown

    default property alias content: body.data

    signal closeRequested()

    // Internal 2-phase lifecycle: mount at collapsed pill state -> next frame expand -> collapse -> hide
    property bool _shown: false
    property bool morphOpen: false
    property bool _closing: false
    // Normalized progress (0..1) synchronizing body fade/scale without feeding back into geometry
    readonly property real openProgress: Math.max(0.0, Math.min(1.0, root.panelHeight > 0 ? (frame.height / root.panelHeight) : (root.morphOpen ? 1.0 : 0.0)))

    readonly property int exitDuration: Theme.animExit
    readonly property string screenName: root.targetScreen
        ? String(root.targetScreen.name || "")
        : (root.screen ? String(root.screen.name || "") : "")

    // Zero-cost gaming/fullscreen gate for BarFlare rendering
    readonly property bool flarePermitted: root._shown
        && !HardwareService.gameMode
        && !HyprService.fullscreenOnScreen(root.screenName)

    // Concave join mode:
    // - Full bar + barPopupJoin: flush outer BarFlare wings directly along bar seam
    // - Islands/Capsule + barPopupJoin: seamless pill-to-card glass bridge + dual concave flares
    // - barPopupJoin === false: clean detached floating card (or classic flush Full bar without wings)
    readonly property bool useFullFlush: Prefs.barFull && Prefs.barPopupJoin
    readonly property bool usePillBridge: !Prefs.barFull && Prefs.barPopupJoin
    readonly property bool flushToBar: root.useFullFlush
    readonly property int bridgeGap: root.usePillBridge ? 8 : 0
    readonly property int barGap: (root.useFullFlush || root.usePillBridge) ? 0 : 5
    readonly property int flareSize: root.useFullFlush ? 16 : (root.usePillBridge ? 12 : 0)
    readonly property int shadowPad: 12
    // Extra headroom so high-bounce OutBack overshoot never clips or resizes the Wayland surface
    readonly property int overshootPad: 44
    readonly property int sideExtra: Math.max(root.flareSize, root.shadowPad) + 24

    // Screen & pill geometry calculations
    readonly property int sw: (root.targetScreen && root.targetScreen.width > 0)
        ? Math.round(root.targetScreen.width)
        : (root.screen && root.screen.width > 0 ? Math.round(root.screen.width) : Math.max(800, root.screenWidth))
    readonly property int sidePad: Prefs.barFull ? 10 : Math.max(root.edgeMargin, Prefs.effectiveSideMargin)
    readonly property bool hasAnchor: root.anchorX >= 0 && root.anchorWidth > 0

    readonly property int pillW: root.hasAnchor
        ? Math.max(44, Math.min(root.panelWidth, root.anchorWidth))
        : Math.min(root.panelWidth, root.align === "center" ? 164 : 140)
    readonly property int pillH: root.flushToBar
        ? 0
        : Math.max(24, Math.min(34, root.anchorHeight > 0 ? root.anchorHeight : Prefs.barHeight))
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

    // Surface bounds padded statically for shadows, concave wings & spring overshoot
    readonly property int rawMinX: Math.min(root.pillX, root.targetX)
    readonly property int rawMaxX: Math.max(root.pillX + root.pillW, root.targetX + root.panelWidth)
    readonly property int winX: Math.max(0, root.rawMinX - root.sideExtra)
    readonly property int winRight: Math.min(root.sw, root.rawMaxX + root.sideExtra)
    readonly property int winW: Math.max(root.panelWidth + root.shadowPad * 2, root.winRight - root.winX)
    readonly property int winH: root.panelHeight + root.bridgeGap + root.shadowPad + root.overshootPad

    readonly property int pillLocalX: root.pillX - root.winX
    readonly property int targetLocalX: root.targetX - root.winX

    // Corner radii: starts as a true rounded capsule pill (pillH/2) and morphs into a soft card
    readonly property int expandedRad: Theme.radius + 6
    readonly property int collapsedRad: root.flushToBar ? Theme.radius : Math.round(root.pillH / 2)
    readonly property int activeRad: root.morphOpen ? root.expandedRad : root.collapsedRad
    readonly property bool flushTop: root.flushToBar && !Prefs.barBottom
    readonly property bool flushBottom: root.flushToBar && Prefs.barBottom

    // Compute normalized horizontal pivot matching the triggering pill's center inside frame
    readonly property real pillOriginX: {
        const pillMid = root.pillLocalX + root.pillW / 2;
        return Math.max(12, Math.min(frame.width - 12, pillMid - frame.x));
    }

    // Clamped bridge neck bounds inside frame's flat bar-facing edge (strict int; never clips rounded corners)
    readonly property int bridgeMargin: root.activeRad + root.flareSize + 2
    readonly property int bridgeMaxNeckW: Math.max(0, Math.round(frame.width) - root.bridgeMargin * 2)
    readonly property int bridgeNeckW: root.bridgeMaxNeckW >= 24
        ? Math.max(24, Math.min(root.bridgeMaxNeckW, Math.round(root.pillW * 0.72)))
        : 0
    readonly property int bridgeNeckLocalX: root.bridgeNeckW > 0
        ? Math.max(root.bridgeMargin, Math.min(Math.round(frame.width) - root.bridgeMargin - root.bridgeNeckW, Math.round(root.pillOriginX - root.bridgeNeckW / 2)))
        : 0
    readonly property bool bridgeReady: root.usePillBridge
        && root.flarePermitted
        && root.bridgeNeckW >= 24
        && frame.height >= 28

    function _syncOpenLifecycle() {
        if (root.open) {
            closeHideTimer.stop();
            root._closing = false;
            if (Prefs.animSpeed === "off") {
                openMorphTimer.stop();
                root._shown = true;
                root.morphOpen = true;
            } else if (!root._shown) {
                // Mount collapsed at exact pill shape first, then trigger spring expansion next tick
                root.morphOpen = false;
                root._shown = true;
                Qt.callLater(function() {
                    if (root.open && root._shown)
                        openMorphTimer.restart();
                });
            } else {
                openMorphTimer.stop();
                root.morphOpen = true;
            }
        } else {
            openMorphTimer.stop();
            if (root._shown) {
                if (Prefs.animSpeed === "off") {
                    closeHideTimer.stop();
                    root.morphOpen = false;
                    root._shown = false;
                    root._closing = false;
                } else {
                    root._closing = true;
                    root.morphOpen = false;
                    closeHideTimer.interval = Math.max(25, root.exitDuration + 35);
                    closeHideTimer.restart();
                }
            } else {
                root.morphOpen = false;
                root._closing = false;
            }
        }
    }

    Component.onCompleted: {
        if (root.open)
            root._syncOpenLifecycle();
    }

    onOpenChanged: root._syncOpenLifecycle()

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
        interval: Math.max(25, root.exitDuration + 35)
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
        top: Prefs.barBottom ? 0 : (Prefs.effectiveTopMargin + Prefs.barHeight + root.barGap)
        bottom: Prefs.barBottom ? (Prefs.effectiveTopMargin + Prefs.barHeight + root.barGap) : 0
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

    // Soft two-tier elevation shadow tracking the morphing pill/card (never behind Full-mode ConcaveCorners)
    Rectangle {
        visible: frame.height > 12 && frame.opacity > 0.05
        x: frame.x - 4
        y: frame.y + (root.flushTop ? frame.flushFlareDepth : (Prefs.barBottom ? -4 : 4))
        width: frame.width + 8
        height: Math.max(0, frame.height + 4 - (root.flushToBar ? frame.flushFlareDepth : 0))
        topLeftRadius: frame.topLeftRadius > 0 ? frame.topLeftRadius + 4 : 0
        topRightRadius: frame.topRightRadius > 0 ? frame.topRightRadius + 4 : 0
        bottomLeftRadius: frame.bottomLeftRadius > 0 ? frame.bottomLeftRadius + 4 : 0
        bottomRightRadius: frame.bottomRightRadius > 0 ? frame.bottomRightRadius + 4 : 0
        color: Theme.alpha(Theme.scrim, 0.14)
        opacity: root.morphOpen ? 1.0 : 0.0
        scale: frame.scale
        transformOrigin: Prefs.barBottom ? Item.Bottom : Item.Top
        z: 1
        Behavior on opacity { Anim { type: Anim.FastEffects } }
    }

    Rectangle {
        visible: frame.height > 12 && frame.opacity > 0.05
        x: frame.x - 1
        y: frame.y + (root.flushTop ? frame.flushFlareDepth : (Prefs.barBottom ? -2 : 2))
        width: frame.width + 2
        height: Math.max(0, frame.height + 2 - (root.flushToBar ? frame.flushFlareDepth : 0))
        topLeftRadius: frame.topLeftRadius > 0 ? frame.topLeftRadius + 1 : 0
        topRightRadius: frame.topRightRadius > 0 ? frame.topRightRadius + 1 : 0
        bottomLeftRadius: frame.bottomLeftRadius > 0 ? frame.bottomLeftRadius + 1 : 0
        bottomRightRadius: frame.bottomRightRadius > 0 ? frame.bottomRightRadius + 1 : 0
        color: Theme.alpha(Theme.scrim, 0.22)
        opacity: root.morphOpen ? 1.0 : 0.0
        scale: frame.scale
        transformOrigin: Prefs.barBottom ? Item.Bottom : Item.Top
        z: 1
        Behavior on opacity { Anim { type: Anim.FastEffects } }
    }

    // Dynamic GPU BarFlare concave join (Full bar flush wings OR Islands/Capsule pill-to-card bridge)
    BarFlare {
        id: barFlare
        z: 3
        mode: root.useFullFlush ? "full" : "bridge"
        active: root.flarePermitted && root.morphOpen && (root.useFullFlush || root.bridgeReady)
        bottomBar: Prefs.barBottom
        flareSize: root.flareSize
        flareDepth: root.useFullFlush ? frame.flushFlareDepth : root.bridgeGap
        bridgeHeight: root.bridgeGap
        frameX: Math.round(frame.x)
        frameY: Math.round(frame.y)
        frameW: Math.round(frame.width)
        frameH: Math.round(frame.height)
        neckX: Math.round(frame.x) + root.bridgeNeckLocalX
        neckW: root.bridgeNeckW
        fillColor: frame.color
        strokeColor: frame.borderCol
        surfaceOpacity: frame.opacity
    }

    // Morphing Pill-to-Panel Glass Surface
    Rectangle {
        id: frame

        readonly property color borderCol: Theme.pillBorder
        readonly property int flushFlareDepth: Math.min(root.flareSize, Math.max(0, Math.round(frame.height)))
        readonly property bool customVectorBorder: root.flushToBar || (root.bridgeReady && barFlare.visible)

        x: root.morphOpen ? root.targetLocalX : root.pillLocalX
        y: Prefs.barBottom
            ? (root.winH - height - root.bridgeGap + (root.morphOpen ? 0 : (root.flushToBar ? 0 : 6)))
            : (root.bridgeGap + (root.morphOpen ? 0 : (root.flushToBar ? 0 : -6)))
        width: root.morphOpen ? root.panelWidth : root.pillW
        height: root.morphOpen ? root.panelHeight : root.pillH
        opacity: root.morphOpen ? 1.0 : 0.0
        scale: root.morphOpen ? 1.0 : 0.92
        transformOrigin: Prefs.barBottom ? Item.Bottom : Item.Top

        topLeftRadius: root.flushTop ? 0 : root.activeRad
        topRightRadius: root.flushTop ? 0 : root.activeRad
        bottomLeftRadius: root.flushBottom ? 0 : root.activeRad
        bottomRightRadius: root.flushBottom ? 0 : root.activeRad

        color: Theme.bg
        border.width: frame.customVectorBorder ? 0 : 1
        border.color: frame.borderCol
        clip: true
        z: 3

        Behavior on x {
            enabled: root._shown
            Anim { type: root.morphOpen ? Anim.SpatialSpring : Anim.FastEffects; duration: root.morphOpen ? Theme.durSpatialSpring : root.exitDuration }
        }
        Behavior on y {
            enabled: root._shown
            Anim { type: root.morphOpen ? Anim.SpatialSpring : Anim.FastEffects; duration: root.morphOpen ? Theme.durSpatialSpring : root.exitDuration }
        }
        Behavior on width {
            enabled: root._shown
            Anim { type: root.morphOpen ? Anim.SpatialSpring : Anim.FastEffects; duration: root.morphOpen ? Theme.durSpatialSpring : root.exitDuration }
        }
        Behavior on height {
            enabled: root._shown
            Anim { type: root.morphOpen ? Anim.SpatialSpring : Anim.FastEffects; duration: root.morphOpen ? Theme.durSpatialSpring : root.exitDuration }
        }
        Behavior on scale {
            enabled: root._shown
            Anim { type: root.morphOpen ? Anim.PopIn : Anim.FastEffects; duration: root.morphOpen ? Theme.durPopIn : root.exitDuration }
        }
        Behavior on opacity {
            enabled: root._shown
            Anim { type: Anim.FastEffects; duration: root.morphOpen ? Theme.durFastEffects : root.exitDuration }
        }

        Behavior on topLeftRadius {
            enabled: root._shown
            Anim { type: root.morphOpen ? Anim.SpatialSpring : Anim.FastEffects; duration: root.morphOpen ? Theme.durSpatialSpring : root.exitDuration }
        }
        Behavior on topRightRadius {
            enabled: root._shown
            Anim { type: root.morphOpen ? Anim.SpatialSpring : Anim.FastEffects; duration: root.morphOpen ? Theme.durSpatialSpring : root.exitDuration }
        }
        Behavior on bottomLeftRadius {
            enabled: root._shown
            Anim { type: root.morphOpen ? Anim.SpatialSpring : Anim.FastEffects; duration: root.morphOpen ? Theme.durSpatialSpring : root.exitDuration }
        }
        Behavior on bottomRightRadius {
            enabled: root._shown
            Anim { type: root.morphOpen ? Anim.SpatialSpring : Anim.FastEffects; duration: root.morphOpen ? Theme.durSpatialSpring : root.exitDuration }
        }

        // Seamless open vector perimeter eliminating duplicate seam lines at BarFlare junctions
        Shape {
            id: flushBorder
            anchors.fill: parent
            visible: frame.customVectorBorder && frame.width > 4 && frame.height > 4
            antialiasing: true
            preferredRendererType: Shape.CurveRenderer
            z: 6

            readonly property real w: frame.width
            readonly property real h: frame.height
            readonly property real r: Math.max(0, Math.min(root.activeRad, w / 2 - 1, Math.max(0, h - (root.flushToBar ? frame.flushFlareDepth : root.activeRad) - 1)))
            readonly property real fd: root.useFullFlush ? barFlare.fullWingD : frame.flushFlareDepth
            readonly property bool bridgeTop: root.bridgeReady && !Prefs.barBottom && barFlare.visible
            readonly property bool bridgeBot: root.bridgeReady && Prefs.barBottom && barFlare.visible
            readonly property real gapL: Math.max(flushBorder.r, root.bridgeNeckLocalX - barFlare.bridgeWingW)
            readonly property real gapR: Math.min(flushBorder.w - flushBorder.r, root.bridgeNeckLocalX + root.bridgeNeckW + barFlare.bridgeWingW)

            // 1) Full-mode Top-bar dropdown: U-shaped border starting below left wing -> right wing
            ShapePath {
                fillColor: "transparent"
                strokeColor: root.flushTop ? frame.borderCol : "transparent"
                strokeWidth: root.flushTop ? 1 : -1
                capStyle: ShapePath.FlatCap

                startX: 0.5
                startY: flushBorder.fd
                PathLine { x: 0.5; y: Math.max(flushBorder.fd, flushBorder.h - flushBorder.r) }
                PathArc {
                    x: flushBorder.r
                    y: flushBorder.h - 0.5
                    radiusX: Math.max(0.5, flushBorder.r - 0.5)
                    radiusY: Math.max(0.5, flushBorder.r - 0.5)
                    direction: PathArc.Counterclockwise
                }
                PathLine { x: Math.max(flushBorder.r, flushBorder.w - flushBorder.r); y: flushBorder.h - 0.5 }
                PathArc {
                    x: flushBorder.w - 0.5
                    y: Math.max(flushBorder.fd, flushBorder.h - flushBorder.r)
                    radiusX: Math.max(0.5, flushBorder.r - 0.5)
                    radiusY: Math.max(0.5, flushBorder.r - 0.5)
                    direction: PathArc.Counterclockwise
                }
                PathLine { x: flushBorder.w - 0.5; y: flushBorder.fd }
            }

            // 2) Full-mode Bottom-bar dropup: inverted U-shaped border starting above left wing -> right wing
            ShapePath {
                fillColor: "transparent"
                strokeColor: root.flushBottom ? frame.borderCol : "transparent"
                strokeWidth: root.flushBottom ? 1 : -1
                capStyle: ShapePath.FlatCap

                startX: 0.5
                startY: Math.max(0, flushBorder.h - flushBorder.fd)
                PathLine { x: 0.5; y: flushBorder.r }
                PathArc {
                    x: flushBorder.r
                    y: 0.5
                    radiusX: Math.max(0.5, flushBorder.r - 0.5)
                    radiusY: Math.max(0.5, flushBorder.r - 0.5)
                    direction: PathArc.Clockwise
                }
                PathLine { x: Math.max(flushBorder.r, flushBorder.w - flushBorder.r); y: 0.5 }
                PathArc {
                    x: flushBorder.w - 0.5
                    y: flushBorder.r
                    radiusX: Math.max(0.5, flushBorder.r - 0.5)
                    radiusY: Math.max(0.5, flushBorder.r - 0.5)
                    direction: PathArc.Clockwise
                }
                PathLine { x: flushBorder.w - 0.5; y: Math.max(0, flushBorder.h - flushBorder.fd) }
            }

            // 3) Islands/Capsule Top-bar bridge: full rounded border with exact open gap across [gapL .. gapR] on top edge
            ShapePath {
                fillColor: "transparent"
                strokeColor: flushBorder.bridgeTop ? frame.borderCol : "transparent"
                strokeWidth: flushBorder.bridgeTop ? 1 : -1
                capStyle: ShapePath.FlatCap

                startX: flushBorder.gapR
                startY: 0.5
                PathLine { x: Math.max(flushBorder.gapR, flushBorder.w - flushBorder.r); y: 0.5 }
                PathArc {
                    x: flushBorder.w - 0.5
                    y: flushBorder.r
                    radiusX: Math.max(0.5, flushBorder.r - 0.5)
                    radiusY: Math.max(0.5, flushBorder.r - 0.5)
                    direction: PathArc.Clockwise
                }
                PathLine { x: flushBorder.w - 0.5; y: Math.max(flushBorder.r, flushBorder.h - flushBorder.r) }
                PathArc {
                    x: Math.max(flushBorder.r, flushBorder.w - flushBorder.r)
                    y: flushBorder.h - 0.5
                    radiusX: Math.max(0.5, flushBorder.r - 0.5)
                    radiusY: Math.max(0.5, flushBorder.r - 0.5)
                    direction: PathArc.Clockwise
                }
                PathLine { x: flushBorder.r; y: flushBorder.h - 0.5 }
                PathArc {
                    x: 0.5
                    y: Math.max(flushBorder.r, flushBorder.h - flushBorder.r)
                    radiusX: Math.max(0.5, flushBorder.r - 0.5)
                    radiusY: Math.max(0.5, flushBorder.r - 0.5)
                    direction: PathArc.Clockwise
                }
                PathLine { x: 0.5; y: flushBorder.r }
                PathArc {
                    x: flushBorder.r
                    y: 0.5
                    radiusX: Math.max(0.5, flushBorder.r - 0.5)
                    radiusY: Math.max(0.5, flushBorder.r - 0.5)
                    direction: PathArc.Clockwise
                }
                PathLine { x: flushBorder.gapL; y: 0.5 }
            }

            // 4) Islands/Capsule Bottom-bar bridge: full rounded border with exact open gap across [gapL .. gapR] on bottom edge
            ShapePath {
                fillColor: "transparent"
                strokeColor: flushBorder.bridgeBot ? frame.borderCol : "transparent"
                strokeWidth: flushBorder.bridgeBot ? 1 : -1
                capStyle: ShapePath.FlatCap

                startX: flushBorder.gapL
                startY: flushBorder.h - 0.5
                PathLine { x: flushBorder.r; y: flushBorder.h - 0.5 }
                PathArc {
                    x: 0.5
                    y: Math.max(flushBorder.r, flushBorder.h - flushBorder.r)
                    radiusX: Math.max(0.5, flushBorder.r - 0.5)
                    radiusY: Math.max(0.5, flushBorder.r - 0.5)
                    direction: PathArc.Clockwise
                }
                PathLine { x: 0.5; y: flushBorder.r }
                PathArc {
                    x: flushBorder.r
                    y: 0.5
                    radiusX: Math.max(0.5, flushBorder.r - 0.5)
                    radiusY: Math.max(0.5, flushBorder.r - 0.5)
                    direction: PathArc.Clockwise
                }
                PathLine { x: Math.max(flushBorder.r, flushBorder.w - flushBorder.r); y: 0.5 }
                PathArc {
                    x: flushBorder.w - 0.5
                    y: flushBorder.r
                    radiusX: Math.max(0.5, flushBorder.r - 0.5)
                    radiusY: Math.max(0.5, flushBorder.r - 0.5)
                    direction: PathArc.Clockwise
                }
                PathLine { x: flushBorder.w - 0.5; y: Math.max(flushBorder.r, flushBorder.h - flushBorder.r) }
                PathArc {
                    x: Math.max(flushBorder.r, flushBorder.w - flushBorder.r)
                    y: flushBorder.h - 0.5
                    radiusX: Math.max(0.5, flushBorder.r - 0.5)
                    radiusY: Math.max(0.5, flushBorder.r - 0.5)
                    direction: PathArc.Clockwise
                }
                PathLine { x: flushBorder.gapR; y: flushBorder.h - 0.5 }
            }
        }

        // Subtle pill-aligned top accent shimmer in detached floating modes reinforcing pill connection
        Rectangle {
            visible: !frame.customVectorBorder && frame.height > 24
            x: Math.max(14, Math.min(frame.width - width - 14, Math.round(root.pillOriginX - width / 2)))
            y: Prefs.barBottom ? (frame.height - 2) : 1
            width: Math.max(36, Math.min(frame.width - 28, Math.round(root.pillW * 0.52)))
            height: 1
            radius: 1
            color: Theme.alpha(Theme.accent, 0.32)
            z: 5
        }

        // Subtle inner top specular rim in detached floating modes for layered glass depth
        Rectangle {
            visible: !frame.customVectorBorder && frame.height > 24
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Math.max(12, root.activeRad)
            anchors.rightMargin: Math.max(12, root.activeRad)
            y: 1
            height: 1
            color: Theme.alpha(Theme.text, 0.08)
            z: 4
        }

        // Panel content kept at crisp target size (zero reflow jitter during morph),
        // opacity & subtle scale synchronized cleanly to live frame openProgress.
        Item {
            id: body
            width: Math.max(0, root.panelWidth - 28)
            height: Math.max(0, root.panelHeight - 28)
            x: Math.round((frame.width - width) / 2)
            y: Prefs.barBottom ? Math.round(frame.height - height - 14) : 14

            opacity: root._shown ? Math.max(0.0, Math.min(1.0, (root.openProgress - 0.14) / 0.56)) : 0.0
            scale: 0.96 + 0.04 * root.openProgress
            transformOrigin: Prefs.barBottom ? Item.Bottom : Item.Top
            visible: opacity > 0.01
        }
    }
}
