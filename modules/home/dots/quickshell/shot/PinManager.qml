import QtQuick
import Quickshell
import ".."
import "../services"

// Manages floating reference pins across all monitors with click-through Tracing Mode
// (optimized for drawing on Huion Kamvas 13) and automatic cleanup of /tmp/arzon-pins/.
// Preserves 100% direct_scanout at 180Hz by keeping PinWindow unmapped when idle or under fullscreen/Game Mode.
Scope {
    id: root

    readonly property int maxPins: 12
    readonly property int count: pinsModel.count
    property bool hidden: false
    property int tracingCount: 0
    readonly property bool anyTracing: root.tracingCount > 0
    property int rev: 0
    property int _seq: 0

    function _recomputeStats() {
        let tr = 0;
        for (let i = 0; i < pinsModel.count; i++) {
            if (pinsModel.get(i).tracing)
                tr += 1;
        }
        root.tracingCount = tr;
        root.rev += 1;
    }

    function _cleanupFile(path) {
        const p = String(path || "");
        if (p.indexOf("/tmp/arzon-pins/") === 0)
            Quickshell.execDetached(["rm", "-f", p]);
    }

    function nextPinFilePath() {
        root._seq += 1;
        const ts = Qt.formatDateTime(new Date(), "yyyyMMdd_HHmmss");
        return "/tmp/arzon-pins/pin-" + ts + "-" + root._seq + ".png";
    }

    function addPin(filePath, screenName, x, y, w, h) {
        const cleanPath = String(filePath || "").trim();
        if (cleanPath === "" || w < 8 || h < 8)
            return;

        while (pinsModel.count >= root.maxPins) {
            const oldest = pinsModel.get(0).file;
            pinsModel.remove(0);
            root._cleanupFile(oldest);
        }

        root._seq += 1;
        const targetMon = String(screenName || HyprService.focusedMonitorName || "");
        pinsModel.append({
            pid: root._seq,
            file: cleanPath,
            screenName: targetMon,
            px: Math.round(x),
            py: Math.round(y),
            pw: Math.max(48, Math.round(w)),
            ph: Math.max(48, Math.round(h)),
            opacityVal: 1.0,
            flipped: false,
            tracing: false
        });
        root.hidden = false;
        root._recomputeStats();
    }

    function removePin(pid) {
        for (let i = 0; i < pinsModel.count; i++) {
            const item = pinsModel.get(i);
            if (item.pid === pid) {
                const f = item.file;
                pinsModel.remove(i);
                root._cleanupFile(f);
                root._recomputeStats();
                return;
            }
        }
    }

    function setTracing(pid, enabled) {
        for (let i = 0; i < pinsModel.count; i++) {
            if (pinsModel.get(i).pid === pid) {
                pinsModel.setProperty(i, "tracing", !!enabled);
                root._recomputeStats();
                return;
            }
        }
    }

    function togglePinTracing(pid) {
        for (let i = 0; i < pinsModel.count; i++) {
            const item = pinsModel.get(i);
            if (item.pid === pid) {
                pinsModel.setProperty(i, "tracing", !item.tracing);
                root._recomputeStats();
                return;
            }
        }
    }

    function setPinOpacity(pid, val) {
        const clamped = Math.max(0.15, Math.min(1.0, Number(val)));
        for (let i = 0; i < pinsModel.count; i++) {
            if (pinsModel.get(i).pid === pid) {
                pinsModel.setProperty(i, "opacityVal", clamped);
                return;
            }
        }
    }

    function setPinFlipped(pid, flipped) {
        for (let i = 0; i < pinsModel.count; i++) {
            if (pinsModel.get(i).pid === pid) {
                pinsModel.setProperty(i, "flipped", !!flipped);
                return;
            }
        }
    }

    function disableTracing() {
        if (pinsModel.count === 0)
            return;
        for (let i = 0; i < pinsModel.count; i++)
            pinsModel.setProperty(i, "tracing", false);
        root._recomputeStats();
    }

    function toggleTracing() {
        if (pinsModel.count === 0)
            return;
        const enable = !root.anyTracing;
        if (enable)
            root.hidden = false;
        for (let i = 0; i < pinsModel.count; i++)
            pinsModel.setProperty(i, "tracing", enable);
        root._recomputeStats();
    }

    function toggleHide() {
        if (pinsModel.count === 0)
            return;
        root.hidden = !root.hidden;
        root.rev += 1;
    }

    function closeAll() {
        const files = [];
        for (let i = 0; i < pinsModel.count; i++) {
            const f = String(pinsModel.get(i).file || "");
            if (f.indexOf("/tmp/arzon-pins/") === 0)
                files.push(f);
        }
        pinsModel.clear();
        root.hidden = false;
        root._recomputeStats();
        for (let i = 0; i < files.length; i++)
            root._cleanupFile(files[i]);
    }

    function copyPin(filePath) {
        const p = String(filePath || "").trim();
        if (p === "")
            return;
        Quickshell.execDetached([
            "sh", "-c",
            "f=\"$1\"; [ -f \"$f\" ] || exit 0; " +
            "if command -v wl-copy >/dev/null 2>&1; then wl-copy -t image/png < \"$f\" || true; fi; " +
            "command -v notify-send >/dev/null 2>&1 && notify-send -u low -a Screenshot 'Reference Pin' 'Copied image to clipboard' || true",
            "arzon-pin-copy", p
        ]);
    }

    Component.onDestruction: {
        for (let i = 0; i < pinsModel.count; i++)
            root._cleanupFile(pinsModel.get(i).file);
    }

    ListModel {
        id: pinsModel
    }

    Variants {
        id: pinWindows
        model: Quickshell.screens

        PinWindow {
            required property var modelData
            targetScreen: modelData
            manager: root
            pinsModel: pinsModel
            rev: root.rev
            allHidden: root.hidden
        }
    }
}
