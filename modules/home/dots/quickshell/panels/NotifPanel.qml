import QtQuick
import ".."
import "../ui"
import "../services"

// Notification history & delivery mode popup ("Popups" | "Panel Only" | "DND")
// backed directly by native NotificationService.
PopupSurface {
    id: root

    align: "right"
    panelWidth: 380
    panelHeight: 498
    layerNamespace: "arzon-qs-notif"
    handleEscapeInternally: true

    property int focusedIdx: 0

    onOpenChanged: {
        NotificationService.panelOpen = root.open;
        if (root.open)
            root.focusedIdx = 0;
    }

    onPopupKeyPressed: (ev) => {
        if (ev.key === Qt.Key_Escape) {
            root.closeRequested();
            ev.accepted = true;
            return;
        }
        const modes = ["popups", "panel", "dnd"];
        if (ev.key === Qt.Key_Tab || ev.key === Qt.Key_Right || ev.key === Qt.Key_L) {
            root.kbNavActive = true;
            const mi = modes.indexOf(Prefs.notifMode);
            NotificationService.setMode(modes[(mi + 1 + modes.length) % modes.length]);
            ev.accepted = true;
            return;
        }
        if (ev.key === Qt.Key_Backtab || ev.key === Qt.Key_Left || ev.key === Qt.Key_H) {
            root.kbNavActive = true;
            const mi = modes.indexOf(Prefs.notifMode);
            NotificationService.setMode(modes[(mi - 1 + modes.length) % modes.length]);
            ev.accepted = true;
            return;
        }
        const hist = NotificationService.history || [];
        const n = hist.length;
        if (ev.key === Qt.Key_D && (ev.modifiers & Qt.ShiftModifier)) {
            root.kbNavActive = true;
            NotificationService.clearAll();
            root.focusedIdx = 0;
            ev.accepted = true;
            return;
        }
        if (n <= 0)
            return;
        if (ev.key === Qt.Key_Down || ev.key === Qt.Key_J) {
            root.kbNavActive = true;
            root.focusedIdx = (root.focusedIdx + 1) % n;
            notifList.positionViewAtIndex(root.focusedIdx, ListView.Contain);
            ev.accepted = true;
        } else if (ev.key === Qt.Key_Up || ev.key === Qt.Key_K) {
            root.kbNavActive = true;
            root.focusedIdx = (root.focusedIdx - 1 + n) % n;
            notifList.positionViewAtIndex(root.focusedIdx, ListView.Contain);
            ev.accepted = true;
        } else if (ev.key === Qt.Key_Delete || (ev.key === Qt.Key_D && !(ev.modifiers & Qt.ShiftModifier))) {
            root.kbNavActive = true;
            const idx = Math.max(0, Math.min(n - 1, root.focusedIdx));
            const target = hist[idx];
            if (target)
                NotificationService.removeHistory(target.uid);
            root.focusedIdx = Math.max(0, Math.min(Math.max(0, NotificationService.history.length - 1), idx));
            ev.accepted = true;
        } else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter || ev.key === Qt.Key_Space) {
            root.kbNavActive = true;
            const idx = Math.max(0, Math.min(n - 1, root.focusedIdx));
            const target = hist[idx];
            if (target) {
                if (target.otpCode && target.otpCode !== "")
                    NotificationService.copyOtp(target.uid, target.otpCode);
                else if (target.actions && target.actions.length > 0)
                    NotificationService.invokeAction(target.uid, target.actions[0].id);
            }
            ev.accepted = true;
        }
    }

    Column {
        anchors.fill: parent
        spacing: 10

        // Header
        Item {
            width: parent.width
            height: 28

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Prefs.notifMode === "dnd" ? "󰂛" : (Prefs.notifMode === "panel" ? "󰂞" : "󰂚")
                    size: 16
                    color: Prefs.notifMode === "dnd" ? Theme.warning : (Prefs.notifMode === "panel" ? Theme.tertiary : Theme.accent)
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Notifications"
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.fs(15)
                    font.weight: Font.Bold
                    color: Theme.text
                }
            }

            Chip {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                icon: "󰎟"
                label: "Clear"
                fontSize: 11
                chipHeight: 26
                padX: 8
                onClicked: NotificationService.clearAll()
            }
        }

        // Delivery mode segmented switcher: Popups | Panel Only | DND
        Tabs {
            width: parent.width
            height: 32
            currentId: Prefs.notifMode
            tabs: [
                { id: "popups", label: "Popups",     icon: "󰂚" },
                { id: "panel",  label: "Panel Only", icon: "󰂞" },
                { id: "dnd",    label: "DND",        icon: "󰂛" }
            ]
            onSelected: (mode) => NotificationService.setMode(mode)
        }

        // Mode explanation hint
        Text {
            width: parent.width
            text: Prefs.notifMode === "popups"
                ? "Banners show on screen (auto-silenced in fullscreen games; 2FA codes pass)."
                : (Prefs.notifMode === "panel"
                    ? "On-screen banners hidden; alerts stay logged here."
                    : "Do Not Disturb active: banners and sounds muted.")
            font.family: Theme.fontSans
            font.pixelSize: Theme.fs(10)
            color: Theme.subtext
            elide: Text.ElideRight
        }

        // Empty state
        Card {
            visible: NotificationService.history.length === 0
            width: parent.width
            height: parent.height - 96
            padX: 16
            padY: 20

            Column {
                anchors.centerIn: parent
                spacing: 8

                Icon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Prefs.notifMode === "dnd" ? "󰂛" : (Prefs.notifMode === "panel" ? "󰂞" : "󰂚")
                    size: 28
                    color: Theme.subtext
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Prefs.notifMode === "dnd" ? "Do Not Disturb enabled"
                        : (Prefs.notifMode === "panel" ? "Silent on screen · No pending alerts" : "All caught up")
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.fs(13)
                    font.weight: Font.DemiBold
                    color: Theme.text
                }
            }
        }

        // Notification History ListView
        ListView {
            id: notifList
            visible: NotificationService.history.length > 0
            width: parent.width
            height: parent.height - 96
            clip: true
            spacing: 7
            boundsBehavior: Flickable.StopAtBounds
            model: NotificationService.history

            delegate: Card {
                id: notifCard
                required property var modelData
                required property int index
                readonly property bool kbFocused: root.kbNavActive && index === root.focusedIdx
                width: ListView.view.width
                padX: 11
                padY: 9
                border.width: notifCard.kbFocused ? 2 : 1
                border.color: notifCard.kbFocused ? Theme.accent : Theme.borderSoft

                Column {
                    width: parent.width
                    spacing: 5

                    Item {
                        width: parent.width
                        height: 16

                        Row {
                            anchors.left: parent.left
                            anchors.right: rmBtn.left
                            anchors.rightMargin: 6
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 6

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: notifCard.modelData.app || "System"
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.fs(10)
                                font.weight: Font.Bold
                                color: notifCard.modelData.critical ? Theme.error : Theme.accent
                                elide: Text.ElideRight
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "· " + NotificationService.formatAge(notifCard.modelData.ts)
                                font.family: Theme.fontMono
                                font.pixelSize: Theme.fs(9)
                                color: Theme.inkFaint
                            }
                        }

                        Icon {
                            id: rmBtn
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            text: "󰅖"
                            size: 12
                            color: Theme.subtext

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: NotificationService.removeHistory(notifCard.modelData.uid)
                            }
                        }
                    }

                    Text {
                        visible: !!notifCard.modelData.summary && notifCard.modelData.summary !== ""
                        width: parent.width
                        text: notifCard.modelData.summary || ""
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.fs(12)
                        font.weight: Font.Bold
                        color: Theme.text
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }

                    Text {
                        visible: !!notifCard.modelData.body && notifCard.modelData.body !== ""
                        width: parent.width
                        text: notifCard.modelData.body || ""
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.fs(11)
                        color: Theme.inkMuted
                        wrapMode: Text.WordWrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                    }

                    Flow {
                        visible: (notifCard.modelData.otpCode && notifCard.modelData.otpCode !== "")
                              || (notifCard.modelData.actions && notifCard.modelData.actions.length > 0)
                        width: parent.width
                        spacing: 6

                        Chip {
                            visible: !!notifCard.modelData.otpCode && notifCard.modelData.otpCode !== ""
                            icon: "󰆏"
                            label: "Copy " + (notifCard.modelData.otpCode || "")
                            active: true
                            chipHeight: 24
                            fontSize: 10
                            padX: 8
                            onClicked: NotificationService.copyOtp(notifCard.modelData.uid, notifCard.modelData.otpCode)
                        }

                        Repeater {
                            model: notifCard.modelData.actions || []

                            Chip {
                                required property var modelData
                                label: modelData.text
                                chipHeight: 24
                                fontSize: 10
                                padX: 8
                                onClicked: NotificationService.invokeAction(notifCard.modelData.uid, modelData.id)
                            }
                        }
                    }
                }
            }
        }
    }
}
