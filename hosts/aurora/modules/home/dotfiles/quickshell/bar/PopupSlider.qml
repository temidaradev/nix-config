import QtQuick
import QtQuick.Controls
import qs

// Thick capsule slider with the icon inside the fill, like the macOS and iOS
// control center. Clicking the icon mutes.
Slider {
    id: s
    property string glyph
    property bool muted: false
    property real target: 0
    signal toggleMute
    width: parent.width; height: 34
    from: 0; to: 1
    padding: 0
    onTargetChanged: if (!pressed) value = target
    Component.onCompleted: value = target

    background: Rectangle {
        radius: Theme.r(height / 2)
        color: Theme.ink(0x18)
        Rectangle {
            width: s.height + s.visualPosition * (parent.width - s.height); height: parent.height
            radius: Theme.r(height / 2)
            color: s.muted ? Theme.fgDim : Theme.accent
        }
        Text {
            anchors.right: parent.right; anchors.rightMargin: 13; anchors.verticalCenter: parent.verticalCenter
            text: Math.round(s.value * 100) + "%"
            color: s.visualPosition > 0.86 ? Theme.onAccent : Theme.fgDim
            font.family: Theme.font; font.pointSize: Theme.smallSize - 1
        }
    }
    handle: Item { x: s.visualPosition * (s.width - s.height); width: s.height; height: s.height }
    Text {
        x: (s.height - width) / 2; anchors.verticalCenter: parent.verticalCenter
        text: s.glyph; color: Theme.onAccent
        font.family: Theme.font; font.pointSize: 14
        TapHandler { onTapped: s.toggleMute() }
    }
}
