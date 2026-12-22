import QtQuick
import Quickshell
import ".."
import "../ui"

// Fast native DesktopEntries app launcher grid inside the unified bottom drawer.
Item {
    id: root

    property string query: ""
    property int selectedIndex: 0

    signal launched()

    readonly property var filteredApps: {
        const raw = DesktopEntries.applications ? DesktopEntries.applications.values : [];
        const q = root.query.trim().toLowerCase();
        const out = [];
        for (let i = 0; i < raw.length; i++) {
            const e = raw[i];
            if (!e || e.noDisplay)
                continue;
            const name = String(e.name || "");
            if (name === "")
                continue;
            if (q !== "") {
                const hay = (name + " " + String(e.comment || "") + " " + String(e.genericName || "") + " " + String(e.execString || "")).toLowerCase();
                if (hay.indexOf(q) === -1)
                    continue;
            }
            out.push(e);
        }
        out.sort((a, b) => {
            const an = String(a.name || "").toLowerCase();
            const bn = String(b.name || "").toLowerCase();
            if (q !== "") {
                const as = an.indexOf(q) === 0 ? 0 : 1;
                const bs = bn.indexOf(q) === 0 ? 0 : 1;
                if (as !== bs) return as - bs;
            }
            return an.localeCompare(bn);
        });
        return out.slice(0, 60);
    }

    onQueryChanged: root.selectedIndex = 0

    function moveSelection(delta) {
        const n = root.filteredApps.length;
        if (n <= 0)
            return;
        root.selectedIndex = (root.selectedIndex + delta + n) % n;
        appGrid.positionViewAtIndex(root.selectedIndex, GridView.Contain);
    }

    function launchSelected() {
        if (root.filteredApps.length <= 0)
            return;
        const idx = Math.max(0, Math.min(root.filteredApps.length - 1, root.selectedIndex));
        const entry = root.filteredApps[idx];
        if (entry) {
            entry.execute();
            root.launched();
        }
    }

    Text {
        visible: root.filteredApps.length === 0
        anchors.centerIn: parent
        text: "No applications matching \"" + root.query + "\""
        font.family: Theme.fontFamily
        font.pixelSize: 13
        color: Theme.subtext
    }

    GridView {
        id: appGrid
        anchors.fill: parent
        clip: true
        cellWidth: Math.max(170, Math.floor(width / 4))
        cellHeight: 58
        boundsBehavior: Flickable.StopAtBounds
        model: root.filteredApps

        delegate: Item {
            required property var modelData
            required property int index

            width: appGrid.cellWidth
            height: appGrid.cellHeight

            readonly property bool isSelected: index === root.selectedIndex
            readonly property bool isHighlighted: isSelected || appMa.containsMouse

            Rectangle {
                anchors.fill: parent
                anchors.margins: 4
                radius: Theme.radiusSm
                color: isHighlighted ? Theme.accentTint : Theme.alpha(Theme.surfaceHigh, 0.42)
                border.width: 1
                border.color: isHighlighted ? Theme.accent : Theme.borderSoft

                Row {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    spacing: 10

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 34
                        height: 34
                        radius: Theme.radiusSm
                        color: Theme.alpha(Theme.surfaceLow, 0.85)

                        Image {
                            id: appIcon
                            anchors.centerIn: parent
                            width: 24
                            height: 24
                            source: modelData.icon ? Quickshell.iconPath(modelData.icon, true) : ""
                            asynchronous: true
                            smooth: true
                        }

                        Icon {
                            anchors.centerIn: parent
                            visible: appIcon.status !== Image.Ready
                            text: "󰣆"
                            size: 16
                            color: Theme.accent
                        }
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 46
                        spacing: 1

                        Text {
                            width: parent.width
                            text: modelData.name || ""
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            font.weight: isHighlighted ? Font.Bold : Font.DemiBold
                            color: isHighlighted ? Theme.accent : Theme.text
                            elide: Text.ElideRight
                        }

                        Text {
                            visible: !!modelData.comment && modelData.comment !== ""
                            width: parent.width
                            text: modelData.comment || ""
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            color: Theme.subtext
                            elide: Text.ElideRight
                        }
                    }
                }

                MouseArea {
                    id: appMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: root.selectedIndex = index
                    onClicked: {
                        modelData.execute();
                        root.launched();
                    }
                }
            }
        }
    }
}
