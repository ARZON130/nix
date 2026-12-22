import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."
import "../ui"

// Overlay desktop-widget editor (WlrLayer.Overlay with Region mask) allowing drag-to-reposition,
// widget toggles, and position reset without capturing the rest of the desktop.
PanelWindow {
    id: root

    property bool open: false
    signal closeRequested()

    visible: root.open
    color: "transparent"

    WlrLayershell.namespace: "arzon-qs-edit"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    // Mask strictly to the top EditToolbar + active drag handles
    mask: Region {
        Region { x: toolbar.x; y: toolbar.y; width: toolbar.width; height: toolbar.height }
        Region { x: hClock.x; y: hClock.y; width: hClock.visible ? hClock.width : 0; height: hClock.visible ? hClock.height : 0 }
        Region { x: hWeather.x; y: hWeather.y; width: hWeather.visible ? hWeather.width : 0; height: hWeather.visible ? hWeather.height : 0 }
        Region { x: hMedia.x; y: hMedia.y; width: hMedia.visible ? hMedia.width : 0; height: hMedia.visible ? hMedia.height : 0 }
        Region { x: hCava.x; y: hCava.y; width: hCava.visible ? hCava.width : 0; height: hCava.visible ? hCava.height : 0 }
        Region { x: hCal.x; y: hCal.y; width: hCal.visible ? hCal.width : 0; height: hCal.visible ? hCal.height : 0 }
    }

    Shortcut {
        sequence: "Escape"
        enabled: root.open
        onActivated: root.closeRequested()
    }

    component DragHandle: Rectangle {
        id: handle
        property string widgetId: ""
        property string title: ""
        property int cardW: 280
        property int cardH: 112

        x: Prefs.widgetPos(handle.widgetId).x
        y: Prefs.widgetPos(handle.widgetId).y
        width: handle.cardW
        height: handle.cardH
        radius: Theme.radius + 2
        color: dragMa.pressed ? Theme.alpha(Theme.accent, 0.24) : Theme.alpha(Theme.accent, 0.12)
        border.width: 2
        border.color: Theme.accent

        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.margins: 8
            height: 22
            width: lbl.implicitWidth + 14
            radius: Theme.radiusPill
            color: Theme.accent

            Text {
                id: lbl
                anchors.centerIn: parent
                text: "󰆾 " + handle.title
                font.family: Theme.fontFamily
                font.pixelSize: 11
                font.weight: Font.Bold
                color: Theme.fgAccent
            }
        }

        MouseArea {
            id: dragMa
            anchors.fill: parent
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            property real startX: 0
            property real startY: 0
            property real origX: 0
            property real origY: 0

            onPressed: (mouse) => {
                const pt = mapToItem(root.contentItem, mouse.x, mouse.y);
                startX = pt.x;
                startY = pt.y;
                origX = handle.x;
                origY = handle.y;
            }
            onPositionChanged: (mouse) => {
                if (!pressed)
                    return;
                const pt = mapToItem(root.contentItem, mouse.x, mouse.y);
                const nx = Math.max(8, Math.min(root.width - handle.width - 8, origX + (pt.x - startX)));
                const ny = Math.max(52, Math.min(root.height - handle.height - 8, origY + (pt.y - startY)));
                Prefs.setWidgetPos(handle.widgetId, nx, ny);
            }
        }
    }

    // Floating Edit Toolbar at top center
    Rectangle {
        id: toolbar
        anchors.horizontalCenter: parent.horizontalCenter
        y: Prefs.barBottom ? 16 : (Prefs.barHeight + Prefs.effectiveTopMargin + 14)
        width: tbRow.implicitWidth + 24
        height: 44
        radius: Theme.radiusPill
        color: Theme.bg
        border.width: 1
        border.color: Theme.accentBorder

        Row {
            id: tbRow
            anchors.centerIn: parent
            spacing: 6

            Icon {
                anchors.verticalCenter: parent.verticalCenter
                text: "󰏫"
                size: 14
                color: Theme.accent
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "Edit Widgets"
                font.family: Theme.fontFamily
                font.pixelSize: 12
                font.weight: Font.Bold
                color: Theme.text
            }

            Chip {
                label: "Enabled"
                active: Prefs.widgetsEnabled
                chipHeight: 26
                padX: 8
                fontSize: 11
                onClicked: Prefs.set("widgetsEnabled", !Prefs.widgetsEnabled)
            }

            Chip {
                label: "Clock"
                active: Prefs.widgetClock
                chipHeight: 26
                padX: 8
                fontSize: 11
                onClicked: Prefs.set("widgetClock", !Prefs.widgetClock)
            }

            Chip {
                label: "Weather"
                active: Prefs.widgetWeather
                chipHeight: 26
                padX: 8
                fontSize: 11
                onClicked: Prefs.set("widgetWeather", !Prefs.widgetWeather)
            }

            Chip {
                label: "Media"
                active: Prefs.widgetMedia
                chipHeight: 26
                padX: 8
                fontSize: 11
                onClicked: Prefs.set("widgetMedia", !Prefs.widgetMedia)
            }

            Chip {
                label: "Cava"
                active: Prefs.widgetCava
                chipHeight: 26
                padX: 8
                fontSize: 11
                onClicked: Prefs.set("widgetCava", !Prefs.widgetCava)
            }

            Chip {
                label: "Calendar"
                active: Prefs.widgetCalendar
                chipHeight: 26
                padX: 8
                fontSize: 11
                onClicked: Prefs.set("widgetCalendar", !Prefs.widgetCalendar)
            }

            Chip {
                icon: "󰑐"
                label: "Reset"
                chipHeight: 26
                padX: 8
                fontSize: 11
                onClicked: Prefs.resetWidgetPositions()
            }

            Chip {
                icon: "󰄬"
                label: "Done"
                active: true
                chipHeight: 26
                padX: 10
                fontSize: 11
                onClicked: root.closeRequested()
            }
        }
    }

    DragHandle { id: hClock;   visible: Prefs.widgetClock;    widgetId: "clock";    title: "Clock";    cardW: 280; cardH: 112 }
    DragHandle { id: hWeather; visible: Prefs.widgetWeather;  widgetId: "weather";  title: "Weather";  cardW: 280; cardH: 132 }
    DragHandle { id: hMedia;   visible: Prefs.widgetMedia;    widgetId: "media";    title: "Media";    cardW: 280; cardH: 116 }
    DragHandle { id: hCava;    visible: Prefs.widgetCava && Prefs.cavaEnabled; widgetId: "cava"; title: "Cava"; cardW: 280; cardH: 92 }
    DragHandle { id: hCal;     visible: Prefs.widgetCalendar; widgetId: "calendar"; title: "Calendar"; cardW: 248; cardH: 214 }
}
