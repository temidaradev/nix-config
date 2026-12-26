import QtQuick
import qs
import qs.services

// The line being sung, in the free part of the bar beside the notch.
Item {
    id: li
    property real room: 0
    readonly property bool on: Lyrics.active && Lyrics.line !== "" && room > 140
    visible: on
    width: Math.min(room, label.implicitWidth + 30); height: Theme.barHeight
    Island { width: parent.width }
    Text {
        id: label
        anchors.centerIn: parent
        width: Math.min(implicitWidth, li.room - 30); elide: Text.ElideRight
        text: Lyrics.line; color: Theme.fg
        font.family: Theme.font; font.pointSize: Theme.smallSize; font.weight: Font.Medium
        onTextChanged: if (!Theme.reducedMotion) fade.restart()
        NumberAnimation { id: fade; target: label; property: "opacity"; from: 0.2; to: 1; duration: 200 }
    }
}
