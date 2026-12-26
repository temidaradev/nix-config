import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.services

// One invisible pixel at the bottom that calls the dock. Only where the dock
// appears, and only when the pointer rests there: passing through or sliding
// along the edge doesn't count. Sits below fullscreen windows, so games and
// films never trigger it.
PanelWindow {
    id: edge
    anchors { bottom: true }
    implicitWidth: Math.max(320, Settings.s.pinned.length * 66 + 20); implicitHeight: 1
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "qs-dock-edge"
    property real restX: 0
    HoverHandler {
        id: hover
        onHoveredChanged: if (hovered) { edge.restX = point.position.x; wait.restart() } else wait.stop()
        onPointChanged: if (hovered && Math.abs(point.position.x - edge.restX) > 12) { edge.restX = point.position.x; wait.restart() }
    }
    Timer { id: wait; interval: Settings.s.dock.delayMs; onTriggered: if (hover.hovered && !Launcher.dockOpen) Launcher.showDock(edge.screen) }
}
