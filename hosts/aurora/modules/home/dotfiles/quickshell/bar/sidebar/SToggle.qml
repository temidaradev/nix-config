import QtQuick
import QtQuick.Controls
import qs
// Settings row: label left, switch right.
Switch {
    id: control
    width: parent.width; implicitHeight: 32; padding: 0
    indicator: Rectangle {
        x: control.width - width; anchors.verticalCenter: parent.verticalCenter
        width: 42; height: 24; radius: Theme.r(12)
        opacity: control.enabled ? 1 : 0.4
        color: control.checked ? Theme.accent : Theme.ink(0x30)
        Rectangle {
            x: control.checked ? 20 : 2; y: 2; width: 20; height: 20; radius: Theme.r(10); color: "#ffffff"
            Behavior on x { enabled: !Theme.reducedMotion; NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
        }
    }
    contentItem: Text { text: control.text; color: Theme.fg; font.family: Theme.font; font.pointSize: Theme.smallSize; verticalAlignment: Text.AlignVCenter; rightPadding: 54; wrapMode: Text.Wrap }
}
