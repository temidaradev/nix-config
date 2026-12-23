import QtQuick
import QtQuick.Controls
import QtQml.Models as QM
import Quickshell
import Quickshell.Services.Mpris
import qs
import qs.services

BarPopup {
    id: dash
    visible: Launcher.dashOpen
    panelWidth: 760
    anchorX: Launcher.dashAnchorX
    wantsKeyboard: true
    onDismissed: Launcher.dashOpen = false

    readonly property var pages: ["Overview", "Media", "System", "Weather"]
    readonly property real pageH: 372
    readonly property MprisPlayer p: Media.player
    readonly property real length: p && p.length > 0 ? p.length : 0
    readonly property real pos: p ? Math.min(p.position, length || p.position) : 0
    readonly property var rootDisk: SysStats.disks.find(d => d.mount === "/")
    readonly property real memPct: SysStats.memTotal > 0 ? SysStats.memUsed / SysStats.memTotal * 100 : 0

    function go(i) { Launcher.dashTab = Math.max(0, Math.min(pages.length - 1, i)) }
    function hhmm(iso) { return iso ? String(iso).slice(11, 16) : "--:--" }
    function dayName(iso, i) { return i === 0 ? "Today" : Qt.formatDate(new Date(iso + "T12:00"), "ddd") }

    SystemClock { id: clock; precision: SystemClock.Seconds }

    component Glyph: Text {
        property bool dim: false
        property bool active: false
        signal clicked
        color: active ? Theme.accent : (dim ? Theme.ink(0x88) : Theme.fg)
        font.family: Theme.font; font.pointSize: 15
        anchors.verticalCenter: parent.verticalCenter
        verticalAlignment: Text.AlignVCenter; horizontalAlignment: Text.AlignHCenter
        width: 28
        MouseArea { anchors.fill: parent; anchors.margins: -8; cursorShape: Qt.PointingHandCursor; onClicked: parent.clicked() }
    }
    component Card: Plate {
        radius: Theme.radius; color: Theme.bg2
        default property alias content: inner.data
        property alias spacing: inner.spacing
        implicitHeight: inner.implicitHeight + 20
        Column { id: inner; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 10; spacing: 6 }
    }
    component Dim: Text { color: Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.smallSize - 1; elide: Text.ElideRight }
    component Head: Row {
        id: head
        property string glyph
        property string label
        property color tint: Theme.accent
        spacing: 6
        Text { text: head.glyph; color: head.tint; font.family: Theme.font; font.pointSize: 11; anchors.verticalCenter: parent.verticalCenter }
        Text { text: head.label; color: Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.smallSize - 1; anchors.verticalCenter: parent.verticalCenter }
    }
    component Meter: Rectangle {
        id: meter
        property real pct: 0
        property color tint: Theme.accent
        height: 4; radius: Theme.r(2); color: Theme.bg3
        Rectangle {
            width: meter.width * Math.max(0, Math.min(1, meter.pct / 100)); height: meter.height; radius: meter.radius
            color: meter.pct > 90 ? Theme.red : meter.tint
            Behavior on width { enabled: !Theme.reducedMotion; NumberAnimation { duration: 400 } }
        }
    }
    component Art: Rectangle {
        id: art
        property real size: 48
        width: size; height: size; radius: Theme.r(size > 100 ? 6 : 4); color: Theme.bg3; clip: true
        Image { anchors.fill: parent; source: Media.artUrl; fillMode: Image.PreserveAspectCrop; asynchronous: true; smooth: true; mipmap: true; sourceSize: Qt.size(art.size * 2, art.size * 2) }
        Text { visible: Media.artUrl === ""; anchors.centerIn: parent; text: "󰝚"; color: Theme.fgDim; font.family: Theme.font; font.pointSize: Math.max(12, art.size / 5) }
    }

    Item {
        width: parent.width; height: tabs.height + 8 + dash.pageH
        focus: true
        Keys.onPressed: e => {
            if (e.key === Qt.Key_Escape) Launcher.dashOpen = false
            else if (e.key === Qt.Key_Left || e.key === Qt.Key_H || e.key === Qt.Key_Backtab) dash.go(Launcher.dashTab - 1)
            else if (e.key === Qt.Key_Right || e.key === Qt.Key_L || e.key === Qt.Key_Tab) dash.go(Launcher.dashTab + 1)
            else if (e.key >= Qt.Key_1 && e.key <= Qt.Key_4) dash.go(e.key - Qt.Key_1)
            else if (e.key === Qt.Key_Space && dash.p) dash.p.togglePlaying()
            else return
            e.accepted = true
        }

        WheelHandler {
            property real acc: 0
            acceptedDevices: PointerDevice.TouchPad
            onWheel: e => {
                if (Math.abs(e.angleDelta.x) <= Math.abs(e.angleDelta.y)) return
                acc += e.angleDelta.x
                if (Math.abs(acc) >= 240) { dash.go(Launcher.dashTab + (acc < 0 ? 1 : -1)); acc = 0 }
            }
        }

        Item {
            id: tabs
            width: parent.width; height: 30

            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.ink(0x18) }

            Row {
                id: tabRow
                height: parent.height
                Repeater {
                    id: tabRep
                    model: dash.pages
                    Item {
                        id: tab
                        required property string modelData
                        required property int index
                        readonly property bool on: Launcher.dashTab === index
                        width: label.implicitWidth + 24; height: tabRow.height
                        Text {
                            id: label
                            anchors.centerIn: parent
                            text: tab.modelData
                            color: tab.on || tabMouse.containsMouse ? Theme.fg : Theme.fgDim
                            font.family: Theme.font; font.pointSize: Theme.fontSize; font.bold: tab.on
                        }
                        MouseArea { id: tabMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: dash.go(tab.index) }
                    }
                }
                WheelHandler {
                    acceptedDevices: PointerDevice.Mouse
                    onWheel: e => dash.go(Launcher.dashTab + (e.angleDelta.y < 0 ? 1 : -1))
                }
            }

            Rectangle {
                readonly property Item at: tabRep.count > 0 ? tabRep.itemAt(Launcher.dashTab) : null
                anchors.bottom: parent.bottom
                x: at ? at.x + 12 : 0
                width: at ? at.width - 24 : 0
                height: 2; color: Theme.accent
                Behavior on x { enabled: !Theme.reducedMotion; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                Behavior on width { enabled: !Theme.reducedMotion; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            }

            Text {
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                text: (Launcher.dashTab + 1) + " / " + dash.pages.length
                color: Theme.ink(0x55); font.family: Theme.font; font.pointSize: Theme.smallSize - 1
            }
        }

        ListView {
            id: pager
            y: tabs.height + 8
            width: parent.width; height: dash.pageH
            orientation: ListView.Horizontal
            interactive: false
            clip: true
            highlightRangeMode: ListView.StrictlyEnforceRange
            highlightMoveDuration: Theme.reducedMotion ? 0 : 240
            cacheBuffer: width * 4
            Component.onCompleted: { currentIndex = Launcher.dashTab; positionViewAtIndex(currentIndex, ListView.Beginning) }
            Connections { target: Launcher; function onDashTabChanged() { pager.currentIndex = Launcher.dashTab } }

            model: QM.ObjectModel {

                // ---------------- overview ----------------
                Item {
                    width: pager.width; height: pager.height

                    Row {
                        width: parent.width; height: parent.height - strip.height - 12; spacing: 12

                        Column {
                            id: left
                            width: 300; height: parent.height; spacing: 10
                            readonly property real cardH: (height - clockBlock.height - 20) / 2

                            Column {
                                id: clockBlock
                                width: parent.width; spacing: 2
                                Item {
                                    width: parent.width; height: hm.height
                                    Text {
                                        id: hm
                                        text: Qt.formatDateTime(clock.date, "HH:mm")
                                        color: Theme.fg; font.family: Theme.font; font.bold: true; font.pointSize: 38
                                    }
                                    Text {
                                        anchors.left: hm.right; anchors.leftMargin: 6; anchors.baseline: hm.baseline
                                        text: Qt.formatDateTime(clock.date, "ss")
                                        color: Theme.accent; font.family: Theme.font; font.pointSize: Theme.fontSize + 2
                                    }
                                }
                                Text {
                                    text: Qt.formatDateTime(clock.date, "dddd, d MMMM")
                                    color: Theme.fg; font.family: Theme.font; font.pointSize: Theme.fontSize
                                }
                                Dim { width: parent.width; text: Quickshell.env("USER") + "@" + Niri.hostname + "  ·  up " + SysStats.uptime }
                            }

                            Plate {
                                width: parent.width; height: left.cardH
                                radius: Theme.radius; color: wxMouse.containsMouse ? Theme.bg3 : Theme.bg2
                                MouseArea { id: wxMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: dash.go(3) }
                                Row {
                                    anchors.fill: parent; anchors.margins: 10; spacing: 12
                                    Text {
                                        id: wxGlyph
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: Weather.ready ? Weather.glyph(Weather.current.code, Weather.current.night) : "󰖐"
                                        color: Theme.accent; font.family: Theme.font; font.pointSize: 24
                                    }
                                    Column {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - wxGlyph.width - 12; spacing: 2
                                        Text {
                                            width: parent.width; elide: Text.ElideRight
                                            text: Weather.ready ? Weather.current.temp + "°  " + Weather.describe(Weather.current.code) : (Weather.error || "Loading weather…")
                                            color: Theme.fg; font.family: Theme.font; font.bold: Weather.ready; font.pointSize: Theme.fontSize
                                        }
                                        Dim {
                                            width: parent.width; visible: Weather.ready
                                            text: Weather.place.split(",")[0] + (Weather.daily.length ? "  ·  " + Weather.daily[0].max + "° / " + Weather.daily[0].min + "°" : "")
                                        }
                                    }
                                }
                            }

                            Plate {
                                width: parent.width; height: left.cardH
                                radius: Theme.radius; color: mMouse.containsMouse ? Theme.bg3 : Theme.bg2
                                MouseArea { id: mMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: dash.go(1) }
                                Row {
                                    id: mini
                                    anchors.fill: parent; anchors.margins: 10; spacing: 10
                                    Art { id: miniArt; size: mini.height; anchors.verticalCenter: parent.verticalCenter }
                                    Column {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: mini.width - miniArt.width - miniPlay.width - 20; spacing: 2
                                        Text { width: parent.width; elide: Text.ElideRight; text: Media.title || "Nothing playing"; color: Theme.fg; font.family: Theme.font; font.bold: true; font.pointSize: Theme.smallSize }
                                        Dim { width: parent.width; text: Media.artist || (dash.p ? dash.p.identity : "") }
                                    }
                                    Glyph { id: miniPlay; opacity: dash.p ? 1 : 0; text: Media.playing ? "󰏤" : "󰐊"; font.pointSize: 18; onClicked: if (dash.p) dash.p.togglePlaying() }
                                }
                            }
                        }

                        Card {
                            width: parent.width - left.width - 12; height: parent.height
                            CalendarView { width: parent.width }
                        }
                    }

                    Row {
                        id: strip
                        anchors.bottom: parent.bottom
                        width: parent.width; height: 58; spacing: 8
                        readonly property real w: (width - 3 * 8) / 4
                        component Mini: Plate {
                            id: m
                            property string glyph
                            property string label
                            property string value
                            property real pct
                            property color tint: Theme.accent
                            width: strip.w; height: strip.height
                            radius: Theme.radius; color: Theme.bg2
                            Head { x: 10; y: 10; glyph: m.glyph; label: m.label; tint: m.tint }
                            Text { anchors.right: parent.right; anchors.rightMargin: 10; y: 6; text: m.value; color: Theme.fg; font.family: Theme.font; font.bold: true; font.pointSize: Theme.fontSize }
                            Meter { anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 10; pct: m.pct; tint: m.tint }
                        }
                        Mini { glyph: "󰻠"; label: "CPU"; value: Math.round(SysStats.cpu) + "%"; pct: SysStats.cpu }
                        Mini { glyph: "󰍛"; label: "Memory"; value: Math.round(dash.memPct) + "%"; pct: dash.memPct; tint: Theme.green }
                        Mini { glyph: "󰋊"; label: "Disk"; value: (dash.rootDisk ? dash.rootDisk.pct : 0) + "%"; pct: dash.rootDisk ? dash.rootDisk.pct : 0; tint: Theme.yellow }
                        Mini { glyph: "󰔏"; label: "Temp"; value: SysStats.temp > 0 ? Math.round(SysStats.temp) + "°" : "—"; pct: SysStats.temp; tint: Theme.red }
                    }
                }

                // ---------------- media ----------------
                Item {
                    width: pager.width; height: pager.height

                    Column {
                        visible: dash.p === null
                        anchors.centerIn: parent; spacing: 6
                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: "󰝛"; color: Theme.ink(0x55); font.family: Theme.font; font.pointSize: 40 }
                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Nothing playing"; color: Theme.fg; font.family: Theme.font; font.pointSize: Theme.fontSize }
                        Dim { anchors.horizontalCenter: parent.horizontalCenter; text: "Start something in a player and it shows up here" }
                    }

                    Row {
                        id: player
                        visible: dash.p !== null
                        anchors.fill: parent; spacing: 16

                        Art { size: player.height }

                        Item {
                            width: player.width - player.height - 16; height: player.height

                            Column {
                                width: parent.width; spacing: 4
                                y: Math.max(0, (parent.height - ctl.height - height) / 2)
                                Text { width: parent.width; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; text: Media.title || "Unknown title"; color: Theme.fg; font.bold: true; font.family: Theme.font; font.pointSize: Theme.fontSize + 6 }
                                Text { width: parent.width; elide: Text.ElideRight; text: Media.artist; color: Theme.fg; font.family: Theme.font; font.pointSize: Theme.fontSize }
                                Dim { width: parent.width; visible: text !== ""; text: Media.album; font.pointSize: Theme.smallSize }
                                Flow {
                                    width: parent.width; spacing: 4; topPadding: 8
                                    Repeater {
                                        model: Media.players
                                        BarButton {
                                            required property MprisPlayer modelData
                                            padding: 8; implicitHeight: 22
                                            color: modelData === dash.p ? Theme.accent : (hovered ? Theme.ink(0x2a) : Theme.bg3)
                                            BarText { text: modelData.identity; font.pointSize: Theme.smallSize - 2; color: modelData === dash.p ? Theme.onAccent : Theme.fg }
                                            onClicked: Media.select(modelData)
                                        }
                                    }
                                }
                            }

                            Column {
                                id: ctl
                                anchors.bottom: parent.bottom
                                width: parent.width; spacing: 6

                                Visualizer { visible: Media.visualizer; width: parent.width; height: 48; active: visible && dash.visible && Launcher.dashTab === 1 && Media.playing }

                                Column {
                                    width: parent.width
                                    Slider {
                                        id: seek
                                        width: parent.width; height: 16
                                        from: 0; to: Math.max(1, dash.length)
                                        enabled: (dash.p?.canSeek ?? false) && dash.length > 0
                                        Component.onCompleted: value = dash.pos
                                        Connections { target: dash; function onPosChanged() { if (!seek.pressed) seek.value = dash.pos } }
                                        onMoved: if (dash.p) dash.p.position = value
                                        background: Rectangle {
                                            x: seek.leftPadding; y: seek.topPadding + seek.availableHeight / 2 - 2
                                            width: seek.availableWidth; height: 4; radius: Theme.r(2); color: Theme.bg3
                                            Rectangle { width: seek.visualPosition * parent.width; height: parent.height; radius: Theme.r(2); color: Theme.accent }
                                        }
                                        handle: Rectangle {
                                            x: seek.leftPadding + seek.visualPosition * (seek.availableWidth - width)
                                            y: seek.topPadding + seek.availableHeight / 2 - height / 2
                                            width: 12; height: 12; radius: Theme.r(6); rotation: Theme.knobRotation; color: Theme.fg; visible: seek.enabled
                                        }
                                    }
                                    Item {
                                        width: parent.width; height: 14
                                        Dim { anchors.left: parent.left; text: Media.fmtTime(dash.pos) }
                                        Dim { anchors.right: parent.right; text: dash.length > 0 ? Media.fmtTime(dash.length) : "--:--" }
                                    }
                                }

                                Row {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    height: 44; spacing: 26
                                    Glyph { text: "󰒝"; dim: !(dash.p?.shuffleSupported ?? false); active: dash.p?.shuffle ?? false; onClicked: if (dash.p) dash.p.shuffle = !dash.p.shuffle }
                                    Glyph { text: "󰒮"; dim: !(dash.p?.canGoPrevious ?? true); onClicked: if (dash.p) dash.p.previous() }
                                    Glyph { text: Media.playing ? "󰏤" : "󰐊"; font.pointSize: 24; onClicked: if (dash.p) dash.p.togglePlaying() }
                                    Glyph { text: "󰒭"; dim: !(dash.p?.canGoNext ?? true); onClicked: if (dash.p) dash.p.next() }
                                    Glyph {
                                        text: dash.p?.loopState === MprisLoopState.Track ? "󰑘" : "󰑖"
                                        dim: !(dash.p?.loopSupported ?? false)
                                        active: dash.p ? dash.p.loopState !== MprisLoopState.None : false
                                        onClicked: {
                                            if (!dash.p) return
                                            const s = dash.p.loopState
                                            dash.p.loopState = s === MprisLoopState.None ? MprisLoopState.Playlist : s === MprisLoopState.Playlist ? MprisLoopState.Track : MprisLoopState.None
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ---------------- system ----------------
                Item {
                    width: pager.width; height: pager.height

                    Grid {
                        id: sysGrid
                        width: parent.width - side.width - 12; height: parent.height
                        columns: 2; spacing: 12
                        readonly property real cw: (width - 12) / 2
                        readonly property real ch: (height - 12) / 2

                        component Stat: Plate {
                            id: stat
                            property string glyph
                            property string label
                            property string value
                            property string sub: ""
                            property string sub2: ""
                            property color tint: Theme.accent
                            default property alias graph: slot.data
                            width: sysGrid.cw; height: sysGrid.ch
                            radius: Theme.radius; color: Theme.bg2
                            Column {
                                x: 10; y: 10; width: stat.width - 20; spacing: 2
                                Head { glyph: stat.glyph; label: stat.label; tint: stat.tint }
                                Text { text: stat.value; color: Theme.fg; font.bold: true; font.family: Theme.font; font.pointSize: Theme.fontSize + 8 }
                                Dim { width: parent.width; visible: text !== ""; text: stat.sub }
                                Dim { width: parent.width; visible: text !== ""; text: stat.sub2 }
                            }
                            Item { id: slot; anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 10; height: 36 }
                        }

                        Stat {
                            glyph: "󰻠"; label: "CPU"; value: Math.round(SysStats.cpu) + "%"
                            sub: SysInfo.cpuShort
                            sub2: (SysStats.temp > 0 ? Math.round(SysStats.temp) + " °C  ·  " : "") + "load " + SysStats.load
                            Item { anchors.fill: parent; Sparkline { width: parent.width; height: parent.height; values: SysStats.cpuHist } }
                        }
                        Stat {
                            glyph: "󰍛"; label: "Memory"; tint: Theme.green
                            value: SysStats.fmtBytes(SysStats.memUsed, 1)
                            sub: "of " + SysStats.fmtBytes(SysStats.memTotal, 0) + "  ·  " + Math.round(dash.memPct) + "%"
                            sub2: SysStats.swapTotal > 0 ? "swap " + SysStats.fmtBytes(SysStats.swapUsed, 1) + " / " + SysStats.fmtBytes(SysStats.swapTotal, 0) : ""
                            Item { anchors.fill: parent; Sparkline { width: parent.width; height: parent.height; values: SysStats.memHist; color: Theme.green } }
                        }
                        Stat {
                            glyph: "󰢮"; label: "GPU"; tint: Theme.yellow
                            value: SysStats.gpuAvailable ? Math.round(SysStats.gpu) + "%" : SysStats.gpuTemp > 0 ? Math.round(SysStats.gpuTemp) + " °C" : "—"
                            sub: SysInfo.gpuShort
                            sub2: {
                                const parts = []
                                if (SysStats.gpuTemp > 0 && SysStats.gpuAvailable) parts.push(Math.round(SysStats.gpuTemp) + " °C")
                                if (SysStats.gpuFreq > 0 && !(SysStats.gpuTemp > 0 && SysStats.gpuTotal > 0)) parts.push(Math.round(SysStats.gpuFreq) + " MHz")
                                if (SysStats.gpuTotal > 0) parts.push(SysStats.fmtBytes(SysStats.gpuUsed, 1) + " / " + SysStats.fmtBytes(SysStats.gpuTotal, 0))
                                else if (SysStats.gpuUsed > 0) parts.push(SysStats.fmtBytes(SysStats.gpuUsed, 1))
                                return parts.join("  ·  ")
                            }
                            Item {
                                anchors.fill: parent
                                Sparkline { visible: SysStats.gpuAvailable; width: parent.width; height: parent.height; values: SysStats.gpuHist; color: Theme.yellow }
                                Meter { visible: !SysStats.gpuAvailable; anchors.bottom: parent.bottom; width: parent.width; pct: SysStats.gpuTemp; tint: Theme.yellow }
                            }
                        }
                        Stat {
                            glyph: "󰛳"; label: "Network"; tint: Theme.cyan
                            value: "󰁅 " + SysStats.fmtRate(SysStats.rx)
                            sub: "󰁝 " + SysStats.fmtRate(SysStats.tx)
                            Item { anchors.fill: parent; Sparkline { width: parent.width; height: parent.height; values: SysStats.rxHist; max: Math.max(1, ...SysStats.rxHist); color: Theme.cyan } }
                        }
                    }

                    Column {
                        id: side
                        anchors.right: parent.right
                        width: 260; height: parent.height; spacing: 12

                        Card {
                            width: parent.width; height: (parent.height - 12) / 2
                            Head { glyph: "󰓅"; label: "Top processes" }
                            Loader {
                                width: parent.width
                                active: dash.visible && Launcher.dashTab === 2
                                sourceComponent: TopProcs { by: "cpu"; count: 5 }
                            }
                        }
                        Card {
                            width: parent.width; height: (parent.height - 12) / 2
                            clip: true; spacing: 8
                            Head { glyph: "󰋊"; label: "Disks" }
                            Repeater {
                                model: SysStats.disks.slice(0, 3)
                                DiskRow { required property var modelData; width: parent.width; disk: modelData }
                            }
                        }
                    }
                }

                // ---------------- weather ----------------
                Item {
                    width: pager.width; height: pager.height

                    Column {
                        visible: !Weather.ready
                        anchors.centerIn: parent; spacing: 6
                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: "󰖐"; color: Theme.ink(0x55); font.family: Theme.font; font.pointSize: 40 }
                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: Weather.error || "Loading weather…"; color: Theme.fg; font.family: Theme.font; font.pointSize: Theme.fontSize }
                        Dim { anchors.horizontalCenter: parent.horizontalCenter; text: Weather.city || "No city set" }
                    }

                    Column {
                        id: wx
                        visible: Weather.ready
                        anchors.fill: parent; spacing: 12
                        readonly property var c: Weather.current ?? ({})
                        readonly property var today: Weather.daily[0] ?? ({})

                        Item {
                            width: parent.width; height: 96
                            Row {
                                spacing: 16; anchors.verticalCenter: parent.verticalCenter
                                Text { anchors.verticalCenter: parent.verticalCenter; text: Weather.ready ? Weather.glyph(wx.c.code, wx.c.night) : ""; color: Theme.accent; font.family: Theme.font; font.pointSize: 44 }
                                Column {
                                    anchors.verticalCenter: parent.verticalCenter; spacing: 2
                                    Text { text: (wx.c.temp ?? "–") + "°"; color: Theme.fg; font.family: Theme.font; font.bold: true; font.pointSize: 32 }
                                    Text { text: Weather.ready ? Weather.describe(wx.c.code) + "  ·  feels " + wx.c.feels + "°" : ""; color: Theme.fg; font.family: Theme.font; font.pointSize: Theme.fontSize }
                                    Dim { text: Weather.place + (Weather.updated ? "  ·  updated " + Qt.formatTime(new Date(Weather.updated), "HH:mm") : "") }
                                }
                            }
                            Grid {
                                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                columns: 2; columnSpacing: 24; rowSpacing: 6
                                component Fact: Row {
                                    id: fact
                                    property string glyph
                                    property string k
                                    property string v
                                    spacing: 8
                                    Text { width: 16; text: fact.glyph; color: Theme.accent; font.family: Theme.font; font.pointSize: Theme.smallSize }
                                    Dim { width: 64; text: fact.k }
                                    Text { width: 82; text: fact.v; color: Theme.fg; font.family: Theme.font; font.pointSize: Theme.smallSize - 1 }
                                }
                                Fact { glyph: "󰖎"; k: "Humidity"; v: (wx.c.humidity ?? "–") + "%" }
                                Fact { glyph: "󰖝"; k: "Wind"; v: (wx.c.wind ?? "–") + " km/h " + Weather.windName(wx.c.windDir) }
                                Fact { glyph: "󰖗"; k: "Rain"; v: (wx.today.pop ?? 0) + "%" }
                                Fact { glyph: "󰖙"; k: "UV"; v: String(Math.round(wx.today.uv ?? wx.c.uv ?? 0)) }
                                Fact { glyph: "󰖜"; k: "Sunrise"; v: dash.hhmm(wx.today.sunrise) }
                                Fact { glyph: "󰖛"; k: "Sunset"; v: dash.hhmm(wx.today.sunset) }
                            }
                        }

                        Plate {
                            width: parent.width; height: 100
                            radius: Theme.radius; color: Theme.bg2
                            Flickable {
                                id: hours
                                anchors.fill: parent; anchors.margins: 8
                                contentWidth: hourRow.width; clip: true
                                flickableDirection: Flickable.HorizontalFlick
                                boundsBehavior: Flickable.StopAtBounds
                                WheelHandler {
                                    acceptedDevices: PointerDevice.Mouse     // the touchpad gets native motion and momentum
                                    onWheel: e => {
                                        const d = Math.abs(e.angleDelta.x) > Math.abs(e.angleDelta.y) ? e.angleDelta.x : e.angleDelta.y
                                        hours.contentX = Math.max(0, Math.min(hours.contentWidth - hours.width, hours.contentX - d))
                                    }
                                }
                                Row {
                                    id: hourRow
                                    height: hours.height
                                    Repeater {
                                        model: Weather.hourly
                                        Column {
                                            id: hour
                                            required property var modelData
                                            required property int index
                                            width: 56; spacing: 4
                                            anchors.verticalCenter: parent.verticalCenter
                                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: hour.index === 0 ? "Now" : hour.modelData.time.slice(11, 13); color: hour.index === 0 ? Theme.accent : Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.smallSize - 1 }
                                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: Weather.glyph(hour.modelData.code, hour.modelData.night); color: Theme.fg; font.family: Theme.font; font.pointSize: 16 }
                                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: hour.modelData.temp + "°"; color: Theme.fg; font.family: Theme.font; font.bold: true; font.pointSize: Theme.smallSize }
                                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: hour.modelData.pop > 0 ? hour.modelData.pop + "%" : " "; color: Theme.cyan; font.family: Theme.font; font.pointSize: Theme.smallSize - 2 }
                                        }
                                    }
                                }
                            }
                        }

                        Row {
                            id: week
                            width: parent.width; height: parent.height - 96 - 100 - 24; spacing: 8
                            readonly property real lo: Weather.daily.length ? Math.min(...Weather.daily.map(d => d.min)) : 0
                            readonly property real hi: Weather.daily.length ? Math.max(...Weather.daily.map(d => d.max)) : 1
                            readonly property real span: Math.max(1, hi - lo)
                            Repeater {
                                model: Weather.daily
                                Plate {
                                    id: day
                                    required property var modelData
                                    required property int index
                                    width: (week.width - week.spacing * (Weather.daily.length - 1)) / Math.max(1, Weather.daily.length); height: week.height
                                    radius: Theme.radius; color: index === 0 ? Theme.bg3 : Theme.bg2
                                    Column {
                                        anchors.centerIn: parent; spacing: 4
                                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: dash.dayName(day.modelData.date, day.index); color: day.index === 0 ? Theme.accent : Theme.fgDim; font.family: Theme.font; font.bold: day.index === 0; font.pointSize: Theme.smallSize - 1 }
                                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: Weather.glyph(day.modelData.code, false); color: Theme.fg; font.family: Theme.font; font.pointSize: 18 }
                                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: day.modelData.max + "°"; color: Theme.fg; font.family: Theme.font; font.bold: true; font.pointSize: Theme.smallSize }
                                        Item {
                                            width: 56; height: 4; anchors.horizontalCenter: parent.horizontalCenter
                                            Rectangle { anchors.fill: parent; radius: Theme.r(2); color: Theme.bg3 }
                                            Rectangle {
                                                x: parent.width * (day.modelData.min - week.lo) / week.span
                                                width: Math.max(4, parent.width * (day.modelData.max - day.modelData.min) / week.span)
                                                height: parent.height; radius: Theme.r(2); color: Theme.accent
                                            }
                                        }
                                        Dim { anchors.horizontalCenter: parent.horizontalCenter; text: day.modelData.min + "°" }
                                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: day.modelData.pop > 0 ? "󰖗 " + day.modelData.pop + "%" : " "; color: Theme.cyan; font.family: Theme.font; font.pointSize: Theme.smallSize - 2 }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
