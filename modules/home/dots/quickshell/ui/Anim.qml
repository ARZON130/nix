import QtQuick
import ".."

// Material 3 Expressive motion primitive driven by Theme & Prefs.animSpeed.
// Uses subtle spatial overshoot for entrances/size changes and crisp non-overshooting
// curves for exits and opacity/color effects.
NumberAnimation {
    id: anim

    enum Role {
        FastSpatial,
        DefaultSpatial,
        Emphasized,
        FastEffects
    }

    property int type: Anim.DefaultSpatial

    readonly property var _durations: [
        Theme.durFastSpatial,
        Theme.durDefaultSpatial,
        Theme.durEmphasized,
        Theme.durFastEffects
    ]
    readonly property var _curves: [
        Theme.curveFastSpatial,
        Theme.curveDefaultSpatial,
        Theme.curveEmphasized,
        Theme.curveFastEffects
    ]

    duration: _durations[type] !== undefined ? _durations[type] : Theme.animNormal
    easing.type: Easing.BezierSpline
    easing.bezierCurve: _curves[type] !== undefined ? _curves[type] : Theme.curveStandard
}
