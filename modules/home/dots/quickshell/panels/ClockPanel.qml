import QtQuick
import QtQuick.Shapes
import ".."
import "../ui"
import "../services"

// Unified Clock, Calendar & Time Suite popup:
// - "today": Day Horizon (24h GPU curve + Week/Day/Remaining) + Time Pulse (7-day strip + Focus/Timer/Year bento) + Reminders
// - "calendar": Crisp QML month calendar grid
// - "pomodoro": Configurable Focus/Break cycles with safe Auto-DND
// - "timers": Quick presets + custom countdown timers persisted across reloads
// - "stopwatch": High-precision stopwatch with best/worst lap tracking
// - "world": Editable world clocks with relative hour offset & day/night indicator
PopupSurface {
    id: root

    property string activeTab: "today"   // "today" | "calendar" | "pomodoro" | "timers" | "stopwatch" | "world"
    handleEscapeInternally: true

    readonly property bool reducedMotion: Theme.animScale <= 0.001 || HardwareService.gameMode

    onPopupKeyPressed: (ev) => {
        if (remInput.activeFocus || timerLabelInput.activeFocus || worldInput.activeFocus) {
            if (ev.key === Qt.Key_Escape) {
                if (remInput.activeFocus && remInput.text !== "")
                    remInput.text = "";
                else if (timerLabelInput.activeFocus && timerLabelInput.text !== "")
                    timerLabelInput.text = "";
                else if (worldInput.activeFocus && worldInput.text !== "")
                    worldInput.text = "";
                else
                    root.focusKeyScope();
                ev.accepted = true;
            }
            return;
        }
        if (ev.key === Qt.Key_Escape) {
            root.closeRequested();
            ev.accepted = true;
            return;
        }
        const n = root.tabList.length;
        // Direct tab shortcuts: 1-6
        if (ev.key >= Qt.Key_1 && ev.key <= Qt.Key_6) {
            const idx = ev.key - Qt.Key_1;
            if (idx >= 0 && idx < n) {
                root.kbNavActive = true;
                root.activeTab = root.tabList[idx].id;
                ev.accepted = true;
                return;
            }
        }
        if (ev.key === Qt.Key_Tab) {
            root.kbNavActive = true;
            root.activeTab = root.tabList[(root.activeTabIndex + 1) % n].id;
            ev.accepted = true;
            return;
        }
        if (ev.key === Qt.Key_Backtab) {
            root.kbNavActive = true;
            root.activeTab = root.tabList[(root.activeTabIndex - 1 + n) % n].id;
            ev.accepted = true;
            return;
        }
        // Quick jump shortcuts
        if (ev.key === Qt.Key_F) {
            root.kbNavActive = true;
            root.activeTab = "pomodoro";
            ev.accepted = true;
            return;
        }
        if (ev.key === Qt.Key_T) {
            root.kbNavActive = true;
            root.activeTab = "timers";
            ev.accepted = true;
            return;
        }
        if (ev.key === Qt.Key_Slash || ev.key === Qt.Key_N) {
            root.activeTab = "today";
            Qt.callLater(function() { remInput.forceActiveFocus(); });
            ev.accepted = true;
            return;
        }
        // Calendar navigation (days/weeks/months) when on Cal tab
        if (root.activeTab === "calendar") {
            if ((ev.modifiers & Qt.ShiftModifier) && (ev.key === Qt.Key_Left || ev.key === Qt.Key_H)) {
                root.kbNavActive = true;
                root.shiftMonth(-1);
                ev.accepted = true;
                return;
            }
            if ((ev.modifiers & Qt.ShiftModifier) && (ev.key === Qt.Key_Right || ev.key === Qt.Key_L)) {
                root.kbNavActive = true;
                root.shiftMonth(1);
                ev.accepted = true;
                return;
            }
            if (ev.key === Qt.Key_BracketLeft) {
                root.kbNavActive = true;
                root.shiftMonth(-1);
                ev.accepted = true;
                return;
            }
            if (ev.key === Qt.Key_BracketRight) {
                root.kbNavActive = true;
                root.shiftMonth(1);
                ev.accepted = true;
                return;
            }
            if (ev.key === Qt.Key_Left || ev.key === Qt.Key_H) {
                root.kbNavActive = true;
                root.shiftCalendarDay(-1);
                ev.accepted = true;
                return;
            }
            if (ev.key === Qt.Key_Right || ev.key === Qt.Key_L) {
                root.kbNavActive = true;
                root.shiftCalendarDay(1);
                ev.accepted = true;
                return;
            }
            if (ev.key === Qt.Key_Up || ev.key === Qt.Key_K) {
                root.kbNavActive = true;
                root.shiftCalendarDay(-7);
                ev.accepted = true;
                return;
            }
            if (ev.key === Qt.Key_Down || ev.key === Qt.Key_J) {
                root.kbNavActive = true;
                root.shiftCalendarDay(7);
                ev.accepted = true;
                return;
            }
            if (ev.key === Qt.Key_Space || ev.key === Qt.Key_Home) {
                root.kbNavActive = true;
                root.jumpToday();
                ev.accepted = true;
                return;
            }
        }
        // Left/Right tab switching on non-calendar tabs
        if (ev.key === Qt.Key_Right || ev.key === Qt.Key_L) {
            root.kbNavActive = true;
            root.activeTab = root.tabList[(root.activeTabIndex + 1) % n].id;
            ev.accepted = true;
        } else if (ev.key === Qt.Key_Left || ev.key === Qt.Key_H) {
            root.kbNavActive = true;
            root.activeTab = root.tabList[(root.activeTabIndex - 1 + n) % n].id;
            ev.accepted = true;
        } else if (ev.key === Qt.Key_Space || ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) {
            if (root.activeTab === "pomodoro") {
                root.kbNavActive = true;
                ChronoService.pomoToggle();
                ev.accepted = true;
            } else if (root.activeTab === "timers") {
                root.kbNavActive = true;
                if (ChronoService.timers.length > 0 && ChronoService.timers[0])
                    ChronoService.toggleTimer(ChronoService.timers[0].id);
                else
                    ChronoService.addTimer(300, "");
                ev.accepted = true;
            } else if (root.activeTab === "stopwatch") {
                root.kbNavActive = true;
                ChronoService.swToggle();
                ev.accepted = true;
            }
        }
    }
    readonly property date now: root.open ? ClockService.secondDate : ClockService.date
    property int viewYear: now.getFullYear()
    property int viewMonth: now.getMonth()
    property int selectedDay: now.getDate()

    // Custom timer builder state (minutes & seconds)
    property int customMin: 5
    property int customSec: 0
    // High-frequency stopwatch display clock active ONLY when popup is open on Stopwatch tab while running
    property real swDisplayNow: Date.now()
    readonly property real swLiveElapsed: ChronoService.swRunning
        ? Math.max(0, ChronoService.swBank + (root.swDisplayNow - ChronoService.swStart))
        : ChronoService.swBank
    property string worldQuery: ""

    readonly property var tabList: [
        { id: "today",     label: "Today", icon: "󰃰" },
        { id: "calendar",  label: "Cal",   icon: "󰃭" },
        { id: "pomodoro",  label: "Focus", icon: "󱎬" },
        { id: "timers",    label: "Timer", icon: "󱎫" },
        { id: "stopwatch", label: "Watch", icon: "󰔛" },
        { id: "world",     label: "World", icon: "󰇧" }
    ]

    readonly property int activeTabIndex: {
        for (let i = 0; i < root.tabList.length; i++) {
            if (root.tabList[i].id === root.activeTab)
                return i;
        }
        return 0;
    }

    readonly property real bestLapMs: {
        if (ChronoService.laps.length < 2)
            return -1;
        let b = ChronoService.laps[0].splitMs;
        for (let i = 1; i < ChronoService.laps.length; i++)
            b = Math.min(b, ChronoService.laps[i].splitMs);
        return b;
    }

    readonly property real worstLapMs: {
        if (ChronoService.laps.length < 2)
            return -1;
        let w = ChronoService.laps[0].splitMs;
        for (let i = 1; i < ChronoService.laps.length; i++)
            w = Math.max(w, ChronoService.laps[i].splitMs);
        return w;
    }

    align: "center"
    panelWidth: 420
    panelHeight: 556
    layerNamespace: "arzon-qs-clock"

    readonly property var monthNames: [
        "January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December"
    ]
    readonly property var weekdayNames: [
        "Sunday", "Monday", "Tuesday", "Wednesday",
        "Thursday", "Friday", "Saturday"
    ]
    readonly property var weekdayShort: ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

    function pad2(n) {
        return (n < 10 ? "0" : "") + n;
    }

    readonly property string greeting: {
        const h = root.now.getHours();
        if (h < 5) return "GOOD NIGHT";
        if (h < 12) return "GOOD MORNING";
        if (h < 18) return "GOOD AFTERNOON";
        return "GOOD EVENING";
    }

    // 100% local Date() temporal metrics (updates strictly via root.now -> 0% idle cost)
    readonly property int dayOfYear: {
        const start = new Date(root.now.getFullYear(), 0, 0);
        const diff = (root.now - start) + ((start.getTimezoneOffset() - root.now.getTimezoneOffset()) * 60000);
        return Math.max(1, Math.floor(diff / 86400000));
    }
    readonly property int daysInYear: {
        const y = root.now.getFullYear();
        return ((y % 4 === 0 && y % 100 !== 0) || (y % 400 === 0)) ? 366 : 365;
    }
    readonly property int isoWeek: {
        const d = new Date(Date.UTC(root.now.getFullYear(), root.now.getMonth(), root.now.getDate()));
        const dayNum = d.getUTCDay() || 7;
        d.setUTCDate(d.getUTCDate() + 4 - dayNum);
        const yearStart = new Date(Date.UTC(d.getUTCFullYear(), 0, 1));
        return Math.ceil((((d - yearStart) / 86400000) + 1) / 7);
    }
    readonly property real dayFrac: (root.now.getHours() * 3600 + root.now.getMinutes() * 60 + root.now.getSeconds()) / 86400.0
    readonly property int dayPct: Math.round(root.dayFrac * 100)
    readonly property string dayLeftStr: {
        const leftMin = Math.max(0, 1440 - (root.now.getHours() * 60 + root.now.getMinutes()));
        const lh = Math.floor(leftMin / 60);
        const lm = leftMin % 60;
        return lh > 0 ? (lh + "h " + lm + "m left") : (lm + "m left");
    }
    readonly property int yearPct: Math.min(100, Math.max(0, Math.round((root.dayOfYear / Math.max(1, root.daysInYear)) * 100)))
    readonly property int yearDaysLeft: Math.max(0, root.daysInYear - root.dayOfYear)

    readonly property var currentWeekDays: {
        const letters = ["S", "M", "T", "W", "T", "F", "S"];
        const todayY = root.now.getFullYear();
        const todayM = root.now.getMonth();
        const todayD = root.now.getDate();
        const sunday = new Date(todayY, todayM, todayD - root.now.getDay());
        const out = [];
        for (let i = 0; i < 7; i++) {
            const d = new Date(sunday.getFullYear(), sunday.getMonth(), sunday.getDate() + i);
            out.push({
                letter: letters[i],
                dayNum: d.getDate(),
                month: d.getMonth(),
                year: d.getFullYear(),
                isToday: d.getFullYear() === todayY && d.getMonth() === todayM && d.getDate() === todayD
            });
        }
        return out;
    }

    readonly property string focusBentoMain: ChronoService.pomoActive
        ? ChronoService.formatCountdown(ChronoService.pomoRemainingMs)
        : ("Ready · " + Prefs.pomoFocusMin + "m")
    readonly property string focusBentoSub: ChronoService.pomoRunning
        ? ChronoService.phaseLabel(ChronoService.pomoPhase)
        : (ChronoService.pomoActive ? "Paused" : "Pomodoro")

    readonly property string timerBentoMain: {
        void ChronoService.nowMs;
        let bestMs = -1;
        for (let i = 0; i < ChronoService.timers.length; i++) {
            const t = ChronoService.timers[i];
            if (t && t.running) {
                const rem = Math.max(0, t.endsAt - ChronoService.nowMs);
                if (bestMs < 0 || rem < bestMs)
                    bestMs = rem;
            }
        }
        if (bestMs >= 0)
            return ChronoService.formatCountdown(bestMs);
        if (ChronoService.timers.length > 0)
            return "Paused · " + ChronoService.timers.length;
        return "Idle · Quick";
    }
    readonly property string timerBentoSub: ChronoService.anyTimerRunning ? "Running" : "Countdown"

    function formattedClockMain(dt) {
        let h = dt.getHours();
        const m = pad2(dt.getMinutes());
        if (Prefs.clock24h)
            return pad2(h) + ":" + m;
        h = h % 12;
        if (h === 0) h = 12;
        return pad2(h) + ":" + m;
    }

    function formattedClockSuffix(dt) {
        const s = ":" + pad2(dt.getSeconds());
        if (Prefs.clock24h)
            return s;
        return s + (dt.getHours() >= 12 ? " PM" : " AM");
    }

    function formattedDate(dt) {
        return root.weekdayNames[dt.getDay()] + ", " + root.monthNames[dt.getMonth()] + " " + dt.getDate();
    }

    function shiftMonth(delta) {
        let m = root.viewMonth + delta;
        let y = root.viewYear;
        while (m < 0) { m += 12; y -= 1; }
        while (m > 11) { m -= 12; y += 1; }
        root.viewYear = y;
        root.viewMonth = m;
    }

    function shiftCalendarDay(delta) {
        const d = new Date(root.viewYear, root.viewMonth, root.selectedDay + delta);
        root.viewYear = d.getFullYear();
        root.viewMonth = d.getMonth();
        root.selectedDay = d.getDate();
    }

    function jumpToday() {
        const d = ClockService.date;
        root.viewYear = d.getFullYear();
        root.viewMonth = d.getMonth();
        root.selectedDay = d.getDate();
    }

    // Build 42-cell (6 weeks x 7 days) month matrix
    readonly property var calendarCells: {
        const firstDay = new Date(root.viewYear, root.viewMonth, 1).getDay();
        const daysInMonth = new Date(root.viewYear, root.viewMonth + 1, 0).getDate();
        const daysInPrev = new Date(root.viewYear, root.viewMonth, 0).getDate();
        const todayY = root.now.getFullYear();
        const todayM = root.now.getMonth();
        const todayD = root.now.getDate();
        const cells = [];

        for (let i = firstDay - 1; i >= 0; i--)
            cells.push({ day: daysInPrev - i, inMonth: false, isToday: false, isSelected: false });
        for (let d = 1; d <= daysInMonth; d++) {
            const isT = (root.viewYear === todayY && root.viewMonth === todayM && d === todayD);
            const isS = (d === root.selectedDay);
            cells.push({ day: d, inMonth: true, isToday: isT, isSelected: isS });
        }
        let nextDay = 1;
        while (cells.length < 42)
            cells.push({ day: nextDay++, inMonth: false, isToday: false, isSelected: false });
        return cells;
    }

    onOpenChanged: {
        ClockService.setSecondPrecision("clock-panel", root.open);
        if (root.open && root.activeTab === "world")
            ChronoService.refreshZoneOffsets();
        if (root.open && ChronoService.swRunning)
            root.swDisplayNow = Date.now();
    }

    onActiveTabChanged: {
        if (root.open && root.activeTab === "world")
            ChronoService.refreshZoneOffsets();
        if (root.activeTab === "stopwatch")
            root.swDisplayNow = Date.now();
    }

    Component.onDestruction: ClockService.setSecondPrecision("clock-panel", false)

    // Smooth hundredths ticker strictly while Stopwatch tab is open & running
    Timer {
        interval: 50
        repeat: true
        running: root.open && root.activeTab === "stopwatch" && ChronoService.swRunning && !HardwareService.gameMode
        onTriggered: root.swDisplayNow = Date.now()
    }

    Column {
        anchors.fill: parent
        spacing: 10

        // Header + 24h/12h toggle
        Item {
            width: parent.width
            height: 30

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "󰃰"
                    size: 16
                    color: Theme.accent
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Clock & Time Suite"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fs(15)
                    font.weight: Font.Bold
                    color: Theme.text
                }
            }

            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                Chip {
                    visible: ChronoService.pomoOwnedDnd
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "󰂛"
                    label: "Auto-DND"
                    active: true
                    fontSize: 11
                    iconSize: 12
                    chipHeight: 26
                    padX: 9
                    onClicked: root.activeTab = "pomodoro"
                }

                Chip {
                    anchors.verticalCenter: parent.verticalCenter
                    label: Prefs.clock24h ? "24h" : "12h"
                    fontSize: 11
                    chipHeight: 26
                    padX: 10
                    onClicked: Prefs.set("clock24h", !Prefs.clock24h)
                }
            }
        }

        // Compact 6-tab segmented navigation bar (Today | Cal | Focus | Timer | Watch | World)
        Rectangle {
            id: tabStrip
            width: parent.width
            height: 36
            radius: Theme.radiusPill
            color: Theme.alpha(Theme.surfaceLow, 0.85)
            border.width: root.kbNavActive ? 2 : 1
            border.color: root.kbNavActive ? Theme.accent : Theme.borderSoft

            readonly property int tabSpacing: 4
            readonly property int innerW: Math.max(60, tabStrip.width - 8)
            readonly property int cellW: Math.max(40, Math.floor((tabStrip.innerW - (root.tabList.length - 1) * tabStrip.tabSpacing) / root.tabList.length))
            readonly property int totalTrackW: cellW * root.tabList.length + (root.tabList.length - 1) * tabSpacing

            Item {
                id: tabTrack
                anchors.verticalCenter: parent.verticalCenter
                anchors.horizontalCenter: parent.horizontalCenter
                width: tabStrip.totalTrackW
                height: tabStrip.height - 8

                Rectangle {
                    x: root.activeTabIndex * (tabStrip.cellW + tabStrip.tabSpacing)
                    y: 0
                    width: tabStrip.cellW
                    height: tabTrack.height
                    radius: Theme.radiusPill
                    color: Theme.accent
                    z: 0

                    Behavior on x { Anim { type: Anim.SpatialSpring } }
                }

                Row {
                    anchors.fill: parent
                    spacing: tabStrip.tabSpacing
                    z: 1

                    Repeater {
                        model: root.tabList

                        Rectangle {
                            id: tCell
                            required property var modelData
                            readonly property bool isActive: modelData.id === root.activeTab
                            readonly property bool hasDot: (modelData.id === "pomodoro" && ChronoService.pomoRunning)
                                || (modelData.id === "timers" && ChronoService.anyTimerRunning)
                                || (modelData.id === "stopwatch" && ChronoService.swRunning)

                            width: tabStrip.cellW
                            height: parent.height
                            radius: Theme.radiusPill
                            color: (!isActive && tMa.containsMouse) ? Theme.bgHover : "transparent"

                            Row {
                                anchors.centerIn: parent
                                spacing: 4

                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: tCell.modelData.icon
                                    size: 11
                                    color: tCell.isActive ? Theme.fgAccent : (tCell.hasDot ? Theme.accent : Theme.subtext)
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: tCell.modelData.label
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fs(10)
                                    font.weight: tCell.isActive ? Font.Bold : Font.DemiBold
                                    color: tCell.isActive ? Theme.fgAccent : Theme.text
                                }
                            }

                            MouseArea {
                                id: tMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.activeTab = tCell.modelData.id
                            }
                        }
                    }
                }
            }
        }

        // === TAB VIEWPORT ===
        Item {
            width: parent.width
            height: parent.height - 86
            clip: true

            // === TAB 1: TODAY (Day Horizon + Time Pulse + Reminders — 100% local & offline) ===
            Flickable {
                readonly property bool tabActive: root.activeTab === "today"
                opacity: tabActive ? 1.0 : 0.0
                visible: opacity > 0.01
                enabled: tabActive
                anchors.fill: parent
                contentWidth: width
                contentHeight: todayCol.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Behavior on opacity { Anim { type: Anim.FastEffects } }

                Column {
                    id: todayCol
                    width: parent.width
                    spacing: 10

                    // === CARD 1: DAY HORIZON (Greeting + Clock + Week/Day/Remaining + 24h GPU Shape Curve) ===
                    Rectangle {
                        id: dayHorizonCard
                        width: parent.width
                        height: 156
                        radius: Theme.radius
                        color: Theme.bgTile
                        border.width: 1
                        border.color: Theme.borderSoft
                        clip: true

                        property real animFrac: 0.03
                        readonly property real targetFrac: Math.round(Math.max(0.01, Math.min(0.99, root.dayFrac)) * 1000) / 1000

                        Connections {
                            target: root
                            function onOpenChanged() {
                                if (root.open) {
                                    dayHorizonCard.animFrac = root.reducedMotion ? dayHorizonCard.targetFrac : 0.03;
                                    if (!root.reducedMotion)
                                        horizonRevealTimer.restart();
                                } else {
                                    horizonRevealTimer.stop();
                                }
                            }
                        }

                        onTargetFracChanged: {
                            if (root.open && !horizonRevealTimer.running && Math.abs(dayHorizonCard.targetFrac - dayHorizonCard.animFrac) >= 0.001)
                                dayHorizonCard.animFrac = dayHorizonCard.targetFrac;
                        }

                        Component.onCompleted: dayHorizonCard.animFrac = dayHorizonCard.targetFrac

                        Timer {
                            id: horizonRevealTimer
                            interval: 90
                            repeat: false
                            onTriggered: {
                                if (root.open)
                                    dayHorizonCard.animFrac = dayHorizonCard.targetFrac;
                            }
                        }

                        Behavior on animFrac {
                            enabled: root.open && !root.reducedMotion
                            Anim { type: Anim.SpatialSpring }
                        }

                        Rectangle {
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: 16
                            anchors.rightMargin: 16
                            y: 1
                            height: 1
                            color: Theme.alpha(Theme.text, 0.08)
                        }

                        Item {
                            id: heroTopRow
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            anchors.topMargin: 12
                            height: 78

                            // Left: Greeting + Live Clock + Date
                            Column {
                                anchors.left: parent.left
                                anchors.top: parent.top
                                width: Math.max(136, Math.round(parent.width * 0.54))
                                spacing: 4

                                Text {
                                    text: root.greeting
                                    font.family: Theme.fontSans
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    font.letterSpacing: 1.1
                                    color: Theme.accent
                                }

                                Row {
                                    spacing: 4

                                    Text {
                                        id: heroTimeMain
                                        text: root.formattedClockMain(root.now)
                                        font.family: Theme.fontMono
                                        font.pixelSize: 26
                                        font.weight: Font.Bold
                                        color: Theme.text
                                    }

                                    Text {
                                        anchors.baseline: heroTimeMain.baseline
                                        text: root.formattedClockSuffix(root.now)
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                        color: Theme.subtext
                                    }
                                }

                                Text {
                                    width: parent.width
                                    text: root.formattedDate(root.now)
                                    font.family: Theme.fontSans
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                    color: Theme.inkMuted
                                    elide: Text.ElideRight
                                }
                            }

                            // Right: Local Week / Day-of-Year badge + Remaining Day + % of day
                            Column {
                                anchors.right: parent.right
                                anchors.top: parent.top
                                width: Math.max(120, Math.round(parent.width * 0.45))
                                spacing: 5

                                Rectangle {
                                    anchors.right: parent.right
                                    height: 22
                                    width: Math.round(weekBadgeTxt.implicitWidth) + 14
                                    radius: Theme.radiusPill
                                    color: Theme.accentTint
                                    border.width: 1
                                    border.color: Theme.accentBorder

                                    Text {
                                        id: weekBadgeTxt
                                        anchors.centerIn: parent
                                        text: "W" + root.isoWeek + " · Day " + root.dayOfYear + "/" + root.daysInYear
                                        font.family: Theme.fontMono
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                        color: Theme.accent
                                    }
                                }

                                Text {
                                    width: parent.width
                                    horizontalAlignment: Text.AlignRight
                                    text: root.dayLeftStr
                                    font.family: Theme.fontMono
                                    font.pixelSize: 13
                                    font.weight: Font.Bold
                                    color: Theme.text
                                    elide: Text.ElideRight
                                }

                                Text {
                                    width: parent.width
                                    horizontalAlignment: Text.AlignRight
                                    text: root.dayPct + "% of day"
                                    font.family: Theme.fontSans
                                    font.pixelSize: 10
                                    font.weight: Font.Medium
                                    color: Theme.inkFaint
                                    elide: Text.ElideRight
                                }
                            }
                        }

                        // Bottom Band: 24h Progress Curve via GPU Shape (CurveRenderer, 0% idle cost)
                        Item {
                            id: horizonCurveBand
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            height: 60

                            readonly property real padX: 18
                            readonly property real span: Math.max(20, width - padX * 2)
                            readonly property real baseY: height - 18
                            readonly property real arcH: Math.max(14, height - 30)
                            readonly property real orbX: padX + span * dayHorizonCard.animFrac
                            readonly property real orbY: baseY - Math.sin(dayHorizonCard.animFrac * Math.PI) * arcH

                            readonly property string curveStrokeSvg: {
                                const x0 = horizonCurveBand.padX;
                                const x1 = x0 + horizonCurveBand.span;
                                const by = horizonCurveBand.baseY;
                                const ah = horizonCurveBand.arcH;
                                const c1x = x0 + 0.4244 * horizonCurveBand.span;
                                const c2x = x0 + 0.5756 * horizonCurveBand.span;
                                const cy = by - 1.3333 * ah;
                                return "M " + x0.toFixed(1) + " " + by.toFixed(1)
                                     + " C " + c1x.toFixed(1) + " " + cy.toFixed(1)
                                     + " " + c2x.toFixed(1) + " " + cy.toFixed(1)
                                     + " " + x1.toFixed(1) + " " + by.toFixed(1);
                            }

                            readonly property string curveFillSvg: horizonCurveBand.curveStrokeSvg
                                + " L " + (horizonCurveBand.padX + horizonCurveBand.span).toFixed(1) + " " + horizonCurveBand.baseY.toFixed(1)
                                + " L " + horizonCurveBand.padX.toFixed(1) + " " + horizonCurveBand.baseY.toFixed(1) + " Z"

                            // Full 24h muted baseline + remaining curve track
                            Shape {
                                anchors.fill: parent
                                preferredRendererType: Shape.CurveRenderer
                                antialiasing: true

                                ShapePath {
                                    fillColor: "transparent"
                                    strokeColor: Theme.alpha(Theme.border, 0.42)
                                    strokeWidth: 1
                                    startX: horizonCurveBand.padX
                                    startY: horizonCurveBand.baseY
                                    PathLine {
                                        x: horizonCurveBand.padX + horizonCurveBand.span
                                        y: horizonCurveBand.baseY
                                    }
                                }

                                ShapePath {
                                    fillColor: "transparent"
                                    strokeColor: Theme.alpha(Theme.subtext, 0.30)
                                    strokeWidth: 1.5
                                    strokeStyle: ShapePath.DashLine
                                    dashPattern: [3, 3]
                                    PathSvg { path: horizonCurveBand.curveStrokeSvg }
                                }
                            }

                            // Active elapsed portion (GPU-clipped static Shape -> zero path rebuilds)
                            Item {
                                x: 0
                                y: 0
                                width: Math.max(0, Math.min(parent.width, Math.round(horizonCurveBand.orbX)))
                                height: parent.height
                                clip: true

                                Shape {
                                    width: horizonCurveBand.width
                                    height: horizonCurveBand.height
                                    preferredRendererType: Shape.CurveRenderer
                                    antialiasing: true

                                    ShapePath {
                                        strokeWidth: 0
                                        strokeColor: "transparent"
                                        fillGradient: LinearGradient {
                                            x1: 0
                                            y1: horizonCurveBand.baseY - horizonCurveBand.arcH
                                            x2: 0
                                            y2: horizonCurveBand.baseY
                                            GradientStop { position: 0.0; color: Theme.alpha(Theme.accent, 0.24) }
                                            GradientStop { position: 1.0; color: Theme.alpha(Theme.accent, 0.02) }
                                        }
                                        PathSvg { path: horizonCurveBand.curveFillSvg }
                                    }

                                    ShapePath {
                                        fillColor: "transparent"
                                        strokeColor: Theme.accent
                                        strokeWidth: 2.2
                                        capStyle: ShapePath.RoundCap
                                        PathSvg { path: horizonCurveBand.curveStrokeSvg }
                                    }
                                }
                            }

                            // Discreet 24h hour markers (00 · 06 · 12 · 18 · 24)
                            Repeater {
                                model: [
                                    { label: "00", frac: 0.0 },
                                    { label: "06", frac: 0.25 },
                                    { label: "12", frac: 0.5 },
                                    { label: "18", frac: 0.75 },
                                    { label: "24", frac: 1.0 }
                                ]

                                Text {
                                    required property var modelData
                                    x: Math.round(horizonCurveBand.padX + horizonCurveBand.span * modelData.frac - implicitWidth * 0.5)
                                    y: Math.round(horizonCurveBand.baseY + 4)
                                    text: modelData.label
                                    font.family: Theme.fontMono
                                    font.pixelSize: 9
                                    font.weight: Font.Medium
                                    color: Theme.inkFaint
                                }
                            }

                            // Luminous marker dot for the exact current moment
                            Rectangle {
                                x: Math.round(horizonCurveBand.orbX - width / 2)
                                y: Math.round(horizonCurveBand.orbY - height / 2)
                                width: 20
                                height: 20
                                radius: 10
                                color: Theme.alpha(Theme.accent, 0.26)
                            }
                            Rectangle {
                                x: Math.round(horizonCurveBand.orbX - width / 2)
                                y: Math.round(horizonCurveBand.orbY - height / 2)
                                width: 10
                                height: 10
                                radius: 5
                                color: Theme.accent
                                border.width: 2
                                border.color: Theme.surface
                            }
                        }
                    }

                    // === CARD 2: TIME PULSE (7-Day Week Strip + 3 M3 Expressive Bento Mini-Cards) ===
                    Card {
                        width: parent.width
                        padX: 12
                        padY: 10

                        Column {
                            width: parent.width
                            spacing: 8

                            Item {
                                width: parent.width
                                height: 16

                                Text {
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "TIME PULSE"
                                    font.family: Theme.fontSans
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    font.letterSpacing: 0.8
                                    color: Theme.subtext
                                }

                                Text {
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: root.monthNames[root.now.getMonth()] + " " + root.now.getFullYear()
                                    font.family: Theme.fontSans
                                    font.pixelSize: 10
                                    font.weight: Font.Medium
                                    color: Theme.inkFaint
                                }
                            }

                            // 7-day compact strip (S M T W T F S) -> click any day to jump directly to Cal tab
                            Row {
                                width: parent.width
                                spacing: 4

                                readonly property int dayW: Math.floor((width - 24) / 7)

                                Repeater {
                                    model: root.currentWeekDays

                                    Rectangle {
                                        id: wkCell
                                        required property var modelData
                                        width: parent.dayW
                                        height: 36
                                        radius: wkMa.pressed
                                            ? Math.max(4, Theme.radiusSm - 3)
                                            : (modelData.isToday ? Theme.radiusPill : Theme.radiusSm)
                                        color: modelData.isToday
                                            ? Theme.accent
                                            : (wkMa.containsMouse ? Theme.bgHover : Theme.alpha(Theme.surfaceLow, 0.72))
                                        border.width: modelData.isToday ? 0 : 1
                                        border.color: wkMa.containsMouse ? Theme.accentBorder : Theme.borderSoft

                                        Behavior on radius {
                                            NumberAnimation { duration: root.reducedMotion ? 0 : Theme.durFastEffects; easing.type: Easing.OutCubic }
                                        }
                                        Behavior on color {
                                            ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast }
                                        }

                                        StateLayer {
                                            id: wkState
                                            autoRipple: false
                                            hovered: wkMa.containsMouse
                                            pressed: wkMa.pressed
                                            radius: wkCell.radius
                                            tint: wkCell.modelData.isToday ? Theme.fgAccent : Theme.accent
                                            z: 1
                                        }

                                        Column {
                                            anchors.centerIn: parent
                                            spacing: 1
                                            z: 2

                                            Text {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                text: wkCell.modelData.letter
                                                font.family: Theme.fontSans
                                                font.pixelSize: 9
                                                font.weight: Font.Bold
                                                color: wkCell.modelData.isToday ? Theme.fgAccent : Theme.inkMuted
                                            }

                                            Text {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                text: String(wkCell.modelData.dayNum)
                                                font.family: Theme.fontMono
                                                font.pixelSize: 11
                                                font.weight: wkCell.modelData.isToday ? Font.Bold : Font.DemiBold
                                                color: wkCell.modelData.isToday ? Theme.fgAccent : Theme.text
                                            }
                                        }

                                        MouseArea {
                                            id: wkMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onPressed: (mouse) => wkState.triggerRipple(mouse.x, mouse.y)
                                            onClicked: {
                                                root.viewYear = wkCell.modelData.year;
                                                root.viewMonth = wkCell.modelData.month;
                                                root.selectedDay = wkCell.modelData.dayNum;
                                                root.activeTab = "calendar";
                                            }
                                        }
                                    }
                                }
                            }

                            // 3 M3 Expressive Bento Mini-Cards side-by-side (Focus | Timer | Year Horizon)
                            Row {
                                width: parent.width
                                spacing: 6

                                readonly property int bentoW: Math.floor((width - 12) / 3)

                                // Bento 1: Focus (Pomodoro)
                                Rectangle {
                                    id: focusBento
                                    width: parent.bentoW
                                    height: 54
                                    radius: focusBentoMa.pressed ? Math.max(4, Theme.radiusSm - 3) : Theme.radiusSm
                                    color: ChronoService.pomoRunning
                                        ? Theme.accentTint
                                        : (focusBentoMa.containsMouse ? Theme.bgHover : Theme.alpha(Theme.surfaceLow, 0.78))
                                    border.width: 1
                                    border.color: ChronoService.pomoRunning
                                        ? Theme.accentBorder
                                        : (focusBentoMa.containsMouse ? Theme.accentBorder : Theme.borderSoft)

                                    Behavior on radius { NumberAnimation { duration: root.reducedMotion ? 0 : Theme.durFastEffects; easing.type: Easing.OutCubic } }
                                    Behavior on color { ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast } }

                                    StateLayer {
                                        id: focusBentoState
                                        autoRipple: false
                                        hovered: focusBentoMa.containsMouse
                                        pressed: focusBentoMa.pressed
                                        radius: focusBento.radius
                                        tint: Theme.accent
                                        z: 1
                                    }

                                    Column {
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        spacing: 3
                                        z: 2

                                        Row {
                                            spacing: 4

                                            Icon {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "󱎬"
                                                size: 11
                                                color: Theme.accent
                                            }

                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "Focus"
                                                font.family: Theme.fontSans
                                                font.pixelSize: 10
                                                font.weight: Font.Bold
                                                color: Theme.subtext
                                            }
                                        }

                                        Text {
                                            width: parent.width
                                            text: root.focusBentoMain
                                            font.family: Theme.fontMono
                                            font.pixelSize: 11
                                            font.weight: Font.Bold
                                            color: ChronoService.pomoRunning ? Theme.accent : Theme.text
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            width: parent.width
                                            text: root.focusBentoSub
                                            font.family: Theme.fontSans
                                            font.pixelSize: 9
                                            color: Theme.inkFaint
                                            elide: Text.ElideRight
                                        }
                                    }

                                    MouseArea {
                                        id: focusBentoMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onPressed: (mouse) => focusBentoState.triggerRipple(mouse.x, mouse.y)
                                        onClicked: root.activeTab = "pomodoro"
                                    }
                                }

                                // Bento 2: Timer
                                Rectangle {
                                    id: timerBento
                                    width: parent.bentoW
                                    height: 54
                                    radius: timerBentoMa.pressed ? Math.max(4, Theme.radiusSm - 3) : Theme.radiusSm
                                    color: ChronoService.anyTimerRunning
                                        ? Theme.accentTint
                                        : (timerBentoMa.containsMouse ? Theme.bgHover : Theme.alpha(Theme.surfaceLow, 0.78))
                                    border.width: 1
                                    border.color: ChronoService.anyTimerRunning
                                        ? Theme.accentBorder
                                        : (timerBentoMa.containsMouse ? Theme.accentBorder : Theme.borderSoft)

                                    Behavior on radius { NumberAnimation { duration: root.reducedMotion ? 0 : Theme.durFastEffects; easing.type: Easing.OutCubic } }
                                    Behavior on color { ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast } }

                                    StateLayer {
                                        id: timerBentoState
                                        autoRipple: false
                                        hovered: timerBentoMa.containsMouse
                                        pressed: timerBentoMa.pressed
                                        radius: timerBento.radius
                                        tint: Theme.accent
                                        z: 1
                                    }

                                    Column {
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        spacing: 3
                                        z: 2

                                        Row {
                                            spacing: 4

                                            Icon {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "󱎫"
                                                size: 11
                                                color: Theme.secondary
                                            }

                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "Timer"
                                                font.family: Theme.fontSans
                                                font.pixelSize: 10
                                                font.weight: Font.Bold
                                                color: Theme.subtext
                                            }
                                        }

                                        Text {
                                            width: parent.width
                                            text: root.timerBentoMain
                                            font.family: Theme.fontMono
                                            font.pixelSize: 11
                                            font.weight: Font.Bold
                                            color: ChronoService.anyTimerRunning ? Theme.accent : Theme.text
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            width: parent.width
                                            text: root.timerBentoSub
                                            font.family: Theme.fontSans
                                            font.pixelSize: 9
                                            color: Theme.inkFaint
                                            elide: Text.ElideRight
                                        }
                                    }

                                    MouseArea {
                                        id: timerBentoMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onPressed: (mouse) => timerBentoState.triggerRipple(mouse.x, mouse.y)
                                        onClicked: root.activeTab = "timers"
                                    }
                                }

                                // Bento 3: Year Horizon (with Material 3 micro-progress bar)
                                Rectangle {
                                    id: yearBento
                                    width: parent.bentoW
                                    height: 54
                                    radius: Theme.radiusSm
                                    color: Theme.alpha(Theme.surfaceLow, 0.78)
                                    border.width: 1
                                    border.color: Theme.borderSoft

                                    Column {
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        spacing: 4

                                        Row {
                                            spacing: 4

                                            Icon {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "󰃮"
                                                size: 11
                                                color: Theme.tertiary
                                            }

                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "Year"
                                                font.family: Theme.fontSans
                                                font.pixelSize: 10
                                                font.weight: Font.Bold
                                                color: Theme.subtext
                                            }
                                        }

                                        Text {
                                            width: parent.width
                                            text: root.yearPct + "% · " + root.yearDaysLeft + "d left"
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                            font.weight: Font.Bold
                                            color: Theme.text
                                            elide: Text.ElideRight
                                        }

                                        // Material 3 micro progress bar
                                        Rectangle {
                                            width: parent.width
                                            height: 4
                                            radius: 2
                                            color: Theme.bgTrack
                                            clip: true

                                            Rectangle {
                                                anchors.left: parent.left
                                                anchors.top: parent.top
                                                anchors.bottom: parent.bottom
                                                width: Math.max(4, Math.round(parent.width * (root.yearPct / 100.0)))
                                                radius: 2
                                                color: Theme.tertiary
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Reminders Card
                    Card {
                        width: parent.width
                        padX: 12
                        padY: 11

                        Column {
                            width: parent.width
                            spacing: 8

                            Row {
                                width: parent.width
                                spacing: 6

                                Text {
                                    text: "REMINDERS"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                    color: Theme.subtext
                                }

                                Item {
                                    width: Math.max(8, parent.width - 170)
                                    height: 1
                                }

                                Chip {
                                    visible: WeatherService.reminders.some((r) => r.done)
                                    label: "Clear done"
                                    fontSize: 10
                                    chipHeight: 20
                                    padX: 7
                                    onClicked: WeatherService.clearDoneReminders()
                                }
                            }

                            Row {
                                width: parent.width
                                spacing: 6

                                Rectangle {
                                    width: parent.width - 42
                                    height: 28
                                    radius: Theme.radiusPill
                                    color: Theme.alpha(Theme.surfaceLow, 0.9)
                                    border.width: 1
                                    border.color: remInput.activeFocus ? Theme.accent : Theme.borderSoft

                                    TextInput {
                                        id: remInput
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 10
                                        verticalAlignment: Text.AlignVCenter
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 12
                                        color: Theme.text
                                        selectionColor: Theme.accent
                                        selectedTextColor: Theme.fgAccent
                                        clip: true
                                        onAccepted: {
                                            WeatherService.addReminder(remInput.text);
                                            remInput.text = "";
                                        }

                                        Text {
                                            visible: remInput.text === ""
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "Add a reminder..."
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            color: Theme.subtext
                                        }
                                    }
                                }

                                Chip {
                                    icon: "󰐕"
                                    active: true
                                    chipHeight: 28
                                    padX: 9
                                    onClicked: {
                                        WeatherService.addReminder(remInput.text);
                                        remInput.text = "";
                                    }
                                }
                            }

                            Text {
                                visible: WeatherService.reminders.length === 0
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                text: "No reminders for today"
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                color: Theme.subtext
                            }

                            Repeater {
                                model: WeatherService.reminders

                                Rectangle {
                                    required property var modelData
                                    width: parent.width
                                    height: 30
                                    radius: Theme.radiusSm
                                    color: Theme.alpha(Theme.surfaceLow, 0.55)

                                    Row {
                                        anchors.fill: parent
                                        anchors.leftMargin: 8
                                        anchors.rightMargin: 6
                                        spacing: 8

                                        Icon {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: modelData.done ? "󰄲" : "󰄱"
                                            size: 14
                                            color: modelData.done ? Theme.accent : Theme.subtext

                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: WeatherService.toggleReminder(modelData.id)
                                            }
                                        }

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: parent.width - 48
                                            text: modelData.text
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 12
                                            font.strikeout: !!modelData.done
                                            color: modelData.done ? Theme.subtext : Theme.text
                                            elide: Text.ElideRight

                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: WeatherService.toggleReminder(modelData.id)
                                            }
                                        }

                                        Icon {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "󰅖"
                                            size: 12
                                            color: Theme.subtext

                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: WeatherService.removeReminder(modelData.id)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // === TAB 2: CALENDAR (Clean QML Month Grid) ===
            Card {
                readonly property bool tabActive: root.activeTab === "calendar"
                opacity: tabActive ? 1.0 : 0.0
                visible: opacity > 0.01
                enabled: tabActive
                anchors.fill: parent
                padX: 12
                padY: 12

                Behavior on opacity { Anim { type: Anim.FastEffects } }

                Column {
                    width: parent.width
                    spacing: 10

                    Item {
                        width: parent.width
                        height: 32

                        Text {
                            anchors.left: parent.left
                            anchors.right: calNavRow.left
                            anchors.rightMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.monthNames[root.viewMonth] + " " + root.viewYear
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fs(15)
                            font.weight: Font.Bold
                            color: Theme.text
                            elide: Text.ElideRight
                        }

                        Row {
                            id: calNavRow
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 6

                            Chip {
                                anchors.verticalCenter: parent.verticalCenter
                                icon: "󰅁"
                                iconSize: 13
                                chipHeight: 28
                                padX: 9
                                onClicked: root.shiftMonth(-1)
                            }

                            Chip {
                                anchors.verticalCenter: parent.verticalCenter
                                label: "Today"
                                fontSize: 11
                                chipHeight: 28
                                padX: 11
                                active: root.viewYear === root.now.getFullYear() && root.viewMonth === root.now.getMonth()
                                onClicked: root.jumpToday()
                            }

                            Chip {
                                anchors.verticalCenter: parent.verticalCenter
                                icon: "󰅂"
                                iconSize: 13
                                chipHeight: 28
                                padX: 9
                                onClicked: root.shiftMonth(1)
                            }
                        }
                    }

                    Grid {
                        width: parent.width
                        columns: 7

                        Repeater {
                            model: root.weekdayShort

                            Text {
                                required property string modelData
                                width: Math.floor(parent.width / 7)
                                height: 24
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                text: modelData
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                color: Theme.accent
                            }
                        }
                    }

                    Grid {
                        width: parent.width
                        columns: 7
                        rowSpacing: 4

                        Repeater {
                            model: root.calendarCells

                            Rectangle {
                                required property var modelData
                                width: Math.floor(parent.width / 7)
                                height: 46
                                radius: Theme.radiusSm
                                color: modelData.isToday
                                     ? Theme.accent
                                     : (modelData.isSelected && modelData.inMonth
                                        ? Theme.accentTint
                                        : (dayMa.containsMouse && modelData.inMonth ? Theme.bgHover : "transparent"))
                                border.width: (modelData.isSelected && modelData.inMonth && !modelData.isToday) ? 1 : 0
                                border.color: Theme.accentBorder

                                Text {
                                    anchors.centerIn: parent
                                    text: String(modelData.day)
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                    font.weight: (modelData.isToday || (modelData.isSelected && modelData.inMonth)) ? Font.Bold : Font.Medium
                                    color: modelData.isToday
                                         ? Theme.fgAccent
                                         : (modelData.inMonth ? Theme.text : Theme.alpha(Theme.subtext, 0.58))
                                }

                                MouseArea {
                                    id: dayMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: modelData.inMonth ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    onClicked: {
                                        if (modelData.inMonth)
                                            root.selectedDay = modelData.day;
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // === TAB 3: POMODORO (Focus / Short Break / Long Break + Auto-DND) ===
            Flickable {
                readonly property bool tabActive: root.activeTab === "pomodoro"
                opacity: tabActive ? 1.0 : 0.0
                visible: opacity > 0.01
                enabled: tabActive
                anchors.fill: parent
                contentWidth: width
                contentHeight: pomoCol.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Behavior on opacity { Anim { type: Anim.FastEffects } }

                Column {
                    id: pomoCol
                    width: parent.width
                    spacing: 10

                    Card {
                        width: parent.width
                        padX: 16
                        padY: 16

                        Column {
                            width: parent.width
                            spacing: 12

                            // Phase status + session counter
                            Item {
                                width: parent.width
                                height: 22

                                Row {
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 6

                                    Icon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: ChronoService.pomoPhase === "focus" ? "󱎬" : (ChronoService.pomoActive ? "󰅶" : "󱎬")
                                        size: 15
                                        color: ChronoService.pomoPhase === "focus" ? Theme.accent : Theme.success
                                    }

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: ChronoService.phaseLabel(ChronoService.pomoPhase).toUpperCase()
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        font.weight: Font.Bold
                                        color: ChronoService.pomoPhase === "focus" ? Theme.accent : Theme.text
                                    }
                                }

                                Text {
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: ChronoService.pomoDoneToday + " focus done today"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                    color: Theme.subtext
                                }
                            }

                            // Big countdown display
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: ChronoService.formatCountdown(ChronoService.pomoRemainingMs)
                                font.family: Theme.fontMono
                                font.pixelSize: 44
                                font.weight: Font.Bold
                                color: ChronoService.pomoRunning
                                    ? (ChronoService.pomoPhase === "focus" ? Theme.accent : Theme.success)
                                    : Theme.text
                            }

                            // Progress bar
                            Rectangle {
                                width: parent.width
                                height: 7
                                radius: 4
                                color: Theme.bgTrack
                                clip: true

                                Rectangle {
                                    readonly property real frac: ChronoService.pomoTotalMs > 0
                                        ? Math.max(0, Math.min(1, 1.0 - (ChronoService.pomoRemainingMs / ChronoService.pomoTotalMs)))
                                        : 0
                                    width: Math.round(parent.width * (ChronoService.pomoActive ? frac : 0))
                                    height: parent.height
                                    radius: 4
                                    color: ChronoService.pomoPhase === "focus" ? Theme.accent : Theme.success
                                }
                            }

                            // Round dots (4 rounds per long break)
                            Row {
                                anchors.horizontalCenter: parent.horizontalCenter
                                spacing: 8

                                Repeater {
                                    model: ChronoService.pomoRoundsPerLong

                                    Rectangle {
                                        required property int index
                                        readonly property int modRound: ChronoService.pomoRound % Math.max(1, ChronoService.pomoRoundsPerLong)
                                        readonly property bool completed: index < modRound
                                        readonly property bool current: ChronoService.pomoPhase === "focus" && index === modRound

                                        width: current ? 24 : 8
                                        height: 8
                                        radius: 4
                                        color: (completed || current) ? Theme.accent : Theme.bgTrack

                                        Behavior on width { Anim { type: Anim.FastSpatial } }
                                    }
                                }
                            }

                            // Transport buttons
                            Row {
                                anchors.horizontalCenter: parent.horizontalCenter
                                spacing: 8

                                Chip {
                                    icon: ChronoService.pomoRunning ? "󰏤" : "󰐊"
                                    label: ChronoService.pomoRunning ? "Pause" : (ChronoService.pomoActive ? "Resume" : "Start Focus")
                                    active: true
                                    chipHeight: 34
                                    padX: 14
                                    fontSize: 12
                                    onClicked: ChronoService.pomoToggle()
                                }

                                Chip {
                                    visible: ChronoService.pomoActive
                                    icon: "󰐕"
                                    label: "1m"
                                    chipHeight: 34
                                    padX: 9
                                    fontSize: 11
                                    onClicked: ChronoService.pomoExtend(60)
                                }

                                Chip {
                                    visible: ChronoService.pomoActive
                                    icon: "󰒭"
                                    chipHeight: 34
                                    padX: 9
                                    onClicked: ChronoService.pomoSkip()
                                }

                                Chip {
                                    visible: ChronoService.pomoActive
                                    icon: "󰓛"
                                    danger: true
                                    chipHeight: 34
                                    padX: 9
                                    onClicked: ChronoService.pomoStop()
                                }
                            }
                        }
                    }

                    // Pomodoro Cycle Settings + Auto-DND Card
                    Card {
                        width: parent.width
                        padX: 14
                        padY: 12

                        Column {
                            width: parent.width
                            spacing: 10

                            Text {
                                text: "CYCLE & FOCUS OPTIONS"
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: Theme.subtext
                            }

                            // Focus duration stepper
                            Item {
                                width: parent.width
                                height: 28

                                Text {
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "Focus Duration"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    color: Theme.text
                                }

                                Row {
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 6

                                    Chip { icon: "󰍴"; chipHeight: 24; padX: 7; onClicked: Prefs.set("pomoFocusMin", Math.max(5, Prefs.pomoFocusMin - 5)) }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 44
                                        horizontalAlignment: Text.AlignHCenter
                                        text: Prefs.pomoFocusMin + " min"
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                        font.weight: Font.Bold
                                        color: Theme.accent
                                    }
                                    Chip { icon: "󰐕"; chipHeight: 24; padX: 7; onClicked: Prefs.set("pomoFocusMin", Math.min(90, Prefs.pomoFocusMin + 5)) }
                                }
                            }

                            // Short break stepper
                            Item {
                                width: parent.width
                                height: 28

                                Text {
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "Short Break"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    color: Theme.text
                                }

                                Row {
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 6

                                    Chip { icon: "󰍴"; chipHeight: 24; padX: 7; onClicked: Prefs.set("pomoBreakMin", Math.max(1, Prefs.pomoBreakMin - 1)) }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 44
                                        horizontalAlignment: Text.AlignHCenter
                                        text: Prefs.pomoBreakMin + " min"
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                        font.weight: Font.Bold
                                        color: Theme.text
                                    }
                                    Chip { icon: "󰐕"; chipHeight: 24; padX: 7; onClicked: Prefs.set("pomoBreakMin", Math.min(30, Prefs.pomoBreakMin + 1)) }
                                }
                            }

                            // Long break stepper
                            Item {
                                width: parent.width
                                height: 28

                                Text {
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "Long Break (every 4)"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    color: Theme.text
                                }

                                Row {
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 6

                                    Chip { icon: "󰍴"; chipHeight: 24; padX: 7; onClicked: ChronoService.setPomoLongMin(ChronoService.pomoLongMin - 5) }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 44
                                        horizontalAlignment: Text.AlignHCenter
                                        text: ChronoService.pomoLongMin + " min"
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                        font.weight: Font.Bold
                                        color: Theme.text
                                    }
                                    Chip { icon: "󰐕"; chipHeight: 24; padX: 7; onClicked: ChronoService.setPomoLongMin(ChronoService.pomoLongMin + 5) }
                                }
                            }

                            // Auto-DND Toggle
                            Item {
                                width: parent.width
                                height: 34

                                Column {
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - 56
                                    spacing: 1

                                    Text {
                                        text: "Auto Do Not Disturb"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 12
                                        font.weight: Font.DemiBold
                                        color: Theme.text
                                    }

                                    Text {
                                        text: "Silences alerts during Focus and restores previous mode"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        color: Theme.subtext
                                        elide: Text.ElideRight
                                        width: parent.width
                                    }
                                }

                                Switch {
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    checked: Prefs.pomoAutoDnd
                                    onToggled: Prefs.set("pomoAutoDnd", !Prefs.pomoAutoDnd)
                                }
                            }
                        }
                    }
                }
            }

            // === TAB 4: TIMERS (Quick Presets + Custom + Persistent Countdown List) ===
            Column {
                readonly property bool tabActive: root.activeTab === "timers"
                opacity: tabActive ? 1.0 : 0.0
                visible: opacity > 0.01
                enabled: tabActive
                anchors.fill: parent
                spacing: 10

                Behavior on opacity { Anim { type: Anim.FastEffects } }

                Card {
                    id: timerAddCard
                    width: parent.width
                    padX: 12
                    padY: 11

                    Column {
                        width: parent.width
                        spacing: 9

                        Text {
                            text: "QUICK PRESETS"
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: Theme.subtext
                        }

                        Row {
                            width: parent.width
                            spacing: 6

                            Repeater {
                                model: [
                                    { label: "1m",  sec: 60 },
                                    { label: "5m",  sec: 300 },
                                    { label: "10m", sec: 600 },
                                    { label: "15m", sec: 900 },
                                    { label: "25m", sec: 1500 }
                                ]

                                Chip {
                                    required property var modelData
                                    label: modelData.label
                                    chipHeight: 28
                                    padX: 11
                                    fontSize: 11
                                    onClicked: ChronoService.addTimer(modelData.sec, "")
                                }
                            }
                        }

                        Rectangle { width: parent.width; height: 1; color: Theme.borderSoft }

                        // Custom duration creator
                        Row {
                            width: parent.width
                            spacing: 6

                            Chip {
                                icon: "󰍴"
                                chipHeight: 28
                                padX: 7
                                onClicked: {
                                    if (root.customMin > 1)
                                        root.customMin -= 1;
                                    else if (root.customMin === 1) {
                                        root.customMin = 0;
                                        root.customSec = 30;
                                    }
                                }
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 62
                                horizontalAlignment: Text.AlignHCenter
                                text: root.pad2(root.customMin) + ":" + root.pad2(root.customSec)
                                font.family: Theme.fontMono
                                font.pixelSize: 13
                                font.weight: Font.Bold
                                color: Theme.text
                            }

                            Chip {
                                icon: "󰐕"
                                chipHeight: 28
                                padX: 7
                                onClicked: {
                                    if (root.customMin === 0 && root.customSec === 30) {
                                        root.customMin = 1;
                                        root.customSec = 0;
                                    } else {
                                        root.customMin = Math.min(180, root.customMin + 1);
                                    }
                                }
                            }

                            Rectangle {
                                width: Math.max(80, parent.width - 230)
                                height: 28
                                radius: Theme.radiusPill
                                color: Theme.alpha(Theme.surfaceLow, 0.9)
                                border.width: 1
                                border.color: timerLabelInput.activeFocus ? Theme.accent : Theme.borderSoft

                                TextInput {
                                    id: timerLabelInput
                                    anchors.fill: parent
                                    anchors.leftMargin: 9
                                    anchors.rightMargin: 9
                                    verticalAlignment: Text.AlignVCenter
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    color: Theme.text
                                    clip: true

                                    Text {
                                        visible: timerLabelInput.text === ""
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "Label (optional)"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        color: Theme.subtext
                                    }
                                }
                            }

                            Chip {
                                icon: "󰐊"
                                label: "Start"
                                active: true
                                chipHeight: 28
                                padX: 10
                                fontSize: 11
                                onClicked: {
                                    const totalSec = root.customMin * 60 + root.customSec;
                                    if (totalSec >= 5) {
                                        ChronoService.addTimer(totalSec, timerLabelInput.text);
                                        timerLabelInput.text = "";
                                    }
                                }
                            }
                        }
                    }
                }

                // Timers list
                Card {
                    width: parent.width
                    height: Math.max(180, parent.height - timerAddCard.implicitHeight - 10)
                    padX: 12
                    padY: 10

                    Column {
                        anchors.fill: parent
                        spacing: 8

                        Item {
                            width: parent.width
                            height: 22

                            Text {
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                text: ChronoService.timers.length > 0
                                    ? ("ACTIVE TIMERS (" + ChronoService.timers.length + ")")
                                    : "NO TIMERS"
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: Theme.subtext
                            }

                            Chip {
                                visible: ChronoService.timers.some((t) => t && !t.running && t.leftMs <= 0)
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                label: "Clear done"
                                fontSize: 10
                                chipHeight: 20
                                padX: 7
                                onClicked: ChronoService.clearFinishedTimers()
                            }
                        }

                        Item {
                            visible: ChronoService.timers.length === 0
                            width: parent.width
                            height: Math.max(80, parent.height - 32)

                            Column {
                                anchors.centerIn: parent
                                spacing: 6

                                Icon {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: "󱎫"
                                    size: 28
                                    color: Theme.inkFaint
                                }

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: "Pick a preset above to start a timer"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    color: Theme.subtext
                                }
                            }
                        }

                        ListView {
                            visible: ChronoService.timers.length > 0
                            width: parent.width
                            height: Math.max(80, parent.height - 32)
                            clip: true
                            spacing: 6
                            boundsBehavior: Flickable.StopAtBounds
                            model: ChronoService.timers

                            delegate: Rectangle {
                                required property var modelData
                                readonly property real remMs: ChronoService.timerRemainingMs(modelData)
                                readonly property real frac: modelData.totalMs > 0 ? Math.max(0, Math.min(1, remMs / modelData.totalMs)) : 0
                                readonly property bool done: !modelData.running && remMs <= 0

                                width: ListView.view.width
                                height: 58
                                radius: Theme.radiusSm
                                color: done ? Theme.alpha(Theme.error, 0.16) : Theme.alpha(Theme.surfaceLow, 0.72)
                                border.width: 1
                                border.color: done ? Theme.error : (modelData.running ? Theme.accentBorder : Theme.borderSoft)

                                Column {
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    spacing: 6

                                    Item {
                                        width: parent.width
                                        height: 30

                                        Column {
                                            anchors.left: parent.left
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: parent.width - 148
                                            spacing: 1

                                            Text {
                                                text: ChronoService.formatCountdown(remMs)
                                                font.family: Theme.fontMono
                                                font.pixelSize: 15
                                                font.weight: Font.Bold
                                                color: done ? Theme.error : (modelData.running ? Theme.accent : Theme.text)
                                            }

                                            Text {
                                                width: parent.width
                                                text: modelData.label + (done ? " · Done" : (modelData.running ? "" : " · Paused"))
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 10
                                                color: Theme.subtext
                                                elide: Text.ElideRight
                                            }
                                        }

                                        Row {
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: 4

                                            Chip { label: "+1m"; fontSize: 10; chipHeight: 24; padX: 6; onClicked: ChronoService.extendTimer(modelData.id, 60) }
                                            Chip {
                                                icon: modelData.running ? "󰏤" : "󰐊"
                                                active: !!modelData.running
                                                chipHeight: 24
                                                padX: 7
                                                iconSize: 12
                                                onClicked: ChronoService.toggleTimer(modelData.id)
                                            }
                                            Chip { icon: "󰑐"; chipHeight: 24; padX: 6; iconSize: 12; onClicked: ChronoService.resetTimer(modelData.id) }
                                            Chip { icon: "󰅖"; danger: true; chipHeight: 24; padX: 6; iconSize: 12; onClicked: ChronoService.removeTimer(modelData.id) }
                                        }
                                    }

                                    Rectangle {
                                        width: parent.width
                                        height: 4
                                        radius: 2
                                        color: Theme.bgTrack

                                        Rectangle {
                                            width: Math.round(parent.width * frac)
                                            height: parent.height
                                            radius: 2
                                            color: done ? Theme.error : Theme.accent
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // === TAB 5: STOPWATCH (High-precision Clock + Lap Splits) ===
            Column {
                readonly property bool tabActive: root.activeTab === "stopwatch"
                opacity: tabActive ? 1.0 : 0.0
                visible: opacity > 0.01
                enabled: tabActive
                anchors.fill: parent
                spacing: 10

                Behavior on opacity { Anim { type: Anim.FastEffects } }

                Card {
                    id: swTopCard
                    width: parent.width
                    padX: 16
                    padY: 18

                    Column {
                        width: parent.width
                        spacing: 14

                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: 2

                            Text {
                                id: swMainText
                                text: ChronoService.formatClock(root.swLiveElapsed, false)
                                font.family: Theme.fontMono
                                font.pixelSize: 42
                                font.weight: Font.Bold
                                color: ChronoService.swRunning ? Theme.accent : Theme.text
                            }

                            Text {
                                anchors.baseline: swMainText.baseline
                                text: "." + root.pad2(Math.floor((Math.max(0, root.swLiveElapsed) % 1000) / 10))
                                font.family: Theme.fontMono
                                font.pixelSize: 18
                                font.weight: Font.Bold
                                color: Theme.secondary
                            }
                        }

                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: 8

                            Chip {
                                icon: ChronoService.swRunning ? "󰏤" : "󰐊"
                                label: ChronoService.swRunning ? "Pause" : (ChronoService.swActive ? "Resume" : "Start")
                                active: true
                                chipHeight: 34
                                padX: 16
                                fontSize: 12
                                onClicked: ChronoService.swToggle()
                            }

                            Chip {
                                icon: "󰈻"
                                label: "Lap"
                                chipHeight: 34
                                padX: 12
                                fontSize: 12
                                opacity: ChronoService.swRunning ? 1.0 : 0.45
                                onClicked: {
                                    if (ChronoService.swRunning)
                                        ChronoService.swLap();
                                }
                            }

                            Chip {
                                icon: "󰑐"
                                label: "Reset"
                                chipHeight: 34
                                padX: 11
                                fontSize: 12
                                opacity: ChronoService.swActive ? 1.0 : 0.45
                                onClicked: {
                                    if (ChronoService.swActive)
                                        ChronoService.swReset();
                                }
                            }
                        }
                    }
                }

                // Laps Card
                Card {
                    width: parent.width
                    height: Math.max(160, parent.height - swTopCard.implicitHeight - 10)
                    padX: 12
                    padY: 10

                    Column {
                        anchors.fill: parent
                        spacing: 8

                        Text {
                            text: ChronoService.laps.length > 0 ? ("LAPS (" + ChronoService.laps.length + ")") : "LAPS"
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: Theme.subtext
                        }

                        Item {
                            visible: ChronoService.laps.length === 0
                            width: parent.width
                            height: Math.max(80, parent.height - 28)

                            Text {
                                anchors.centerIn: parent
                                text: "Press Lap while running to record splits"
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                color: Theme.subtext
                            }
                        }

                        ListView {
                            visible: ChronoService.laps.length > 0
                            width: parent.width
                            height: Math.max(80, parent.height - 28)
                            clip: true
                            spacing: 5
                            boundsBehavior: Flickable.StopAtBounds
                            model: ChronoService.laps

                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool isBest: root.bestLapMs >= 0 && modelData.splitMs === root.bestLapMs
                                readonly property bool isWorst: root.worstLapMs >= 0 && modelData.splitMs === root.worstLapMs

                                width: ListView.view.width
                                height: 34
                                radius: Theme.radiusSm
                                color: Theme.alpha(Theme.surfaceLow, 0.68)

                                Item {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10

                                    Text {
                                        anchors.left: parent.left
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "Lap " + modelData.num
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                        color: Theme.subtext
                                    }

                                    Text {
                                        anchors.centerIn: parent
                                        text: ChronoService.formatClock(modelData.splitMs, true)
                                        font.family: Theme.fontMono
                                        font.pixelSize: 12
                                        font.weight: Font.Bold
                                        color: isBest ? Theme.success : (isWorst ? Theme.error : Theme.text)
                                    }

                                    Text {
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: ChronoService.formatClock(modelData.totalMs, true)
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                        color: Theme.subtext
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // === TAB 6: WORLD CLOCKS (Editable Timezones + Relative Offset) ===
            Column {
                readonly property bool tabActive: root.activeTab === "world"
                opacity: tabActive ? 1.0 : 0.0
                visible: opacity > 0.01
                enabled: tabActive
                anchors.fill: parent
                spacing: 10

                Behavior on opacity { Anim { type: Anim.FastEffects } }

                // Search / add city bar
                Card {
                    id: worldSearchCard
                    width: parent.width
                    padX: 10
                    padY: 9

                    Column {
                        width: parent.width
                        spacing: 7

                        Rectangle {
                            width: parent.width
                            height: 30
                            radius: Theme.radiusPill
                            color: Theme.alpha(Theme.surfaceLow, 0.9)
                            border.width: 1
                            border.color: worldInput.activeFocus ? Theme.accent : Theme.borderSoft

                            Row {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 8
                                spacing: 6

                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "󰍉"
                                    size: 13
                                    color: Theme.subtext
                                }

                                TextInput {
                                    id: worldInput
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - 24
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    color: Theme.text
                                    clip: true
                                    text: root.worldQuery
                                    onTextChanged: root.worldQuery = text
                                    onAccepted: {
                                        const matches = ChronoService.searchWorldCatalog(root.worldQuery);
                                        if (matches.length > 0) {
                                            ChronoService.addWorldZone(matches[0].tz);
                                            root.worldQuery = "";
                                            worldInput.text = "";
                                        }
                                    }

                                    Text {
                                        visible: worldInput.text === ""
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "Add city (Lisbon, Seoul, Sydney, Berlin...)"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        color: Theme.subtext
                                    }
                                }
                            }
                        }

                        // Quick suggestions while typing
                        Flow {
                            visible: root.worldQuery.trim() !== ""
                            width: parent.width
                            spacing: 5

                            Repeater {
                                model: ChronoService.searchWorldCatalog(root.worldQuery)

                                Chip {
                                    required property var modelData
                                    icon: "󰐕"
                                    label: modelData.label + " (" + modelData.region + ")"
                                    chipHeight: 24
                                    padX: 8
                                    fontSize: 10
                                    iconSize: 11
                                    onClicked: {
                                        ChronoService.addWorldZone(modelData.tz);
                                        root.worldQuery = "";
                                        worldInput.text = "";
                                    }
                                }
                            }
                        }
                    }
                }

                // Active world clocks list
                ListView {
                    width: parent.width
                    height: Math.max(140, parent.height - worldSearchCard.implicitHeight - 10)
                    clip: true
                    spacing: 7
                    boundsBehavior: Flickable.StopAtBounds
                    model: ChronoService.worldZones

                    delegate: Rectangle {
                        required property string modelData
                        readonly property var info: ChronoService.worldInfo(modelData, root.now)

                        width: ListView.view.width
                        height: 62
                        radius: Theme.radiusSm
                        color: Theme.bgTile
                        border.width: 1
                        border.color: Theme.borderSoft

                        Item {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 10

                            Row {
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 10

                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: info.isNight ? "󰖔" : "󰖨"
                                    size: 18
                                    color: info.isNight ? Theme.secondary : Theme.accent
                                }

                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 2

                                    Text {
                                        text: ChronoService.cityLabel(modelData)
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 13
                                        font.weight: Font.Bold
                                        color: Theme.text
                                    }

                                    Text {
                                        text: ChronoService.cityRegion(modelData) + "  ·  " + info.day + "  ·  " + info.diff
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        color: Theme.subtext
                                    }
                                }
                            }

                            Row {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 8

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: info.time
                                    font.family: Theme.fontMono
                                    font.pixelSize: 18
                                    font.weight: Font.Bold
                                    color: Theme.text
                                }

                                Chip {
                                    anchors.verticalCenter: parent.verticalCenter
                                    icon: "󰅖"
                                    danger: true
                                    chipHeight: 22
                                    padX: 6
                                    iconSize: 11
                                    onClicked: ChronoService.removeWorldZone(modelData)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
