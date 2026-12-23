import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."
import "../ui"
import "../services"

// Multi-style top/bottom bar (Islands | Capsule/Notch | Full) per monitor with pill->panel morph anchor reporting
// and live animated RecPill indicator.
PanelWindow {
    id: bar

    property var targetScreen: null
    property bool barVisible: true
    property string activePanel: ""
    property var morphOverlay: null

    signal launcherRequested()
    signal overviewRequested()
    signal clockRequested(var anchor)
    signal mediaRequested(var anchor)
    signal notifRequested(var anchor)
    signal audioRequested(var anchor)
    signal controlRequested(var anchor)
    signal settingsRequested()
    signal powerRequested(var anchor)

    // Compute exact screen-space geometry of a bar pill for seamless pill->panel morphing
    function makeAnchor(pillItem, groupItem) {
        const sw = bar.targetScreen ? Math.round(bar.targetScreen.width) : Math.max(800, Math.round(bar.width));
        if (!pillItem) {
            return {
                screen: bar.targetScreen,
                x: -1,
                width: 0,
                height: Prefs.barHeight,
                screenWidth: sw
            };
        }
        const localX = (groupItem ? groupItem.x : 0) + pillItem.x;
        return {
            screen: bar.targetScreen,
            x: Math.round(Prefs.effectiveSideMargin + localX),
            width: Math.max(28, Math.round(pillItem.width)),
            height: Prefs.barHeight,
            screenWidth: sw
        };
    }

    // Allows IPC / cross-panel triggers in shell.qml to morph directly out of the matching bar pill
    function anchorFor(panelName) {
        if (panelName === "clock")
            return bar.makeAnchor(centerPill, null);
        if (panelName === "media")
            return bar.makeAnchor(mediaPill, rightGroup);
        if (panelName === "notif")
            return bar.makeAnchor(notifPill, rightGroup);
        if (panelName === "audio" || panelName === "control" || panelName === "power")
            return bar.makeAnchor(systemPill, rightGroup);
        return bar.makeAnchor(null, null);
    }

    // True while this bar's pill is the source of the active morphing popup (islands/capsule)
    function isSourcePill(panelNames) {
        if (Prefs.barFull)
            return false;
        const ov = bar.morphOverlay;
        if (!ov || !ov.active)
            return false;
        if (ov.screen && bar.targetScreen && ov.screen !== bar.targetScreen)
            return false;
        return panelNames.indexOf(ov.panel) !== -1;
    }

    // True ONLY when a neighbor pill's real [pillLeft, pillRight] horizontally collides with the open panel [panelLeft, panelRight]
    function isNeighborOverlapped(pillLeft, pillRight, ownPanelNames) {
        if (Prefs.barFull)
            return false;
        const ov = bar.morphOverlay;
        if (!ov || !ov.active || !ov.open)
            return false;
        if (ov.screen && bar.targetScreen && ov.screen !== bar.targetScreen)
            return false;
        if (ownPanelNames && ownPanelNames.indexOf(ov.panel) !== -1)
            return false;
        if (pillRight <= pillLeft)
            return false;
        return (pillRight > ov.left + 2) && (pillLeft < ov.right - 2);
    }

    screen: bar.targetScreen
    visible: bar.barVisible
    color: "transparent"

    WlrLayershell.namespace: "arzon-qs-bar"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    anchors {
        top: !Prefs.barBottom
        bottom: Prefs.barBottom
        left: true
        right: true
    }

    margins {
        top: Prefs.barBottom ? 0 : Prefs.effectiveTopMargin
        bottom: Prefs.barBottom ? Prefs.effectiveTopMargin : 0
        left: Prefs.effectiveSideMargin
        right: Prefs.effectiveSideMargin
    }

    implicitHeight: Prefs.barHeight
    exclusiveZone: bar.visible ? (Prefs.barHeight + Prefs.effectiveTopMargin) : 0

    // Full-bar background strip (only rendered in "full" mode)
    Rectangle {
        visible: Prefs.barFull
        anchors.fill: parent
        color: Theme.bg
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: Prefs.barBottom ? undefined : parent.bottom
            anchors.top: Prefs.barBottom ? parent.top : undefined
            height: 1
            color: Theme.border
        }
    }

    // Left Zone: Launcher + Workspaces + Active Window
    Row {
        id: leftGroup
        anchors.left: parent.left
        anchors.leftMargin: Prefs.barFull ? 10 : (Prefs.barCapsule ? 12 : 0)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Prefs.barFull ? 4 : (Prefs.barCapsule ? 18 : 8)

        Pill {
            id: launcherPill
            horizontalPadding: 11
            interactive: true
            readonly property real screenLeft: Prefs.effectiveSideMargin + leftGroup.x + x
            readonly property real screenRight: screenLeft + width
            opacity: bar.isNeighborOverlapped(screenLeft, screenRight, []) ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
            onClicked: bar.launcherRequested()
            onRightClicked: Prefs.cycleBarStyle()

            Icon {
                text: ""
                size: 16
                color: Theme.accent
            }
        }

        WorkspacesPill {
            id: workspacesPill
            screenName: bar.targetScreen ? bar.targetScreen.name : ""
            readonly property real screenLeft: Prefs.effectiveSideMargin + leftGroup.x + x
            readonly property real screenRight: screenLeft + width
            opacity: bar.isNeighborOverlapped(screenLeft, screenRight, []) ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
            onOverviewRequested: bar.overviewRequested()
        }

        ActiveWindowPill {
            id: activeWinPill
            readonly property real screenLeft: Prefs.effectiveSideMargin + leftGroup.x + x
            readonly property real screenRight: screenLeft + width
            opacity: bar.isNeighborOverlapped(screenLeft, screenRight, []) ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
        }
    }

    // Center Zone: Clock & Date
    ClockPill {
        id: centerPill
        anchors.centerIn: parent
        active: Prefs.barFull && bar.activePanel === "clock"
        readonly property real screenLeft: Prefs.effectiveSideMargin + x
        readonly property real screenRight: screenLeft + width
        property real neighborOpacity: bar.isNeighborOverlapped(screenLeft, screenRight, ["clock"]) ? 0 : 1
        Behavior on neighborOpacity { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
        opacity: bar.isSourcePill(["clock"]) ? 0 : neighborOpacity
        onToggleClock: bar.clockRequested(bar.makeAnchor(centerPill, null))
    }

    // Right Zone: Live Rec indicator + Media + Notifications + Audio/Control/Power
    Row {
        id: rightGroup
        anchors.right: parent.right
        anchors.rightMargin: Prefs.barFull ? 10 : (Prefs.barCapsule ? 12 : 0)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Prefs.barFull ? 4 : (Prefs.barCapsule ? 18 : 8)

        RecPill {
            id: recPill
            readonly property real screenLeft: Prefs.effectiveSideMargin + rightGroup.x + x
            readonly property real screenRight: screenLeft + width
            dimmed: bar.isNeighborOverlapped(screenLeft, screenRight, [])
            onStopRequested: HardwareService.stopRecording()
            onOpenControlRequested: bar.controlRequested(bar.anchorFor("control"))
        }

        MediaPill {
            id: mediaPill
            active: Prefs.barFull && bar.activePanel === "media"
            readonly property real screenLeft: Prefs.effectiveSideMargin + rightGroup.x + x
            readonly property real screenRight: screenLeft + width
            property real neighborOpacity: bar.isNeighborOverlapped(screenLeft, screenRight, ["media"]) ? 0 : 1
            Behavior on neighborOpacity { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
            opacity: bar.isSourcePill(["media"]) ? 0 : neighborOpacity
            onOpenMedia: bar.mediaRequested(bar.makeAnchor(mediaPill, rightGroup))
        }

        NotifPill {
            id: notifPill
            active: Prefs.barFull && bar.activePanel === "notif"
            readonly property real screenLeft: Prefs.effectiveSideMargin + rightGroup.x + x
            readonly property real screenRight: screenLeft + width
            property real neighborOpacity: bar.isNeighborOverlapped(screenLeft, screenRight, ["notif"]) ? 0 : 1
            Behavior on neighborOpacity { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
            opacity: bar.isSourcePill(["notif"]) ? 0 : neighborOpacity
            onOpenNotifs: bar.notifRequested(bar.makeAnchor(notifPill, rightGroup))
        }

        SystemPill {
            id: systemPill
            active: Prefs.barFull && (bar.activePanel === "audio" || bar.activePanel === "control" || bar.activePanel === "power")
            readonly property real screenLeft: Prefs.effectiveSideMargin + rightGroup.x + x
            readonly property real screenRight: screenLeft + width
            property real neighborOpacity: bar.isNeighborOverlapped(screenLeft, screenRight, ["audio", "control", "power"]) ? 0 : 1
            Behavior on neighborOpacity { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
            opacity: bar.isSourcePill(["audio", "control", "power"]) ? 0 : neighborOpacity
            onOpenAudio: bar.audioRequested(bar.makeAnchor(systemPill, rightGroup))
            onOpenControl: bar.controlRequested(bar.makeAnchor(systemPill, rightGroup))
            onOpenSettings: bar.settingsRequested()
            onOpenPower: bar.powerRequested(bar.makeAnchor(systemPill, rightGroup))
        }
    }
}
