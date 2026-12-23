import QtQuick
import Quickshell.Widgets
import qs
import qs.services

// Focused window: app icon + title, like Plasma's window-title applet.
BarButton {
    property real maxWidth: 320
    readonly property var win: Niri.windows.find(w => w.id === Niri.focusedWindow) || null
    visible: Settings.s.bar.windowTitle && win !== null && maxWidth >= 60
    padding: 8
    menu: "window"
    IconImage {
        anchors.verticalCenter: parent.verticalCenter
        implicitSize: 20
        source: win ? Apps.icon(win.app_id) : ""
    }
    BarText {
        text: win ? (win.title || win.app_id || "") : ""
        elide: Text.ElideRight
        width: Math.max(0, Math.min(implicitWidth, Math.max(20, maxWidth - 44)))
        color: Theme.fgDim
    }
    onClicked: e => { if (!win) return; if (e.button === Qt.RightButton) Niri.closeWindow(win.id); else pop() }
}
