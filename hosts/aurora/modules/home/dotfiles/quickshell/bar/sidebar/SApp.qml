import QtQuick
import Quickshell.Widgets
import qs
Plate {
    id: b
    property string icon
    property string label
    signal clicked
    width: 78; height: 82; radius: Theme.r(14)
    color: ma.containsMouse ? Theme.ink(0x20) : "transparent"
    IconImage { anchors.horizontalCenter: parent.horizontalCenter; y: 9; implicitSize: 42; asynchronous: true; source: b.icon }
    Text { anchors.horizontalCenter: parent.horizontalCenter; y: 58; width: parent.width - 8; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: b.label; color: Theme.fg; font.family: Theme.font; font.pointSize: Theme.smallSize - 2 }
    MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; onClicked: b.clicked() }
}
