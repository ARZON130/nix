import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."
import "../ui"

// Overlay desktop-widget editor (WlrLayer.Overlay with Region mask) allowing:
// - Drag-to-reposition from body
// - Windows-style edge & corner resizing with proper resize cursors and live W×H badge
// - Individual toggles for all 8 widgets + Reset (positions & sizes)
PanelWindow {
    id: root

    property bool open: false
    signal closeRequested()

    visible: root.open
    color: "transparent"

    onOpenChanged: {
        if (!root.open)
            Prefs.widgetInteracting = false;
    }

    WlrLayershell.namespace: "arzon-qs-edit"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    // Mask strictly to the top EditToolbar + active drag/resize handles
    mask: Region {
        Region { x: toolbar.x;  y: toolbar.y;  width: toolbar.width; height: toolbar.height }
        Region { x: hClock.x;   y: hClock.y;   width: hClock.visible   ? hClock.width   : 0; height: hClock.visible   ? hClock.height   : 0 }
        Region { x: hAnalog.x;  y: hAnalog.y;  width: hAnalog.visible  ? hAnalog.width  : 0; height: hAnalog.visible  ? hAnalog.height  : 0 }
        Region { x: hWeather.x; y: hWeather.y; width: hWeather.visible ? hWeather.width : 0; height: hWeather.visible ? hWeather.height : 0 }
        Region { x: hMedia.x;   y: hMedia.y;   width: hMedia.visible   ? hMedia.width   : 0; height: hMedia.visible   ? hMedia.height   : 0 }
        Region { x: hCava.x;    y: hCava.y;    width: hCava.visible    ? hCava.width    : 0; height: hCava.visible    ? hCava.height    : 0 }
        Region { x: hCal.x;     y: hCal.y;     width: hCal.visible     ? hCal.width     : 0; height: hCal.visible     ? hCal.height     : 0 }
        Region { x: hSys.x;     y: hSys.y;     width: hSys.visible     ? hSys.width     : 0; height: hSys.visible     ? hSys.height     : 0 }
        Region { x: hNotes.x;   y: hNotes.y;   width: hNotes.visible   ? hNotes.width   : 0; height: hNotes.visible   ? hNotes.height   : 0 }
    }

    Shortcut {
        sequence: "Escape"
        enabled: root.open
        onActivated: root.closeRequested()
    }

    // Top-level inline component for 8-direction Windows-style resize zones
    component ResizeZone: MouseArea {
        property DragResizeHandle targetHandle: null
        property bool rLeft: false
        property bool rRight: false
        property bool rTop: false
        property bool rBottom: false
        property real sx: 0
        property real sy: 0
        property real ox: 0
        property real oy: 0
        property real ow: 0
        property real oh: 0
        hoverEnabled: true
        onPressed: (mouse) => {
            if (!targetHandle) return;
            targetHandle.interacting = true;
            Prefs.widgetInteracting = true;
            const pt = mapToItem(root.contentItem, mouse.x, mouse.y);
            sx = pt.x; sy = pt.y;
            ox = targetHandle.x; oy = targetHandle.y;
            ow = targetHandle.width; oh = targetHandle.height;
        }
        onPositionChanged: (mouse) => {
            if (!pressed || !targetHandle) return;
            const pt = mapToItem(root.contentItem, mouse.x, mouse.y);
            targetHandle.applyResize(ox, oy, ow, oh, pt.x - sx, pt.y - sy, rLeft, rRight, rTop, rBottom);
        }
        onReleased: {
            if (targetHandle)
                targetHandle.interacting = false;
            Prefs.widgetInteracting = false;
        }
    }

    component DragResizeHandle: Rectangle {
        id: handle
        property string widgetId: ""
        property string title: ""

        readonly property var geom: Prefs.widgetGeom(handle.widgetId)
        readonly property var bounds: Prefs.widgetBounds(handle.widgetId)
        readonly property int edgeThick: 8
        readonly property int cornerSize: 16
        property bool interacting: false

        x: geom.x
        y: geom.y
        width: geom.w
        height: geom.h
        radius: Theme.radius + 2
        color: handle.interacting ? Theme.alpha(Theme.accent, 0.24) : Theme.alpha(Theme.accent, 0.11)
        border.width: 2
        border.color: Theme.accent

        function applyResize(origX, origY, origW, origH, dx, dy, left, right, top, bottom) {
            const b = handle.bounds;
            let nx = origX;
            let ny = origY;
            let nw = origW;
            let nh = origH;

            if (right) {
                nw = Math.max(b.minW, Math.min(b.maxW, origW + dx));
                nw = Math.min(nw, root.width - origX - 8);
            }
            if (left) {
                const maxShift = origW - b.minW;
                const minShift = Math.max(8 - origX, origW - b.maxW);
                const shift = Math.max(minShift, Math.min(maxShift, dx));
                nx = origX + shift;
                nw = origW - shift;
            }
            if (bottom) {
                nh = Math.max(b.minH, Math.min(b.maxH, origH + dy));
                nh = Math.min(nh, root.height - origY - 8);
            }
            if (top) {
                const maxShift = origH - b.minH;
                const minShift = Math.max(52 - origY, origH - b.maxH);
                const shift = Math.max(minShift, Math.min(maxShift, dy));
                ny = origY + shift;
                nh = origH - shift;
            }
            Prefs.setWidgetGeom(handle.widgetId, nx, ny, nw, nh);
        }

        // Top-left title pill
        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.margins: 8
            height: 22
            width: lbl.implicitWidth + 14
            radius: Theme.radiusPill
            color: Theme.accent
            z: 5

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

        // Bottom-left live size badge (W × H)
        Rectangle {
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.margins: 8
            height: 20
            width: sizeLbl.implicitWidth + 12
            radius: Theme.radiusPill
            color: Theme.alpha(Theme.surface, 0.88)
            border.width: 1
            border.color: Theme.accentBorder
            z: 5

            Text {
                id: sizeLbl
                anchors.centerIn: parent
                text: Math.round(handle.width) + " × " + Math.round(handle.height)
                font.family: Theme.fontFamily
                font.pixelSize: 10
                font.weight: Font.Bold
                color: Theme.accent
            }
        }

        // Center body move MouseArea
        MouseArea {
            id: dragMa
            anchors.fill: parent
            anchors.margins: handle.edgeThick
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            property real startX: 0
            property real startY: 0
            property real origX: 0
            property real origY: 0

            onPressed: (mouse) => {
                handle.interacting = true;
                Prefs.widgetInteracting = true;
                const pt = mapToItem(root.contentItem, mouse.x, mouse.y);
                startX = pt.x; startY = pt.y;
                origX = handle.x; origY = handle.y;
            }
            onPositionChanged: (mouse) => {
                if (!pressed) return;
                const pt = mapToItem(root.contentItem, mouse.x, mouse.y);
                const nx = Math.max(8, Math.min(root.width - handle.width - 8, origX + (pt.x - startX)));
                const ny = Math.max(52, Math.min(root.height - handle.height - 8, origY + (pt.y - startY)));
                Prefs.setWidgetPos(handle.widgetId, nx, ny);
            }
            onReleased: {
                handle.interacting = false;
                Prefs.widgetInteracting = false;
            }
        }

        // 4 Edges
        ResizeZone {
            targetHandle: handle
            rLeft: true
            x: 0; y: handle.cornerSize
            width: handle.edgeThick; height: Math.max(0, parent.height - handle.cornerSize * 2)
            cursorShape: Qt.SizeHorCursor
        }
        ResizeZone {
            targetHandle: handle
            rRight: true
            x: parent.width - handle.edgeThick; y: handle.cornerSize
            width: handle.edgeThick; height: Math.max(0, parent.height - handle.cornerSize * 2)
            cursorShape: Qt.SizeHorCursor
        }
        ResizeZone {
            targetHandle: handle
            rTop: true
            x: handle.cornerSize; y: 0
            width: Math.max(0, parent.width - handle.cornerSize * 2); height: handle.edgeThick
            cursorShape: Qt.SizeVerCursor
        }
        ResizeZone {
            targetHandle: handle
            rBottom: true
            x: handle.cornerSize; y: parent.height - handle.edgeThick
            width: Math.max(0, parent.width - handle.cornerSize * 2); height: handle.edgeThick
            cursorShape: Qt.SizeVerCursor
        }

        // 4 Corners
        ResizeZone {
            targetHandle: handle
            rLeft: true; rTop: true
            x: 0; y: 0; width: handle.cornerSize; height: handle.cornerSize
            cursorShape: Qt.SizeFDiagCursor
            Rectangle {
                anchors.top: parent.top; anchors.left: parent.left; anchors.margins: 3
                width: 6; height: 6; radius: 3
                color: parent.containsMouse || parent.pressed ? Theme.accent : Theme.alpha(Theme.accent, 0.55)
            }
        }
        ResizeZone {
            targetHandle: handle
            rRight: true; rTop: true
            x: parent.width - handle.cornerSize; y: 0; width: handle.cornerSize; height: handle.cornerSize
            cursorShape: Qt.SizeBDiagCursor
            Rectangle {
                anchors.top: parent.top; anchors.right: parent.right; anchors.margins: 3
                width: 6; height: 6; radius: 3
                color: parent.containsMouse || parent.pressed ? Theme.accent : Theme.alpha(Theme.accent, 0.55)
            }
        }
        ResizeZone {
            targetHandle: handle
            rLeft: true; rBottom: true
            x: 0; y: parent.height - handle.cornerSize; width: handle.cornerSize; height: handle.cornerSize
            cursorShape: Qt.SizeBDiagCursor
            Rectangle {
                anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.margins: 3
                width: 6; height: 6; radius: 3
                color: parent.containsMouse || parent.pressed ? Theme.accent : Theme.alpha(Theme.accent, 0.55)
            }
        }
        // Primary Bottom-Right Resize Grip (Windows-style corner indicator)
        ResizeZone {
            targetHandle: handle
            rRight: true; rBottom: true
            x: parent.width - handle.cornerSize - 2; y: parent.height - handle.cornerSize - 2
            width: handle.cornerSize + 2; height: handle.cornerSize + 2
            cursorShape: Qt.SizeFDiagCursor
            z: 6

            Rectangle {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 3
                width: 12
                height: 12
                radius: 4
                color: parent.containsMouse || parent.pressed ? Theme.accent : Theme.alpha(Theme.accent, 0.80)

                Icon {
                    anchors.centerIn: parent
                    text: "󰩨"
                    size: 9
                    color: Theme.fgAccent
                }
            }
        }
    }

    // Floating Edit Toolbar at top center (all 8 widget toggles + Reset + Done)
    Rectangle {
        id: toolbar
        anchors.horizontalCenter: parent.horizontalCenter
        y: Prefs.barBottom ? 16 : (Prefs.barHeight + Prefs.effectiveTopMargin + 14)
        width: tbCol.implicitWidth + 24
        height: tbCol.implicitHeight + 16
        radius: Theme.radius + 4
        color: Theme.bg
        border.width: 1
        border.color: Theme.accentBorder

        Column {
            id: tbCol
            anchors.centerIn: parent
            spacing: 6

            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 6

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "󰏫"
                    size: 14
                    color: Theme.accent
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Edit Widgets · Drag edges or corners to resize"
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    color: Theme.text
                }

                Chip {
                    label: "Enabled"
                    active: Prefs.widgetsEnabled
                    chipHeight: 24
                    padX: 8
                    fontSize: 11
                    onClicked: Prefs.set("widgetsEnabled", !Prefs.widgetsEnabled)
                }

                Chip {
                    icon: "󰑐"
                    label: "Reset"
                    chipHeight: 24
                    padX: 8
                    fontSize: 11
                    onClicked: Prefs.resetWidgetPositions()
                }

                Chip {
                    icon: "󰄬"
                    label: "Done"
                    active: true
                    chipHeight: 24
                    padX: 10
                    fontSize: 11
                    onClicked: root.closeRequested()
                }
            }

            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 6

                Chip { label: "Clock";    active: Prefs.widgetClock;       chipHeight: 24; padX: 8; fontSize: 11; onClicked: Prefs.set("widgetClock", !Prefs.widgetClock) }
                Chip { label: "Analog";   active: Prefs.widgetAnalogClock; chipHeight: 24; padX: 8; fontSize: 11; onClicked: Prefs.set("widgetAnalogClock", !Prefs.widgetAnalogClock) }
                Chip { label: "Weather";  active: Prefs.widgetWeather;     chipHeight: 24; padX: 8; fontSize: 11; onClicked: Prefs.set("widgetWeather", !Prefs.widgetWeather) }
                Chip { label: "Media";    active: Prefs.widgetMedia;       chipHeight: 24; padX: 8; fontSize: 11; onClicked: Prefs.set("widgetMedia", !Prefs.widgetMedia) }
                Chip { label: "Cava";     active: Prefs.widgetCava;        chipHeight: 24; padX: 8; fontSize: 11; onClicked: Prefs.set("widgetCava", !Prefs.widgetCava) }
                Chip { label: "Calendar"; active: Prefs.widgetCalendar;    chipHeight: 24; padX: 8; fontSize: 11; onClicked: Prefs.set("widgetCalendar", !Prefs.widgetCalendar) }
                Chip { label: "System";   active: Prefs.widgetSystem;      chipHeight: 24; padX: 8; fontSize: 11; onClicked: Prefs.set("widgetSystem", !Prefs.widgetSystem) }
                Chip { label: "Notes";    active: Prefs.widgetNotes;       chipHeight: 24; padX: 8; fontSize: 11; onClicked: Prefs.set("widgetNotes", !Prefs.widgetNotes) }
            }
        }
    }

    DragResizeHandle { id: hClock;   visible: Prefs.widgetClock;       widgetId: "clock";       title: "Clock" }
    DragResizeHandle { id: hAnalog;  visible: Prefs.widgetAnalogClock; widgetId: "analogClock"; title: "Analog Clock" }
    DragResizeHandle { id: hWeather; visible: Prefs.widgetWeather;     widgetId: "weather";     title: "Weather" }
    DragResizeHandle { id: hMedia;   visible: Prefs.widgetMedia;       widgetId: "media";       title: "Media" }
    DragResizeHandle { id: hCava;    visible: Prefs.widgetCava && Prefs.cavaEnabled; widgetId: "cava"; title: "Cava" }
    DragResizeHandle { id: hCal;     visible: Prefs.widgetCalendar;    widgetId: "calendar";    title: "Calendar" }
    DragResizeHandle { id: hSys;     visible: Prefs.widgetSystem;      widgetId: "system";      title: "System" }
    DragResizeHandle { id: hNotes;   visible: Prefs.widgetNotes;       widgetId: "notes";       title: "Notes" }
}
