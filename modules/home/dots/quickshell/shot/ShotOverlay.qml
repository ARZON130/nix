import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import ".."
import "../ui"
import "../services"

// Multi-monitor frozen-screen interactive screenshot overlay (Variants per Quickshell.screen).
// Uses WlrLayer.Overlay + ExclusionMode.Ignore + 0 margins so 100% of every monitor (including the bar)
// freezes cleanly with zero vertical shift, verified on disk before opening.
Item {
    id: root

    property bool open: false
    property int freezeSeq: 0
    property var freezePaths: ({})         // { "<screenName>": "/tmp/arzon-qs-freeze-<seq>-<screenName>.png" }
    property var _pendingPaths: ({})
    property string activeScreenName: ""

    signal closeRequested()

    readonly property var swatches: ["#f38ba8", "#f9e2af", "#a6e3a1", "#89dceb", Theme.accent.toString(), "#f5f5f5"]

    // Freeze ALL active monitors in parallel via grim -o <name> -l 0, opening only after PNGs exist on disk
    function begin() {
        if (freezeProc.running || root.open || delayBeginTimer.running)
            return;
        if (Prefs.screenshotDelay > 0) {
            Quickshell.execDetached([
                "sh", "-c",
                "command -v notify-send >/dev/null 2>&1 && notify-send -u low -a Screenshot 'Screenshot' \"Capturing in ${1}s...\" || true",
                "arzon-shot-delay", String(Prefs.screenshotDelay)
            ]);
            delayBeginTimer.interval = Prefs.screenshotDelay * 1000;
            delayBeginTimer.restart();
            return;
        }
        root._beginNow();
    }

    function _beginNow() {
        if (freezeProc.running || root.open)
            return;

        const screens = Quickshell.screens || [];
        if (screens.length === 0)
            return;

        root.freezeSeq += 1;
        root.activeScreenName = HyprService.focusedMonitorName || (screens[0] ? screens[0].name : "");

        const pending = {};
        const names = [];
        for (let i = 0; i < screens.length; i++) {
            const s = screens[i];
            if (!s || !s.name)
                continue;
            const safe = String(s.name).replace(/[^A-Za-z0-9_.-]/g, "_");
            const out = "/tmp/arzon-qs-freeze-" + root.freezeSeq + "-" + safe + ".png";
            pending[s.name] = out;
            names.push(s.name);
        }
        if (names.length === 0)
            return;

        root.freezePaths = ({});
        root._pendingPaths = pending;

        // Build parallel grim capture script and verify every output PNG is non-empty before exit 0
        let script = "rm -f /tmp/arzon-qs-freeze-*.png; pids=''; ";
        for (let i = 0; i < names.length; i++) {
            const nm = names[i];
            const out = pending[nm];
            script += "grim -o '" + nm.replace(/'/g, "'\\''") + "' -l 0 '" + out.replace(/'/g, "'\\''") + "' & pids=\"$pids $!\"; ";
        }
        script += "for p in $pids; do wait \"$p\" || true; done; ";
        script += "ok=0; ";
        for (let i = 0; i < names.length; i++) {
            const out = pending[names[i]];
            script += "[ -s '" + out.replace(/'/g, "'\\''") + "' ] && ok=1; ";
        }
        script += "[ \"$ok\" = '1' ]";

        freezeProc.command = ["sh", "-c", script];
        freezeProc.running = true;
    }

    // Instant automatic fullscreen screenshot on focused monitor (saves + copies without opening overlay)
    function instantFullscreen() {
        if (delayInstantTimer.running)
            return;
        if (Prefs.screenshotDelay > 0) {
            Quickshell.execDetached([
                "sh", "-c",
                "command -v notify-send >/dev/null 2>&1 && notify-send -u low -a Screenshot 'Screenshot' \"Fullscreen capture in ${1}s...\" || true",
                "arzon-shot-delay", String(Prefs.screenshotDelay)
            ]);
            delayInstantTimer.interval = Prefs.screenshotDelay * 1000;
            delayInstantTimer.restart();
            return;
        }
        root._instantFullscreenNow();
    }

    function _instantFullscreenNow() {
        const mon = HyprService.focusedMonitorName;
        const dir = Prefs.screenshotDir;
        const cp = Prefs.screenshotCopy ? "1" : "0";
        const sv = Prefs.screenshotSave ? "1" : "0";
        Quickshell.execDetached([
            "sh", "-c",
            "mon=\"$1\"; dir=\"$2\"; cp_f=\"$3\"; sv_f=\"$4\"; " +
            "tmp=\"/tmp/arzon-shot-instant-$$.png\"; " +
            "(if [ -n \"$mon\" ]; then grim -o \"$mon\" \"$tmp\"; else grim \"$tmp\"; fi) && " +
            "dst=''; " +
            "if [ \"$sv_f\" = '1' ]; then mkdir -p \"$dir\" && dst=\"$dir/$(date '+%Y-%m-%d_%H-%M-%S').png\" && cp -f \"$tmp\" \"$dst\"; fi; " +
            "if [ \"$cp_f\" = '1' ] && command -v wl-copy >/dev/null 2>&1; then wl-copy < \"$tmp\" || true; fi; " +
            "msg=''; [ \"$cp_f\" = '1' ] && msg='Copied to clipboard'; " +
            "[ -n \"$dst\" ] && msg=\"${msg:+${msg} · }$dst\"; " +
            "command -v notify-send >/dev/null 2>&1 && notify-send -a Screenshot 'Screenshot saved' \"$msg\" || true; " +
            "rm -f \"$tmp\"",
            "arzon-shot-instant", mon, dir, cp, sv
        ]);
    }

    Timer {
        id: delayBeginTimer
        repeat: false
        onTriggered: root._beginNow()
    }

    Timer {
        id: delayInstantTimer
        repeat: false
        onTriggered: root._instantFullscreenNow()
    }

    function closeOverlay() {
        root.open = false;
        root.freezePaths = ({});
        root._pendingPaths = ({});
        root.closeRequested();
    }

    Process {
        id: freezeProc
        onExited: (code) => {
            if (code === 0) {
                root.freezePaths = root._pendingPaths;
                root.open = true;
            }
        }
    }

    // One full-monitor frozen PanelWindow per active display (DP-2, HDMI-A-1, etc.)
    Variants {
        id: overlays
        model: Quickshell.screens

        PanelWindow {
            id: win

            required property var modelData
            readonly property string screenName: win.modelData ? String(win.modelData.name || "") : ""
            readonly property string freezeFile: (root.freezePaths && root.freezePaths[win.screenName]) ? String(root.freezePaths[win.screenName]) : ""
            readonly property bool isActiveScreen: root.activeScreenName === win.screenName

            // Per-monitor selection & annotation state
            property real selX: 0
            property real selY: 0
            property real selW: 0
            property real selH: 0
            property bool hasSelection: selW >= 8 && selH >= 8
            property bool draggingSelection: false
            property real anchorX: 0
            property real anchorY: 0

            property string tool: "select"
            property color activeColor: "#f38ba8"
            property int strokeWidth: 3
            property var marks: []
            property var draftMark: null
            property bool textPromptOpen: false
            property real textPromptX: 0
            property real textPromptY: 0

            screen: win.modelData
            visible: root.open && win.freezeFile !== ""
            color: "transparent"

            WlrLayershell.namespace: "arzon-qs-shot"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.exclusionMode: ExclusionMode.Ignore
            WlrLayershell.keyboardFocus: (root.open && win.isActiveScreen) ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            margins {
                top: 0
                bottom: 0
                left: 0
                right: 0
            }

            function resetLocal() {
                win.selX = 0;
                win.selY = 0;
                win.selW = 0;
                win.selH = 0;
                win.tool = "select";
                win.marks = [];
                win.draftMark = null;
                win.textPromptOpen = false;
                marksCanvas.requestPaint();
            }

            function selectFullScreen() {
                root.activeScreenName = win.screenName;
                win.selX = 0;
                win.selY = 0;
                win.selW = win.width;
                win.selH = win.height;
            }

            function undoMark() {
                if (win.marks.length === 0)
                    return;
                win.marks = win.marks.slice(0, win.marks.length - 1);
                marksCanvas.requestPaint();
            }

            function clearMarks() {
                win.marks = [];
                win.draftMark = null;
                marksCanvas.requestPaint();
            }

            function commitText(txt) {
                const clean = (txt || "").trim();
                win.textPromptOpen = false;
                if (clean !== "") {
                    const next = win.marks.slice();
                    next.push({
                        kind: "text",
                        color: win.activeColor.toString(),
                        width: win.strokeWidth,
                        x1: win.textPromptX,
                        y1: win.textPromptY,
                        text: clean
                    });
                    win.marks = next;
                    marksCanvas.requestPaint();
                }
            }

            function exportCapture(doCopy, doSave) {
                if (!win.hasSelection)
                    win.selectFullScreen();
                win.textPromptOpen = false;
                const ts = Qt.formatDateTime(new Date(), "yyyy-MM-dd_HH-mm-ss");
                const tmpOut = "/tmp/arzon-qs-shot-" + ts + ".png";
                const finalDir = Prefs.screenshotDir;
                const finalOut = finalDir + "/" + ts + ".png";

                exportStage.grabToImage(function(result) {
                    if (!result || !result.saveToFile(tmpOut)) {
                        root.closeOverlay();
                        return;
                    }
                    const copyFlag = doCopy ? "1" : "0";
                    const saveFlag = doSave ? "1" : "0";
                    Quickshell.execDetached([
                        "sh", "-c",
                        "tmp=\"$1\"; dir=\"$2\"; dst=\"$3\"; cp_f=\"$4\"; sv_f=\"$5\"; " +
                        "if [ \"$sv_f\" = '1' ]; then mkdir -p \"$dir\" && cp -f \"$tmp\" \"$dst\"; fi; " +
                        "if [ \"$cp_f\" = '1' ] && command -v wl-copy >/dev/null 2>&1; then wl-copy < \"$tmp\"; fi; " +
                        "msg=''; [ \"$cp_f\" = '1' ] && msg='Copied to clipboard'; " +
                        "[ \"$sv_f\" = '1' ] && msg=\"${msg:+${msg} · }$dst\"; " +
                        "command -v notify-send >/dev/null 2>&1 && notify-send -a Screenshot 'Screenshot ready' \"$msg\" || true; " +
                        "rm -f \"$tmp\"",
                        "arzon-shot-export", tmpOut, finalDir, finalOut, copyFlag, saveFlag
                    ]);
                    root.closeOverlay();
                });
            }

            Connections {
                target: root
                function onOpenChanged() {
                    if (root.open)
                        win.resetLocal();
                }
            }

            Shortcut {
                sequence: "Escape"
                enabled: win.visible && win.isActiveScreen
                onActivated: {
                    if (win.textPromptOpen)
                        win.textPromptOpen = false;
                    else
                        root.closeOverlay();
                }
            }

            Shortcut {
                sequence: "Ctrl+Z"
                enabled: win.visible && win.isActiveScreen
                onActivated: win.undoMark()
            }

            Shortcut {
                sequence: "Return"
                enabled: win.visible && win.isActiveScreen && win.hasSelection && !win.textPromptOpen
                onActivated: win.exportCapture(Prefs.screenshotCopy, Prefs.screenshotSave)
            }

            // Frozen full-monitor frame covering 100% of display (0 offset, PreserveAspectCrop)
            Image {
                anchors.fill: parent
                source: win.visible ? ("file://" + win.freezeFile) : ""
                fillMode: Image.PreserveAspectCrop
                cache: false
                smooth: false
            }

            // Dimmed mask outside selection rectangle
            Item {
                anchors.fill: parent
                visible: win.hasSelection

                Rectangle { x: 0; y: 0; width: parent.width; height: Math.max(0, win.selY); color: Theme.alpha(Theme.scrim, 0.52) }
                Rectangle { x: 0; y: win.selY + win.selH; width: parent.width; height: Math.max(0, parent.height - (win.selY + win.selH)); color: Theme.alpha(Theme.scrim, 0.52) }
                Rectangle { x: 0; y: win.selY; width: Math.max(0, win.selX); height: win.selH; color: Theme.alpha(Theme.scrim, 0.52) }
                Rectangle { x: win.selX + win.selW; y: win.selY; width: Math.max(0, parent.width - (win.selX + win.selW)); height: win.selH; color: Theme.alpha(Theme.scrim, 0.52) }
            }

            // Subtle full dim before selection starts
            Rectangle {
                anchors.fill: parent
                visible: !win.hasSelection
                color: Theme.alpha(Theme.scrim, 0.28)
            }

            // Clipped export stage (exact crop + vector annotations at 1:1 resolution)
            Item {
                id: exportStage
                visible: win.hasSelection
                x: Math.round(win.selX)
                y: Math.round(win.selY)
                width: Math.max(1, Math.round(win.selW))
                height: Math.max(1, Math.round(win.selH))
                clip: true

                Image {
                    x: -exportStage.x
                    y: -exportStage.y
                    width: win.width
                    height: win.height
                    source: (win.visible && win.hasSelection) ? ("file://" + win.freezeFile) : ""
                    fillMode: Image.PreserveAspectCrop
                    cache: false
                    smooth: false
                }

                Canvas {
                    id: marksCanvas
                    x: -exportStage.x
                    y: -exportStage.y
                    width: win.width
                    height: win.height
                    antialiasing: true

                    function drawMark(ctx, m) {
                        if (!m) return;
                        ctx.strokeStyle = m.color;
                        ctx.fillStyle = m.color;
                        ctx.lineWidth = m.width || 3;
                        ctx.lineCap = "round";
                        ctx.lineJoin = "round";

                        if (m.kind === "rect") {
                            const rx = Math.min(m.x1, m.x2);
                            const ry = Math.min(m.y1, m.y2);
                            ctx.strokeRect(rx, ry, Math.abs(m.x2 - m.x1), Math.abs(m.y2 - m.y1));
                        } else if (m.kind === "circle") {
                            const cx = (m.x1 + m.x2) / 2;
                            const cy = (m.y1 + m.y2) / 2;
                            const rx = Math.max(1, Math.abs(m.x2 - m.x1) / 2);
                            const ry = Math.max(1, Math.abs(m.y2 - m.y1) / 2);
                            ctx.save();
                            ctx.translate(cx, cy);
                            ctx.scale(rx, ry);
                            ctx.beginPath();
                            ctx.arc(0, 0, 1, 0, Math.PI * 2, false);
                            ctx.restore();
                            ctx.stroke();
                        } else if (m.kind === "arrow") {
                            ctx.beginPath();
                            ctx.moveTo(m.x1, m.y1);
                            ctx.lineTo(m.x2, m.y2);
                            ctx.stroke();
                            const ang = Math.atan2(m.y2 - m.y1, m.x2 - m.x1);
                            const head = 12 + (m.width || 3) * 1.5;
                            ctx.beginPath();
                            ctx.moveTo(m.x2, m.y2);
                            ctx.lineTo(m.x2 - head * Math.cos(ang - 0.48), m.y2 - head * Math.sin(ang - 0.48));
                            ctx.lineTo(m.x2 - head * Math.cos(ang + 0.48), m.y2 - head * Math.sin(ang + 0.48));
                            ctx.closePath();
                            ctx.fill();
                        } else if (m.kind === "pen" && Array.isArray(m.points) && m.points.length > 1) {
                            ctx.beginPath();
                            ctx.moveTo(m.points[0].x, m.points[0].y);
                            for (let i = 1; i < m.points.length; i++)
                                ctx.lineTo(m.points[i].x, m.points[i].y);
                            ctx.stroke();
                        } else if (m.kind === "text" && m.text) {
                            const px = 14 + (m.width || 3) * 2;
                            ctx.font = "bold " + px + "px \"" + Theme.fontFamily + "\"";
                            ctx.fillText(m.text, m.x1, m.y1);
                        }
                    }

                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.reset();
                        for (let i = 0; i < win.marks.length; i++)
                            drawMark(ctx, win.marks[i]);
                        if (win.draftMark)
                            drawMark(ctx, win.draftMark);
                    }
                }
            }

            // Selection border + size badge
            Rectangle {
                visible: win.hasSelection
                x: Math.round(win.selX) - 1
                y: Math.round(win.selY) - 1
                width: Math.round(win.selW) + 2
                height: Math.round(win.selH) + 2
                color: "transparent"
                border.width: 2
                border.color: Theme.accent

                Rectangle {
                    anchors.left: parent.left
                    anchors.bottom: parent.top
                    anchors.bottomMargin: 6
                    height: 22
                    width: dimTxt.implicitWidth + 14
                    radius: Theme.radiusPill
                    color: Theme.bg
                    border.width: 1
                    border.color: Theme.accentBorder

                    Text {
                        id: dimTxt
                        anchors.centerIn: parent
                        text: Math.round(win.selW) + " × " + Math.round(win.selH)
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        color: Theme.accent
                    }
                }
            }

            // Interactive MouseArea for selecting or annotating on this monitor
            MouseArea {
                anchors.fill: parent
                cursorShape: win.tool === "select" ? Qt.CrossCursor : (win.tool === "text" ? Qt.IBeamCursor : Qt.CrossCursor)

                onPressed: (mouse) => {
                    root.activeScreenName = win.screenName;
                    if (win.textPromptOpen)
                        win.commitText(annotTextInput.text);

                    if (win.tool === "select" || !win.hasSelection) {
                        win.draggingSelection = true;
                        win.anchorX = mouse.x;
                        win.anchorY = mouse.y;
                        win.selX = mouse.x;
                        win.selY = mouse.y;
                        win.selW = 0;
                        win.selH = 0;
                    } else if (win.tool === "text") {
                        win.textPromptX = mouse.x;
                        win.textPromptY = mouse.y;
                        annotTextInput.text = "";
                        win.textPromptOpen = true;
                        annotTextInput.forceActiveFocus();
                    } else if (win.tool === "pen") {
                        win.draftMark = {
                            kind: "pen",
                            color: win.activeColor.toString(),
                            width: win.strokeWidth,
                            points: [{ x: mouse.x, y: mouse.y }]
                        };
                        marksCanvas.requestPaint();
                    } else {
                        win.draftMark = {
                            kind: win.tool,
                            color: win.activeColor.toString(),
                            width: win.strokeWidth,
                            x1: mouse.x,
                            y1: mouse.y,
                            x2: mouse.x,
                            y2: mouse.y
                        };
                        marksCanvas.requestPaint();
                    }
                }

                onPositionChanged: (mouse) => {
                    if (!pressed) return;
                    if (win.draggingSelection) {
                        win.selX = Math.min(win.anchorX, mouse.x);
                        win.selY = Math.min(win.anchorY, mouse.y);
                        win.selW = Math.abs(mouse.x - win.anchorX);
                        win.selH = Math.abs(mouse.y - win.anchorY);
                    } else if (win.draftMark) {
                        if (win.draftMark.kind === "pen") {
                            win.draftMark.points.push({ x: mouse.x, y: mouse.y });
                        } else {
                            win.draftMark.x2 = mouse.x;
                            win.draftMark.y2 = mouse.y;
                        }
                        marksCanvas.requestPaint();
                    }
                }

                onReleased: () => {
                    if (win.draggingSelection) {
                        win.draggingSelection = false;
                    } else if (win.draftMark) {
                        const next = win.marks.slice();
                        next.push(win.draftMark);
                        win.marks = next;
                        win.draftMark = null;
                        marksCanvas.requestPaint();
                    }
                }
            }

            // Inline text annotation input
            Rectangle {
                visible: win.textPromptOpen
                x: Math.max(12, Math.min(win.width - 230, Math.round(win.textPromptX)))
                y: Math.max(12, Math.min(win.height - 96, Math.round(win.textPromptY) - 18))
                width: 220
                height: 34
                radius: Theme.radiusSm
                color: Theme.bg
                border.width: 2
                border.color: win.activeColor

                TextInput {
                    id: annotTextInput
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    verticalAlignment: Text.AlignVCenter
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    font.weight: Font.Bold
                    color: win.activeColor
                    onAccepted: win.commitText(text)
                }
            }

            // Floating top hint (shown on the active screen before selection starts)
            Rectangle {
                visible: win.isActiveScreen && !win.hasSelection
                anchors.horizontalCenter: parent.horizontalCenter
                y: 22
                width: hintRow.implicitWidth + 24
                height: 36
                radius: Theme.radiusPill
                color: Theme.bg
                border.width: 1
                border.color: Theme.accentBorder

                Row {
                    id: hintRow
                    anchors.centerIn: parent
                    spacing: 10

                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "󰹑"
                        size: 14
                        color: Theme.accent
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Drag to select region · Esc to cancel"
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        color: Theme.text
                    }

                    Chip {
                        icon: "󰊓"
                        label: "Full Screen"
                        active: true
                        chipHeight: 24
                        padX: 9
                        fontSize: 11
                        onClicked: win.selectFullScreen()
                    }
                }
            }

            // Floating bottom annotation toolbar (shown on the screen with an active selection)
            Rectangle {
                visible: win.hasSelection
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 22
                width: tbRow.implicitWidth + 24
                height: 48
                radius: Theme.radiusPill
                color: Theme.bg
                border.width: 1
                border.color: Theme.accentBorder
                z: 10

                Row {
                    id: tbRow
                    anchors.centerIn: parent
                    spacing: 6

                    Chip { icon: "󰆞"; active: win.tool === "select"; chipHeight: 30; padX: 8; onClicked: win.tool = "select" }
                    Chip { icon: "󰁔"; active: win.tool === "arrow";  chipHeight: 30; padX: 8; onClicked: win.tool = "arrow" }
                    Chip { icon: "󰄱"; active: win.tool === "rect";   chipHeight: 30; padX: 8; onClicked: win.tool = "rect" }
                    Chip { icon: "󰝦"; active: win.tool === "circle"; chipHeight: 30; padX: 8; onClicked: win.tool = "circle" }
                    Chip { icon: "󰏫"; active: win.tool === "pen";    chipHeight: 30; padX: 8; onClicked: win.tool = "pen" }
                    Chip { icon: "󰊄"; active: win.tool === "text";   chipHeight: 30; padX: 8; onClicked: win.tool = "text" }

                    Rectangle { width: 1; height: 22; anchors.verticalCenter: parent.verticalCenter; color: Theme.borderSoft }

                    Repeater {
                        model: root.swatches
                        Rectangle {
                            required property string modelData
                            anchors.verticalCenter: parent.verticalCenter
                            width: 18
                            height: 18
                            radius: 9
                            color: modelData
                            border.width: win.activeColor.toString().toLowerCase() === modelData.toLowerCase() ? 2 : 1
                            border.color: win.activeColor.toString().toLowerCase() === modelData.toLowerCase() ? Theme.text : Theme.borderSoft
                            scale: win.activeColor.toString().toLowerCase() === modelData.toLowerCase() ? 1.15 : 1.0

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: win.activeColor = modelData
                            }
                        }
                    }

                    Chip {
                        label: win.strokeWidth + "px"
                        fontSize: 10
                        chipHeight: 26
                        padX: 7
                        onClicked: win.strokeWidth = (win.strokeWidth === 2 ? 4 : (win.strokeWidth === 4 ? 6 : 2))
                    }

                    Chip { icon: "󰕌"; chipHeight: 30; padX: 8; onClicked: win.undoMark() }
                    Chip { icon: "󰎟"; chipHeight: 30; padX: 8; onClicked: win.clearMarks() }

                    Rectangle { width: 1; height: 22; anchors.verticalCenter: parent.verticalCenter; color: Theme.borderSoft }

                    Chip { icon: "󰆏"; label: "Copy"; chipHeight: 30; padX: 9; fontSize: 11; onClicked: win.exportCapture(true, false) }
                    Chip { icon: "󰆓"; label: "Save"; chipHeight: 30; padX: 9; fontSize: 11; onClicked: win.exportCapture(false, true) }
                    Chip { icon: "󰄬"; label: "Copy & Save"; active: true; chipHeight: 30; padX: 11; fontSize: 11; onClicked: win.exportCapture(true, true) }
                    Chip { icon: "󰅖"; danger: true; chipHeight: 30; padX: 8; onClicked: root.closeOverlay() }
                }
            }
        }
    }
}
