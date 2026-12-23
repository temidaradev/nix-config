import QtQuick
import QtQuick.Controls
import qs

// Thin timeline that thickens under the pointer; no visible knob, like Music.
Slider {
    id: s
    width: parent.width; height: 18; padding: 0
    hoverEnabled: true
    readonly property bool hot: hovered || pressed
    handle: Item {}
    background: Item {
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width; height: s.hot && s.enabled ? 9 : 5; radius: Theme.r(height / 2)
            color: Theme.ink(0x26)
            Behavior on height { enabled: !Theme.reducedMotion; NumberAnimation { duration: 120 } }
            Rectangle { width: Math.max(parent.height, s.visualPosition * parent.width); height: parent.height; radius: parent.radius; color: s.hot ? Theme.accent : Theme.fg }
        }
    }
}
