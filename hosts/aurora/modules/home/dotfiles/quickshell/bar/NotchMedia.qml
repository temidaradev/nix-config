import QtQuick
import Quickshell.Services.Mpris
import qs
import qs.services

// Media page of the notch: the player on the left, lyrics on the right.
Item {
    id: page
    readonly property MprisPlayer p: Media.player
    readonly property bool lyrics: Lyrics.lines.length > 0

    Column {
        visible: page.p === null
        anchors.centerIn: parent; spacing: 6
        Text { anchors.horizontalCenter: parent.horizontalCenter; text: "󰝛"; color: Theme.ink(0x55); font.family: Theme.iconFont; font.pointSize: 40 }
        Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Nothing playing"; color: Theme.fg; font.family: Theme.font; font.pointSize: Theme.fontSize + 2 }
    }
    Column {
        id: left
        visible: page.p !== null
        width: page.lyrics ? page.width * 0.54 : Math.min(620, page.width)
        x: page.lyrics ? 0 : (page.width - width) / 2
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8
        Loader { width: parent.width; active: page.p !== null; sourceComponent: MediaCard { player: page.p } }
        Visualizer { visible: Media.visualizer && page.p !== null && !page.lyrics; width: parent.width; height: 26; active: visible && Launcher.notchOpen && Launcher.notchPage === 1 && Media.playing }
    }
    ListView {
        id: list
        visible: page.lyrics && page.p !== null
        anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom
        width: page.width - left.width - 24
        clip: true; spacing: 12
        boundsBehavior: Flickable.StopAtBounds
        model: Lyrics.lines
        currentIndex: Lyrics.index
        preferredHighlightBegin: height * 0.38; preferredHighlightEnd: height * 0.38 + 30
        highlightRangeMode: ListView.ApplyRange
        highlightMoveDuration: Theme.reducedMotion ? 0 : 280
        header: Item { height: 20 }
        footer: Item { height: list.height * 0.5 }
        delegate: Text {
            required property var modelData
            required property int index
            readonly property bool now: index === Lyrics.index
            width: list.width
            text: modelData[1] || "♪"; wrapMode: Text.Wrap
            color: now ? "#ffffff" : ma.containsMouse ? "#a0ffffff" : "#50ffffff"
            font.family: Theme.font; font.bold: true; font.pointSize: Theme.fontSize + 4
            MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; onClicked: Lyrics.seek(parent.index) }
        }
    }
}
