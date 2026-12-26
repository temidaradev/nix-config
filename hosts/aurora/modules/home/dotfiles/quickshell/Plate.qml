import QtQuick
import qs

// Rounded background surface. `stroke` / `strokeWidth` are the border;
// children draw on top.
Item {
    id: p
    property color color: "transparent"
    property color stroke: "transparent"
    property real strokeWidth: 0
    property real radius: Theme.radius
    property real vInset: 0              // shrink only the background, not the click area

    Rectangle {
        anchors.fill: parent
        anchors.topMargin: p.vInset; anchors.bottomMargin: p.vInset
        color: p.color
        radius: p.radius
        border.color: p.stroke
        border.width: p.strokeWidth
    }
}
