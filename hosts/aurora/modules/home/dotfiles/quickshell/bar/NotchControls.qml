import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Services.Pipewire
import Quickshell.Widgets
import qs
import qs.services

// First page of the notch: an iOS-style control center in two rows of cards.
Item {
    id: page
    signal done                     // an action was taken that should close the notch
    readonly property real gap: 12
    readonly property real rowH: (height - gap) / 2
    readonly property real sideW: (width - midW - gap * 2) / 2
    readonly property real midW: 268
    readonly property PwNode sink: Pipewire.defaultAudioSink
    PwObjectTracker { objects: [page.sink] }
    readonly property bool muted: sink?.audio?.muted ?? false
    readonly property bool bt: Bluetooth.defaultAdapter?.enabled ?? false
    readonly property var btDev: Bluetooth.devices.values.find(d => d.connected) ?? null
    readonly property real memPct: SysStats.memTotal > 0 ? SysStats.memUsed / SysStats.memTotal * 100 : 0
    function run(cmd) { done(); Quickshell.execDetached(cmd) }

    component Box: Rectangle { radius: 26; color: Theme.ink(0x14); height: page.rowH }
    component Toggle: Item {
        id: t
        property string glyph
        property string label
        property string sub
        property bool on
        signal clicked
        width: (parent.width - parent.columnSpacing) / 2; height: 62
        Rectangle {
            id: disc
            anchors.verticalCenter: parent.verticalCenter
            width: 46; height: 46; radius: 23
            color: t.on ? Theme.accent : Theme.ink(tma.containsMouse ? 0x34 : 0x22)
            Text { anchors.centerIn: parent; text: t.glyph; color: t.on ? Theme.onAccent : Theme.fg; font.family: Theme.iconFont; font.pointSize: 17 }
        }
        Column {
            anchors.left: disc.right; anchors.leftMargin: 10; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            Text { width: parent.width; elide: Text.ElideRight; text: t.label; color: Theme.fg; font.family: Theme.font; font.bold: true; font.pointSize: Theme.smallSize }
            Text { width: parent.width; elide: Text.ElideRight; text: t.sub; color: Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.smallSize - 1.5 }
        }
        MouseArea { id: tma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: t.clicked() }
    }

    // ---- connectivity ----
    Box {
        width: page.sideW
        Grid {
            anchors.fill: parent; anchors.margins: 18; anchors.rightMargin: 12
            columns: 2; columnSpacing: 8; rowSpacing: parent.height - 36 - 124
            Toggle { glyph: Network.wifiEnabled ? "󰤨" : "󰤭"; label: "Wi-Fi"; sub: !Network.wifiEnabled ? "Off" : Network.current?.ssid || "On"; on: Network.wifiEnabled; onClicked: Network.toggleWifi(!Network.wifiEnabled) }
            Toggle { glyph: page.bt ? "󰂯" : "󰂲"; label: "Bluetooth"; sub: !page.bt ? "Off" : page.btDev ? page.btDev.name : "On"; on: page.bt; onClicked: Devices.setBluetooth(!page.bt) }
            Toggle { glyph: Notifs.dnd ? "󰂛" : "󰂚"; label: "Focus"; sub: Notifs.dnd ? "Silenced" : "Off"; on: Notifs.dnd; onClicked: Notifs.dnd = !Notifs.dnd }
            Toggle { glyph: "󰅶"; label: "Stay awake"; sub: Idle.inhibit ? "On" : "Off"; on: Idle.inhibit; onClicked: Idle.inhibit = !Idle.inhibit }
        }
    }

    // ---- brightness, volume, keyboard ----
    Row {
        x: page.sideW + page.gap
        width: page.midW; height: page.rowH
        spacing: page.gap
        readonly property int n: 1 + (Brightness.present ? 1 : 0) + (KbdLight.present ? 1 : 0)
        readonly property real cell: (width - spacing * (n - 1)) / n
        VSlider { visible: Brightness.present; width: parent.cell; height: parent.height; glyph: "󰃟"; target: Brightness.level; onMoved: Brightness.set(value) }
        VSlider {
            width: parent.cell; height: parent.height
            glyph: page.muted ? "󰖁" : "󰕾"; muted: page.muted; target: page.sink?.audio?.volume ?? 0
            onMoved: if (page.sink?.audio) page.sink.audio.volume = value
            onToggleMute: if (page.sink?.audio) page.sink.audio.muted = !page.muted
        }
        VSlider { visible: KbdLight.present; width: parent.cell; height: parent.height; glyph: "󰌌"; target: KbdLight.level; onMoved: KbdLight.set(value) }
    }

    // ---- now playing ----
    Box {
        x: page.sideW + page.midW + page.gap * 2
        width: page.sideW
        ClippingRectangle {
            id: art
            x: 16; y: 16; width: 60; height: 60; radius: 14; color: Theme.ink(0x22)
            Text { anchors.centerIn: parent; text: "󰝚"; color: Theme.fgDim; font.family: Theme.iconFont; font.pointSize: 20 }
            Image { anchors.fill: parent; source: Media.artUrl; fillMode: Image.PreserveAspectCrop; asynchronous: true; sourceSize: Qt.size(120, 120) }
        }
        Column {
            anchors.left: art.right; anchors.leftMargin: 12; anchors.right: parent.right; anchors.rightMargin: 16; anchors.verticalCenter: art.verticalCenter
            spacing: 2
            Text { width: parent.width; elide: Text.ElideRight; text: Media.player ? Media.title || "Unknown title" : "Not playing"; color: Theme.fg; font.family: Theme.font; font.bold: true; font.pointSize: Theme.fontSize }
            Text { width: parent.width; elide: Text.ElideRight; text: Media.player ? Media.artist : "Music and video show up here"; color: Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.smallSize - 1 }
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 16
            spacing: 14; opacity: Media.player ? 1 : 0.35; enabled: Media.player !== null
            RoundButton { implicitWidth: 44; size: 44; anchors.verticalCenter: parent.verticalCenter; glyph: "󰒮"; onClicked: Media.player.previous() }
            RoundButton { implicitWidth: 52; size: 52; anchors.verticalCenter: parent.verticalCenter; glyph: Media.playing ? "󰏤" : "󰐊"; on: Media.playing; onClicked: Media.player.togglePlaying() }
            RoundButton { implicitWidth: 44; size: 44; anchors.verticalCenter: parent.verticalCenter; glyph: "󰒭"; onClicked: Media.player.next() }
        }
    }

    // ---- activity rings ----
    Box {
        y: page.rowH + page.gap
        width: page.sideW
        Row {
            anchors.centerIn: parent
            spacing: (parent.width - 36 - 4 * 58) / 3
            Ring { glyph: "󰻠"; label: SysStats.temp > 0 ? Math.round(SysStats.temp) + " °C" : "CPU"; value: SysStats.cpu; tint: SysStats.temp > 90 ? Theme.red : Theme.accent }
            Ring { glyph: "󰢮"; label: SysStats.gpuTemp > 0 ? Math.round(SysStats.gpuTemp) + " °C" : "GPU"; value: SysStats.gpu; tint: Theme.yellow }
            Ring { glyph: "󰍛"; label: SysStats.fmtBytes(SysStats.memUsed, 1).replace(" GiB", " GB"); value: page.memPct; tint: "#bf7af0" }
            Ring { visible: Battery.present; glyph: Battery.charging ? "󱐋" : "󰁹"; label: Battery.acPlugged ? "Plugged in" : Battery.timeText.replace(" left", "") || "Battery"; value: Battery.pct; tint: Battery.low ? Theme.red : "#34c759" }
        }
    }

    // ---- power and fan ----
    Box {
        x: page.sideW + page.gap; y: page.rowH + page.gap
        width: page.midW
        Column {
            anchors.left: parent.left; anchors.right: parent.right; anchors.margins: 16; anchors.verticalCenter: parent.verticalCenter
            spacing: 8
            Text { text: "Power"; color: Theme.fg; font.family: Theme.font; font.bold: true; font.pointSize: Theme.smallSize }
            Segmented {
                options: [{ label: "Saver", value: "power-saver" }, { label: "Auto", value: "balanced" }, { label: "Max", value: "performance" }]
                current: Power.profile
                onChosen: v => Power.set(v)
            }
            Item {
                visible: Fan.present
                width: parent.width; height: 20
                Text { anchors.bottom: parent.bottom; text: "Fans"; color: Theme.fg; font.family: Theme.font; font.bold: true; font.pointSize: Theme.smallSize }
                Text { anchors.right: parent.right; anchors.bottom: parent.bottom; text: Fan.error !== "" ? "Not responding" : Fan.rpm > 0 ? Fan.rpm + " rpm" : "Off"; color: Fan.error !== "" ? Theme.red : Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.smallSize - 1 }
            }
            Segmented {
                visible: Fan.present; enabled: Fan.writable && !Fan.busy; opacity: Fan.writable ? 1 : 0.45
                options: [{ label: "Auto", value: 0 }, { label: "5200", value: 5200 }, { label: "Max", value: Fan.maxRpm }]
                current: Fan.manual ? Fan.activeRpm : 0
                onChosen: v => v === 0 ? Fan.auto() : Fan.set(v)
            }
        }
    }

    // ---- actions ----
    Box {
        x: page.sideW + page.midW + page.gap * 2; y: page.rowH + page.gap
        width: page.sideW
        Grid {
            anchors.centerIn: parent
            columns: 4; columnSpacing: (parent.width - 24 - 4 * 66) / 3; rowSpacing: 10
            component Act: RoundButton { implicitWidth: 66; size: 44 }
            Act { glyph: "󰌾"; label: "Lock"; onClicked: { page.done(); Lock.lock() } }
            Act { glyph: "󰤄"; label: "Sleep"; onClicked: { Lock.lock(); page.run(["systemctl", "suspend"]) } }
            Act { glyph: "󰜉"; label: "Restart"; onClicked: page.run(["systemctl", "reboot"]) }
            Act { glyph: "󰐥"; label: "Shut down"; onClicked: page.run(["systemctl", "poweroff"]) }
            Act { glyph: "󰶐"; label: "Screen off"; onClicked: { page.done(); Niri.powerOffMonitors() } }
            Act { glyph: "󰩭"; label: "Screenshot"; onClicked: { page.done(); Capture.shotArea() } }
            Act { glyph: "󰕰"; label: "Overview"; onClicked: { page.done(); Launcher.toggleOverview() } }
            Act { glyph: "󰒓"; label: "Settings"; onClicked: { page.done(); Launcher.openSidebar("home") } }
        }
    }
}
