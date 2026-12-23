import QtQuick
import qs

Rectangle {
    id: sw
    property bool on: false
    signal toggled(bool value)
    width: 42; height: 24; radius: Theme.r(12)
    color: on ? Theme.accent : Theme.ink(0x30)
    Rectangle {
        x: sw.on ? sw.width - width - 2 : 2; y: 2; width: 20; height: 20; radius: Theme.r(10); color: "#ffffff"
        Behavior on x { enabled: !Theme.reducedMotion; NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
    }
    MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor; onClicked: sw.toggled(!sw.on) }
}
