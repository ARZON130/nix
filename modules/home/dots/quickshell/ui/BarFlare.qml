import QtQuick
import ".."

// Dynamic Material 3 Concave BarFlare joining an open PopupSurface seamlessly to the active bar/pill:
// - "full" mode: left & right GPU ConcaveCorner wings sweeping the popup walls into the full bar edge.
// - "bridge" mode: glass bridge neck + dual inverted ConcaveCorner curves uniting the active Islands/Capsule
//   bar pill with the popup card (supporting both top and bottom bars with zero subpixel gap).
// - Uses Material 3 Expressive OutBack micro-expansion (pure NumberAnimation) respecting
//   Prefs.animDurationScale, Prefs.animBounce, and Prefs.animSpeed === "off".
// - Completely unrendered (visible: false, zero GPU cost) when closed, in fullscreen, or in Game Mode.
Item {
    id: root

    property string mode: "full"          // "full" | "bridge"
    property bool active: false
    property bool bottomBar: Prefs.barBottom

    property int flareSize: 16
    property int flareDepth: 16
    property int bridgeHeight: 8

    property int frameX: 0
    property int frameY: 0
    property int frameW: 0
    property int frameH: 0

    // Bridge neck geometry in parent window coordinates (used in "bridge" mode)
    property int neckX: 0
    property int neckW: 0

    property color fillColor: Theme.bg
    property color strokeColor: Theme.pillBorder
    property real surfaceOpacity: 1.0

    property real expand: root.active ? 1.0 : 0.0

    Behavior on expand {
        enabled: Prefs.animSpeed !== "off"
        NumberAnimation {
            duration: root.active ? Theme.durSpatialSpring : Theme.animExit
            easing.type: (root.active && Theme.bounceIntensity > 0.001) ? Easing.OutBack : Easing.OutCubic
            easing.overshoot: Theme.overshootSpatial
        }
    }

    readonly property real clampedExpand: Math.max(0.0, Math.min(1.22, root.expand))
    readonly property int fullWingW: Math.max(0, Math.round(root.flareSize * root.clampedExpand))
    readonly property int fullWingD: Math.max(0, Math.min(Math.max(0, root.frameH), Math.round(root.flareDepth * Math.min(1.16, root.clampedExpand))))

    readonly property int curBridgeH: Math.max(0, Math.min(root.bridgeHeight, Math.round(root.bridgeHeight * Math.min(1.0, root.clampedExpand))))
    readonly property int bridgeWingW: Math.max(0, Math.round(root.flareSize * Math.min(1.12, root.clampedExpand)))
    readonly property int bridgeY: root.bottomBar ? (root.frameY + root.frameH) : (root.frameY - root.curBridgeH)

    readonly property bool showFull: root.mode === "full" && root.fullWingW > 0 && root.fullWingD > 1
    readonly property bool showBridge: root.mode === "bridge" && root.curBridgeH > 0 && root.neckW >= 12 && root.bridgeWingW > 0

    visible: (root.active || root.expand > 0.01) && root.surfaceOpacity > 0.02 && (root.showFull || root.showBridge)
    opacity: root.surfaceOpacity * Math.max(0.0, Math.min(1.0, root.expand * 1.4))

    // === MODE A: FULL-BAR FLUSH OUTER CONCAVE WINGS ===
    ConcaveCorner {
        visible: root.showFull
        corner: root.bottomBar ? "bottom-left" : "top-left"
        size: root.fullWingW
        depth: root.fullWingD
        x: root.frameX - width
        y: root.bottomBar ? (root.frameY + root.frameH - depth) : root.frameY
        fillColor: root.fillColor
        strokeColor: root.strokeColor
    }

    ConcaveCorner {
        visible: root.showFull
        corner: root.bottomBar ? "bottom-right" : "top-right"
        size: root.fullWingW
        depth: root.fullWingD
        x: root.frameX + root.frameW
        y: root.bottomBar ? (root.frameY + root.frameH - depth) : root.frameY
        fillColor: root.fillColor
        strokeColor: root.strokeColor
    }

    // === MODE B: ISLANDS / CAPSULE PILL-TO-CARD CONCAVE BRIDGE ===
    Rectangle {
        visible: root.showBridge
        x: root.neckX
        y: root.bridgeY
        width: root.neckW
        height: root.curBridgeH
        color: root.fillColor
    }

    ConcaveCorner {
        visible: root.showBridge
        corner: root.bottomBar ? "top-left" : "bottom-left"
        size: root.bridgeWingW
        depth: root.curBridgeH
        flushEndY: true
        x: root.neckX - width
        y: root.bridgeY
        fillColor: root.fillColor
        strokeColor: root.strokeColor
    }

    ConcaveCorner {
        visible: root.showBridge
        corner: root.bottomBar ? "top-right" : "bottom-right"
        size: root.bridgeWingW
        depth: root.curBridgeH
        flushEndY: true
        x: root.neckX + root.neckW
        y: root.bridgeY
        fillColor: root.fillColor
        strokeColor: root.strokeColor
    }
}
