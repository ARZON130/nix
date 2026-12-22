import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import ".."

// Reusable Glass Material 3 popup window with HyprlandFocusGrab click-outside dismissal,
// Escape-to-close, native BackgroundEffect blur, and bar-position-aware anchoring.
PanelWindow {
    id: root

    property bool open: false
    property string align: "right"      // "left" | "center" | "right"
    property int panelWidth: 380
    property int panelHeight: 480
    property int edgeMargin: 12
    property string layerNamespace: "arzon-qs-popup"

    default property alias content: body.data

    signal closeRequested()

    visible: root.open
    color: "transparent"

    WlrLayershell.namespace: root.layerNamespace
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    anchors {
        top: !Prefs.barBottom
        bottom: Prefs.barBottom
        left: root.align === "left"
        right: root.align === "right"
    }

    margins {
        top: Prefs.barBottom ? 0 : (Prefs.barHeight + Prefs.effectiveTopMargin + 8)
        bottom: Prefs.barBottom ? (Prefs.barHeight + Prefs.effectiveTopMargin + 8) : 0
        left: root.align === "left" ? root.edgeMargin : 0
        right: root.align === "right" ? root.edgeMargin : 0
    }

    implicitWidth: root.panelWidth
    implicitHeight: root.panelHeight

    BackgroundEffect.blurRegion: Theme.blurAmount > 0 ? panelBlur : null

    Region {
        id: panelBlur
        x: 0
        y: 0
        width: root.width
        height: root.height
        radius: Theme.radius + 2
    }

    HyprlandFocusGrab {
        active: root.open && root.visible
        windows: [root]
        onCleared: root.closeRequested()
    }

    Shortcut {
        sequence: "Escape"
        enabled: root.open
        onActivated: root.closeRequested()
    }

    Rectangle {
        id: frame
        anchors.fill: parent
        radius: Theme.radius + 2
        color: Theme.bg
        border.width: 1
        border.color: Theme.border
        clip: true

        Item {
            id: body
            anchors.fill: parent
            anchors.margins: 14
        }
    }
}
