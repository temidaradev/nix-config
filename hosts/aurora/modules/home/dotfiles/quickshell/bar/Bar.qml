import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.Services.Pipewire
import Quickshell.Services.SystemTray
import Quickshell.Bluetooth
import qs
import qs.services

PanelWindow {
    id: bar
    anchors { top: true; left: true; right: true }
    implicitHeight: Theme.barHeight
    color: Theme.islands ? "transparent" : Theme.panelBg
    WlrLayershell.namespace: "qs-bar"

    SystemClock { id: clock; precision: /s/.test(Settings.s.bar.clockFormat + Settings.s.bar.dateFormat) ? SystemClock.Seconds : SystemClock.Minutes }

    readonly property PwNode sink: Pipewire.defaultAudioSink
    PwObjectTracker { objects: [bar.sink] }
    readonly property real volume: sink?.audio?.volume ?? 0
    readonly property bool muted: sink?.audio?.muted ?? false

    // Steins;Gate: a nixie-amber filament along the bar's lower edge
    Rectangle {
        visible: Theme.steins
        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
        height: 1
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 0.5; color: Theme.accent }
            GradientStop { position: 1.0; color: "transparent" }
        }
    }

    component Sep: Rectangle {
        width: 1; height: 14
        anchors.verticalCenter: parent.verticalCenter
        color: Theme.ink(0x22)
    }

    Item {
        id: barInner
        anchors.fill: parent
        anchors.leftMargin: Theme.islands ? 14 : 4
        anchors.rightMargin: Theme.islands ? 14 : 4
        readonly property bool notched: bar.screen.name === "eDP-1" && Theme.notchWidth > 0
        readonly property real notchHalf: Theme.notchWidth / 2 + ((Media.player !== null && Media.playing) || AirPods.connected ? 50 : 0)
        readonly property real leftBudget: notched
            ? Math.max(120, width / 2 - notchHalf - 12)
            : Math.max(120, width - rightRow.width - 16)
        HoverHandler { onHoveredChanged: if (hovered) Launcher.pointerScreen = bar.screen }

        Island { x: leftRow.x - 6; width: leftRow.width + 12 }
        Island { x: rightRow.x - 6; width: rightRow.width + 12 }

        // ---------------- left ----------------
        Row {
            id: leftRow
            anchors.left: parent.left
            height: parent.height
            spacing: 4

            BarButton {   // app drawer
                id: appBtn
                padding: 6
                color: Launcher.open ? Theme.ink(0x40) : (hovered ? Theme.ink(0x2a) : "transparent")
                IconImage {
                    anchors.verticalCenter: parent.verticalCenter
                    implicitSize: 20
                    source: Quickshell.iconPath("nix-snowflake", "start-here")
                }
                onClicked: Launcher.toggle()
            }

            Workspaces { id: ws; screenName: bar.screen.name }

            WindowTitle {
                maxWidth: Math.min(340, Math.max(0, barInner.leftBudget - appBtn.width - ws.width - 12))
            }
        }

        // ---------------- right ----------------
        Row {
            id: rightRow
            readonly property bool notched: barInner.notched
            property bool compact: notched
            anchors.right: parent.right
            height: parent.height
            spacing: 3

            Tray { id: tray; bar: bar; visible: Settings.s.bar.tray }

            Sep { visible: Settings.s.bar.tray && SystemTray.items.values.length > 0 }

            BarButton {   // keyboard layout
                visible: Settings.s.bar.layout
                padding: 6
                menu: "layout"
                BarText { text: Niri.layout || "us"; font.bold: true }
                onClicked: e => e.button === Qt.LeftButton ? pop() : Niri.nextLayout()
                onWheel: e => Niri.action("switch-layout", e.angleDelta.y > 0 ? "prev" : "next")
            }

            BarButton {   // volume
                visible: Settings.s.bar.volume
                padding: 6
                menu: "volume"
                BarText { text: bar.muted ? "󰖁" : (bar.volume < 0.01 ? "󰕿" : bar.volume < 0.5 ? "󰖀" : "󰕾"); font.pointSize: 15 }
                onClicked: e => {
                    if (e.button === Qt.LeftButton) pop()
                    else if (bar.sink?.audio) bar.sink.audio.muted = !bar.sink.audio.muted
                }
                onWheel: e => {
                    if (!bar.sink?.audio) return
                    const v = bar.sink.audio.volume + (e.angleDelta.y > 0 ? 0.05 : -0.05)
                    bar.sink.audio.volume = Math.max(0, Math.min(1, v))
                }
            }

            BarButton {   // bluetooth
                visible: Settings.s.bar.bluetooth
                id: btBtn
                padding: 6
                menu: "bluetooth"
                readonly property var adapter: Bluetooth.defaultAdapter
                readonly property bool on: adapter?.enabled ?? false
                readonly property bool linked: on && Bluetooth.devices.values.some(d => d.connected)
                BarText { text: !btBtn.on ? "󰂲" : btBtn.linked ? "󰂱" : "󰂯"; color: btBtn.on ? Theme.fg : Theme.fgDim; font.pointSize: 15 }
                onClicked: e => { if (e.button === Qt.RightButton) Devices.setBluetooth(!btBtn.on); else pop() }
            }

            BarButton {   // laptop battery (only on laptops)
                visible: Battery.present
                padding: 6
                menu: "battery"
                BarText { text: Battery.glyph; color: Battery.low ? Theme.red : (Battery.charging ? Theme.green : Theme.fg); font.pointSize: 15 }
                BarText { text: Battery.pct + "%"; font.pointSize: 10; color: Battery.low ? Theme.red : Theme.fg }
                onClicked: pop()
            }

            BarButton {   // peripheral batteries (deduplicated; one entry per device)
                id: devBtn
                padding: 6
                visible: Settings.s.bar.battery && Devices.all.some(d => !d.key.startsWith("mouse:"))
                menu: "devices"
                color: ["devices", "buds", "sony", "airpods"].includes(Launcher.menu) ? Theme.ink(0x40) : (hovered ? Theme.ink(0x2a) : "transparent")
                Repeater {
                    model: Devices.all.filter(d => !d.key.startsWith("mouse:"))
                    Row {
                        required property var modelData
                        spacing: 4
                        anchors.verticalCenter: parent.verticalCenter
                        BarText { text: modelData.glyph; color: modelData.pct < 20 ? Theme.red : Theme.fg; font.pointSize: 15 }
                        BarText { text: modelData.pct + "%"; font.pointSize: 10 }
                    }
                }
                onClicked: e => {
                    if (e.button !== Qt.LeftButton) pop()
                    else if (Devices.hasBuds) Launcher.toggleMenu("buds", devBtn.mapToItem(null, 0, 0).x + devBtn.width / 2)
                    else if (Devices.hasSony) Launcher.toggleMenu("sony", devBtn.mapToItem(null, 0, 0).x + devBtn.width / 2)
                    else if (Devices.hasAirPods) Launcher.toggleMenu("airpods", devBtn.mapToItem(null, 0, 0).x + devBtn.width / 2)
                    else pop()
                }
            }

            Repeater {   // mouse batteries (helper-owned, hidden in Devices.all)
                model: Settings.s.bar.battery ? Mouse.mice : []
                BarButton {
                    required property var modelData
                    padding: 6
                    menu: "devices"
                    BarText { text: modelData.charging ? "󰂄" : "󰍽"; color: modelData.level < 20 ? Theme.red : Theme.fg; font.pointSize: 15 }
                    BarText { text: modelData.level + "%"; font.pointSize: 10 }
                    onClicked: pop()
                }
            }

            Sep {}

            BarButton {   // network speed (fixed width so changing rates never move icons)
                id: netBtn
                visible: Settings.s.bar.network
                padding: 6
                menu: "network"
                width: 96
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 0
                    Row { spacing: 4
                        BarText { text: "󰁅"; color: Theme.accent; font.pointSize: 9 }
                        BarText { text: SysStats.fmtRate(SysStats.rx); font.pointSize: 9 } }
                    Row { spacing: 4
                        BarText { text: "󰁝"; color: Theme.accent; font.pointSize: 9 }
                        BarText { text: SysStats.fmtRate(SysStats.tx); font.pointSize: 9 } }
                }
                onClicked: pop()
            }

            BarButton {   // single compact system status button; details in its popup
                id: sysBtn
                padding: 6
                visible: Settings.s.bar.cpu || Settings.s.bar.memory || Settings.s.bar.temps || Settings.s.bar.disk || Settings.s.bar.network
                menu: "system"
                color: Launcher.menu === "system" ? Theme.ink(0x40) : (hovered ? Theme.ink(0x2a) : "transparent")
                BarText { text: "󰓅"; color: SysStats.temp > 85 ? Theme.red : Theme.accent; font.pointSize: 15 }
                BarText { text: Math.round(SysStats.temp) + "°"; font.pointSize: 10 }
                onClicked: pop()
            }

            Sep {}

            BarButton {   // notifications
                visible: Settings.s.bar.notifications
                id: bellBtn
                padding: 6
                color: Launcher.notifOpen ? Theme.ink(0x40) : (hovered ? Theme.ink(0x2a) : "transparent")
                BarText { text: Notifs.dnd ? "󰂛" : (Notifs.count > 0 ? "󰂚" : "󰂜"); font.pointSize: 15 }
                BarText { visible: Notifs.count > 0; text: String(Notifs.count); color: Theme.accent; font.bold: true; font.pointSize: 10 }
                onClicked: e => e.button === Qt.RightButton ? Notifs.dnd = !Notifs.dnd : Launcher.toggleNotifs(bellBtn.mapToItem(null, 0, 0).x + bellBtn.width / 2)
            }

            BarButton {   // control center
                visible: Settings.s.bar.control
                padding: 6
                color: Launcher.controlOpen ? Theme.ink(0x40) : (hovered ? Theme.ink(0x2a) : "transparent")
                BarText { text: "󰒓"; font.pointSize: 15 }
                onClicked: Launcher.toggleControl()
            }

            Sep {}

            BarButton {   // clock: opens the dashboard panel
                id: clockBtn
                padding: 8
                color: Launcher.sidebarOpen ? Theme.ink(0x40) : (hovered ? Theme.ink(0x2a) : "transparent")
                BarText { text: Qt.formatDateTime(clock.date, Settings.s.bar.dateFormat); visible: !rightRow.compact; color: Theme.fgDim; font.pointSize: 10 }
                BarText { text: Qt.formatDateTime(clock.date, Settings.s.bar.clockFormat); font.bold: true }
                onClicked: e => {
                    if (e.button === Qt.LeftButton) Launcher.toggleSidebar()
                    else if (Media.player && e.button === Qt.MiddleButton) Media.player.togglePlaying()
                    else if (Media.player) Media.player.next()
                }
            }
        }
    }
}
