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
// Block 3 polish: dual-tone optically aligned hero clock, dynamic password pill with pure-QML
// diamond->dot character animations & reveal toggle, stable layout state/error feedback with
// double opacity pulse, and a full-bleed album-art media card (zero idle cost at 180Hz).
Scope {
    id: root

    // Public state
    property bool locked: false
    property bool expanded: false
    property bool unlocking: false
    property bool _exiting: false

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
    property bool numLock: false
    property string kbLayout: ""
    readonly property date now: root.locked ? ClockService.secondDate : ClockService.date

    readonly property bool reducedMotion: Theme.animScale <= 0.001 || HardwareService.gameMode
    readonly property bool busy: root.phase === "checking"
    readonly property bool granted: root.phase === "granted"
    readonly property bool acceptsInput: root.locked && !root.busy && !root.granted && !root.unlocking

    function beginLock(anchor) {
        if (root.locked)
            return;
        root.resetAuth();
        root.unlocking = false;
        root._exiting = false;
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
        root.probeKbState();
        expandFailsafeTimer.restart();
    }

    function resetAuth() {
        authTimeout.stop();
        kbProbeDelay.stop();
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
        root._exiting = false;
        fadeContentDelay.interval = root.reducedMotion ? 70 : 140;
        fadeContentDelay.restart();
        failsafeUnlock.restart();
    }

    function _finishUnlock() {
        expandTimer.stop();
        expandFailsafeTimer.stop();
        fadeContentDelay.stop();
        reverseMorphDelay.stop();
        releaseLockTimer.stop();
        failsafeUnlock.stop();
        kbProbeDelay.stop();
        root._exiting = false;
        root.expanded = false;
        root.unlocking = false;
        root.locked = false;
        root.resetAuth();
    }

    // Event-driven one-shot probe for Caps Lock, Num Lock & multi-layout keyboard name (zero polling)
    function probeKbState() {
        if (!kbStateProc.running)
            kbStateProc.running = true;
    }

    function probeCapsLock() {
        root.probeKbState();
    }

    function scheduleKbProbe() {
        kbProbeDelay.restart();
    }

    function pad2(n) { return (n < 10 ? "0" : "") + n; }

    function formatHours(dt) {
        const h24 = dt.getHours();
        if (Prefs.clock24h)
            return root.pad2(h24);
        const h12 = h24 % 12 === 0 ? 12 : h24 % 12;
        return root.pad2(h12);
    }

    function formatMinutes(dt) {
        return root.pad2(dt.getMinutes());
    }

    function formatAmPm(dt) {
        if (Prefs.clock24h)
            return "";
        return dt.getHours() >= 12 ? "PM" : "AM";
    }

    function formatClock(dt) {
        const hm = root.formatHours(dt) + ":" + root.formatMinutes(dt);
        return Prefs.clock24h ? hm : (hm + " " + root.formatAmPm(dt));
    }

    function formatDate(dt) {
        const days = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
        const months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"];
        return days[dt.getDay()] + ", " + months[dt.getMonth()] + " " + dt.getDate();
    }

    onLockedChanged: {
        ClockService.setSecondPrecision("lock-screen", root.locked);
        HyprService.setScreenLocked(root.locked);
        if (!root.locked)
            kbProbeDelay.stop();
    }
    Component.onDestruction: {
        expandTimer.stop();
        expandFailsafeTimer.stop();
        fadeContentDelay.stop();
        reverseMorphDelay.stop();
        releaseLockTimer.stop();
        failsafeUnlock.stop();
        authTimeout.stop();
        kbProbeDelay.stop();
        ClockService.setSecondPrecision("lock-screen", false);
        HyprService.setScreenLocked(false);
    }

    Timer {
        id: expandTimer
        interval: 16
        repeat: false
        onTriggered: {
            if (root.locked && !root.unlocking)
                root.expanded = true;
        }
    }

    // Failsafe in case primary monitor name changed while locking
    Timer {
        id: expandFailsafeTimer
        interval: 180
        repeat: false
        onTriggered: {
            if (root.locked && !root.expanded && !root.unlocking)
                root.expanded = true;
        }
    }

    // Hold "Welcome back" centered briefly, then fade content out in-place BEFORE collapsing morphBox
    Timer {
        id: fadeContentDelay
        interval: 140
        repeat: false
        onTriggered: {
            root._exiting = true;
            if (root.reducedMotion)
                root._finishUnlock();
            else
                reverseMorphDelay.restart();
        }
    }

    Timer {
        id: reverseMorphDelay
        interval: 130
        repeat: false
        onTriggered: {
            root.expanded = false;
            releaseLockTimer.restart();
        }
    }

    Timer {
        id: releaseLockTimer
        interval: 260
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

    // Brief 35ms one-shot delay after Caps/Num/Layout keypress so compositor LED/keymap state settles
    Timer {
        id: kbProbeDelay
        interval: 35
        repeat: false
        onTriggered: {
            if (root.locked)
                root.probeKbState();
        }
    }

    Process {
        id: kbStateProc
        command: [
            "sh", "-c",
            "if command -v hyprctl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then " +
            "  out=$(hyprctl -j devices 2>/dev/null | jq -r '([.keyboards[] | select(.main == true)][0] // .keyboards[0]) | \"\\(if .capsLock then 1 else 0 end)|\\(if .numLock then 1 else 0 end)|\\(if ((.layout // \"\") | contains(\",\")) then (.active_keymap // \"\") else \"\" end)\"' 2>/dev/null); " +
            "  if [ -n \"$out\" ]; then printf '%s\\n' \"$out\"; exit 0; fi; " +
            "fi; " +
            "c=0; for f in /sys/class/leds/*capslock*/brightness; do [ -r \"$f\" ] && [ \"$(cat \"$f\" 2>/dev/null)\" = '1' ] && { c=1; break; }; done; " +
            "n=0; for f in /sys/class/leds/*numlock*/brightness; do [ -r \"$f\" ] && [ \"$(cat \"$f\" 2>/dev/null)\" = '1' ] && { n=1; break; }; done; " +
            "printf '%s|%s|\\n' \"$c\" \"$n\""
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.locked)
                    return;
                const parts = text.trim().split("|");
                root.capsLock = (parts[0] === "1");
                root.numLock = (parts.length > 1 && parts[1] === "1");
                root.kbLayout = (parts.length > 2 && parts[2]) ? String(parts[2]).trim() : "";
            }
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

            property bool showPassword: false
            property int _dotSeq: 0
            property bool _bulkRemoving: false
            readonly property bool surfaceReady: pane.width > 0 && pane.height > 0
            property bool _settled: false

            function _checkSettle() {
                if (!root.locked) {
                    pane._settled = false;
                    return;
                }
                if (pane.surfaceReady && !pane._settled) {
                    Qt.callLater(() => {
                        if (pane.surfaceReady && root.locked && !pane._settled) {
                            pane._settled = true;
                            if (pane.isPrimary && !root.expanded && !root.unlocking) {
                                expandFailsafeTimer.stop();
                                if (root.reducedMotion)
                                    root.expanded = true;
                                else
                                    expandTimer.restart();
                            }
                        }
                    });
                }
            }

            onSurfaceReadyChanged: pane._checkSettle()
            Component.onCompleted: pane._checkSettle()

            Connections {
                target: root
                function onLockedChanged() {
                    pane._checkSettle();
                }
            }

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

            function syncDots(targetLen) {
                const want = Math.max(0, Math.round(targetLen));
                const diff = dotModel.count - want;
                pane._bulkRemoving = (want === 0 || diff > 3);
                while (dotModel.count < want) {
                    pane._dotSeq += 1;
                    dotModel.append({ uid: pane._dotSeq });
                }
                while (dotModel.count > want) {
                    dotModel.remove(dotModel.count - 1);
                }
                pane._bulkRemoving = false;
                if (dotList.count > 0)
                    dotList.positionViewAtEnd();
                else
                    dotList.contentX = 0;
            }

            function clearInputAndFocus() {
                pane.showPassword = false;
                if (pwInput.text !== "")
                    pwInput.text = "";
                pane.syncDots(0);
                if (pane.isPrimary && root.locked && root.expanded) {
                    pwInput.forceActiveFocus();
                    Qt.callLater(pane.keepInputFocus);
                }
            }

            function keepInputFocus() {
                if (pane.isPrimary && root.locked && root.expanded)
                    pwInput.forceActiveFocus();
            }

            color: "transparent"

            // Ambient backdrop scrim behind the morphing pill so secondary & edges never flash raw desktop
            Rectangle {
                visible: pane.surfaceReady
                anchors.fill: parent
                color: Theme.alpha(Theme.surface, (pane._settled && root.expanded) ? 0.92 : 0.0)
                Behavior on color {
                    enabled: pane._settled && !root.reducedMotion
                    ColorAnimation { duration: root.expanded ? 340 : 220; easing.type: Easing.OutCubic }
                }
            }

            // Secondary monitor clean blurred wallpaper + dual-tone clock
            Item {
                visible: !pane.isPrimary && pane.surfaceReady
                anchors.fill: parent
                opacity: (pane._settled && root.expanded && !root._exiting) ? 1.0 : 0.0
                Behavior on opacity {
                    enabled: pane._settled && !root.reducedMotion
                    NumberAnimation { duration: root.expanded ? 340 : 160; easing.type: Easing.OutCubic }
                }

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
                    spacing: 8

                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 4

                        Text {
                            text: root.formatHours(root.now)
                            font.family: Theme.fontFamily
                            font.pixelSize: 64
                            font.weight: Font.Bold
                            color: Theme.primary
                        }

                        Text {
                            text: ":"
                            font.family: Theme.fontFamily
                            font.pixelSize: 60
                            font.weight: Font.Bold
                            color: Theme.alpha(Theme.text, 0.45)
                        }

                        Text {
                            text: root.formatMinutes(root.now)
                            font.family: Theme.fontFamily
                            font.pixelSize: 64
                            font.weight: Font.Bold
                            color: Theme.secondary
                        }
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: root.formatDate(root.now)
                        font.family: Theme.fontFamily
                        font.pixelSize: 16
                        font.weight: Font.Medium
                        color: Theme.subtext
                    }
                }
            }

            // PRIMARY MONITOR: Signature ClockPill -> Fullscreen Morph Container
            Rectangle {
                id: morphBox
                visible: pane.isPrimary && pane.surfaceReady
                opacity: pane._settled ? 1.0 : 0.0

                x: root.expanded ? 0 : pane.startX
                y: root.expanded ? 0 : pane.startY
                width: root.expanded ? pane.width : pane.startW
                height: root.expanded ? pane.height : pane.startH
                radius: root.expanded ? 0 : pane.startRad
                color: Theme.surface
                border.width: root.expanded ? 0 : 1
                border.color: Theme.pillBorder
                clip: true

                Behavior on opacity {
                    enabled: !root.reducedMotion
                    NumberAnimation { duration: 110; easing.type: Easing.OutCubic }
                }
                Behavior on x {
                    enabled: pane._settled && !root.reducedMotion
                    NumberAnimation {
                        duration: root.expanded ? 420 : 240
                        easing.type: Easing.Bezier
                        easing.bezierCurve: root.expanded ? Theme.curveEnter : Theme.curveExit
                    }
                }
                Behavior on y {
                    enabled: pane._settled && !root.reducedMotion
                    NumberAnimation {
                        duration: root.expanded ? 420 : 240
                        easing.type: Easing.Bezier
                        easing.bezierCurve: root.expanded ? Theme.curveEnter : Theme.curveExit
                    }
                }
                Behavior on width {
                    enabled: pane._settled && !root.reducedMotion
                    NumberAnimation {
                        duration: root.expanded ? 420 : 240
                        easing.type: Easing.Bezier
                        easing.bezierCurve: root.expanded ? Theme.curveEnter : Theme.curveExit
                    }
                }
                Behavior on height {
                    enabled: pane._settled && !root.reducedMotion
                    NumberAnimation {
                        duration: root.expanded ? 420 : 240
                        easing.type: Easing.Bezier
                        easing.bezierCurve: root.expanded ? Theme.curveEnter : Theme.curveExit
                    }
                }
                Behavior on radius {
                    enabled: pane._settled && !root.reducedMotion
                    NumberAnimation {
                        duration: root.expanded ? 380 : 220
                        easing.type: Easing.OutCubic
                    }
                }

                // Blurred active wallpaper background revealed inside morphBox (screen-space anchored, bounded VRAM decode)
                Image {
                    id: lockWall
                    x: -morphBox.x
                    y: -morphBox.y
                    width: pane.width
                    height: pane.height
                    source: (root.locked && WallpaperService.activePath !== "") ? ("file://" + WallpaperService.activePath) : ""
                    sourceSize.width: Math.max(640, Math.min(1920, Math.round(pane.width)))
                    sourceSize.height: Math.max(360, Math.min(1080, Math.round(pane.height)))
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: false
                    visible: Prefs.lockBlur <= 0 && status === Image.Ready
                    opacity: (pane._settled && root.expanded) ? 1.0 : 0.0
                    Behavior on opacity { enabled: pane._settled && !root.reducedMotion; NumberAnimation { duration: root.expanded ? 340 : 180; easing.type: Easing.OutCubic } }
                }

                MultiEffect {
                    x: -morphBox.x
                    y: -morphBox.y
                    width: pane.width
                    height: pane.height
                    source: lockWall
                    visible: lockWall.status === Image.Ready && Prefs.lockBlur > 0
                    blurEnabled: Prefs.lockBlur > 0
                    blur: Math.max(0, Math.min(1, Prefs.lockBlur / 100.0))
                    blurMax: 48
                    opacity: (pane._settled && root.expanded) ? 1.0 : 0.0
                    Behavior on opacity { enabled: pane._settled && !root.reducedMotion; NumberAnimation { duration: root.expanded ? 340 : 180; easing.type: Easing.OutCubic } }
                }

                // Dynamic Material 3 dark glass scrim over blurred wallpaper
                Rectangle {
                    x: -morphBox.x
                    y: -morphBox.y
                    width: pane.width
                    height: pane.height
                    color: Theme.alpha(Theme.mix(Theme.surface, Theme.primaryContainer, 0.14), 0.22 + (Prefs.lockBlur / 100.0) * 0.52)
                    opacity: (pane._settled && root.expanded) ? 1.0 : 0.0
                    Behavior on opacity { enabled: pane._settled && !root.reducedMotion; NumberAnimation { duration: root.expanded ? 320 : 180; easing.type: Easing.OutCubic } }
                }

                // Compact ClockPill face visible only during the pill end of the morph
                Row {
                    anchors.centerIn: parent
                    spacing: 8
                    opacity: (pane._settled && !root.expanded) ? 1.0 : 0.0
                    visible: opacity > 0.01
                    Behavior on opacity { enabled: pane._settled && !root.reducedMotion; NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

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

                // Fullscreen Lock Content (Dual-Tone Hero Clock + Auth Card + Full-Bleed Media Card)
                // Anchored strictly in screen-space so Welcome Back never jumps upward during unlock collapse.
                Item {
                    id: lockContent
                    x: -morphBox.x
                    y: -morphBox.y
                    width: pane.width
                    height: pane.height
                    opacity: (pane._settled && root.expanded && !root._exiting) ? 1.0 : 0.0
                    scale: (pane._settled && root.expanded && !root._exiting) ? 1.0 : 0.96
                    visible: opacity > 0.01
                    transformOrigin: Item.Center

                    Behavior on opacity {
                        enabled: pane._settled && !root.reducedMotion
                        SequentialAnimation {
                            PauseAnimation { duration: (root.expanded && !root._exiting) ? 100 : 0 }
                            NumberAnimation { duration: (root.expanded && !root._exiting) ? 240 : 120; easing.type: Easing.OutCubic }
                        }
                    }
                    Behavior on scale {
                        enabled: pane._settled && !root.reducedMotion
                        SequentialAnimation {
                            PauseAnimation { duration: (root.expanded && !root._exiting) ? 80 : 0 }
                            NumberAnimation { duration: (root.expanded && !root._exiting) ? 280 : 120; easing.type: Easing.Bezier; easing.bezierCurve: (root.expanded && !root._exiting) ? Theme.curveEnter : Theme.curveExit }
                        }
                    }

                    // Clicking anywhere keeps password field focused
                    MouseArea {
                        anchors.fill: parent
                        onClicked: pane.keepInputFocus()
                    }

                    // Center hero column
                    Column {
                        anchors.centerIn: parent
                        spacing: 18
                        width: 360

                        // 1. DUAL-TONE HERO CLOCK WITH OPTICAL ALIGNMENT (TextMetrics.tightBoundingRect)
                        Column {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: 10

                            Item {
                                id: heroClock
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: Math.round(heroClockRow.implicitWidth)
                                height: Math.max(60, Math.ceil(heroDigitMetrics.tightBoundingRect.height))

                                readonly property int opticalTopOffset: Math.round(
                                    heroDigitMetrics.tightBoundingRect.y - heroDigitMetrics.boundingRect.y
                                )

                                TextMetrics {
                                    id: heroDigitMetrics
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 80
                                    font.weight: Font.Bold
                                    text: "00"
                                }

                                Row {
                                    id: heroClockRow
                                    spacing: 4

                                    Text {
                                        id: heroHours
                                        y: -heroClock.opticalTopOffset
                                        text: root.formatHours(root.now)
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 80
                                        font.weight: Font.Bold
                                        color: Theme.primary
                                    }

                                    Text {
                                        id: heroColon
                                        y: -heroClock.opticalTopOffset - 4
                                        text: ":"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 72
                                        font.weight: Font.Bold
                                        color: Theme.alpha(Theme.text, 0.42)
                                    }

                                    Text {
                                        id: heroMinutes
                                        y: -heroClock.opticalTopOffset
                                        text: root.formatMinutes(root.now)
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 80
                                        font.weight: Font.Bold
                                        color: Theme.secondary
                                    }

                                    Rectangle {
                                        visible: !Prefs.clock24h
                                        y: Math.max(0, heroClock.height - height)
                                        width: Math.round(amPmTxt.implicitWidth) + 14
                                        height: 24
                                        radius: Theme.radiusSm
                                        color: Theme.alpha(Theme.surfaceHigh, 0.86)
                                        border.width: 1
                                        border.color: Theme.borderSoft

                                        Text {
                                            id: amPmTxt
                                            anchors.centerIn: parent
                                            text: root.formatAmPm(root.now)
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 12
                                            font.weight: Font.Bold
                                            color: Theme.text
                                        }
                                    }
                                }
                            }

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: root.formatDate(root.now)
                                font.family: Theme.fontFamily
                                font.pixelSize: 16
                                font.weight: Font.DemiBold
                                color: Theme.subtext
                            }
                        }

                        // 2. AUTH GLASS CARD (Dynamic Password Pill + Animated Dots + Compact Adaptive State Band)
                        Rectangle {
                            id: authCard
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 336
                            height: Math.round(authCol.implicitHeight) + 32
                            radius: Theme.radius + 6
                            color: Theme.alpha(Theme.surfaceContainer, 0.86)
                            border.width: 1
                            border.color: root.phase === "failed" || root.phase === "error"
                                        ? Theme.error
                                        : (root.granted ? Theme.success : Theme.pillBorder)

                            Behavior on height {
                                NumberAnimation {
                                    duration: root.reducedMotion ? 0 : Theme.animFast
                                    easing.type: Easing.OutCubic
                                }
                            }

                            Behavior on border.color {
                                ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast }
                            }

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

                            // Double opacity pulse on repeated auth errors (zero infinite loops; preserves binding)
                            SequentialAnimation {
                                id: errorFlashAnim
                                NumberAnimation { target: authStatusRow; property: "flashOpacity"; to: 0.28; duration: 85; easing.type: Easing.InOutQuad }
                                NumberAnimation { target: authStatusRow; property: "flashOpacity"; to: 1.0;  duration: 95; easing.type: Easing.InOutQuad }
                                NumberAnimation { target: authStatusRow; property: "flashOpacity"; to: 0.28; duration: 85; easing.type: Easing.InOutQuad }
                                NumberAnimation { target: authStatusRow; property: "flashOpacity"; to: 1.0;  duration: 95; easing.type: Easing.InOutQuad }
                            }

                            Connections {
                                target: root
                                function onShakeTickChanged() {
                                    if (root.shakeTick > 0) {
                                        pane.clearInputAndFocus();
                                        if (!root.reducedMotion) {
                                            shakeAnim.restart();
                                            errorFlashAnim.restart();
                                        }
                                    }
                                }
                                function onExpandedChanged() {
                                    if (root.expanded && pane.isPrimary) {
                                        pane.clearInputAndFocus();
                                    } else if (!root.expanded) {
                                        errorFlashAnim.stop();
                                        authStatusRow.flashOpacity = 1.0;
                                        shakeAnim.stop();
                                        authCard.shakeX = 0;
                                        pane.showPassword = false;
                                    }
                                }
                                function onLockedChanged() {
                                    if (!root.locked) {
                                        errorFlashAnim.stop();
                                        authStatusRow.flashOpacity = 1.0;
                                        shakeAnim.stop();
                                        authCard.shakeX = 0;
                                        pane.showPassword = false;
                                        if (pwInput.text !== "")
                                            pwInput.text = "";
                                        pane.syncDots(0);
                                    }
                                }
                            }

                            Column {
                                id: authCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.topMargin: 16
                                anchors.leftMargin: 18
                                anchors.rightMargin: 18
                                spacing: 10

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

                                // Dynamic-width Password Pill (compact when empty, expands smoothly while typing)
                                Rectangle {
                                    id: pwPill
                                    anchors.horizontalCenter: parent.horizontalCenter

                                    readonly property int maxPillW: authCol.width
                                    readonly property int compactPillW: Math.max(
                                        196,
                                        Math.min(maxPillW, Math.ceil(pwPlaceholderMetrics.advanceWidth) + 96)
                                    )

                                    implicitWidth: pwInput.text.length > 0 ? maxPillW : compactPillW
                                    width: implicitWidth
                                    height: 42
                                    radius: Math.round(height / 2)
                                    color: Theme.alpha(Theme.surfaceLow, 0.94)
                                    border.width: 1
                                    border.color: root.phase === "failed" || root.phase === "error"
                                                ? Theme.error
                                                : (pwInput.activeFocus ? Theme.accent : Theme.borderSoft)

                                    Behavior on implicitWidth {
                                        NumberAnimation {
                                            duration: root.reducedMotion ? 0 : Theme.durFastSpatial
                                            easing.type: Easing.OutCubic
                                        }
                                    }
                                    Behavior on border.color {
                                        ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast }
                                    }

                                    TextMetrics {
                                        id: pwPlaceholderMetrics
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 13
                                        text: root.busy ? "Verifying..." : "Enter password"
                                    }

                                    // Smart Left Icon: PAM spinner while checking, or 1-click Reveal Password toggle
                                    Rectangle {
                                        id: revealBtn
                                        anchors.left: parent.left
                                        anchors.leftMargin: 6
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 30
                                        height: 30
                                        radius: revealMa.pressed ? 8 : 15
                                        color: pane.showPassword
                                            ? Theme.accentTint
                                            : (revealMa.containsMouse ? Theme.bgHover : "transparent")
                                        border.width: pane.showPassword ? 1 : 0
                                        border.color: Theme.accentBorder

                                        Behavior on radius {
                                            NumberAnimation {
                                                duration: root.reducedMotion ? 0 : Theme.durFastEffects
                                                easing.type: Easing.OutCubic
                                            }
                                        }
                                        Behavior on color {
                                            ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast }
                                        }

                                        StateLayer {
                                            id: revealState
                                            autoRipple: false
                                            hovered: revealMa.containsMouse
                                            pressed: revealMa.pressed
                                            radius: revealBtn.radius
                                            tint: Theme.accent
                                            z: 1
                                        }

                                        // PAM checking spinner (runs strictly while busy & locked, 0% cost when idle)
                                        Icon {
                                            id: busySpinner
                                            visible: root.busy
                                            anchors.centerIn: parent
                                            text: "󰑐"
                                            size: 14
                                            color: Theme.accent
                                            z: 2

                                            RotationAnimator on rotation {
                                                running: root.busy && root.locked && !root.reducedMotion
                                                from: 0
                                                to: 360
                                                duration: 900
                                                loops: Animation.Infinite
                                            }
                                        }

                                        // Password visibility toggle icon
                                        Icon {
                                            visible: !root.busy
                                            anchors.centerIn: parent
                                            text: pane.showPassword ? "󰈈" : (pwInput.text.length > 0 ? "󰈉" : "󰌾")
                                            size: 14
                                            color: pane.showPassword
                                                ? Theme.accent
                                                : (revealMa.containsMouse ? Theme.text : Theme.subtext)
                                            z: 2
                                        }

                                        MouseArea {
                                            id: revealMa
                                            anchors.fill: parent
                                            enabled: !root.busy && !root.granted
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onPressed: (mouse) => revealState.triggerRipple(mouse.x, mouse.y)
                                            onClicked: {
                                                pane.showPassword = !pane.showPassword;
                                                pane.keepInputFocus();
                                            }
                                        }
                                    }

                                    // Input stage holding both the real TextInput and pure-QML animated dots
                                    Item {
                                        id: inputStage
                                        anchors.left: revealBtn.right
                                        anchors.right: submitChip.left
                                        anchors.top: parent.top
                                        anchors.bottom: parent.bottom
                                        anchors.leftMargin: 6
                                        anchors.rightMargin: 6
                                        clip: true

                                        ListModel {
                                            id: dotModel
                                        }

                                        // Placeholder text (fades cleanly out as soon as user types)
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            text: root.busy ? "Verifying..." : "Enter password"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 13
                                            color: root.busy ? Theme.accent : Theme.subtext
                                            elide: Text.ElideRight
                                            opacity: pwInput.text.length === 0 ? 1.0 : 0.0

                                            Behavior on opacity {
                                                NumberAnimation {
                                                    duration: root.reducedMotion ? 0 : Theme.animFast
                                                    easing.type: Easing.OutCubic
                                                }
                                            }
                                        }

                                        // Pure-QML animated character dots (diamond -> circle morph + delayRemove exit)
                                        ListView {
                                            id: dotList
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            height: 18
                                            orientation: ListView.Horizontal
                                            spacing: 2
                                            interactive: false
                                            clip: true
                                            model: dotModel
                                            opacity: (!pane.showPassword && pwInput.text.length > 0) ? 1.0 : 0.0
                                            visible: opacity > 0.01

                                            Behavior on opacity {
                                                NumberAnimation {
                                                    duration: root.reducedMotion ? 0 : Theme.animFast
                                                    easing.type: Easing.OutCubic
                                                }
                                            }

                                            delegate: Item {
                                                id: dotDel
                                                width: 11
                                                height: dotList.height

                                                ListView.onRemove: {
                                                    initDotAnim.stop();
                                                    if (!root.reducedMotion && !pane._bulkRemoving)
                                                        removeDotAnim.start();
                                                }

                                                SequentialAnimation {
                                                    id: initDotAnim
                                                    running: !root.reducedMotion

                                                    ParallelAnimation {
                                                        NumberAnimation {
                                                            target: dotShape
                                                            property: "opacity"
                                                            from: 0.0
                                                            to: 1.0
                                                            duration: Math.round(100 * Theme.animScale)
                                                            easing.type: Easing.OutCubic
                                                        }
                                                        NumberAnimation {
                                                            target: dotShape
                                                            property: "scale"
                                                            from: 0.25
                                                            to: 1.20
                                                            duration: Math.round(120 * Theme.animScale)
                                                            easing.type: Easing.OutCubic
                                                        }
                                                    }
                                                    PauseAnimation {
                                                        duration: Math.round(85 * Theme.animScale)
                                                    }
                                                    ParallelAnimation {
                                                        NumberAnimation {
                                                            target: dotShape
                                                            property: "radius"
                                                            to: 4
                                                            duration: Math.round(135 * Theme.animScale)
                                                            easing.type: Easing.OutCubic
                                                        }
                                                        NumberAnimation {
                                                            target: dotShape
                                                            property: "rotation"
                                                            to: 0
                                                            duration: Math.round(135 * Theme.animScale)
                                                            easing.type: Easing.OutCubic
                                                        }
                                                        NumberAnimation {
                                                            target: dotShape
                                                            property: "scale"
                                                            to: 1.0
                                                            duration: Math.round(135 * Theme.animScale)
                                                            easing.type: Easing.OutCubic
                                                        }
                                                        ColorAnimation {
                                                            target: dotShape
                                                            property: "color"
                                                            to: Theme.text
                                                            duration: Math.round(135 * Theme.animScale)
                                                        }
                                                    }
                                                }

                                                SequentialAnimation {
                                                    id: removeDotAnim
                                                    PropertyAction { target: dotDel; property: "ListView.delayRemove"; value: true }
                                                    ParallelAnimation {
                                                        NumberAnimation {
                                                            target: dotShape
                                                            property: "opacity"
                                                            to: 0.0
                                                            duration: Math.round(105 * Theme.animScale)
                                                            easing.type: Easing.OutCubic
                                                        }
                                                        NumberAnimation {
                                                            target: dotShape
                                                            property: "scale"
                                                            to: 0.35
                                                            duration: Math.round(105 * Theme.animScale)
                                                            easing.type: Easing.OutCubic
                                                        }
                                                    }
                                                    PropertyAction { target: dotDel; property: "ListView.delayRemove"; value: false }
                                                }

                                                Rectangle {
                                                    id: dotShape
                                                    anchors.centerIn: parent
                                                    width: 8
                                                    height: 8
                                                    radius: root.reducedMotion ? 4 : 2
                                                    rotation: root.reducedMotion ? 0 : 45
                                                    scale: 1.0
                                                    opacity: 1.0
                                                    color: root.reducedMotion ? Theme.text : Theme.accent
                                                }
                                            }
                                        }

                                        // Real focused TextInput (single source of truth for PAM)
                                        TextInput {
                                            id: pwInput
                                            anchors.fill: parent
                                            verticalAlignment: Text.AlignVCenter
                                            echoMode: pane.showPassword ? TextInput.Normal : TextInput.Password
                                            passwordCharacter: "•"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 14
                                            color: Theme.text
                                            selectionColor: Theme.accent
                                            selectedTextColor: Theme.fgAccent
                                            cursorVisible: pane.showPassword && activeFocus
                                            opacity: pane.showPassword ? 1.0 : 0.0
                                            enabled: root.acceptsInput
                                            focus: pane.isPrimary && root.locked
                                            clip: true

                                            onActiveFocusChanged: {
                                                if (!activeFocus && pane.isPrimary && root.locked && root.expanded && !root.unlocking) {
                                                    Qt.callLater(function() {
                                                        pane.keepInputFocus();
                                                    });
                                                }
                                            }

                                            onAccepted: root.submitPassword(pwInput.text)
                                            onTextChanged: {
                                                pane.syncDots(text.length);
                                                if (text.length === 0 && pane.showPassword)
                                                    pane.showPassword = false;
                                                if ((root.phase === "failed" || root.phase === "error") && text.length > 0) {
                                                    root.phase = "idle";
                                                    root.statusMsg = "";
                                                }
                                            }
                                            Keys.onPressed: (ev) => {
                                                if (ev.key === Qt.Key_CapsLock || ev.key === Qt.Key_NumLock
                                                    || ev.key === Qt.Key_Mode_switch || ev.key === Qt.Key_ISO_Next_Group) {
                                                    root.scheduleKbProbe();
                                                } else if (ev.key === Qt.Key_Escape) {
                                                    pwInput.text = "";
                                                    pane.showPassword = false;
                                                    ev.accepted = true;
                                                }
                                            }
                                        }
                                    }

                                    Chip {
                                        id: submitChip
                                        anchors.right: parent.right
                                        anchors.rightMargin: 5
                                        anchors.verticalCenter: parent.verticalCenter
                                        icon: root.busy ? "󰑐" : (root.granted ? "󰄬" : "󰁔")
                                        active: pwInput.text.length > 0 || root.granted
                                        chipHeight: 32
                                        padX: 10
                                        onClicked: {
                                            root.submitPassword(pwInput.text);
                                            pane.keepInputFocus();
                                        }
                                    }
                                }

                                // 3. COMPACT ADAPTIVE STATE / ERROR FEEDBACK BAND (collapses cleanly when idle)
                                Item {
                                    id: statusBand
                                    width: parent.width
                                    height: statusBand.hasNotice ? 18 : 0
                                    visible: height > 0
                                    clip: true

                                    readonly property bool hasAuthMsg: root.statusMsg !== ""
                                    readonly property bool hasKbNotice: root.capsLock || root.numLock || root.kbLayout !== ""
                                    readonly property bool hasNotice: hasAuthMsg || hasKbNotice

                                    Behavior on height {
                                        NumberAnimation {
                                            duration: root.reducedMotion ? 0 : Theme.animFast
                                            easing.type: Easing.OutCubic
                                        }
                                    }
                                    readonly property string kbSummary: {
                                        const items = [];
                                        if (root.capsLock)
                                            items.push("Caps Lock ON");
                                        if (root.numLock)
                                            items.push("Num Lock ON");
                                        if (root.kbLayout !== "")
                                            items.push(root.kbLayout);
                                        return items.join(" · ");
                                    }

                                    TextMetrics {
                                        id: statusMsgMetrics
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                        text: root.statusMsg
                                    }

                                    TextMetrics {
                                        id: kbSummaryMetrics
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        font.weight: root.capsLock ? Font.DemiBold : Font.Medium
                                        text: statusBand.kbSummary
                                    }

                                    // Auth error / status message (double opacity pulse via errorFlashAnim)
                                    Row {
                                        id: authStatusRow
                                        property real flashOpacity: 1.0

                                        anchors.centerIn: parent
                                        spacing: 6
                                        opacity: (statusBand.hasAuthMsg ? 1.0 : 0.0) * authStatusRow.flashOpacity
                                        scale: statusBand.hasAuthMsg ? 1.0 : 0.92
                                        visible: opacity > 0.01

                                        Behavior on opacity {
                                            NumberAnimation {
                                                duration: root.reducedMotion ? 0 : Theme.animFast
                                                easing.type: Easing.OutCubic
                                            }
                                        }
                                        Behavior on scale {
                                            NumberAnimation {
                                                duration: root.reducedMotion ? 0 : Theme.animFast
                                                easing.type: Easing.OutCubic
                                            }
                                        }

                                        Rectangle {
                                            visible: root.capsLock
                                            anchors.verticalCenter: parent.verticalCenter
                                            height: 16
                                            width: Math.round(inlineCapsTxt.implicitWidth) + 10
                                            radius: Theme.radiusPill
                                            color: Theme.alpha(Theme.warning, 0.22)
                                            border.width: 1
                                            border.color: Theme.warning

                                            Text {
                                                id: inlineCapsTxt
                                                anchors.centerIn: parent
                                                text: "󰪛 CAPS"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 9
                                                font.weight: Font.Bold
                                                color: Theme.warning
                                            }
                                        }

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: root.statusMsg
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            font.weight: Font.DemiBold
                                            color: root.granted ? Theme.success
                                                 : ((root.phase === "failed" || root.phase === "error") ? Theme.error : Theme.subtext)
                                            elide: Text.ElideRight
                                            width: Math.min(Math.ceil(statusMsgMetrics.advanceWidth) + 2, statusBand.width - (root.capsLock ? 68 : 8))
                                            horizontalAlignment: Text.AlignHCenter
                                        }
                                    }

                                    // Discreet combined Caps / Num / Layout notice when no auth message is shown
                                    Row {
                                        anchors.centerIn: parent
                                        spacing: 6
                                        opacity: (!statusBand.hasAuthMsg && statusBand.hasKbNotice) ? 1.0 : 0.0
                                        scale: (!statusBand.hasAuthMsg && statusBand.hasKbNotice) ? 1.0 : 0.92
                                        visible: opacity > 0.01

                                        Behavior on opacity {
                                            NumberAnimation {
                                                duration: root.reducedMotion ? 0 : Theme.animFast
                                                easing.type: Easing.OutCubic
                                            }
                                        }
                                        Behavior on scale {
                                            NumberAnimation {
                                                duration: root.reducedMotion ? 0 : Theme.animFast
                                                easing.type: Easing.OutCubic
                                            }
                                        }

                                        Icon {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: root.capsLock ? "󰪛" : (root.numLock ? "󰎠" : "󰌌")
                                            size: 12
                                            color: root.capsLock ? Theme.warning : Theme.subtext
                                        }

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: statusBand.kbSummary
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            font.weight: root.capsLock ? Font.DemiBold : Font.Medium
                                            color: root.capsLock ? Theme.warning : Theme.subtext
                                            elide: Text.ElideRight
                                            width: Math.min(Math.ceil(kbSummaryMetrics.advanceWidth) + 2, statusBand.width - 24)
                                        }
                                    }
                                }
                            }
                        }

                        // 4. FULL-BLEED ALBUM-ART MEDIA CARD (controlled by Prefs.lockShowMedia)
                        Rectangle {
                            id: lockMediaCard
                            visible: Prefs.lockShowMedia && MediaService.hasPlayer && (MediaService.playing || MediaService.title !== "")
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 336
                            height: 82
                            radius: Theme.radius + 6
                            color: Theme.alpha(Theme.surfaceContainer, 0.86)
                            border.width: 0
                            clip: true

                            // True rounded-corner album art clipped cleanly inside card radius (zero corner leaks)
                            RoundedArt {
                                id: lockMediaArt
                                anchors.fill: parent
                                anchors.margins: 1
                                radius: Math.max(0, lockMediaCard.radius - 1)
                                borderWidth: 0
                                color: "transparent"
                                fallbackIcon: ""
                                cacheImage: false
                                maxSourceWidth: 360
                                maxSourceHeight: 140
                                source: (root.locked && lockMediaCard.visible && MediaService.art !== "") ? MediaService.art : ""
                                opacity: ready ? 1.0 : 0.0

                                Behavior on opacity {
                                    NumberAnimation {
                                        duration: root.reducedMotion ? 0 : Theme.animNormal
                                        easing.type: Easing.OutCubic
                                    }
                                }
                            }

                            // Directional dark horizontal gradient scrim: strong behind text (left), softer over art (right)
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: 1
                                radius: Math.max(0, lockMediaCard.radius - 1)
                                gradient: Gradient {
                                    orientation: Gradient.Horizontal
                                    GradientStop { position: 0.0;  color: Theme.alpha(Theme.surface, 0.90) }
                                    GradientStop { position: 0.52; color: Theme.alpha(Theme.surface, 0.78) }
                                    GradientStop { position: 0.80; color: Theme.alpha(Theme.surface, 0.54) }
                                    GradientStop { position: 1.0;  color: Theme.alpha(Theme.surface, 0.36) }
                                }
                            }

                            // Crisp 1px top border drawn above cover art & scrim for clean sealed corners
                            Rectangle {
                                anchors.fill: parent
                                radius: lockMediaCard.radius
                                color: "transparent"
                                border.width: 1
                                border.color: Theme.pillBorder
                                z: 10
                            }

                            // Foreground metadata + Prev / Play-Pause / Next controls
                            Row {
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 12
                                spacing: 10

                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.max(80, parent.width - lockMediaBtns.width - 10)
                                    spacing: 3

                                    Text {
                                        width: parent.width
                                        text: MediaService.title !== "" ? MediaService.title : "Now Playing"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 13
                                        font.weight: Font.Bold
                                        color: Theme.text
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        width: parent.width
                                        text: MediaService.artist !== "" ? MediaService.artist : MediaService.playerLabel
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        font.weight: Font.Medium
                                        color: Theme.subtext
                                        elide: Text.ElideRight
                                    }
                                }

                                Row {
                                    id: lockMediaBtns
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 6

                                    // Previous track
                                    Rectangle {
                                        id: lmPrevBtn
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 30
                                        height: 30
                                        radius: lmPrevMa.pressed ? 8 : 15
                                        color: lmPrevMa.containsMouse ? Theme.bgHover : Theme.alpha(Theme.surfaceHighest, 0.62)
                                        border.width: 1
                                        border.color: lmPrevMa.containsMouse ? Theme.accentBorder : Theme.borderSoft

                                        Behavior on radius { NumberAnimation { duration: root.reducedMotion ? 0 : Theme.durFastEffects; easing.type: Easing.OutCubic } }
                                        Behavior on color { ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast } }

                                        StateLayer {
                                            id: lmPrevState
                                            autoRipple: false
                                            hovered: lmPrevMa.containsMouse
                                            pressed: lmPrevMa.pressed
                                            radius: lmPrevBtn.radius
                                            tint: Theme.accent
                                            z: 1
                                        }

                                        Icon {
                                            anchors.centerIn: parent
                                            text: "󰒮"
                                            size: 13
                                            color: Theme.text
                                            z: 2
                                        }

                                        MouseArea {
                                            id: lmPrevMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onPressed: (mouse) => lmPrevState.triggerRipple(mouse.x, mouse.y)
                                            onClicked: {
                                                MediaService.prev();
                                                pane.keepInputFocus();
                                            }
                                        }
                                    }

                                    // Play / Pause (accented M3 pill)
                                    Rectangle {
                                        id: lmPlayBtn
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 38
                                        height: 32
                                        radius: lmPlayMa.pressed ? 8 : (MediaService.playing ? 11 : 16)
                                        color: MediaService.playing ? Theme.accent : Theme.alpha(Theme.surfaceHighest, 0.78)
                                        border.width: 1
                                        border.color: MediaService.playing ? Theme.accent : (lmPlayMa.containsMouse ? Theme.accentBorder : Theme.borderSoft)

                                        Behavior on radius { NumberAnimation { duration: root.reducedMotion ? 0 : Theme.durFastEffects; easing.type: Easing.OutCubic } }
                                        Behavior on color { ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast } }

                                        StateLayer {
                                            id: lmPlayState
                                            autoRipple: false
                                            hovered: lmPlayMa.containsMouse
                                            pressed: lmPlayMa.pressed
                                            radius: lmPlayBtn.radius
                                            tint: MediaService.playing ? Theme.fgAccent : Theme.accent
                                            z: 1
                                        }

                                        Icon {
                                            anchors.centerIn: parent
                                            text: MediaService.playing ? "󰏤" : "󰐊"
                                            size: 14
                                            color: MediaService.playing ? Theme.fgAccent : Theme.accent
                                            z: 2
                                        }

                                        MouseArea {
                                            id: lmPlayMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onPressed: (mouse) => lmPlayState.triggerRipple(mouse.x, mouse.y)
                                            onClicked: {
                                                MediaService.playPause();
                                                pane.keepInputFocus();
                                            }
                                        }
                                    }

                                    // Next track
                                    Rectangle {
                                        id: lmNextBtn
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 30
                                        height: 30
                                        radius: lmNextMa.pressed ? 8 : 15
                                        color: lmNextMa.containsMouse ? Theme.bgHover : Theme.alpha(Theme.surfaceHighest, 0.62)
                                        border.width: 1
                                        border.color: lmNextMa.containsMouse ? Theme.accentBorder : Theme.borderSoft

                                        Behavior on radius { NumberAnimation { duration: root.reducedMotion ? 0 : Theme.durFastEffects; easing.type: Easing.OutCubic } }
                                        Behavior on color { ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast } }

                                        StateLayer {
                                            id: lmNextState
                                            autoRipple: false
                                            hovered: lmNextMa.containsMouse
                                            pressed: lmNextMa.pressed
                                            radius: lmNextBtn.radius
                                            tint: Theme.accent
                                            z: 1
                                        }

                                        Icon {
                                            anchors.centerIn: parent
                                            text: "󰒭"
                                            size: 13
                                            color: Theme.text
                                            z: 2
                                        }

                                        MouseArea {
                                            id: lmNextMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onPressed: (mouse) => lmNextState.triggerRipple(mouse.x, mouse.y)
                                            onClicked: {
                                                MediaService.next();
                                                pane.keepInputFocus();
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
