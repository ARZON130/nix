pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Centralized state & IPC-friendly API for the native click-through OsdOverlay.
// Handles Volume (headphone vs speaker), Mute, Microphone, Brightness, Night Light,
// Game Mode, Caps/Num Lock, Audio Output Switch and short confirmation toasts.
Singleton {
    id: root

    property bool open: false
    property string icon: "󰕾"
    property string label: ""
    property string detail: ""
    property bool hasProgress: false
    property int value: 0
    property int maxValue: 100
    property bool warning: false
    property bool danger: false
    property int durationMs: 1400
    property string swatchColor: ""

    function showBar(glyph, pct, maxPct, subtitle, isWarning, isDanger, dur) {
        root.icon = String(glyph || "󰕾");
        root.swatchColor = "";
        root.maxValue = Math.max(1, Math.round(maxPct || 100));
        root.value = Math.max(0, Math.min(root.maxValue, Math.round(pct || 0)));
        root.hasProgress = true;
        root.label = String(root.value) + "%";
        root.detail = String(subtitle || "");
        root.warning = !!isWarning || root.value > 100;
        root.danger = !!isDanger;
        root.durationMs = Math.max(400, Math.round(dur || 1400));
        root.open = true;
        hideTimer.interval = root.durationMs;
        hideTimer.restart();
    }

    function showMessage(glyph, title, subtitle, isWarning, isDanger, dur) {
        root.icon = String(glyph || "󰋼");
        root.swatchColor = "";
        root.hasProgress = false;
        root.value = 0;
        root.maxValue = 100;
        root.label = String(title || "");
        root.detail = String(subtitle || "");
        root.warning = !!isWarning;
        root.danger = !!isDanger;
        root.durationMs = Math.max(400, Math.round(dur || 1500));
        root.open = true;
        hideTimer.interval = root.durationMs;
        hideTimer.restart();
    }

    function showVolume(pct, muted, headphones, maxPct) {
        const clamped = Math.max(0, Math.min(Math.round(maxPct || 150), Math.round(pct || 0)));
        if (muted || clamped <= 0) {
            root.showBar("󰝟", 0, maxPct || 100, "Muted", false, true, 1400);
            return;
        }
        const glyph = headphones ? "󰋋" : (clamped <= 33 ? "󰕿" : (clamped <= 66 ? "󰖀" : "󰕾"));
        root.showBar(glyph, clamped, maxPct || 100, "", clamped > 100, false, 1400);
    }

    function showMic(muted) {
        root.showMessage(muted ? "󰍭" : "󰍬", muted ? "Microphone Muted" : "Microphone Active", "", false, muted, 1400);
    }

    function showBrightness(pct) {
        const clamped = Math.max(0, Math.min(100, Math.round(pct || 0)));
        root.showBar("󰃠", clamped, 100, "", false, false, 1400);
    }

    function showAudioOutput(desc) {
        const clean = String(desc || "Audio Output").trim();
        root.showMessage(AudioService.activeSinkHeadphones ? "󰋋" : "󰕾", clean, "Audio Output", false, false, 1700);
    }

    function showGameMode(enabled) {
        root.showMessage("󰊗", enabled ? "Game Mode On" : "Game Mode Off",
            enabled ? "FX & blur paused" : "Visual FX restored", enabled, false, 1600);
    }

    function showNightLight(enabled, labelText) {
        root.showMessage("󰖔", enabled ? ("Night Light · " + (labelText || "On")) : "Night Light Off",
            "", false, false, 1500);
    }

    function showDnd(enabled) {
        root.showMessage(enabled ? "󰂛" : "󰂚", enabled ? "Do Not Disturb On" : "Do Not Disturb Off",
            "", enabled, false, 1500);
    }

    function showColor(hex) {
        const clean = String(hex || "").trim().toUpperCase();
        if (!/^#[0-9A-F]{6}$/.test(clean))
            return;
        root.icon = "󰈊";
        root.swatchColor = clean;
        root.hasProgress = false;
        root.value = 0;
        root.maxValue = 100;
        root.label = clean;
        root.detail = "Copied to clipboard";
        root.warning = false;
        root.danger = false;
        root.durationMs = 1900;
        root.open = true;
        hideTimer.interval = root.durationMs;
        hideTimer.restart();
    }

    function showCapsLock() {
        if (!ledProbeProc.running) {
            ledProbeProc.mode = "caps";
            ledProbeProc.command = [
                "sh", "-c",
                "sleep 0.04; v=0; for f in /sys/class/leds/*::capslock/brightness; do [ -r \"$f\" ] && read -r v < \"$f\" && break; done; printf '%s' \"$v\""
            ];
            ledProbeProc.running = true;
        }
    }

    function showNumLock() {
        if (!ledProbeProc.running) {
            ledProbeProc.mode = "num";
            ledProbeProc.command = [
                "sh", "-c",
                "sleep 0.04; v=0; for f in /sys/class/leds/*::numlock/brightness; do [ -r \"$f\" ] && read -r v < \"$f\" && break; done; printf '%s' \"$v\""
            ];
            ledProbeProc.running = true;
        }
    }

    function showFromPayload(payloadJson) {
        try {
            const p = JSON.parse(String(payloadJson || "{}"));
            if (p.value !== undefined && p.value !== null && String(p.value) !== "" && !isNaN(Number(p.value))) {
                root.showBar(p.icon || "󰕾", Number(p.value), Number(p.max || 100), p.detail || "", !!p.warning, !!p.danger, Number(p.duration || 1400));
            } else {
                root.showMessage(p.icon || "󰋼", p.message || p.label || "", p.detail || "", !!p.warning, !!p.danger, Number(p.duration || 1500));
            }
            return true;
        } catch (e) {
            return false;
        }
    }

    function close() {
        hideTimer.stop();
        root.open = false;
    }

    Process {
        id: ledProbeProc
        property string mode: "caps"
        stdout: StdioCollector {
            onStreamFinished: {
                const on = text.trim() === "1";
                if (ledProbeProc.mode === "num") {
                    root.showMessage("󰎠", on ? "Num Lock On" : "Num Lock Off", "", on, false, 1100);
                } else {
                    SoundService.playCapsLock(on);
                    root.showMessage("󰪛", on ? "Caps Lock On" : "Caps Lock Off", "", on, false, 1100);
                }
            }
        }
    }

    Timer {
        id: hideTimer
        interval: 1400
        repeat: false
        onTriggered: root.open = false
    }
}
