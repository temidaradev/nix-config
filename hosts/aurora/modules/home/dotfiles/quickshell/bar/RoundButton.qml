import QtQuick
import qs

// Round icon button with a caption underneath.
Item {
    id: b
    property string glyph
    property string label: ""
    property bool on: false
    property real size: 46
    property color tint: Theme.accent
    signal clicked
    implicitWidth: Math.max(size, 72); implicitHeight: size + (label !== "" ? 19 : 0)
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        width: b.size; height: b.size; radius: Theme.r(b.size / 2)
        color: b.on ? b.tint : ma.pressed ? Theme.ink(0x4a) : ma.containsMouse ? Theme.ink(0x34) : Theme.ink(0x22)
        Text { anchors.centerIn: parent; text: b.glyph; color: b.on ? Theme.onAccent : Theme.fg; font.family: Theme.iconFont; font.pointSize: b.size * 0.33 }
    }
    Text {
        visible: b.label !== ""
        anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter
        width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
        text: b.label; color: Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.smallSize - 2
    }
    MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: b.clicked() }
}
