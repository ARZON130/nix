import QtQuick
import ".."

// Circular hardware gauge (inspired by Lucid CcGauge) for CPU, RAM, Disk and GPU/Temp.
Item {
    id: root

    property int percent: 0
    property string valueText: ""
    property string label: ""
    property string detail: ""
    property string icon: ""
    property color ringColor: Theme.accent
    property int ringSize: 64
    property int strokeWidth: 5

    readonly property int clampedPct: Math.max(0, Math.min(100, root.percent))
    property real animatedPct: root.clampedPct

    Behavior on animatedPct {
        NumberAnimation { duration: Theme.animEnter; easing.type: Easing.OutCubic }
    }

    function repaint() {
        if (root.visible && root.width > 0 && root.height > 0)
            gaugeCanvas.requestPaint();
    }

    onVisibleChanged: root.repaint()
    onAnimatedPctChanged: root.repaint()
    onRingColorChanged: root.repaint()
    onRingSizeChanged: root.repaint()

    Connections {
        target: Theme
        function onRecoloured() { root.repaint(); }
    }

    implicitWidth: Math.max(root.ringSize + 10, labelText.implicitWidth + 6)
    implicitHeight: root.ringSize + 32

    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 4

        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: root.ringSize
            height: root.ringSize

            Canvas {
                id: gaugeCanvas
                anchors.fill: parent
                antialiasing: true

                onPaint: {
                    const ctx = getContext("2d");
                    ctx.reset();
                    const cx = width / 2;
                    const cy = height / 2;
                    const r = Math.min(cx, cy) - root.strokeWidth / 2 - 1;
                    const start = -Math.PI / 2;
                    const sweep = (Math.max(0, Math.min(100, root.animatedPct)) / 100) * Math.PI * 2;

                    ctx.lineWidth = root.strokeWidth;
                    ctx.lineCap = "round";

                    ctx.beginPath();
                    ctx.strokeStyle = Theme.bgTrack;
                    ctx.arc(cx, cy, r, 0, Math.PI * 2, false);
                    ctx.stroke();

                    if (sweep > 0.01) {
                        ctx.beginPath();
                        ctx.strokeStyle = root.ringColor;
                        ctx.arc(cx, cy, r, start, start + sweep, false);
                        ctx.stroke();
                    }
                }
            }

            Column {
                anchors.centerIn: parent
                spacing: 0

                Icon {
                    visible: root.icon !== ""
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.icon
                    size: 12
                    color: root.ringColor
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.valueText !== "" ? root.valueText : (root.clampedPct + "%")
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    color: Theme.text
                }
            }
        }

        Text {
            id: labelText
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.label
            font.family: Theme.fontFamily
            font.pixelSize: 11
            font.weight: Font.DemiBold
            color: Theme.text
        }

        Text {
            visible: root.detail !== ""
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.detail
            font.family: Theme.fontFamily
            font.pixelSize: 10
            color: Theme.subtext
        }
    }
}
