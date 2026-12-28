import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.Bluetooth
import Quickshell.Services.Pipewire
import Quickshell.Services.Mpris
import qs
import qs.services
import "sidebar" as Extra

// Noctalia-style control panel on the right edge: icon tabs on the left,
// one page per tab. Mod+S or the bar button; `qs ipc call sidebar toggle`.
PanelWindow {
    id: win
    visible: Launcher.sidebarOpen
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "qs-sidebar"
    WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    property string tab: Launcher.sidebarTab
    property string previousTab: ""
    Connections { target: Launcher; function onSidebarTabChanged() { if (win.tab !== Launcher.sidebarTab) win.tab = Launcher.sidebarTab } }
    onTabChanged: {
        if (previousTab !== "") Workbench.scroll[previousTab] = pageScroll.contentY
        Launcher.sidebarTab = tab
        previousTab = tab
        pageScroll.contentY = 0
        restoreScroll.restart()
    }
    Timer { id: restoreScroll; interval: 0; onTriggered: pageScroll.contentY = Math.max(0, Math.min(Workbench.scroll[win.tab] || 0, pageScroll.contentHeight - pageScroll.height)) }
    readonly property var tabs: [
        { id: "home",          glyph: "󰋜", label: "Home" },
        { id: "media",         glyph: "󰝚", label: "Media" },
        { id: "audio",         glyph: "󰕾", label: "Audio" },
        { id: "capture",       glyph: "󰑊", label: "Capture" },
        { id: "displays",      glyph: "󰍹", label: "Displays" },
        { id: "clipboard",     glyph: "󰅍", label: "Clipboard" },
        { id: "tasks",         glyph: "󰄬", label: "Tasks" },
        { id: "system",        glyph: "󰍛", label: "System" },
        { id: "network",       glyph: "󰛳", label: "Network" },
        { id: "bluetooth",     glyph: "󰂯", label: "Bluetooth" },
        { id: "weather",       glyph: "󰖕", label: "Weather" },
        { id: "calendar",      glyph: "󰃭", label: "Calendar" },
        { id: "notifications", glyph: "󰂚", label: "Notifications" },
        { id: "screentime",    glyph: "󱎫", label: "Screen time" },
        { id: "power",         glyph: "󰁹", label: "Power" }
    ]
    readonly property var tints: ({ home: "#3daee9", media: "#ff375f", audio: "#ff6b3d", capture: "#ff453a", displays: "#0a84ff", clipboard: "#7d8590", tasks: "#ff9f0a", system: "#7d8590", network: "#0a84ff", bluetooth: "#0a84ff", weather: "#32ade6", calendar: "#ff453a", notifications: "#ff453a", screentime: "#5e5ce6", power: "#30b158" })
    readonly property var shownTabs: {
        const q = search.text.trim()
        return q === "" ? tabs : tabs.filter(t => {
                    const keywords = ({ audio: "codec bitrate sample rate microphone mic routing equalizer noise effects buffer latency", capture: "record video screenshot fps encoder bitrate", displays: "monitor brightness resolution scaling night light refresh rotation", power: "battery charging threshold health watts awake", network: "wifi internet vpn mullvad tailscale hotspot ip dns latency", tasks: "notes reminders timer focus", clipboard: "copy paste pins snippets history", calendar: "agenda events" })[t.id] || ""
                    return (t.label + " " + keywords).toLowerCase().includes(search.text.toLowerCase())
        })
    }
    function open(t) { tab = t }
    Component.onCompleted: { Clipboard.refresh(); Capture.refresh(); Power.refresh(); Brightness.refresh(); ScreenTime.flush(); previousTab = tab }
    Component.onDestruction: Workbench.scroll[tab] = pageScroll.contentY
    Timer { interval: Power.eco ? 15000 : 5000; repeat: true; running: win.visible && win.tab === "home" && !Lock.locked && !Idle.screensOff; onTriggered: Capture.refresh() }

    // ---- pipewire ----
    function isInternal(n) {
        const p = n.properties || {}
        const mc = p["media.class"] || ""
        const nn = p["node.name"] || n.name || ""
        return mc.endsWith("/Internal") || nn.startsWith("sgv2.speaker.") || nn.startsWith("sgv2.hold.") || nn.startsWith("sgv2.sense.") || nn.startsWith("sgv2.mic.raw.") || nn === "alsa_output.platform-sound.RawSpeakers"
    }
    readonly property var nodes: Pipewire.nodes.values.filter(n => n.audio)
    readonly property var sinks: nodes.filter(n => !n.isStream && n.isSink && !isInternal(n))
    readonly property var sources: nodes.filter(n => !n.isStream && !n.isSink && !isInternal(n))
    readonly property var streams: nodes.filter(n => n.isStream)
    PwObjectTracker { objects: win.nodes }
    readonly property PwNode sink: Pipewire.defaultAudioSink
    readonly property PwNode source: Pipewire.defaultAudioSource
    function nodeName(n) { return n.nickname || n.description || n.name }
    function streamName(n) { const p = n.properties || {}; return (p["application.name"] || p["node.name"] || n.name) + (p["media.name"] ? "  ·  " + p["media.name"] : "") }

    // ---- bluetooth ----
    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property var btKnown: adapter ? Bluetooth.devices.values.filter(d => d.paired || d.connected).sort((a, b) => (b.connected - a.connected)) : []
    readonly property var btFound: adapter ? Bluetooth.devices.values.filter(d => !d.paired && !d.connected && d.name && d.name !== "") : []

    property int stRange: 1

    MouseArea { anchors.fill: parent; onClicked: Launcher.sidebarOpen = false }

    // ---------- building blocks ----------
    component Label: Text { color: Theme.fg; font.family: Theme.font; font.pointSize: Theme.fontSize }
    component Dim: Text { color: Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.smallSize - 1 }
    component Heading: Text { color: Theme.fg; font.bold: true; font.family: Theme.font; font.pointSize: Theme.fontSize + 3; bottomPadding: 6 }
    component Section: Text { color: Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.smallSize - 1; font.bold: true; topPadding: 10 }
    component Card: Plate {
        width: parent.width
        radius: 16; color: Theme.ink(0x10)
        default property alias content: inner.data
        property alias spacing: inner.spacing
        signal clicked
        implicitHeight: inner.implicitHeight + 24
        MouseArea { anchors.fill: parent; z: -1; onClicked: parent.clicked() }
        Column { id: inner; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 12; spacing: 6 }
    }
    component KV: Row {
        property string k; property string v; property string sub: ""
        width: parent.width; spacing: 12
        Dim { width: 84; text: k; font.pointSize: Theme.smallSize; elide: Text.ElideRight }
        Column {
            width: parent.width - 96; spacing: 1
            Label { width: parent.width; text: v; wrapMode: Text.Wrap; font.pointSize: Theme.smallSize }
            Dim { visible: sub !== ""; width: parent.width; text: sub; wrapMode: Text.Wrap }
        }
    }
    component SmallButton: BarButton {
        property string label
        property bool on: false
        property bool danger: false
        padding: 12; implicitHeight: 28; radius: 14
        color: on ? Theme.accent : danger && hovered ? Theme.red : (hovered ? Theme.ink(0x2a) : Theme.ink(0x18))
        BarText { text: label; font.pointSize: Theme.smallSize - 1; color: on || (danger && hovered) ? Theme.onAccent : Theme.fg }
    }
    component Toggle: Rectangle {
        property bool on: false
        signal toggled(bool value)
        width: 44; height: 24; radius: 12
        color: on ? Theme.accent : Theme.bg3
        Rectangle { x: parent.on ? parent.width - width - 3 : 3; y: 3; width: 18; height: 18; radius: 9; color: Theme.fg; Behavior on x { enabled: !Theme.reducedMotion; NumberAnimation { duration: 120 } } }
        MouseArea { anchors.fill: parent; onClicked: parent.toggled(!parent.on) }
    }
    component ToggleRow: Row {
        property string label; property string sub: ""
        property bool on: false
        signal toggled(bool value)
        width: parent.width; height: 36
        Column { width: parent.width - 50; anchors.verticalCenter: parent.verticalCenter
            Label { text: label; font.pointSize: Theme.smallSize }
            Dim { visible: sub !== ""; text: sub } }
        Toggle { anchors.verticalCenter: parent.verticalCenter; on: parent.on; onToggled: v => parent.toggled(v) }
    }
    component Vol: PopupSlider {
        property bool mutedState: false
        property var node
        muted: mutedState
        target: node?.audio?.volume ?? 0
        onMoved: if (node?.audio) node.audio.volume = value
    }
    component ListRow: Plate {
        id: lr
        property string glyph
        property string label
        property string sub: ""
        property bool active: false
        property string action: ""
        property string secondaryAction: ""
        property bool secondaryDanger: false
        signal clicked
        signal actionClicked
        signal secondaryClicked
        width: parent.width; height: 34
        radius: Theme.radius
        color: ma.containsMouse ? Theme.ink(0x2a) : "transparent"
        Row {
            anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 6; spacing: 8
            Text { anchors.verticalCenter: parent.verticalCenter; width: 20; text: lr.glyph; color: lr.active ? Theme.accent : Theme.fg; font.family: Theme.font; font.pointSize: 13 }
            Column { anchors.verticalCenter: parent.verticalCenter; width: parent.width - 28 - (lrBtn.visible ? lrBtn.width + 8 : 0) - (lrBtn2.visible ? lrBtn2.width + 8 : 0)
                Label { width: parent.width; elide: Text.ElideRight; text: lr.label; color: lr.active ? Theme.accent : Theme.fg; font.pointSize: Theme.smallSize }
                Dim { visible: lr.sub !== ""; width: parent.width; elide: Text.ElideRight; text: lr.sub } }
            SmallButton { id: lrBtn; visible: lr.action !== ""; anchors.verticalCenter: parent.verticalCenter; label: lr.action; onClicked: lr.actionClicked() }
            SmallButton { id: lrBtn2; visible: lr.secondaryAction !== ""; anchors.verticalCenter: parent.verticalCenter; label: lr.secondaryAction; danger: lr.secondaryDanger; onClicked: lr.secondaryClicked() }
        }
        MouseArea { id: ma; anchors.fill: parent; anchors.rightMargin: (lrBtn.visible ? lrBtn.width + 10 : 0) + (lrBtn2.visible ? lrBtn2.width + 8 : 0); hoverEnabled: true; onClicked: lr.clicked() }
    }
    component Shortcut: Plate {
        property string glyph; property string label
        property bool on: false
        signal clicked
        width: (parent.width - 3 * 8) / 4; height: 66
        radius: 14
        color: on ? Theme.red : (sm.containsMouse ? Theme.ink(0x2a) : Theme.ink(0x14))
        Column { anchors.centerIn: parent; spacing: 4
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: glyph; color: on ? Theme.onAccent : Theme.fg; font.family: Theme.font; font.pointSize: 18 }
            Dim { anchors.horizontalCenter: parent.horizontalCenter; text: label; color: on ? Theme.onAccent : Theme.fgDim; font.pointSize: Theme.smallSize - 2 } }
        MouseArea { id: sm; anchors.fill: parent; hoverEnabled: true; onClicked: parent.clicked() }
    }

    Reveal { id: reveal; duration: 220 }

    Plate {
        id: dock
        readonly property int gap: 8
        anchors.rightMargin: gap; anchors.bottomMargin: gap
        transform: Translate { x: (1 - reveal.value) * (dock.width + dock.gap) }
        anchors.top: parent.top; anchors.bottom: parent.bottom; anchors.right: parent.right
        anchors.topMargin: Theme.barHeight + 4
        width: Math.min(Settings.s.sidebar?.width || 600, win.width - 16)
        color: Theme.panelBg
        stroke: Theme.cardBorder; strokeWidth: 1; radius: Theme.panelRadius
        MouseArea { anchors.fill: parent }

        // ---------- tab rail ----------
        Rectangle {
            id: rail
            anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
            anchors.margins: 1
            width: 188
            color: Theme.ink(0x0a)
            topLeftRadius: Math.max(0, Theme.panelRadius - 1); bottomLeftRadius: topLeftRadius
            Extra.SField {
                id: search
                x: 12; y: 12; width: parent.width - 24
                placeholderText: "Search"
                onAccepted: if (win.shownTabs.length > 0) { win.tab = win.shownTabs[0].id; clear() }
            }
            Flickable {
                anchors.fill: parent; anchors.topMargin: 58; anchors.bottomMargin: 54
                anchors.leftMargin: 12; anchors.rightMargin: 12
                contentHeight: tabColumn.implicitHeight; clip: true
                boundsBehavior: Flickable.StopAtBounds
                Column {
                    id: tabColumn
                    width: parent.width; spacing: 2
                    Repeater {
                        model: win.shownTabs
                        NavItem {
                            required property var modelData
                            width: tabColumn.width
                            glyph: modelData.glyph; label: modelData.label; tint: win.tints[modelData.id]
                            selected: win.tab === modelData.id
                            badge: modelData.id === "notifications" ? Notifs.count : 0
                            onClicked: win.tab = modelData.id
                        }
                    }
                }
            }
            NavItem {
                anchors.bottom: parent.bottom; anchors.bottomMargin: 12; x: 12; width: parent.width - 24
                glyph: "󰐥"; label: "Session"; tint: "#7d8590"
                onClicked: { Launcher.sidebarOpen = false; Launcher.toggleSession() }
            }
        }

        Column {
            id: header
            anchors.left: rail.right; anchors.right: parent.right; anchors.top: parent.top
            anchors.margins: 18; anchors.topMargin: 14; spacing: 4
            Text { text: win.tabs.find(t => t.id === win.tab)?.label ?? ""; color: Theme.fg; font.family: Theme.font; font.bold: true; font.pointSize: Theme.fontSize + 9 }
            Extra.SHint { visible: Workbench.message !== ""; text: Workbench.message; color: Workbench.failed ? Theme.red : Theme.fgDim; maximumLineCount: 7; elide: Text.ElideRight }
        }

        Flickable {
            id: pageScroll
            anchors.left: rail.right; anchors.right: parent.right; anchors.top: header.bottom; anchors.bottom: parent.bottom
            anchors.margins: 18; anchors.topMargin: 10; anchors.bottomMargin: 10
            contentHeight: page.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {}

            Column {
                id: page
                width: parent.width
                spacing: 8
                Loader { active: win.tab === "capture"; visible: active; width: parent.width; sourceComponent: Component { Extra.CapturePage {} } }
                Loader { active: win.tab === "displays"; visible: active; width: parent.width; sourceComponent: Component { Extra.DisplaysPage {} } }
                Loader { active: win.tab === "clipboard"; visible: active; width: parent.width; sourceComponent: Component { Extra.ClipboardPage {} } }
                Loader { active: win.tab === "tasks"; visible: active; width: parent.width; sourceComponent: Component { Extra.TasksPage {} } }

                // ================= HOME =================
                Loader {
                    active: win.tab === "home"; visible: active; width: parent.width
                    sourceComponent: Component {
                        Column {
                            width: parent.width; spacing: 8
                    Card {
                        Row {
                            width: parent.width; spacing: 12
                            Rectangle {
                                id: avatarBox
                                property bool hasFace: false
                                FileView { path: Quickshell.env("HOME") + "/.face"; printErrors: false; onLoaded: avatarBox.hasFace = true }
                                width: 56; height: 56; radius: 28; color: Theme.accent; clip: true
                                Text { anchors.centerIn: parent; text: Quickshell.env("USER").slice(0, 1).toUpperCase(); color: Theme.onAccent; font.bold: true; font.family: Theme.font; font.pointSize: 22; visible: face.status !== Image.Ready }
                                Image { id: face; anchors.fill: parent; source: avatarBox.hasFace ? "file://" + Quickshell.env("HOME") + "/.face" : ""; fillMode: Image.PreserveAspectCrop; asynchronous: true; smooth: true; sourceSize: Qt.size(112, 112) }
                            }
                            Column {
                                anchors.verticalCenter: parent.verticalCenter; width: parent.width - 68; spacing: 2
                                Label { text: Quickshell.env("USER") + "@" + Niri.hostname; font.bold: true }
                                Dim { text: "up " + SysStats.uptime + "   ·   " + Qt.formatDateTime(new Date(), "dddd, d MMMM") }
                                Dim { text: SysInfo.os }
                            }
                        }
                    }
                    Row {
                        width: parent.width; spacing: 8
                        Card {   // weather summary
                            width: (parent.width - 8) / 2
                            Row { spacing: 10
                                Text { text: Weather.ready ? Weather.glyph(Weather.current.code, Weather.current.night) : "󰖐"; color: Theme.accent; font.family: Theme.font; font.pointSize: 24; anchors.verticalCenter: parent.verticalCenter }
                                Column { anchors.verticalCenter: parent.verticalCenter
                                    Label { text: Weather.ready ? Weather.current.temp + "°" : "—"; font.bold: true; font.pointSize: Theme.fontSize + 3 }
                                    Dim { text: Weather.ready ? Weather.describe(Weather.current.code) : (Weather.error || "Loading…") } } }
                            onClicked: win.tab = "weather"
                        }
                        Card {   // media summary
                            width: (parent.width - 8) / 2
                            Row { width: parent.width; spacing: 10
                                ClippingRectangle { width: 40; height: 40; radius: 8; color: Theme.bg3
                                    Image { anchors.fill: parent; source: Media.artUrl; fillMode: Image.PreserveAspectCrop; asynchronous: true; smooth: true; mipmap: true; sourceSize: Qt.size(80, 80) }
                                    Text { visible: Media.artUrl === ""; anchors.centerIn: parent; text: "󰝚"; color: Theme.fgDim; font.family: Theme.font; font.pointSize: 14 } }
                                Column { anchors.verticalCenter: parent.verticalCenter; width: parent.width - 50
                                    Label { width: parent.width; elide: Text.ElideRight; text: Media.player ? Media.title : "Nothing playing"; font.bold: true; font.pointSize: Theme.smallSize }
                                    Dim { width: parent.width; elide: Text.ElideRight; text: Media.artist } } }
                            onClicked: win.tab = "media"
                        }
                    }
                    Loader { active: win.tab === "home"; width: parent.width; sourceComponent: Component { Extra.HomeTools { tabs: win.tabs } } }
                    Section { text: "Shortcuts" }
                    Card {
                        Flow {
                            width: parent.width; spacing: 8
                            Shortcut { glyph: "󰩭"; label: "Area shot"; onClicked: { Launcher.sidebarOpen = false; Capture.shotArea() } }
                            Shortcut { glyph: "󰖯"; label: "Window"; onClicked: { Launcher.sidebarOpen = false; Capture.shotWindow() } }
                            Shortcut { glyph: "󰍹"; label: "Screen"; onClicked: { Launcher.sidebarOpen = false; Capture.shotScreen() } }
                            Shortcut { glyph: Capture.recording ? "󰙦" : (Capture.selecting ? "󰩭" : "󰑊"); label: Capture.recording ? Math.floor(Capture.recSeconds / 60) + ":" + (Capture.recSeconds % 60 < 10 ? "0" : "") + Capture.recSeconds % 60 : (Capture.selecting ? "Select" : "Record"); on: Capture.recording
                                onClicked: { if (!Capture.recording && !Capture.selecting) Launcher.sidebarOpen = false; Capture.toggleRecord() } }
                            Shortcut { glyph: "󰈊"; label: "Colour"; onClicked: { Launcher.sidebarOpen = false; Capture.pickColor() } }
                            Shortcut { glyph: "󰸉"; label: "Wallpaper"; onClicked: Launcher.toggleWallpaper() }
                            Shortcut { glyph: "󰌾"; label: "Lock"; onClicked: { Launcher.sidebarOpen = false; Lock.lock() } }
                            Shortcut { glyph: "󱄅"; label: "Rebuild"; onClicked: { Launcher.sidebarOpen = false; Power.rebuild() } }
                        }
                        Row {   // picked colours + recent shots
                            visible: Capture.colors.length > 0
                            spacing: 6
                            Repeater { model: Capture.colors
                                Rectangle { required property string modelData; width: 44; height: 22; radius: 3; color: modelData; border.color: "#44ffffff"; border.width: 1
                                    Text { anchors.centerIn: parent; text: modelData.slice(1); color: Qt.color(modelData).hslLightness > 0.6 ? "#000" : "#fff"; font.family: Theme.font; font.pointSize: Theme.smallSize - 4 }
                                    MouseArea { anchors.fill: parent; onClicked: Capture.copyColor(modelData) } } }
                        }
                        Row {
                            visible: Capture.recent.length > 0
                            width: parent.width; spacing: 6
                            Repeater { model: Capture.recent
                                Rectangle { required property string modelData; width: (parent.width - 30) / 6; height: width * 9 / 16; radius: 3; color: Theme.bg3; clip: true
                                    Image { anchors.fill: parent; source: "file://" + modelData; fillMode: Image.PreserveAspectCrop; asynchronous: true; smooth: true; sourceSize: Qt.size(120, 68) }
                                    MouseArea { anchors.fill: parent; onClicked: Quickshell.execDetached(["sh", "-c", "wl-copy < '" + modelData + "' && notify-send -a Screenshots 'Copied to clipboard' '" + modelData.split("/").pop() + "'"]) } } }
                        }
                    }
                    Section { text: "Clipboard" }
                    Card {
                        Repeater {
                            model: Clipboard.items.slice(0, 6)
                            ListRow { required property var modelData; glyph: modelData.image ? "󰋩" : "󰅍"; label: modelData.image ? "Image" : modelData.text; height: 28
                                onClicked: { Clipboard.copy(modelData); Launcher.sidebarOpen = false } }
                        }
                        Dim { visible: Clipboard.items.length === 0; text: "Clipboard history is empty" }
                    }
                        }
                    }
                }

                // ================= MEDIA =================
                Loader {
                    active: win.tab === "media"; visible: active; width: parent.width
                    sourceComponent: Component {
                        Column {
                            width: parent.width; spacing: 8
                    Card {
                        visible: Media.players.length === 0
                        Label { text: "Nothing playing"; font.bold: true }
                        Dim { text: "Start something in any player and it shows up here" }
                    }
                    Repeater {
                        model: Media.players
                        MediaCard { required property MprisPlayer modelData; player: modelData }
                    }
                    Extra.SCard {
                        Extra.SSelect { label: "Sleep timer"; options: ["No timer", "15 minutes", "30 minutes", "1 hour", "2 hours"]; values: [0, 15, 30, 60, 120]; onChosen: value => Workbench.sleep(value) }
                        Extra.SHint { visible: Workbench.sleepUntil > 0; text: "Sleep timer: " + Media.fmtTime(Math.max(0, (Workbench.sleepUntil - Workbench.now) / 1000)) }
                    }
                        }
                    }
                }

                // ================= AUDIO =================
                Loader {
                    active: win.tab === "audio"; visible: active; width: parent.width
                    sourceComponent: Component {
                        Column {
                            width: parent.width; spacing: 8
                    Card {
                        Section { text: "Output  ·  " + (win.sink ? win.nodeName(win.sink) : "none"); topPadding: 0 }
                        Vol { glyph: mutedState ? "󰖁" : "󰕾"; node: win.sink; mutedState: win.sink?.audio?.muted ?? false; onToggleMute: if (win.sink?.audio) win.sink.audio.muted = !win.sink.audio.muted }
                        Section { text: "Input  ·  " + (win.source ? win.nodeName(win.source) : "none") }
                        Vol { glyph: mutedState ? "󰍭" : "󰍬"; node: win.source; mutedState: win.source?.audio?.muted ?? false; onToggleMute: if (win.source?.audio) win.source.audio.muted = !win.source.audio.muted }
                    }
                    Section { text: "Output devices" }
                    Card {
                        Repeater { model: win.sinks
                            ListRow { required property var modelData; glyph: modelData === win.sink ? "󰄬" : "󰓃"; label: win.nodeName(modelData); active: modelData === win.sink; onClicked: { Pipewire.preferredDefaultAudioSink = modelData; Qt.callLater(() => Workbench.refresh("audio")) } } }
                    }
                    Section { text: "Sample rate & bitrate" }
                    Extra.SCard {
                        id: audioQualityCard
                        readonly property var info: Workbench.audio?.active || ({})
                        readonly property var clk: Workbench.audio?.clock || ({})
                        readonly property var rates: info.supportedRates || [44100, 48000, 88200, 96000]
                        readonly property var fmts: info.supportedFormats || []
                        readonly property var btProfs: info.btProfiles || []
                        readonly property bool isBt: !!info.isBluetooth
                        readonly property bool isLdac: isBt && (info.btProfile || "").toLowerCase().indexOf("ldac") >= 0
                        Extra.SHint {
                            text: {
                                const r = Number(audioQualityCard.info.rate || audioQualityCard.clk["clock.rate"] || 48000)
                                const rk = (r / 1000 === Math.floor(r / 1000)) ? (r / 1000) : (r / 1000).toFixed(1)
                                const parts = []
                                if (audioQualityCard.info.format) parts.push(audioQualityCard.info.format)
                                parts.push(rk + " kHz")
                                if (!audioQualityCard.isBt && audioQualityCard.info.pcmKbps > 0) parts.push(audioQualityCard.info.pcmKbps + " kbps PCM")
                                const q = Number(audioQualityCard.clk["clock.force-quantum"] || audioQualityCard.clk["clock.quantum"] || 0)
                                if (q > 0) parts.push(q + " samples")
                                return "Active hardware stream: " + parts.join(" · ")
                            }
                        }
                        Extra.SSelect {
                            label: "Sample rate (kHz)"
                            options: ["Auto (follow track)"].concat(audioQualityCard.rates.map(r => ((r / 1000 === Math.floor(r / 1000)) ? (r / 1000) : (r / 1000).toFixed(1)) + " kHz"))
                            values: [0].concat(audioQualityCard.rates)
                            current: Number(audioQualityCard.clk["clock.force-rate"] || 0)
                            onChosen: value => Workbench.act({ op: "audio-rate", value })
                        }
                        Extra.SSelect {
                            visible: !audioQualityCard.isBt && audioQualityCard.fmts.length > 1
                            label: "Bit depth"
                            options: ["Auto"].concat(audioQualityCard.fmts.map(f => f.indexOf("16") >= 0 ? "16-bit (" + f + ")" : f.indexOf("24") >= 0 ? "24-bit (" + f + ")" : f.indexOf("32") >= 0 ? "32-bit (" + f + ")" : f))
                            values: [""].concat(audioQualityCard.fmts)
                            current: audioQualityCard.info.configuredFormat || ""
                            onChosen: value => Workbench.act({ op: "audio-format", nodeId: audioQualityCard.info.nodeId || 0, value })
                        }
                        Extra.SSelect {
                            visible: audioQualityCard.isBt && audioQualityCard.btProfs.length > 1
                            label: "Bluetooth codec"
                            options: audioQualityCard.btProfs.map(p => p.label)
                            values: audioQualityCard.btProfs.map(p => p.name)
                            current: audioQualityCard.info.btProfile || ""
                            onChosen: value => Workbench.act({ op: "audio-profile", card: audioQualityCard.info.btCard, profile: value })
                        }
                        Extra.SSelect {
                            visible: audioQualityCard.isLdac
                            label: "LDAC bitrate"
                            options: ["Auto (ABR 330–990 kbps)", "330 kbps (Connection)", "660 kbps (Balanced)", "990 kbps (Max quality)"]
                            values: ["auto", "mq", "sq", "hq"]
                            current: audioQualityCard.info.ldacQuality || "auto"
                            onChosen: value => Workbench.act({ op: "audio-ldac", value })
                        }
                        Extra.SSelect {
                            label: "Buffer size (quantum)"
                            options: ["Auto", "64 (ultra-low)", "128", "256", "512", "1024", "2048"]
                            values: [0, 64, 128, 256, 512, 1024, 2048]
                            current: Number(audioQualityCard.clk["clock.force-quantum"] || 0)
                            onChosen: value => Workbench.act({ op: "audio-quantum", value })
                        }
                    }
                    Section { text: "Input devices" }
                    Card {
                        Repeater { model: win.sources
                            ListRow { required property var modelData; glyph: modelData === win.source ? "󰄬" : "󰍬"; label: win.nodeName(modelData); active: modelData === win.source; onClicked: Pipewire.preferredDefaultAudioSource = modelData } }
                    }
                    Section { text: "Applications" }
                    Card {
                        Dim { visible: win.streams.length === 0; text: "No application is playing or recording" }
                        Repeater {
                            model: win.streams
                            Column {
                                required property var modelData
                                width: parent.width; spacing: 2
                                Dim { width: parent.width; elide: Text.ElideRight; text: (modelData.isSink ? "󰝚  " : "󰍬  ") + win.streamName(modelData) }
                                Vol { glyph: mutedState ? "󰖁" : "󰕾"; node: modelData; mutedState: modelData.audio?.muted ?? false; onToggleMute: modelData.audio.muted = !modelData.audio.muted }
                            }
                        }
                    }
                    Row { spacing: 6
                        SmallButton { label: "pavucontrol"; onClicked: { Launcher.sidebarOpen = false; Apps.spawn(["pavucontrol"]) } } }
                        }
                    }
                }

                // ================= SYSTEM =================
                Loader {
                    active: win.tab === "system"; visible: active; width: parent.width
                    sourceComponent: Component {
                        Column {
                            width: parent.width; spacing: 8
                    Component.onCompleted: SysInfo.refreshDisplays()
                    Card {
                        Row {
                            width: parent.width; spacing: 12
                            IconImage { anchors.verticalCenter: parent.verticalCenter; implicitSize: 44; source: Quickshell.iconPath("nix-snowflake", "computer") }
                            Column {
                                anchors.verticalCenter: parent.verticalCenter; width: parent.width - 56; spacing: 2
                                Label { width: parent.width; elide: Text.ElideRight; text: SysInfo.os; font.bold: true }
                                Dim { width: parent.width; elide: Text.ElideRight; text: "Linux " + SysInfo.kernel + (SysInfo.packages > 0 ? "  ·  " + SysInfo.packages + " store paths" : "") }
                                Dim { width: parent.width; elide: Text.ElideRight; text: SysInfo.user + "  ·  up " + SysStats.uptime }
                            }
                        }
                    }
                    Section { text: "Hardware" }
                    Card {
                        spacing: 10
                        KV { k: "Device"; v: SysInfo.host; sub: SysInfo.board !== SysInfo.host ? SysInfo.board : "" }
                        KV { k: "CPU"; v: SysInfo.cpu; sub: SysInfo.cpuDetail }
                        Repeater {
                            model: SysInfo.gpus
                            KV { required property var modelData; required property int index
                                k: SysInfo.gpus.length > 1 ? "GPU " + (index + 1) : "GPU"
                                v: modelData.name; sub: modelData.driver ? "driver: " + modelData.driver : "" }
                        }
                        KV { k: "Memory"; v: SysInfo.memory; sub: SysStats.swapTotal > 0 ? SysStats.fmtBytes(SysStats.swapTotal, 1) + " swap" : "" }
                        KV { k: "Storage"; v: SysInfo.rootDisk; sub: "/" }
                        Repeater {
                            model: SysInfo.displays
                            KV { required property var modelData; required property int index
                                k: SysInfo.displays.length > 1 ? "Display " + (index + 1) : "Display"
                                v: modelData.name; sub: modelData.sub }
                        }
                        KV { visible: SysInfo.bios !== ""; k: "Firmware"; v: SysInfo.bios }
                    }
                    Section { text: "Software" }
                    Card {
                        spacing: 10
                        KV { k: "OS"; v: SysInfo.os }
                        KV { k: "Kernel"; v: SysInfo.kernel }
                        KV { k: "Packages"; v: SysInfo.packages > 0 ? SysInfo.packages + " (nix store paths)" : "…" }
                        KV { k: "Desktop"; v: SysInfo.wm; sub: SysInfo.session }
                        KV { k: "Shell"; v: SysInfo.shell }
                        KV { k: "Locale"; v: SysInfo.locale }
                    }
                    Section { text: "Live" }
                    Card {
                        spacing: 8
                        Row { width: parent.width
                            readonly property bool gpuLive: SysStats.gpuAvailable || SysStats.gpuTemp > 0
                            Gauge { width: parent.width / 3; size: 80; value: SysStats.cpu; label: "CPU" + (SysStats.temp > 0 ? "  " + Math.round(SysStats.temp) + "°" : ""); center: Math.round(SysStats.cpu) + "%" }
                            Gauge { width: parent.width / 3; size: 80; value: SysStats.memTotal > 0 ? SysStats.memUsed / SysStats.memTotal * 100 : 0; label: "Memory"; color: Theme.green }
                            Gauge { visible: parent.gpuLive; width: parent.width / 3; size: 80; value: SysStats.gpuAvailable ? SysStats.gpu : SysStats.gpuTemp; label: "GPU" + (SysStats.gpuTemp > 0 ? "  " + Math.round(SysStats.gpuTemp) + "°" : ""); center: SysStats.gpuAvailable ? Math.round(SysStats.gpu) + "%" : Math.round(SysStats.gpuTemp) + "°"; color: Theme.yellow }
                            Gauge { visible: !parent.gpuLive; width: parent.width / 3; size: 80; value: SysStats.swapTotal > 0 ? SysStats.swapUsed / SysStats.swapTotal * 100 : 0; label: "Swap"; color: Theme.yellow } }
                        Row { width: parent.width; spacing: 8
                            Dim { text: "CPU"; width: 36; anchors.verticalCenter: parent.verticalCenter }
                            Sparkline { width: parent.width - 44; height: 36; values: SysStats.cpuHist } }
                        Row { width: parent.width; spacing: 8
                            Dim { text: "MEM"; width: 36; anchors.verticalCenter: parent.verticalCenter }
                            Sparkline { width: parent.width - 44; height: 36; values: SysStats.memHist; color: Theme.green } }
                        Row { visible: SysStats.gpuAvailable; width: parent.width; spacing: 8
                            Dim { text: "GPU"; width: 36; anchors.verticalCenter: parent.verticalCenter }
                            Sparkline { width: parent.width - 44; height: 36; values: SysStats.gpuHist; color: Theme.yellow } }
                        KV { k: "Memory"; v: SysStats.fmtBytes(SysStats.memUsed) + " / " + SysStats.fmtBytes(SysStats.memTotal) }
                        KV { visible: SysStats.swapTotal > 0; k: "Swap"; v: SysStats.fmtBytes(SysStats.swapUsed, 0) + " / " + SysStats.fmtBytes(SysStats.swapTotal, 0) }
                        KV { k: "Network"; v: "󰁅 " + SysStats.fmtRate(SysStats.rx) + "   󰁝 " + SysStats.fmtRate(SysStats.tx) }
                    }
                    Section { text: "Storage" }
                    Card {
                        Repeater { model: SysStats.disks
                            DiskRow { required property var modelData; disk: modelData; width: parent.width } }
                        KV { visible: SysStats.nvmeTemp > 0; k: "NVMe temp"; v: Math.round(SysStats.nvmeTemp) + " °C" }
                    }
                    Section { text: "NixOS" }
                    Card {
                        Row { spacing: 6
                            SmallButton { label: "󱄅  Rebuild"; onClicked: { Launcher.sidebarOpen = false; Power.rebuild() } }
                            SmallButton { label: "󰚰  Update flake"; onClicked: { Launcher.sidebarOpen = false; Power.update() } }
                            SmallButton { label: "󰃢  Clean store"; onClicked: { Launcher.sidebarOpen = false; Power.clean() } } }
                    }
                        }
                    }
                }

                Loader { active: win.tab === "system"; visible: active; width: parent.width; sourceComponent: Component { Extra.SystemTools {} } }
                // ================= NETWORK =================
                Loader {
                    active: win.tab === "network"; visible: active; width: parent.width
                    sourceComponent: Component {
                        Column {
                            width: parent.width; spacing: 8
                    Card {
                        KV { k: "Connection"; v: Network.primary ? Network.primary.connection + "  (" + Network.primary.name + ")" : "Disconnected" }
                        KV { k: "Type"; v: Network.primary ? Network.primary.type : "—" }
                        KV { k: "IPv4"; v: Network.primary ? Network.primary.ip4 : "—" }
                        KV { visible: Network.vpn !== null; k: "VPN"; v: Network.vpn ? Network.vpn.connection + "  " + Network.vpn.ip4 : "" }
                        KV { visible: Network.current !== null; k: "Wi-Fi"; v: Network.current ? Network.current.ssid + "  ·  " + Network.current.signal + "%  ·  " + Network.current.band : "" }
                    }
                    Section { text: "Wi-Fi"; visible: Network.hasWifi }
                    Card {
                        visible: Network.hasWifi
                        ToggleRow { label: "Wi-Fi"; on: Network.wifiEnabled; onToggled: v => Network.toggleWifi(v) }
                        Repeater {
                            model: Network.wifi.slice(0, 12)
                            ListRow {
                                required property var modelData
                                glyph: modelData.signal > 66 ? "󰤨" : modelData.signal > 33 ? "󰤥" : "󰤟"
                                label: modelData.ssid; sub: modelData.signal + "%  ·  " + modelData.band + (modelData.secure ? "  ·  󰌾" : "")
                                active: modelData.inUse
                                action: modelData.inUse ? "Disconnect" : "Connect"
                                onActionClicked: modelData.inUse ? Network.disconnect(Network.primary ? Network.primary.connection : modelData.ssid) : Network.connect(modelData.ssid)
                                onClicked: if (!modelData.inUse) Network.connect(modelData.ssid)
                            }
                        }
                    }
                    Section { text: "Interfaces" }
                    Card {
                        Repeater { model: Network.devices
                            ListRow { required property var modelData
                                glyph: modelData.type === "wifi" ? "󰤨" : modelData.type === "ethernet" ? "󰈀" : modelData.type === "wireguard" || modelData.type === "tun" ? "󰖂" : "󰛳"
                                label: modelData.name + (modelData.connection ? "  ·  " + modelData.connection : ""); sub: modelData.state + (modelData.ip4 ? "  ·  " + modelData.ip4 : "")
                                active: modelData.state === "connected"
                                action: modelData.state === "connected" && modelData.connection ? "Down" : ""
                                onActionClicked: Network.disconnect(modelData.connection) } }
                    }
                    Row { spacing: 6
                        SmallButton { label: "Edit connections"; onClicked: { Launcher.sidebarOpen = false; Apps.spawn(["nm-connection-editor"]) } } }
                        }
                    }
                }

                Loader { active: win.tab === "network"; visible: active; width: parent.width; sourceComponent: Component { Extra.NetworkTools {} } }
                // ================= BLUETOOTH =================
                Loader {
                    active: win.tab === "bluetooth"; visible: active; width: parent.width
                    sourceComponent: Component {
                        Column {
                            width: parent.width; spacing: 8
                    Card {
                        ToggleRow { label: "Bluetooth"; sub: win.adapter ? (win.adapter.enabled ? "On" : "Off") : "Off (radio blocked)"; on: win.adapter?.enabled ?? false; onToggled: v => Devices.setBluetooth(v) }
                        ToggleRow { visible: win.adapter?.enabled ?? false; label: "Discover nearby devices"; sub: (win.adapter?.discovering ?? false) ? "Scanning…" : ""; on: win.adapter?.discovering ?? false; onToggled: v => { if (win.adapter) win.adapter.discovering = v } }
                    }
                    Section { text: "My devices" }
                    Card {
                        Dim { visible: win.btKnown.length === 0; text: "No paired devices" }
                        Repeater {
                            model: win.btKnown
                            ListRow {
                                required property var modelData
                                glyph: modelData.connected ? "󰂱" : "󰂲"
                                label: modelData.name
                                sub: (modelData.connected ? "Connected" : "Paired") + (modelData.batteryAvailable ? "  ·  󰁹 " + Math.round(modelData.battery * 100) + "%" : "")
                                active: modelData.connected
                                action: modelData.connected ? "Disconnect" : "Connect"
                                secondaryAction: "Forget"
                                secondaryDanger: true
                                onActionClicked: { if (modelData.connected) modelData.disconnect(); else { modelData.trusted = true; modelData.connect() } }
                                onSecondaryClicked: modelData.forget()
                                onClicked: { if (modelData.connected) modelData.disconnect(); else { modelData.trusted = true; modelData.connect() } }
                            }
                        }
                    }
                    Section { text: "Nearby"; visible: win.btFound.length > 0 }
                    Card {
                        visible: win.btFound.length > 0
                        Repeater {
                            model: win.btFound.slice(0, 10)
                            ListRow {
                                required property var modelData
                                glyph: "󰂯"; label: modelData.name
                                sub: modelData.pairing ? "Pairing…" : modelData.address
                                action: modelData.pairing ? "Cancel" : "Pair"
                                onActionClicked: {
                                    if (modelData.pairing) { modelData.cancelPair(); return }
                                    if (win.adapter) win.adapter.discovering = false
                                    modelData.trusted = true
                                    modelData.pair()
                                }
                                onClicked: {
                                    if (modelData.pairing) return
                                    if (win.adapter) win.adapter.discovering = false
                                    modelData.trusted = true
                                    modelData.pair()
                                }
                            }
                        }
                    }
                        }
                    }
                }

                // ================= WEATHER =================
                Loader {
                    active: win.tab === "weather"; visible: active; width: parent.width
                    sourceComponent: Component {
                        Column {
                            width: parent.width; spacing: 8
                    Card {
                        Dim { visible: Weather.error !== ""; text: Weather.error; color: Theme.red }
                        Dim { visible: !Weather.ready && Weather.error === ""; text: "Loading…" }
                        Row {
                            visible: Weather.ready
                            width: parent.width; spacing: 14
                            Text { text: Weather.ready ? Weather.glyph(Weather.current.code, Weather.current.night) : ""; color: Theme.accent; font.family: Theme.font; font.pointSize: 44; anchors.verticalCenter: parent.verticalCenter }
                            Column { anchors.verticalCenter: parent.verticalCenter; spacing: 2
                                Label { text: Weather.ready ? Weather.current.temp + "°" : ""; font.bold: true; font.pointSize: 28 }
                                Label { text: Weather.ready ? Weather.describe(Weather.current.code) : ""; font.pointSize: Theme.fontSize }
                                Dim { text: Weather.place } }
                        }
                        KV { visible: Weather.ready; k: "Feels like"; v: Weather.ready ? Weather.current.feels + "°" : "" }
                        KV { visible: Weather.ready; k: "Wind"; v: Weather.ready ? Weather.current.wind + " km/h" : "" }
                        KV { visible: Weather.ready; k: "Humidity"; v: Weather.ready ? Weather.current.humidity + "%" : "" }
                    }
                    Section { text: "Forecast" }
                    Card {
                        Repeater {
                            model: Weather.daily
                            Row {
                                required property var modelData
                                required property int index
                                width: parent.width; height: 30
                                Dim { width: 70; anchors.verticalCenter: parent.verticalCenter; text: index === 0 ? "Today" : Qt.formatDate(new Date(modelData.date + "T12:00:00"), "dddd"); font.pointSize: Theme.smallSize }
                                Text { width: 34; anchors.verticalCenter: parent.verticalCenter; text: Weather.glyph(modelData.code, false); color: Theme.fg; font.family: Theme.font; font.pointSize: 15 }
                                Dim { width: parent.width - 70 - 34 - 90; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: Weather.describe(modelData.code) }
                                Label { width: 90; horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter; text: modelData.max + "°  /  " + modelData.min + "°"; font.pointSize: Theme.smallSize }
                            }
                        }
                    }
                    Dim { text: "City: " + Settings.s.weather.city + "  (quickshell-settings.nix → weather.city)" }
                        }
                    }
                }

                // ================= CALENDAR =================
                Loader {
                    active: win.tab === "calendar"; visible: active; width: parent.width
                    sourceComponent: Component {
                        Column {
                            width: parent.width; spacing: 8
                    Card { CalendarView { width: parent.width } }
                    Dim { text: Qt.formatDate(new Date(), "dddd, d MMMM yyyy") }
                    Loader { active: win.tab === "calendar"; width: parent.width; sourceComponent: Component { Extra.AgendaPage {} } }
                        }
                    }
                }

                // ================= NOTIFICATIONS =================
                Loader {
                    active: win.tab === "notifications"; visible: active; width: parent.width
                    sourceComponent: Component {
                        Column {
                            width: parent.width; spacing: 8
                    Row { width: parent.width
                        Heading { text: Notifs.count > 0 ? Notifs.count + " waiting" : "All caught up"; font.pointSize: Theme.fontSize; width: parent.width - 170 }
                        Row { spacing: 6
                            SmallButton { label: Notifs.dnd ? "󰂛 DND on" : "󰂚 DND off"; on: Notifs.dnd; onClicked: Notifs.dnd = !Notifs.dnd }
                            SmallButton { visible: Notifs.count > 0; label: "Clear"; onClicked: Notifs.clearAll() } } }
                    Dim { visible: Notifs.count === 0; text: "No notifications" }
                    Repeater {
                        model: Notifs.history.slice().reverse()
                        NotificationCard { required property var modelData; n: modelData; width: page.width; onClicked: Notifs.activate(n); onClosed: Notifs.dismiss(n) }
                    }
                        }
                    }
                }

                // ================= SCREEN TIME =================
                Loader {
                    active: win.tab === "screentime"; visible: active; width: parent.width
                    sourceComponent: Component {
                        Column {
                            id: st
                            width: parent.width; spacing: 8
                    readonly property var apps: ScreenTime.usage(win.stRange)
                    readonly property var days: ScreenTime.daily(win.stRange === 1 ? 7 : win.stRange)
                    readonly property real total: apps.reduce((s, a) => s + a.seconds, 0)
                    readonly property real maxDay: Math.max(1, ...days.map(d => d.seconds))
                    Row { width: parent.width
                        Heading { text: ""; width: parent.width - 220 }
                        Row { spacing: 4
                            SmallButton { label: "Today"; on: win.stRange === 1; onClicked: win.stRange = 1 }
                            SmallButton { label: "3 days"; on: win.stRange === 3; onClicked: win.stRange = 3 }
                            SmallButton { label: "14 days"; on: win.stRange === 14; onClicked: win.stRange = 14 } } }
                    Card {
                        Label { text: ScreenTime.fmt(st.total) + (win.stRange === 1 ? " today" : " in the last " + win.stRange + " days"); font.bold: true; font.pointSize: Theme.fontSize + 3 }
                        Row {   // daily bars
                            width: parent.width; height: 90; spacing: 6
                            Repeater {
                                model: st.days
                                Column {
                                    required property var modelData
                                    width: (parent.width - 6 * (st.days.length - 1)) / st.days.length
                                    height: parent.height
                                    Item { width: parent.width; height: parent.height - 16
                                        Rectangle { anchors.bottom: parent.bottom; width: parent.width; radius: 3
                                            height: Math.max(2, parent.height * modelData.seconds / st.maxDay)
                                            color: modelData.date === ScreenTime.today() ? Theme.accent : Theme.accentSoft } }
                                    Dim { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.label; font.pointSize: Theme.smallSize - 3 }
                                }
                            }
                        }
                    }
                    Section { text: "By application" }
                    Card {
                        Dim { visible: st.apps.length === 0; text: "Nothing tracked yet" }
                        Repeater {
                            model: st.apps.slice(0, 12)
                            Column {
                                required property var modelData
                                readonly property real frac: modelData.seconds / Math.max(1, st.total)
                                width: parent.width; spacing: 3
                                Row { width: parent.width; spacing: 8
                                    IconImage { anchors.verticalCenter: parent.verticalCenter; implicitSize: 18; asynchronous: true; source: Apps.icon(modelData.app) }
                                    Label { anchors.verticalCenter: parent.verticalCenter; width: parent.width - 26 - 110; elide: Text.ElideRight; text: Apps.entry(modelData.app)?.name ?? modelData.app; font.pointSize: Theme.smallSize }
                                    Dim { anchors.verticalCenter: parent.verticalCenter; width: 110; horizontalAlignment: Text.AlignRight; text: ScreenTime.fmt(modelData.seconds) + "  ·  " + Math.round(frac * 100) + "%" } }
                                Rectangle { width: parent.width; height: 4; radius: 2; color: Theme.bg3
                                    Rectangle { width: parent.width * frac; height: parent.height; radius: 2; color: Theme.accent } }
                            }
                        }
                    }
                    Row { spacing: 6
                        SmallButton { label: "Reset data"; onClicked: ScreenTime.reset() } }
                        }
                    }
                }

                // ================= POWER =================
                Loader {
                    active: win.tab === "power"; visible: active; width: parent.width
                    sourceComponent: Component {
                        Column {
                            width: parent.width; spacing: 8
                    Card {
                        visible: Battery.present
                        Row { spacing: 12
                            Text { text: Battery.glyph; color: Battery.low ? Theme.red : (Battery.charging ? Theme.green : Theme.fg); font.family: Theme.font; font.pointSize: 30; anchors.verticalCenter: parent.verticalCenter }
                            Column { anchors.verticalCenter: parent.verticalCenter
                                Label { text: Battery.pct + "%"; font.bold: true; font.pointSize: Theme.fontSize + 6 }
                                Dim { text: (Battery.charging ? "Charging" : Battery.full ? "Full" : "Discharging") + (Battery.timeText ? "  ·  " + Battery.timeText : "") } } }
                        Rectangle { width: parent.width; height: 6; radius: 3; color: Theme.bg3
                            Rectangle { width: parent.width * Battery.pct / 100; height: parent.height; radius: 3; color: Battery.low ? Theme.red : (Battery.charging ? Theme.green : Theme.accent) } }
                    }
                    Card {
                        visible: !Battery.present
                        Dim { text: "Desktop: no battery" }
                    }
                    Section { text: "Display"; visible: Brightness.present }
                    Card {
                        visible: Brightness.present
                        Vol {
                            id: bri
                            glyph: "󰃠"; node: null
                            target: Brightness.level
                            onMoved: Brightness.set(value)
                        }
                    }
                    Section { text: "Idle" }
                    Card {
                        ToggleRow { label: "Stay awake"; sub: Idle.inhibit ? "Dimming, locking and sleep are paused" : "Pauses idle dimming, locking and sleep"; on: Idle.inhibit; onToggled: v => Idle.inhibit = v }
                        KV { k: !Battery.present ? "Timeouts" : Battery.saving ? "On battery" : Power.eco ? "Power saver" : "Plugged in"; v: [Idle.cur.dim > 0 ? "dim " + Idle.fmt(Idle.cur.dim) : "", "lock " + Idle.fmt(Idle.cur.lock), "screen off " + Idle.fmt(Idle.cur.screenOff), Idle.cur.suspend > 0 ? "sleep " + Idle.fmt(Idle.cur.suspend) : ""].filter(s => s !== "").join("  ·  ") }
                    }
                    Section { text: Power.watt ? "Policy (watt)" : "Profile" }
                    Card {
                        Row { visible: !Power.watt; spacing: 6
                            Repeater { model: Power.profiles
                                SmallButton { required property string modelData; label: modelData.replace("-", " "); on: Power.profile === modelData; onClicked: Power.set(modelData) } } }
                        Column { visible: Power.watt; width: parent.width; spacing: 2
                            Row { spacing: 8
                                Text { text: Battery.onAc ? "󰚥" : "󰁹"; color: Battery.onAc ? Theme.green : Theme.accent; font.family: Theme.font; font.pointSize: 13 }
                                Label { text: Battery.onAc ? "Wall power: maximum performance" : "Battery: power saving"; font.bold: true; font.pointSize: Theme.smallSize; anchors.verticalCenter: parent.verticalCenter } }
                            Dim { text: "Managed by watt; live thresholds and charging controls below" } }
                    }
                    Section { text: "Peripherals"; visible: Devices.all.length > 0 }
                    Card {
                        visible: Devices.all.length > 0
                        Repeater { model: Devices.all
                            Row { required property var modelData; width: parent.width; spacing: 8
                                Text { text: modelData.glyph; width: 20; color: Theme.fg; font.family: Theme.font; font.pointSize: 12 }
                                Label { text: modelData.name; width: parent.width - 28 - 120; elide: Text.ElideRight; font.pointSize: Theme.smallSize; anchors.verticalCenter: parent.verticalCenter }
                                Rectangle { width: 80; height: 6; radius: 3; color: Theme.bg3; anchors.verticalCenter: parent.verticalCenter
                                    Rectangle { width: parent.width * modelData.pct / 100; height: parent.height; radius: 3; color: modelData.pct < 20 ? Theme.red : Theme.green } }
                                Dim { text: modelData.pct + "%" + (modelData.charging ? " 󱐋" : ""); width: 40; horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter } } }
                    }
                        }
                    }
                }

                Loader { active: win.tab === "power"; visible: active; width: parent.width; sourceComponent: Component { Extra.PowerTools {} } }
                Item { width: 1; height: 8 }
            }
        }
    }
}
