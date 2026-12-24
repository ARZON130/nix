import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pam
import ".."
import "../ui"
import "../services"

// Native Quickshell Wayland session lock screen (WlSessionLock + PamContext using /etc/pam.d/hyprlock).
// Signature animation: morphs smoothly out of the top-center ClockPill into fullscreen on lock,
// covers all connected monitors, and reverse-morphs back into ClockPill upon successful authentication.
Scope {
    id: root

    // Public state
    property bool locked: false
    property bool expanded: false
    property bool unlocking: false

    // Triggering ClockPill screen geometry for exact morph origin
    property string primaryScreenName: ""
    property int pillX: -1
    property int pillY: 8
    property int pillW: 196
    property int pillH: 36

    // PAM authentication state ("idle" | "checking" | "failed" | "error" | "granted")
    readonly property string pamService: "hyprlock"
    readonly property string userName: Quickshell.env("USER") || "user"
    property string phase: "idle"
    property string statusMsg: ""
    property string _pendingPassword: ""
    property int shakeTick: 0
    property bool capsLock: false
    readonly property date now: root.locked ? ClockService.secondDate : ClockService.date

    readonly property bool busy: root.phase === "checking"
    readonly property bool granted: root.phase === "granted"
    readonly property bool acceptsInput: root.locked && !root.busy && !root.granted && !root.unlocking

    function beginLock(anchor) {
        if (root.locked)
            return;
        root.resetAuth();
        root.unlocking = false;
        root.expanded = false;

        if (anchor && anchor.screen && anchor.screen.name) {
            root.primaryScreenName = String(anchor.screen.name);
        } else {
            root.primaryScreenName = HyprService.focusedMonitorName || (Quickshell.screens.length > 0 && Quickshell.screens[0] ? Quickshell.screens[0].name : "");
        }

        root.pillW = (anchor && typeof anchor.width === "number" && anchor.width > 40) ? Math.round(anchor.width) : 196;
        root.pillH = (anchor && typeof anchor.height === "number" && anchor.height > 20) ? Math.round(anchor.height) : Prefs.barHeight;
        root.pillX = (anchor && typeof anchor.x === "number" && anchor.x >= 0) ? Math.round(anchor.x) : -1;
        root.pillY = Prefs.barBottom ? -1 : Prefs.effectiveTopMargin;

        root.locked = true;
        root.probeCapsLock();
        expandTimer.restart();
    }

    function resetAuth() {
        authTimeout.stop();
        if (pam.active)
            pam.abort();
        root._pendingPassword = "";
        root.phase = "idle";
        root.statusMsg = "";
    }

    function submitPassword(pw) {
        if (!root.acceptsInput || !pw || pw.length === 0)
            return;
        root.phase = "checking";
        root.statusMsg = "Verifying...";
        root._pendingPassword = pw;

        if (pam.active) {
            const p = root._pendingPassword;
            root._pendingPassword = "";
            pam.respond(p);
            authTimeout.restart();
            return;
        }
        if (!pam.start()) {
            root._pendingPassword = "";
            root.phase = "error";
            root.statusMsg = "PAM service unavailable (/etc/pam.d/" + root.pamService + ")";
            root.shakeTick += 1;
            return;
        }
        authTimeout.restart();
    }

    function _failAuth(msg) {
        authTimeout.stop();
        root._pendingPassword = "";
        if (pam.active)
            pam.abort();
        root.phase = "failed";
        root.statusMsg = msg || "Incorrect password";
        root.shakeTick += 1;
    }

    function _grantAuth() {
        authTimeout.stop();
        root._pendingPassword = "";
        if (pam.active)
            pam.abort();
        root.phase = "granted";
        root.statusMsg = "Welcome back";
        root.unlocking = true;
        reverseMorphDelay.restart();
        failsafeUnlock.restart();
    }

    function _finishUnlock() {
        expandTimer.stop();
        reverseMorphDelay.stop();
        releaseLockTimer.stop();
        failsafeUnlock.stop();
        root.expanded = false;
        root.unlocking = false;
        root.locked = false;
        root.resetAuth();
    }

    function probeCapsLock() {
        if (!capsProc.running)
            capsProc.running = true;
    }

    function pad2(n) { return (n < 10 ? "0" : "") + n; }

    function formatClock(dt) {
        const h24 = dt.getHours();
        const m = root.pad2(dt.getMinutes());
        if (Prefs.clock24h)
            return root.pad2(h24) + ":" + m;
        const h12 = h24 % 12 === 0 ? 12 : h24 % 12;
        return root.pad2(h12) + ":" + m + (h24 >= 12 ? " PM" : " AM");
    }

    function formatDate(dt) {
        const days = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
        const months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"];
        return days[dt.getDay()] + ", " + months[dt.getMonth()] + " " + dt.getDate();
    }

    onLockedChanged: {
        ClockService.setSecondPrecision("lock-screen", root.locked);
        HyprService.setScreenLocked(root.locked);
    }
    Component.onDestruction: {
        ClockService.setSecondPrecision("lock-screen", false);
        HyprService.setScreenLocked(false);
    }

    Timer {
        id: expandTimer
        interval: 20
        repeat: false
        onTriggered: {
            if (root.locked && !root.unlocking)
                root.expanded = true;
        }
    }

    Timer {
        id: reverseMorphDelay
        interval: 150
        repeat: false
        onTriggered: {
            root.expanded = false;
            releaseLockTimer.restart();
        }
    }

    Timer {
        id: releaseLockTimer
        interval: 290
        repeat: false
        onTriggered: root._finishUnlock()
    }

    Timer {
        id: failsafeUnlock
        interval: 950
        repeat: false
        onTriggered: {
            if (root.unlocking)
                root._finishUnlock();
        }
    }

    Timer {
        id: authTimeout
        interval: 8000
        repeat: false
        onTriggered: {
            if (root.phase === "checking")
                root._failAuth("Authentication timed out — try again");
        }
    }

    Process {
        id: capsProc
        command: [
            "sh", "-c",
            "for f in /sys/class/leds/*capslock*/brightness; do [ -r \"$f\" ] && [ \"$(cat \"$f\" 2>/dev/null)\" = '1' ] && { printf '1\\n'; exit 0; }; done; printf '0\\n'"
        ]
        stdout: StdioCollector {
            onStreamFinished: root.capsLock = (text.trim() === "1")
        }
    }

    PamContext {
        id: pam
        config: root.pamService

        onPamMessage: {
            if (pam.responseRequired) {
                if (root._pendingPassword !== "") {
                    const p = root._pendingPassword;
                    root._pendingPassword = "";
                    pam.respond(p);
                } else {
                    authTimeout.stop();
                    root.phase = "idle";
                    root.statusMsg = pam.message || "Enter password";
                }
            } else if (pam.message !== "") {
                root.statusMsg = pam.message;
            }
        }

        onCompleted: (result) => {
            if (result === PamResult.Success)
                root._grantAuth();
            else if (result === PamResult.MaxTries)
                root._failAuth("Too many attempts — wait a moment");
            else if (result === PamResult.Error)
                root._failAuth("Authentication error — try again");
            else
                root._failAuth("Incorrect password");
        }

        onError: (e) => {
            root._failAuth("PAM error (" + PamError.toString(e) + ")");
        }
    }

    WlSessionLock {
        id: sessionLock
        locked: root.locked

        surface: WlSessionLockSurface {
            id: pane

            readonly property bool isPrimary: {
                if (!pane.screen)
                    return true;
                if (root.primaryScreenName === "")
                    return true;
                return pane.screen.name === root.primaryScreenName;
            }

            readonly property int startW: Math.max(120, Math.min(pane.width, root.pillW))
            readonly property int startH: Math.max(28, root.pillH)
            readonly property int startX: root.pillX >= 0
                ? Math.max(0, Math.min(pane.width - startW, root.pillX))
                : Math.round((pane.width - startW) / 2)
            readonly property int startY: root.pillY >= 0
                ? root.pillY
                : (pane.height - startH - Prefs.effectiveTopMargin)
            readonly property int startRad: Prefs.barFull ? 0 : Math.min(Theme.radius + 2, Math.round(startH / 2))

            color: "transparent"

            // Ambient backdrop scrim behind the morphing pill so secondary & edges never flash raw desktop
            Rectangle {
                anchors.fill: parent
                color: Theme.alpha(Theme.surface, root.expanded ? 0.92 : 0.0)
                Behavior on color { ColorAnimation { duration: root.expanded ? 340 : 220; easing.type: Easing.OutCubic } }
            }

            // Secondary monitor clean blurred wallpaper + clock
            Item {
                visible: !pane.isPrimary
                anchors.fill: parent
                opacity: root.expanded ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: root.expanded ? 360 : 220; easing.type: Easing.OutCubic } }

                Image {
                    id: secWall
                    anchors.fill: parent
                    source: (root.locked && WallpaperService.activePath !== "") ? ("file://" + WallpaperService.activePath) : ""
                    sourceSize.width: Math.max(640, Math.min(1920, Math.round(pane.width)))
                    sourceSize.height: Math.max(360, Math.min(1080, Math.round(pane.height)))
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: false
                    visible: Prefs.lockBlur <= 0 && status === Image.Ready
                }

                MultiEffect {
                    anchors.fill: parent
                    source: secWall
                    visible: secWall.status === Image.Ready && Prefs.lockBlur > 0
                    blurEnabled: Prefs.lockBlur > 0
                    blur: Math.max(0, Math.min(1, Prefs.lockBlur / 100.0))
                    blurMax: 48
                }

                Rectangle {
                    anchors.fill: parent
                    color: Theme.alpha(Theme.surface, 0.24 + (Prefs.lockBlur / 100.0) * 0.50)
                }

                Column {
                    anchors.centerIn: parent
                    spacing: 6

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: root.formatClock(root.now)
                        font.family: Theme.fontFamily
                        font.pixelSize: 64
                        font.weight: Font.Bold
                        color: Theme.text
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: root.formatDate(root.now)
                        font.family: Theme.fontFamily
                        font.pixelSize: 16
                        font.weight: Font.Medium
                        color: Theme.accent
                    }
                }
            }

            // PRIMARY MONITOR: Signature ClockPill -> Fullscreen Morph Container
            Rectangle {
                id: morphBox
                visible: pane.isPrimary

                x: root.expanded ? 0 : pane.startX
                y: root.expanded ? 0 : pane.startY
                width: root.expanded ? pane.width : pane.startW
                height: root.expanded ? pane.height : pane.startH
                radius: root.expanded ? 0 : pane.startRad
                color: Theme.surface
                border.width: root.expanded ? 0 : 1
                border.color: Theme.pillBorder
                clip: true

                Behavior on x {
                    NumberAnimation {
                        duration: root.expanded ? 420 : 260
                        easing.type: Easing.Bezier
                        easing.bezierCurve: root.expanded ? Theme.curveEnter : Theme.curveExit
                    }
                }
                Behavior on y {
                    NumberAnimation {
                        duration: root.expanded ? 420 : 260
                        easing.type: Easing.Bezier
                        easing.bezierCurve: root.expanded ? Theme.curveEnter : Theme.curveExit
                    }
                }
                Behavior on width {
                    NumberAnimation {
                        duration: root.expanded ? 420 : 260
                        easing.type: Easing.Bezier
                        easing.bezierCurve: root.expanded ? Theme.curveEnter : Theme.curveExit
                    }
                }
                Behavior on height {
                    NumberAnimation {
                        duration: root.expanded ? 420 : 260
                        easing.type: Easing.Bezier
                        easing.bezierCurve: root.expanded ? Theme.curveEnter : Theme.curveExit
                    }
                }
                Behavior on radius {
                    NumberAnimation {
                        duration: root.expanded ? 380 : 240
                        easing.type: Easing.OutCubic
                    }
                }

                // Blurred active wallpaper background revealed inside morphBox (bounded VRAM decode)
                Image {
                    id: lockWall
                    anchors.fill: parent
                    source: (root.locked && WallpaperService.activePath !== "") ? ("file://" + WallpaperService.activePath) : ""
                    sourceSize.width: Math.max(640, Math.min(1920, Math.round(pane.width)))
                    sourceSize.height: Math.max(360, Math.min(1080, Math.round(pane.height)))
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: false
                    visible: Prefs.lockBlur <= 0 && status === Image.Ready
                    opacity: root.expanded ? 1.0 : 0.0
                    Behavior on opacity { NumberAnimation { duration: root.expanded ? 360 : 180; easing.type: Easing.OutCubic } }
                }

                MultiEffect {
                    anchors.fill: parent
                    source: lockWall
                    visible: lockWall.status === Image.Ready && Prefs.lockBlur > 0
                    blurEnabled: Prefs.lockBlur > 0
                    blur: Math.max(0, Math.min(1, Prefs.lockBlur / 100.0))
                    blurMax: 48
                    opacity: root.expanded ? 1.0 : 0.0
                    Behavior on opacity { NumberAnimation { duration: root.expanded ? 360 : 180; easing.type: Easing.OutCubic } }
                }

                // Dynamic Material 3 dark glass scrim over blurred wallpaper
                Rectangle {
                    anchors.fill: parent
                    color: Theme.alpha(Theme.mix(Theme.surface, Theme.primaryContainer, 0.14), 0.22 + (Prefs.lockBlur / 100.0) * 0.52)
                    opacity: root.expanded ? 1.0 : 0.0
                    Behavior on opacity { NumberAnimation { duration: root.expanded ? 340 : 180; easing.type: Easing.OutCubic } }
                }

                // Compact ClockPill face visible only during the pill end of the morph
                Row {
                    anchors.centerIn: parent
                    spacing: 8
                    opacity: root.expanded ? 0.0 : 1.0
                    visible: opacity > 0.01
                    Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "󰌾"
                        size: 14
                        color: Theme.accent
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.formatClock(root.now)
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        font.weight: Font.Bold
                        color: Theme.text
                    }
                }

                // Fullscreen Lock Content (Hero Clock + User + Password Field + Media Pill)
                Item {
                    id: lockContent
                    anchors.fill: parent
                    opacity: root.expanded ? 1.0 : 0.0
                    scale: root.expanded ? 1.0 : 0.90
                    transformOrigin: Item.Top

                    Behavior on opacity {
                        SequentialAnimation {
                            PauseAnimation { duration: root.expanded ? 120 : 0 }
                            NumberAnimation { duration: root.expanded ? 260 : 130; easing.type: Easing.OutCubic }
                        }
                    }
                    Behavior on scale {
                        SequentialAnimation {
                            PauseAnimation { duration: root.expanded ? 90 : 0 }
                            NumberAnimation { duration: root.expanded ? 320 : 160; easing.type: Easing.Bezier; easing.bezierCurve: root.expanded ? Theme.curveEnter : Theme.curveExit }
                        }
                    }

                    // Clicking anywhere keeps password field focused
                    MouseArea {
                        anchors.fill: parent
                        onClicked: pwInput.forceActiveFocus()
                    }

                    // Center hero column
                    Column {
                        anchors.centerIn: parent
                        spacing: 18
                        width: 360

                        // Hero Clock & Date
                        Column {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: 4

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: root.formatClock(root.now)
                                font.family: Theme.fontFamily
                                font.pixelSize: 76
                                font.weight: Font.Bold
                                color: Theme.text
                            }

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: root.formatDate(root.now)
                                font.family: Theme.fontFamily
                                font.pixelSize: 17
                                font.weight: Font.Medium
                                color: Theme.accent
                            }
                        }

                        // Auth glass card
                        Rectangle {
                            id: authCard
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 336
                            height: authCol.implicitHeight + 32
                            radius: Theme.radius + 6
                            color: Theme.alpha(Theme.surfaceContainer, 0.86)
                            border.width: 1
                            border.color: root.phase === "failed" || root.phase === "error"
                                        ? Theme.error
                                        : (root.granted ? Theme.success : Theme.pillBorder)

                            property real shakeX: 0
                            transform: Translate { x: authCard.shakeX }

                            SequentialAnimation {
                                id: shakeAnim
                                NumberAnimation { target: authCard; property: "shakeX"; to: -10; duration: 45; easing.type: Easing.OutQuad }
                                NumberAnimation { target: authCard; property: "shakeX"; to: 10;  duration: 60; easing.type: Easing.InOutQuad }
                                NumberAnimation { target: authCard; property: "shakeX"; to: -7;  duration: 55; easing.type: Easing.InOutQuad }
                                NumberAnimation { target: authCard; property: "shakeX"; to: 5;   duration: 50; easing.type: Easing.InOutQuad }
                                NumberAnimation { target: authCard; property: "shakeX"; to: 0;   duration: 45; easing.type: Easing.OutQuad }
                            }

                            Connections {
                                target: root
                                function onShakeTickChanged() {
                                    if (root.shakeTick > 0) {
                                        pwInput.text = "";
                                        shakeAnim.restart();
                                        pwInput.forceActiveFocus();
                                    }
                                }
                                function onExpandedChanged() {
                                    if (root.expanded && pane.isPrimary) {
                                        pwInput.text = "";
                                        pwInput.forceActiveFocus();
                                    }
                                }
                            }

                            Column {
                                id: authCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.leftMargin: 18
                                anchors.rightMargin: 18
                                spacing: 12

                                // User identity row
                                Row {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    spacing: 10

                                    Rectangle {
                                        width: 34
                                        height: 34
                                        radius: 17
                                        color: Theme.accentTint
                                        border.width: 1
                                        border.color: Theme.accentBorder

                                        Icon {
                                            anchors.centerIn: parent
                                            text: root.granted ? "󰄬" : "󰌾"
                                            size: 16
                                            color: root.granted ? Theme.success : Theme.accent
                                        }
                                    }

                                    Column {
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 1

                                        Text {
                                            text: root.userName
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 14
                                            font.weight: Font.Bold
                                            color: Theme.text
                                        }

                                        Text {
                                            text: root.granted ? "Session unlocked" : "Enter password to unlock"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            color: Theme.subtext
                                        }
                                    }
                                }

                                // Password input pill + submit button
                                Rectangle {
                                    width: parent.width
                                    height: 40
                                    radius: Theme.radiusPill
                                    color: Theme.alpha(Theme.surfaceLow, 0.94)
                                    border.width: 1
                                    border.color: root.phase === "failed" || root.phase === "error"
                                                ? Theme.error
                                                : (pwInput.activeFocus ? Theme.accent : Theme.borderSoft)

                                    TextInput {
                                        id: pwInput
                                        anchors.left: parent.left
                                        anchors.right: submitChip.left
                                        anchors.top: parent.top
                                        anchors.bottom: parent.bottom
                                        anchors.leftMargin: 14
                                        anchors.rightMargin: 8
                                        verticalAlignment: Text.AlignVCenter
                                        echoMode: TextInput.Password
                                        passwordCharacter: "•"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 14
                                        color: Theme.text
                                        selectionColor: Theme.accent
                                        selectedTextColor: Theme.fgAccent
                                        enabled: root.acceptsInput
                                        focus: pane.isPrimary && root.locked
                                        clip: true

                                        onAccepted: root.submitPassword(pwInput.text)
                                        onTextChanged: {
                                            if ((root.phase === "failed" || root.phase === "error") && text.length > 0) {
                                                root.phase = "idle";
                                                root.statusMsg = "";
                                            }
                                        }
                                        Keys.onPressed: (ev) => {
                                            if (ev.key === Qt.Key_CapsLock)
                                                root.probeCapsLock();
                                            else if (ev.key === Qt.Key_Escape)
                                                pwInput.text = "";
                                        }

                                        Text {
                                            visible: pwInput.text === ""
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: root.busy ? "Checking..." : "Password..."
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 13
                                            color: Theme.subtext
                                        }
                                    }

                                    Chip {
                                        id: submitChip
                                        anchors.right: parent.right
                                        anchors.rightMargin: 5
                                        anchors.verticalCenter: parent.verticalCenter
                                        icon: root.busy ? "󰑐" : (root.granted ? "󰄬" : "󰁔")
                                        active: pwInput.text.length > 0 || root.granted
                                        chipHeight: 30
                                        padX: 10
                                        onClicked: root.submitPassword(pwInput.text)
                                    }
                                }

                                // Status / Caps Lock feedback row
                                Row {
                                    visible: root.statusMsg !== "" || root.capsLock
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    spacing: 8

                                    Rectangle {
                                        visible: root.capsLock
                                        height: 20
                                        width: capsTxt.implicitWidth + 12
                                        radius: Theme.radiusPill
                                        color: Theme.alpha(Theme.warning, 0.22)
                                        border.width: 1
                                        border.color: Theme.warning

                                        Text {
                                            id: capsTxt
                                            anchors.centerIn: parent
                                            text: "󰪛 CAPS LOCK"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 10
                                            font.weight: Font.Bold
                                            color: Theme.warning
                                        }
                                    }

                                    Text {
                                        visible: root.statusMsg !== ""
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: root.statusMsg
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                        color: root.granted ? Theme.success
                                             : ((root.phase === "failed" || root.phase === "error") ? Theme.error : Theme.subtext)
                                    }
                                }
                            }
                        }

                        // Discrete Now Playing pill (controlled by Prefs.lockShowMedia)
                        Rectangle {
                            visible: Prefs.lockShowMedia && MediaService.hasPlayer && MediaService.playing
                            anchors.horizontalCenter: parent.horizontalCenter
                            height: 44
                            width: Math.min(336, Math.max(200, lockMediaRow.implicitWidth + 24))
                            radius: Theme.radiusPill
                            color: Theme.alpha(Theme.surfaceContainer, 0.80)
                            border.width: 1
                            border.color: Theme.pillBorder

                            Row {
                                id: lockMediaRow
                                anchors.centerIn: parent
                                spacing: 10

                                RoundedArt {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 28
                                    height: 28
                                    radius: 14
                                    source: MediaService.art
                                    iconSize: 12
                                }

                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.min(180, Math.max(80, lmTitle.implicitWidth))
                                    spacing: 0

                                    Text {
                                        id: lmTitle
                                        width: parent.width
                                        text: MediaService.title
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        font.weight: Font.Bold
                                        color: Theme.text
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        visible: MediaService.artist !== ""
                                        width: parent.width
                                        text: MediaService.artist
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        color: Theme.subtext
                                        elide: Text.ElideRight
                                    }
                                }

                                Chip {
                                    anchors.verticalCenter: parent.verticalCenter
                                    icon: MediaService.playing ? "󰏤" : "󰐊"
                                    active: MediaService.playing
                                    chipHeight: 26
                                    padX: 8
                                    onClicked: MediaService.playPause()
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
