import QtQuick
import ".."
import "../ui"
import "../services"

// Standalone Audio Mixer popup with 150% Boost toggle, Master slider,
// grouped Active Apps (following theme accent, alert only >100%), and Output Devices.
PopupSurface {
    id: root

    align: "right"
    panelWidth: 384
    readonly property int maxPanelHeight: 560
    readonly property int topSectionHeight: Math.round(headerRow.height + masterCard.implicitHeight + 20)
    panelHeight: Math.max(220, Math.min(root.maxPanelHeight, Math.round(root.topSectionHeight + scrollCol.implicitHeight + 28)))
    layerNamespace: "arzon-qs-audio"

    onOpenChanged: {
        AudioService.mixerOpen = root.open;
        if (root.open)
            AudioService.refresh();
    }

    Column {
        width: parent.width
        spacing: 10

        // Header
        Row {
            id: headerRow
            width: parent.width
            height: 30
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

            Item {
                width: Math.max(8, parent.width - 236)
                height: 1
            }

            // 150% Boost toggle
            Chip {
                anchors.verticalCenter: parent.verticalCenter
                icon: "󰓅"
                label: "150%"
                active: AudioService.boostEnabled
                danger: AudioService.boostEnabled
                chipHeight: 26
                padX: 9
                onClicked: AudioService.toggleBoost()
            }

            Chip {
                anchors.verticalCenter: parent.verticalCenter
                icon: AudioService.micMuted ? "󰍭" : "󰍬"
                active: AudioService.micMuted
                danger: AudioService.micMuted
                chipHeight: 26
                padX: 8
                onClicked: AudioService.toggleMicMute()
            }
        }

        // Master Volume Card
        Card {
            id: masterCard
            width: parent.width
            padX: 12
            padY: 10

            Column {
                width: parent.width
                spacing: 8

                Row {
                    width: parent.width
                    spacing: 8

                    Chip {
                        icon: AudioService.masterMuted ? "󰝟" : (AudioService.masterVolumePct < 35 ? "󰕿" : (AudioService.masterVolumePct < 75 ? "󰖀" : "󰕾"))
                        active: AudioService.masterMuted
                        danger: AudioService.masterMuted
                        chipHeight: 26
                        padX: 8
                        onClicked: AudioService.toggleMasterMute()
                    }

                    Column {
                        width: parent.width - 96
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 1

                        Text {
                            text: "Master Output"
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            font.weight: Font.Bold
                            color: Theme.text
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

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 44
                        horizontalAlignment: Text.AlignRight
                        text: AudioService.masterMuted ? "MUTE" : (Math.round(masterSlider.effectiveValue) + "%")
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        color: (AudioService.masterMuted || masterSlider.inWarning) ? Theme.error : Theme.accent
                    }
                }

                Slider {
                    id: masterSlider
                    width: parent.width
                    from: 0
                    to: AudioService.maxVolumePct
                    value: Math.min(AudioService.maxVolumePct, AudioService.masterVolumePct)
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

                // Active App cards
                Repeater {
                    model: AudioService.apps

                    Card {
                        required property var modelData
                        width: scrollCol.width
                        padX: 11
                        padY: 9

                        Column {
                            width: parent.width
                            spacing: 6

                            Row {
                                width: parent.width
                                spacing: 8

                                Chip {
                                    icon: modelData.mute ? "󰝟" : "󰕾"
                                    active: !!modelData.mute
                                    danger: !!modelData.mute
                                    chipHeight: 24
                                    padX: 7
                                    onClicked: AudioService.toggleAppGroupMute(modelData.ids)
                                }

                                Column {
                                    width: parent.width - 90
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 1

                                    Text {
                                        width: parent.width
                                        text: modelData.app + (modelData.count > 1 ? (" · " + modelData.count) : "")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 12
                                        font.weight: Font.DemiBold
                                        color: Theme.text
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        visible: !!modelData.media && modelData.media !== ""
                                        width: parent.width
                                        text: modelData.media || ""
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        color: Theme.subtext
                                        elide: Text.ElideRight
                                    }
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 42
                                    horizontalAlignment: Text.AlignRight
                                    text: modelData.mute ? "MUTE" : (Math.round(appSlider.effectiveValue) + "%")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                    color: (modelData.mute || appSlider.inWarning) ? Theme.error : Theme.accent
                                }
                            }

                            Slider {
                                id: appSlider
                                width: parent.width
                                from: 0
                                to: AudioService.maxVolumePct
                                value: Math.min(AudioService.maxVolumePct, modelData.vol || 0)
                                warningAbove: 100
                                onDraggingChanged: AudioService.dragging = dragging
                                onMoved: (val) => AudioService.setAppGroupPct(modelData.ids, val)
                                onCommitted: (val) => AudioService.setAppGroupPct(modelData.ids, val)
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
