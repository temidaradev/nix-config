import QtQuick
import QtQuick.Controls
import qs
// Settings row: label left, menu right.
Item {
    id: root
    property string label
    property var options: []
    property var values: options
    property var current: ""
    signal chosen(var value)
    width: parent.width; implicitHeight: 34
    SLabel { visible: root.label !== ""; width: parent.width - control.width - 10; anchors.verticalCenter: parent.verticalCenter; text: root.label; wrapMode: Text.NoWrap; elide: Text.ElideRight }
    ComboBox {
        id: control
        anchors.right: parent.right
        width: root.label === "" ? parent.width : Math.round(parent.width * 0.56); implicitHeight: 34; model: root.options
        currentIndex: Math.max(0, root.values.findIndex(v => String(v) === String(root.current)))
        onActivated: index => root.chosen(root.values[index])
        contentItem: Text { text: control.displayText; color: Theme.fg; font.family: Theme.font; font.pointSize: Theme.smallSize - 1; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight; leftPadding: 10; rightPadding: 28 }
        background: Plate { color: control.hovered ? Theme.ink(0x26) : Theme.ink(0x18); radius: Theme.r(10) }
        indicator: Text { x: control.width - width - 11; anchors.verticalCenter: parent.verticalCenter; text: "󰅀"; color: Theme.fgDim; font.family: Theme.iconFont; font.pointSize: Theme.smallSize }
        popup: Popup {
            y: control.height; width: control.width
            implicitHeight: Math.min(280, contentItem.implicitHeight + 8)
            padding: 4
            background: Plate { color: Theme.bg2; stroke: Theme.cardBorder; strokeWidth: 1; radius: Theme.r(14) }
            contentItem: ListView {
                clip: true; implicitHeight: contentHeight; model: control.popup.visible ? control.delegateModel : null
                currentIndex: control.highlightedIndex; ScrollBar.vertical: ScrollBar {}
            }
        }
        delegate: ItemDelegate {
            required property int index
            required property var modelData
            width: control.width; height: 34
            contentItem: Text { text: String(modelData); color: Theme.fg; font.family: Theme.font; font.pointSize: Theme.smallSize - 1; elide: Text.ElideRight; verticalAlignment: Text.AlignVCenter }
            background: Rectangle { radius: Theme.r(10); color: parent.hovered ? Theme.ink(0x30) : "transparent" }
        }
    }
}
