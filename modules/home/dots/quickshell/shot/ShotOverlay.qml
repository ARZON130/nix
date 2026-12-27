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
// Supports: Region Select + Corner Handles, Annotations (Arrow/Rect/Circle/Pen/Text/Solid #000000 Redact),
// Color Picker + Pixel Loupe (#HEX & RGB), OCR (eng+por), Secure QR Reader (--sensitive),
// Floating Reference Pin, Satty Editor, KDE Connect Phone Share, Copy, and Save.
Item {
    id: root

    property bool open: false
    property int freezeSeq: 0
    property int pinFileSeq: 0
    property var freezePaths: ({})         // { "<screenName>": "/tmp/arzon-qs-freeze-<seq>-<screenName>.png" }
    property var _pendingPaths: ({})
    property string activeScreenName: ""

    signal closeRequested()
    signal pinRequested(string filePath, string screenName, int px, int py, int pw, int ph)
    signal exportCaptureRequested(string tmpPath, string finalDir, string finalPath, bool doCopy, bool doSave)
    signal instantCaptureRequested(string monitorName, string finalDir, string finalPath, bool doCopy, bool doSave)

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

        // Pre-create /tmp/arzon-pins so Pin saveToFile always succeeds, then capture all screens in parallel
        let script = "mkdir -p /tmp/arzon-pins; rm -f /tmp/arzon-qs-freeze-*.png; pids=''; ";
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
        const ts = Qt.formatDateTime(new Date(), "yyyy-MM-dd_HH-mm-ss");
        const dst = dir + "/" + ts + ".png";
        SoundService.playScreenshot();
        root.instantCaptureRequested(mon, dir, dst, Prefs.screenshotCopy, Prefs.screenshotSave);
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
            property bool adjustingCorner: false
            property real anchorX: 0
            property real anchorY: 0

            property real cursorX: 0
            property real cursorY: 0
            property bool pointerInside: false

            property string tool: "select"
            property color activeColor: "#f38ba8"
            property int strokeWidth: 3
            property var marks: []
            property var draftMark: null
            property int redactRev: 0
            property bool textPromptOpen: false
            property real textPromptX: 0
            property real textPromptY: 0
            property color swatchExportColor: "#000000"

            readonly property bool colorPickerActive: win.tool === "color"
            readonly property bool loupeVisible: win.visible && win.pointerInside && win.colorPickerActive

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

            function restoreKeyFocus() {
                if (win.visible && win.isActiveScreen && !win.textPromptOpen)
                    shotKeyFocus.forceActiveFocus();
            }

            onVisibleChanged: {
                if (win.visible && win.isActiveScreen)
                    Qt.callLater(win.restoreKeyFocus);
            }

            onIsActiveScreenChanged: {
                if (win.visible && win.isActiveScreen)
                    Qt.callLater(win.restoreKeyFocus);
            }

            onToolChanged: {
                if (win.tool !== "text" && win.textPromptOpen)
                    win.commitText(annotTextInput.text);
                if (!win.textPromptOpen)
                    Qt.callLater(win.restoreKeyFocus);
            }

            onTextPromptOpenChanged: {
                if (!win.textPromptOpen)
                    Qt.callLater(win.restoreKeyFocus);
            }

            function redactMarks() {
                void win.redactRev;
                const out = [];
                for (let i = 0; i < win.marks.length; i++) {
                    if (win.marks[i] && win.marks[i].kind === "redact")
                        out.push(win.marks[i]);
                }
                if (win.draftMark && win.draftMark.kind === "redact")
                    out.push(win.draftMark);
                return out;
            }

            function resetLocal() {
                win.selX = 0;
                win.selY = 0;
                win.selW = 0;
                win.selH = 0;
                win.draggingSelection = false;
                win.adjustingCorner = false;
                win.tool = "select";
                win.marks = [];
                win.draftMark = null;
                win.redactRev += 1;
                win.textPromptOpen = false;
                marksCanvas.requestPaint();
            }

            function selectFullScreen() {
                root.activeScreenName = win.screenName;
                win.tool = "select";
                win.selX = 0;
                win.selY = 0;
                win.selW = win.width;
                win.selH = win.height;
            }

            function undoMark() {
                if (win.marks.length === 0)
                    return;
                win.marks = win.marks.slice(0, win.marks.length - 1);
                win.redactRev += 1;
                marksCanvas.requestPaint();
            }

            function clearMarks() {
                win.marks = [];
                win.draftMark = null;
                win.redactRev += 1;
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
                    SoundService.playScreenshot();
                    root.exportCaptureRequested(tmpOut, finalDir, finalOut, !!doCopy, !!doSave);
                    root.closeOverlay();
                });
            }

            function editInSatty() {
                if (!win.hasSelection)
                    win.selectFullScreen();
                win.textPromptOpen = false;
                const ts = Qt.formatDateTime(new Date(), "yyyy-MM-dd_HH-mm-ss");
                const tmpOut = "/tmp/arzon-qs-satty-" + ts + ".png";
                const finalDir = Prefs.screenshotDir;
                const finalOut = finalDir + "/" + ts + ".png";

                exportStage.grabToImage(function(result) {
                    if (!result || !result.saveToFile(tmpOut)) {
                        root.closeOverlay();
                        return;
                    }
                    Quickshell.execDetached([
                        "sh", "-c",
                        "tmp=\"$1\"; dir=\"$2\"; dst=\"$3\"; " +
                        "mkdir -p \"$dir\"; " +
                        "if ! command -v satty >/dev/null 2>&1; then " +
                        "  cp -f \"$tmp\" \"$dst\"; rm -f \"$tmp\"; " +
                        "  command -v notify-send >/dev/null 2>&1 && notify-send -u low -a Screenshot 'Satty unavailable' \"Saved raw image to $dst\" || true; " +
                        "  exit 0; " +
                        "fi; " +
                        "satty --filename \"$tmp\" --output-filename \"$dst\" --copy-command 'wl-copy -t image/png' --early-exit --save-after-copy >/dev/null 2>&1 || true; " +
                        "rm -f \"$tmp\"; " +
                        "if [ -s \"$dst\" ]; then " +
                        "  command -v wl-copy >/dev/null 2>&1 && wl-copy -t image/png < \"$dst\" || true; " +
                        "  command -v notify-send >/dev/null 2>&1 && notify-send -a Screenshot -i \"$dst\" 'Annotated screenshot saved' \"$dst\" || true; " +
                        "fi",
                        "arzon-shot-satty", tmpOut, finalDir, finalOut
                    ]);
                    root.closeOverlay();
                });
            }

            function sendToPhone() {
                if (!win.hasSelection)
                    win.selectFullScreen();
                win.textPromptOpen = false;
                const ts = Qt.formatDateTime(new Date(), "yyyy-MM-dd_HH-mm-ss");
                const tmpOut = "/tmp/arzon-qs-phone-" + ts + ".png";

                exportStage.grabToImage(function(result) {
                    if (!result || !result.saveToFile(tmpOut)) {
                        root.closeOverlay();
                        return;
                    }
                    Quickshell.execDetached([
                        "sh", "-c",
                        "f=\"$1\"; " +
                        "s=\"$HOME/.config/quickshell/scripts/kdeconnect-share.sh\"; " +
                        "[ -x \"$s\" ] || s=\"$HOME/arzon130/modules/home/dots/quickshell/scripts/kdeconnect-share.sh\"; " +
                        "if [ -x \"$s\" ]; then \"$s\" \"$f\" || true; " +
                        "else command -v notify-send >/dev/null 2>&1 && notify-send -u low -a Screenshot 'Send to Phone' 'kdeconnect-share.sh not found' || true; fi; " +
                        "rm -f \"$f\"",
                        "arzon-shot-phone", tmpOut
                    ]);
                    root.closeOverlay();
                });
            }

            function pinSelection() {
                if (!win.hasSelection)
                    win.selectFullScreen();
                win.textPromptOpen = false;
                root.pinFileSeq += 1;
                const ts = Qt.formatDateTime(new Date(), "yyyyMMdd_HHmmss");
                const pinPath = "/tmp/arzon-pins/pin-" + ts + "-" + root.pinFileSeq + ".png";
                const px = Math.round(win.selX);
                const py = Math.round(win.selY);
                const pw = Math.round(win.selW);
                const ph = Math.round(win.selH);
                const scr = win.screenName;

                exportStage.grabToImage(function(result) {
                    if (result && result.saveToFile(pinPath))
                        root.pinRequested(pinPath, scr, px, py, pw, ph);
                    root.closeOverlay();
                });
            }

            function extractTextOcr() {
                if (!win.hasSelection)
                    win.selectFullScreen();
                win.textPromptOpen = false;
                const ts = Qt.formatDateTime(new Date(), "yyyyMMdd_HHmmss_zzz");
                const tmpOut = "/tmp/arzon-qs-ocr-" + ts + ".png";

                exportStage.grabToImage(function(result) {
                    if (!result || !result.saveToFile(tmpOut)) {
                        root.closeOverlay();
                        return;
                    }
                    Quickshell.execDetached([
                        "sh", "-c",
                        "tmp=\"$1\"; " +
                        "if ! command -v tesseract >/dev/null 2>&1; then " +
                        "  command -v notify-send >/dev/null 2>&1 && notify-send -u low -a Screenshot 'OCR unavailable' 'tesseract is not installed yet (rebuild NixOS to enable)' || true; " +
                        "  rm -f \"$tmp\"; exit 0; " +
                        "fi; " +
                        "if ! txt=\"$(tesseract \"$tmp\" stdout --oem 1 --psm 6 -l eng+por --dpi 300 -c preserve_interword_spaces=1 2>/dev/null)\"; then " +
                        "  txt=\"$(tesseract \"$tmp\" stdout --oem 1 --psm 6 -l eng --dpi 300 -c preserve_interword_spaces=1 2>/dev/null || true)\"; " +
                        "fi; " +
                        "rm -f \"$tmp\"; " +
                        "clean=\"$(printf '%s' \"$txt\" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')\"; " +
                        "if [ -z \"$clean\" ]; then " +
                        "  command -v notify-send >/dev/null 2>&1 && notify-send -u low -a Screenshot 'OCR' 'No text detected in selection' || true; " +
                        "  exit 0; " +
                        "fi; " +
                        "if command -v wl-copy >/dev/null 2>&1; then printf '%s' \"$clean\" | wl-copy || true; fi; " +
                        "preview=\"$(printf '%s' \"$clean\" | tr '\\n' ' ' | sed 's/  */ /g' | cut -c1-140)\"; " +
                        "command -v notify-send >/dev/null 2>&1 && notify-send -a Screenshot 'OCR Text Copied' \"$preview\" || true",
                        "arzon-shot-ocr", tmpOut
                    ]);
                    root.closeOverlay();
                });
            }

            function scanQrCode() {
                if (!win.hasSelection)
                    win.selectFullScreen();
                win.textPromptOpen = false;
                const ts = Qt.formatDateTime(new Date(), "yyyyMMdd_HHmmss_zzz");
                const tmpOut = "/tmp/arzon-qs-qr-" + ts + ".png";

                exportStage.grabToImage(function(result) {
                    if (!result || !result.saveToFile(tmpOut)) {
                        root.closeOverlay();
                        return;
                    }
                    Quickshell.execDetached([
                        "sh", "-c",
                        "tmp=\"$1\"; " +
                        "if ! command -v zbarimg >/dev/null 2>&1; then " +
                        "  command -v notify-send >/dev/null 2>&1 && notify-send -u low -a Screenshot 'QR Scanner unavailable' 'zbar is not installed yet (rebuild NixOS to enable)' || true; " +
                        "  rm -f \"$tmp\"; exit 0; " +
                        "fi; " +
                        "val=\"$(zbarimg --raw -q -Sdisable -Sqrcode.enable \"$tmp\" 2>/dev/null | tr -d '\\r' || true)\"; " +
                        "rm -f \"$tmp\"; " +
                        "val=\"$(printf '%s' \"$val\" | sed 's/[[:space:]]*$//')\"; " +
                        "if [ -z \"$val\" ]; then " +
                        "  command -v notify-send >/dev/null 2>&1 && notify-send -u low -a Screenshot 'QR Scanner' 'No QR code detected in selection' || true; " +
                        "  exit 0; " +
                        "fi; " +
                        "if command -v wl-copy >/dev/null 2>&1; then printf '%s' \"$val\" | wl-copy --sensitive || true; fi; " +
                        "if printf '%s' \"$val\" | grep -qiE '^(otpauth://|WIFI:)|(secret|token|password|passwd|apikey|api_key|bearer|private[ _-]?key|totp|hotp)'; then " +
                        "  msg='Sensitive secret/OTP copied (excluded from clipboard history)'; " +
                        "elif [ \"${#val}\" -ge 32 ] && ! printf '%s' \"$val\" | grep -q '[[:space:]]' && ! printf '%s' \"$val\" | grep -qiE '^https?://'; then " +
                        "  msg='Token copied safely (excluded from clipboard history)'; " +
                        "else " +
                        "  preview=\"$(printf '%s' \"$val\" | tr '\\n' ' ' | cut -c1-80)\"; " +
                        "  msg=\"Copied securely (excluded from history): ${preview}\"; " +
                        "fi; " +
                        "command -v notify-send >/dev/null 2>&1 && notify-send -a Screenshot 'QR Code Copied' \"$msg\" || true",
                        "arzon-shot-qr", tmpOut
                    ]);
                    root.closeOverlay();
                });
            }

            function pickColorAt(px, py, copyRgb) {
                loupe.sampleAt(px, py, function(sample) {
                    const hexVal = sample && sample.hex ? sample.hex : "#000000";
                    const rgbVal = sample && sample.rgb ? sample.rgb : "rgb(0, 0, 0)";
                    const copied = copyRgb ? rgbVal : hexVal;
                    const body = copyRgb ? (rgbVal + "  ·  " + hexVal) : (hexVal + "  ·  " + rgbVal);
                    win.swatchExportColor = hexVal;
                    const swatchPath = "/tmp/arzon-qs-swatch-" + Qt.formatDateTime(new Date(), "HHmmsszzz") + ".png";

                    swatchExporter.grabToImage(function(res) {
                        const hasIcon = !!(res && res.saveToFile(swatchPath));
                        Quickshell.execDetached([
                            "sh", "-c",
                            "val=\"$1\"; body=\"$2\"; icon=\"$3\"; has_icon=\"$4\"; " +
                            "if command -v wl-copy >/dev/null 2>&1; then printf '%s' \"$val\" | wl-copy || true; fi; " +
                            "if command -v notify-send >/dev/null 2>&1; then " +
                            "  if [ \"$has_icon\" = '1' ] && [ -s \"$icon\" ]; then " +
                            "    notify-send -a Screenshot -i \"$icon\" 'Color Copied' \"$body\" || true; " +
                            "  else " +
                            "    notify-send -a Screenshot 'Color Copied' \"$body\" || true; " +
                            "  fi; " +
                            "fi; " +
                            "sleep 2; rm -f \"$icon\"",
                            "arzon-shot-color", copied, body, swatchPath, hasIcon ? "1" : "0"
                        ]);
                        root.closeOverlay();
                    }, Qt.size(48, 48));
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
                    else if (win.colorPickerActive)
                        win.tool = "select";
                    else
                        root.closeOverlay();
                }
            }

            Shortcut {
                sequence: "Ctrl+Z"
                enabled: win.visible && win.isActiveScreen && !win.textPromptOpen
                onActivated: win.undoMark()
            }

            Shortcut {
                sequence: "C"
                enabled: win.visible && win.isActiveScreen && !win.textPromptOpen
                onActivated: win.tool = (win.tool === "color" ? "select" : "color")
            }

            Shortcut {
                sequence: "B"
                enabled: win.visible && win.isActiveScreen && win.hasSelection && !win.textPromptOpen
                onActivated: win.tool = "redact"
            }

            Shortcut {
                sequence: "Return"
                enabled: win.visible && win.isActiveScreen && win.hasSelection && !win.textPromptOpen && !win.colorPickerActive
                onActivated: win.exportCapture(Prefs.screenshotCopy, Prefs.screenshotSave)
            }

            Shortcut {
                sequence: "Ctrl+S"
                enabled: win.visible && win.isActiveScreen && !win.colorPickerActive
                onActivated: {
                    if (win.textPromptOpen) {
                        win.commitText(annotTextInput.text);
                        Qt.callLater(function() {
                            win.exportCapture(false, true);
                        });
                    } else {
                        win.exportCapture(false, true);
                    }
                }
            }

            Shortcut {
                sequence: "Ctrl+C"
                enabled: win.visible && win.isActiveScreen && !win.colorPickerActive && !(win.textPromptOpen && annotTextInput.activeFocus)
                onActivated: win.exportCapture(true, false)
            }

            // Dedicated keyboard focus anchor so shortcuts stay active immediately on open and after tool clicks
            Item {
                id: shotKeyFocus
                anchors.fill: parent
                focus: win.visible && win.isActiveScreen && !win.textPromptOpen
            }

            // Offscreen 48x48 rounded color swatch renderer for Color Picker notifications
            Rectangle {
                id: swatchExporter
                x: -100
                y: -100
                width: 48
                height: 48
                radius: 12
                color: win.swatchExportColor
                border.width: 2
                border.color: "#ffffff"
            }

            // Frozen full-monitor frame covering 100% of display (0 offset, PreserveAspectCrop)
            Image {
                id: freezeBgImg
                anchors.fill: parent
                source: win.visible ? ("file://" + win.freezeFile) : ""
                fillMode: Image.PreserveAspectCrop
                cache: false
                smooth: false
            }

            // Dimmed mask outside selection rectangle (hidden in Color Picker mode for true colors)
            Item {
                anchors.fill: parent
                visible: win.hasSelection && !win.colorPickerActive

                Rectangle { x: 0; y: 0; width: parent.width; height: Math.max(0, win.selY); color: Theme.alpha(Theme.scrim, 0.52) }
                Rectangle { x: 0; y: win.selY + win.selH; width: parent.width; height: Math.max(0, parent.height - (win.selY + win.selH)); color: Theme.alpha(Theme.scrim, 0.52) }
                Rectangle { x: 0; y: win.selY; width: Math.max(0, win.selX); height: win.selH; color: Theme.alpha(Theme.scrim, 0.52) }
                Rectangle { x: win.selX + win.selW; y: win.selY; width: Math.max(0, parent.width - (win.selX + win.selW)); height: win.selH; color: Theme.alpha(Theme.scrim, 0.52) }
            }

            // Subtle full dim before selection starts (hidden in Color Picker mode)
            Rectangle {
                anchors.fill: parent
                visible: !win.hasSelection && !win.colorPickerActive
                color: Theme.alpha(Theme.scrim, 0.28)
            }

            // Clipped export stage (exact crop + vector annotations + solid #000000 redactions at 1:1 resolution)
            Item {
                id: exportStage
                visible: win.hasSelection && !win.colorPickerActive
                x: Math.round(win.selX)
                y: Math.round(win.selY)
                width: Math.max(1, Math.round(win.selW))
                height: Math.max(1, Math.round(win.selH))
                clip: true

                Image {
                    id: exportFreezeImg
                    x: -exportStage.x
                    y: -exportStage.y
                    width: win.width
                    height: win.height
                    source: (win.visible && win.hasSelection) ? ("file://" + win.freezeFile) : ""
                    fillMode: Image.PreserveAspectCrop
                    cache: false
                    smooth: false
                }

                // Solid #000000 redaction layer (100% opaque, zero alpha/feathering, sits above annotations
                // and is baked directly into exportStage.grabToImage for Copy/Save/Pin/Satty/Phone)
                Item {
                    id: redactLayer
                    z: 2
                    x: -exportStage.x
                    y: -exportStage.y
                    width: win.width
                    height: win.height

                    Repeater {
                        model: win.redactMarks()

                        Rectangle {
                            required property var modelData
                            readonly property int rx: Math.floor(Math.min(modelData.x1, modelData.x2))
                            readonly property int ry: Math.floor(Math.min(modelData.y1, modelData.y2))
                            readonly property int rw: Math.max(2, Math.ceil(Math.abs(modelData.x2 - modelData.x1)))
                            readonly property int rh: Math.max(2, Math.ceil(Math.abs(modelData.y2 - modelData.y1)))

                            x: rx
                            y: ry
                            width: rw
                            height: rh
                            radius: 0
                            antialiasing: false
                            color: "#000000"
                            opacity: 1.0
                            border.width: 0
                        }
                    }
                }

                Canvas {
                    id: marksCanvas
                    z: 1
                    x: -exportStage.x
                    y: -exportStage.y
                    width: win.width
                    height: win.height
                    antialiasing: true

                    function drawMark(ctx, m) {
                        if (!m || m.kind === "redact") return;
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
                visible: win.hasSelection && !win.colorPickerActive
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

            // Interactive MouseArea for selecting, color picking, or annotating on this monitor
            MouseArea {
                id: stageMa
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: win.colorPickerActive ? Qt.CrossCursor
                    : (win.tool === "text" ? Qt.IBeamCursor : Qt.CrossCursor)

                onEntered: {
                    win.pointerInside = true;
                    root.activeScreenName = win.screenName;
                }

                onExited: {
                    win.pointerInside = false;
                }

                onPressed: (mouse) => {
                    root.activeScreenName = win.screenName;
                    win.cursorX = mouse.x;
                    win.cursorY = mouse.y;
                    win.pointerInside = true;

                    if (win.colorPickerActive) {
                        win.pickColorAt(mouse.x, mouse.y, mouse.button === Qt.RightButton);
                        return;
                    }

                    if (mouse.button !== Qt.LeftButton)
                        return;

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
                    } else if (win.tool === "redact") {
                        win.draftMark = {
                            kind: "redact",
                            x1: mouse.x,
                            y1: mouse.y,
                            x2: mouse.x,
                            y2: mouse.y
                        };
                        win.redactRev += 1;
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
                    win.cursorX = mouse.x;
                    win.cursorY = mouse.y;
                    win.pointerInside = true;
                    if (!pressed || win.colorPickerActive)
                        return;

                    if (win.draggingSelection) {
                        win.selX = Math.min(win.anchorX, mouse.x);
                        win.selY = Math.min(win.anchorY, mouse.y);
                        win.selW = Math.abs(mouse.x - win.anchorX);
                        win.selH = Math.abs(mouse.y - win.anchorY);
                    } else if (win.draftMark) {
                        if (win.draftMark.kind === "pen") {
                            win.draftMark.points.push({ x: mouse.x, y: mouse.y });
                            marksCanvas.requestPaint();
                        } else if (win.draftMark.kind === "redact") {
                            win.draftMark.x2 = mouse.x;
                            win.draftMark.y2 = mouse.y;
                            win.redactRev += 1;
                        } else {
                            win.draftMark.x2 = mouse.x;
                            win.draftMark.y2 = mouse.y;
                            marksCanvas.requestPaint();
                        }
                    }
                }

                onReleased: () => {
                    if (win.draggingSelection) {
                        win.draggingSelection = false;
                    } else if (win.draftMark) {
                        const finished = win.draftMark;
                        const next = win.marks.slice();
                        next.push(finished);
                        win.marks = next;
                        win.draftMark = null;
                        if (finished.kind === "redact")
                            win.redactRev += 1;
                        else
                            marksCanvas.requestPaint();
                    }
                }
            }

            // Corner adjustment handles for precision selection tweaking (visible in Select mode)
            Repeater {
                model: [
                    { corner: "nw", cx: 0, cy: 0, cursor: Qt.SizeFDiagCursor },
                    { corner: "ne", cx: 1, cy: 0, cursor: Qt.SizeBDiagCursor },
                    { corner: "sw", cx: 0, cy: 1, cursor: Qt.SizeBDiagCursor },
                    { corner: "se", cx: 1, cy: 1, cursor: Qt.SizeFDiagCursor }
                ]

                Rectangle {
                    required property var modelData
                    visible: win.hasSelection && win.tool === "select" && !win.draggingSelection && !win.colorPickerActive
                    x: Math.round(win.selX + modelData.cx * win.selW) - 6
                    y: Math.round(win.selY + modelData.cy * win.selH) - 6
                    width: 12
                    height: 12
                    radius: 6
                    color: Theme.bg
                    border.width: 2
                    border.color: Theme.accent
                    z: 6

                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -5
                        cursorShape: parent.modelData.cursor
                        preventStealing: true

                        property real oppX: 0
                        property real oppY: 0

                        onPressed: (mouse) => {
                            win.adjustingCorner = true;
                            win.pointerInside = true;
                            oppX = parent.modelData.cx === 0 ? (win.selX + win.selW) : win.selX;
                            oppY = parent.modelData.cy === 0 ? (win.selY + win.selH) : win.selY;
                            const pt = mapToItem(win.contentItem, mouse.x, mouse.y);
                            win.cursorX = pt.x;
                            win.cursorY = pt.y;
                        }

                        onPositionChanged: (mouse) => {
                            if (!pressed)
                                return;
                            const pt = mapToItem(win.contentItem, mouse.x, mouse.y);
                            const gx = Math.max(0, Math.min(win.width, pt.x));
                            const gy = Math.max(0, Math.min(win.height, pt.y));
                            win.cursorX = gx;
                            win.cursorY = gy;
                            win.selX = Math.min(oppX, gx);
                            win.selY = Math.min(oppY, gy);
                            win.selW = Math.max(8, Math.abs(gx - oppX));
                            win.selH = Math.max(8, Math.abs(gy - oppY));
                        }

                        onReleased: win.adjustingCorner = false
                        onCanceled: win.adjustingCorner = false
                    }
                }
            }

            // Magnifying pixel loupe + live color eyedropper (strictly gated to explicit Color mode)
            ShotLoupe {
                id: loupe
                z: 12
                sourceItem: freezeBgImg
                sourceWidth: Math.max(1, Math.round(win.width))
                sourceHeight: Math.max(1, Math.round(win.height))
                cx: win.cursorX
                cy: win.cursorY
                active: win.loupeVisible
                colorMode: win.colorPickerActive
                visible: win.loupeVisible

                // Smart corner-flipping offset so the loupe never clips off monitor edges
                readonly property real prefX: (win.cursorX + 26 + width <= win.width - 12)
                    ? (win.cursorX + 26)
                    : (win.cursorX - 26 - width)
                readonly property real prefY: (win.cursorY + 26 + height <= win.height - 12)
                    ? (win.cursorY + 26)
                    : (win.cursorY - 26 - height)

                x: Math.round(Math.max(12, Math.min(win.width - width - 12, prefX)))
                y: Math.round(Math.max(12, Math.min(win.height - height - 12, prefY)))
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
                z: 11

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

            // Floating top hint (shown on the active screen before selection starts, or in Color Picker mode)
            Rectangle {
                visible: win.isActiveScreen && (!win.hasSelection || win.colorPickerActive)
                anchors.horizontalCenter: parent.horizontalCenter
                y: 22
                width: hintRow.implicitWidth + 24
                height: 36
                radius: Theme.radiusPill
                color: Theme.bg
                border.width: 1
                border.color: Theme.accentBorder
                z: 10

                Row {
                    id: hintRow
                    anchors.centerIn: parent
                    spacing: 10

                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        text: win.colorPickerActive ? "󰈊" : "󰹑"
                        size: 14
                        color: Theme.accent
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: win.colorPickerActive
                            ? "Color Picker · LMB copy HEX · RMB copy RGB · Esc to return"
                            : "Drag to select region · C for Color Picker · Esc to cancel"
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        color: Theme.text
                    }

                    Chip {
                        visible: !win.colorPickerActive
                        icon: "󰊓"
                        label: "Full Screen"
                        active: true
                        chipHeight: 24
                        padX: 9
                        fontSize: 11
                        onClicked: win.selectFullScreen()
                    }

                    Chip {
                        icon: "󰈊"
                        label: win.colorPickerActive ? "Exit Color" : "Color"
                        active: win.colorPickerActive
                        chipHeight: 24
                        padX: 9
                        fontSize: 11
                        onClicked: win.tool = (win.colorPickerActive ? "select" : "color")
                    }
                }
            }

            // Floating bottom two-tier toolbar (Tools row + Actions row, hidden in Color Picker mode)
            Column {
                visible: win.hasSelection && !win.colorPickerActive
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 20
                spacing: 8
                z: 10

                // Row 1: Annotation & Redaction Tools
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: toolRow.implicitWidth + 22
                    height: 42
                    radius: Theme.radiusPill
                    color: Theme.bg
                    border.width: 1
                    border.color: Theme.borderSoft

                    Row {
                        id: toolRow
                        anchors.centerIn: parent
                        spacing: 6

                        Chip { icon: "󰆞"; active: win.tool === "select"; chipHeight: 28; padX: 8; onClicked: { win.tool = "select"; win.restoreKeyFocus(); } }
                        Chip { icon: "󰁔"; active: win.tool === "arrow";  chipHeight: 28; padX: 8; onClicked: { win.tool = "arrow"; win.restoreKeyFocus(); } }
                        Chip { icon: "󰄱"; active: win.tool === "rect";   chipHeight: 28; padX: 8; onClicked: { win.tool = "rect"; win.restoreKeyFocus(); } }
                        Chip { icon: "󰝦"; active: win.tool === "circle"; chipHeight: 28; padX: 8; onClicked: { win.tool = "circle"; win.restoreKeyFocus(); } }
                        Chip { icon: "󰏫"; active: win.tool === "pen";    chipHeight: 28; padX: 8; onClicked: { win.tool = "pen"; win.restoreKeyFocus(); } }
                        Chip { icon: "󰊄"; active: win.tool === "text";   chipHeight: 28; padX: 8; onClicked: { win.tool = "text"; win.restoreKeyFocus(); } }
                        Chip { icon: "󰘓"; label: "Redact"; active: win.tool === "redact"; chipHeight: 28; padX: 9; fontSize: 11; onClicked: { win.tool = "redact"; win.restoreKeyFocus(); } }

                        Rectangle { width: 1; height: 20; anchors.verticalCenter: parent.verticalCenter; color: Theme.borderSoft }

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
                                    onClicked: {
                                        win.activeColor = modelData;
                                        win.restoreKeyFocus();
                                    }
                                }
                            }
                        }

                        Chip {
                            visible: win.tool !== "redact"
                            label: win.strokeWidth + "px"
                            fontSize: 10
                            chipHeight: 26
                            padX: 7
                            onClicked: {
                                win.strokeWidth = (win.strokeWidth === 2 ? 4 : (win.strokeWidth === 4 ? 6 : 2));
                                win.restoreKeyFocus();
                            }
                        }

                        Chip { icon: "󰕌"; chipHeight: 28; padX: 8; onClicked: { win.undoMark(); win.restoreKeyFocus(); } }
                        Chip { icon: "󰎟"; chipHeight: 28; padX: 8; onClicked: { win.clearMarks(); win.restoreKeyFocus(); } }
                    }
                }

                // Row 2: Smart Actions (Pin, OCR, QR, Color) + Export Actions (Edit, Phone, Copy, Save, Copy & Save, Close)
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: actRow.implicitWidth + 24
                    height: 46
                    radius: Theme.radiusPill
                    color: Theme.bg
                    border.width: 1
                    border.color: Theme.accentBorder

                    Row {
                        id: actRow
                        anchors.centerIn: parent
                        spacing: 6

                        Chip { icon: "󰐃"; label: "Pin"; chipHeight: 30; padX: 9; fontSize: 11; onClicked: win.pinSelection() }
                        Chip { icon: "󰴑"; label: "Extract Text"; chipHeight: 30; padX: 9; fontSize: 11; onClicked: win.extractTextOcr() }
                        Chip { icon: "󰐲"; label: "Scan QR"; chipHeight: 30; padX: 9; fontSize: 11; onClicked: win.scanQrCode() }
                        Chip { icon: "󰈊"; label: "Color"; chipHeight: 30; padX: 9; fontSize: 11; onClicked: win.tool = "color" }

                        Rectangle { width: 1; height: 22; anchors.verticalCenter: parent.verticalCenter; color: Theme.borderSoft }

                        Chip { icon: "󰏬"; label: "Edit"; chipHeight: 30; padX: 9; fontSize: 11; onClicked: win.editInSatty() }
                        Chip { icon: "󰄜"; label: "Phone"; chipHeight: 30; padX: 9; fontSize: 11; onClicked: win.sendToPhone() }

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
}
