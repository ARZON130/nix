import QtQuick
import ".."
import "../services"

// Reusable Cava audio spectrum bars colored with dynamic Theme tokens.
Item {
    id: root

    property string demandId: "cava-default"
    property int barCount: Prefs.cavaBars
    property bool activeDemand: root.visible

    function syncDemand() {
        if (root.activeDemand && root.visible && Prefs.cavaEnabled && !HyprService.screenLocked)
            CavaService.want(root.demandId, root.barCount);
        else
            CavaService.drop(root.demandId);
    }

    onVisibleChanged: syncDemand()
    onActiveDemandChanged: syncDemand()
    onBarCountChanged: syncDemand()
    Component.onCompleted: syncDemand()
    Component.onDestruction: CavaService.drop(root.demandId)

    Connections {
        target: HyprService
        function onScreenLockedChanged() { root.syncDemand(); }
    }

    Connections {
        target: Prefs
        function onCavaEnabledChanged() { root.syncDemand(); }
    }

    Connections {
        target: CavaService
        function onLevelsChanged() {
            if (root.visible && root.activeDemand)
                spectrum.requestPaint();
        }
    }

    Connections {
        target: Theme
        function onRecoloured() { spectrum.requestPaint(); }
    }

    Canvas {
        id: spectrum
        anchors.fill: parent
        antialiasing: true

        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            const levels = CavaService.levels || [];
            const n = Math.max(12, levels.length > 0 ? levels.length : root.barCount);
            const gap = 3;
            const bw = Math.max(2, (width - (n - 1) * gap) / n);
            const grad = ctx.createLinearGradient(0, height, 0, 0);
            grad.addColorStop(0.0, Theme.secondary);
            grad.addColorStop(0.55, Theme.accent);
            grad.addColorStop(1.0, Theme.tertiary);
            ctx.fillStyle = grad;

            for (let i = 0; i < n; i++) {
                const v = (i < levels.length) ? levels[i] : 0.04;
                const bh = Math.max(3, Math.round(v * (height - 2)));
                const x = Math.round(i * (bw + gap));
                const y = height - bh;
                const r = Math.min(3, Math.floor(bw / 2));
                ctx.beginPath();
                ctx.roundedRect(x, y, Math.max(2, Math.floor(bw)), bh, r, r);
                ctx.fill();
            }
        }
    }
}
