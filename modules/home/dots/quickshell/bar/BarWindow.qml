import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."
import "../ui"
import "../services"

// Multi-style top/bottom bar (Islands | Capsule | Full) per monitor.
// All bar pills stay visible at all times when popups open below the bar; the active pill highlights cleanly.
PanelWindow {
    id: bar

    property var targetScreen: null
    property bool barVisible: true
    property string activePanel: ""
    property int pinCount: 0
    property bool pinTracing: false
    property bool pinsHidden: false

    // Auto-hide state ("off" | "smart" | "always"). In default "off" mode, exclusiveZone
    // and bar geometry remain 100% identical to the classic always-visible bar.
    readonly property bool autoHideEnabled: Prefs.barAutoHideMode === "smart" || Prefs.barAutoHideMode === "always"
    readonly property string screenName: bar.targetScreen ? bar.targetScreen.name : ""
    readonly property int myWorkspaceId: HyprService.workspaceOnScreen(bar.screenName)
    readonly property bool workspaceHasWindows: HyprService.clientsOnWorkspace(bar.myWorkspaceId).length > 0
    // True fullscreen on this monitor drops bar input completely (unless a shell popup is explicitly open)
    readonly property bool underFullscreen: HyprService.fullscreenOnScreen(bar.screenName) && bar.activePanel === ""
    property bool hoverReveal: false
    readonly property bool barAutoHidden: {
        if (!bar.autoHideEnabled)
            return false;
        if (bar.activePanel !== "" || bar.hoverReveal || revealHoldTimer.running)
            return false;
        if (Prefs.barAutoHideMode === "always")
            return true;
        return bar.workspaceHasWindows;
    }

    Timer {
        id: revealHoldTimer
        interval: 380
        repeat: false
    }

    signal launcherRequested()
    signal overviewRequested()
    signal clockRequested(var anchor)
    signal chronoTabRequested(string tabId, var anchor)
    signal mediaRequested(var anchor)
    signal privacyRequested(var anchor)
    signal trayMenuRequested(var trayItem, string itemName, string itemIcon, var anchor)
    signal notifRequested(var anchor)
    signal audioRequested(var anchor)
    signal controlRequested(var anchor)
    signal settingsRequested()
    signal powerRequested(var anchor)
    signal pinToggleTracingRequested()
    signal pinToggleHideRequested()
    signal pinCloseAllRequested()

    // Compute exact screen-space geometry of a bar pill for aligned popup opening below the bar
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

    function makeAnchorForItem(item) {
        if (!item)
            return bar.makeAnchor(null, null);
        const sw = bar.targetScreen ? Math.round(bar.targetScreen.width) : Math.max(800, Math.round(bar.width));
        const pt = item.mapToItem(barStage, 0, 0);
        return {
            screen: bar.targetScreen,
            x: Math.round(Prefs.effectiveSideMargin + pt.x),
            width: Math.max(24, Math.round(item.width)),
            height: Prefs.barHeight,
            screenWidth: sw
        };
    }

    // Allows IPC / cross-panel triggers in shell.qml to anchor directly under the matching bar pill
    function anchorFor(panelName) {
        if (panelName === "clock")
            return bar.makeAnchor(centerPill, null);
        if (panelName === "media")
            return bar.makeAnchor(mediaPill, rightGroup);
        if (panelName === "privacy")
            return bar.makeAnchor(privacyPill, rightGroup);
        if (panelName === "tray")
            return bar.makeAnchor(trayPill, rightGroup);
        if (panelName === "notif")
            return bar.makeAnchor(notifPill, rightGroup);
        if (panelName === "audio" || panelName === "control" || panelName === "power")
            return bar.makeAnchor(systemPill, rightGroup);
        return bar.makeAnchor(null, null);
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
    exclusiveZone: {
        if (!bar.visible)
            return 0;
        if (Prefs.barAutoHideMode === "always")
            return 0;
        if (Prefs.barAutoHideMode === "smart" && bar.workspaceHasWindows)
            return 0;
        return Prefs.barHeight + Prefs.effectiveTopMargin;
    }

    // Under true fullscreen (e.g. 180Hz games), apply an empty Region so the bar layer never steals
    // top-edge clicks or hover even when barAutoHideMode is "off". Otherwise use normal/auto-hide mask.
    Region {
        id: noInputRegion
    }

    Region {
        id: normalInputRegion
        x: 0
        y: bar.barAutoHidden ? (Prefs.barBottom ? Math.max(0, bar.height - 4) : 0) : 0
        width: bar.width
        height: bar.barAutoHidden ? 4 : bar.height
    }

    mask: bar.underFullscreen ? noInputRegion : normalInputRegion

    // Thin edge trigger & hover tracker active ONLY when auto-hide is enabled and not under fullscreen
    HoverHandler {
        enabled: bar.autoHideEnabled && !bar.underFullscreen
        onHoveredChanged: {
            bar.hoverReveal = hovered;
            if (!hovered)
                revealHoldTimer.restart();
            else
                revealHoldTimer.stop();
        }
    }

    // Animated bar container (slides smoothly out of edge in Smart/Always auto-hide; static y: 0 when Off)
    Item {
        id: barStage
        x: 0
        y: bar.barAutoHidden ? (Prefs.barBottom ? (Prefs.barHeight + Prefs.effectiveTopMargin + 10) : -(Prefs.barHeight + Prefs.effectiveTopMargin + 10)) : 0
        width: parent.width
        height: parent.height
        opacity: bar.barAutoHidden ? 0.0 : 1.0

        Behavior on y {
            enabled: bar.autoHideEnabled
            Anim { type: bar.barAutoHidden ? Anim.FastEffects : Anim.Emphasized }
        }
        Behavior on opacity {
            enabled: bar.autoHideEnabled
            Anim { type: Anim.FastEffects }
        }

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
            horizontalPadding: 0
            interactive: true
            onClicked: bar.launcherRequested()
            onRightClicked: Prefs.cycleBarStyle()

            readonly property bool useCustomImg: Prefs.barLogoMode === "image" && Prefs.barLogoImagePath !== ""

            // Symmetric square container matching Prefs.barHeight so Islands, Capsule and Full
            // always form a true circular/symmetric pill with both glyph and image dead-center.
            Item {
                id: launcherInner
                readonly property int boxSize: Prefs.barHeight
                readonly property int imgSize: Math.max(16, Math.round(Prefs.barHeight * 0.56))
                readonly property int glyphPx: Math.max(13, Math.round(Prefs.barHeight * 0.44))
                width: boxSize
                height: boxSize

                RoundedArt {
                    id: customLogoArt
                    anchors.centerIn: parent
                    visible: launcherPill.useCustomImg
                    opacity: customLogoArt.ready ? 1.0 : 0.0
                    width: launcherInner.imgSize
                    height: launcherInner.imgSize
                    radius: Math.max(4, Math.round(launcherInner.imgSize * 0.30))
                    borderWidth: 0
                    color: "transparent"
                    maxSourceWidth: 64
                    maxSourceHeight: 64
                    source: launcherPill.useCustomImg ? ("file://" + Prefs.barLogoImagePath) : ""
                }

                Text {
                    anchors.centerIn: parent
                    width: parent.width
                    height: parent.height
                    visible: !launcherPill.useCustomImg || !customLogoArt.ready
                    text: Prefs.barLogoIcon || ""
                    font.family: Theme.iconFont
                    font.pixelSize: launcherInner.glyphPx
                    color: Theme.accent
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    lineHeightMode: Text.FixedHeight
                    lineHeight: launcherInner.glyphPx
                    renderType: Text.QtRendering
                }
            }
        }

        WorkspacesPill {
            id: workspacesPill
            screenName: bar.targetScreen ? bar.targetScreen.name : ""
            onOverviewRequested: bar.overviewRequested()
        }

        ActiveWindowPill {
            id: activeWinPill
            visible: Prefs.showBarActiveWindow
        }
    }

    // Center Zone: RecPill immediately to the left of ClockPill (0px when idle -> clock stays dead-center)
    ClockPill {
        id: centerPill
        anchors.centerIn: parent
        active: bar.activePanel === "clock"
        onToggleClock: bar.clockRequested(bar.makeAnchor(centerPill, null))
    }

    RecPill {
        id: recPill
        anchors.verticalCenter: parent.verticalCenter
        anchors.right: centerPill.left
        anchors.rightMargin: recPill.active ? (Prefs.barCapsule ? 16 : 8) : 0
        onStopRequested: HardwareService.stopRecording()
        onOpenControlRequested: bar.controlRequested(bar.anchorFor("control"))

        Behavior on anchors.rightMargin {
            Anim { type: Anim.FastSpatial }
        }
    }

    ChronoPill {
        id: chronoPill
        anchors.verticalCenter: parent.verticalCenter
        anchors.left: centerPill.right
        anchors.leftMargin: chronoPill.active ? (Prefs.barCapsule ? 16 : 8) : 0
        onOpenChronoTab: (tabId) => bar.chronoTabRequested(tabId, bar.makeAnchor(centerPill, null))

        Behavior on anchors.leftMargin {
            Anim { type: Anim.FastSpatial }
        }
    }

    // Right Zone: Media + Privacy + System Tray + Notifications + Audio/Control/Power
    Row {
        id: rightGroup
        anchors.right: parent.right
        anchors.rightMargin: Prefs.barFull ? 10 : (Prefs.barCapsule ? 12 : 0)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Prefs.barFull ? 4 : (Prefs.barCapsule ? 18 : 8)

        MediaPill {
            id: mediaPill
            visible: Prefs.showBarMedia
            active: bar.activePanel === "media"
            onOpenMedia: bar.mediaRequested(bar.makeAnchor(mediaPill, rightGroup))
        }

        PinPill {
            id: pinPill
            pinCount: bar.pinCount
            anyTracing: bar.pinTracing
            pinsHidden: bar.pinsHidden
            onToggleTracingRequested: bar.pinToggleTracingRequested()
            onToggleHideRequested: bar.pinToggleHideRequested()
            onCloseAllRequested: bar.pinCloseAllRequested()
        }

        PrivacyPill {
            id: privacyPill
            targetScreen: bar.targetScreen
            active: bar.activePanel === "privacy"
            onOpenPrivacy: bar.privacyRequested(bar.makeAnchor(privacyPill, rightGroup))
        }

        TrayPill {
            id: trayPill
            active: bar.activePanel === "tray"
            suppressTooltip: bar.activePanel !== ""
            onMenuRequested: (trayItem, itemName, itemIcon, anchorItem) => bar.trayMenuRequested(trayItem, itemName, itemIcon, anchorItem ? bar.makeAnchorForItem(anchorItem) : bar.makeAnchor(trayPill, rightGroup))
        }

        NotifPill {
            id: notifPill
            visible: Prefs.showBarNotif
            active: bar.activePanel === "notif"
            onOpenNotifs: bar.notifRequested(bar.makeAnchor(notifPill, rightGroup))
        }

        SystemPill {
            id: systemPill
            activePanel: bar.activePanel
            active: bar.activePanel === "audio" || bar.activePanel === "control" || bar.activePanel === "power"
            onOpenAudio: bar.audioRequested(bar.makeAnchor(systemPill, rightGroup))
            onOpenControl: bar.controlRequested(bar.makeAnchor(systemPill, rightGroup))
            onOpenSettings: bar.settingsRequested()
            onOpenPower: bar.powerRequested(bar.makeAnchor(systemPill, rightGroup))
        }
    }
    }
}
