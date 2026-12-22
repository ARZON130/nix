import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."
import "../ui"

// Multi-style top/bottom bar (Islands | Capsule/Notch | Full) per monitor with native Glass blurRegion.
PanelWindow {
    id: bar

    property var targetScreen: null
    property bool barVisible: true

    signal launcherRequested()
    signal overviewRequested()
    signal clockRequested()
    signal mediaRequested()
    signal notifRequested()
    signal audioRequested()
    signal controlRequested()
    signal settingsRequested()
    signal powerRequested()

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

    // Native Quickshell 0.3 Hyprland/Wayland compositor blur over exact visible pill rectangles
    BackgroundEffect.blurRegion: Theme.blurAmount > 0 ? blurArea : null

    Region {
        id: blurArea

        Region {
            x: 0
            y: 0
            width: Prefs.barFull ? bar.width : 0
            height: Prefs.barFull ? bar.height : 0
        }

        Region {
            x: Math.floor(leftGroup.x)
            y: Math.floor(leftGroup.y)
            width: Prefs.barFull ? 0 : Math.ceil(leftGroup.width)
            height: Prefs.barFull ? 0 : Math.ceil(leftGroup.height)
            radius: Prefs.barCapsule ? Math.min(Theme.radius, Math.round(bar.height * 0.42)) : Math.min(Theme.radius, Math.round(bar.height / 2))
        }

        Region {
            x: Math.floor(centerPill.x)
            y: Math.floor(centerPill.y)
            width: Prefs.barFull ? 0 : Math.ceil(centerPill.width)
            height: Prefs.barFull ? 0 : Math.ceil(centerPill.height)
            radius: Prefs.barCapsule ? Math.min(Theme.radius, Math.round(bar.height * 0.42)) : Math.min(Theme.radius, Math.round(bar.height / 2))
        }

        Region {
            x: Math.floor(rightGroup.x)
            y: Math.floor(rightGroup.y)
            width: Prefs.barFull ? 0 : Math.ceil(rightGroup.width)
            height: Prefs.barFull ? 0 : Math.ceil(rightGroup.height)
            radius: Prefs.barCapsule ? Math.min(Theme.radius, Math.round(bar.height * 0.42)) : Math.min(Theme.radius, Math.round(bar.height / 2))
        }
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
        anchors.leftMargin: Prefs.barFull ? 10 : 0
        anchors.verticalCenter: parent.verticalCenter
        spacing: Prefs.barFull ? 4 : 8

        Pill {
            id: launcherPill
            horizontalPadding: 11
            interactive: true
            onClicked: bar.launcherRequested()
            onRightClicked: Prefs.cycleBarStyle()

            Icon {
                text: ""
                size: 16
                color: Theme.accent
            }
        }

        WorkspacesPill {
            screenName: bar.targetScreen ? bar.targetScreen.name : ""
            onOverviewRequested: bar.overviewRequested()
        }

        ActiveWindowPill {
        }
    }

    // Center Zone: Clock & Date
    ClockPill {
        id: centerPill
        anchors.centerIn: parent
        onToggleClock: bar.clockRequested()
    }

    // Right Zone: Media + Notifications + Audio/Control/Power
    Row {
        id: rightGroup
        anchors.right: parent.right
        anchors.rightMargin: Prefs.barFull ? 10 : 0
        anchors.verticalCenter: parent.verticalCenter
        spacing: Prefs.barFull ? 4 : 8

        MediaPill {
            onOpenMedia: bar.mediaRequested()
        }

        NotifPill {
            onOpenNotifs: bar.notifRequested()
        }

        SystemPill {
            onOpenAudio: bar.audioRequested()
            onOpenControl: bar.controlRequested()
            onOpenSettings: bar.settingsRequested()
            onOpenPower: bar.powerRequested()
        }
    }
}
