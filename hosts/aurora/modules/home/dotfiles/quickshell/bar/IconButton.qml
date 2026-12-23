import QtQuick
import qs

// Bare icon that gets a round highlight on hover.
Item {
    id: b
    property string glyph
    property bool on: false
    signal clicked
    width: 38; height: 38
    opacity: enabled ? 1 : 0.3
    Rectangle { anchors.fill: parent; radius: Theme.r(19); color: ma.containsMouse ? Theme.ink(0x22) : "transparent" }
    Text { anchors.centerIn: parent; text: b.glyph; color: b.on ? Theme.accent : Theme.fgDim; font.family: Theme.iconFont; font.pointSize: 14 }
    MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; onClicked: b.clicked() }
}
