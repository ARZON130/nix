import QtQuick
import QtQuick.Effects
import ".."

// Magnified circular pixel loupe + real-time eyedropper probe over a frozen screenshot Item.
// Uses nearest-neighbor ShaderEffectSource magnification, circular MultiEffect masking (Qt 6.11),
// hairline pixel grid, adaptive double-ring reticle, and a throttled 1x1 pixel sampler for #HEX + RGB.
Item {
    id: root

    property Item sourceItem: null
    property real cx: 0
    property real cy: 0
    property bool active: false
    property bool colorMode: false
    property int sourceWidth: 1920
    property int sourceHeight: 1080

    readonly property int cells: root.colorMode ? 15 : 11
    readonly property int cellSize: root.colorMode ? 10 : 10
    readonly property int lensSize: root.cells * root.cellSize
    readonly property int half: Math.floor(root.cells / 2)

    property color pickedColor: "#000000"
    property string hexString: "#000000"
    property string rgbString: "rgb(0, 0, 0)"
    property int pickedR: 0
    property int pickedG: 0
    property int pickedB: 0
    property bool hasSample: false

    property bool _busy: false
    property string _lastKey: ""
    property var _pendingQueue: []

    readonly property bool lightPick: root.hasSample
        && (0.299 * root.pickedColor.r + 0.587 * root.pickedColor.g + 0.114 * root.pickedColor.b) > 0.58

    width: Math.max(root.lensSize, readoutPill.width)
    height: root.lensSize + 10 + readoutPill.height + (hintPill.visible ? (4 + hintPill.height) : 0)
    visible: root.active && root.sourceItem !== null

    function _toHexByte(n) {
        const clamped = Math.max(0, Math.min(255, Math.round(n)));
        return (clamped < 16 ? "0" : "") + clamped.toString(16).toUpperCase();
    }

    function _key(px, py) {
        return Math.floor(px) + "," + Math.floor(py);
    }

    // Immediate exact pixel read for click-to-copy (callback receives { hex, rgb, r, g, b })
    function sampleAt(px, py, cb) {
        if (!root.sourceItem) {
            if (cb)
                cb({ hex: root.hexString, rgb: root.rgbString, r: root.pickedR, g: root.pickedG, b: root.pickedB });
            return;
        }
        root._pendingQueue.push({ x: px, y: py, cb: cb });
        root._pump();
    }

    function _pump() {
        if (root._busy || !root.sourceItem)
            return;

        let job = null;
        if (root._pendingQueue.length > 0) {
            job = root._pendingQueue.shift();
        } else if (root.active && root.colorMode) {
            const curKey = root._key(root.cx, root.cy);
            if (curKey !== root._lastKey)
                job = { x: root.cx, y: root.cy, cb: null };
        }
        if (!job)
            return;

        const sx = Math.max(0, Math.min(Math.max(0, root.sourceWidth - 1), Math.floor(job.x)));
        const sy = Math.max(0, Math.min(Math.max(0, root.sourceHeight - 1), Math.floor(job.y)));
        const key = sx + "," + sy;

        root._busy = true;
        probeSource.sourceRect = Qt.rect(sx, sy, 1, 1);

        const ok = probeSource.grabToImage(function(res) {
            if (!res) {
                root._finish(null, key, job.cb);
                return;
            }
            probeReader.job = { url: res.url, key: key, cb: job.cb, keep: res };
            probeReader.loadImage(res.url);
            if (probeReader.isImageLoaded(res.url))
                probeReader.requestPaint();
        }, Qt.size(1, 1));

        if (!ok)
            root._finish(null, key, job.cb);
    }

    function _finish(sample, key, cb) {
        root._busy = false;
        if (sample) {
            root._lastKey = key;
            root.pickedR = sample.r;
            root.pickedG = sample.g;
            root.pickedB = sample.b;
            root.hexString = sample.hex;
            root.rgbString = sample.rgb;
            root.pickedColor = sample.hex;
            root.hasSample = true;
        }
        if (cb) {
            cb(sample || {
                hex: root.hexString,
                rgb: root.rgbString,
                r: root.pickedR,
                g: root.pickedG,
                b: root.pickedB
            });
        }
        root._pump();
    }

    onCxChanged: if (root.active && root.colorMode) probePace.start()
    onCyChanged: if (root.active && root.colorMode) probePace.start()
    onActiveChanged: {
        if (root.active && root.colorMode) {
            root._lastKey = "";
            root._pump();
        }
    }
    onColorModeChanged: {
        if (root.active && root.colorMode) {
            root._lastKey = "";
            root._pump();
        }
    }

    Timer {
        id: probePace
        interval: 16
        repeat: false
        onTriggered: root._pump()
    }

    // Hidden 1x1 ShaderEffectSource + Canvas pixel reader
    ShaderEffectSource {
        id: probeSource
        width: 1
        height: 1
        opacity: 0
        sourceItem: root.sourceItem
        live: root.active && root.colorMode
        smooth: false
        mipmap: false
        textureSize: Qt.size(1, 1)
    }

    Canvas {
        id: probeReader
        property var job: null
        width: 1
        height: 1
        visible: false
        renderStrategy: Canvas.Immediate
        onImageLoaded: requestPaint()
        onPaint: {
            const j = probeReader.job;
            if (!j || !probeReader.isImageLoaded(j.url))
                return;
            probeReader.job = null;
            const ctx = getContext("2d");
            ctx.clearRect(0, 0, 1, 1);
            ctx.drawImage(j.url, 0, 0, 1, 1);
            const d = ctx.getImageData(0, 0, 1, 1).data;
            probeReader.unloadImage(j.url);
            const r = d[0];
            const g = d[1];
            const b = d[2];
            const hex = "#" + root._toHexByte(r) + root._toHexByte(g) + root._toHexByte(b);
            const rgb = "rgb(" + r + ", " + g + ", " + b + ")";
            root._finish({ hex: hex, rgb: rgb, r: r, g: g, b: b }, j.key, j.cb);
        }
    }

    // Circular magnified pixel lens
    Item {
        id: lensWrap
        anchors.horizontalCenter: parent.horizontalCenter
        y: 0
        width: root.lensSize
        height: root.lensSize

        Item {
            id: lensContent
            anchors.fill: parent
            visible: false
            layer.enabled: true

            Rectangle {
                anchors.fill: parent
                color: Theme.surface
            }

            ShaderEffectSource {
                anchors.fill: parent
                sourceItem: root.sourceItem
                live: root.visible
                smooth: false
                mipmap: false
                sourceRect: Qt.rect(
                    Math.floor(root.cx) - root.half,
                    Math.floor(root.cy) - root.half,
                    root.cells,
                    root.cells
                )
            }

            // Hairline pixel grid
            Repeater {
                model: root.cells - 1
                Rectangle {
                    required property int index
                    x: (index + 1) * root.cellSize
                    y: 0
                    width: 1
                    height: root.lensSize
                    color: Theme.alpha("#000000", 0.16)
                }
            }

            Repeater {
                model: root.cells - 1
                Rectangle {
                    required property int index
                    x: 0
                    y: (index + 1) * root.cellSize
                    width: root.lensSize
                    height: 1
                    color: Theme.alpha("#000000", 0.16)
                }
            }

            // Center pixel double-ring reticle (visible on both light and dark pixels)
            Rectangle {
                x: root.half * root.cellSize - 2
                y: root.half * root.cellSize - 2
                width: root.cellSize + 4
                height: root.cellSize + 4
                radius: 2
                color: "transparent"
                border.width: 2
                border.color: root.lightPick ? "#000000" : "#ffffff"

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: -1
                    radius: 3
                    color: "transparent"
                    border.width: 1
                    border.color: root.lightPick ? Theme.alpha("#ffffff", 0.78) : Theme.alpha("#000000", 0.62)
                }
            }
        }

        Rectangle {
            id: circleMask
            anchors.fill: parent
            radius: Math.round(root.lensSize / 2)
            color: "#ffffff"
            layer.enabled: true
            layer.smooth: true
            visible: false
        }

        MultiEffect {
            anchors.fill: parent
            source: lensContent
            maskEnabled: true
            maskSource: circleMask
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
        }

        // Outer lens border ring
        Rectangle {
            anchors.fill: parent
            radius: Math.round(root.lensSize / 2)
            color: "transparent"
            border.width: 2
            border.color: root.colorMode ? Theme.accent : Theme.accentBorder
        }
    }

    // Readout pill (#HEX + RGB in Color Mode, X, Y coordinates in Selection Assist Mode)
    Rectangle {
        id: readoutPill
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.lensSize + 8
        width: readoutRow.implicitWidth + 18
        height: 28
        radius: Theme.radiusPill
        color: Theme.alpha(Theme.surfaceContainer, 0.94)
        border.width: 1
        border.color: root.colorMode ? Theme.accentBorder : Theme.borderSoft

        Row {
            id: readoutRow
            anchors.centerIn: parent
            spacing: 7

            Rectangle {
                visible: root.colorMode
                anchors.verticalCenter: parent.verticalCenter
                width: 16
                height: 16
                radius: 8
                color: root.pickedColor
                border.width: 1
                border.color: Theme.alpha(Theme.text, 0.35)
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: root.colorMode
                    ? root.hexString
                    : (Math.round(root.cx) + ", " + Math.round(root.cy))
                font.family: Theme.fontMono
                font.pixelSize: 12
                font.weight: Font.Bold
                color: Theme.text
            }

            Text {
                visible: root.colorMode
                anchors.verticalCenter: parent.verticalCenter
                text: root.rgbString
                font.family: Theme.fontMono
                font.pixelSize: 11
                color: Theme.subtext
            }
        }
    }

    // Subtle click hint in Color Picker mode
    Rectangle {
        id: hintPill
        visible: root.colorMode
        anchors.horizontalCenter: parent.horizontalCenter
        y: readoutPill.y + readoutPill.height + 4
        width: hintTxt.implicitWidth + 14
        height: 20
        radius: Theme.radiusPill
        color: Theme.alpha(Theme.surfaceContainer, 0.86)
        border.width: 1
        border.color: Theme.borderSoft

        Text {
            id: hintTxt
            anchors.centerIn: parent
            text: "LMB: HEX  ·  RMB: RGB"
            font.family: Theme.fontFamily
            font.pixelSize: 10
            font.weight: Font.Medium
            color: Theme.subtext
        }
    }
}
