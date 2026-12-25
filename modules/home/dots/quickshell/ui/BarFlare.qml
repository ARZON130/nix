import QtQuick
import ".."

// Dynamic Material 3 Concave BarFlare joining an open PopupSurface seamlessly to the Full bar edge:
// - Left & right GPU ConcaveCorner wings sweeping the popup walls into the straight Full bar seam
//   (supports both top and bottom bar orientations with zero subpixel gap).
// - Uses Material 3 Expressive OutBack micro-expansion (pure NumberAnimation) respecting
//   Prefs.animDurationScale, Prefs.animBounce, and Prefs.animSpeed === "off".
// - Completely inactive (visible: false, zero GPU cost) in Islands/Capsule modes, when closed,
//   in fullscreen, or in Game Mode.
Item {
    id: root

    property bool active: false
    property bool bottomBar: Prefs.barBottom

    property int flareSize: 16
    property int flareDepth: 16

    property int frameX: 0
    property int frameY: 0
    property int frameW: 0
    property int frameH: 0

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
    readonly property int wingW: Math.max(0, Math.round(root.flareSize * root.clampedExpand))
    readonly property int wingD: Math.max(0, Math.min(Math.max(0, root.frameH), Math.round(root.flareDepth * Math.min(1.16, root.clampedExpand))))

    readonly property bool wingsReady: root.wingW > 0 && root.wingD > 1

    visible: (root.active || root.expand > 0.01) && root.surfaceOpacity > 0.02 && root.wingsReady
    opacity: root.surfaceOpacity * Math.max(0.0, Math.min(1.0, root.expand * 1.4))

    ConcaveCorner {
        visible: root.wingsReady
        corner: root.bottomBar ? "bottom-left" : "top-left"
        size: root.wingW
        depth: root.wingD
        x: root.frameX - width
        y: root.bottomBar ? (root.frameY + root.frameH - depth) : root.frameY
        fillColor: root.fillColor
        strokeColor: root.strokeColor
    }

    ConcaveCorner {
        visible: root.wingsReady
        corner: root.bottomBar ? "bottom-right" : "top-right"
        size: root.wingW
        depth: root.wingD
        x: root.frameX + root.frameW
        y: root.bottomBar ? (root.frameY + root.frameH - depth) : root.frameY
        fillColor: root.fillColor
        strokeColor: root.strokeColor
    }
}
