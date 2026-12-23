import QtQuick
import qs

// Sidebar entry: coloured icon tile and a label, like macOS System Settings.
Plate {
    id: n
    property string glyph
    property string label
    property color tint: Theme.accent
    property bool selected: false
    property int badge: 0
    signal clicked
    height: 34; radius: Theme.r(10)
    color: selected ? Theme.accent : ma.containsMouse ? Theme.ink(0x1c) : "transparent"
    Rectangle {
        id: tile
        x: 7; anchors.verticalCenter: parent.verticalCenter
        width: 22; height: 22; radius: Theme.r(6)
        color: Theme.steins ? "transparent" : n.tint
        Text { anchors.centerIn: parent; text: n.glyph; color: Theme.steins ? (n.selected ? Theme.onAccent : Theme.accent) : "#ffffff"; font.family: Theme.iconFont; font.pointSize: 10.5 }
    }
    Text {
        anchors.left: tile.right; anchors.leftMargin: 9; anchors.right: count.visible ? count.left : parent.right; anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
        text: n.label; color: n.selected ? Theme.onAccent : Theme.fg
        font.family: Theme.font; font.pointSize: Theme.smallSize; font.weight: n.selected ? Font.DemiBold : Font.Normal
    }
    Rectangle {
        id: count
        visible: n.badge > 0
        anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter
        width: Math.max(18, num.implicitWidth + 10); height: 18; radius: Theme.r(9); color: Theme.red
        Text { id: num; anchors.centerIn: parent; text: n.badge; color: "#ffffff"; font.family: Theme.font; font.bold: true; font.pointSize: Theme.smallSize - 2 }
    }
    MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; onClicked: n.clicked() }
}
