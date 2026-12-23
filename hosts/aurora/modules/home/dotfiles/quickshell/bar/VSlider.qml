import QtQuick
import QtQuick.Controls
import Quickshell.Widgets
import qs

// Tall slider with the icon at the bottom, like the iOS control center.
Slider {
    id: s
    property string glyph
    property bool muted: false
    property real target: 0
    signal toggleMute
    orientation: Qt.Vertical
    from: 0; to: 1; padding: 0
    onTargetChanged: if (!pressed) value = target
    Component.onCompleted: value = target
    handle: Item {}
    background: ClippingRectangle {
        radius: Theme.r(24)
        color: Theme.ink(0x1c)
        Rectangle {
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            height: parent.height * s.position
            color: s.muted ? Theme.fgDim : Theme.accent
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter; y: 14
            text: Math.round(s.value * 100)
            color: s.position > 0.86 ? Theme.onAccent : Theme.fg
            font.family: Theme.font; font.pointSize: Theme.smallSize; font.bold: true
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 14
            text: s.glyph
            color: s.position > 0.2 ? Theme.onAccent : Theme.fg
            font.family: Theme.iconFont; font.pointSize: 18
            TapHandler { onTapped: s.toggleMute() }
        }
    }
}
