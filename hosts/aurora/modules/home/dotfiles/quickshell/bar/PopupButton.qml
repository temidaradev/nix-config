import QtQuick
import qs

BarButton {
    id: b
    property string label
    property bool on: false
    property bool danger: false
    padding: 12; implicitHeight: 28; radius: Theme.r(14)
    color: on ? Theme.accent : danger && hovered ? Theme.red : hovered ? Theme.ink(0x2a) : Theme.ink(0x14)
    BarText { text: b.label; font.pointSize: Theme.smallSize - 1; color: b.on || (b.danger && b.hovered) ? Theme.onAccent : Theme.fg }
}
