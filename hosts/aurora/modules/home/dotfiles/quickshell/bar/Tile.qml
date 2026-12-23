import QtQuick
import qs

// Control-center tile: round badge that lights up, title and state.
// Clicking the badge toggles; the rest opens details when there are any.
Plate {
    id: t
    property string glyph
    property string label
    property string sub: ""
    property bool on: false
    property bool expandable: false
    signal clicked
    signal expand
    height: 60
    radius: Theme.r(16)
    color: body.containsMouse ? Theme.ink(0x1c) : Theme.ink(0x10)

    MouseArea { id: body; anchors.fill: parent; hoverEnabled: true; onClicked: t.expandable ? t.expand() : t.clicked() }
    Rectangle {
        id: badge
        x: 11; anchors.verticalCenter: parent.verticalCenter
        width: 38; height: 38; radius: Theme.r(19)
        color: t.on ? Theme.accent : Theme.ink(badgeMa.containsMouse ? 0x33 : 0x20)
        Text { anchors.centerIn: parent; text: t.glyph; color: t.on ? Theme.onAccent : Theme.fg; font.family: Theme.font; font.pointSize: 15 }
        MouseArea { id: badgeMa; anchors.fill: parent; hoverEnabled: true; onClicked: t.clicked() }
    }
    Column {
        anchors.left: badge.right; anchors.leftMargin: 10; anchors.right: parent.right; anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        Text { width: parent.width; elide: Text.ElideRight; text: t.label; color: Theme.fg; font.family: Theme.font; font.pointSize: Theme.smallSize; font.bold: true }
        Text { width: parent.width; elide: Text.ElideRight; visible: text !== ""; text: t.sub; color: Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.smallSize - 1.5 }
    }
}
