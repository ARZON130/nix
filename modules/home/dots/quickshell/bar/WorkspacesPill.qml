import QtQuick
import ".."
import "../ui"
import "../services"

// Pro Workspaces bar pill with continuous sliding active-workspace capsule indicator
// and 5 customizable indicator styles (Numbers | Dots | Kanji | Roman | Icons).
// Left-click switches workspace; right-click opens Overview; wheel cycles ±1 workspace.
Pill {
    id: root

    property string screenName: ""
    property int shownCount: Prefs.workspaceCount
    signal overviewRequested()

    readonly property bool reducedMotion: Theme.animScale <= 0.001 || HardwareService.gameMode
    readonly property string wsStyle: Prefs.barWorkspaceStyle || "numbers"
    readonly property bool isDots: root.wsStyle === "dots"
    readonly property bool isIcons: root.wsStyle === "icons"
    readonly property bool isKanji: root.wsStyle === "kanji"
    readonly property bool isRoman: root.wsStyle === "roman"

    readonly property var kanjiGlyphs: ["一", "二", "三", "四", "五", "六", "七", "八", "九", "十"]
    readonly property var romanGlyphs: ["I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"]
    readonly property var iconGlyphs:  ["", "󰈹", "󰨞", "󰎈", "󰊗", "󰙯", "󰉋", "󰏫", "󰒓", "󰕮"]

    function wsLabel(id) {
        const idx = id - 1;
        if (root.isKanji)
            return (idx >= 0 && idx < root.kanjiGlyphs.length) ? root.kanjiGlyphs[idx] : String(id);
        if (root.isRoman)
            return (idx >= 0 && idx < root.romanGlyphs.length) ? root.romanGlyphs[idx] : String(id);
        if (root.isIcons)
            return (idx >= 0 && idx < root.iconGlyphs.length) ? root.iconGlyphs[idx] : "󰣆";
        return String(id);
    }

    readonly property int activeId: HyprService.workspaceOnScreen(root.screenName)
    readonly property int highestOccupied: {
        let m = Math.max(1, root.shownCount);
        for (let i = 1; i <= 10; i++) {
            if (HyprService.isOccupied(i) || HyprService.isUrgent(i) || i === root.activeId)
                m = Math.max(m, i);
        }
        return m;
    }

    readonly property int inactiveW: root.isDots ? 16 : (root.isRoman ? 24 : 22)
    readonly property int activeW:   root.isDots ? 28 : (root.isRoman ? 32 : 30)
    readonly property int slotH: 22
    readonly property int slotSpacing: 4
    readonly property int activeIdx: Math.max(0, Math.min(root.highestOccupied - 1, root.activeId - 1))
    readonly property bool hasValidActive: root.activeId >= 1 && root.activeId <= root.highestOccupied

    horizontalPadding: 7
    interactive: false

    // Symmetric track containing the continuous sliding active indicator behind the workspace slots
    Item {
        id: wsTrack
        width: Math.ceil(wsRow.implicitWidth)
        height: root.slotH

        // Continuous gliding active pill (deterministic x = activeIdx * (inactiveW + slotSpacing))
        Rectangle {
            id: activeIndicator
            z: 0
            visible: root.hasValidActive
            x: root.activeIdx * (root.inactiveW + root.slotSpacing) + (root.isDots ? 2 : 0)
            y: root.isDots ? Math.round((root.slotH - 8) / 2) : 0
            width: root.isDots ? Math.max(18, root.activeW - 4) : root.activeW
            height: root.isDots ? 8 : root.slotH
            radius: Theme.radiusPill
            color: Theme.accent

            Behavior on x {
                enabled: !root.reducedMotion
                Anim { type: Anim.FastSpatial }
            }
            Behavior on width {
                enabled: !root.reducedMotion
                Anim { type: Anim.FastSpatial }
            }
        }

        Row {
            id: wsRow
            z: 1
            spacing: root.slotSpacing
            height: root.slotH

            Repeater {
                model: root.highestOccupied

                delegate: Rectangle {
                    id: wsChip

                    required property int index
                    readonly property int wsId: index + 1
                    readonly property bool isActive: root.activeId === wsId
                    readonly property bool isOccupied: HyprService.isOccupied(wsId)
                    readonly property bool isUrgent: HyprService.isUrgent(wsId) && !isActive

                    anchors.verticalCenter: parent.verticalCenter
                    width: isActive ? root.activeW : root.inactiveW
                    height: root.slotH
                    radius: Theme.radiusPill
                    color: (root.isDots || isActive)
                        ? "transparent"
                        : (isUrgent
                            ? Theme.alpha(Theme.error, 0.22)
                            : (wsMa.containsMouse
                                ? Theme.bgHover
                                : (isOccupied ? Theme.alpha(Theme.secondary, 0.20) : "transparent")))
                    border.width: (!root.isDots && !isActive && (isUrgent || isOccupied)) ? 1 : 0
                    border.color: isUrgent
                        ? Theme.error
                        : (wsMa.containsMouse ? Theme.accentBorder : Theme.alpha(Theme.secondary, 0.34))
                    clip: true

                    Behavior on width {
                        enabled: !root.reducedMotion
                        Anim { type: Anim.FastSpatial }
                    }
                    Behavior on color {
                        ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast; easing.type: Easing.OutCubic }
                    }

                    StateLayer {
                        id: wsState
                        visible: !root.isDots
                        autoRipple: false
                        hovered: wsMa.containsMouse
                        pressed: wsMa.pressed
                        radius: wsChip.radius
                        tint: wsChip.isActive ? Theme.fgAccent : (wsChip.isUrgent ? Theme.error : Theme.accent)
                        z: 1
                    }

                    // Minimalist dot indicator for "dots" style (active workspace rendered by gliding activeIndicator)
                    Rectangle {
                        visible: root.isDots && !wsChip.isActive
                        anchors.centerIn: parent
                        z: 2
                        width: (wsChip.isOccupied || wsChip.isUrgent || wsMa.containsMouse) ? 8 : 6
                        height: width
                        radius: Math.round(width / 2)
                        color: wsChip.isUrgent
                            ? Theme.error
                            : (wsMa.containsMouse
                                ? Theme.accent
                                : (wsChip.isOccupied
                                    ? Theme.secondary
                                    : Theme.alpha(Theme.text, 0.34)))

                        Behavior on width { enabled: !root.reducedMotion; Anim { type: Anim.FastSpatial } }
                        Behavior on color { ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast } }
                    }

                    // Text / Kanji / Roman / Icon indicator for non-dot styles
                    Text {
                        visible: !root.isDots
                        anchors.centerIn: parent
                        z: 2
                        text: root.wsLabel(wsChip.wsId)
                        font.family: root.isIcons ? Theme.iconFont : ((root.isKanji || root.isRoman) ? Theme.fontSans : Theme.fontMono)
                        font.pixelSize: root.isIcons ? Theme.fs(13) : (root.isRoman ? Theme.fs(11) : Theme.fs(12))
                        font.weight: (wsChip.isActive || wsChip.isUrgent)
                            ? Font.Bold
                            : (wsChip.isOccupied ? Font.DemiBold : Font.Medium)
                        color: wsChip.isActive
                            ? Theme.fgAccent
                            : (wsChip.isUrgent
                                ? Theme.error
                                : (wsChip.isOccupied
                                    ? Theme.text
                                    : Theme.alpha(Theme.text, wsMa.containsMouse ? 0.96 : 0.72)))
                        renderType: root.isIcons ? Text.QtRendering : Text.NativeRendering

                        Behavior on color {
                            ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast }
                        }
                    }

                    // Subtle occupancy / urgent pip under inactive non-dot workspaces
                    Rectangle {
                        visible: !root.isDots
                        z: 2
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 2
                        width: (!wsChip.isActive && (wsChip.isOccupied || wsChip.isUrgent)) ? (wsChip.isUrgent ? 6 : 4) : 0
                        height: 2
                        radius: 1
                        color: wsChip.isUrgent ? Theme.error : Theme.accent
                        opacity: (!wsChip.isActive && (wsChip.isOccupied || wsChip.isUrgent)) ? 0.88 : 0.0

                        Behavior on width { enabled: !root.reducedMotion; Anim { type: Anim.FastSpatial } }
                        Behavior on opacity { enabled: !root.reducedMotion; Anim { type: Anim.FastEffects } }
                    }

                    MouseArea {
                        id: wsMa
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onPressed: (mouse) => {
                            if (mouse.button === Qt.LeftButton && !root.isDots)
                                wsState.triggerRipple(mouse.x, mouse.y);
                        }
                        onClicked: (mouse) => {
                            if (mouse.button === Qt.RightButton)
                                root.overviewRequested();
                            else
                                HyprService.focusWorkspace(wsChip.wsId);
                        }
                        onWheel: (wheel) => {
                            HyprService.stepWorkspace(wheel.angleDelta.y > 0 ? 1 : -1);
                        }
                    }
                }
            }
        }
    }
}
