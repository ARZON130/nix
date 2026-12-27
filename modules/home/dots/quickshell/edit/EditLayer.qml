import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."
import "../ui"

// Overlay desktop-widget editor (WlrLayer.Overlay with Region mask) featuring:
// - Magnetic alignment guides (~10px snap to screen center and sibling widget edges/centers)
// - Subtle 32px grid shown strictly during drag + brief flash lines upon magnetic snap release
// - Drag-to-reposition from body & 8-direction Windows-style resizing with live W×H badge
// - Individual toggles for all 10 desktop widgets + Reset (positions & sizes)
PanelWindow {
    id: root

    property bool open: false
    signal closeRequested()

    // Magnetic guides state (active only while dragging a widget)
    property bool draggingActive: false
    property var snapVerticals: []
    property var snapHorizontals: []
    readonly property int snapThreshold: 10
    readonly property int gridSize: 32

    visible: root.open
    color: "transparent"

    onOpenChanged: {
        if (!root.open) {
            Prefs.widgetInteracting = false;
            root.clearGuides();
        }
    }

    function toggleWidgetKey(prefKey) {
        const next = !Prefs[prefKey];
        Prefs.set(prefKey, next);
        if (next && !Prefs.widgetsEnabled)
            Prefs.set("widgetsEnabled", true);
    }

    function applyPreset(presetId) {
        Prefs.applyWidgetPreset(presetId, root.width, root.height, true);
        if (!Prefs.widgetsEnabled)
            Prefs.set("widgetsEnabled", true);
    }

    function cycleShapeKind() {
        const order = ["ring", "dot", "diamond", "square"];
        const idx = order.indexOf(Prefs.widgetShapeKind || "ring");
        Prefs.set("widgetShapeKind", order[(idx + 1) % order.length]);
    }

    function clearGuides() {
        root.draggingActive = false;
        root.snapVerticals = [];
        root.snapHorizontals = [];
    }

    function flashSnapLines(verts, horizs) {
        if (verts && verts.length > 0) {
            for (let i = 0; i < verts.length; i++)
                flashLineComp.createObject(guideFlashHost, { vertical: true, pos: Math.round(verts[i]) });
        }
        if (horizs && horizs.length > 0) {
            for (let j = 0; j < horizs.length; j++)
                flashLineComp.createObject(guideFlashHost, { vertical: false, pos: Math.round(horizs[j]) });
        }
    }

    function allVisibleHandles() {
        const list = [hClock, hAnalog, hClockRings, hShape, hMedia, hCava, hCal, hSys, hNotes];
        const out = [];
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].visible)
                out.push(list[i]);
        }
        return out;
    }

    // Compute magnetic snap (~10px) against screen center X/Y and every sibling widget's edges & centers
    function computeMagneticSnap(widgetId, rawX, rawY, w, h) {
        const thr = root.snapThreshold;
        const xTargets = [Math.round(root.width / 2)];
        const yTargets = [Math.round(root.height / 2)];
        const handles = root.allVisibleHandles();

        for (let i = 0; i < handles.length; i++) {
            const o = handles[i];
            if (o.widgetId === widgetId)
                continue;
            xTargets.push(Math.round(o.x), Math.round(o.x + o.width / 2), Math.round(o.x + o.width));
            yTargets.push(Math.round(o.y), Math.round(o.y + o.height / 2), Math.round(o.y + o.height));
        }

        let bestDx = thr + 1;
        let snappedX = rawX;
        let hitV = -1;
        const xOffsets = [0, w / 2, w];
        for (let t = 0; t < xTargets.length; t++) {
            const target = xTargets[t];
            for (let k = 0; k < xOffsets.length; k++) {
                const delta = Math.abs((rawX + xOffsets[k]) - target);
                if (delta < bestDx) {
                    bestDx = delta;
                    snappedX = target - xOffsets[k];
                    hitV = target;
                }
            }
        }

        let bestDy = thr + 1;
        let snappedY = rawY;
        let hitH = -1;
        const yOffsets = [0, h / 2, h];
        for (let t = 0; t < yTargets.length; t++) {
            const target = yTargets[t];
            for (let k = 0; k < yOffsets.length; k++) {
                const delta = Math.abs((rawY + yOffsets[k]) - target);
                if (delta < bestDy) {
                    bestDy = delta;
                    snappedY = target - yOffsets[k];
                    hitH = target;
                }
            }
        }

        snappedX = Math.max(8, Math.min(root.width - w - 8, Math.round(snappedX)));
        snappedY = Math.max(52, Math.min(root.height - h - 8, Math.round(snappedY)));

        const verts = hitV >= 0 ? [hitV] : [];
        const horizs = hitH >= 0 ? [hitH] : [];
        root.snapVerticals = verts;
        root.snapHorizontals = horizs;
        return { x: snappedX, y: snappedY, verts: verts, horizs: horizs };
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
        Region { x: toolbar.x;     y: toolbar.y;     width: toolbar.width; height: toolbar.height }
        Region { x: hClock.x;      y: hClock.y;      width: hClock.visible      ? hClock.width      : 0; height: hClock.visible      ? hClock.height      : 0 }
        Region { x: hAnalog.x;     y: hAnalog.y;     width: hAnalog.visible     ? hAnalog.width     : 0; height: hAnalog.visible     ? hAnalog.height     : 0 }
        Region { x: hClockRings.x; y: hClockRings.y; width: hClockRings.visible ? hClockRings.width : 0; height: hClockRings.visible ? hClockRings.height : 0 }
        Region { x: hShape.x;      y: hShape.y;      width: hShape.visible      ? hShape.width      : 0; height: hShape.visible      ? hShape.height      : 0 }
        Region { x: hMedia.x;      y: hMedia.y;      width: hMedia.visible      ? hMedia.width      : 0; height: hMedia.visible      ? hMedia.height      : 0 }
        Region { x: hCava.x;       y: hCava.y;       width: hCava.visible       ? hCava.width       : 0; height: hCava.visible       ? hCava.height       : 0 }
        Region { x: hCal.x;        y: hCal.y;        width: hCal.visible        ? hCal.width        : 0; height: hCal.visible        ? hCal.height        : 0 }
        Region { x: hSys.x;        y: hSys.y;        width: hSys.visible        ? hSys.width        : 0; height: hSys.visible        ? hSys.height        : 0 }
        Region { x: hNotes.x;      y: hNotes.y;      width: hNotes.visible      ? hNotes.width      : 0; height: hNotes.visible      ? hNotes.height      : 0 }
    }

    Shortcut {
        sequence: "Escape"
        enabled: root.open
        onActivated: root.closeRequested()
    }

    // === MAGNETIC GUIDES LAYER (subtle 32px drag grid + live accent snap lines + flash on snap) ===
    Item {
        id: guideLayer
        anchors.fill: parent
        visible: root.draggingActive
        opacity: root.draggingActive ? 1.0 : 0.0
        z: 1

        Behavior on opacity {
            Anim { type: Anim.FastEffects }
        }

        // Vertical subtle grid lines (mounted only while dragging)
        Repeater {
            model: root.draggingActive ? Math.max(0, Math.ceil(root.width / root.gridSize) - 1) : 0
            delegate: Rectangle {
                required property int index
                x: (index + 1) * root.gridSize
                y: 0
                width: 1
                height: root.height
                color: Theme.alpha(Theme.text, 0.07)
            }
        }

        // Horizontal subtle grid lines (mounted only while dragging)
        Repeater {
            model: root.draggingActive ? Math.max(0, Math.ceil(root.height / root.gridSize) - 1) : 0
            delegate: Rectangle {
                required property int index
                x: 0
                y: (index + 1) * root.gridSize
                width: root.width
                height: 1
                color: Theme.alpha(Theme.text, 0.07)
            }
        }

        // Active magnetic vertical alignment lines
        Repeater {
            model: root.snapVerticals
            delegate: Rectangle {
                required property real modelData
                x: Math.round(modelData)
                y: 0
                width: 1
                height: root.height
                color: Theme.accent
            }
        }

        // Active magnetic horizontal alignment lines
        Repeater {
            model: root.snapHorizontals
            delegate: Rectangle {
                required property real modelData
                x: 0
                y: Math.round(modelData)
                width: root.width
                height: 1
                color: Theme.accent
            }
        }
    }

    // Transient flash line host on magnetic snap drop
    Item {
        id: guideFlashHost
        anchors.fill: parent
        z: 2
    }

    Component {
        id: flashLineComp
        Rectangle {
            id: flashRect
            property bool vertical: true
            property int pos: 0
            x: flashRect.vertical ? flashRect.pos : 0
            y: flashRect.vertical ? 0 : flashRect.pos
            width: flashRect.vertical ? 2 : root.width
            height: flashRect.vertical ? root.height : 2
            color: Theme.accent

            NumberAnimation on opacity {
                from: 0.90
                to: 0.0
                duration: Math.max(120, Theme.animSlow + 280)
                easing.type: Easing.OutCubic
                running: true
                onFinished: flashRect.destroy()
            }
        }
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
        z: handle.interacting ? 6 : 3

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

        // Center body move MouseArea with magnetic guide snapping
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
                root.draggingActive = true;
                const pt = mapToItem(root.contentItem, mouse.x, mouse.y);
                startX = pt.x; startY = pt.y;
                origX = handle.x; origY = handle.y;
            }
            onPositionChanged: (mouse) => {
                if (!pressed) return;
                const pt = mapToItem(root.contentItem, mouse.x, mouse.y);
                const rawX = Math.max(8, Math.min(root.width - handle.width - 8, origX + (pt.x - startX)));
                const rawY = Math.max(52, Math.min(root.height - handle.height - 8, origY + (pt.y - startY)));
                const snapped = root.computeMagneticSnap(handle.widgetId, rawX, rawY, handle.width, handle.height);
                Prefs.setWidgetPos(handle.widgetId, snapped.x, snapped.y);
            }
            onReleased: {
                const vFlash = root.snapVerticals.slice();
                const hFlash = root.snapHorizontals.slice();
                handle.interacting = false;
                Prefs.widgetInteracting = false;
                root.clearGuides();
                if (vFlash.length > 0 || hFlash.length > 0)
                    root.flashSnapLines(vFlash, hFlash);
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

    // Floating Edit Toolbar at top center (all 10 widget toggles + Reset + Done)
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
        z: 10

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
                    text: "Edit Widgets · Magnetic snap & corner resize"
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
                    onClicked: Prefs.resetWidgetPositions(root.width, root.height)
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

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Presets:"
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    color: Theme.subtext
                }

                Chip { label: "Default"; chipHeight: 22; padX: 8; fontSize: 10; onClicked: root.applyPreset("default") }
                Chip { label: "Compact"; chipHeight: 22; padX: 8; fontSize: 10; onClicked: root.applyPreset("compact") }
                Chip { label: "Studio";  chipHeight: 22; padX: 8; fontSize: 10; onClicked: root.applyPreset("studio") }
                Chip { label: "Focus";   chipHeight: 22; padX: 8; fontSize: 10; onClicked: root.applyPreset("focus") }

                Chip {
                    visible: Prefs.widgetShape
                    icon: "󰟡"
                    label: "Style: " + ((Prefs.widgetShapeKind || "ring").charAt(0).toUpperCase() + (Prefs.widgetShapeKind || "ring").slice(1))
                    active: true
                    chipHeight: 22
                    padX: 8
                    fontSize: 10
                    onClicked: root.cycleShapeKind()
                }
            }

            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 6

                Chip { label: "Clock";    active: Prefs.widgetClock;       chipHeight: 24; padX: 8; fontSize: 11; onClicked: root.toggleWidgetKey("widgetClock") }
                Chip { label: "Analog";   active: Prefs.widgetAnalogClock; chipHeight: 24; padX: 8; fontSize: 11; onClicked: root.toggleWidgetKey("widgetAnalogClock") }
                Chip { label: "Rings";    active: Prefs.widgetClockRings;  chipHeight: 24; padX: 8; fontSize: 11; onClicked: root.toggleWidgetKey("widgetClockRings") }
                Chip { label: "Shape";    active: Prefs.widgetShape;       chipHeight: 24; padX: 8; fontSize: 11; onClicked: root.toggleWidgetKey("widgetShape") }
                Chip { label: "Media";    active: Prefs.widgetMedia;       chipHeight: 24; padX: 8; fontSize: 11; onClicked: root.toggleWidgetKey("widgetMedia") }
                Chip { label: "Cava";     active: Prefs.widgetCava;        chipHeight: 24; padX: 8; fontSize: 11; onClicked: root.toggleWidgetKey("widgetCava") }
                Chip { label: "Calendar"; active: Prefs.widgetCalendar;    chipHeight: 24; padX: 8; fontSize: 11; onClicked: root.toggleWidgetKey("widgetCalendar") }
                Chip { label: "System";   active: Prefs.widgetSystem;      chipHeight: 24; padX: 8; fontSize: 11; onClicked: root.toggleWidgetKey("widgetSystem") }
                Chip { label: "Notes";    active: Prefs.widgetNotes;       chipHeight: 24; padX: 8; fontSize: 11; onClicked: root.toggleWidgetKey("widgetNotes") }
            }
        }
    }

    DragResizeHandle { id: hClock;      visible: Prefs.widgetClock;       widgetId: "clock";       title: "Clock" }
    DragResizeHandle { id: hAnalog;     visible: Prefs.widgetAnalogClock; widgetId: "analogClock"; title: "Analog Clock" }
    DragResizeHandle { id: hClockRings; visible: Prefs.widgetClockRings;  widgetId: "clockRings";  title: "Clock Rings" }
    DragResizeHandle { id: hShape;      visible: Prefs.widgetShape;       widgetId: "shape";       title: "Accent Shape" }
    DragResizeHandle { id: hMedia;      visible: Prefs.widgetMedia;       widgetId: "media";       title: "Media" }
    DragResizeHandle { id: hCava;       visible: Prefs.widgetCava && Prefs.cavaEnabled; widgetId: "cava"; title: "Cava" }
    DragResizeHandle { id: hCal;        visible: Prefs.widgetCalendar;    widgetId: "calendar";    title: "Calendar" }
    DragResizeHandle { id: hSys;        visible: Prefs.widgetSystem;      widgetId: "system";      title: "System" }
    DragResizeHandle { id: hNotes;      visible: Prefs.widgetNotes;       widgetId: "notes";       title: "Notes" }
}
