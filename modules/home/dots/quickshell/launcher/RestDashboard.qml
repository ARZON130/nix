import QtQuick
import ".."
import "../ui"
import "../services"

// Clean zero-query Rest Dashboard shown inside CommandPalette when search is empty.
// Card 1: Greeting + Clock + Weather & Solar Horizon Arc.
// Card 2: Spacious 68px Now Playing card (when media player is active).
Column {
    id: root

    readonly property date now: ClockService.date
    readonly property string greeting: {
        const h = root.now.getHours();
        if (h < 5) return "Good night";
        if (h < 12) return "Good morning";
        if (h < 18) return "Good afternoon";
        return "Good evening";
    }

    function pad2(n) { return (n < 10 ? "0" : "") + n; }

    readonly property string timeStr: {
        const h24 = root.now.getHours();
        const m = root.pad2(root.now.getMinutes());
        if (Prefs.clock24h)
            return root.pad2(h24) + ":" + m;
        const h12 = h24 % 12 === 0 ? 12 : h24 % 12;
        return root.pad2(h12) + ":" + m + (h24 >= 12 ? " PM" : " AM");
    }

    readonly property string dateStr: {
        const days = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
        const months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"];
        return days[root.now.getDay()] + ", " + months[root.now.getMonth()] + " " + root.now.getDate();
    }

    readonly property int dayOfYear: {
        const start = new Date(root.now.getFullYear(), 0, 0);
        const diff = (root.now - start) + ((start.getTimezoneOffset() - root.now.getTimezoneOffset()) * 60000);
        return Math.max(1, Math.floor(diff / 86400000));
    }
    readonly property int daysInYear: {
        const y = root.now.getFullYear();
        return ((y % 4 === 0 && y % 100 !== 0) || (y % 400 === 0)) ? 366 : 365;
    }
    readonly property int isoWeek: {
        const d = new Date(Date.UTC(root.now.getFullYear(), root.now.getMonth(), root.now.getDate()));
        const dayNum = d.getUTCDay() || 7;
        d.setUTCDate(d.getUTCDate() + 4 - dayNum);
        const yearStart = new Date(Date.UTC(d.getUTCFullYear(), 0, 1));
        return Math.ceil((((d - yearStart) / 86400000) + 1) / 7);
    }
    readonly property real dayFrac: (root.now.getHours() * 3600 + root.now.getMinutes() * 60 + root.now.getSeconds()) / 86400.0
    readonly property int dayPct: Math.round(root.dayFrac * 100)
    readonly property string dayLeftStr: {
        const leftMin = Math.max(0, 1440 - (root.now.getHours() * 60 + root.now.getMinutes()));
        const lh = Math.floor(leftMin / 60);
        const lm = leftMin % 60;
        return lh > 0 ? (lh + "h " + lm + "m left") : (lm + "m left");
    }
    readonly property var solar: ({ isDay: true, frac: root.dayFrac })

    spacing: 12

    // === CARD 1: HERO GREETING + CLOCK + WEATHER & SOLAR HORIZON ARC ===
    Rectangle {
        width: parent.width
        height: 122
        radius: Theme.radius
        color: Theme.alpha(Theme.surfaceLow, 0.86)
        border.width: 1
        border.color: Theme.borderSoft
        clip: true

        // Subtle top sheen
        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 16
            anchors.rightMargin: 16
            y: 1
            height: 1
            color: Theme.alpha(Theme.text, 0.08)
        }

        // Solar Horizon Arc painted across the bottom band
        Canvas {
            id: solarCanvas
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 46

            readonly property real frac: root.solar.frac
            readonly property bool isDay: root.solar.isDay
            readonly property color phaseCol: isDay ? Theme.accent : Theme.secondary

            onFracChanged: requestPaint()
            onIsDayChanged: requestPaint()
            onWidthChanged: requestPaint()
            onVisibleChanged: if (visible) requestPaint()

            Connections {
                target: Theme
                function onRecoloured() { solarCanvas.requestPaint(); }
            }

            function rgba(c, a) {
                return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255) + "," + a + ")";
            }

            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                const w = width;
                const h = height;
                if (w <= 12 || h <= 8)
                    return;

                const padX = 16;
                const span = w - padX * 2;
                const baseY = h - 10;
                const arcH = h - 22;
                const steps = 64;

                function arcY(u) {
                    return baseY - Math.sin(u * Math.PI) * arcH;
                }

                const curU = Math.max(0.02, Math.min(0.98, solarCanvas.frac));
                const nodeX = padX + span * curU;
                const nodeY = arcY(curU);

                const grad = ctx.createLinearGradient(0, baseY - arcH, 0, h);
                grad.addColorStop(0, solarCanvas.rgba(solarCanvas.phaseCol, 0.24));
                grad.addColorStop(1, solarCanvas.rgba(solarCanvas.phaseCol, 0.02));
                ctx.beginPath();
                ctx.moveTo(padX, h);
                for (let i = 0; i <= steps; i++) {
                    const u = (i / steps) * curU;
                    ctx.lineTo(padX + span * u, arcY(u));
                }
                ctx.lineTo(nodeX, h);
                ctx.closePath();
                ctx.fillStyle = grad;
                ctx.fill();

                ctx.beginPath();
                ctx.strokeStyle = solarCanvas.rgba(Theme.subtext, 0.28);
                ctx.lineWidth = 1.5;
                if (typeof ctx.setLineDash === "function")
                    ctx.setLineDash([4, 4]);
                for (let j = 0; j <= steps; j++) {
                    const u = curU + (1 - curU) * (j / steps);
                    const x = padX + span * u;
                    const y = arcY(u);
                    if (j === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y);
                }
                ctx.stroke();
                if (typeof ctx.setLineDash === "function")
                    ctx.setLineDash([]);

                ctx.beginPath();
                ctx.strokeStyle = solarCanvas.rgba(solarCanvas.phaseCol, 0.92);
                ctx.lineWidth = 2.0;
                ctx.lineCap = "round";
                for (let k = 0; k <= steps; k++) {
                    const u = (k / steps) * curU;
                    const x = padX + span * u;
                    const y = arcY(u);
                    if (k === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y);
                }
                ctx.stroke();

                const glow = ctx.createRadialGradient(nodeX, nodeY, 0, nodeX, nodeY, 13);
                glow.addColorStop(0, solarCanvas.rgba(solarCanvas.phaseCol, 0.55));
                glow.addColorStop(1, solarCanvas.rgba(solarCanvas.phaseCol, 0.0));
                ctx.fillStyle = glow;
                ctx.beginPath();
                ctx.arc(nodeX, nodeY, 13, 0, Math.PI * 2);
                ctx.fill();

                ctx.fillStyle = solarCanvas.rgba(solarCanvas.phaseCol, 1.0);
                ctx.beginPath();
                ctx.arc(nodeX, nodeY, 4.5, 0, Math.PI * 2);
                ctx.fill();
            }
        }

        // Left: Greeting + Clock + Date
        Column {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.leftMargin: 16
            anchors.topMargin: 12
            spacing: 4

            Text {
                text: root.greeting.toUpperCase()
                font.family: Theme.fontSans
                font.pixelSize: 10
                font.weight: Font.Bold
                font.letterSpacing: 1.2
                color: Theme.accent
            }

            Row {
                spacing: 10

                Text {
                    id: clockText
                    text: root.timeStr
                    font.family: Theme.fontMono
                    font.pixelSize: 28
                    font.weight: Font.Bold
                    color: Theme.text
                }

                Text {
                    id: dateInline
                    anchors.baseline: clockText.baseline
                    text: root.dateStr
                    font.family: Theme.fontSans
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: Theme.inkMuted
                }
            }
        }

        // Right: Local Day Horizon Glance (100% offline)
        Column {
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.rightMargin: 16
            anchors.topMargin: 14
            spacing: 4

            Rectangle {
                anchors.right: parent.right
                height: 20
                width: Math.round(restWeekTxt.implicitWidth) + 14
                radius: Theme.radiusPill
                color: Theme.accentTint
                border.width: 1
                border.color: Theme.accentBorder

                Text {
                    id: restWeekTxt
                    anchors.centerIn: parent
                    text: "W" + root.isoWeek + " · Day " + root.dayOfYear + "/" + root.daysInYear
                    font.family: Theme.fontMono
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    color: Theme.accent
                }
            }

            Text {
                anchors.right: parent.right
                text: root.dayLeftStr
                font.family: Theme.fontMono
                font.pixelSize: 13
                font.weight: Font.Bold
                color: Theme.text
            }

            Text {
                anchors.right: parent.right
                text: root.dayPct + "% of day"
                font.family: Theme.fontSans
                font.pixelSize: 10
                color: Theme.inkFaint
            }
        }
    }

    // === CARD 2: SPACIOUS 68px NOW PLAYING CARD (shown cleanly when media is active) ===
    Rectangle {
        visible: MediaService.hasPlayer
        width: parent.width
        height: 68
        radius: Theme.radius
        color: Theme.alpha(Theme.surfaceLow, 0.86)
        border.width: 1
        border.color: Theme.borderSoft
        clip: true

        Item {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 12

            RoundedArt {
                id: npArt
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: 48
                height: 48
                radius: Theme.radiusSm
                source: MediaService.art
                iconSize: 18
            }

            Column {
                anchors.left: npArt.right
                anchors.leftMargin: 12
                anchors.right: npControls.left
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 3

                Text {
                    width: parent.width
                    text: MediaService.title || "Now Playing"
                    font.family: Theme.fontSans
                    font.pixelSize: 13
                    font.weight: Font.Bold
                    color: Theme.text
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }

                Text {
                    width: parent.width
                    text: MediaService.artist || MediaService.playerLabel
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    color: Theme.inkMuted
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
            }

            Row {
                id: npControls
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6

                Chip {
                    icon: "󰒮"
                    chipHeight: 30
                    padX: 8
                    onClicked: MediaService.prev()
                }

                Chip {
                    icon: MediaService.playing ? "󰏤" : "󰐊"
                    active: MediaService.playing
                    chipHeight: 30
                    padX: 10
                    onClicked: MediaService.playPause()
                }

                Chip {
                    icon: "󰒭"
                    chipHeight: 30
                    padX: 8
                    onClicked: MediaService.next()
                }
            }
        }
    }
}
