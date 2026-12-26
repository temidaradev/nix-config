import QtQuick
import qs

// Wraps a card so a sideways trackpad swipe or a drag throws it away.
Item {
    id: s
    default property alias content: inner.data
    signal swiped
    property real off: 0
    property bool live: false
    implicitHeight: inner.childrenRect.height
    height: implicitHeight
    function settle() {
        live = false
        if (Math.abs(off) > width * 0.28) { off = off > 0 ? width * 1.2 : -width * 1.2; gone.start() }
        else off = 0
    }
    Behavior on off { enabled: !s.live && !Theme.reducedMotion; NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
    Timer { id: gone; interval: Theme.reducedMotion ? 0 : 150; onTriggered: s.swiped() }
    Timer { id: rest; interval: 110; onTriggered: s.settle() }
    WheelHandler {
        acceptedDevices: PointerDevice.TouchPad
        orientation: Qt.Horizontal
        onWheel: e => { if (gone.running) return; s.live = true; s.off += e.pixelDelta.x !== 0 ? e.pixelDelta.x : e.angleDelta.x / 4; rest.restart() }
    }
    DragHandler {
        target: null
        yAxis.enabled: false
        onActiveChanged: if (active) s.live = true; else s.settle()
        onTranslationChanged: if (active) s.off = translation.x
    }
    Item {
        id: inner
        width: parent.width; height: childrenRect.height
        x: s.off
        opacity: 1 - Math.min(0.8, Math.abs(s.off) / Math.max(1, s.width))
    }
}
