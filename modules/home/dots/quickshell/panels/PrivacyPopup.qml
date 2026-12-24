import QtQuick
import ".."
import "../ui"
import "../services"

// Privacy details popover anchored below PrivacyPill.
// Lists every application currently accessing Microphone, Camera, or Screen Share
// and exposes quick controls (Mute Mic / Stop Recording). Auto-closes when idle.
PopupSurface {
    id: root

    align: "right"
    layerNamespace: "arzon-qs-privacy"
    panelWidth: 300
    panelHeight: Math.max(126, Math.min(360, contentCol.implicitHeight + 28))

    Connections {
        target: PrivacyService
        function onAnyActiveChanged() {
            if (root.open && !PrivacyService.anyActive)
                root.closeRequested();
        }
    }

    Column {
        id: contentCol
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 10

        // Header
        Item {
            width: parent.width
            height: 28

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "󰒃"
                    font.family: Theme.iconFont
                    font.pixelSize: 16
                    color: Theme.accent
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Privacy"
                    font.family: Theme.fontFamily
                    font.pixelSize: 14
                    font.weight: Font.Bold
                    color: Theme.text
                }
            }

            Rectangle {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: 26
                height: 26
                radius: 8
                color: closeMa.containsMouse ? Theme.tint10 : "transparent"

                Text {
                    anchors.centerIn: parent
                    text: "󰅖"
                    font.family: Theme.iconFont
                    font.pixelSize: 13
                    color: closeMa.containsMouse ? Theme.text : Theme.subtext
                }

                MouseArea {
                    id: closeMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.closeRequested()
                }
            }
        }

        // Empty state (safety guard)
        Text {
            visible: PrivacyService.rows.length === 0
            width: parent.width
            text: "No applications are currently capturing audio or video."
            font.family: Theme.fontFamily
            font.pixelSize: 12
            color: Theme.subtext
            wrapMode: Text.WordWrap
        }

        // Active capture categories
        Repeater {
            model: PrivacyService.rows

            Card {
                id: catCard
                required property var modelData
                readonly property color accentCol: modelData.kind === "screen" ? Theme.error
                    : (modelData.kind === "camera" ? Theme.success : Theme.warning)

                width: contentCol.width
                padX: 12
                padY: 10

                Column {
                    width: parent.width
                    spacing: 6

                    Item {
                        width: parent.width
                        height: 22

                        Row {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 7

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: catCard.modelData.icon
                                font.family: Theme.iconFont
                                font.pixelSize: 14
                                color: catCard.accentCol
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: catCard.modelData.title
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                font.weight: Font.Bold
                                color: Theme.text
                            }
                        }

                        // Quick Mute Mic button on Microphone row
                        Rectangle {
                            visible: catCard.modelData.kind === "mic"
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            width: micBtnTxt.implicitWidth + 14
                            height: 22
                            radius: 7
                            color: AudioService.micMuted ? Theme.alpha(Theme.error, 0.22) : Theme.tint10

                            Text {
                                id: micBtnTxt
                                anchors.centerIn: parent
                                text: AudioService.micMuted ? "Unmute" : "Mute Mic"
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                                color: AudioService.micMuted ? Theme.error : Theme.text
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: AudioService.toggleMicMute(true)
                            }
                        }

                        // Quick Stop Recording button on Screen row when recording
                        Rectangle {
                            visible: catCard.modelData.kind === "screen" && HardwareService.recOn
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            width: recBtnTxt.implicitWidth + 14
                            height: 22
                            radius: 7
                            color: Theme.alpha(Theme.error, 0.22)

                            Text {
                                id: recBtnTxt
                                anchors.centerIn: parent
                                text: "Stop Rec"
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                                color: Theme.error
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: HardwareService.stopRecording()
                            }
                        }
                    }

                    Repeater {
                        model: catCard.modelData.apps || []

                        Row {
                            required property string modelData
                            width: parent.width
                            spacing: 6

                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 5
                                height: 5
                                radius: 3
                                color: catCard.accentCol
                            }

                            Text {
                                width: Math.max(40, parent.width - 14)
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                color: Theme.subtext
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }
        }
    }
}
