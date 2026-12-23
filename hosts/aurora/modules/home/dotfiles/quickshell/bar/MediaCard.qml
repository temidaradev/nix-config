import QtQuick
import Quickshell.Services.Mpris
import Quickshell.Widgets
import qs
import qs.services

// One player: artwork, title, timeline, transport and volume.
Plate {
    id: card
    required property MprisPlayer player
    readonly property MprisPlayer p: player
    readonly property bool several: Media.players.length > 1
    width: parent.width; height: col.implicitHeight + 36
    radius: Theme.r(20); color: Theme.ink(0x10)

    Column {
        id: col
        x: 18; y: 18; width: parent.width - 36
        spacing: 14

        Item {
            width: parent.width; height: 132
            ClippingRectangle {
                id: art
                width: 132; height: 132; radius: Theme.r(18); color: Theme.ink(0x1c)
                Text { anchors.centerIn: parent; text: "󰝚"; color: Theme.fgDim; font.family: Theme.iconFont; font.pointSize: 40 }
                Image { anchors.fill: parent; source: card.p.trackArtUrl || ""; fillMode: Image.PreserveAspectCrop; asynchronous: true; sourceSize: Qt.size(264, 264) }
            }
            Column {
                anchors.left: art.right; anchors.leftMargin: 18; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                Text { width: parent.width; elide: Text.ElideRight; text: card.p.identity + (card.several && card.p === Media.player ? "  ·  main" : ""); color: Theme.accent; font.family: Theme.font; font.bold: true; font.pointSize: Theme.smallSize - 1 }
                Text { width: parent.width; elide: Text.ElideRight; maximumLineCount: 2; wrapMode: Text.Wrap; text: card.p.trackTitle || "Unknown title"; color: Theme.fg; font.family: Theme.font; font.bold: true; font.pointSize: Theme.fontSize + 6 }
                Text { width: parent.width; elide: Text.ElideRight; visible: text !== ""; text: card.p.trackArtist || ""; color: Theme.fg; font.family: Theme.font; font.pointSize: Theme.fontSize }
                Text { width: parent.width; elide: Text.ElideRight; visible: text !== ""; text: card.p.trackAlbum || ""; color: Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.smallSize }
            }
            MouseArea { anchors.fill: parent; onClicked: card.several ? Media.select(card.p) : card.p.raise() }
        }

        Column {
            visible: card.p.length > 0
            width: parent.width; spacing: 2
            Scrubber {
                from: 0; to: Math.max(1, card.p.length)
                enabled: card.p.canSeek
                value: card.p.position
                onMoved: card.p.position = value
            }
            Item {
                width: parent.width; height: 14
                Text { text: Media.fmtTime(card.p.position); color: Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.smallSize - 2 }
                Text { anchors.right: parent.right; text: "-" + Media.fmtTime(card.p.length - card.p.position); color: Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.smallSize - 2 }
            }
        }

        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 16
            IconButton { anchors.verticalCenter: parent.verticalCenter; glyph: "󰒝"; enabled: card.p.shuffleSupported; on: card.p.shuffle; onClicked: card.p.shuffle = !card.p.shuffle }
            RoundButton { anchors.verticalCenter: parent.verticalCenter; implicitWidth: 46; size: 46; glyph: "󰒮"; onClicked: card.p.previous() }
            RoundButton { anchors.verticalCenter: parent.verticalCenter; implicitWidth: 58; size: 58; glyph: card.p.isPlaying ? "󰏤" : "󰐊"; on: true; onClicked: card.p.togglePlaying() }
            RoundButton { anchors.verticalCenter: parent.verticalCenter; implicitWidth: 46; size: 46; glyph: "󰒭"; onClicked: card.p.next() }
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                enabled: card.p.loopSupported; on: card.p.loopState !== MprisLoopState.None
                glyph: card.p.loopState === MprisLoopState.Track ? "󰑘" : "󰑖"
                onClicked: card.p.loopState = card.p.loopState === MprisLoopState.None ? MprisLoopState.Playlist : card.p.loopState === MprisLoopState.Playlist ? MprisLoopState.Track : MprisLoopState.None
            }
        }

        PopupSlider { visible: card.p.volumeSupported; glyph: "󰕾"; target: card.p.volume; onMoved: card.p.volume = value }
    }
}
