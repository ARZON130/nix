import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."
import "../ui"
import "../services"

// Floating desktop widgets layer (WlrLayer.Bottom) with click-through Region mask
// and automatic hide when a fullscreen window is active.
PanelWindow {
    id: root

    property var targetScreen: null
    property bool editMode: false

    readonly property bool showAny: (Prefs.widgetsEnabled || root.editMode)
                                    && !HyprService.activeFullscreen
                                    && (Prefs.widgetClock || Prefs.widgetWeather || Prefs.widgetMedia || Prefs.widgetCava || Prefs.widgetCalendar)

    screen: root.targetScreen
    visible: root.showAny
    color: "transparent"

    WlrLayershell.namespace: "arzon-qs-widgets"
    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    // Only accept pointer events over visible interactive widget rectangles
    mask: Region {
        Region { x: clockCard.x; y: clockCard.y; width: clockCard.visible ? clockCard.width : 0; height: clockCard.visible ? clockCard.height : 0 }
        Region { x: weatherCard.x; y: weatherCard.y; width: weatherCard.visible ? weatherCard.width : 0; height: weatherCard.visible ? weatherCard.height : 0 }
        Region { x: mediaCard.x; y: mediaCard.y; width: mediaCard.visible ? mediaCard.width : 0; height: mediaCard.visible ? mediaCard.height : 0 }
        Region { x: cavaCard.x; y: cavaCard.y; width: cavaCard.visible ? cavaCard.width : 0; height: cavaCard.visible ? cavaCard.height : 0 }
        Region { x: calCard.x; y: calCard.y; width: calCard.visible ? calCard.width : 0; height: calCard.visible ? calCard.height : 0 }
    }

    property date now: new Date()
    Timer {
        interval: 1000
        repeat: true
        running: root.visible && (Prefs.widgetClock || Prefs.widgetCalendar)
        onTriggered: root.now = new Date()
    }

    function pad2(n) { return (n < 10 ? "0" : "") + n; }

    // 1) CLOCK WIDGET
    Rectangle {
        id: clockCard
        visible: Prefs.widgetClock
        x: Prefs.widgetPos("clock").x
        y: Prefs.widgetPos("clock").y
        width: 280
        height: 112
        radius: Theme.radius + 2
        color: Theme.pillBg
        border.width: root.editMode ? 2 : 1
        border.color: root.editMode ? Theme.accent : Theme.pillBorder

        Column {
            anchors.centerIn: parent
            spacing: 2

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
                font.pixelSize: 38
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
                font.pixelSize: 13
                font.weight: Font.DemiBold
                color: Theme.accent
            }
        }
    }

    // 2) WEATHER WIDGET
    Rectangle {
        id: weatherCard
        visible: Prefs.widgetWeather
        x: Prefs.widgetPos("weather").x
        y: Prefs.widgetPos("weather").y
        width: 280
        height: 132
        radius: Theme.radius + 2
        color: Theme.pillBg
        border.width: root.editMode ? 2 : 1
        border.color: root.editMode ? Theme.accent : Theme.pillBorder

        Column {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 8

            Row {
                width: parent.width
                spacing: 6

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "󰍎"
                    size: 13
                    color: Theme.accent
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Prefs.weatherCity
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    color: Theme.subtext
                }
            }

            Row {
                width: parent.width
                spacing: 12

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    text: WeatherService.icon
                    size: 34
                    color: Theme.accent
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2

                    Text {
                        text: WeatherService.loaded ? (WeatherService.tempC + "°C") : "--°C"
                        font.family: Theme.fontFamily
                        font.pixelSize: 24
                        font.weight: Font.Bold
                        color: Theme.text
                    }

                    Text {
                        text: WeatherService.condition
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        color: Theme.secondary
                    }
                }
            }

            Text {
                visible: WeatherService.loaded
                text: "↑" + WeatherService.todayHigh + "°  ↓" + WeatherService.todayLow + "°  ·  󰖎 " + WeatherService.humidity + "%"
                font.family: Theme.fontFamily
                font.pixelSize: 11
                color: Theme.subtext
            }
        }
    }

    // 3) MEDIA WIDGET
    Rectangle {
        id: mediaCard
        visible: Prefs.widgetMedia
        x: Prefs.widgetPos("media").x
        y: Prefs.widgetPos("media").y
        width: 280
        height: 116
        radius: Theme.radius + 2
        color: Theme.pillBg
        border.width: root.editMode ? 2 : 1
        border.color: root.editMode ? Theme.accent : Theme.pillBorder

        Row {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 11

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 68
                height: 68
                radius: Theme.radiusSm
                color: Theme.surfaceHigh
                clip: true

                Icon {
                    anchors.centerIn: parent
                    visible: wArt.status !== Image.Ready
                    text: "󰎈"
                    size: 24
                    color: Theme.accent
                }

                Image {
                    id: wArt
                    anchors.fill: parent
                    source: MediaService.art
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                }
            }

            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 82
                spacing: 4

                Text {
                    width: parent.width
                    text: MediaService.hasPlayer ? MediaService.title : "My Music"
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    font.weight: Font.Bold
                    color: Theme.text
                    elide: Text.ElideRight
                }

                Text {
                    width: parent.width
                    text: MediaService.artist || MediaService.playerLabel
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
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
    }

    // 4) CAVA VISUALIZER WIDGET
    Rectangle {
        id: cavaCard
        visible: Prefs.widgetCava && Prefs.cavaEnabled
        x: Prefs.widgetPos("cava").x
        y: Prefs.widgetPos("cava").y
        width: 280
        height: 92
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
                height: 46
                demandId: "desktop-cava-" + (root.targetScreen ? root.targetScreen.name : "main")
                barCount: Prefs.cavaBars
                activeDemand: cavaCard.visible && root.visible
            }
        }
    }

    // 5) MINI CALENDAR WIDGET
    Rectangle {
        id: calCard
        visible: Prefs.widgetCalendar
        x: Prefs.widgetPos("calendar").x
        y: Prefs.widgetPos("calendar").y
        width: 248
        height: 214
        radius: Theme.radius + 2
        color: Theme.pillBg
        border.width: root.editMode ? 2 : 1
        border.color: root.editMode ? Theme.accent : Theme.pillBorder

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
                font.pixelSize: 13
                font.weight: Font.Bold
                color: Theme.accent
            }

            Grid {
                width: parent.width
                columns: 7
                rowSpacing: 3

                Repeater {
                    model: ["D", "S", "T", "Q", "Q", "S", "S"]
                    Text {
                        required property string modelData
                        width: Math.floor(parent.width / 7)
                        horizontalAlignment: Text.AlignHCenter
                        text: modelData
                        font.family: Theme.fontFamily
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        color: Theme.secondary
                    }
                }

                Repeater {
                    model: calCard.daysModel
                    Rectangle {
                        required property var modelData
                        width: Math.floor(parent.width / 7)
                        height: 22
                        radius: 6
                        color: modelData.today ? Theme.accent : "transparent"

                        Text {
                            anchors.centerIn: parent
                            text: modelData.d
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            font.weight: modelData.today ? Font.Bold : Font.Normal
                            color: modelData.today ? Theme.fgAccent : Theme.text
                        }
                    }
                }
            }
        }
    }
}
