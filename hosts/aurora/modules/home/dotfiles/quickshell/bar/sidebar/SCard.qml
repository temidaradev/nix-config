import QtQuick
import qs
Plate {
    default property alias contents: body.data
    width: parent.width
    implicitHeight: body.implicitHeight + 28
    color: Theme.ink(0x10); radius: Theme.r(16)
    Column { id: body; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 14; spacing: 10 }
}
