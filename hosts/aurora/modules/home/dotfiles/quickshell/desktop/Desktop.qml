import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.services

// Wallpaper on the background layer, under all windows. Takes no input.
PanelWindow {
    id: win
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Background
    WlrLayershell.namespace: "qs-desktop"
    color: Theme.desktopBg

    Image {
        anchors.fill: parent
        source: Wallpaper.probed === Wallpaper.current ? "file://" + Wallpaper.current : ""
        fillMode: Image.PreserveAspectCrop
        // only ever scale down: Qt would enlarge small images in memory
        sourceSize: Wallpaper.oversize ? Qt.size(3840, 2400) : undefined
        asynchronous: true
        smooth: true
        cache: false
    }
}
