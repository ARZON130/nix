import QtQuick
import ".."
import "../ui"
import "../services"

// Audio Mixer Pro (Material 3 Expressive + native reactive PipeWire):
// - Master Output & Input (Mic) with split-track sliders, mute toggles, 150% Master Boost,
//   and inline 1-click expandable device selectors (outputDevices & inputDevices).
// - Per-app PipeWire playback stream volumes (appStreams) with icons, mute, 150% per-app boost,
//   scroll-to-adjust (±5%), and middle-click mute.
// - Full keyboard navigation (↑/↓/j/k, ←/→/h/l ±5% or Shift ±1%, m mute, Enter/Space expand/pick, Esc).
// - Mounted strictly under LazyLoader in ShellBody; PwObjectTracker binds full audio graph ONLY while open.
PopupSurface {
    id: root

    align: "right"
    panelWidth: 392
    layerNamespace: "arzon-qs-audio"
    handleEscapeInternally: true

    readonly property bool reducedMotion: Theme.animScale <= 0.001 || HardwareService.gameMode
    readonly property int maxPanelHeight: 590

    property bool outputPickerOpen: false
    property bool inputPickerOpen: false
    property int kbIndex: 0

    // Unified flat focus list for complete keyboard navigation
    readonly property var kbItems: {
        const list = [{ kind: "output", key: "output" }];
        if (root.outputPickerOpen) {
            const outs = AudioService.outputDevices || [];
            for (let i = 0; i < outs.length; i++)
                list.push({ kind: "output-dev", key: "out:" + outs[i].id, device: outs[i] });
        }
        list.push({ kind: "input", key: "input" });
        if (root.inputPickerOpen) {
            const ins = AudioService.inputDevices || [];
            for (let j = 0; j < ins.length; j++)
                list.push({ kind: "input-dev", key: "in:" + ins[j].id, device: ins[j] });
        }
        const streams = AudioService.appStreams || [];
        for (let s = 0; s < streams.length; s++)
            list.push({ kind: "stream", key: "st:" + streams[s].id, stream: streams[s] });
        return list;
    }

    readonly property string focusedKey: {
        const list = root.kbItems;
        if (!root.kbNavActive || list.length === 0)
            return "";
        const idx = Math.max(0, Math.min(list.length - 1, root.kbIndex));
        return list[idx].key || "";
    }

    onKbItemsChanged: {
        const n = root.kbItems.length;
        if (n <= 0)
            root.kbIndex = 0;
        else if (root.kbIndex >= n)
            root.kbIndex = n - 1;
    }

    readonly property int topSectionHeight: Math.round(headerRow.height + ioCard.implicitHeight + 20)
    panelHeight: Math.max(250, Math.min(root.maxPanelHeight, Math.round(root.topSectionHeight + appsCol.implicitHeight + 30)))

    function _toggleOutputPicker() {
        const next = !root.outputPickerOpen;
        root.outputPickerOpen = next;
        if (next)
            root.inputPickerOpen = false;
    }

    function _toggleInputPicker() {
        const next = !root.inputPickerOpen;
        root.inputPickerOpen = next;
        if (next)
            root.outputPickerOpen = false;
    }

    function _adjustFocusedVolume(delta) {
        const list = root.kbItems;
        if (list.length === 0)
            return;
        const cur = list[Math.max(0, Math.min(list.length - 1, root.kbIndex))];
        if (!cur)
            return;
        if (cur.kind === "output") {
            AudioService.stepMaster(delta, false);
        } else if (cur.kind === "input") {
            AudioService.stepMic(delta);
        } else if (cur.kind === "stream" && cur.stream && cur.stream.node) {
            const nextPct = Math.max(0, Math.min(cur.stream.maxPct, cur.stream.volumePct + delta));
            AudioService.setNodeVolume(cur.stream.node, nextPct / 100.0, cur.stream.boosted);
        }
    }

    function _toggleFocusedMute() {
        const list = root.kbItems;
        if (list.length === 0)
            return;
        const cur = list[Math.max(0, Math.min(list.length - 1, root.kbIndex))];
        if (!cur)
            return;
        if (cur.kind === "output") {
            AudioService.toggleMasterMute(false);
        } else if (cur.kind === "input") {
            AudioService.toggleMicMute(false);
        } else if (cur.kind === "stream" && cur.stream && cur.stream.node) {
            AudioService.toggleNodeMute(cur.stream.node);
        }
    }

    function _activateFocusedItem() {
        const list = root.kbItems;
        if (list.length === 0)
            return;
        const cur = list[Math.max(0, Math.min(list.length - 1, root.kbIndex))];
        if (!cur)
            return;
        if (cur.kind === "output") {
            root._toggleOutputPicker();
        } else if (cur.kind === "input") {
            root._toggleInputPicker();
        } else if (cur.kind === "output-dev" && cur.device && cur.device.node) {
            AudioService.setDefaultOutput(cur.device.node);
            root.outputPickerOpen = false;
            root.kbIndex = 0;
        } else if (cur.kind === "input-dev" && cur.device && cur.device.node) {
            AudioService.setDefaultInput(cur.device.node);
            root.inputPickerOpen = false;
            root.kbIndex = 1;
        } else if (cur.kind === "stream" && cur.stream && cur.stream.node) {
            AudioService.toggleNodeMute(cur.stream.node);
        }
    }

    Component.onCompleted: {
        if (root.open) {
            AudioService.mixerOpen = true;
            AudioService.refresh();
        }
    }

    Component.onDestruction: AudioService.mixerOpen = false

    onOpenChanged: {
        AudioService.mixerOpen = root.open;
        if (root.open) {
            root.outputPickerOpen = false;
            root.inputPickerOpen = false;
            root.kbIndex = 0;
            AudioService.refresh();
        } else {
            root.outputPickerOpen = false;
            root.inputPickerOpen = false;
        }
    }

    onPopupKeyPressed: (ev) => {
        if (ev.key === Qt.Key_Escape) {
            if (root.outputPickerOpen || root.inputPickerOpen) {
                root.outputPickerOpen = false;
                root.inputPickerOpen = false;
            } else {
                root.closeRequested();
            }
            ev.accepted = true;
            return;
        }
        const n = root.kbItems.length;
        if (n <= 0)
            return;
        const step = (ev.modifiers & Qt.ShiftModifier) ? 1 : 5;

        if (ev.key === Qt.Key_Down || ev.key === Qt.Key_J || ev.key === Qt.Key_Tab) {
            root.kbNavActive = true;
            root.kbIndex = (root.kbIndex + 1) % n;
            ev.accepted = true;
        } else if (ev.key === Qt.Key_Up || ev.key === Qt.Key_K || ev.key === Qt.Key_Backtab) {
            root.kbNavActive = true;
            root.kbIndex = (root.kbIndex - 1 + n) % n;
            ev.accepted = true;
        } else if (ev.key === Qt.Key_Left || ev.key === Qt.Key_H) {
            root.kbNavActive = true;
            root._adjustFocusedVolume(-step);
            ev.accepted = true;
        } else if (ev.key === Qt.Key_Right || ev.key === Qt.Key_L) {
            root.kbNavActive = true;
            root._adjustFocusedVolume(step);
            ev.accepted = true;
        } else if (ev.key === Qt.Key_M) {
            root.kbNavActive = true;
            root._toggleFocusedMute();
            ev.accepted = true;
        } else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter || ev.key === Qt.Key_Space) {
            root.kbNavActive = true;
            root._activateFocusedItem();
            ev.accepted = true;
        }
    }

    Column {
        width: parent.width
        spacing: 10

        // === 1. HEADER ===
        Item {
            id: headerRow
            width: parent.width
            height: 28

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "󰕾"
                    size: 16
                    color: Theme.accent
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Audio Mixer"
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.fs(15)
                    font.weight: Font.Bold
                    color: Theme.text
                }
            }

            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6

                Chip {
                    visible: AudioService.outputDevices.length > 1
                    icon: AudioService.activeOutputIcon
                    label: "Cycle"
                    fontSize: 10
                    iconSize: 12
                    chipHeight: 24
                    padX: 8
                    onClicked: AudioService.cycleAudioOutput()
                }
            }
        }

        // === 2. MASTER OUTPUT & INPUT (MIC) CARD ===
        Card {
            id: ioCard
            width: parent.width
            padX: 11
            padY: 10

            Column {
                width: parent.width
                spacing: 9

                // --- OUTPUT SECTION ---
                Rectangle {
                    id: outputSection
                    readonly property bool kbFocused: root.focusedKey === "output"
                    width: parent.width
                    height: Math.ceil(outCol.implicitHeight) + 8
                    radius: Theme.radiusSm
                    color: kbFocused ? Theme.accentTint : "transparent"
                    border.width: kbFocused ? 1 : 0
                    border.color: Theme.accent

                    // Middle-click mute & wheel volume anywhere on row (outside Slider)
                    MouseArea {
                        anchors.fill: parent
                        z: 0
                        acceptedButtons: Qt.MiddleButton
                        onClicked: AudioService.toggleMasterMute(false)
                        onWheel: (wheel) => AudioService.stepMaster(wheel.angleDelta.y > 0 ? 1 : -1, false)
                    }

                    Column {
                        id: outCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 4
                        anchors.rightMargin: 4
                        spacing: 6
                        z: 1

                        Item {
                            width: parent.width
                            height: 26

                            Chip {
                                id: outMuteChip
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                icon: AudioService.masterMuted ? "󰝟" : (AudioService.masterVolumePct < 35 ? "󰕿" : (AudioService.masterVolumePct < 75 ? "󰖀" : "󰕾"))
                                active: AudioService.masterMuted
                                danger: AudioService.masterMuted
                                chipHeight: 24
                                padX: 7
                                iconSize: 13
                                onClicked: AudioService.toggleMasterMute(false)
                            }

                            // Compact inline Output Device selector pill
                            Rectangle {
                                id: outDevPill
                                anchors.left: outMuteChip.right
                                anchors.leftMargin: 7
                                anchors.right: outPctTxt.left
                                anchors.rightMargin: 6
                                anchors.verticalCenter: parent.verticalCenter
                                height: 24
                                radius: Theme.radiusPill
                                color: root.outputPickerOpen
                                    ? Theme.accentTint
                                    : (outDevMa.containsMouse ? Theme.bgHover : Theme.alpha(Theme.surfaceLow, 0.72))
                                border.width: 1
                                border.color: root.outputPickerOpen ? Theme.accentBorder : Theme.borderSoft
                                clip: true

                                Behavior on color { ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast } }

                                StateLayer {
                                    id: outDevState
                                    autoRipple: false
                                    hovered: outDevMa.containsMouse
                                    pressed: outDevMa.pressed
                                    radius: outDevPill.radius
                                    tint: Theme.accent
                                }

                                Row {
                                    anchors.fill: parent
                                    anchors.leftMargin: 8
                                    anchors.rightMargin: 7
                                    spacing: 5

                                    Icon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: AudioService.activeOutputIcon
                                        size: 12
                                        color: Theme.accent
                                    }

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: Math.max(40, parent.width - 30)
                                        text: AudioService.activeOutputName
                                        font.family: Theme.fontSans
                                        font.pixelSize: Theme.fs(11)
                                        font.weight: Font.DemiBold
                                        color: Theme.text
                                        elide: Text.ElideRight
                                    }

                                    Icon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "󰅀"
                                        size: 12
                                        color: root.outputPickerOpen ? Theme.accent : Theme.subtext
                                        rotation: root.outputPickerOpen ? 180 : 0

                                        Behavior on rotation {
                                            enabled: !root.reducedMotion
                                            Anim { type: Anim.FastEffects }
                                        }
                                    }
                                }

                                MouseArea {
                                    id: outDevMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onPressed: (mouse) => outDevState.triggerRipple(mouse.x, mouse.y)
                                    onClicked: root._toggleOutputPicker()
                                }
                            }

                            Text {
                                id: outPctTxt
                                anchors.right: outBoostChip.left
                                anchors.rightMargin: 5
                                anchors.verticalCenter: parent.verticalCenter
                                width: 38
                                horizontalAlignment: Text.AlignRight
                                text: AudioService.masterMuted ? "MUTE" : (Math.round(masterSlider.effectiveValue) + "%")
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                color: (AudioService.masterMuted || masterSlider.inWarning) ? Theme.error : Theme.accent
                            }

                            Chip {
                                id: outBoostChip
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                label: "150%"
                                fontSize: 9
                                active: AudioService.masterBoostEnabled
                                danger: AudioService.masterBoostEnabled
                                chipHeight: 22
                                padX: 6
                                onClicked: AudioService.toggleMasterBoost()
                            }
                        }

                        Slider {
                            id: masterSlider
                            width: parent.width
                            from: 0
                            to: AudioService.masterMaxPct
                            wheelStep: 1
                            value: Math.min(AudioService.masterMaxPct, AudioService.masterVolumePct)
                            warningAbove: 100
                            onDraggingChanged: AudioService.dragging = dragging
                            onMoved: (val) => AudioService.setMasterPct(val)
                            onCommitted: (val) => AudioService.setMasterPct(val)
                        }
                    }
                }

                // Inline Expandable Output Device Picker (1-click switch + checkmark)
                Column {
                    visible: root.outputPickerOpen
                    width: parent.width
                    spacing: 3

                    Text {
                        visible: AudioService.outputDevices.length === 0
                        width: parent.width
                        leftPadding: 8
                        text: "No output devices found"
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        color: Theme.subtext
                    }

                    Repeater {
                        model: root.outputPickerOpen ? AudioService.outputDevices : []

                        Rectangle {
                            id: outOpt
                            required property var modelData
                            readonly property bool kbFocused: root.focusedKey === ("out:" + modelData.id)

                            width: parent.width
                            height: 30
                            radius: Theme.radiusSm
                            color: (modelData.isDefault || kbFocused)
                                ? Theme.accentTint
                                : (outOptMa.containsMouse ? Theme.bgHover : Theme.alpha(Theme.surfaceLow, 0.65))
                            border.width: kbFocused ? 1 : (modelData.isDefault ? 1 : 0)
                            border.color: kbFocused ? Theme.accent : Theme.accentBorder
                            clip: true

                            StateLayer {
                                id: outOptState
                                autoRipple: false
                                hovered: outOptMa.containsMouse
                                pressed: outOptMa.pressed
                                radius: outOpt.radius
                                tint: Theme.accent
                            }

                            Row {
                                anchors.fill: parent
                                anchors.leftMargin: 9
                                anchors.rightMargin: 9
                                spacing: 8

                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: outOpt.modelData.icon
                                    size: 13
                                    color: outOpt.modelData.isDefault ? Theme.accent : Theme.subtext
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.max(40, parent.width - 36)
                                    text: outOpt.modelData.name
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.fs(11)
                                    font.weight: outOpt.modelData.isDefault ? Font.Bold : Font.Medium
                                    color: outOpt.modelData.isDefault ? Theme.text : Theme.subtext
                                    elide: Text.ElideRight
                                }

                                Icon {
                                    visible: outOpt.modelData.isDefault
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "󰄬"
                                    size: 13
                                    color: Theme.accent
                                }
                            }

                            MouseArea {
                                id: outOptMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onPressed: (mouse) => outOptState.triggerRipple(mouse.x, mouse.y)
                                onClicked: {
                                    AudioService.setDefaultOutput(outOpt.modelData.node);
                                    root.outputPickerOpen = false;
                                }
                            }
                        }
                    }
                }

                // Hairline separator between Output & Input
                Rectangle {
                    width: parent.width
                    height: 1
                    color: Theme.alpha(Theme.borderSoft, 0.85)
                }

                // --- INPUT (MICROPHONE) SECTION ---
                Rectangle {
                    id: inputSection
                    readonly property bool kbFocused: root.focusedKey === "input"
                    width: parent.width
                    height: Math.ceil(inCol.implicitHeight) + 8
                    radius: Theme.radiusSm
                    color: kbFocused ? Theme.accentTint : "transparent"
                    border.width: kbFocused ? 1 : 0
                    border.color: Theme.accent

                    MouseArea {
                        anchors.fill: parent
                        z: 0
                        acceptedButtons: Qt.MiddleButton
                        onClicked: AudioService.toggleMicMute(false)
                        onWheel: (wheel) => AudioService.stepMic(wheel.angleDelta.y > 0 ? 1 : -1)
                    }

                    Column {
                        id: inCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 4
                        anchors.rightMargin: 4
                        spacing: 6
                        z: 1

                        Item {
                            width: parent.width
                            height: 26

                            Chip {
                                id: inMuteChip
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                icon: AudioService.micMuted ? "󰍭" : "󰍬"
                                active: AudioService.micMuted
                                danger: AudioService.micMuted
                                chipHeight: 24
                                padX: 7
                                iconSize: 13
                                onClicked: AudioService.toggleMicMute(false)
                            }

                            // Compact inline Input Device selector pill
                            Rectangle {
                                id: inDevPill
                                anchors.left: inMuteChip.right
                                anchors.leftMargin: 7
                                anchors.right: inPctTxt.left
                                anchors.rightMargin: 6
                                anchors.verticalCenter: parent.verticalCenter
                                height: 24
                                radius: Theme.radiusPill
                                color: root.inputPickerOpen
                                    ? Theme.accentTint
                                    : (inDevMa.containsMouse ? Theme.bgHover : Theme.alpha(Theme.surfaceLow, 0.72))
                                border.width: 1
                                border.color: root.inputPickerOpen ? Theme.accentBorder : Theme.borderSoft
                                clip: true

                                Behavior on color { ColorAnimation { duration: root.reducedMotion ? 0 : Theme.animFast } }

                                StateLayer {
                                    id: inDevState
                                    autoRipple: false
                                    hovered: inDevMa.containsMouse
                                    pressed: inDevMa.pressed
                                    radius: inDevPill.radius
                                    tint: Theme.accent
                                }

                                Row {
                                    anchors.fill: parent
                                    anchors.leftMargin: 8
                                    anchors.rightMargin: 7
                                    spacing: 5

                                    Icon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: AudioService.activeInputIcon
                                        size: 12
                                        color: AudioService.micMuted ? Theme.error : Theme.secondary
                                    }

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: Math.max(40, parent.width - 30)
                                        text: AudioService.activeInputName
                                        font.family: Theme.fontSans
                                        font.pixelSize: Theme.fs(11)
                                        font.weight: Font.DemiBold
                                        color: Theme.text
                                        elide: Text.ElideRight
                                    }

                                    Icon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "󰅀"
                                        size: 12
                                        color: root.inputPickerOpen ? Theme.accent : Theme.subtext
                                        rotation: root.inputPickerOpen ? 180 : 0

                                        Behavior on rotation {
                                            enabled: !root.reducedMotion
                                            Anim { type: Anim.FastEffects }
                                        }
                                    }
                                }

                                MouseArea {
                                    id: inDevMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onPressed: (mouse) => inDevState.triggerRipple(mouse.x, mouse.y)
                                    onClicked: root._toggleInputPicker()
                                }
                            }

                            Text {
                                id: inPctTxt
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                width: 38
                                horizontalAlignment: Text.AlignRight
                                text: AudioService.micMuted ? "MUTE" : (Math.round(micSlider.effectiveValue) + "%")
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                color: AudioService.micMuted ? Theme.error : Theme.secondary
                            }
                        }

                        Slider {
                            id: micSlider
                            width: parent.width
                            from: 0
                            to: 100
                            wheelStep: 1
                            value: AudioService.micVolumePct
                            accentColor: AudioService.micMuted ? Theme.error : Theme.secondary
                            onMoved: (val) => AudioService.setMicPct(val)
                            onCommitted: (val) => AudioService.setMicPct(val)
                        }
                    }
                }

                // Inline Expandable Input Device Picker (1-click mic switch + checkmark)
                Column {
                    visible: root.inputPickerOpen
                    width: parent.width
                    spacing: 3

                    Text {
                        visible: AudioService.inputDevices.length === 0
                        width: parent.width
                        leftPadding: 8
                        text: "No microphones found"
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        color: Theme.subtext
                    }

                    Repeater {
                        model: root.inputPickerOpen ? AudioService.inputDevices : []

                        Rectangle {
                            id: inOpt
                            required property var modelData
                            readonly property bool kbFocused: root.focusedKey === ("in:" + modelData.id)

                            width: parent.width
                            height: 30
                            radius: Theme.radiusSm
                            color: (modelData.isDefault || kbFocused)
                                ? Theme.accentTint
                                : (inOptMa.containsMouse ? Theme.bgHover : Theme.alpha(Theme.surfaceLow, 0.65))
                            border.width: kbFocused ? 1 : (modelData.isDefault ? 1 : 0)
                            border.color: kbFocused ? Theme.accent : Theme.accentBorder
                            clip: true

                            StateLayer {
                                id: inOptState
                                autoRipple: false
                                hovered: inOptMa.containsMouse
                                pressed: inOptMa.pressed
                                radius: inOpt.radius
                                tint: Theme.accent
                            }

                            Row {
                                anchors.fill: parent
                                anchors.leftMargin: 9
                                anchors.rightMargin: 9
                                spacing: 8

                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: inOpt.modelData.icon
                                    size: 13
                                    color: inOpt.modelData.isDefault ? Theme.accent : Theme.subtext
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.max(40, parent.width - 36)
                                    text: inOpt.modelData.name
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.fs(11)
                                    font.weight: inOpt.modelData.isDefault ? Font.Bold : Font.Medium
                                    color: inOpt.modelData.isDefault ? Theme.text : Theme.subtext
                                    elide: Text.ElideRight
                                }

                                Icon {
                                    visible: inOpt.modelData.isDefault
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "󰄬"
                                    size: 13
                                    color: Theme.accent
                                }
                            }

                            MouseArea {
                                id: inOptMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onPressed: (mouse) => inOptState.triggerRipple(mouse.x, mouse.y)
                                onClicked: {
                                    AudioService.setDefaultInput(inOpt.modelData.node);
                                    root.inputPickerOpen = false;
                                }
                            }
                        }
                    }
                }
            }
        }

        // === 3. APP VOLUMES (PER-APP PIPEWIRE STREAMS) ===
        Flickable {
            width: parent.width
            height: Math.max(76, Math.round(root.panelHeight - 28 - root.topSectionHeight))
            contentWidth: width
            contentHeight: appsCol.implicitHeight
            interactive: appsCol.implicitHeight > height + 2
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: appsCol
                width: parent.width
                spacing: 8

                Item {
                    width: parent.width
                    height: 16

                    Row {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "APP VOLUMES"
                            font.family: Theme.fontSans
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            font.letterSpacing: 0.7
                            color: Theme.subtext
                        }

                        Rectangle {
                            visible: AudioService.appStreams.length > 0
                            anchors.verticalCenter: parent.verticalCenter
                            height: 16
                            width: Math.round(streamCntTxt.implicitWidth) + 8
                            radius: Theme.radiusPill
                            color: Theme.accentTint

                            Text {
                                id: streamCntTxt
                                anchors.centerIn: parent
                                text: String(AudioService.appStreams.length)
                                font.family: Theme.fontMono
                                font.pixelSize: 9
                                font.weight: Font.Bold
                                color: Theme.accent
                            }
                        }
                    }

                    Text {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Scroll ±5% · Mid-click mute"
                        font.family: Theme.fontSans
                        font.pixelSize: 9
                        color: Theme.inkFaint
                    }
                }

                // Discreet empty state
                Card {
                    visible: AudioService.appStreams.length === 0
                    width: parent.width
                    padX: 12
                    padY: 14

                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: "No active app streams"
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.fs(12)
                        color: Theme.subtext
                    }
                }

                // Per-application stream cards
                Repeater {
                    model: AudioService.appStreams

                    Card {
                        id: streamCard
                        required property var modelData
                        readonly property bool kbFocused: root.focusedKey === ("st:" + modelData.id)

                        width: appsCol.width
                        padX: 11
                        padY: 9
                        border.width: kbFocused ? 2 : 1
                        border.color: kbFocused ? Theme.accent : Theme.borderSoft

                        // Middle-click mute & wheel ±1% anywhere on stream card
                        MouseArea {
                            anchors.fill: parent
                            z: 0
                            acceptedButtons: Qt.MiddleButton
                            onClicked: AudioService.toggleNodeMute(streamCard.modelData.node)
                            onWheel: (wheel) => {
                                const delta = wheel.angleDelta.y > 0 ? 1 : -1;
                                const nextPct = Math.max(0, Math.min(streamCard.modelData.maxPct, Math.round(streamCard.modelData.volumePct + delta)));
                                AudioService.setNodeVolume(streamCard.modelData.node, Math.round(nextPct) / 100.0, streamCard.modelData.boosted);
                            }
                        }

                        Column {
                            width: parent.width
                            spacing: 6
                            z: 1

                            Item {
                                width: parent.width
                                height: 28

                                // App Icon (asynchronous, strict int sourceSize, cache: false)
                                Rectangle {
                                    id: appIcoBox
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 26
                                    height: 26
                                    radius: 7
                                    color: Theme.alpha(Theme.surfaceHigh, 0.85)
                                    border.width: 1
                                    border.color: Theme.borderSoft

                                    Image {
                                        id: appIcoImg
                                        anchors.centerIn: parent
                                        width: 18
                                        height: 18
                                        visible: streamCard.modelData.iconPath !== "" && status === Image.Ready
                                        source: streamCard.modelData.iconPath
                                        sourceSize.width: 36
                                        sourceSize.height: 36
                                        asynchronous: true
                                        cache: false
                                        smooth: true
                                    }

                                    Icon {
                                        anchors.centerIn: parent
                                        visible: !appIcoImg.visible
                                        text: streamCard.modelData.fallbackIcon
                                        size: 13
                                        color: Theme.accent
                                    }
                                }

                                Column {
                                    anchors.left: appIcoBox.right
                                    anchors.leftMargin: 8
                                    anchors.right: stMuteChip.left
                                    anchors.rightMargin: 6
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 1

                                    Text {
                                        width: parent.width
                                        text: streamCard.modelData.appName
                                        font.family: Theme.fontSans
                                        font.pixelSize: Theme.fs(12)
                                        font.weight: Font.DemiBold
                                        color: Theme.text
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        visible: streamCard.modelData.mediaName !== ""
                                        width: parent.width
                                        text: streamCard.modelData.mediaName
                                        font.family: Theme.fontSans
                                        font.pixelSize: Theme.fs(10)
                                        color: Theme.inkMuted
                                        elide: Text.ElideRight
                                    }
                                }

                                Chip {
                                    id: stMuteChip
                                    anchors.right: stPctTxt.left
                                    anchors.rightMargin: 5
                                    anchors.verticalCenter: parent.verticalCenter
                                    icon: streamCard.modelData.muted ? "󰝟" : "󰕾"
                                    active: streamCard.modelData.muted
                                    danger: streamCard.modelData.muted
                                    chipHeight: 22
                                    padX: 6
                                    iconSize: 12
                                    onClicked: AudioService.toggleNodeMute(streamCard.modelData.node)
                                }

                                Text {
                                    id: stPctTxt
                                    anchors.right: stBoostChip.left
                                    anchors.rightMargin: 5
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 36
                                    horizontalAlignment: Text.AlignRight
                                    text: streamCard.modelData.muted ? "MUTE" : (Math.round(streamSlider.effectiveValue) + "%")
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                    color: (streamCard.modelData.muted || streamSlider.inWarning) ? Theme.error : Theme.accent
                                }

                                Chip {
                                    id: stBoostChip
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    label: "150%"
                                    fontSize: 9
                                    active: streamCard.modelData.boosted
                                    danger: streamCard.modelData.boosted
                                    chipHeight: 22
                                    padX: 6
                                    onClicked: AudioService.toggleStreamBoost(streamCard.modelData)
                                }
                            }

                            Slider {
                                id: streamSlider
                                width: parent.width
                                from: 0
                                to: streamCard.modelData.maxPct
                                wheelStep: 1
                                value: Math.min(streamCard.modelData.maxPct, streamCard.modelData.volumePct)
                                warningAbove: 100
                                onDraggingChanged: AudioService.dragging = dragging
                                onMoved: (val) => AudioService.setNodeVolume(streamCard.modelData.node, Math.round(val) / 100.0, streamCard.modelData.boosted)
                                onCommitted: (val) => AudioService.setNodeVolume(streamCard.modelData.node, Math.round(val) / 100.0, streamCard.modelData.boosted)
                            }
                        }
                    }
                }
            }
        }
    }
}
