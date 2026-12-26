import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.services

// All windows at a glance (three-finger swipe up, F3, Mod+O), and the Alt+Tab
// switcher, which is the same view ordered by last use. Each window is
// captured once when this opens; nothing runs while it is closed.
PanelWindow {
    id: overview
    readonly property bool cycling: Launcher.switching
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "qs-overview"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    readonly property var list: {
        const l = Niri.windows.slice()
        l.sort((a, b) => cycling ? (a.focus_history ?? 0) - (b.focus_history ?? 0) : a.workspace_id - b.workspace_id || (a.at?.[0] ?? 0) - (b.at?.[0] ?? 0))
        return l
    }
    readonly property var handles: {
        const m = {}
        for (const t of Hyprland.toplevels.values) if (t.wayland) m[parseInt(t.address, 16)] = t.wayland
        return m
    }
    property int index: 0
    readonly property int count: list.length
    // the column count that makes the previews largest
    readonly property int columns: {
        let best = 1, area = 0
        for (let c = 1; c <= Math.max(1, count); c++) {
            const w = grid.width / c, h = grid.height / Math.ceil(count / c) - 34
            const s = Math.min(w, h * 1.6)
            if (s > area) { area = s; best = c }
        }
        return best
    }
    function step(d) { if (count > 0) index = (index + d + count) % count }
    function pick(i) {
        const w = list[i]
        Launcher.closeOverview()
        if (w) Niri.focusWindow(w.id)
    }
    Component.onCompleted: {
        Hyprland.refreshToplevels()
        index = cycling ? Math.min(1, count - 1) : Math.max(0, list.findIndex(w => w.id === Niri.focusedWindow))
        keys.forceActiveFocus()
    }
    onCountChanged: if (index >= count) index = Math.max(0, count - 1)
    Connections {
        target: Launcher
        function onSwitchNext() { overview.step(1) }
        function onSwitchCommit() { overview.pick(overview.index) }
    }

    Reveal { id: reveal; duration: 180 }
    Rectangle { anchors.fill: parent; color: "#d90b0d0f"; opacity: reveal.value }
    MouseArea { anchors.fill: parent; onClicked: Launcher.closeOverview() }

    Item {
        id: keys
        anchors.fill: parent; focus: true
        Keys.onEscapePressed: Launcher.closeOverview()
        Keys.onReturnPressed: overview.pick(overview.index)
        Keys.onLeftPressed: overview.step(-1)
        Keys.onRightPressed: overview.step(1)
        Keys.onUpPressed: overview.index = Math.max(0, overview.index - overview.columns)
        Keys.onDownPressed: overview.index = Math.min(overview.count - 1, overview.index + overview.columns)
        Keys.onTabPressed: overview.step(1)
        Keys.onBacktabPressed: overview.step(-1)
        Keys.onReleased: e => { if (overview.cycling && (e.key === Qt.Key_Alt || e.key === Qt.Key_Meta)) overview.pick(overview.index) }
    }

    Text { visible: overview.count === 0; anchors.centerIn: parent; text: "No open windows"; color: Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.fontSize + 4 }

    Grid {
        id: grid
        x: 60; y: Theme.barHeight + 36
        width: parent.width - 120; height: parent.height - y - 50
        columns: overview.columns
        opacity: reveal.value
        scale: 0.94 + 0.06 * reveal.value
        readonly property real cw: width / overview.columns
        readonly property real ch: height / Math.max(1, Math.ceil(overview.count / overview.columns))
        Repeater {
            model: overview.list
            Item {
                required property var modelData
                required property int index
                width: grid.cw; height: grid.ch
                WindowCard {
                    anchors.fill: parent; anchors.margins: 14
                    win: parent.modelData; source: overview.handles[parent.modelData.id] ?? null
                    selected: parent.index === overview.index
                    onHoveredIn: overview.index = parent.index
                    onPicked: overview.pick(parent.index)
                }
            }
        }
    }
}
