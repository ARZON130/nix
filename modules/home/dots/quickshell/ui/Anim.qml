import QtQuick
import ".."

// Material 3 Expressive 180Hz motion primitive driven live by Theme & Prefs
// (Prefs.animSpeed, Prefs.animDurationScale, Prefs.animBounce).
// Uses per-frame render-thread easing (Easing.OutBack / OutCubic / M3E BezierSpline)
// instead of Qt's 16ms-stepped spring integrator for true 180Hz smoothness.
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

    readonly property bool _isBackRole: type === Anim.SpatialSpring
        || type === Anim.Jiggle
        || type === Anim.PopIn
    readonly property bool _useOutBack: _isBackRole && Theme.bounceIntensity > 0.001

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
    easing.type: _isBackRole ? (_useOutBack ? Easing.OutBack : Easing.OutCubic) : Easing.BezierSpline
    easing.overshoot: type === Anim.Jiggle ? Theme.overshootJiggle
        : (type === Anim.SpatialSpring ? Theme.overshootSpatial
        : (type === Anim.PopIn ? Theme.overshootPopIn : 1.0))
    easing.bezierCurve: _curves[type] !== undefined ? _curves[type] : Theme.curveStandard
}
