import QtQuick
import Quickshell.Wayland
import Quickshell.Widgets
import qs
import qs.services

// A window in the overview: one captured frame, its icon and title.
Item {
    id: card
    required property var win               // Niri window
    property var source: null               // wayland toplevel to capture
    property bool selected: false
    signal picked
    signal hoveredIn
    readonly property real aspect: win.size && win.size[1] > 0 ? win.size[0] / win.size[1] : 1.6
    readonly property real boxH: height - 34
    readonly property real w: Math.min(width, boxH * aspect)
    readonly property real h: w / aspect

    ClippingRectangle {
        id: frame
        anchors.horizontalCenter: parent.horizontalCenter
        y: (card.boxH - height) / 2
        width: card.w; height: card.h
        radius: 14; color: Theme.bg2
        IconImage { anchors.centerIn: parent; implicitSize: 64; source: Apps.icon(card.win.app_id); visible: !view.hasContent }
        ScreencopyView { id: view; anchors.fill: parent; captureSource: card.source; live: false }
    }
    Rectangle {
        anchors.fill: frame; anchors.margins: -5
        radius: 19; color: "transparent"
        border.width: card.selected ? 4 : 0; border.color: Theme.accent
    }
    Row {
        anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter
        spacing: 7
        IconImage { anchors.verticalCenter: parent.verticalCenter; implicitSize: 20; source: Apps.icon(card.win.app_id) }
        Text { anchors.verticalCenter: parent.verticalCenter; width: Math.min(implicitWidth, card.width - 70); elide: Text.ElideRight; text: card.win.title || card.win.app_id; color: card.selected ? "#ffffff" : "#c8ffffff"; font.family: Theme.font; font.bold: card.selected; font.pointSize: Theme.smallSize }
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter; width: 20; height: 20; radius: 6; color: "#26ffffff"
            Text { anchors.centerIn: parent; text: card.win.workspace_id; color: "#c8ffffff"; font.family: Theme.font; font.pointSize: Theme.smallSize - 2 }
        }
    }
    MouseArea {
        id: ma
        anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.MiddleButton
        onPositionChanged: card.hoveredIn()
        onClicked: e => e.button === Qt.MiddleButton ? Niri.closeWindow(card.win.id) : card.picked()
    }
    Rectangle {
        visible: ma.containsMouse || closeMa.containsMouse
        x: frame.x - 9; y: frame.y - 9; width: 26; height: 26; radius: 13; color: closeMa.containsMouse ? Theme.red : Theme.bg3
        Text { anchors.centerIn: parent; text: "󰅖"; color: Theme.fg; font.family: Theme.iconFont; font.pointSize: 9 }
        MouseArea { id: closeMa; anchors.fill: parent; hoverEnabled: true; onClicked: Niri.closeWindow(card.win.id) }
    }
}
