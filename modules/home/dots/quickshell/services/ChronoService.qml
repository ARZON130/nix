pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import ".."

// Persistent Time Suite singleton: Pomodoro (with safe Auto-DND), Multiple Timers,
// Stopwatch with Laps, and Editable World Clocks.
// - Persists state to ~/.local/state/arzon/chrono.json (endsAt epoch ms survives shell reloads)
// - Runs ZERO internal timers (0% idle CPU) when no Pomodoro, Timer, or Stopwatch is active.
Singleton {
    id: root

    readonly property string statePath: Quickshell.env("HOME") + "/.local/state/arzon/chrono.json"
    readonly property string remindersPath: Quickshell.env("HOME") + "/.local/state/arzon/reminders.json"
    property bool loaded: false
    property bool remindersLoaded: false

    // Offline local calendar reminders persisted to ~/.local/state/arzon/reminders.json
    // [{ id, title, date ("YYYY-MM-DD"), time ("" | "HH:MM"), recurrence ("once"|"daily"|"weekdays"|"weekly"), done, doneDates }]
    property var calendarReminders: []
    property int remindersRev: 0
    property var _notifiedReminders: ({})
    property string _lastReminderDayKey: ""

    // Wall-clock reference updated ONLY while ticking is true
    property real nowMs: Date.now()

    // === Timers ===
    // [{ id, label, totalMs, leftMs, endsAt, running }]
    property var timers: []
    readonly property bool anyTimerRunning: {
        for (let i = 0; i < root.timers.length; i++) {
            if (root.timers[i] && root.timers[i].running)
                return true;
        }
        return false;
    }

    // === Stopwatch ===
    property bool swRunning: false
    property real swStart: 0
    property real swBank: 0
    property var laps: []    // [{ num, splitMs, totalMs }]
    readonly property real swElapsedMs: root.swRunning ? Math.max(0, root.swBank + (root.nowMs - root.swStart)) : root.swBank
    readonly property bool swActive: root.swRunning || root.swBank > 0

    // === Pomodoro ===
    // pomoPhase: "idle" | "focus" | "short" | "long"
    property string pomoPhase: "idle"
    property int pomoRound: 0
    property bool pomoRunning: false
    property real pomoEndsAt: 0
    property real pomoLeft: 0
    property real pomoSpan: 0
    property int pomoLongMin: 15
    property int pomoRoundsPerLong: 4
    property bool pomoOwnedDnd: false
    property string pomoPrevNotifMode: "popups"
    property string pomoDay: ""
    property int pomoDoneToday: 0

    readonly property bool pomoActive: root.pomoPhase !== "idle"
    readonly property real pomoRemainingMs: root.pomoRunning
        ? Math.max(0, root.pomoEndsAt - root.nowMs)
        : (root.pomoActive ? root.pomoLeft : Prefs.pomoFocusMin * 60000)
    readonly property real pomoTotalMs: root.pomoSpan > 0 ? root.pomoSpan : root.phaseMinutes(root.pomoPhase) * 60000
    readonly property bool pomoWantsDnd: Prefs.pomoAutoDnd && root.pomoPhase === "focus" && root.pomoRunning

    // === World Clocks ===
    property var worldZones: ["UTC", "Asia/Tokyo", "Europe/London", "America/New_York"]
    // Map "<tz>" -> integer minutes east of UTC (resolved via `TZ=... date +%z`)
    property var zoneOffsets: ({ "UTC": 0 })
    property int zoneRev: 0

    readonly property var worldCatalog: [
        { tz: "UTC", label: "UTC", region: "Universal" },
        { tz: "America/Sao_Paulo", label: "São Paulo", region: "Brazil" },
        { tz: "America/Fortaleza", label: "Fortaleza", region: "Brazil" },
        { tz: "America/New_York", label: "New York", region: "USA" },
        { tz: "America/Chicago", label: "Chicago", region: "USA" },
        { tz: "America/Los_Angeles", label: "Los Angeles", region: "USA" },
        { tz: "America/Toronto", label: "Toronto", region: "Canada" },
        { tz: "America/Mexico_City", label: "Mexico City", region: "Mexico" },
        { tz: "America/Argentina/Buenos_Aires", label: "Buenos Aires", region: "Argentina" },
        { tz: "Europe/London", label: "London", region: "UK" },
        { tz: "Europe/Lisbon", label: "Lisbon", region: "Portugal" },
        { tz: "Europe/Madrid", label: "Madrid", region: "Spain" },
        { tz: "Europe/Paris", label: "Paris", region: "France" },
        { tz: "Europe/Berlin", label: "Berlin", region: "Germany" },
        { tz: "Europe/Rome", label: "Rome", region: "Italy" },
        { tz: "Europe/Moscow", label: "Moscow", region: "Russia" },
        { tz: "Africa/Cairo", label: "Cairo", region: "Egypt" },
        { tz: "Africa/Johannesburg", label: "Johannesburg", region: "South Africa" },
        { tz: "Asia/Dubai", label: "Dubai", region: "UAE" },
        { tz: "Asia/Kolkata", label: "Mumbai", region: "India" },
        { tz: "Asia/Bangkok", label: "Bangkok", region: "Thailand" },
        { tz: "Asia/Singapore", label: "Singapore", region: "Singapore" },
        { tz: "Asia/Hong_Kong", label: "Hong Kong", region: "China" },
        { tz: "Asia/Seoul", label: "Seoul", region: "South Korea" },
        { tz: "Asia/Tokyo", label: "Tokyo", region: "Japan" },
        { tz: "Australia/Sydney", label: "Sydney", region: "Australia" },
        { tz: "Pacific/Auckland", label: "Auckland", region: "New Zealand" },
        { tz: "Pacific/Honolulu", label: "Honolulu", region: "USA" }
    ]

    // Strictly true ONLY when at least one timekeeper is actively running (0% idle CPU when false)
    readonly property bool ticking: root.anyTimerRunning || root.swRunning || root.pomoRunning

    // Headline summary for top-bar ChronoPill (only active while something is running)
    readonly property var runningHeadline: {
        void root.nowMs;
        // 1. Nearest running countdown timer
        let bestTimer = null;
        for (let i = 0; i < root.timers.length; i++) {
            const t = root.timers[i];
            if (!t || !t.running)
                continue;
            const rem = Math.max(0, t.endsAt - root.nowMs);
            if (!bestTimer || rem < bestTimer.ms)
                bestTimer = { tab: "timers", icon: "󱎫", text: root.formatCountdown(rem), label: t.label || "Timer", tone: "timer", ms: rem };
        }
        if (bestTimer)
            return bestTimer;

        // 2. Running Pomodoro
        if (root.pomoRunning) {
            const isFocus = root.pomoPhase === "focus";
            return {
                tab: "pomodoro",
                icon: isFocus ? "󱎬" : "󰅶",
                text: root.formatCountdown(root.pomoRemainingMs),
                label: root.phaseLabel(root.pomoPhase),
                tone: isFocus ? "focus" : "break",
                ms: root.pomoRemainingMs
            };
        }

        // 3. Running Stopwatch
        if (root.swRunning) {
            return {
                tab: "stopwatch",
                icon: "󰔛",
                text: root.formatClock(root.swElapsedMs, false),
                label: "Stopwatch",
                tone: "stopwatch",
                ms: root.swElapsedMs
            };
        }

        return null;
    }

    // === Formatting helpers ===
    function pad2(n) {
        return (n < 10 ? "0" : "") + n;
    }

    function formatClock(ms, withHundredths) {
        const total = Math.max(0, Math.floor(ms || 0));
        const s = Math.floor(total / 1000);
        const h = Math.floor(s / 3600);
        const m = Math.floor((s % 3600) / 60);
        const sec = s % 60;
        let out = (h > 0 ? (h + ":" + pad2(m)) : pad2(m)) + ":" + pad2(sec);
        if (withHundredths)
            out += "." + pad2(Math.floor((total % 1000) / 10));
        return out;
    }

    function formatCountdown(ms) {
        const rounded = Math.ceil(Math.max(0, ms || 0) / 1000) * 1000;
        return root.formatClock(rounded, false);
    }

    function todayKey() {
        return Qt.formatDate(new Date(), "yyyy-MM-dd");
    }

    function phaseMinutes(phase) {
        if (phase === "short")
            return Math.max(1, Prefs.pomoBreakMin);
        if (phase === "long")
            return Math.max(5, root.pomoLongMin);
        return Math.max(5, Prefs.pomoFocusMin);
    }

    function phaseLabel(phase) {
        if (phase === "focus") return "Focus";
        if (phase === "short") return "Short Break";
        if (phase === "long")  return "Long Break";
        return "Pomodoro";
    }

    function timerRemainingMs(t) {
        if (!t)
            return 0;
        return t.running ? Math.max(0, t.endsAt - root.nowMs) : Math.max(0, t.leftMs || 0);
    }

    function _notifyDone(title, body) {
        SoundService.playTimerDone();
        Quickshell.execDetached([
            "sh", "-c",
            "command -v notify-send >/dev/null 2>&1 && notify-send -a Clock \"$1\" \"$2\" || true",
            "arzon-chrono-notify", String(title || "Clock"), String(body || "")
        ]);
    }

    // === Auto-DND synchronization for Pomodoro ===
    function _syncAutoDnd() {
        if (!Prefs.loaded)
            return;
        if (root.pomoWantsDnd) {
            if (!root.pomoOwnedDnd && Prefs.notifMode !== "dnd") {
                root.pomoPrevNotifMode = Prefs.notifMode;
                root.pomoOwnedDnd = true;
                NotificationService.setMode("dnd");
                root._scheduleSave();
            }
        } else if (root.pomoOwnedDnd) {
            const restore = (root.pomoPrevNotifMode === "panel" || root.pomoPrevNotifMode === "popups")
                ? root.pomoPrevNotifMode
                : "popups";
            root.pomoOwnedDnd = false;
            NotificationService.setMode(restore);
            root._scheduleSave();
        }
    }

    onPomoWantsDndChanged: root._syncAutoDnd()

    // === Pomodoro Controls ===
    function pomoStartPhase(phase, autoRun) {
        root.nowMs = Date.now();
        const span = root.phaseMinutes(phase) * 60000;
        root.pomoPhase = phase;
        root.pomoSpan = span;
        root.pomoLeft = span;
        root.pomoEndsAt = root.nowMs + span;
        root.pomoRunning = !!autoRun;
        root._syncAutoDnd();
        root._scheduleSave();
    }

    function pomoToggle() {
        root.nowMs = Date.now();
        if (!root.pomoActive) {
            root.pomoRound = 0;
            root.pomoStartPhase("focus", true);
            return;
        }
        if (root.pomoRunning) {
            root.pomoLeft = Math.max(0, root.pomoEndsAt - root.nowMs);
            root.pomoRunning = false;
        } else {
            if (root.pomoLeft <= 0)
                root.pomoLeft = root.phaseMinutes(root.pomoPhase) * 60000;
            root.pomoEndsAt = root.nowMs + root.pomoLeft;
            root.pomoRunning = true;
        }
        root._syncAutoDnd();
        root._scheduleSave();
    }

    function pomoAdvance(announce) {
        const was = root.pomoPhase;
        let next = "focus";
        let title = "Break Complete";
        let body = "Ready for your next focus session (" + Prefs.pomoFocusMin + " min)";

        if (was === "focus") {
            root.pomoRound += 1;
            const today = root.todayKey();
            if (root.pomoDay !== today) {
                root.pomoDay = today;
                root.pomoDoneToday = 0;
            }
            if (announce)
                root.pomoDoneToday += 1;

            const isLong = (root.pomoRound % Math.max(1, root.pomoRoundsPerLong)) === 0;
            next = isLong ? "long" : "short";
            title = "Focus Session Complete";
            body = (isLong ? "Long break" : "Short break") + " — " + root.phaseMinutes(next) + " min";
        }

        // Transition to next phase paused (releasing Auto-DND before alerting)
        root.pomoRunning = false;
        root.pomoPhase = next;
        root.pomoSpan = root.phaseMinutes(next) * 60000;
        root.pomoLeft = root.pomoSpan;
        root.pomoEndsAt = 0;
        root._syncAutoDnd();
        root._scheduleSave();

        if (announce)
            root._notifyDone(title, body);
    }

    function pomoSkip() {
        if (!root.pomoActive)
            return;
        root.pomoAdvance(false);
    }

    function pomoStop() {
        root.pomoPhase = "idle";
        root.pomoRunning = false;
        root.pomoRound = 0;
        root.pomoLeft = 0;
        root.pomoSpan = 0;
        root.pomoEndsAt = 0;
        root._syncAutoDnd();
        root._scheduleSave();
    }

    function pomoExtend(sec) {
        if (!root.pomoActive)
            return;
        root.nowMs = Date.now();
        const delta = Math.round(sec * 1000);
        if (root.pomoRunning) {
            root.pomoEndsAt = Math.max(root.nowMs + 1000, root.pomoEndsAt + delta);
        } else {
            root.pomoLeft = Math.max(1000, root.pomoLeft + delta);
        }
        root.pomoSpan = Math.max(1000, root.pomoSpan + delta);
        root._scheduleSave();
    }

    function setPomoLongMin(mins) {
        const clamped = Math.max(5, Math.min(60, Math.round(mins)));
        if (clamped === root.pomoLongMin)
            return;
        root.pomoLongMin = clamped;
        if (root.pomoPhase === "long" && !root.pomoRunning && root.pomoLeft === root.pomoSpan) {
            root.pomoSpan = clamped * 60000;
            root.pomoLeft = root.pomoSpan;
        }
        root._scheduleSave();
    }

    // === Timer Controls ===
    function addTimer(seconds, customLabel) {
        const sec = Math.max(5, Math.round(seconds || 0));
        root.nowMs = Date.now();
        const ms = sec * 1000;
        const lbl = String(customLabel || "").trim() || (sec >= 3600
            ? (Math.round((sec / 3600) * 10) / 10 + "h Timer")
            : (sec >= 60 ? (Math.round(sec / 60) + " min Timer") : (sec + "s Timer")));
        const next = root.timers.slice();
        next.push({
            id: "t_" + Date.now().toString(36) + "_" + Math.floor(Math.random() * 9999),
            label: lbl,
            totalMs: ms,
            leftMs: ms,
            endsAt: root.nowMs + ms,
            running: true
        });
        root.timers = next;
        root._scheduleSave();
    }

    function _updateTimer(id, fn) {
        root.nowMs = Date.now();
        root.timers = root.timers.map((t) => {
            if (!t || t.id !== id)
                return t;
            const copy = Object.assign({}, t);
            fn(copy);
            return copy;
        });
        root._scheduleSave();
    }

    function toggleTimer(id) {
        root._updateTimer(id, (t) => {
            if (t.running) {
                t.leftMs = Math.max(0, t.endsAt - root.nowMs);
                t.running = false;
            } else if (t.leftMs <= 0) {
                t.leftMs = t.totalMs;
                t.endsAt = root.nowMs + t.totalMs;
                t.running = true;
            } else {
                t.endsAt = root.nowMs + t.leftMs;
                t.running = true;
            }
        });
    }

    function resetTimer(id) {
        root._updateTimer(id, (t) => {
            t.leftMs = t.totalMs;
            t.endsAt = 0;
            t.running = false;
        });
    }

    function extendTimer(id, deltaSec) {
        const d = Math.round(deltaSec * 1000);
        root._updateTimer(id, (t) => {
            t.totalMs = Math.max(1000, t.totalMs + d);
            if (t.running) {
                t.endsAt = Math.max(root.nowMs + 1000, t.endsAt + d);
            } else {
                t.leftMs = Math.max(0, t.leftMs + d);
            }
        });
    }

    function removeTimer(id) {
        root.timers = root.timers.filter((t) => t && t.id !== id);
        root._scheduleSave();
    }

    function clearFinishedTimers() {
        root.timers = root.timers.filter((t) => t && (t.running || t.leftMs > 0));
        root._scheduleSave();
    }

    // === Stopwatch Controls ===
    function swToggle() {
        root.nowMs = Date.now();
        if (root.swRunning) {
            root.swBank = Math.max(0, root.swBank + (root.nowMs - root.swStart));
            root.swRunning = false;
        } else {
            root.swStart = root.nowMs;
            root.swRunning = true;
        }
        root._scheduleSave();
    }

    function swLap() {
        if (!root.swRunning)
            return;
        root.nowMs = Date.now();
        const total = Math.max(0, root.swBank + (root.nowMs - root.swStart));
        const prevTotal = root.laps.length > 0 ? root.laps[0].totalMs : 0;
        const entry = {
            num: root.laps.length + 1,
            splitMs: Math.max(0, total - prevTotal),
            totalMs: total
        };
        const next = [entry].concat(root.laps);
        root.laps = next.slice(0, 50);
        root._scheduleSave();
    }

    function swReset() {
        root.swRunning = false;
        root.swStart = 0;
        root.swBank = 0;
        root.laps = [];
        root._scheduleSave();
    }

    // === World Clocks ===
    function cityLabel(tz) {
        for (let i = 0; i < root.worldCatalog.length; i++) {
            if (root.worldCatalog[i].tz === tz)
                return root.worldCatalog[i].label;
        }
        const parts = String(tz || "").split("/");
        return parts[parts.length - 1].replace(/_/g, " ");
    }

    function cityRegion(tz) {
        for (let i = 0; i < root.worldCatalog.length; i++) {
            if (root.worldCatalog[i].tz === tz)
                return root.worldCatalog[i].region;
        }
        const parts = String(tz || "").split("/");
        return parts.length > 1 ? parts[0].replace(/_/g, " ") : "World";
    }

    function addWorldZone(tz) {
        const clean = String(tz || "").trim();
        if (!clean || !/^[A-Za-z0-9_+\-\/]+$/.test(clean))
            return;
        if (root.worldZones.indexOf(clean) !== -1)
            return;
        root.worldZones = root.worldZones.concat([clean]);
        root.refreshZoneOffsets();
        root._scheduleSave();
    }

    function removeWorldZone(tz) {
        root.worldZones = root.worldZones.filter((z) => z !== tz);
        root._scheduleSave();
    }

    function searchWorldCatalog(query) {
        const q = String(query || "").trim().toLowerCase();
        const out = [];
        for (let i = 0; i < root.worldCatalog.length; i++) {
            const item = root.worldCatalog[i];
            if (root.worldZones.indexOf(item.tz) !== -1)
                continue;
            if (q === ""
                || item.label.toLowerCase().indexOf(q) !== -1
                || item.region.toLowerCase().indexOf(q) !== -1
                || item.tz.toLowerCase().indexOf(q) !== -1) {
                out.push(item);
            }
            if (out.length >= 6)
                break;
        }
        return out;
    }

    function worldInfo(tz, refDate) {
        void root.zoneRev;
        const local = refDate || new Date();
        const localEastMin = -local.getTimezoneOffset();

        let year = 0;
        let month = 0;
        let day = 0;
        let h = 0;
        let mi = 0;
        let eastMin = null;

        // Primary: DST-aware IANA timezone resolution via Intl.DateTimeFormat
        try {
            if (typeof Intl !== "undefined" && Intl.DateTimeFormat) {
                const fmt = new Intl.DateTimeFormat("en-US", {
                    timeZone: tz,
                    year: "numeric",
                    month: "2-digit",
                    day: "2-digit",
                    hour: "2-digit",
                    minute: "2-digit",
                    hour12: false
                });
                const parts = fmt.formatToParts(local);
                let py = NaN, pmo = NaN, pd = NaN, ph = NaN, pmi = NaN;
                for (let i = 0; i < parts.length; i++) {
                    const p = parts[i];
                    if (p.type === "year") py = parseInt(p.value, 10);
                    else if (p.type === "month") pmo = parseInt(p.value, 10);
                    else if (p.type === "day") pd = parseInt(p.value, 10);
                    else if (p.type === "hour") ph = parseInt(p.value, 10);
                    else if (p.type === "minute") pmi = parseInt(p.value, 10);
                }
                if (!isNaN(py) && !isNaN(pmo) && !isNaN(pd) && !isNaN(ph) && !isNaN(pmi)) {
                    year = py;
                    month = pmo;
                    day = pd;
                    h = ph % 24;
                    mi = pmi;
                    const targetUtcMs = Date.UTC(year, month - 1, day, h, mi);
                    const localUtcMs = Date.UTC(
                        local.getUTCFullYear(),
                        local.getUTCMonth(),
                        local.getUTCDate(),
                        local.getUTCHours(),
                        local.getUTCMinutes()
                    );
                    eastMin = Math.round((targetUtcMs - localUtcMs) / 60000);
                }
            }
        } catch (e) {
            eastMin = null;
        }

        // Fallback: UTC shift using TZDIR-aware probed offset from zoneProbe
        if (eastMin === null) {
            eastMin = (root.zoneOffsets[tz] !== undefined) ? root.zoneOffsets[tz] : 0;
            const shiftedUtc = new Date(local.getTime() + eastMin * 60000);
            year = shiftedUtc.getUTCFullYear();
            month = shiftedUtc.getUTCMonth() + 1;
            day = shiftedUtc.getUTCDate();
            h = shiftedUtc.getUTCHours();
            mi = shiftedUtc.getUTCMinutes();
        }

        const m = pad2(mi);
        let timeStr = "";
        if (Prefs.clock24h) {
            timeStr = pad2(h) + ":" + m;
        } else {
            const suf = h >= 12 ? "PM" : "AM";
            const h12 = (h % 12 === 0) ? 12 : (h % 12);
            timeStr = h12 + ":" + m + " " + suf;
        }

        const diffMin = eastMin - localEastMin;
        let diffStr = "Same time";
        if (diffMin !== 0) {
            const sign = diffMin > 0 ? "+" : "-";
            const absMin = Math.abs(diffMin);
            const dh = Math.floor(absMin / 60);
            const dm = absMin % 60;
            diffStr = sign + dh + "h" + (dm > 0 ? (pad2(dm) + "m") : "");
        }

        const localMid = Date.UTC(local.getFullYear(), local.getMonth(), local.getDate());
        const targetMid = Date.UTC(year, month - 1, day);
        const dayDelta = Math.round((targetMid - localMid) / 86400000);
        const dayStr = dayDelta === 0 ? "Today" : (dayDelta > 0 ? "Tomorrow" : "Yesterday");
        const isNight = h < 6 || h >= 19;

        return {
            time: timeStr,
            diff: diffStr,
            day: dayStr,
            isNight: isNight
        };
    }

    function refreshZoneOffsets() {
        const list = root.worldZones.filter((z) => /^[A-Za-z0-9_+\-\/]+$/.test(String(z || "")));
        if (list.length === 0)
            return;
        zoneProbe.running = false;
        zoneProbe.command = [
            "sh", "-c",
            "if [ -z \"${TZDIR:-}\" ]; then for d in /etc/zoneinfo /usr/share/zoneinfo; do [ -d \"$d\" ] && export TZDIR=\"$d\" && break; done; fi; " +
            "for z in \"$@\"; do printf '%s %s\\n' \"$z\" \"$(TZ=\"$z\" date +%z 2>/dev/null || echo +0000)\"; done",
            "arzon-tz-probe"
        ].concat(list);
        zoneProbe.running = true;
    }

    function _checkFinished() {
        if (!Prefs.loaded)
            return;
        let changed = false;
        const finishedLabels = [];
        const updated = root.timers.map((t) => {
            if (t && t.running && t.endsAt <= root.nowMs) {
                changed = true;
                finishedLabels.push(t.label || "Timer");
                const copy = Object.assign({}, t);
                copy.leftMs = 0;
                copy.running = false;
                return copy;
            }
            return t;
        });
        if (changed) {
            root.timers = updated;
            root._scheduleSave();
            for (let i = 0; i < finishedLabels.length; i++)
                root._notifyDone("Timer Finished", finishedLabels[i]);
        }

        if (root.pomoRunning && root.pomoEndsAt > 0 && root.pomoEndsAt <= root.nowMs)
            root.pomoAdvance(true);
    }

    // Active-only ticker: completely stopped (0% CPU) when nothing is running
    Timer {
        id: tickTimer
        interval: 200
        repeat: true
        running: root.ticking
        triggeredOnStart: true
        onTriggered: {
            root.nowMs = Date.now();
            root._checkFinished();
        }
    }

    Connections {
        target: Prefs
        function onLoadedChanged() {
            if (Prefs.loaded) {
                root.nowMs = Date.now();
                root._checkFinished();
                root._syncAutoDnd();
            }
        }
        function onPomoAutoDndChanged() {
            root._syncAutoDnd();
        }
        function onPomoFocusMinChanged() {
            if (root.pomoPhase === "focus" && !root.pomoRunning && root.pomoLeft === root.pomoSpan) {
                root.pomoSpan = Prefs.pomoFocusMin * 60000;
                root.pomoLeft = root.pomoSpan;
            }
        }
        function onPomoBreakMinChanged() {
            if (root.pomoPhase === "short" && !root.pomoRunning && root.pomoLeft === root.pomoSpan) {
                root.pomoSpan = Prefs.pomoBreakMin * 60000;
                root.pomoLeft = root.pomoSpan;
            }
        }
        function onNotifModeChanged() {
            // If user manually turns off DND during a focus session, do not force it back on
            if (Prefs.loaded && Prefs.notifMode !== "dnd" && root.pomoOwnedDnd) {
                root.pomoOwnedDnd = false;
                root._scheduleSave();
            }
        }
    }

    Process {
        id: zoneProbe
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split(/\r?\n/);
                const next = Object.assign({}, root.zoneOffsets);
                for (let i = 0; i < lines.length; i++) {
                    const parts = lines[i].trim().split(" ");
                    if (parts.length !== 2)
                        continue;
                    const m = /^([+-])(\d{2})(\d{2})$/.exec(parts[1]);
                    if (!m)
                        continue;
                    const sign = m[1] === "-" ? -1 : 1;
                    next[parts[0]] = sign * (parseInt(m[2], 10) * 60 + parseInt(m[3], 10));
                }
                root.zoneOffsets = next;
                root.zoneRev += 1;
            }
        }
    }

    // === Persistence (~/.local/state/arzon/chrono.json) ===
    function _scheduleSave() {
        if (root.loaded)
            saveDebounce.restart();
    }

    function _serializeState() {
        return JSON.stringify({
            timers: root.timers,
            swRunning: root.swRunning,
            swStart: root.swStart,
            swBank: root.swBank,
            laps: root.laps,
            pomoPhase: root.pomoPhase,
            pomoRound: root.pomoRound,
            pomoRunning: root.pomoRunning,
            pomoEndsAt: root.pomoEndsAt,
            pomoLeft: root.pomoLeft,
            pomoSpan: root.pomoSpan,
            pomoLongMin: root.pomoLongMin,
            pomoOwnedDnd: root.pomoOwnedDnd,
            pomoPrevNotifMode: root.pomoPrevNotifMode,
            pomoDay: root.pomoDay,
            pomoDoneToday: root.pomoDoneToday,
            worldZones: root.worldZones
        }, null, 2) + "\n";
    }

    function _applyState(obj) {
        if (!obj || typeof obj !== "object")
            return;
        if (Array.isArray(obj.timers))
            root.timers = obj.timers;
        if (typeof obj.swRunning === "boolean")
            root.swRunning = obj.swRunning;
        if (typeof obj.swStart === "number")
            root.swStart = obj.swStart;
        if (typeof obj.swBank === "number")
            root.swBank = Math.max(0, obj.swBank);
        if (Array.isArray(obj.laps))
            root.laps = obj.laps;
        if (obj.pomoPhase === "idle" || obj.pomoPhase === "focus" || obj.pomoPhase === "short" || obj.pomoPhase === "long")
            root.pomoPhase = obj.pomoPhase;
        if (typeof obj.pomoRound === "number")
            root.pomoRound = Math.max(0, Math.round(obj.pomoRound));
        if (typeof obj.pomoRunning === "boolean")
            root.pomoRunning = obj.pomoRunning;
        if (typeof obj.pomoEndsAt === "number")
            root.pomoEndsAt = obj.pomoEndsAt;
        if (typeof obj.pomoLeft === "number")
            root.pomoLeft = Math.max(0, obj.pomoLeft);
        if (typeof obj.pomoSpan === "number")
            root.pomoSpan = Math.max(0, obj.pomoSpan);
        if (typeof obj.pomoLongMin === "number")
            root.pomoLongMin = Math.max(5, Math.min(60, Math.round(obj.pomoLongMin)));
        if (typeof obj.pomoOwnedDnd === "boolean")
            root.pomoOwnedDnd = obj.pomoOwnedDnd;
        if (obj.pomoPrevNotifMode === "popups" || obj.pomoPrevNotifMode === "panel")
            root.pomoPrevNotifMode = obj.pomoPrevNotifMode;
        if (typeof obj.pomoDay === "string")
            root.pomoDay = obj.pomoDay;
        if (typeof obj.pomoDoneToday === "number")
            root.pomoDoneToday = Math.max(0, Math.round(obj.pomoDoneToday));
        if (Array.isArray(obj.worldZones) && obj.worldZones.length > 0)
            root.worldZones = obj.worldZones.filter((z) => typeof z === "string" && z.trim() !== "");
    }

    Timer {
        id: saveDebounce
        interval: 300
        repeat: false
        onTriggered: {
            const payload = root._serializeState();
            Quickshell.execDetached([
                "sh", "-c",
                "mkdir -p \"$(dirname \"$1\")\" && tmp=\"$1.tmp.$$\" && printf '%s' \"$2\" > \"$tmp\" && mv -f \"$tmp\" \"$1\"",
                "arzon-chrono-save", root.statePath, payload
            ]);
        }
    }

    // === Offline Calendar Reminders (~/.local/state/arzon/reminders.json) ===
    function dateKey(year, month0, day) {
        const y = Math.round(year);
        const m = Math.round(month0) + 1;
        const d = Math.round(day);
        return String(y) + "-" + root.pad2(m) + "-" + root.pad2(d);
    }

    function _parseDateKey(dk) {
        const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(dk || "").trim());
        if (!m)
            return null;
        const y = parseInt(m[1], 10);
        const mo = parseInt(m[2], 10) - 1;
        const d = parseInt(m[3], 10);
        const dt = new Date(y, mo, d);
        if (dt.getFullYear() !== y || dt.getMonth() !== mo || dt.getDate() !== d)
            return null;
        return { y: y, m: mo, d: d, dow: dt.getDay() };
    }

    // Returns "" when empty, "HH:MM" when valid, or null when malformed.
    function normalizeReminderTime(raw) {
        const s = String(raw || "").trim();
        if (s === "")
            return "";
        const m = /^(\d{1,2}):(\d{1,2})$/.exec(s);
        if (!m)
            return null;
        const hh = parseInt(m[1], 10);
        const mm = parseInt(m[2], 10);
        if (isNaN(hh) || isNaN(mm) || hh < 0 || hh > 23 || mm < 0 || mm > 59)
            return null;
        return root.pad2(hh) + ":" + root.pad2(mm);
    }

    function recurrenceLabel(rec) {
        if (rec === "daily") return "Daily";
        if (rec === "weekdays") return "Weekdays";
        if (rec === "weekly") return "Weekly";
        return "Once";
    }

    function occursOnDate(rem, dk) {
        if (!rem || typeof rem !== "object")
            return false;
        const start = root._parseDateKey(rem.date);
        const target = root._parseDateKey(dk);
        if (!start || !target)
            return false;
        if (dk < rem.date)
            return false;
        const rec = String(rem.recurrence || "once");
        if (rec === "daily")
            return true;
        if (rec === "weekdays")
            return target.dow >= 1 && target.dow <= 5;
        if (rec === "weekly")
            return target.dow === start.dow;
        return dk === rem.date;
    }

    function isReminderDoneOnDate(rem, dk) {
        if (!rem || typeof rem !== "object")
            return false;
        const rec = String(rem.recurrence || "once");
        if (rec === "once")
            return !!rem.done;
        return Array.isArray(rem.doneDates) && rem.doneDates.indexOf(dk) !== -1;
    }

    function remindersForDate(dk) {
        void root.remindersRev;
        const key = String(dk || "");
        if (!key)
            return [];
        const list = root.calendarReminders || [];
        const out = [];
        for (let i = 0; i < list.length; i++) {
            const r = list[i];
            if (!r || !root.occursOnDate(r, key))
                continue;
            out.push({
                id: String(r.id || ""),
                title: String(r.title || ""),
                date: String(r.date || key),
                time: String(r.time || ""),
                recurrence: String(r.recurrence || "once"),
                done: root.isReminderDoneOnDate(r, key)
            });
        }
        out.sort((a, b) => {
            const at = a.time !== "" ? a.time : "99:99";
            const bt = b.time !== "" ? b.time : "99:99";
            if (at !== bt)
                return at < bt ? -1 : 1;
            return a.title.localeCompare(b.title);
        });
        return out;
    }

    function hasRemindersOnDate(dk) {
        void root.remindersRev;
        const list = root.calendarReminders || [];
        for (let i = 0; i < list.length; i++) {
            if (root.occursOnDate(list[i], dk))
                return true;
        }
        return false;
    }

    function hasPendingRemindersOnDate(dk) {
        void root.remindersRev;
        const list = root.calendarReminders || [];
        for (let i = 0; i < list.length; i++) {
            const r = list[i];
            if (root.occursOnDate(r, dk) && !root.isReminderDoneOnDate(r, dk))
                return true;
        }
        return false;
    }

    function addCalendarReminder(title, dk, timeRaw, recurrence) {
        const cleanTitle = String(title || "").trim();
        if (!cleanTitle || !root._parseDateKey(dk))
            return false;
        const normTime = root.normalizeReminderTime(timeRaw);
        if (normTime === null)
            return false;
        const rec = (recurrence === "daily" || recurrence === "weekdays" || recurrence === "weekly")
            ? recurrence : "once";
        const next = (root.calendarReminders || []).slice();
        next.push({
            id: "rem_" + Date.now().toString(36) + "_" + Math.floor(Math.random() * 9999),
            title: cleanTitle,
            date: String(dk),
            time: normTime,
            recurrence: rec,
            done: false,
            doneDates: []
        });
        root.calendarReminders = next;
        root.remindersRev += 1;
        root._scheduleRemindersSave();
        root._checkDueReminders(ClockService.date);
        return true;
    }

    function toggleCalendarReminder(id, dk) {
        const targetId = String(id || "");
        const key = String(dk || "");
        if (!targetId)
            return;
        root.calendarReminders = (root.calendarReminders || []).map((r) => {
            if (!r || r.id !== targetId)
                return r;
            const copy = Object.assign({}, r);
            const rec = String(copy.recurrence || "once");
            if (rec === "once") {
                copy.done = !copy.done;
            } else {
                const dates = Array.isArray(copy.doneDates) ? copy.doneDates.slice() : [];
                const idx = dates.indexOf(key);
                if (idx >= 0)
                    dates.splice(idx, 1);
                else if (key !== "")
                    dates.push(key);
                copy.doneDates = dates.slice(-60);
            }
            return copy;
        });
        root.remindersRev += 1;
        root._scheduleRemindersSave();
    }

    function removeCalendarReminder(id) {
        const targetId = String(id || "");
        if (!targetId)
            return;
        root.calendarReminders = (root.calendarReminders || []).filter((r) => r && r.id !== targetId);
        root.remindersRev += 1;
        root._scheduleRemindersSave();
    }

    function _checkDueReminders(dt) {
        if (!root.remindersLoaded || !dt)
            return;
        const list = root.calendarReminders || [];
        if (list.length === 0)
            return;
        const dk = root.dateKey(dt.getFullYear(), dt.getMonth(), dt.getDate());
        const hhmm = root.pad2(dt.getHours()) + ":" + root.pad2(dt.getMinutes());
        if (root._lastReminderDayKey !== dk) {
            root._lastReminderDayKey = dk;
            root._notifiedReminders = ({});
        }
        for (let i = 0; i < list.length; i++) {
            const r = list[i];
            if (!r || !r.time || r.time !== hhmm)
                continue;
            if (!root.occursOnDate(r, dk) || root.isReminderDoneOnDate(r, dk))
                continue;
            const occKey = String(r.id) + "@" + dk + "_" + hhmm;
            if (root._notifiedReminders[occKey])
                continue;
            const nextMap = Object.assign({}, root._notifiedReminders);
            nextMap[occKey] = true;
            root._notifiedReminders = nextMap;
            SoundService.playTimerDone();
            Quickshell.execDetached([
                "sh", "-c",
                "command -v notify-send >/dev/null 2>&1 && notify-send -a Calendar \"$1\" \"$2\" || true",
                "arzon-reminder-notify",
                "Reminder · " + hhmm,
                String(r.title || "Calendar Reminder")
            ]);
        }
    }

    function _scheduleRemindersSave() {
        if (root.remindersLoaded)
            remindersSaveDebounce.restart();
    }

    function _applyReminders(raw) {
        if (!Array.isArray(raw))
            return;
        const clean = [];
        for (let i = 0; i < raw.length; i++) {
            const r = raw[i];
            if (!r || typeof r !== "object")
                continue;
            const title = String(r.title || "").trim();
            const dk = String(r.date || "").trim();
            if (!title || !root._parseDateKey(dk))
                continue;
            const nt = root.normalizeReminderTime(r.time || "");
            const rec = (r.recurrence === "daily" || r.recurrence === "weekdays" || r.recurrence === "weekly")
                ? r.recurrence : "once";
            clean.push({
                id: String(r.id || ("rem_" + i)),
                title: title,
                date: dk,
                time: nt === null ? "" : nt,
                recurrence: rec,
                done: !!r.done,
                doneDates: Array.isArray(r.doneDates) ? r.doneDates.filter((d) => typeof d === "string") : []
            });
        }
        root.calendarReminders = clean;
        root.remindersRev += 1;
    }

    // Reuses ClockService's existing 1-minute SystemClock tick (0 extra polling timers in idle)
    Connections {
        target: ClockService
        function onDateChanged() {
            root._checkDueReminders(ClockService.date);
        }
    }

    Timer {
        id: remindersSaveDebounce
        interval: 250
        repeat: false
        onTriggered: {
            const payload = JSON.stringify(root.calendarReminders || [], null, 2) + "\n";
            Quickshell.execDetached([
                "sh", "-c",
                "mkdir -p \"$(dirname \"$1\")\" && tmp=\"$1.tmp.$$\" && printf '%s' \"$2\" > \"$tmp\" && mv -f \"$tmp\" \"$1\"",
                "arzon-reminders-save", root.remindersPath, payload
            ]);
        }
    }

    FileView {
        id: remindersFile
        path: root.remindersPath
        watchChanges: false
        printErrors: false
        onLoaded: {
            try {
                root._applyReminders(JSON.parse(remindersFile.text()));
            } catch (e) {
            }
            root.remindersLoaded = true;
            root._checkDueReminders(ClockService.date);
        }
        onLoadFailed: {
            root.remindersLoaded = true;
        }
    }

    FileView {
        id: chronoFile
        path: root.statePath
        watchChanges: false
        printErrors: false
        onLoaded: {
            try {
                root._applyState(JSON.parse(chronoFile.text()));
            } catch (e) {
            }
            root.loaded = true;
            root.nowMs = Date.now();
            root._checkFinished();
            root._syncAutoDnd();
            root.refreshZoneOffsets();
        }
        onLoadFailed: {
            root.loaded = true;
            root.refreshZoneOffsets();
        }
    }
}
