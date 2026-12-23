import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."
import "../ui"
import "../services"

// Floating desktop widgets layer (WlrLayer.Bottom) with click-through Region mask,
// proportional scaling for user-resized dimensions, and automatic hide in fullscreen.
// Widgets: Digital Clock, Analog Clock (Lucid-style), Weather, Media (with progress wave),
// Cava Spectrum, Calendar, System Monitor (CPU/RAM/Disk/GPU), and Quick Notes.
PanelWindow {
    id: root

    property var targetScreen: null
    property bool editMode: false

    readonly property bool anyWidgetEnabled: Prefs.widgetClock || Prefs.widgetAnalogClock
        || Prefs.widgetWeather || Prefs.widgetMedia || Prefs.widgetCava
        || Prefs.widgetCalendar || Prefs.widgetSystem || Prefs.widgetNotes

    readonly property bool showAny: (Prefs.widgetsEnabled || root.editMode)
        && !HyprService.activeFullscreen
        && root.anyWidgetEnabled

    screen: root.targetScreen
    visible: root.showAny
    color: "transparent"

    WlrLayershell.namespace: "arzon-qs-widgets"
    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.keyboardFocus: (notesCard.visible && notesInput.activeFocus) ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    // Keep hardware telemetry active while desktop System Monitor widget is visible
    readonly property bool sysVisible: root.visible && Prefs.widgetSystem
    onSysVisibleChanged: HardwareService.sysWidgetActive = root.sysVisible
    Component.onCompleted: HardwareService.sysWidgetActive = root.sysVisible
    Component.onDestruction: HardwareService.sysWidgetActive = false

    // Only accept pointer events over visible widget rectangles
    mask: Region {
        Region { x: clockCard.x;  y: clockCard.y;  width: clockCard.visible  ? clockCard.width  : 0; height: clockCard.visible  ? clockCard.height  : 0 }
        Region { x: analogCard.x; y: analogCard.y; width: analogCard.visible ? analogCard.width : 0; height: analogCard.visible ? analogCard.height : 0 }
        Region { x: weatherCard.x; y: weatherCard.y; width: weatherCard.visible ? weatherCard.width : 0; height: weatherCard.visible ? weatherCard.height : 0 }
        Region { x: mediaCard.x;  y: mediaCard.y;  width: mediaCard.visible  ? mediaCard.width  : 0; height: mediaCard.visible  ? mediaCard.height  : 0 }
        Region { x: cavaCard.x;   y: cavaCard.y;   width: cavaCard.visible   ? cavaCard.width   : 0; height: cavaCard.visible   ? cavaCard.height   : 0 }
        Region { x: calCard.x;    y: calCard.y;    width: calCard.visible    ? calCard.width    : 0; height: calCard.visible    ? calCard.height    : 0 }
        Region { x: sysCard.x;    y: sysCard.y;    width: sysCard.visible    ? sysCard.width    : 0; height: sysCard.visible    ? sysCard.height    : 0 }
        Region { x: notesCard.x;  y: notesCard.y;  width: notesCard.visible  ? notesCard.width  : 0; height: notesCard.visible  ? notesCard.height  : 0 }
    }

    property date now: new Date()
    Timer {
        interval: 1000
        repeat: true
        running: root.visible && (Prefs.widgetClock || Prefs.widgetAnalogClock || Prefs.widgetCalendar)
        onTriggered: root.now = new Date()
    }

    function pad2(n) { return (n < 10 ? "0" : "") + n; }

    // 1) DIGITAL CLOCK WIDGET
    Rectangle {
        id: clockCard
        readonly property var g: Prefs.widgetGeom("clock")
        visible: Prefs.widgetClock
        x: g.x; y: g.y; width: g.w; height: g.h
        radius: Theme.radius + 2
        color: Theme.pillBg
        border.width: root.editMode ? 2 : 1
        border.color: root.editMode ? Theme.accent : Theme.pillBorder

        readonly property int timePx: Math.max(22, Math.min(72, Math.round(Math.min(width / 5.4, height * 0.42))))
        readonly property int datePx: Math.max(10, Math.min(20, Math.round(height * 0.13)))

        Column {
            anchors.centerIn: parent
            spacing: Math.max(2, Math.round(parent.height * 0.03))

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: {
                    const h24 = root.now.getHours();
                    const m = root.pad2(root.now.getMinutes());
                    if (Prefs.clock24h)
                        return root.pad2(h24) + ":" + m;
                    const h12 = h24 % 12 === 0 ? 12 : h24 % 12;
                    return root.pad2(h12) + ":" + m + (h24 >= 12 ? " PM" : " AM");
                }
                font.family: Theme.fontFamily
                font.pixelSize: clockCard.timePx
                font.weight: Font.Bold
                color: Theme.text
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: {
                    const days = ["Dom", "Seg", "Ter", "Qua", "Qui", "Sex", "Sáb"];
                    const months = ["Jan", "Fev", "Mar", "Abr", "Mai", "Jun", "Jul", "Ago", "Set", "Out", "Nov", "Dez"];
                    return days[root.now.getDay()] + ", " + root.now.getDate() + " " + months[root.now.getMonth()];
                }
                font.family: Theme.fontFamily
                font.pixelSize: clockCard.datePx
                font.weight: Font.DemiBold
                color: Theme.accent
            }
        }
    }

    // 2) ANALOG CLOCK WIDGET (Lucid-inspired rounded square dial with fluid hands)
    Rectangle {
        id: analogCard
        readonly property var g: Prefs.widgetGeom("analogClock")
        visible: Prefs.widgetAnalogClock
        x: g.x; y: g.y; width: g.w; height: g.h
        radius: Theme.radius + 6
        color: Theme.pillBg
        border.width: root.editMode ? 2 : 1
        border.color: root.editMode ? Theme.accent : Theme.pillBorder

        readonly property int dialSize: Math.max(88, Math.round(Math.min(width, height) - 24))
        readonly property real hourDeg: (root.now.getHours() % 12) * 30 + root.now.getMinutes() * 0.5
        readonly property real minuteDeg: root.now.getMinutes() * 6 + root.now.getSeconds() * 0.1
        readonly property real secondDeg: root.now.getSeconds() * 6

        Rectangle {
            id: analogDial
            anchors.centerIn: parent
            width: analogCard.dialSize
            height: analogCard.dialSize
            radius: Math.round(width / 2)
            color: Theme.alpha(Theme.primaryContainer, 0.36)
            border.width: 1
            border.color: Theme.alpha(Theme.accent, 0.30)

            // 12 hour markers (accented quarters)
            Repeater {
                model: 12

                Rectangle {
                    required property int index
                    readonly property bool quarter: index % 3 === 0
                    readonly property real r: analogDial.width * 0.39
                    readonly property real a: index * Math.PI / 6
                    readonly property int dotSz: Math.max(3, Math.round(analogDial.width * (quarter ? 0.042 : 0.024)))

                    width: dotSz
                    height: dotSz
                    radius: Math.round(dotSz / 2)
                    x: Math.round(analogDial.width / 2 + r * Math.sin(a) - dotSz / 2)
                    y: Math.round(analogDial.height / 2 - r * Math.cos(a) - dotSz / 2)
                    color: quarter ? Theme.accent : Theme.alpha(Theme.text, 0.45)
                }
            }

            // Hour hand
            Item {
                anchors.fill: parent
                rotation: analogCard.hourDeg
                Behavior on rotation { RotationAnimation { duration: 240; direction: RotationAnimation.Shortest; easing.type: Easing.OutCubic } }

                Rectangle {
                    readonly property int thick: Math.max(4, Math.round(analogDial.width * 0.055))
                    readonly property int len: Math.round(analogDial.width * 0.25)
                    width: thick
                    height: len
                    radius: Math.round(thick / 2)
                    x: Math.round((parent.width - thick) / 2)
                    y: Math.round(parent.height / 2 - len + thick / 2)
                    color: Theme.text
                }
            }

            // Minute hand
            Item {
                anchors.fill: parent
                rotation: analogCard.minuteDeg
                Behavior on rotation { RotationAnimation { duration: 240; direction: RotationAnimation.Shortest; easing.type: Easing.OutCubic } }

                Rectangle {
                    readonly property int thick: Math.max(3, Math.round(analogDial.width * 0.038))
                    readonly property int len: Math.round(analogDial.width * 0.36)
                    width: thick
                    height: len
                    radius: Math.round(thick / 2)
                    x: Math.round((parent.width - thick) / 2)
                    y: Math.round(parent.height / 2 - len + thick / 2)
                    color: Theme.accent
                }
            }

            // Fluid second hand (Lucid overshoot tick)
            Item {
                anchors.fill: parent
                rotation: analogCard.secondDeg
                Behavior on rotation {
                    RotationAnimation {
                        duration: 260
                        direction: RotationAnimation.Clockwise
                        easing.type: Easing.OutBack
                        easing.overshoot: 2.0
                    }
                }

                Rectangle {
                    readonly property int thick: Math.max(2, Math.round(analogDial.width * 0.015))
                    readonly property int len: Math.round(analogDial.width * 0.42)
                    width: thick
                    height: len
                    radius: Math.round(thick / 2)
                    x: Math.round((parent.width - thick) / 2)
                    y: Math.round(parent.height / 2 - len * 0.82)
                    color: Theme.tertiary
                }
            }

            // Center pivot cap
            Rectangle {
                anchors.centerIn: parent
                readonly property int capSz: Math.max(8, Math.round(analogDial.width * 0.075))
                width: capSz
                height: capSz
                radius: Math.round(capSz / 2)
                color: Theme.tertiary
                border.width: 2
                border.color: Theme.surfaceContainer
            }
        }
    }

    // 3) WEATHER WIDGET
    Rectangle {
        id: weatherCard
        readonly property var g: Prefs.widgetGeom("weather")
        visible: Prefs.widgetWeather
        x: g.x; y: g.y; width: g.w; height: g.h
        radius: Theme.radius + 2
        color: Theme.pillBg
        border.width: root.editMode ? 2 : 1
        border.color: root.editMode ? Theme.accent : Theme.pillBorder

        readonly property int tempPx: Math.max(20, Math.min(44, Math.round(Math.min(width * 0.11, height * 0.21))))
        readonly property int iconPx: Math.max(26, Math.min(54, Math.round(Math.min(width * 0.14, height * 0.28))))
        readonly property int subPx: Math.max(10, Math.min(15, Math.round(height * 0.085)))

        Column {
            anchors.fill: parent
            anchors.margins: Math.max(10, Math.round(Math.min(parent.width, parent.height) * 0.09))
            spacing: Math.max(4, Math.round(parent.height * 0.05))

            Row {
                width: parent.width
                spacing: 6

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "󰍎"
                    size: Math.max(12, weatherCard.subPx + 1)
                    color: Theme.accent
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 22
                    text: Prefs.weatherCity
                    font.family: Theme.fontFamily
                    font.pixelSize: weatherCard.subPx
                    font.weight: Font.DemiBold
                    color: Theme.subtext
                    elide: Text.ElideRight
                }
            }

            Row {
                width: parent.width
                spacing: 12

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    text: WeatherService.icon
                    size: weatherCard.iconPx
                    color: Theme.accent
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - weatherCard.iconPx - 14
                    spacing: 2

                    Text {
                        text: WeatherService.loaded ? (WeatherService.tempC + "°C") : "--°C"
                        font.family: Theme.fontFamily
                        font.pixelSize: weatherCard.tempPx
                        font.weight: Font.Bold
                        color: Theme.text
                    }

                    Text {
                        width: parent.width
                        text: WeatherService.condition
                        font.family: Theme.fontFamily
                        font.pixelSize: weatherCard.subPx
                        color: Theme.secondary
                        elide: Text.ElideRight
                    }
                }
            }

            Text {
                visible: WeatherService.loaded
                width: parent.width
                text: "↑" + WeatherService.todayHigh + "°  ↓" + WeatherService.todayLow + "°  ·  󰖎 " + WeatherService.humidity + "%"
                font.family: Theme.fontFamily
                font.pixelSize: weatherCard.subPx
                color: Theme.subtext
                elide: Text.ElideRight
            }
        }
    }

    // 4) MEDIA WIDGET (Larger proportional cover + Lucid-style live progress/wave bar)
    Rectangle {
        id: mediaCard
        readonly property var g: Prefs.widgetGeom("media")
        visible: Prefs.widgetMedia
        x: g.x; y: g.y; width: g.w; height: g.h
        radius: Theme.radius + 2
        color: Theme.pillBg
        border.width: root.editMode ? 2 : 1
        border.color: root.editMode ? Theme.accent : Theme.pillBorder

        readonly property int artSz: Math.max(54, Math.min(120, Math.round(Math.min(height - 48, width * 0.30))))
        readonly property int titlePx: Math.max(12, Math.min(18, Math.round(height * 0.10)))
        readonly property int subPx: Math.max(10, Math.min(14, Math.round(height * 0.08)))
        readonly property real mediaFrac: (MediaService.hasPlayer && MediaService.duration > 0)
            ? Math.max(0, Math.min(1, MediaService.position / MediaService.duration)) : 0

        Column {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 8

            Row {
                width: parent.width
                height: mediaCard.artSz
                spacing: 12

                RoundedArt {
                    anchors.verticalCenter: parent.verticalCenter
                    width: mediaCard.artSz
                    height: mediaCard.artSz
                    radius: Math.max(8, Math.round(mediaCard.artSz * 0.16))
                    source: MediaService.art
                    iconSize: Math.max(20, Math.round(mediaCard.artSz * 0.34))
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - mediaCard.artSz - 12
                    spacing: 3

                    Text {
                        width: parent.width
                        text: MediaService.hasPlayer ? MediaService.title : "My Music"
                        font.family: Theme.fontFamily
                        font.pixelSize: mediaCard.titlePx
                        font.weight: Font.Bold
                        color: Theme.text
                        elide: Text.ElideRight
                    }

                    Text {
                        width: parent.width
                        text: MediaService.artist || MediaService.playerLabel
                        font.family: Theme.fontFamily
                        font.pixelSize: mediaCard.subPx
                        color: Theme.subtext
                        elide: Text.ElideRight
                    }

                    Row {
                        topPadding: 4
                        spacing: 6

                        Chip {
                            icon: "󰒮"
                            chipHeight: 26
                            padX: 7
                            onClicked: MediaService.prev()
                        }

                        Chip {
                            icon: MediaService.playing ? "󰏤" : "󰐊"
                            active: MediaService.playing
                            chipHeight: 26
                            padX: 9
                            onClicked: MediaService.playPause()
                        }

                        Chip {
                            icon: "󰒭"
                            chipHeight: 26
                            padX: 7
                            onClicked: MediaService.next()
                        }
                    }
                }
            }

            // Lucid-style progress/wave bar synced to MediaService.position & duration
            Item {
                width: parent.width
                height: 14

                Text {
                    id: wPosTxt
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    width: 30
                    text: MediaService.hasPlayer && MediaService.duration > 0 ? MediaService.posStr : "0:00"
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                    color: Theme.subtext
                }

                Text {
                    id: wDurTxt
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: 30
                    horizontalAlignment: Text.AlignRight
                    text: MediaService.hasPlayer && MediaService.duration > 0 ? MediaService.durStr : "--:--"
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                    color: Theme.subtext
                }

                Canvas {
                    id: widgetWave
                    anchors.left: wPosTxt.right
                    anchors.leftMargin: 6
                    anchors.right: wDurTxt.left
                    anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    height: 12

                    property real frac: mediaCard.mediaFrac
                    property real amp: (MediaService.hasPlayer && MediaService.playing && MediaService.duration > 0) ? 2.0 : 0.0
                    property real phase: 0

                    Behavior on frac { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
                    Behavior on amp { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }

                    onFracChanged: requestPaint()
                    onAmpChanged: requestPaint()
                    onPhaseChanged: requestPaint()
                    onWidthChanged: requestPaint()

                    Timer {
                        interval: 55
                        repeat: true
                        running: mediaCard.visible && root.visible && MediaService.hasPlayer && MediaService.playing && MediaService.duration > 0
                        onTriggered: widgetWave.phase = (widgetWave.phase + 0.24) % (Math.PI * 2)
                    }

                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.reset();
                        const w = width;
                        const h = height;
                        if (w <= 2 || h <= 2) return;
                        const mid = h / 2;
                        const thick = 3;
                        const split = Math.max(0, Math.min(w, frac * w));
                        const trackStart = split > 1 ? Math.min(w, split + 5) : 0;

                        if (w - trackStart > 2) {
                            ctx.beginPath();
                            ctx.strokeStyle = Theme.bgTrack;
                            ctx.lineWidth = thick;
                            ctx.lineCap = "round";
                            ctx.moveTo(trackStart + thick / 2, mid);
                            ctx.lineTo(w - thick / 2, mid);
                            ctx.stroke();
                        }

                        if (split > 1.5) {
                            ctx.beginPath();
                            ctx.strokeStyle = Theme.accent;
                            ctx.lineWidth = thick;
                            ctx.lineCap = "round";
                            ctx.lineJoin = "round";
                            const x0 = thick / 2;
                            const xEnd = Math.max(x0, split - thick / 2);
                            if (amp > 0.08 && xEnd - x0 > 4) {
                                const k = (Math.PI * 2) / 20;
                                ctx.moveTo(x0, mid + amp * Math.sin(x0 * k - phase));
                                for (let x = x0 + 2; x < xEnd; x += 2)
                                    ctx.lineTo(x, mid + amp * Math.sin(x * k - phase));
                                ctx.lineTo(xEnd, mid + amp * Math.sin(xEnd * k - phase));
                            } else {
                                ctx.moveTo(x0, mid);
                                ctx.lineTo(xEnd, mid);
                            }
                            ctx.stroke();
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        enabled: MediaService.canSeek && MediaService.duration > 0
                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: (mouse) => {
                            if (MediaService.duration > 0 && parent.width > 0)
                                MediaService.seek(Math.round(Math.max(0, Math.min(1, mouse.x / parent.width)) * MediaService.duration));
                        }
                    }
                }
            }
        }
    }

    // 5) CAVA VISUALIZER WIDGET
    Rectangle {
        id: cavaCard
        readonly property var g: Prefs.widgetGeom("cava")
        visible: Prefs.widgetCava && Prefs.cavaEnabled
        x: g.x; y: g.y; width: g.w; height: g.h
        radius: Theme.radius + 2
        color: Theme.pillBg
        border.width: root.editMode ? 2 : 1
        border.color: root.editMode ? Theme.accent : Theme.pillBorder

        Column {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 6

            Row {
                width: parent.width
                spacing: 6

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "󰐰"
                    size: 13
                    color: Theme.tertiary
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: CavaService.active ? "Audio Spectrum" : "Spectrum · Idle"
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    color: Theme.subtext
                }
            }

            CavaBars {
                width: parent.width
                height: Math.max(24, parent.height - 24)
                demandId: "desktop-cava-" + (root.targetScreen ? root.targetScreen.name : "main")
                barCount: Prefs.cavaBars
                activeDemand: cavaCard.visible && root.visible
            }
        }
    }

    // 6) MINI CALENDAR WIDGET
    Rectangle {
        id: calCard
        readonly property var g: Prefs.widgetGeom("calendar")
        visible: Prefs.widgetCalendar
        x: g.x; y: g.y; width: g.w; height: g.h
        radius: Theme.radius + 2
        color: Theme.pillBg
        border.width: root.editMode ? 2 : 1
        border.color: root.editMode ? Theme.accent : Theme.pillBorder

        readonly property int cellH: Math.max(20, Math.floor((height - 62) / 6))
        readonly property int dayPx: Math.max(10, Math.min(15, Math.round(cellH * 0.48)))
        readonly property var monthNames: ["Janeiro", "Fevereiro", "Março", "Abril", "Maio", "Junho", "Julho", "Agosto", "Setembro", "Outubro", "Novembro", "Dezembro"]
        readonly property var daysModel: {
            const y = root.now.getFullYear();
            const m = root.now.getMonth();
            const today = root.now.getDate();
            const first = new Date(y, m, 1).getDay();
            const total = new Date(y, m + 1, 0).getDate();
            const arr = [];
            for (let i = 0; i < first; i++) arr.push({ d: "", today: false });
            for (let d = 1; d <= total; d++) arr.push({ d: String(d), today: d === today });
            return arr;
        }

        Column {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 6

            Text {
                text: calCard.monthNames[root.now.getMonth()] + " " + root.now.getFullYear()
                font.family: Theme.fontFamily
                font.pixelSize: Math.max(12, calCard.dayPx + 2)
                font.weight: Font.Bold
                color: Theme.accent
            }

            Grid {
                width: parent.width
                columns: 7
                rowSpacing: 2

                Repeater {
                    model: ["D", "S", "T", "Q", "Q", "S", "S"]
                    Text {
                        required property string modelData
                        width: Math.floor(parent.width / 7)
                        horizontalAlignment: Text.AlignHCenter
                        text: modelData
                        font.family: Theme.fontFamily
                        font.pixelSize: Math.max(9, calCard.dayPx - 1)
                        font.weight: Font.Bold
                        color: Theme.secondary
                    }
                }

                Repeater {
                    model: calCard.daysModel
                    Rectangle {
                        required property var modelData
                        width: Math.floor(parent.width / 7)
                        height: calCard.cellH
                        radius: 6
                        color: modelData.today ? Theme.accent : "transparent"

                        Text {
                            anchors.centerIn: parent
                            text: modelData.d
                            font.family: Theme.fontFamily
                            font.pixelSize: calCard.dayPx
                            font.weight: modelData.today ? Font.Bold : Font.Normal
                            color: modelData.today ? Theme.fgAccent : Theme.text
                        }
                    }
                }
            }
        }
    }

    // 7) SYSTEM MONITOR WIDGET (CPU, RAM, Disk, GPU live rings via HardwareService)
    Rectangle {
        id: sysCard
        readonly property var g: Prefs.widgetGeom("system")
        visible: Prefs.widgetSystem
        x: g.x; y: g.y; width: g.w; height: g.h
        radius: Theme.radius + 2
        color: Theme.pillBg
        border.width: root.editMode ? 2 : 1
        border.color: root.editMode ? Theme.accent : Theme.pillBorder

        readonly property int ringSz: Math.max(38, Math.min(82, Math.round(Math.min((width - 52) / 4, height - 56))))
        readonly property int gaugeGap: Math.max(6, Math.round((width - 24 - ringSz * 4) / 5))

        Column {
            anchors.fill: parent
            anchors.margins: 10
            spacing: 6

            Row {
                width: parent.width
                spacing: 6

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "󰍛"
                    size: 13
                    color: Theme.accent
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "System Monitor"
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    color: Theme.subtext
                }
            }

            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: sysCard.gaugeGap

                CircularGauge {
                    percent: HardwareService.cpuPct
                    valueText: HardwareService.cpuPct + "%"
                    label: "CPU"
                    detail: HardwareService.cpuTemp > 0 ? (HardwareService.cpuTemp + "°C") : ""
                    icon: "󰍛"
                    ringColor: HardwareService.cpuTemp >= 80 ? Theme.error : Theme.accent
                    ringSize: sysCard.ringSz
                }

                CircularGauge {
                    percent: HardwareService.ramPct
                    valueText: HardwareService.ramPct + "%"
                    label: "RAM"
                    detail: HardwareService.ramLabel ? HardwareService.ramLabel.split("/")[0].trim() : ""
                    icon: "󰘚"
                    ringColor: Theme.secondary
                    ringSize: sysCard.ringSz
                }

                CircularGauge {
                    percent: HardwareService.diskPct
                    valueText: HardwareService.diskPct + "%"
                    label: "Disk"
                    detail: "Root"
                    icon: "󰋊"
                    ringColor: Theme.tertiary
                    ringSize: sysCard.ringSz
                }

                CircularGauge {
                    percent: HardwareService.gpuUtil
                    valueText: HardwareService.gpuUtil + "%"
                    label: "GPU"
                    detail: HardwareService.gpuTemp > 0 ? (HardwareService.gpuTemp + "°C") : ""
                    icon: "󰢮"
                    ringColor: HardwareService.gpuTemp >= 82 ? Theme.error : Theme.success
                    ringSize: sysCard.ringSz
                }
            }
        }
    }

    // 8) QUICK NOTES WIDGET (Editable persistent desktop scratchpad)
    Rectangle {
        id: notesCard
        readonly property var g: Prefs.widgetGeom("notes")
        visible: Prefs.widgetNotes
        x: g.x; y: g.y; width: g.w; height: g.h
        radius: Theme.radius + 2
        color: Theme.pillBg
        border.width: root.editMode ? 2 : (notesInput.activeFocus ? 2 : 1)
        border.color: root.editMode ? Theme.accent : (notesInput.activeFocus ? Theme.accentBorder : Theme.pillBorder)

        Column {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 8

            Item {
                width: parent.width
                height: 22

                Row {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6

                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "󰠮"
                        size: 13
                        color: Theme.accent
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Quick Notes"
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        color: Theme.text
                    }
                }

                Chip {
                    visible: notesInput.text !== ""
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "󰎟"
                    chipHeight: 20
                    padX: 6
                    onClicked: {
                        notesInput.text = "";
                        Prefs.set("widgetNotesText", "");
                    }
                }
            }

            Flickable {
                width: parent.width
                height: Math.max(40, parent.height - 30)
                contentWidth: width
                contentHeight: Math.max(height, notesInput.contentHeight + 8)
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                TextEdit {
                    id: notesInput
                    width: parent.width
                    height: Math.max(parent.height, contentHeight)
                    wrapMode: TextEdit.Wrap
                    font.family: Theme.fontFamily
                    font.pixelSize: Math.max(11, Math.min(16, Math.round(notesCard.height * 0.065)))
                    color: Theme.text
                    selectionColor: Theme.accent
                    selectedTextColor: Theme.fgAccent
                    selectByMouse: true
                    text: Prefs.widgetNotesText
                    onTextChanged: {
                        if (text !== Prefs.widgetNotesText)
                            Prefs.set("widgetNotesText", text);
                    }

                    Text {
                        visible: notesInput.text === ""
                        text: "Escreva uma anotação rápida..."
                        font.family: Theme.fontFamily
                        font.pixelSize: notesInput.font.pixelSize
                        color: Theme.subtext
                    }
                }
            }
        }
    }
}
