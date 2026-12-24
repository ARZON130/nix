import QtQuick
import ".."
import "../ui"
import "../services"

// Lean Clock & Calendar popup with ONLY 2 tabs:
// - "Today": large unambiguous clock + Open-Meteo local weather (Sao Luis, MA) + persistent reminders
// - "Calendar": crisp QML month calendar grid
PopupSurface {
    id: root

    property string activeTab: "today"   // "today" | "calendar"
    readonly property date now: root.open ? ClockService.secondDate : ClockService.date
    property int viewYear: now.getFullYear()
    property int viewMonth: now.getMonth()
    property int selectedDay: now.getDate()

    align: "center"
    panelWidth: 380
    panelHeight: 540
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

    function formattedClock(dt) {
        let h = dt.getHours();
        const m = pad2(dt.getMinutes());
        const s = pad2(dt.getSeconds());
        if (Prefs.clock24h)
            return pad2(h) + ":" + m + ":" + s;
        const suffix = h >= 12 ? "PM" : "AM";
        h = h % 12;
        if (h === 0) h = 12;
        return pad2(h) + ":" + m + ":" + s + " " + suffix;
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

        for (let i = firstDay - 1; i >= 0; i--) {
            cells.push({ day: daysInPrev - i, inMonth: false, isToday: false, isSelected: false });
        }
        for (let d = 1; d <= daysInMonth; d++) {
            const isT = (root.viewYear === todayY && root.viewMonth === todayM && d === todayD);
            const isS = (d === root.selectedDay);
            cells.push({ day: d, inMonth: true, isToday: isT, isSelected: isS });
        }
        let nextDay = 1;
        while (cells.length < 42) {
            cells.push({ day: nextDay++, inMonth: false, isToday: false, isSelected: false });
        }
        return cells;
    }

    onOpenChanged: ClockService.setSecondPrecision("clock-panel", root.open)
    Component.onDestruction: ClockService.setSecondPrecision("clock-panel", false)

    Column {
        anchors.fill: parent
        spacing: 11

        // Header + 24h/12h toggle
        Row {
            width: parent.width
            height: 28
            spacing: 8

            Icon {
                anchors.verticalCenter: parent.verticalCenter
                text: "󰃰"
                size: 16
                color: Theme.accent
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "Clock & Calendar"
                font.family: Theme.fontFamily
                font.pixelSize: 15
                font.weight: Font.Bold
                color: Theme.text
            }

            Item {
                width: Math.max(8, parent.width - 216)
                height: 1
            }

            Chip {
                anchors.verticalCenter: parent.verticalCenter
                label: Prefs.clock24h ? "24h" : "12h"
                fontSize: 11
                chipHeight: 24
                padX: 8
                onClicked: Prefs.set("clock24h", !Prefs.clock24h)
            }
        }

        // ONLY 2 tabs: Today & Calendar
        Tabs {
            width: parent.width
            currentId: root.activeTab
            tabs: [
                { id: "today",    label: "Today",    icon: "󰃰" },
                { id: "calendar", label: "Calendar", icon: "󰃭" }
            ]
            onSelected: (tid) => root.activeTab = tid
        }

        // Animated Tab Viewport: Today & Calendar cross-slide with spring
        Item {
            width: parent.width
            height: parent.height - 84
            clip: true

        // === TAB 1: TODAY (Hero Clock + Open-Meteo Weather + Reminders) ===
        Flickable {
            readonly property bool tabActive: root.activeTab === "today"
            x: tabActive ? 0 : -22
            opacity: tabActive ? 1.0 : 0.0
            scale: tabActive ? 1.0 : 0.97
            visible: opacity > 0.01
            enabled: tabActive
            width: parent.width
            height: parent.height
            contentWidth: width
            contentHeight: todayCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Behavior on x { Anim { type: Anim.SpatialSpring } }
            Behavior on opacity { Anim { type: Anim.FastEffects } }
            Behavior on scale { Anim { type: Anim.PopIn } }

            Column {
                id: todayCol
                width: parent.width
                spacing: 10

                // Hero Clock Card
                Card {
                    width: parent.width
                    padX: 14
                    padY: 14

                    Column {
                        width: parent.width
                        spacing: 3

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: root.formattedClock(root.now)
                            font.family: Theme.fontFamily
                            font.pixelSize: 32
                            font.weight: Font.Bold
                            color: Theme.text
                        }

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: root.formattedDate(root.now)
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            color: Theme.accent
                        }
                    }
                }

                // Open-Meteo Local Weather Card
                Card {
                    width: parent.width
                    padX: 13
                    padY: 11

                    Column {
                        width: parent.width
                        spacing: 10

                        Row {
                            width: parent.width
                            spacing: 8

                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "󰍎"
                                size: 13
                                color: Theme.accent
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 78
                                text: Prefs.weatherCity + (WeatherService.updatedAt ? (" · " + WeatherService.updatedAt) : "")
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                                color: Theme.subtext
                                elide: Text.ElideRight
                            }

                            Chip {
                                anchors.verticalCenter: parent.verticalCenter
                                icon: "󰑐"
                                chipHeight: 22
                                padX: 7
                                onClicked: WeatherService.refreshWeather()
                            }
                        }

                        Row {
                            width: parent.width
                            spacing: 12

                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                text: WeatherService.icon
                                size: 36
                                color: Theme.accent
                            }

                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 130
                                spacing: 2

                                Text {
                                    text: WeatherService.loaded ? WeatherService.formatTemp(WeatherService.tempC) : (WeatherService.errorMsg || (Prefs.weatherUnit === "f" ? "--°F" : "--°C"))
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 24
                                    font.weight: Font.Bold
                                    color: Theme.text
                                }

                                Text {
                                    text: WeatherService.condition
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    color: Theme.subtext
                                }
                            }

                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 2

                                Text {
                                    horizontalAlignment: Text.AlignRight
                                    text: WeatherService.loaded ? ("↑" + WeatherService.tempNum(WeatherService.todayHigh) + "° ↓" + WeatherService.tempNum(WeatherService.todayLow) + "°") : ""
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    color: Theme.text
                                }

                                Text {
                                    horizontalAlignment: Text.AlignRight
                                    text: WeatherService.loaded ? ("󰖎 " + WeatherService.humidity + "% · " + WeatherService.windKmh + "km/h") : ""
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                    color: Theme.subtext
                                }
                            }
                        }

                        // 3-day mini forecast
                        Row {
                            visible: WeatherService.forecast.length > 0
                            width: parent.width
                            spacing: 6

                            Repeater {
                                model: WeatherService.forecast

                                Rectangle {
                                    required property var modelData
                                    width: Math.floor((parent.width - 12) / 3)
                                    height: 54
                                    radius: Theme.radiusSm
                                    color: Theme.alpha(Theme.surfaceLow, 0.72)
                                    border.width: 1
                                    border.color: Theme.borderSoft

                                    Column {
                                        anchors.centerIn: parent
                                        spacing: 2

                                        Text {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: modelData.day
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 10
                                            font.weight: Font.DemiBold
                                            color: Theme.subtext
                                        }

                                        Row {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            spacing: 4

                                            Icon {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: modelData.icon
                                                size: 13
                                                color: Theme.accent
                                            }

                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: WeatherService.tempNum(modelData.high) + "°/" + WeatherService.tempNum(modelData.low) + "°"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 11
                                                color: Theme.text
                                            }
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
            x: tabActive ? 0 : 22
            opacity: tabActive ? 1.0 : 0.0
            scale: tabActive ? 1.0 : 0.97
            visible: opacity > 0.01
            enabled: tabActive
            width: parent.width
            height: parent.height
            padX: 12
            padY: 12

            Behavior on x { Anim { type: Anim.SpatialSpring } }
            Behavior on opacity { Anim { type: Anim.FastEffects } }
            Behavior on scale { Anim { type: Anim.PopIn } }

            Column {
                width: parent.width
                spacing: 10

                // Month Navigation Header
                Row {
                    width: parent.width
                    height: 30
                    spacing: 6

                    Chip {
                        icon: "󰅁"
                        chipHeight: 28
                        padX: 8
                        onClicked: root.shiftMonth(-1)
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 134
                        horizontalAlignment: Text.AlignHCenter
                        text: root.monthNames[root.viewMonth] + " " + root.viewYear
                        font.family: Theme.fontFamily
                        font.pixelSize: 14
                        font.weight: Font.Bold
                        color: Theme.text
                    }

                    Chip {
                        label: "Today"
                        fontSize: 11
                        chipHeight: 28
                        padX: 8
                        onClicked: root.jumpToday()
                    }

                    Chip {
                        icon: "󰅂"
                        chipHeight: 28
                        padX: 8
                        onClicked: root.shiftMonth(1)
                    }
                }

                // Weekday Labels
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

                // 6x7 Day Cells
                Grid {
                    width: parent.width
                    columns: 7
                    rowSpacing: 4

                    Repeater {
                        model: root.calendarCells

                        Rectangle {
                            required property var modelData
                            width: Math.floor(parent.width / 7)
                            height: 44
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
        }
    }
}
