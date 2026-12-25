import QtQuick
import ".."
import "../ui"
import "../services"

// Discrete animated time-suite indicator pill placed beside ClockPill.
// Completely hidden (visible: false, implicitWidth: 0) when idle or disabled via Prefs.showBarChrono.
// Clicking opens ClockPanel directly on the active tab (Pomodoro, Timers, or Stopwatch).
Item {
    id: root

    readonly property var headline: ChronoService.runningHeadline
    readonly property bool active: Prefs.showBarChrono && root.headline !== null
    readonly property string tone: root.headline ? String(root.headline.tone || "timer") : "timer"
    readonly property color toneColor: root.tone === "focus" ? Theme.accent
        : (root.tone === "break" ? Theme.success
        : (root.tone === "stopwatch" ? Theme.secondary : Theme.warning))

    signal openChronoTab(string tabId)

    readonly property int targetWidth: pillBg.implicitWidth

    implicitWidth: root.active ? root.targetWidth : 0
    implicitHeight: Prefs.barHeight
    width: implicitWidth
    height: implicitHeight
    clip: true

    opacity: root.active ? 1.0 : 0.0
    scale: root.active ? 1.0 : 0.86
    transformOrigin: Item.Center
    visible: opacity > 0.01 || implicitWidth > 0.5

    Behavior on implicitWidth {
        Anim { type: root.active ? Anim.SpatialSpring : Anim.FastEffects; duration: root.active ? Theme.durSpatialSpring : Theme.animExit }
    }

    Behavior on opacity {
        Anim { type: Anim.FastEffects }
    }

    Behavior on scale {
        Anim { type: root.active ? Anim.PopIn : Anim.FastEffects }
    }

    Rectangle {
        id: pillBg
        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left
        implicitWidth: chronoRow.implicitWidth + 18
        implicitHeight: Prefs.barFull ? Math.max(24, Prefs.barHeight - 10) : Prefs.barHeight
        width: implicitWidth
        height: implicitHeight

        readonly property int pillRad: Prefs.barFull
            ? Math.round(height / 2)
            : (Prefs.barCapsule
                ? Math.min(Theme.radius, Math.round(height * 0.42))
                : Math.min(Theme.radius, Math.round(height / 2)))

        topLeftRadius: (Prefs.barCapsule && !Prefs.barBottom) ? 0 : pillRad
        topRightRadius: (Prefs.barCapsule && !Prefs.barBottom) ? 0 : pillRad
        bottomLeftRadius: (Prefs.barCapsule && Prefs.barBottom) ? 0 : pillRad
        bottomRightRadius: (Prefs.barCapsule && Prefs.barBottom) ? 0 : pillRad

        color: ma.containsMouse
            ? Theme.alpha(root.toneColor, 0.28)
            : Theme.alpha(root.toneColor, 0.16)
        border.width: 1
        border.color: ma.containsMouse
            ? root.toneColor
            : Theme.alpha(root.toneColor, 0.55)
        scale: ma.pressed ? 0.94 : (ma.containsMouse ? 1.04 : 1.0)

        Behavior on color { ColorAnimation { duration: 150 } }
        Behavior on border.color { ColorAnimation { duration: 150 } }
        Behavior on scale { Anim { type: Anim.Jiggle } }

        Row {
            id: chronoRow
            anchors.centerIn: parent
            spacing: 5

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: root.headline ? root.headline.icon : "󱎫"
                font.family: Theme.iconFont
                font.pixelSize: 13
                color: root.toneColor
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: root.headline ? root.headline.text : ""
                font.family: Theme.fontMono
                font.pixelSize: Theme.fs(11)
                font.weight: Font.Bold
                color: Theme.text
            }
        }

        StateLayer {
            hovered: ma.containsMouse
            pressed: ma.pressed
            tint: root.toneColor
            topLeftRadius: pillBg.topLeftRadius
            topRightRadius: pillBg.topRightRadius
            bottomLeftRadius: pillBg.bottomLeftRadius
            bottomRightRadius: pillBg.bottomRightRadius
        }

        MouseArea {
            id: ma
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                const t = root.headline ? String(root.headline.tab || "timers") : "timers";
                root.openChronoTab(t);
            }
        }
    }
}
