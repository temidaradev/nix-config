import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth
import Quickshell.Services.Pipewire
import qs
import qs.services

// Quick toggles and session actions; details live in the bar popups and sidebar tabs.
BarPopup {
    id: win
    visible: Launcher.controlOpen
    panelWidth: 420
    onDismissed: Launcher.hideControl()
    onVisibleChanged: if (visible) TrueTone.refresh()

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property var btConnected: adapter ? Bluetooth.devices.values.filter(d => d.connected) : []

    readonly property var connections: Network.devices
        .filter(d => d.state === "connected" && d.connection && d.type !== "bridge" && d.type !== "loopback"
            && !d.name.startsWith("docker") && !d.name.startsWith("br-") && !d.name.startsWith("vmnet") && !d.name.startsWith("veth"))
        .map(d => ({ name: d.connection, type: d.type, device: d.name }))

    property int nightTemp: 6500
    readonly property bool nightOn: nightTemp < 6500
    FileView {
        id: nightFile
        path: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/quickshell/night.json"
        printErrors: false
        onLoaded: {
            try {
                const j = JSON.parse(text())
                if (typeof j.temperature === "number") win.nightTemp = j.temperature
            } catch (e) {}
        }
    }
    Process {
        id: nightCtl
        command: []
        onExited: nightFile.reload()
    }
    function toggleNight() {
        const next = nightOn ? 6500 : 4000
        nightTemp = next
        nightCtl.command = ["shell-sidebar-backend", "action", JSON.stringify({ op: "night", value: next })]
        nightCtl.running = true
    }

    function runAndClose(cmd) { Quickshell.execDetached(cmd); Launcher.hideControl() }

    readonly property PwNode sink: Pipewire.defaultAudioSink
    PwObjectTracker { objects: [win.sink] }
    readonly property bool muted: sink?.audio?.muted ?? false

    component MiniButton: Plate {
        property string label
        property bool on: false
        signal clicked
        implicitWidth: lab.implicitWidth + 18
        height: 28; width: implicitWidth; radius: 14
        color: on ? Theme.accent : Theme.ink(0x18)
        Text { id: lab; anchors.centerIn: parent; text: label; color: on ? Theme.onAccent : Theme.fg; font.family: Theme.font; font.pointSize: Theme.smallSize }
        MouseArea { anchors.fill: parent; onClicked: parent.clicked() }
    }

    Flow {
        width: parent.width; spacing: 8
        Tile {
            width: (parent.width - 8) / 2
            glyph: "󰂯"; label: "Bluetooth"; expandable: win.adapter !== null
            on: win.adapter?.enabled ?? false
            sub: !win.adapter ? "Off (radio blocked)" : (win.btConnected.length > 0 ? win.btConnected.map(d => d.name).join(", ") : (on ? "On" : "Off"))
            onClicked: Devices.setBluetooth(!(win.adapter?.enabled ?? false))
            onExpand: Launcher.openSidebar("bluetooth")
        }
        Tile {
            width: (parent.width - 8) / 2
            glyph: Notifs.dnd ? "󰂛" : "󰂚"; label: "Do not disturb"
            on: Notifs.dnd; sub: on ? "Popups hidden" : "Popups shown"
            onClicked: Notifs.dnd = !Notifs.dnd
        }
        Tile {
            width: (parent.width - 8) / 2
            glyph: win.connections.some(c => c.type === "wifi") ? "󰤨" : "󰈀"; label: "Network"; expandable: true
            on: win.connections.length > 0
            sub: win.connections.length > 0 ? win.connections.map(c => c.name).join(", ") : "Disconnected"
            onClicked: Launcher.openSidebar("network")
            onExpand: Launcher.openSidebar("network")
        }
        Tile {
            width: (parent.width - 8) / 2
            glyph: Idle.inhibit ? "󰅶" : "󰾪"; label: "Stay awake"
            on: Idle.inhibit; sub: on ? "No dim, lock or sleep" : "Lock after " + Idle.fmt(Idle.cur.lock)
            onClicked: Idle.inhibit = !Idle.inhibit
        }
        Tile {
            width: (parent.width - 8) / 2
            glyph: "󰸉"; label: "Wallpaper"; sub: "Pick an image"
            onClicked: Launcher.toggleWallpaper()
        }
        Tile {
            width: (parent.width - 8) / 2
            glyph: "󰩭"; label: "Screenshot"; sub: "Pick an area"
            onClicked: { Launcher.hideControl(); Capture.shotArea() }
        }
    }

    Plate {
        width: parent.width; height: lightCol.implicitHeight + 24; radius: 16; color: Theme.ink(0x10)
        Column {
            id: lightCol
            x: 12; y: 12; width: parent.width - 24; spacing: 8
            PopupSlider {
                glyph: win.muted ? "󰖁" : "󰕾"; muted: win.muted; target: win.sink?.audio?.volume ?? 0
                onMoved: if (win.sink?.audio) win.sink.audio.volume = value
                onToggleMute: if (win.sink?.audio) win.sink.audio.muted = !win.muted
            }
            PopupSlider { visible: Brightness.present; glyph: "󰃟"; target: Brightness.level; onMoved: Brightness.set(value) }
            PopupSlider { visible: KbdLight.present; glyph: "󰌌"; target: KbdLight.level; onMoved: KbdLight.set(value) }
            Flow { width: parent.width; spacing: 6; topPadding: 2
                MiniButton { label: win.nightOn ? ("󰖔  Night " + win.nightTemp + "K") : "󰖔  Night Light"; on: win.nightOn; onClicked: win.toggleNight() }
                MiniButton { visible: Brightness.autoAvailable; label: "󰃠  Auto"; on: Brightness.auto; onClicked: Brightness.setAuto(!Brightness.auto) }
                MiniButton { visible: TrueTone.available; label: "󰔎  True Tone"; on: TrueTone.enabled; onClicked: TrueTone.toggle() }
            }
        }
    }

    Plate {
        visible: Power.profile !== "" || Battery.hasChargeControl
        width: parent.width; height: pwrCol.implicitHeight + 22; radius: 16; color: Theme.ink(0x10)
        Column {
            id: pwrCol
            x: 12; y: 10; width: parent.width - 24; spacing: 8
            Item { width: parent.width; height: 20
                Text { anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; text: "󱐋  Power & Battery"; color: Theme.fg; font.family: Theme.font; font.pointSize: Theme.fontSize; font.bold: true }
                Text {
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    text: (Power.profile || "—") + (Battery.hasChargeControl ? ("  ·  " + (Battery.chargeLimit < 100 ? Battery.chargeLimit + "% cap" : "100%")) : "")
                    color: Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.smallSize
                }
            }
            Segmented {
                options: [{ label: "Saver", value: "power-saver" }, { label: "Balanced", value: "balanced" }, { label: "Performance", value: "performance" }]
                current: Power.profile
                onChosen: v => Power.set(v)
            }
            Segmented {
                visible: Battery.hasChargeControl
                options: [{ label: "Stop at 80%", value: false }, { label: "Charge to 100%", value: true }]
                current: Battery.chargeLimit >= 100
                onChosen: v => v ? Battery.setChargeFull() : Battery.setChargeLimit(80)
            }
        }
    }

    Plate {
        visible: Fan.present
        width: parent.width; height: fanCol.implicitHeight + 22; radius: 16; color: Theme.ink(0x10)
        Column {
            id: fanCol
            x: 12; y: 10; width: parent.width - 24; spacing: 8
            Item { width: parent.width; height: 20
                Text { id: fanTitle; anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; text: "󰈐  Fan control"; color: Theme.fg; font.family: Theme.font; font.pointSize: Theme.fontSize; font.bold: true }
                Text {
                    anchors.left: fanTitle.right; anchors.leftMargin: 8; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    horizontalAlignment: Text.AlignRight; elide: Text.ElideRight
                    text: Fan.status + "  ·  " + Fan.rpm + " RPM"
                    color: Fan.error !== "" ? Theme.red : Theme.fgDim
                    font.family: Theme.font; font.pointSize: Theme.smallSize
                }
            }
            Segmented {
                enabled: Fan.writable && !Fan.busy
                opacity: Fan.writable ? 1 : 0.45
                options: [{ label: "Auto", value: 0 }, { label: "5200", value: 5200 }, { label: "Max", value: Fan.maxRpm }]
                current: Fan.manual ? Fan.activeRpm : 0
                onChosen: v => v === 0 ? Fan.auto() : Fan.set(v)
            }
            Text {
                visible: !Fan.writable || Fan.error !== ""
                width: parent.width; wrapMode: Text.WordWrap
                text: !Fan.writable ? "Read-only in kernel (missing fan-guard-keys in DT)" : Fan.error
                color: Fan.error !== "" ? Theme.red : Theme.fgDim
                font.family: Theme.font; font.pointSize: Theme.smallSize - 1
            }
        }
    }

    Plate {
        visible: Trackpad.present
        width: parent.width; height: tpCol.implicitHeight + 22; radius: 16; color: Theme.ink(0x10)
        Column {
            id: tpCol
            x: 12; y: 10; width: parent.width - 24; spacing: 8
            Item { width: parent.width; height: 20
                Text { id: tpTitle; anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; text: "󰟸  Trackpad click"; color: Theme.fg; font.family: Theme.font; font.pointSize: Theme.fontSize; font.bold: true }
                Text {
                    anchors.left: tpTitle.right; anchors.leftMargin: 8; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    horizontalAlignment: Text.AlignRight; elide: Text.ElideRight
                    text: Trackpad.status; color: Trackpad.error !== "" ? Theme.red : Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.smallSize
                }
            }
            Segmented {
                enabled: !Trackpad.busy
                options: [{ label: "Light", value: "light" }, { label: "Medium", value: "medium" }, { label: "Firm", value: "firm" }]
                current: Trackpad.strength === 0 ? Trackpad.level : ""
                onChosen: v => Trackpad.setPreset(v)
            }
        }
    }

    Row {
        width: parent.width; height: 32; spacing: 6
        layoutDirection: Qt.RightToLeft
        component SessionButton: BarButton {
            property string glyph
            padding: 10; implicitHeight: 32
            BarText { text: glyph; font.pointSize: 13 }
        }
        SessionButton { glyph: "⏻"; onClicked: { Launcher.hideControl(); Launcher.toggleSession() } }
        SessionButton { glyph: "󰜉"; onClicked: win.runAndClose(["systemctl", "reboot"]) }
        SessionButton { glyph: "󰍃"; onClicked: { Niri.quit(); Launcher.hideControl() } }
        SessionButton { glyph: "󰌾"; onClicked: { Launcher.hideControl(); Lock.lock() } }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: Quickshell.env("USER") + "@" + Niri.hostname
            color: Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.smallSize
        }
    }
}
