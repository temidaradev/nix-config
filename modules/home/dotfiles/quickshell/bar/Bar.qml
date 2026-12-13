import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.Services.Pipewire
import Quickshell.Bluetooth
import qs
import qs.services

PanelWindow {
    id: bar
    anchors { top: true; left: true; right: true }
    implicitHeight: Theme.barHeight
    color: Theme.panelBg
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
        width: 1; height: 16
        anchors.verticalCenter: parent.verticalCenter
        color: Theme.ink(0x33)
    }

    Item {
        anchors.fill: parent
        anchors.leftMargin: 4
        anchors.rightMargin: 4
        HoverHandler { onHoveredChanged: if (hovered) Launcher.pointerScreen = bar.screen }

        // ---------------- left ----------------
        Row {
            anchors.left: parent.left
            height: parent.height
            spacing: 4

            BarButton {   // app drawer
                padding: 6
                color: Launcher.open ? Theme.ink(0x40) : (hovered ? Theme.ink(0x2a) : "transparent")
                IconImage {
                    anchors.verticalCenter: parent.verticalCenter
                    implicitSize: 20
                    source: Quickshell.iconPath("nix-snowflake", "start-here")
                }
                onClicked: Launcher.toggle()
            }

            Workspaces { screenName: bar.screen.name }

            WindowTitle {}
        }

        // ---------------- centre: clock + now playing, one button -> dashboard ----------------
        BarButton {
            id: nowPlaying
            anchors.horizontalCenter: parent.horizontalCenter
            padding: 10
            color: Launcher.dashOpen ? Theme.ink(0x40) : (hovered ? Theme.ink(0x2a) : "transparent")
            onClicked: e => {
                if (e.button === Qt.LeftButton) Launcher.toggleDash(nowPlaying.mapToItem(null, 0, 0).x + nowPlaying.width / 2)
                else if (Media.player && e.button === Qt.MiddleButton) Media.player.togglePlaying()
                else if (Media.player) Media.player.next()
            }

                MiniMeter { visible: Theme.steins }
                Sep { visible: Theme.steins }
                BarText { text: Qt.formatDateTime(clock.date, Settings.s.bar.dateFormat); color: Theme.fgDim }
                BarText { text: Qt.formatDateTime(clock.date, Settings.s.bar.clockFormat); font.bold: true }
                Sep { visible: Settings.s.bar.nowPlaying && Media.player !== null }
                readonly property real progress: Media.player && Media.player.length > 0 ? Math.min(1, Media.player.position / Media.player.length) : 0

                Rectangle {
                    visible: Settings.s.bar.nowPlaying && Media.player !== null
                    anchors.verticalCenter: parent.verticalCenter
                    width: 22; height: 22; radius: Theme.r(3); color: Theme.bg3
                    clip: true
                    Image {
                        anchors.fill: parent
                        source: Media.artUrl
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        smooth: true; mipmap: true; sourceSize: Qt.size(44, 44)
                    }
                    Text { visible: Media.artUrl === ""; anchors.centerIn: parent; text: "󰝚"; color: Theme.fgDim; font.family: Theme.font; font.pointSize: 10 }
                }
                Item {   // marquee
                    id: marquee
                    visible: Settings.s.bar.nowPlaying && Media.player !== null
                    anchors.verticalCenter: parent.verticalCenter
                    readonly property string full: Media.title + (Media.artist ? "  ·  " + Media.artist : "")
                    readonly property bool overflow: label.implicitWidth > Settings.s.bar.marqueeWidth
                    width: Math.min(label.implicitWidth, Settings.s.bar.marqueeWidth)
                    height: label.implicitHeight
                    clip: true
                    BarText {
                        id: label
                        anchors.verticalCenter: undefined
                        text: marquee.full
                        SequentialAnimation on x {
                            id: scroll
                            running: marquee.overflow && !nowPlaying.hovered && !Theme.reducedMotion && !Battery.saving
                            loops: Animation.Infinite
                            PauseAnimation { duration: 2000 }
                            NumberAnimation { from: 0; to: marquee.width - label.implicitWidth - 12; duration: Math.max(1000, (label.implicitWidth - marquee.width) * 25); easing.type: Easing.Linear }
                            PauseAnimation { duration: 1200 }
                            NumberAnimation { to: 0; duration: 400; easing.type: Easing.InOutQuad }
                            onRunningChanged: if (!running) label.x = 0
                        }
                    }
                }
                Rectangle {   // progress line
                    parent: nowPlaying
                    visible: Settings.s.bar.nowPlaying && Media.player !== null
                    anchors.bottom: parent.bottom; anchors.bottomMargin: 3
                    anchors.left: parent.left; anchors.leftMargin: 8
                    width: (parent.width - 16) * nowPlaying.progress
                    height: 2; radius: Theme.r(1); color: Theme.accent
                }
                Rectangle {
                    parent: nowPlaying
                    visible: Settings.s.bar.nowPlaying && Media.player !== null
                    anchors.bottom: parent.bottom; anchors.bottomMargin: 3
                    anchors.left: parent.left; anchors.leftMargin: 8
                    width: parent.width - 16; height: 2; radius: Theme.r(1); color: Theme.ink(0x22); z: -1
                }
        }

        // ---------------- right ----------------
        Row {
            id: rightRow
            readonly property real fullWidth: width + (cpuSpark.visible ? 0 : cpuSpark.width + 4) + (memSpark.visible ? 0 : memSpark.width + 4) + (netBtn.visible || !Settings.s.bar.network ? 0 : netBtn.implicitWidth + spacing)
            readonly property real room: parent.width / 2 - nowPlaying.width / 2 - 8
            property bool compact: false
            function fit() { compact = fullWidth > room - (compact ? 48 : 0) }
            onFullWidthChanged: Qt.callLater(fit)
            onRoomChanged: Qt.callLater(fit)
            anchors.right: parent.right
            height: parent.height
            spacing: 2

            Tray { bar: bar; visible: Settings.s.bar.tray }

            Sep {}

            BarButton {   // keyboard layout
                visible: Settings.s.bar.layout
                menu: "layout"
                BarText { text: Niri.layout || "us"; font.bold: true }
                onClicked: e => e.button === Qt.LeftButton ? pop() : Niri.nextLayout()
                onWheel: e => Niri.action("switch-layout", e.angleDelta.y > 0 ? "prev" : "next")
            }

            BarButton {   // volume
                visible: Settings.s.bar.volume
                menu: "volume"
                BarText { text: bar.muted ? "󰖁" : (bar.volume < 0.01 ? "󰕿" : bar.volume < 0.5 ? "󰖀" : "󰕾"); font.pointSize: 12 }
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
                menu: "bluetooth"
                readonly property var adapter: Bluetooth.defaultAdapter
                readonly property bool on: adapter?.enabled ?? false
                readonly property bool linked: on && Bluetooth.devices.values.some(d => d.connected)
                BarText { text: !btBtn.on ? "󰂲" : btBtn.linked ? "󰂱" : "󰂯"; color: btBtn.on ? Theme.fg : Theme.fgDim; font.pointSize: 12 }
                onClicked: e => { if (e.button === Qt.RightButton) Devices.setBluetooth(!btBtn.on); else pop() }
            }

            BarButton {   // laptop battery (only on laptops)
                visible: Battery.present
                menu: "battery"
                BarText { text: Battery.glyph; color: Battery.low ? Theme.red : (Battery.charging ? Theme.green : Theme.fg); font.pointSize: 12 }
                BarText { text: Battery.pct + "%"; font.pointSize: Theme.smallSize; color: Battery.low ? Theme.red : Theme.fg }
                onClicked: pop()
            }

            BarButton {   // peripheral batteries (only when something reports one)
                id: devBtn
                visible: Settings.s.bar.battery && Devices.all.some(d => !d.key.startsWith("mouse:"))
                menu: "devices"
                color: ["devices", "buds", "sony", "airpods"].includes(Launcher.menu) ? Theme.ink(0x40) : (hovered ? Theme.ink(0x2a) : "transparent")
                Repeater {
                    model: Devices.all.filter(d => !d.key.startsWith("mouse:"))
                    Row {
                        required property var modelData
                        spacing: 3
                        anchors.verticalCenter: parent.verticalCenter
                        BarText { text: modelData.glyph; color: modelData.pct < 20 ? Theme.red : Theme.fg; font.pointSize: 11 }
                        BarText { text: modelData.pct + "%"; font.pointSize: Theme.smallSize }
                    }
                }
                onClicked: e => {
                    const x = devBtn.mapToItem(null, 0, 0).x + devBtn.width / 2
                    if (e.button !== Qt.LeftButton) pop()
                    else if (Devices.hasBuds) Launcher.toggleMenu("buds", x)
                    else if (Devices.hasSony) Launcher.toggleMenu("sony", x)
                    else if (Devices.hasAirPods) Launcher.toggleMenu("airpods", x)
                    else pop()
                }
            }

            Repeater {   // mouse batteries, separate from headphones
                model: Settings.s.bar.battery ? Mouse.mice : []
                BarButton {
                    required property var modelData
                    menu: "devices"
                    BarText { text: modelData.charging ? "󰂄" : "󰍽"; color: modelData.level < 20 ? Theme.red : Theme.fg; font.pointSize: 11 }
                    BarText { text: modelData.level + "%"; font.pointSize: Theme.smallSize }
                    onClicked: pop()
                }
            }

            Sep {}

            BarButton {   // cpu sparkline
                visible: Settings.s.bar.cpu
                menu: "cpu"
                BarText { text: "󰻠"; color: Theme.accent; font.pointSize: 12 }
                Sparkline { id: cpuSpark; visible: !rightRow.compact; values: SysStats.cpuHist }
                BarText { text: Math.round(SysStats.cpu) + "%"; font.pointSize: Theme.smallSize; width: 30; horizontalAlignment: Text.AlignRight }
                onClicked: pop()
            }

            BarButton {   // memory sparkline
                visible: Settings.s.bar.memory
                menu: "memory"
                BarText { text: "󰍛"; color: Theme.green; font.pointSize: 12 }
                Sparkline { id: memSpark; visible: !rightRow.compact; values: SysStats.memHist; color: Theme.green }
                BarText { text: Math.round(SysStats.memUsed / SysStats.memTotal * 100 || 0) + "%"; font.pointSize: Theme.smallSize; width: 30; horizontalAlignment: Text.AlignRight }
                onClicked: pop()
            }

            BarButton {   // temperatures
                visible: Settings.s.bar.temps
                id: tempBtn
                color: Launcher.tempOpen ? Theme.ink(0x40) : (hovered ? Theme.ink(0x2a) : "transparent")
                BarText { text: "󰔏"; color: SysStats.temp > 80 ? Theme.red : Theme.accent; font.pointSize: 12 }
                BarText { text: Math.round(SysStats.temp) + "°"; font.pointSize: Theme.smallSize }
                readonly property bool showGpuLoad: SysStats.gpuAvailable && !Battery.saving
                BarText { visible: SysStats.gpuTemp > 0 || tempBtn.showGpuLoad; text: "󰢮"; color: SysStats.gpuTemp > 85 ? Theme.red : Theme.accent; font.pointSize: 12 }
                BarText { visible: tempBtn.showGpuLoad; text: Math.round(SysStats.gpu) + "%"; font.pointSize: Theme.smallSize; width: 30; horizontalAlignment: Text.AlignRight }
                BarText { visible: SysStats.gpuTemp > 0; text: Math.round(SysStats.gpuTemp) + "°"; font.pointSize: Theme.smallSize }
                onClicked: Launcher.toggleTemps(tempBtn.mapToItem(null, 0, 0).x + tempBtn.width / 2)
            }

            BarButton {   // disk usage of /
                visible: Settings.s.bar.disk
                id: diskBtn
                readonly property var rootDisk: SysStats.disks.find(d => d.mount === "/")
                color: Launcher.diskOpen ? Theme.ink(0x40) : (hovered ? Theme.ink(0x2a) : "transparent")
                BarText { text: "󰋊"; color: Theme.accent; font.pointSize: 12 }
                BarText { text: diskBtn.rootDisk ? diskBtn.rootDisk.pct + "%" : "–"; font.pointSize: Theme.smallSize }
                onClicked: Launcher.toggleDisks(diskBtn.mapToItem(null, 0, 0).x + diskBtn.width / 2)
            }

            BarButton {   // network speed
                id: netBtn
                visible: Settings.s.bar.network && !rightRow.compact
                menu: "network"
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: -2
                    Row { spacing: 3
                        BarText { text: "󰁅"; color: Theme.accent; font.pointSize: 7 }
                        BarText { text: SysStats.fmtRate(SysStats.rx); font.pointSize: 7 } }
                    Row { spacing: 3
                        BarText { text: "󰁝"; color: Theme.accent; font.pointSize: 7 }
                        BarText { text: SysStats.fmtRate(SysStats.tx); font.pointSize: 7 } }
                }
                onClicked: pop()
            }

            Sep {}

            BarButton {   // notifications
                visible: Settings.s.bar.notifications
                id: bellBtn
                color: Launcher.notifOpen ? Theme.ink(0x40) : (hovered ? Theme.ink(0x2a) : "transparent")
                BarText { text: Notifs.dnd ? "󰂛" : (Notifs.count > 0 ? "󰂚" : "󰂜"); font.pointSize: 12 }
                BarText { visible: Notifs.count > 0; text: String(Notifs.count); color: Theme.accent; font.bold: true; font.pointSize: Theme.smallSize }
                onClicked: e => e.button === Qt.RightButton ? Notifs.dnd = !Notifs.dnd : Launcher.toggleNotifs(bellBtn.mapToItem(null, 0, 0).x + bellBtn.width / 2)
            }

            BarButton {   // control center
                visible: Settings.s.bar.control
                color: Launcher.controlOpen ? Theme.ink(0x40) : (hovered ? Theme.ink(0x2a) : "transparent")
                BarText { text: "󰒓"; font.pointSize: 12 }
                onClicked: Launcher.toggleControl()
            }

            BarButton {   // sidebar
                visible: Settings.s.bar.sidebar
                color: Launcher.sidebarOpen ? Theme.ink(0x40) : (hovered ? Theme.ink(0x2a) : "transparent")
                BarText { text: "󰨝"; font.pointSize: 12 }
                onClicked: Launcher.toggleSidebar()
            }
        }
    }
}
