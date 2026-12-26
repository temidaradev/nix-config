import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import qs
import qs.services

// Dock: pinned apps, then whatever else is running. Exists only while shown.
//
// Magnification is computed in one place (`layout`) from the pointer and a
// 0..1 strength: every icon has a resting slot, sizes follow a cosine bump
// around the pointer, and the row is shifted so the spot under the pointer
// stays under it. The window itself never changes size.
PanelWindow {
    id: dock
    anchors { bottom: true; left: true; right: true }
    implicitHeight: 190
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    mask: Region { item: hot }
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "qs-dock"

    readonly property real icon: 56          // resting size
    readonly property real big: Theme.reducedMotion ? icon : 92
    readonly property real gap: 10
    readonly property real sepW: 17
    readonly property real reach: 150        // how far the bump extends
    readonly property real floorY: height - 24   // where icons stand

    readonly property var items: {
        const out = [], at = {}
        for (const id of Settings.s.pinned) {
            const e = Apps.all.find(a => a.id.toLowerCase() === id.toLowerCase())
            if (e && !at[e.id]) out.push(at[e.id] = { id: e.id, entry: e, name: e.name, wins: [], pinned: true })
        }
        for (const w of Niri.windows) {
            const e = Apps.entry(w.app_id), id = e ? e.id : w.app_id
            if (!at[id]) out.push(at[id] = { id, entry: e, name: e ? e.name : w.app_id, wins: [], pinned: false, app: w.app_id })
            at[id].wins.push(w)
        }
        return out
    }
    readonly property int split: items.findIndex(i => !i.pinned)      // first unpinned app
    readonly property real restW: items.length * (icon + gap) - gap + (split > 0 ? sepW : 0)

    readonly property bool inside: area.containsMouse     // the input mask limits this to the dock itself
    property real px: 0                      // pointer, from the left end of the resting row
    property real strength: dock.inside ? 1 : 0
    Behavior on strength { enabled: !Theme.reducedMotion; NumberAnimation { duration: 140; easing.type: Easing.OutQuad } }
    readonly property var layout: {
        const n = items.length, slots = [], left = (width - restW) / 2
        let x = 0, grown = 0, before = 0
        for (let i = 0; i < n; i++) {
            if (i === split && i > 0) x += sepW
            const d = Math.abs(x + icon / 2 - px)
            const size = icon + (big - icon) * strength * (d < reach ? (1 + Math.cos(Math.PI * d / reach)) / 2 : 0)
            const extra = size - icon
            // how much of this icon's growth lies left of the pointer
            const part = Math.max(0, Math.min(1, (px - x + gap / 2) / (icon + gap)))
            slots.push({ x: x + grown, size })
            grown += extra; before += extra * part
            x += icon + gap
        }
        const shift = left - before
        for (const s of slots) s.x += shift
        return { slots, from: shift, to: shift + restW + grown }
    }
    readonly property int hovered: {
        if (!dock.inside) return -1
        return layout.slots.findIndex(s => area.mouseX >= s.x - gap / 2 && area.mouseX < s.x + s.size + gap / 2)
    }

    function open(item, fresh) {
        if (item.wins.length === 0 || fresh) { if (item.entry) Apps.launch(item.entry); return true }
        // clicking again walks through the app's windows
        const at = item.wins.findIndex(w => w.id === Niri.focusedWindow)
        Niri.focusWindow(item.wins[(at + 1) % item.wins.length].id)
        return false
    }

    Reveal { id: reveal; duration: 200 }
    onInsideChanged: if (inside) visited = true
    property bool visited: false             // give the pointer time to arrive when opened by key
    Timer { interval: dock.visited ? 280 : 1800; running: !dock.inside; onTriggered: Launcher.dockOpen = false }

    Item {
        id: hot
        x: dock.layout.from - 26; width: dock.layout.to - dock.layout.from + 52
        anchors.bottom: parent.bottom
        height: 24 + dock.icon + 14 + (dock.big - dock.icon) * dock.strength
    }

    Item {
        anchors.fill: parent
        transform: Translate { y: (1 - reveal.value) * 100 }

        Rectangle {
            x: dock.layout.from - 14; width: dock.layout.to - dock.layout.from + 28
            y: dock.floorY - dock.icon - 10; height: dock.icon + 24
            radius: 24
            color: Theme.panelBg
            border.width: 1; border.color: Theme.cardBorder
        }
        Repeater {
            model: dock.items
            Item {
                id: cell
                required property var modelData
                required property int index
                readonly property var slot: dock.layout.slots[index] ?? { x: 0, size: dock.icon }
                readonly property bool focused: modelData.wins.some(w => w.id === Niri.focusedWindow)
                x: slot.x; y: dock.floorY - slot.size - hop
                width: slot.size; height: slot.size
                property real hop: 0

                Rectangle {
                    visible: cell.index === dock.split && cell.index > 0
                    x: -(dock.gap + dock.sepW) / 2 - 1; y: cell.height + cell.hop - 46; width: 1; height: 36; color: Theme.ink(0x38)
                }
                // drawn at full size and scaled down, so growing doesn't re-render the icon
                IconImage {
                    implicitSize: dock.big
                    transformOrigin: Item.TopLeft
                    scale: cell.slot.size / dock.big
                    source: cell.modelData.entry ? Quickshell.iconPath(cell.modelData.entry.icon, "application-x-executable") : Apps.icon(cell.modelData.app)
                    opacity: area.pressed && dock.hovered === cell.index ? 0.65 : 1
                }
                Rectangle {
                    visible: cell.modelData.wins.length > 0
                    x: (cell.width - width) / 2; y: cell.height + cell.hop + 4
                    width: 5; height: 5; radius: 2.5
                    color: cell.focused ? Theme.accent : Theme.fgDim
                }
                Rectangle {
                    visible: dock.hovered === cell.index
                    x: (cell.width - width) / 2; y: -height - 10
                    width: tip.implicitWidth + 22; height: 28; radius: 14
                    color: Theme.bg0; border.width: 1; border.color: Theme.cardBorder
                    Text { id: tip; anchors.centerIn: parent; text: cell.modelData.name; color: Theme.fg; font.family: Theme.font; font.pointSize: Theme.smallSize; font.weight: Font.Medium }
                }
                SequentialAnimation {     // launching: hop, like macOS
                    id: bounce
                    NumberAnimation { target: cell; property: "hop"; to: 22; duration: 210; easing.type: Easing.OutQuad }
                    NumberAnimation { target: cell; property: "hop"; to: 0; duration: 210; easing.type: Easing.InQuad }
                    onStopped: Launcher.dockOpen = false
                }
                Connections {
                    target: area
                    function onClicked(e) {
                        if (dock.hovered !== cell.index) return
                        if (!dock.open(cell.modelData, e.button === Qt.MiddleButton)) return
                        if (Theme.reducedMotion) Launcher.dockOpen = false; else bounce.start()
                    }
                }
            }
        }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.MiddleButton
        // The row is shifted to keep the pointed-at spot in place, so the
        // pointer maps straight onto the resting row.
        onPositionChanged: e => dock.px = e.x - (dock.width - dock.restW) / 2
        onEntered: dock.px = mouseX - (dock.width - dock.restW) / 2
    }
}
