import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import ".."
import "../ui"
import "../services"

// Frozen-screen interactive screenshot overlay with floating bottom annotation toolbar
// (Arrow, Rectangle, Circle, Pen, Text, Swatches, Undo/Clear, Copy / Save / Copy+Save)
// plus dedicated instant fullscreen screenshot action (zero editor delay).
PanelWindow {
    id: root

    property bool open: false
    property string freezePath: ""
    property string pendingFreezePath: ""
    property int freezeSeq: 0

    // Selection rectangle in logical screen pixels
    property real selX: 0
    property real selY: 0
    property real selW: 0
    property real selH: 0
    property bool hasSelection: selW >= 8 && selH >= 8
    property bool draggingSelection: false
    property real anchorX: 0
    property real anchorY: 0

    // Annotation state: "select" | "arrow" | "rect" | "circle" | "pen" | "text"
    property string tool: "select"
    property color activeColor: "#f38ba8"
    property int strokeWidth: 3
    property var marks: []            // committed marks [{kind, color, width, x1,y1,x2,y2, points, text}]
    property var draftMark: null      // in-progress mark while dragging
    property bool textPromptOpen: false
    property real textPromptX: 0
    property real textPromptY: 0

    signal closeRequested()

    readonly property var swatches: ["#f38ba8", "#f9e2af", "#a6e3a1", "#89dceb", Theme.accent.toString(), "#f5f5f5"]

    visible: root.open
    color: "transparent"

    WlrLayershell.namespace: "arzon-qs-shot"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    function resetState() {
        root.selX = 0;
        root.selY = 0;
        root.selW = 0;
        root.selH = 0;
        root.tool = "select";
        root.marks = [];
        root.draftMark = null;
        root.textPromptOpen = false;
        marksCanvas.requestPaint();
    }

    // Open frozen interactive screenshot overlay on focused monitor
    function begin() {
        if (freezeProc.running || root.open)
            return;
        root.resetState();
        const mon = HyprService.focusedMonitorName;
        for (let i = 0; i < Quickshell.screens.length; i++) {
            if (Quickshell.screens[i] && Quickshell.screens[i].name === mon) {
                root.screen = Quickshell.screens[i];
                break;
            }
        }
        root.freezeSeq += 1;
        const out = "/tmp/arzon-qs-freeze-" + root.freezeSeq + ".png";
        root.freezePath = "";
        root.pendingFreezePath = out;
        freezeProc.command = [
            "sh", "-c",
            "rm -f /tmp/arzon-qs-freeze-*.png; " +
            "if [ -n \"$1\" ]; then grim -o \"$1\" \"$2\"; else grim \"$2\"; fi",
            "arzon-shot-freeze", mon, out
        ];
        freezeProc.running = true;
    }

    // Instant automatic fullscreen screenshot (saves + copies without opening overlay)
    function instantFullscreen() {
        const mon = HyprService.focusedMonitorName;
        const dir = Prefs.screenshotDir;
        Quickshell.execDetached([
            "sh", "-c",
            "mkdir -p \"$2\" && out=\"$2/$(date '+%Y-%m-%d_%H-%M-%S').png\" && " +
            "(if [ -n \"$1\" ]; then grim -o \"$1\" \"$out\"; else grim \"$out\"; fi) && " +
            "(command -v wl-copy >/dev/null 2>&1 && wl-copy < \"$out\" || true) && " +
            "(command -v notify-send >/dev/null 2>&1 && notify-send -a Screenshot 'Screenshot saved' \"Copied & saved · $out\" || true)",
            "arzon-shot-instant", mon, dir
        ]);
    }

    function selectFullScreen() {
        root.selX = 0;
        root.selY = 0;
        root.selW = root.width;
        root.selH = root.height;
    }

    function undoMark() {
        if (root.marks.length === 0)
            return;
        const next = root.marks.slice(0, root.marks.length - 1);
        root.marks = next;
        marksCanvas.requestPaint();
    }

    function clearMarks() {
        root.marks = [];
        root.draftMark = null;
        marksCanvas.requestPaint();
    }

    function commitText(txt) {
        const clean = (txt || "").trim();
        root.textPromptOpen = false;
        if (clean !== "") {
            const next = root.marks.slice();
            next.push({
                kind: "text",
                color: root.activeColor.toString(),
                width: root.strokeWidth,
                x1: root.textPromptX,
                y1: root.textPromptY,
                text: clean
            });
            root.marks = next;
            marksCanvas.requestPaint();
        }
    }

    function exportCapture(doCopy, doSave) {
        if (!root.hasSelection)
            root.selectFullScreen();
        root.textPromptOpen = false;
        const ts = Qt.formatDateTime(new Date(), "yyyy-MM-dd_HH-mm-ss");
        const tmpOut = "/tmp/arzon-qs-shot-" + ts + ".png";
        const finalDir = Prefs.screenshotDir;
        const finalOut = finalDir + "/" + ts + ".png";

        // Grab the exact cropped frozen image + vector annotations cleanly at 1:1 resolution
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

    function closeOverlay() {
        root.open = false;
        root.textPromptOpen = false;
        root.freezePath = "";
        root.pendingFreezePath = "";
        root.closeRequested();
    }

    Process {
        id: freezeProc
        onExited: (code) => {
            if (code === 0 && root.pendingFreezePath !== "") {
                root.freezePath = root.pendingFreezePath;
                root.open = true;
            }
        }
    }

    Shortcut {
        sequence: "Escape"
        enabled: root.open
        onActivated: {
            if (root.textPromptOpen)
                root.textPromptOpen = false;
            else
                root.closeOverlay();
        }
    }

    Shortcut {
        sequence: "Ctrl+Z"
        enabled: root.open
        onActivated: root.undoMark()
    }

    Shortcut {
        sequence: "Return"
        enabled: root.open && root.hasSelection && !root.textPromptOpen
        onActivated: root.exportCapture(Prefs.screenshotCopy, Prefs.screenshotSave)
    }

    // Frozen full-monitor image underneath
    Image {
        id: frozenBg
        anchors.fill: parent
        source: (root.open && root.freezePath !== "") ? ("file://" + root.freezePath) : ""
        fillMode: Image.Stretch
        cache: false
    }

    // Dimmed overlay outside the selection box
    Item {
        anchors.fill: parent
        visible: root.hasSelection

        Rectangle { x: 0; y: 0; width: parent.width; height: Math.max(0, root.selY); color: Theme.alpha(Theme.scrim, 0.52) }
        Rectangle { x: 0; y: root.selY + root.selH; width: parent.width; height: Math.max(0, parent.height - (root.selY + root.selH)); color: Theme.alpha(Theme.scrim, 0.52) }
        Rectangle { x: 0; y: root.selY; width: Math.max(0, root.selX); height: root.selH; color: Theme.alpha(Theme.scrim, 0.52) }
        Rectangle { x: root.selX + root.selW; y: root.selY; width: Math.max(0, parent.width - (root.selX + root.selW)); height: root.selH; color: Theme.alpha(Theme.scrim, 0.52) }
    }

    // Subtle full dim before selection starts
    Rectangle {
        anchors.fill: parent
        visible: !root.hasSelection
        color: Theme.alpha(Theme.scrim, 0.28)
    }

    // Clipped export stage representing the exact selected crop + annotations (used by grabToImage!)
    Item {
        id: exportStage
        visible: root.hasSelection
        x: Math.round(root.selX)
        y: Math.round(root.selY)
        width: Math.max(1, Math.round(root.selW))
        height: Math.max(1, Math.round(root.selH))
        clip: true

        Image {
            x: -exportStage.x
            y: -exportStage.y
            width: root.width
            height: root.height
            source: (root.open && root.hasSelection && root.freezePath !== "") ? ("file://" + root.freezePath) : ""
            fillMode: Image.Stretch
            cache: false
        }

        Canvas {
            id: marksCanvas
            x: -exportStage.x
            y: -exportStage.y
            width: root.width
            height: root.height
            antialiasing: true

            function drawMark(ctx, m) {
                if (!m)
                    return;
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
                for (let i = 0; i < root.marks.length; i++)
                    drawMark(ctx, root.marks[i]);
                if (root.draftMark)
                    drawMark(ctx, root.draftMark);
            }
        }
    }

    // Crisp selection border + size badge (outside exportStage so border isn't baked into PNG)
    Rectangle {
        visible: root.hasSelection
        x: Math.round(root.selX) - 1
        y: Math.round(root.selY) - 1
        width: Math.round(root.selW) + 2
        height: Math.round(root.selH) + 2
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
                text: Math.round(root.selW) + " × " + Math.round(root.selH)
                font.family: Theme.fontFamily
                font.pixelSize: 11
                font.weight: Font.Bold
                color: Theme.accent
            }
        }
    }

    // Interactive MouseArea for selecting region OR drawing annotations
    MouseArea {
        anchors.fill: parent
        cursorShape: root.tool === "select" ? Qt.CrossCursor : (root.tool === "text" ? Qt.IBeamCursor : Qt.CrossCursor)

        onPressed: (mouse) => {
            if (root.textPromptOpen)
                root.commitText(annotTextInput.text);

            if (root.tool === "select" || !root.hasSelection) {
                root.draggingSelection = true;
                root.anchorX = mouse.x;
                root.anchorY = mouse.y;
                root.selX = mouse.x;
                root.selY = mouse.y;
                root.selW = 0;
                root.selH = 0;
            } else if (root.tool === "text") {
                root.textPromptX = mouse.x;
                root.textPromptY = mouse.y;
                annotTextInput.text = "";
                root.textPromptOpen = true;
                annotTextInput.forceActiveFocus();
            } else if (root.tool === "pen") {
                root.draftMark = {
                    kind: "pen",
                    color: root.activeColor.toString(),
                    width: root.strokeWidth,
                    points: [{ x: mouse.x, y: mouse.y }]
                };
                marksCanvas.requestPaint();
            } else {
                root.draftMark = {
                    kind: root.tool,
                    color: root.activeColor.toString(),
                    width: root.strokeWidth,
                    x1: mouse.x,
                    y1: mouse.y,
                    x2: mouse.x,
                    y2: mouse.y
                };
                marksCanvas.requestPaint();
            }
        }

        onPositionChanged: (mouse) => {
            if (!pressed)
                return;
            if (root.draggingSelection) {
                root.selX = Math.min(root.anchorX, mouse.x);
                root.selY = Math.min(root.anchorY, mouse.y);
                root.selW = Math.abs(mouse.x - root.anchorX);
                root.selH = Math.abs(mouse.y - root.anchorY);
            } else if (root.draftMark) {
                if (root.draftMark.kind === "pen") {
                    root.draftMark.points.push({ x: mouse.x, y: mouse.y });
                } else {
                    root.draftMark.x2 = mouse.x;
                    root.draftMark.y2 = mouse.y;
                }
                marksCanvas.requestPaint();
            }
        }

        onReleased: () => {
            if (root.draggingSelection) {
                root.draggingSelection = false;
            } else if (root.draftMark) {
                const next = root.marks.slice();
                next.push(root.draftMark);
                root.marks = next;
                root.draftMark = null;
                marksCanvas.requestPaint();
            }
        }
    }

    // Inline text annotation input box
    Rectangle {
        visible: root.textPromptOpen
        x: Math.max(12, Math.min(root.width - 230, Math.round(root.textPromptX)))
        y: Math.max(12, Math.min(root.height - 96, Math.round(root.textPromptY) - 18))
        width: 220
        height: 34
        radius: Theme.radiusSm
        color: Theme.bg
        border.width: 2
        border.color: root.activeColor

        TextInput {
            id: annotTextInput
            anchors.fill: parent
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            verticalAlignment: Text.AlignVCenter
            font.family: Theme.fontFamily
            font.pixelSize: 13
            font.weight: Font.Bold
            color: root.activeColor
            onAccepted: root.commitText(text)
        }
    }

    // Floating top hint when no region is selected yet
    Rectangle {
        visible: !root.hasSelection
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
                onClicked: root.selectFullScreen()
            }
        }
    }

    // Floating bottom annotation toolbar (Lucid/Ryoku style)
    Rectangle {
        visible: root.hasSelection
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

            // Drawing Tools
            Chip { icon: "󰆞"; active: root.tool === "select"; chipHeight: 30; padX: 8; onClicked: root.tool = "select" }
            Chip { icon: "󰁔"; active: root.tool === "arrow";  chipHeight: 30; padX: 8; onClicked: root.tool = "arrow" }
            Chip { icon: "󰄱"; active: root.tool === "rect";   chipHeight: 30; padX: 8; onClicked: root.tool = "rect" }
            Chip { icon: "󰝦"; active: root.tool === "circle"; chipHeight: 30; padX: 8; onClicked: root.tool = "circle" }
            Chip { icon: "󰏫"; active: root.tool === "pen";    chipHeight: 30; padX: 8; onClicked: root.tool = "pen" }
            Chip { icon: "󰊄"; active: root.tool === "text";   chipHeight: 30; padX: 8; onClicked: root.tool = "text" }

            Rectangle { width: 1; height: 22; anchors.verticalCenter: parent.verticalCenter; color: Theme.borderSoft }

            // Color Swatches
            Repeater {
                model: root.swatches
                Rectangle {
                    required property string modelData
                    anchors.verticalCenter: parent.verticalCenter
                    width: 18
                    height: 18
                    radius: 9
                    color: modelData
                    border.width: root.activeColor.toString().toLowerCase() === modelData.toLowerCase() ? 2 : 1
                    border.color: root.activeColor.toString().toLowerCase() === modelData.toLowerCase() ? Theme.text : Theme.borderSoft
                    scale: root.activeColor.toString().toLowerCase() === modelData.toLowerCase() ? 1.15 : 1.0

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.activeColor = modelData
                    }
                }
            }

            // Stroke size cycle
            Chip {
                label: root.strokeWidth + "px"
                fontSize: 10
                chipHeight: 26
                padX: 7
                onClicked: root.strokeWidth = (root.strokeWidth === 2 ? 4 : (root.strokeWidth === 4 ? 6 : 2))
            }

            // Undo & Clear
            Chip { icon: "󰕌"; chipHeight: 30; padX: 8; onClicked: root.undoMark() }
            Chip { icon: "󰎟"; chipHeight: 30; padX: 8; onClicked: root.clearMarks() }

            Rectangle { width: 1; height: 22; anchors.verticalCenter: parent.verticalCenter; color: Theme.borderSoft }

            // Export Actions: Copy, Save, Copy & Save, Cancel
            Chip { icon: "󰆏"; label: "Copy"; chipHeight: 30; padX: 9; fontSize: 11; onClicked: root.exportCapture(true, false) }
            Chip { icon: "󰆓"; label: "Save"; chipHeight: 30; padX: 9; fontSize: 11; onClicked: root.exportCapture(false, true) }
            Chip { icon: "󰄬"; label: "Copy & Save"; active: true; chipHeight: 30; padX: 11; fontSize: 11; onClicked: root.exportCapture(true, true) }
            Chip { icon: "󰅖"; danger: true; chipHeight: 30; padX: 8; onClicked: root.closeOverlay() }
        }
    }
}
