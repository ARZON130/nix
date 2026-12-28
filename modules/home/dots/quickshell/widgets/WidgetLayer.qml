import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import ".."
import "../ui"
import "../services"

// Floating desktop widgets layer (WlrLayer.Bottom) with click-through Region mask,
// proportional scaling for user-resized dimensions, and automatic hide in fullscreen.
// Widgets: Digital Clock, Analog Clock (Lucid-style), Clock Rings, Accent Shape, Media (with progress wave),
// Cava Spectrum, Calendar, System Monitor (CPU/RAM/Disk/GPU), and Quick Notes.
PanelWindow {
    id: root

    property var targetScreen: null
    property bool editMode: false

    readonly property string screenName: root.targetScreen ? String(root.targetScreen.name || "") : ""
    readonly property bool underFullscreen: HyprService.fullscreenOnScreen(root.screenName)

    readonly property bool anyWidgetEnabled: Prefs.widgetClock || Prefs.widgetAnalogClock
        || Prefs.widgetClockRings || Prefs.widgetShape
        || Prefs.widgetMedia || Prefs.widgetCava
        || Prefs.widgetCalendar || Prefs.widgetSystem || Prefs.widgetNotes

    readonly property bool showAny: (Prefs.widgetsEnabled || root.editMode)
        && !root.underFullscreen
        && !HyprService.hyprspaceOpen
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

    // Keep hardware telemetry active while desktop System Monitor widget is visible (paused in fullscreen / Game Mode)
    readonly property bool sysVisible: root.visible && Prefs.widgetSystem && !(Prefs.autoPauseFullscreen && HyprService.activeFullscreen) && !HardwareService.gameMode
    readonly property string clockOwnerId: "widget-layer-" + (root.targetScreen ? root.targetScreen.name : "primary")
    readonly property bool needsSeconds: root.visible
        && (Prefs.widgetAnalogClock || Prefs.widgetClockRings)
        && !(Prefs.autoPauseFullscreen && HyprService.activeFullscreen)
        && !HardwareService.gameMode

    onSysVisibleChanged: HardwareService.setSysWidgetActive(root.clockOwnerId, root.sysVisible)
    onNeedsSecondsChanged: ClockService.setSecondPrecision(root.clockOwnerId, root.needsSeconds)
    Component.onCompleted: {
        HardwareService.setSysWidgetActive(root.clockOwnerId, root.sysVisible);
        ClockService.setSecondPrecision(root.clockOwnerId, root.needsSeconds);
    }
    Component.onDestruction: {
        HardwareService.setSysWidgetActive(root.clockOwnerId, false);
        ClockService.setSecondPrecision(root.clockOwnerId, false);
    }

    // Only accept pointer events over visible widget rectangles
    mask: Region {
        Region { x: clockCard.x;      y: clockCard.y;      width: clockCard.visible      ? clockCard.width      : 0; height: clockCard.visible      ? clockCard.height      : 0 }
        Region { x: analogCard.x;     y: analogCard.y;     width: analogCard.visible     ? analogCard.width     : 0; height: analogCard.visible     ? analogCard.height     : 0 }
        Region { x: clockRingsCard.x; y: clockRingsCard.y; width: clockRingsCard.visible ? clockRingsCard.width : 0; height: clockRingsCard.visible ? clockRingsCard.height : 0 }
        Region { x: shapeCard.x;      y: shapeCard.y;      width: shapeCard.visible      ? shapeCard.width      : 0; height: shapeCard.visible      ? shapeCard.height      : 0 }
        Region { x: mediaCard.x;      y: mediaCard.y;      width: mediaCard.visible      ? mediaCard.width      : 0; height: mediaCard.visible      ? mediaCard.height      : 0 }
        Region { x: cavaCard.x;       y: cavaCard.y;       width: cavaCard.visible       ? cavaCard.width       : 0; height: cavaCard.visible       ? cavaCard.height       : 0 }
        Region { x: calCard.x;        y: calCard.y;        width: calCard.visible        ? calCard.width        : 0; height: calCard.visible        ? calCard.height        : 0 }
        Region { x: sysCard.x;        y: sysCard.y;        width: sysCard.visible        ? sysCard.width        : 0; height: sysCard.visible        ? sysCard.height        : 0 }
        Region { x: notesCard.x;      y: notesCard.y;      width: notesCard.visible      ? notesCard.width      : 0; height: notesCard.visible      ? notesCard.height      : 0 }
    }

    readonly property date now: ClockService.date
    readonly property date secNow: ClockService.secondDate

    function pad2(n) { return (n < 10 ? "0" : "") + n; }

    // Reusable glass card with smooth reset transitions & instant 1:1 tracking during live edit drag/resize
    component WidgetBox: Rectangle {
        property string widgetId: ""
        readonly property var g: Prefs.widgetGeom(widgetId)
        x: g.x
        y: g.y
        width: g.w
        height: g.h
        radius: Theme.radius + 2
        color: Theme.pillBg
        border.width: root.editMode ? 2 : 1
        border.color: root.editMode ? Theme.accent : Theme.pillBorder
        clip: true

        Behavior on x { enabled: !Prefs.widgetInteracting; NumberAnimation { duration: Theme.animEnter; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveEnter } }
        Behavior on y { enabled: !Prefs.widgetInteracting; NumberAnimation { duration: Theme.animEnter; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveEnter } }
        Behavior on width { enabled: !Prefs.widgetInteracting; NumberAnimation { duration: Theme.animEnter; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveEnter } }
        Behavior on height { enabled: !Prefs.widgetInteracting; NumberAnimation { duration: Theme.animEnter; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveEnter } }
    }

    // 1) DIGITAL CLOCK WIDGET
    WidgetBox {
        id: clockCard
        widgetId: "clock"
        visible: Prefs.widgetClock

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
                    const days = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
                    const months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
                    return days[root.now.getDay()] + ", " + months[root.now.getMonth()] + " " + root.now.getDate();
                }
                font.family: Theme.fontFamily
                font.pixelSize: clockCard.datePx
                font.weight: Font.DemiBold
                color: Theme.accent
            }
        }
    }

    // 2) ANALOG CLOCK WIDGET (Lucid-inspired rounded square dial with fluid hands)
    WidgetBox {
        id: analogCard
        widgetId: "analogClock"
        visible: Prefs.widgetAnalogClock
        radius: Theme.radius + 6

        readonly property int dialSize: Math.max(88, Math.round(Math.min(width, height) - 24))
        readonly property real hourDeg: (root.secNow.getHours() % 12) * 30 + root.secNow.getMinutes() * 0.5
        readonly property real minuteDeg: root.secNow.getMinutes() * 6 + root.secNow.getSeconds() * 0.1
        readonly property real secondDeg: root.secNow.getSeconds() * 6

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

    // 2B) CLOCK RINGS WIDGET (3 concentric Material 3 arcs: hour, minute, second + center HH:MM)
    WidgetBox {
        id: clockRingsCard
        widgetId: "clockRings"
        visible: Prefs.widgetClockRings
        radius: Theme.radius + 6

        readonly property int dia: Math.max(96, Math.round(Math.min(width, height) - 20))
        readonly property int timePx: Math.max(16, Math.min(40, Math.round(dia * 0.16)))
        readonly property int ampmPx: Math.max(9, Math.min(14, Math.round(dia * 0.07)))

        Canvas {
            id: ringsCanvas
            anchors.centerIn: parent
            width: clockRingsCard.dia
            height: clockRingsCard.dia
            renderStrategy: Canvas.Cooperative

            readonly property int curHour: root.secNow.getHours()
            readonly property int curMin: root.secNow.getMinutes()
            readonly property int curSec: root.secNow.getSeconds()

            function triggerPaint() {
                if (clockRingsCard.visible && root.visible && width > 8 && height > 8)
                    requestPaint();
            }

            onCurHourChanged: triggerPaint()
            onCurMinChanged: triggerPaint()
            onCurSecChanged: triggerPaint()
            onWidthChanged: triggerPaint()
            onVisibleChanged: triggerPaint()

            Connections {
                target: Theme
                function onRecoloured() { ringsCanvas.triggerPaint(); }
            }

            onPaint: {
                const ctx = getContext("2d");
                const w = width;
                ctx.reset();
                if (w <= 8)
                    return;
                const cx = w / 2;
                const cy = w / 2;
                const lineW = Math.max(3, Math.round(w * 0.052));
                const gap = lineW * 1.7;
                const r0 = w / 2 - lineW * 0.7 - 2;
                const radii = [r0 - 2 * gap, r0 - gap, r0];
                const fr = [
                    ((ringsCanvas.curHour % 12) + ringsCanvas.curMin / 60.0) / 12.0,
                    (ringsCanvas.curMin + ringsCanvas.curSec / 60.0) / 60.0,
                    ringsCanvas.curSec / 60.0
                ];
                const colors = [Theme.secondary, Theme.primary, Theme.tertiary];
                const trackCol = Theme.alpha(Theme.text, 0.12);

                for (let i = 0; i < 3; i++) {
                    if (radii[i] <= 4)
                        continue;
                    ctx.beginPath();
                    ctx.lineWidth = lineW;
                    ctx.lineCap = "butt";
                    ctx.strokeStyle = trackCol;
                    ctx.arc(cx, cy, radii[i], 0, Math.PI * 2, false);
                    ctx.stroke();

                    if (fr[i] > 0.001) {
                        ctx.beginPath();
                        ctx.lineWidth = lineW;
                        ctx.lineCap = "round";
                        ctx.strokeStyle = colors[i];
                        ctx.arc(cx, cy, radii[i], -Math.PI / 2, -Math.PI / 2 + fr[i] * Math.PI * 2, false);
                        ctx.stroke();
                    }
                }
            }
        }

        Column {
            anchors.centerIn: parent
            spacing: 0

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: {
                    const h24 = root.secNow.getHours();
                    const m = root.pad2(root.secNow.getMinutes());
                    if (Prefs.clock24h)
                        return root.pad2(h24) + ":" + m;
                    const h12 = h24 % 12 === 0 ? 12 : h24 % 12;
                    return root.pad2(h12) + ":" + m;
                }
                font.family: Theme.fontFamily
                font.pixelSize: clockRingsCard.timePx
                font.weight: Font.Bold
                color: Theme.text
            }

            Text {
                visible: !Prefs.clock24h
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.secNow.getHours() >= 12 ? "PM" : "AM"
                font.family: Theme.fontFamily
                font.pixelSize: clockRingsCard.ampmPx
                font.weight: Font.DemiBold
                color: Theme.subtext
            }
        }
    }

    // 2C) ACCENT SHAPE WIDGET (Minimalist decorative geometric mark: ring | dot | diamond | square)
    WidgetBox {
        id: shapeCard
        widgetId: "shape"
        visible: Prefs.widgetShape
        color: root.editMode ? Theme.alpha(Theme.pillBg, 0.52) : "transparent"
        border.width: root.editMode ? 2 : 0
        border.color: root.editMode ? Theme.accent : "transparent"
        clip: false

        readonly property string kind: Prefs.widgetShapeKind || "ring"
        readonly property int dim: Math.max(56, Math.round(Math.min(width, height) - 20))
        readonly property int outerStroke: Math.max(4, Math.round(dim * 0.065))
        readonly property int innerStroke: Math.max(3, Math.round(dim * 0.045))

        // Concentric Accent Rings (default "ring" form)
        Item {
            visible: shapeCard.kind === "ring"
            anchors.centerIn: parent
            width: shapeCard.dim
            height: shapeCard.dim

            Rectangle {
                anchors.fill: parent
                radius: Math.round(width / 2)
                color: Theme.alpha(Theme.primaryContainer, 0.24)
                border.width: shapeCard.outerStroke
                border.color: Theme.accent
            }

            Rectangle {
                anchors.centerIn: parent
                width: Math.max(24, Math.round(shapeCard.dim * 0.66))
                height: width
                radius: Math.round(width / 2)
                color: "transparent"
                border.width: shapeCard.innerStroke
                border.color: Theme.alpha(Theme.tertiary, 0.88)
            }

            Rectangle {
                anchors.centerIn: parent
                width: Math.max(10, Math.round(shapeCard.dim * 0.18))
                height: width
                radius: Math.round(width / 2)
                color: Theme.accent
            }
        }

        // Solid Accent Dot
        Item {
            visible: shapeCard.kind === "dot"
            anchors.centerIn: parent
            width: shapeCard.dim
            height: shapeCard.dim

            Rectangle {
                anchors.fill: parent
                radius: Math.round(width / 2)
                color: Theme.alpha(Theme.accent, 0.22)
                border.width: 2
                border.color: Theme.alpha(Theme.accent, 0.55)
            }

            Rectangle {
                anchors.centerIn: parent
                width: Math.max(28, Math.round(shapeCard.dim * 0.72))
                height: width
                radius: Math.round(width / 2)
                color: Theme.alpha(Theme.accent, 0.90)
            }
        }

        // Rotated Diamond
        Item {
            visible: shapeCard.kind === "diamond"
            anchors.centerIn: parent
            width: Math.max(36, Math.round(shapeCard.dim / 1.44))
            height: width
            rotation: 45

            Rectangle {
                anchors.fill: parent
                radius: Math.max(6, Math.round(width * 0.16))
                color: Theme.alpha(Theme.accent, 0.88)
                border.width: 2
                border.color: Theme.alpha(Theme.fgPrimaryContainer, 0.35)
            }

            Rectangle {
                anchors.centerIn: parent
                width: Math.max(16, Math.round(parent.width * 0.50))
                height: width
                radius: Math.max(4, Math.round(width * 0.16))
                color: "transparent"
                border.width: Math.max(2, Math.round(shapeCard.innerStroke * 0.8))
                border.color: Theme.fgAccent
            }
        }

        // Rounded Squircle
        Item {
            visible: shapeCard.kind === "square"
            anchors.centerIn: parent
            width: Math.max(40, Math.round(shapeCard.dim * 0.86))
            height: width

            Rectangle {
                anchors.fill: parent
                radius: Math.max(10, Math.round(width * 0.28))
                color: Theme.alpha(Theme.accent, 0.88)
                border.width: 2
                border.color: Theme.alpha(Theme.fgPrimaryContainer, 0.35)
            }

            Rectangle {
                anchors.centerIn: parent
                width: Math.max(18, Math.round(parent.width * 0.52))
                height: width
                radius: Math.max(6, Math.round(width * 0.28))
                color: "transparent"
                border.width: Math.max(2, Math.round(shapeCard.innerStroke * 0.8))
                border.color: Theme.fgAccent
            }
        }
    }

    // 3) MEDIA WIDGET (Responsive cover + controls + live progress/wave bar that never collapses on resize)
    WidgetBox {
        id: mediaCard
        widgetId: "media"
        visible: Prefs.widgetMedia

        readonly property int pad: Math.max(9, Math.min(14, Math.round(Math.min(width, height) * 0.07)))
        readonly property int innerW: Math.max(160, Math.round(width) - pad * 2)
        readonly property int innerH: Math.max(100, Math.round(height) - pad * 2)
        readonly property int waveRowH: 16
        readonly property int topRowH: Math.max(72, innerH - waveRowH - 6)
        readonly property int artSz: Math.max(50, Math.min(104, Math.min(topRowH, Math.round(innerW * 0.28))))
        readonly property int titlePx: Math.max(11, Math.min(17, Math.round(Math.min(width * 0.044, topRowH * 0.17))))
        readonly property int subPx: Math.max(10, Math.min(13, Math.round(Math.min(width * 0.036, topRowH * 0.135))))
        readonly property int btnH: topRowH >= 86 ? 26 : 22
        readonly property real mediaFrac: (MediaService.hasPlayer && MediaService.duration > 0)
            ? Math.max(0, Math.min(1, MediaService.position / MediaService.duration)) : 0

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: mediaCard.pad
            spacing: 6

            RowLayout {
                id: mediaTopRow
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 10

                RoundedArt {
                    id: mediaArtBox
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredWidth: mediaCard.artSz
                    Layout.preferredHeight: mediaCard.artSz
                    radius: Math.max(8, Math.round(mediaCard.artSz * 0.16))
                    source: MediaService.art
                    iconSize: Math.max(18, Math.round(mediaCard.artSz * 0.34))
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 2

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: MediaService.hasPlayer ? MediaService.title : "My Music"
                        font.family: Theme.fontFamily
                        font.pixelSize: mediaCard.titlePx
                        font.weight: Font.Bold
                        color: Theme.text
                        elide: Text.ElideRight
                        maximumLineCount: 1
                    }

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: MediaService.artist || MediaService.playerLabel
                        font.family: Theme.fontFamily
                        font.pixelSize: mediaCard.subPx
                        color: Theme.subtext
                        elide: Text.ElideRight
                        maximumLineCount: 1
                    }

                    Row {
                        Layout.topMargin: mediaCard.topRowH >= 86 ? 3 : 1
                        spacing: 5

                        Chip {
                            icon: "󰒮"
                            chipHeight: mediaCard.btnH
                            padX: 7
                            onClicked: MediaService.prev()
                        }

                        Chip {
                            icon: MediaService.playing ? "󰏤" : "󰐊"
                            active: MediaService.playing
                            chipHeight: mediaCard.btnH
                            padX: 9
                            onClicked: MediaService.playPause()
                        }

                        Chip {
                            icon: "󰒭"
                            chipHeight: mediaCard.btnH
                            padX: 7
                            onClicked: MediaService.next()
                        }
                    }
                }
            }

            // Lucid-style progress/wave bar anchored safely at bottom
            Item {
                id: mediaWaveRow
                Layout.fillWidth: true
                Layout.preferredHeight: mediaCard.waveRowH

                Text {
                    id: wPosTxt
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    width: 32
                    text: widgetWave.isSeeking
                        ? MediaService.formatTime(Math.round(widgetWave.seekFrac * MediaService.duration))
                        : (MediaService.hasPlayer && MediaService.duration > 0 ? MediaService.posStr : "0:00")
                    font.family: Theme.fontMono
                    font.pixelSize: 10
                    font.weight: widgetWave.isSeeking ? Font.Bold : Font.Normal
                    color: widgetWave.isSeeking ? Theme.accent : Theme.subtext
                }

                Text {
                    id: wDurTxt
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: 32
                    horizontalAlignment: Text.AlignRight
                    text: MediaService.hasPlayer && MediaService.duration > 0 ? MediaService.durStr : "--:--"
                    font.family: Theme.fontMono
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

                    property bool isSeeking: false
                    property real seekFrac: 0
                    property real frac: isSeeking ? seekFrac : mediaCard.mediaFrac
                    property real amp: (!isSeeking && MediaService.hasPlayer && MediaService.playing && MediaService.duration > 0) ? 2.0 : 0.0
                    property real phase: 0

                    Behavior on frac { enabled: !widgetWave.isSeeking; NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
                    Behavior on amp { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }

                    function repaintWave() {
                        if (mediaCard.visible && root.visible && width > 2 && height > 2)
                            requestPaint();
                    }

                    onFracChanged: repaintWave()
                    onAmpChanged: repaintWave()
                    onPhaseChanged: repaintWave()
                    onWidthChanged: repaintWave()

                    Timer {
                        interval: 55
                        repeat: true
                        running: mediaCard.visible && root.visible && MediaService.hasPlayer && MediaService.playing && MediaService.duration > 0 && Theme.animScale > 0.001 && !HyprService.activeFullscreen && !HardwareService.gameMode && !HyprService.screenLocked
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
                        preventStealing: true
                        onPressed: (mouse) => {
                            if (parent.width <= 0)
                                return;
                            widgetWave.seekFrac = Math.max(0, Math.min(1, mouse.x / parent.width));
                            widgetWave.isSeeking = true;
                            MediaService.seeking = true;
                            widgetWave.repaintWave();
                        }
                        onPositionChanged: (mouse) => {
                            if (!widgetWave.isSeeking || parent.width <= 0)
                                return;
                            widgetWave.seekFrac = Math.max(0, Math.min(1, mouse.x / parent.width));
                            widgetWave.repaintWave();
                        }
                        onReleased: (mouse) => {
                            if (!widgetWave.isSeeking)
                                return;
                            if (parent.width > 0)
                                widgetWave.seekFrac = Math.max(0, Math.min(1, mouse.x / parent.width));
                            if (MediaService.duration > 0)
                                MediaService.seek(Math.round(widgetWave.seekFrac * MediaService.duration));
                            widgetWave.isSeeking = false;
                            MediaService.seeking = false;
                        }
                        onCanceled: () => {
                            widgetWave.isSeeking = false;
                            MediaService.seeking = false;
                        }
                    }
                }
            }
        }
    }

    // 5) CAVA VISUALIZER WIDGET
    WidgetBox {
        id: cavaCard
        widgetId: "cava"
        visible: Prefs.widgetCava && Prefs.cavaEnabled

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

    // 5) MINI CALENDAR WIDGET (Responsive grid that adapts cleanly across every valid resize dimension)
    WidgetBox {
        id: calCard
        widgetId: "calendar"
        visible: Prefs.widgetCalendar

        readonly property int pad: Math.max(10, Math.min(14, Math.round(Math.min(width, height) * 0.05)))
        readonly property int innerW: Math.max(140, Math.round(width) - pad * 2)
        readonly property int innerH: Math.max(140, Math.round(height) - pad * 2)
        readonly property var monthNames: ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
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
        readonly property int weekRows: Math.max(4, Math.ceil(calCard.daysModel.length / 7))
        readonly property int headerH: Math.max(18, Math.min(26, Math.round(innerH * 0.11)))
        readonly property int weekHeadH: Math.max(15, Math.min(22, Math.round(innerH * 0.09)))
        readonly property int gridAvailH: Math.max(80, innerH - headerH - weekHeadH - 10)
        readonly property int cellW: Math.max(20, Math.floor(innerW / 7))
        readonly property int cellH: Math.max(16, Math.floor((gridAvailH - (weekRows - 1) * 2) / weekRows))
        readonly property int dayPx: Math.max(10, Math.min(15, Math.round(Math.min(cellW, cellH) * 0.52)))

        Item {
            anchors.fill: parent
            anchors.margins: calCard.pad

            Text {
                id: calTitleTxt
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: calCard.headerH
                verticalAlignment: Text.AlignVCenter
                text: calCard.monthNames[root.now.getMonth()] + " " + root.now.getFullYear()
                font.family: Theme.fontFamily
                font.pixelSize: Math.max(12, Math.min(18, calCard.dayPx + 2))
                font.weight: Font.Bold
                color: Theme.accent
                elide: Text.ElideRight
            }

            Row {
                id: calWeekRow
                anchors.top: calTitleTxt.bottom
                anchors.topMargin: 5
                anchors.horizontalCenter: parent.horizontalCenter
                width: calCard.cellW * 7
                height: calCard.weekHeadH

                Repeater {
                    model: ["S", "M", "T", "W", "T", "F", "S"]
                    Text {
                        required property string modelData
                        width: calCard.cellW
                        height: calCard.weekHeadH
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: modelData
                        font.family: Theme.fontFamily
                        font.pixelSize: Math.max(9, calCard.dayPx - 1)
                        font.weight: Font.Bold
                        color: Theme.secondary
                    }
                }
            }

            Grid {
                anchors.top: calWeekRow.bottom
                anchors.topMargin: 4
                anchors.horizontalCenter: parent.horizontalCenter
                width: calCard.cellW * 7
                columns: 7
                rowSpacing: 2

                Repeater {
                    model: calCard.daysModel
                    Rectangle {
                        required property var modelData
                        width: calCard.cellW
                        height: calCard.cellH
                        radius: Math.max(4, Math.min(8, Math.round(Math.min(width, height) * 0.28)))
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
    WidgetBox {
        id: sysCard
        widgetId: "system"
        visible: Prefs.widgetSystem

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
    WidgetBox {
        id: notesCard
        widgetId: "notes"
        visible: Prefs.widgetNotes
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
                        text: "Write a quick note..."
                        font.family: Theme.fontFamily
                        font.pixelSize: notesInput.font.pixelSize
                        color: Theme.subtext
                    }
                }
            }
        }
    }
}
