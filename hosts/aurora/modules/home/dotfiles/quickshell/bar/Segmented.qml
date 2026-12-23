import QtQuick
import qs

// Segmented control: one choice out of a few, with a highlight that slides.
Rectangle {
    id: seg
    property var options: []        // [{ label, value }]
    property var current
    signal chosen(var value)
    readonly property int index: options.findIndex(o => o.value === current)
    readonly property real cell: options.length > 0 ? (width - 6) / options.length : 0
    width: parent.width; height: 32
    radius: Theme.r(height / 2)
    color: Theme.ink(0x12)

    Rectangle {
        visible: seg.index >= 0
        x: 3 + Math.max(0, seg.index) * seg.cell; y: 3
        width: seg.cell; height: seg.height - 6
        radius: Theme.r(height / 2)
        color: Theme.accent
        Behavior on x { enabled: !Theme.reducedMotion; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
    }
    Row {
        x: 3; height: parent.height
        Repeater {
            model: seg.options
            Item {
                required property var modelData
                required property int index
                width: seg.cell; height: seg.height
                Text {
                    anchors.centerIn: parent
                    text: modelData.label
                    color: index === seg.index ? Theme.onAccent : ma.containsMouse ? Theme.fg : Theme.fgDim
                    font.family: Theme.font; font.pointSize: Theme.smallSize; font.bold: index === seg.index
                }
                MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; onClicked: seg.chosen(modelData.value) }
            }
        }
    }
}
