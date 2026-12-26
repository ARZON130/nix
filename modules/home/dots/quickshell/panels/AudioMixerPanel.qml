import QtQuick
import ".."
import "../ui"
import "../services"

// Standalone Audio Mixer popup with independent per-device (Master) and per-app 150% Boost toggles,
// grouped Active Apps (following theme accent, alert only >100%), and Output Devices.
PopupSurface {
    id: root

    align: "right"
    panelWidth: 384
    readonly property int maxPanelHeight: 560
    readonly property int topSectionHeight: Math.round(headerRow.height + masterCard.implicitHeight + 20)
    panelHeight: Math.max(220, Math.min(root.maxPanelHeight, Math.round(root.topSectionHeight + scrollCol.implicitHeight + 28)))
    layerNamespace: "arzon-qs-audio"

    Component.onCompleted: {
        if (root.open) {
            AudioService.mixerOpen = true;
            AudioService.refresh();
        }
    }

    Component.onDestruction: AudioService.mixerOpen = false

    onOpenChanged: {
        AudioService.mixerOpen = root.open;
        if (root.open)
            AudioService.refresh();
    }

    Column {
        width: parent.width
        spacing: 10

        // Header (independent 150% toggles live directly on Master & each app below)
        Item {
            id: headerRow
            width: parent.width
            height: 30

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
                    font.family: Theme.fontFamily
                    font.pixelSize: 15
                    font.weight: Font.Bold
                    color: Theme.text
                }
            }

            Chip {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                icon: AudioService.micMuted ? "󰍭" : "󰍬"
                label: AudioService.micMuted ? "Mic Off" : "Mic"
                fontSize: 11
                active: AudioService.micMuted
                danger: AudioService.micMuted
                chipHeight: 26
                padX: 9
                onClicked: AudioService.toggleMicMute()
            }
        }

        // Master Volume Card (with independent Master 150% Boost toggle)
        Card {
            id: masterCard
            width: parent.width
            padX: 12
            padY: 10

            Column {
                width: parent.width
                spacing: 8

                Item {
                    width: parent.width
                    height: 32

                    Chip {
                        id: masterMuteChip
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        icon: AudioService.masterMuted ? "󰝟" : (AudioService.masterVolumePct < 35 ? "󰕿" : (AudioService.masterVolumePct < 75 ? "󰖀" : "󰕾"))
                        active: AudioService.masterMuted
                        danger: AudioService.masterMuted
                        chipHeight: 26
                        padX: 8
                        onClicked: AudioService.toggleMasterMute()
                    }

                    Chip {
                        id: masterBoostChip
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        label: "150%"
                        fontSize: 10
                        active: AudioService.masterBoostEnabled
                        danger: AudioService.masterBoostEnabled
                        chipHeight: 22
                        padX: 7
                        onClicked: AudioService.toggleMasterBoost()
                    }

                    Text {
                        id: masterPctTxt
                        anchors.right: masterBoostChip.left
                        anchors.rightMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                        width: 40
                        horizontalAlignment: Text.AlignRight
                        text: AudioService.masterMuted ? "MUTE" : (Math.round(masterSlider.effectiveValue) + "%")
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        color: (AudioService.masterMuted || masterSlider.inWarning) ? Theme.error : Theme.accent
                    }

                    Column {
                        anchors.left: masterMuteChip.right
                        anchors.leftMargin: 8
                        anchors.right: masterPctTxt.left
                        anchors.rightMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 1

                        Text {
                            width: parent.width
                            text: "Master Output"
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            font.weight: Font.Bold
                            color: Theme.text
                            elide: Text.ElideRight
                        }

                        Text {
                            width: parent.width
                            text: AudioService.masterDesc
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            color: Theme.subtext
                            elide: Text.ElideRight
                        }
                    }
                }

                Slider {
                    id: masterSlider
                    width: parent.width
                    from: 0
                    to: AudioService.masterMaxPct
                    value: Math.min(AudioService.masterMaxPct, AudioService.masterVolumePct)
                    warningAbove: 100
                    onDraggingChanged: AudioService.dragging = dragging
                    onMoved: (val) => AudioService.setMasterPct(val)
                    onCommitted: (val) => AudioService.setMasterPct(val)
                }
            }
        }

        // Scrollable Active Apps + Output Devices (hugs content; scrolls only if exceeding maxPanelHeight)
        Flickable {
            width: parent.width
            height: Math.max(80, Math.round(root.panelHeight - 28 - root.topSectionHeight))
            contentWidth: width
            contentHeight: scrollCol.implicitHeight
            interactive: scrollCol.implicitHeight > height + 2
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: scrollCol
                width: parent.width
                spacing: 10

                // ACTIVE APPS section header
                Row {
                    width: parent.width
                    spacing: 6

                    Text {
                        text: "ACTIVE APPS"
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        color: Theme.subtext
                    }

                    Text {
                        text: "(" + AudioService.apps.length + ")"
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        color: Theme.subtext
                    }
                }

                // Empty state
                Card {
                    visible: AudioService.apps.length === 0
                    width: parent.width
                    padX: 12
                    padY: 14

                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: "No active audio streams"
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        color: Theme.subtext
                    }
                }

                // Active App cards (each with its own independent 150% Boost toggle)
                Repeater {
                    model: AudioService.apps

                    Card {
                        id: appCard
                        required property var modelData
                        readonly property bool appBoosted: AudioService.isAppBoosted(appCard.modelData.app, appCard.modelData.vol)
                        readonly property int appMax: appCard.appBoosted ? 150 : 100

                        width: scrollCol.width
                        padX: 11
                        padY: 9

                        Column {
                            width: parent.width
                            spacing: 6

                            Item {
                                width: parent.width
                                height: 28

                                Chip {
                                    id: appMuteChip
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    icon: appCard.modelData.mute ? "󰝟" : "󰕾"
                                    active: !!appCard.modelData.mute
                                    danger: !!appCard.modelData.mute
                                    chipHeight: 24
                                    padX: 7
                                    onClicked: AudioService.toggleAppGroupMute(appCard.modelData.ids)
                                }

                                Chip {
                                    id: appBoostChip
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    label: "150%"
                                    fontSize: 10
                                    active: appCard.appBoosted
                                    danger: appCard.appBoosted
                                    chipHeight: 22
                                    padX: 6
                                    onClicked: AudioService.toggleAppBoost(appCard.modelData.app, appCard.modelData.ids, appCard.modelData.vol)
                                }

                                Text {
                                    id: appPctTxt
                                    anchors.right: appBoostChip.left
                                    anchors.rightMargin: 6
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 38
                                    horizontalAlignment: Text.AlignRight
                                    text: appCard.modelData.mute ? "MUTE" : (Math.round(appSlider.effectiveValue) + "%")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                    color: (appCard.modelData.mute || appSlider.inWarning) ? Theme.error : Theme.accent
                                }

                                Column {
                                    anchors.left: appMuteChip.right
                                    anchors.leftMargin: 8
                                    anchors.right: appPctTxt.left
                                    anchors.rightMargin: 6
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 1

                                    Text {
                                        width: parent.width
                                        text: appCard.modelData.app + (appCard.modelData.count > 1 ? (" · " + appCard.modelData.count) : "")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 12
                                        font.weight: Font.DemiBold
                                        color: Theme.text
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        visible: !!appCard.modelData.media && appCard.modelData.media !== ""
                                        width: parent.width
                                        text: appCard.modelData.media || ""
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        color: Theme.subtext
                                        elide: Text.ElideRight
                                    }
                                }
                            }

                            Slider {
                                id: appSlider
                                width: parent.width
                                from: 0
                                to: appCard.appMax
                                value: Math.min(appCard.appMax, appCard.modelData.vol || 0)
                                warningAbove: 100
                                onDraggingChanged: AudioService.dragging = dragging
                                onMoved: (val) => AudioService.setAppGroupPct(appCard.modelData.ids, val, appCard.modelData.app)
                                onCommitted: (val) => AudioService.setAppGroupPct(appCard.modelData.ids, val, appCard.modelData.app)
                            }
                        }
                    }
                }

                // OUTPUT DEVICE section
                Text {
                    topPadding: 4
                    text: "OUTPUT DEVICE"
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    color: Theme.subtext
                }

                Card {
                    width: parent.width
                    padX: 6
                    padY: 6

                    Column {
                        width: parent.width
                        spacing: 4

                        Repeater {
                            model: AudioService.sinks

                            Rectangle {
                                required property var modelData
                                width: parent.width
                                height: 32
                                radius: Theme.radiusSm
                                color: modelData.active ? Theme.accentTint : (sinkMa.containsMouse ? Theme.bgHover : "transparent")
                                border.width: modelData.active ? 1 : 0
                                border.color: Theme.accentBorder

                                Row {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    spacing: 8

                                    Icon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: modelData.active ? "󰄬" : "󰓃"
                                        size: 13
                                        color: modelData.active ? Theme.accent : Theme.subtext
                                    }

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - 24
                                        text: modelData.desc
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 12
                                        font.weight: modelData.active ? Font.DemiBold : Font.Normal
                                        color: modelData.active ? Theme.text : Theme.subtext
                                        elide: Text.ElideRight
                                    }
                                }

                                MouseArea {
                                    id: sinkMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: AudioService.setSink(modelData.name)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
