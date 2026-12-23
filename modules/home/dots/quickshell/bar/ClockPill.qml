import QtQuick
import ".."
import "../ui"

Pill {
    id: root

    property date now: new Date()
    signal toggleClock()

    function pad2(n) {
        return n < 10 ? ("0" + n) : String(n);
    }

    readonly property string timeStr: {
        const d = root.now;
        const h24 = d.getHours();
        const m = root.pad2(d.getMinutes());
        const s = root.pad2(d.getSeconds());
        if (Prefs.clock24h)
            return Prefs.clockSeconds ? (root.pad2(h24) + ":" + m + ":" + s) : (root.pad2(h24) + ":" + m);
        const h12 = h24 % 12 === 0 ? 12 : h24 % 12;
        const ampm = h24 >= 12 ? "PM" : "AM";
        return (Prefs.clockSeconds ? (root.pad2(h12) + ":" + m + ":" + s) : (root.pad2(h12) + ":" + m)) + " " + ampm;
    }

    readonly property string dateStr: {
        const days = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
        const months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
        const d = root.now;
        if (Prefs.clockDateFormat === "d_mmm")
            return d.getDate() + " " + months[d.getMonth()];
        if (Prefs.clockDateFormat === "dmy")
            return root.pad2(d.getDate()) + "/" + root.pad2(d.getMonth() + 1) + "/" + d.getFullYear();
        return days[d.getDay()] + " " + root.pad2(d.getDate()) + "/" + root.pad2(d.getMonth() + 1);
    }

    Timer {
        interval: 1000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: root.now = new Date()
    }

    horizontalPadding: 14
    interactive: true
    onClicked: root.toggleClock()

    Row {
        spacing: 8

        Icon {
            anchors.verticalCenter: parent.verticalCenter
            text: "󰥔"
            size: 14
            color: Theme.accent
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: root.timeStr
            font.family: Theme.fontFamily
            font.pixelSize: 13
            font.weight: Font.Bold
            color: Theme.text
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: "·"
            font.family: Theme.fontFamily
            font.pixelSize: 12
            color: Theme.accent
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: root.dateStr
            font.family: Theme.fontFamily
            font.pixelSize: 12
            font.weight: Font.Medium
            color: Theme.secondary
        }
    }
}
