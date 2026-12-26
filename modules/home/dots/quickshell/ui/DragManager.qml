import QtQuick

// Lightweight horizontal swipe & middle/right-click gesture handler for cards/toasts.
// Place inside a stationary wrapper Item (behind interactive inner buttons) so card x-motion
// never shifts local pointer coordinates, preserving zero-jitter 180Hz tracking.
MouseArea {
    id: root

    property bool interactive: true
    property bool automaticallyReset: true
    property int dragStartThreshold: 8
    property int dragConfirmThreshold: 70

    property bool dragging: false
    readonly property real dragDiffX: _dragDiffX
    readonly property real dragDiffY: _dragDiffY

    property real _startX: 0
    property real _startY: 0
    property real _dragDiffX: 0
    property real _dragDiffY: 0
    property bool _leftPressed: false
    property bool _suppressLeftClick: false

    signal dragMoved(real diffX, real diffY)
    signal dragReleased(real diffX, real diffY)
    signal leftClicked()
    signal middleClicked()
    signal rightClicked()

    hoverEnabled: false
    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
    preventStealing: root.dragging

    function resetDrag() {
        root.dragging = false;
        root._leftPressed = false;
        root._dragDiffX = 0;
        root._dragDiffY = 0;
    }

    onPressed: (mouse) => {
        if (mouse.button === Qt.MiddleButton || mouse.button === Qt.RightButton) {
            mouse.accepted = true;
            return;
        }
        if (!root.interactive) {
            mouse.accepted = false;
            return;
        }
        if (mouse.button === Qt.LeftButton) {
            root._startX = mouse.x;
            root._startY = mouse.y;
            root._dragDiffX = 0;
            root._dragDiffY = 0;
            root._leftPressed = true;
            root._suppressLeftClick = false;
        }
    }

    onPositionChanged: (mouse) => {
        if (!root.interactive || !root._leftPressed || !(mouse.buttons & Qt.LeftButton))
            return;
        const dx = mouse.x - root._startX;
        const dy = mouse.y - root._startY;
        if (!root.dragging) {
            if (Math.abs(dx) < root.dragStartThreshold)
                return;
            if (Math.abs(dy) > Math.abs(dx)) {
                root._leftPressed = false;
                return;
            }
            root.dragging = true;
        }
        root._dragDiffX = dx;
        root._dragDiffY = dy;
        root.dragMoved(dx, dy);
    }

    onClicked: (mouse) => {
        if (mouse.button === Qt.MiddleButton) {
            root.middleClicked();
            return;
        }
        if (mouse.button === Qt.RightButton) {
            root.rightClicked();
            return;
        }
        if (mouse.button === Qt.LeftButton) {
            if (root._suppressLeftClick) {
                root._suppressLeftClick = false;
                return;
            }
            root.leftClicked();
        }
    }

    onReleased: (mouse) => {
        if (mouse.button !== Qt.LeftButton)
            return;
        const wasDragging = root.dragging;
        const dx = root._dragDiffX;
        const dy = root._dragDiffY;
        root._leftPressed = false;
        root.dragging = false;
        if (wasDragging) {
            root._suppressLeftClick = true;
            root.dragReleased(dx, dy);
            if (root.automaticallyReset)
                root.resetDrag();
        }
    }

    onCanceled: {
        if (root.dragging) {
            const dx = root._dragDiffX;
            const dy = root._dragDiffY;
            root._leftPressed = false;
            root.dragging = false;
            root.dragReleased(dx, dy);
            if (root.automaticallyReset)
                root.resetDrag();
        } else {
            root._leftPressed = false;
        }
    }
}
