import QtQuick
import QtQuick.Controls
import qs
TextField {
    id: control
    width: parent.width; implicitHeight: 36; color: Theme.fg
    font.family: Theme.font; font.pointSize: Theme.smallSize
    placeholderTextColor: Theme.fgDim; selectByMouse: true; leftPadding: 14
    background: Plate { color: Theme.ink(0x14); radius: Theme.r(12); strokeWidth: 1; stroke: control.activeFocus ? Theme.accent : "transparent" }
}
