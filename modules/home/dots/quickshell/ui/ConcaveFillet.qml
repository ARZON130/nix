import QtQuick
import ".."

// Inverted concave corner fillet (Lucid BarFlare-style edge blend) for Capsule pills and docked popups.
// Backed by GPU-accelerated QtQuick.Shapes CurveRenderer (ConcaveCorner) for crisp 180Hz rendering.
ConcaveCorner {
    id: flare
    size: 12
    depth: 12
    mirrored: false
    flipped: false
    fillColor: Theme.pillBg
    strokeColor: "transparent"
}
