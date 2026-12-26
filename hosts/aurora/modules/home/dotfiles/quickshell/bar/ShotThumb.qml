import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import qs
import qs.services

// The screenshot just taken, floating in the corner: click to annotate, drag
// it into another app, swipe it away. Gone by itself after a few seconds.
PanelWindow {
    id: win
    anchors { bottom: true; right: true }
    margins { bottom: 18; right: 18 }
    readonly property real ratio: img.status === Image.Ready && img.implicitWidth > 0 ? img.implicitHeight / img.implicitWidth : 0.62
    implicitWidth: 240; implicitHeight: Math.round(Math.max(60, Math.min(260, 240 * ratio)))
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "qs-shot"
    Reveal { id: reveal }
    Timer { interval: 6000; running: !ma.containsMouse && !ma.drag.active; onTriggered: Capture.thumb = "" }

    Swipeable {
        width: parent.width; height: parent.height
        onSwiped: Capture.thumb = ""
        ClippingRectangle {
            id: card
            width: win.width; height: win.height
            radius: 14; color: Theme.bg2
            opacity: reveal.value
            border.width: 2; border.color: "#50ffffff"
            Image { id: img; anchors.fill: parent; source: "file://" + Capture.thumb; fillMode: Image.PreserveAspectCrop; asynchronous: true; sourceSize.width: 480 }
        }
        Item {
            id: ghost
            Drag.active: ma.drag.active
            Drag.dragType: Drag.Automatic
            Drag.supportedActions: Qt.CopyAction
            Drag.mimeData: ({ "text/uri-list": "file://" + encodeURI(Capture.thumb) + "\r\n" })
            Drag.imageSource: "file://" + Capture.thumb
            Drag.imageSourceSize: Qt.size(160, Math.round(160 * win.ratio))
            Drag.onDragFinished: Capture.thumb = ""
        }
        MouseArea {
            id: ma
            width: win.width; height: win.height
            hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            drag.target: ghost
            onClicked: { Quickshell.execDetached(["swappy", "-f", Capture.thumb, "-o", Capture.thumb]); Capture.thumb = "" }
        }
    }
}
