import QtQuick
import ".."

// Material 3 Expressive 180Hz motion primitive driven by Theme & Prefs.animSpeed.
// Uses per-frame render-thread easing (Easing.OutBack & M3E BezierSpline) instead of
// Qt's 16ms-stepped SpringAnimation, keeping spring/jiggle motion silky on 180Hz displays.
NumberAnimation {
    id: anim

    enum Role {
        FastSpatial,
        DefaultSpatial,
        Emphasized,
        FastEffects,
        SpatialSpring,
        Jiggle,
        PopIn
    }

    property int type: Anim.DefaultSpatial

    readonly property bool _isBack: type === Anim.SpatialSpring
        || type === Anim.Jiggle
        || type === Anim.PopIn

    readonly property var _durations: [
        Theme.durFastSpatial,
        Theme.durDefaultSpatial,
        Theme.durEmphasized,
        Theme.durFastEffects,
        Theme.durSpatialSpring,
        Theme.durJiggle,
        Theme.durPopIn
    ]
    readonly property var _curves: [
        Theme.curveFastSpatial,
        Theme.curveDefaultSpatial,
        Theme.curveEmphasized,
        Theme.curveFastEffects,
        Theme.curveDefaultSpatial,
        Theme.curveFastSpatial,
        Theme.curveDefaultSpatial
    ]

    duration: _durations[type] !== undefined ? _durations[type] : Theme.animNormal
    easing.type: _isBack ? Easing.OutBack : Easing.BezierSpline
    easing.overshoot: type === Anim.Jiggle ? 1.26
        : (type === Anim.SpatialSpring ? 1.20
        : (type === Anim.PopIn ? 1.15 : 1.0))
    easing.bezierCurve: _curves[type] !== undefined ? _curves[type] : Theme.curveStandard
}
