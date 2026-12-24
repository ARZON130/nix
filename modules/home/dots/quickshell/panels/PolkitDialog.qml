import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Polkit
import ".."
import "../ui"
import "../services"

// Native Quickshell.Services.Polkit authentication agent styled in Material 3 Glass.
// Stays registered silently in background; maps its Overlay window strictly while an
// authentication flow is active, releasing focus immediately on submit/cancel.
Item {
    id: root

    readonly property bool registered: polkitAgent.isRegistered
    readonly property bool dialogVisible: polkitAgent.isActive && !root.dismissed

    property bool dismissed: false
    property bool submitted: false
    property bool showPassword: false
    property bool errorFlash: false
    property string errorText: ""
    property string messageText: ""
    property string promptText: "Password:"
    property bool responseRequired: false
    property bool responseVisible: false
    property int shakeOffset: 0

    readonly property var targetScreenObj: {
        const list = Quickshell.screens || [];
        const focused = HyprService.focusedMonitorName;
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].name === focused)
                return list[i];
        }
        return list.length > 0 ? list[0] : null;
    }

    function resetState() {
        root.submitted = false;
        root.showPassword = false;
        root.errorFlash = false;
        root.errorText = "";
        root.messageText = "";
        root.promptText = "Password:";
        root.responseRequired = false;
        root.responseVisible = false;
        passInput.text = "";
    }

    function syncFromFlow() {
        const flow = polkitAgent.flow;
        if (!flow)
            return;
        root.messageText = String(flow.message || "Authentication is required to perform this action.").trim();
        const rawPrompt = String(flow.inputPrompt || "Password:").trim();
        root.promptText = rawPrompt !== "" ? rawPrompt : "Password:";
        root.responseRequired = !!flow.isResponseRequired;
        root.responseVisible = !!flow.responseVisible;
        if (root.responseRequired)
            root.submitted = false;
        if (flow.supplementaryMessage && String(flow.supplementaryMessage).trim() !== "")
            root.errorText = String(flow.supplementaryMessage).trim();
    }

    function submitAuth() {
        const flow = polkitAgent.flow;
        if (!flow || !flow.isResponseRequired || root.submitted)
            return;
        root.submitted = true;
        root.errorFlash = false;
        root.errorText = "";
        const val = passInput.text;
        passInput.text = "";
        flow.submit(val);
    }

    function cancelAuth() {
        const flow = polkitAgent.flow;
        root.dismissed = true;
        root.resetState();
        if (flow)
            flow.cancelAuthenticationRequest();
    }

    function triggerFailure() {
        root.submitted = false;
        root.errorFlash = true;
        if (root.errorText === "")
            root.errorText = "Authentication failed. Please try again.";
        passInput.text = "";
        errorClearTimer.restart();
        shakeAnim.restart();
        focusTimer.restart();
    }

    PolkitAgent {
        id: polkitAgent
        path: "/org/arzon/PolkitAgent"

        onAuthenticationRequestStarted: {
            root.dismissed = false;
            root.resetState();
            root.syncFromFlow();
            focusTimer.restart();
        }

        onIsActiveChanged: {
            if (isActive) {
                root.syncFromFlow();
                focusTimer.restart();
            } else {
                root.dismissed = false;
                root.resetState();
            }
        }
    }

    Connections {
        target: polkitAgent.flow

        function onIsResponseRequiredChanged() {
            root.syncFromFlow();
            if (polkitAgent.flow && polkitAgent.flow.isResponseRequired)
                focusTimer.restart();
        }
        function onInputPromptChanged() { root.syncFromFlow(); }
        function onResponseVisibleChanged() { root.syncFromFlow(); }
        function onSupplementaryMessageChanged() { root.syncFromFlow(); }

        function onAuthenticationFailed() {
            root.syncFromFlow();
            root.triggerFailure();
        }
        function onAuthenticationSucceeded() {
            root.dismissed = true;
            root.resetState();
        }
        function onAuthenticationRequestCancelled() {
            root.dismissed = true;
            root.resetState();
        }
    }

    Timer {
        id: focusTimer
        interval: 35
        repeat: false
        onTriggered: {
            if (root.dialogVisible)
                passInput.forceActiveFocus();
        }
    }

    Timer {
        id: errorClearTimer
        interval: 2200
        repeat: false
        onTriggered: root.errorFlash = false
    }

    SequentialAnimation {
        id: shakeAnim
        NumberAnimation { target: root; property: "shakeOffset"; to: -9; duration: 40; easing.type: Easing.OutQuad }
        NumberAnimation { target: root; property: "shakeOffset"; to: 9; duration: 50; easing.type: Easing.InOutQuad }
        NumberAnimation { target: root; property: "shakeOffset"; to: -5; duration: 45; easing.type: Easing.InOutQuad }
        NumberAnimation { target: root; property: "shakeOffset"; to: 0; duration: 45; easing.type: Easing.OutQuad }
    }

    PanelWindow {
        id: win

        Binding {
            target: win
            property: "screen"
            value: root.targetScreenObj
            when: root.targetScreenObj !== null
        }

        visible: root.dialogVisible
        color: "transparent"

        WlrLayershell.namespace: "arzon-qs-polkit"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.keyboardFocus: root.dialogVisible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusiveZone: 0

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        // Subtle dimmed scrim
        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.48)
        }

        // Centered Material 3 Glass authentication card
        Rectangle {
            id: card
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: root.shakeOffset
            width: 384
            height: cardCol.implicitHeight + 36
            radius: Theme.radius + 4
            color: Theme.alpha(Theme.mix(Theme.surfaceContainer, Theme.primaryContainer, 0.08), 0.96)
            border.width: 1
            border.color: root.errorFlash ? Theme.error : Theme.pillBorder

            Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

            Column {
                id: cardCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 18
                spacing: 12

                // Header
                Row {
                    width: parent.width
                    spacing: 11

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 38
                        height: 38
                        radius: 19
                        color: root.errorFlash ? Theme.alpha(Theme.error, 0.22) : Theme.accentTint
                        border.width: 1
                        border.color: root.errorFlash ? Theme.error : Theme.accentBorder

                        Icon {
                            anchors.centerIn: parent
                            text: "󰌾"
                            size: 18
                            color: root.errorFlash ? Theme.error : Theme.accent
                        }
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 50
                        spacing: 2

                        Text {
                            width: parent.width
                            text: "Authentication Required"
                            font.family: Theme.fontSans
                            font.pixelSize: 15
                            font.weight: Font.Bold
                            color: Theme.text
                            elide: Text.ElideRight
                        }

                        Text {
                            width: parent.width
                            text: "PolicyKit privilege escalation"
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            color: Theme.inkMuted
                            elide: Text.ElideRight
                        }
                    }
                }

                // Action message
                Text {
                    width: parent.width
                    text: root.messageText || "Enter your password to authorize this action."
                    font.family: Theme.fontSans
                    font.pixelSize: 12
                    color: Theme.text
                    wrapMode: Text.WordWrap
                    maximumLineCount: 4
                    elide: Text.ElideRight
                }

                // Password field
                Rectangle {
                    width: parent.width
                    height: 40
                    radius: Theme.radiusSm
                    color: Theme.alpha(Theme.surfaceLow, 0.92)
                    border.width: 1
                    border.color: root.errorFlash ? Theme.error : (passInput.activeFocus ? Theme.accent : Theme.borderSoft)

                    Item {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 8

                        TextInput {
                            id: passInput
                            anchors.left: parent.left
                            anchors.right: eyeBtn.left
                            anchors.rightMargin: 6
                            anchors.verticalCenter: parent.verticalCenter
                            font.family: Theme.fontSans
                            font.pixelSize: 13
                            color: Theme.text
                            selectionColor: Theme.accent
                            selectedTextColor: Theme.fgAccent
                            echoMode: (root.responseVisible || root.showPassword) ? TextInput.Normal : TextInput.Password
                            enabled: !root.submitted
                            clip: true

                            Keys.onPressed: (ev) => {
                                if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) {
                                    root.submitAuth();
                                    ev.accepted = true;
                                } else if (ev.key === Qt.Key_Escape) {
                                    root.cancelAuth();
                                    ev.accepted = true;
                                }
                            }

                            Text {
                                visible: passInput.text === ""
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width
                                text: root.submitted ? "Verifying..." : root.promptText
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                color: Theme.inkFaint
                                elide: Text.ElideRight
                            }
                        }

                        Rectangle {
                            id: eyeBtn
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            width: 26
                            height: 26
                            radius: 6
                            color: eyeMa.containsMouse ? Theme.bgHover : "transparent"

                            Icon {
                                anchors.centerIn: parent
                                text: root.showPassword ? "󰈉" : "󰈈"
                                size: 14
                                color: Theme.subtext
                            }

                            MouseArea {
                                id: eyeMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.showPassword = !root.showPassword
                            }
                        }
                    }
                }

                // Error feedback banner
                Text {
                    visible: root.errorText !== ""
                    width: parent.width
                    text: root.errorText
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    color: Theme.error
                    wrapMode: Text.WordWrap
                }

                // Footer action buttons
                Row {
                    width: parent.width
                    spacing: 8

                    readonly property int btnW: Math.floor((width - 8) / 2)

                    Chip {
                        width: parent.btnW
                        icon: "󰅖"
                        label: "Cancel"
                        chipHeight: 34
                        fontSize: 12
                        onClicked: root.cancelAuth()
                    }

                    Chip {
                        width: parent.btnW
                        icon: "󰄬"
                        label: root.submitted ? "Verifying..." : "Authenticate"
                        active: !root.submitted
                        chipHeight: 34
                        fontSize: 12
                        onClicked: root.submitAuth()
                    }
                }
            }
        }
    }
}
