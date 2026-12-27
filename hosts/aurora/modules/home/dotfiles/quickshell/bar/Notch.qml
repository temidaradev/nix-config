import QtQuick
import QtQuick.Controls
import QtQuick.Shapes
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import Quickshell.Wayland
import Quickshell.Widgets
import qs
import qs.services

// A Boring-Notch / Dynamic Island panel. On the built-in notched screen (eDP-1)
// it sits flush in the camera housing; on screens without a notch it floats as
// a centered Dynamic Island pill in the bar. Clicking opens paged controls,
// media, system stats, weather and calendar.
PanelWindow {
    id: win
    readonly property bool physicalNotch: screen !== null && screen.name === "eDP-1" && Theme.notchWidth > 0
    readonly property bool isHudTarget: Launcher.focusedScreen
        ? screen === Launcher.focusedScreen
        : (Quickshell.screens.length > 0 && screen === Quickshell.screens[0])
    visible: true
    anchors { top: true }
    readonly property var activity: Activity.current
    readonly property bool liveMedia: activity === null && Media.player !== null && Media.playing
    readonly property bool airPodsWings: activity === null && !liveMedia && AirPods.connected
    readonly property int wingWidth: activity !== null ? 62 : liveMedia ? 44 : (airPodsWings ? 48 : 0)
    readonly property int islandHeight: physicalNotch ? Theme.notchHeight : Math.max(28, Theme.barHeight - 8)
    readonly property int collapsedWidth: physicalNotch
        ? Math.max(1, Theme.notchWidth + wingWidth * 2)
        : (activity !== null ? 196 : liveMedia ? 256 : (airPodsWings ? 208 : 132))
    implicitWidth: collapsedWidth
    implicitHeight: physicalNotch ? Theme.notchHeight : Theme.barHeight
    onImplicitWidthChanged: Launcher.setNotchSpan(win.screen, implicitWidth)
    Component.onCompleted: Launcher.setNotchSpan(win.screen, implicitWidth)
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "qs-notch"

    property bool expanded: false
    property int page: 0
    property bool syncing: false
    property bool airPodsHudVisible: false
    property bool airPodsHudOpen: false
    property string airPodsHudMode: ""
    readonly property var pageNames: ["Controls", "Media", "System", "Weather", "Calendar"]
    readonly property PwNode sink: Pipewire.defaultAudioSink
    PwObjectTracker { objects: [win.sink] }
    readonly property real volume: sink?.audio?.volume ?? 0
    readonly property bool muted: sink?.audio?.muted ?? false
    readonly property var player: Media.player
    readonly property real mediaLen: player && player.length > 0 ? player.length : 0
    readonly property real mediaPos: player ? Math.min(player.position, mediaLen || player.position) : 0
    readonly property var rootDisk: SysStats.disks.find(d => d.mount === "/")
    readonly property real memPct: SysStats.memTotal > 0 ? SysStats.memUsed / SysStats.memTotal * 100 : 0

    function open() { if (!win.expanded) win.expanded = true }
    function dismiss() { win.expanded = false }
    function toggle() { win.expanded = !win.expanded }
    function setPage(i) {
        win.page = Math.max(0, Math.min(win.pageNames.length - 1, i))
        if (win.expanded) Launcher.notchPage = win.page
    }
    function hhmm(iso) { return iso ? String(iso).slice(11, 16) : "--:--" }
    function dayName(iso, i) { return i === 0 ? "Today" : Qt.formatDate(new Date(iso + "T12:00"), "ddd") }
    function ancTint(mode) {
        if (mode === "nc") return Theme.accent
        if (mode === "transparency") return Theme.cyan
        if (mode === "adaptive") return Theme.green
        return Theme.fgDim
    }
    function podColor(pod) {
        if (!pod) return Theme.fgDim
        if (pod.level <= 20) return Theme.red
        if (pod.charging) return Theme.green
        return Theme.accent
    }

    function showAirPodsHud(mode) {
        win.airPodsHudMode = mode || (AirPods.connected ? "connected" : "case_open")
        airPodsHudHideTimer.stop()
        win.airPodsHudVisible = true
        win.airPodsHudOpen = true
        airPodsHudTimer.interval = win.airPodsHudMode === "anc" ? 2400
            : (win.airPodsHudMode === "case_open" ? 6500 : 4500)
        airPodsHudTimer.restart()
    }
    function hideAirPodsHud() {
        airPodsHudTimer.stop()
        win.airPodsHudOpen = false
        airPodsHudHideTimer.restart()
    }

    Timer {
        id: airPodsHudTimer
        interval: 4500
        onTriggered: win.hideAirPodsHud()
    }
    Timer {
        id: airPodsHudHideTimer
        interval: 220
        onTriggered: win.airPodsHudVisible = false
    }

    Connections {
        target: AirPods
        function onHudSeqChanged() {
            if (!win.isHudTarget || win.expanded || Lock.locked || Idle.screensOff) return
            win.showAirPodsHud(AirPods.hudEvent)
        }
    }

    onExpandedChanged: {
        if (expanded) {
            win.airPodsHudOpen = false
            win.airPodsHudVisible = false
            airPodsHudTimer.stop()
            airPodsHudHideTimer.stop()
        }
        if (!win.syncing) {
            win.syncing = true
            if (expanded) {
                Launcher.closeOthersForNotch()
                Launcher.notchScreen = win.screen
            }
            Launcher.notchOpen = expanded
            if (expanded) Launcher.notchPage = win.page
            win.syncing = false
        }
        if (expanded) {
            Power.refresh(); Network.refresh(); Fan.refresh(); SysStats.refreshSlow()
            Brightness.refresh(); KbdLight.refresh(); AirPods.refresh()
        }
    }
    onPageChanged: {
        if (win.expanded && !win.syncing) Launcher.notchPage = win.page
    }

    Connections {
        target: Launcher
        function onNotchOpenChanged() {
            if (win.syncing) return
            const mine = Launcher.notchOpen && (Launcher.notchScreen === win.screen || (Launcher.notchScreen === null && win.isHudTarget))
            if (mine) {
                win.page = Launcher.notchPage
                win.expanded = true
            } else if (win.expanded) {
                win.syncing = true
                win.expanded = false
                win.syncing = false
            }
        }
        function onNotchScreenChanged() {
            if (win.syncing) return
            if (Launcher.notchOpen && Launcher.notchScreen !== win.screen && win.expanded) {
                win.syncing = true
                win.expanded = false
                win.syncing = false
            } else if (Launcher.notchOpen && Launcher.notchScreen === win.screen && !win.expanded) {
                win.page = Launcher.notchPage
                win.expanded = true
            }
        }
        function onNotchPageChanged() {
            if (win.expanded && !win.syncing && win.page !== Launcher.notchPage)
                win.page = Launcher.notchPage
        }
        function onAirPodsHudRequested(mode) {
            if (win.isHudTarget && !win.expanded && !Lock.locked && !Idle.screensOff)
                win.showAirPodsHud(mode)
        }
    }

    component NCard: Rectangle {
        id: card
        default property alias content: col.data
        width: parent ? parent.width : 0
        height: col.implicitHeight + 24
        radius: 16
        color: Theme.ink(0x14)
        Column { id: col; x: 12; y: 12; width: card.width - 24; spacing: 6 }
    }

    component NTitle: Text {
        color: Theme.fgDim
        font.family: Theme.font
        font.pointSize: Theme.smallSize - 1
        font.bold: true
    }

    component StatCard: Rectangle {
        id: card
        property string glyph
        property string label
        property string value
        property string sub: ""
        property string sub2: ""
        property color tint: Theme.accent
        default property alias graph: slot.data
        radius: 16; color: Theme.ink(0x14)
        Column {
            x: 10; y: 10; width: card.width - 20; spacing: 2
            Row { spacing: 6
                Text { text: card.glyph; color: card.tint; font.family: Theme.font; font.pointSize: 12 }
                Text { text: card.label; color: Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.smallSize - 1 }
            }
            Text { text: card.value; color: Theme.fg; font.bold: true; font.family: Theme.font; font.pointSize: Theme.fontSize + 7 }
            Text { width: parent.width; elide: Text.ElideRight; visible: text !== ""; text: card.sub; color: Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.smallSize - 1 }
            Text { width: parent.width; elide: Text.ElideRight; visible: text !== ""; text: card.sub2; color: Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.smallSize - 1 }
        }
        Item { id: slot; anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 10; height: 34 }
    }

    Rectangle {
        id: collapsedPill
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: win.physicalNotch ? 0 : 4
        height: win.islandHeight
        color: "#000000"
        topLeftRadius: win.physicalNotch ? 0 : height / 2
        topRightRadius: win.physicalNotch ? 0 : height / 2
        bottomLeftRadius: win.physicalNotch ? Theme.notchRadius : height / 2
        bottomRightRadius: win.physicalNotch ? Theme.notchRadius : height / 2
        border.width: win.physicalNotch ? 0 : 1
        border.color: pillHover.hovered ? "#38ffffff" : "#1cffffff"
        Behavior on border.color { enabled: !Theme.reducedMotion; ColorAnimation { duration: 140 } }

        HoverHandler { id: pillHover }

        // Dynamic Island idle handle (non-notch screens only)
        Rectangle {
            visible: !win.physicalNotch && win.activity === null && !win.liveMedia && !win.airPodsWings
            anchors.centerIn: parent
            width: pillHover.hovered ? 42 : 34
            height: 4
            radius: 2
            color: pillHover.hovered ? "#66ffffff" : "#2effffff"
            Behavior on width { enabled: !Theme.reducedMotion; NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            Behavior on color { enabled: !Theme.reducedMotion; ColorAnimation { duration: 140 } }
        }

        // Live activity: icon on the left, label in center (Dynamic Island), value on the right
        Text {
            visible: win.activity !== null
            x: win.physicalNotch ? 16 : 13; anchors.verticalCenter: parent.verticalCenter
            text: win.activity?.glyph ?? ""; color: win.activity?.tint ?? Theme.fg
            font.family: Theme.iconFont; font.pointSize: 14
        }
        Text {
            visible: !win.physicalNotch && win.activity !== null
            anchors.left: parent.left; anchors.leftMargin: 36
            anchors.right: parent.right; anchors.rightMargin: 60
            anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: {
                const id = win.activity?.id ?? ""
                if (id === "rec") return "Recording"
                if (id === "timer") return "Timer"
                if (id === "focus") return "Focus"
                if (id === "sleep") return "Sleep"
                return ""
            }
            color: "#c8ffffff"
            font.family: Theme.font; font.pointSize: Theme.smallSize - 1; font.weight: Font.Medium
        }
        Text {
            visible: win.activity !== null
            anchors.right: parent.right; anchors.rightMargin: 13; anchors.verticalCenter: parent.verticalCenter
            text: win.activity?.text ?? ""; color: win.activity?.tint ?? Theme.fg
            font.family: Theme.font; font.bold: true; font.pointSize: Theme.smallSize; font.features: { "tnum": 1 }
        }

        // Left wing: mini album artwork while music plays (true rounded clip)
        ClippingRectangle {
            visible: win.liveMedia
            x: win.physicalNotch ? 10 : 6
            anchors.verticalCenter: parent.verticalCenter
            width: win.physicalNotch ? 26 : 24
            height: win.physicalNotch ? 26 : 24
            radius: win.physicalNotch ? 7 : 12
            color: Theme.bg3
            Image {
                anchors.fill: parent
                source: Media.artUrl
                fillMode: Image.PreserveAspectCrop
                smooth: true
                mipmap: true
                sourceSize: Qt.size(64, 64)
            }
            Text {
                visible: Media.artUrl === ""
                anchors.centerIn: parent
                text: "󰝚"
                color: Theme.accent
                font.family: Theme.font
                font.pointSize: 12
            }
        }

        // Dynamic Island center track title (non-notch screens only)
        Text {
            visible: !win.physicalNotch && win.liveMedia
            anchors.left: parent.left; anchors.leftMargin: 38
            anchors.right: parent.right; anchors.rightMargin: 44
            anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: Media.title || Media.artist || "Playing"
            color: "#e6ffffff"
            font.family: Theme.font; font.pointSize: Theme.smallSize - 1; font.weight: Font.Medium
        }

        // Right wing: real audio-synced equalizer bars (shared cava in Media.qml) while music plays
        Row {
            id: eqRow
            visible: win.liveMedia && Media.visualizer
            anchors.right: parent.right
            anchors.rightMargin: win.physicalNotch ? 11 : 13
            anchors.verticalCenter: parent.verticalCenter
            height: win.physicalNotch ? 20 : 16
            spacing: 2

            Repeater {
                model: 5
                Item {
                    required property int index
                    width: 3; height: eqRow.height
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.verticalCenter: parent.verticalCenter
                        width: 3
                        height: Math.max(4, Math.round(eqRow.height * ((Media.notchEqLevels[index] ?? 18) / 100)))
                        radius: 1.5
                        color: Theme.accent
                    }
                }
            }
        }

        // Power saver: a still glyph, cava stays off
        Text {
            visible: win.liveMedia && !Media.visualizer
            anchors.right: parent.right; anchors.rightMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            text: "󰝚"; color: Theme.accent
            font.family: Theme.font; font.pointSize: 13
        }

        // Left AirPods wing when connected (and no live music wing)
        Item {
            visible: win.airPodsWings
            x: win.physicalNotch ? 10 : 8
            anchors.verticalCenter: parent.verticalCenter
            width: 28; height: 24
            Text {
                anchors.centerIn: parent
                text: AirPods.speaking ? "󰍬" : "󱡏"
                color: AirPods.speaking ? Theme.yellow : win.ancTint(AirPods.state.anc)
                font.family: Theme.font
                font.pointSize: 14
            }
        }

        // Dynamic Island center AirPods label (non-notch screens only)
        Text {
            visible: !win.physicalNotch && win.airPodsWings
            anchors.left: parent.left; anchors.leftMargin: 38
            anchors.right: parent.right; anchors.rightMargin: 48
            anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: AirPods.displayName
            color: "#e6ffffff"
            font.family: Theme.font; font.pointSize: Theme.smallSize - 1; font.weight: Font.Medium
        }

        // Right AirPods wing: lowest bud battery % when connected (and no live music wing)
        Item {
            visible: win.airPodsWings
            anchors.right: parent.right
            anchors.rightMargin: win.physicalNotch ? 8 : 10
            anchors.verticalCenter: parent.verticalCenter
            width: 36; height: 24
            Text {
                anchors.centerIn: parent
                text: AirPods.level >= 0 ? (AirPods.charging ? "󰂄" : "") + AirPods.level + "%" : "󱡏"
                color: AirPods.level >= 0 && AirPods.level <= 20 ? Theme.red : (AirPods.charging ? Theme.green : Theme.fg)
                font.family: Theme.font
                font.pointSize: Theme.smallSize - 1
                font.bold: true
            }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton
            onClicked: e => {
                Launcher.pointerScreen = win.screen
                if (!win.expanded && win.activity !== null && (e.x < 56 || e.x > parent.width - 56) && Activity.activate()) return
                if (!win.expanded && win.liveMedia && (e.x < 46 || e.x > parent.width - 46)) {
                    win.page = 1   // clicking the music wings opens straight to Media
                    win.open()
                } else if (!win.expanded && win.airPodsWings && (e.x < 48 || e.x > parent.width - 48)) {
                    Launcher.toggleMenu("airpods", win.screen ? win.screen.width / 2 : 0)
                } else {
                    win.toggle()
                }
            }
        }
    }

    // iPhone / Dynamic Island drop-down AirPods HUD (ready to connect / connected / ANC / low battery)
    LazyLoader {
        id: airPodsHudLoader
        active: win.airPodsHudVisible && !win.expanded && !Lock.locked && !Idle.screensOff

        PanelWindow {
            id: hudWin
            screen: win.screen
            anchors { top: true }
            readonly property string uiFont: "Noto Sans"
            readonly property bool compactAnc: win.airPodsHudMode === "anc"
            readonly property var srcLeft: AirPods.connected ? AirPods.state.left : AirPods.nearby?.left
            readonly property var srcRight: AirPods.connected ? AirPods.state.right : AirPods.nearby?.right
            readonly property var srcCase: AirPods.connected ? (AirPods.state.case ?? AirPods.nearby?.case) : AirPods.nearby?.case
            readonly property var podList: {
                const out = []
                if (srcLeft) out.push({ label: "L", pod: srcLeft })
                if (srcRight) out.push({ label: "R", pod: srcRight })
                if (srcCase) out.push({ label: "Case", pod: srcCase })
                return out
            }
            readonly property bool hasPods: podList.length > 0
            readonly property bool isLow: win.airPodsHudMode === "low_battery"
            readonly property bool isConnected: AirPods.connected
            readonly property color statusDotColor: isLow ? "#ff453a"
                : (isConnected ? "#30d158" : "#0a84ff")
            readonly property string statusSubtitle: {
                if (isLow) return AirPods.modelName + " · Low Battery"
                if (isConnected) {
                    const ancTxt = AirPods.state.anc ? AirPods.ancShort(AirPods.state.anc) : "Connected"
                    return AirPods.modelName + " · " + ancTxt
                }
                return AirPods.modelName + " · Ready to Connect"
            }
            readonly property int fillet: win.physicalNotch ? 14 : 0
            readonly property int hudTopPad: win.physicalNotch ? Theme.notchHeight : 14
            readonly property int targetW: compactAnc ? Math.max(win.physicalNotch ? Theme.notchWidth + 68 : 228, 228) : (hasPods ? 356 : 336)
            readonly property int targetH: hudTopPad + (compactAnc ? (win.physicalNotch ? 40 : 30) : (hasPods ? 110 : 62))
            implicitWidth: targetW + fillet * 2
            implicitHeight: targetH + (win.physicalNotch ? 4 : 8)
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "qs-notch-airpods-hud"

            // Left concave Apple notch fillet (physical notch only)
            Shape {
                visible: win.physicalNotch
                anchors.right: hudCard.left
                anchors.top: hudCard.top
                width: hudWin.fillet; height: hudWin.fillet
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeWidth: 0
                    fillColor: "#000000"
                    startX: hudWin.fillet; startY: 0
                    PathLine { x: 0; y: 0 }
                    PathArc { x: hudWin.fillet; y: hudWin.fillet; radiusX: hudWin.fillet; radiusY: hudWin.fillet; direction: PathArc.Clockwise }
                    PathLine { x: hudWin.fillet; y: 0 }
                }
            }

            // Right concave Apple notch fillet (physical notch only)
            Shape {
                visible: win.physicalNotch
                anchors.left: hudCard.right
                anchors.top: hudCard.top
                width: hudWin.fillet; height: hudWin.fillet
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeWidth: 0
                    fillColor: "#000000"
                    startX: 0; startY: 0
                    PathLine { x: hudWin.fillet; y: 0 }
                    PathArc { x: 0; y: hudWin.fillet; radiusX: hudWin.fillet; radiusY: hudWin.fillet; direction: PathArc.Counterclockwise }
                    PathLine { x: 0; y: 0 }
                }
            }

            Rectangle {
                id: hudCard
                anchors.top: parent.top
                anchors.topMargin: win.physicalNotch ? 0 : 4
                anchors.horizontalCenter: parent.horizontalCenter
                property bool mounted: false
                readonly property bool openNow: mounted && win.airPodsHudOpen
                width: openNow ? hudWin.targetW : Math.max(win.collapsedWidth, win.physicalNotch ? Theme.notchWidth : 132)
                height: openNow ? hudWin.targetH : win.islandHeight
                clip: true
                color: "#000000"
                border.width: win.physicalNotch ? 0 : 1
                border.color: "#22ffffff"
                topLeftRadius: win.physicalNotch ? 0 : (openNow ? (hudWin.compactAnc ? 20 : 28) : win.islandHeight / 2)
                topRightRadius: topLeftRadius
                bottomLeftRadius: openNow ? (hudWin.compactAnc ? 20 : 28) : (win.physicalNotch ? Theme.notchRadius : win.islandHeight / 2)
                bottomRightRadius: bottomLeftRadius

                Component.onCompleted: mounted = true
                Behavior on width {
                    enabled: !Theme.reducedMotion
                    NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
                }
                Behavior on height {
                    enabled: !Theme.reducedMotion
                    NumberAnimation { duration: 280; easing.type: Easing.OutBack; easing.overshoot: 0.38 }
                }

                HoverHandler {
                    onHoveredChanged: {
                        if (hovered) airPodsHudTimer.stop()
                        else if (win.airPodsHudOpen) airPodsHudTimer.restart()
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        win.hideAirPodsHud()
                        if (!AirPods.connected && (AirPods.state.pairedAddress !== "" || AirPods.btDevice)) AirPods.connect()
                        else Launcher.toggleMenu("airpods", win.screen ? win.screen.width / 2 : 0)
                    }
                }

                // Compact ANC mode-change Dynamic Island pill
                Row {
                    visible: hudWin.compactAnc
                    opacity: hudCard.openNow ? 1 : 0
                    Behavior on opacity { enabled: !Theme.reducedMotion; NumberAnimation { duration: 150 } }
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.verticalCenter: win.physicalNotch ? undefined : parent.verticalCenter
                    anchors.bottom: win.physicalNotch ? parent.bottom : undefined
                    anchors.bottomMargin: 11
                    spacing: 8
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: AirPods.ancGlyph(AirPods.state.anc)
                        color: win.ancTint(AirPods.state.anc)
                        font.family: Theme.font; font.pixelSize: 16
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: AirPods.ancLabel(AirPods.state.anc)
                        color: "#ffffff"
                        font.family: hudWin.uiFont; font.pixelSize: 13; font.weight: Font.DemiBold
                    }
                }

                // Full iPhone / Dynamic Island AirPods HUD
                Column {
                    visible: !hudWin.compactAnc
                    opacity: hudCard.openNow ? 1 : 0
                    Behavior on opacity { enabled: !Theme.reducedMotion; NumberAnimation { duration: 160 } }
                    x: 16; y: win.physicalNotch ? Theme.notchHeight + 6 : 16
                    width: parent.width - 32
                    spacing: 10

                    // Hero row: AirPods artwork + Name/Status + Connect / ANC pill
                    Item {
                        width: parent.width; height: 44

                        // Custom sculpted glossy white AirPods 5 illustration (Retina SVG)
                        Item {
                            id: artBox
                            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                            width: 44; height: 44

                            Image {
                                id: airpodsArt
                                anchors.centerIn: parent
                                width: 42; height: 42
                                source: Qt.resolvedUrl("airpods-art.svg")
                                sourceSize: Qt.size(88, 88)
                                smooth: true
                                property real bob: 0
                                SequentialAnimation on bob {
                                    running: !Theme.reducedMotion && !hudWin.isConnected && hudCard.openNow
                                    loops: Animation.Infinite
                                    NumberAnimation { from: -1.5; to: 1.5; duration: 1200; easing.type: Easing.InOutSine }
                                    NumberAnimation { from: 1.5; to: -1.5; duration: 1200; easing.type: Easing.InOutSine }
                                }
                                transform: Translate { y: airpodsArt.bob }
                            }
                        }

                        // Title & Status
                        Column {
                            anchors.left: artBox.right; anchors.leftMargin: 10
                            anchors.right: actionSlot.left; anchors.rightMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2
                            Text {
                                width: parent.width; elide: Text.ElideRight
                                text: AirPods.displayName
                                color: "#ffffff"
                                font.family: hudWin.uiFont; font.pixelSize: 14; font.weight: Font.DemiBold
                            }
                            Row {
                                width: parent.width; spacing: 6
                                Rectangle {
                                    width: 6; height: 6; radius: 3
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: hudWin.statusDotColor
                                }
                                Text {
                                    width: parent.width - 12; elide: Text.ElideRight
                                    text: hudWin.statusSubtitle
                                    color: hudWin.isLow ? "#ff6961" : "#8e8e93"
                                    font.family: hudWin.uiFont; font.pixelSize: 11
                                }
                            }
                        }

                        // Right CTA: Apple Connect pill (disconnected) or ANC / Battery ring (connected)
                        Item {
                            id: actionSlot
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            width: !hudWin.isConnected ? 80 : (hudWin.hasPods && AirPods.state.anc ? 84 : 38)
                            height: 36

                            // Disconnected -> sleek Apple blue pill "Connect"
                            Rectangle {
                                visible: !hudWin.isConnected
                                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                width: 80; height: 30; radius: 15
                                color: connMa.pressed ? "#0066cc" : (connMa.containsMouse ? "#2894ff" : "#0a84ff")
                                scale: connMa.pressed ? 0.96 : 1.0
                                Behavior on scale { enabled: !Theme.reducedMotion; NumberAnimation { duration: 100 } }
                                Text {
                                    anchors.centerIn: parent
                                    text: "Connect"
                                    color: "#ffffff"
                                    font.family: hudWin.uiFont; font.pixelSize: 12; font.weight: Font.DemiBold
                                }
                                MouseArea {
                                    id: connMa
                                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: { AirPods.connect(); win.hideAirPodsHud() }
                                }
                            }

                            // Connected + pods shown -> sleek dark frosted ANC cycle pill
                            Rectangle {
                                visible: hudWin.isConnected && hudWin.hasPods && AirPods.state.anc !== null
                                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                width: 84; height: 28; radius: 14
                                color: ancMa.containsMouse ? "#2c2c2e" : "#1c1c1e"
                                Row {
                                    anchors.centerIn: parent; spacing: 5
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: AirPods.ancGlyph(AirPods.state.anc)
                                        color: win.ancTint(AirPods.state.anc)
                                        font.family: Theme.font; font.pixelSize: 12
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: AirPods.ancShort(AirPods.state.anc)
                                        color: "#f2f2f7"
                                        font.family: hudWin.uiFont; font.pixelSize: 11; font.weight: Font.Medium
                                    }
                                }
                                MouseArea {
                                    id: ancMa
                                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: AirPods.cycleAnc()
                                }
                            }

                            // Connected without pod breakdown -> iOS Circular Battery Ring
                            Item {
                                visible: hudWin.isConnected && (!hudWin.hasPods || AirPods.state.anc === null) && AirPods.level >= 0
                                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                width: 34; height: 34
                                PodRing {
                                    anchors.fill: parent
                                    pct: Math.max(0, AirPods.level)
                                    charging: AirPods.charging
                                    strokeW: 3.0
                                }
                                Text {
                                    visible: !AirPods.charging
                                    anchors.centerIn: parent
                                    text: AirPods.level
                                    color: "#ffffff"
                                    font.family: hudWin.uiFont; font.pixelSize: 10; font.weight: Font.Bold
                                }
                            }
                        }
                    }

                    // Bottom pod capsules (ONLY visible when real L / R / Case battery data exists)
                    Row {
                        visible: hudWin.hasPods
                        width: parent.width; spacing: 8
                        Repeater {
                            model: hudWin.podList
                            Rectangle {
                                required property var modelData
                                readonly property int cnt: hudWin.podList.length
                                width: (parent.width - 8 * (cnt - 1)) / cnt
                                height: 36; radius: 12
                                color: "#141416"

                                Row {
                                    anchors.centerIn: parent
                                    spacing: 7
                                    PodRing {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 20; height: 20; strokeW: 2.4
                                        pct: modelData.pod.level
                                        charging: !!modelData.pod.charging
                                    }
                                    Row {
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 4
                                        Text {
                                            anchors.baseline: pctTxt.baseline
                                            text: modelData.label
                                            color: "#8e8e93"
                                            font.family: hudWin.uiFont; font.pixelSize: 11; font.weight: Font.Medium
                                        }
                                        Text {
                                            id: pctTxt
                                            text: modelData.pod.level + "%"
                                            color: modelData.pod.level <= 20 ? "#ff453a" : "#ffffff"
                                            font.family: hudWin.uiFont; font.pixelSize: 12; font.weight: Font.DemiBold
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

    LazyLoader {
        id: overlayLoader
        active: win.expanded

        PanelWindow {
            id: overlay
            screen: win.screen
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "qs-notch-open"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

            Item {
                anchors.fill: parent
                focus: true
                Keys.onEscapePressed: win.dismiss()

                // Click anywhere outside the notch panel to close it
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                    onClicked: win.dismiss()
                }

                Reveal { id: reveal; duration: 240 }

                Rectangle {
                    id: panel
                    anchors.top: parent.top
                    anchors.topMargin: win.physicalNotch ? 0 : 4
                    anchors.horizontalCenter: parent.horizontalCenter
                    // grows out of the cutout or Dynamic Island; content keeps its final size
                    readonly property real topPad: win.physicalNotch ? Theme.notchHeight + 8 : 16
                    readonly property real fullWidth: Math.min(980, parent.width - 16)
                    readonly property real fullHeight: body.implicitHeight + topPad + 16
                    width: win.implicitWidth + (fullWidth - win.implicitWidth) * reveal.value
                    height: win.islandHeight + (fullHeight - win.islandHeight) * reveal.value
                    clip: reveal.value < 1
                    color: "#000000"
                    border.width: win.physicalNotch ? 0 : 1
                    border.color: "#20ffffff"
                    topLeftRadius: win.physicalNotch ? 0 : (win.islandHeight / 2 + (30 - win.islandHeight / 2) * reveal.value)
                    topRightRadius: topLeftRadius
                    bottomLeftRadius: win.physicalNotch ? 30 : (win.islandHeight / 2 + (30 - win.islandHeight / 2) * reveal.value)
                    bottomRightRadius: bottomLeftRadius

                    // Swallow clicks on the panel background so they don't dismiss
                    MouseArea { anchors.fill: parent }

                    // Click the top notch/island strip to close
                    MouseArea {
                        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                        height: win.physicalNotch ? Theme.notchHeight : 16
                        cursorShape: Qt.PointingHandCursor
                        acceptedButtons: Qt.LeftButton
                        onClicked: win.dismiss()
                    }

                    Column {
                        id: body
                        x: (panel.width - panel.fullWidth) / 2 + 18
                        y: panel.topPad
                        width: panel.fullWidth - 36
                        opacity: reveal.value
                        spacing: 8

                // ---- page tabs ----
                Item {
                    width: parent.width; height: 32
                    Segmented {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 520; height: 30
                        options: win.pageNames.map((n, i) => ({ label: n, value: i }))
                        current: win.page
                        onChosen: v => win.setPage(v)
                    }
                    WheelHandler {
                        acceptedDevices: PointerDevice.Mouse
                        onWheel: e => win.setPage(win.page + (e.angleDelta.y < 0 || e.angleDelta.x < 0 ? 1 : -1))
                    }
                }

                SwipeView {
                    id: pager
                    width: parent.width; height: 372
                    interactive: true
                    clip: true
                    currentIndex: win.page
                    onCurrentIndexChanged: if (win.page !== currentIndex) win.page = currentIndex

                    // ================= controls =================
                    Item {
                        width: pager.width; height: pager.height
                        NotchControls { anchors.fill: parent; onDone: win.dismiss() }
                    }

            // ================= media =================
            Item {
                width: pager.width; height: pager.height
                NotchMedia { anchors.fill: parent }
            }

            // ================= system =================
            Item {
                width: pager.width; height: pager.height
                Grid {
                    id: sysGrid
                    width: parent.width - sysSide.width - 12; height: parent.height
                    columns: 2; spacing: 12
                    readonly property real cw: (width - 12) / 2
                    readonly property real ch: (height - 12) / 2

                    StatCard {
                        width: sysGrid.cw; height: sysGrid.ch
                        glyph: "󰻠"; label: "CPU"; value: Math.round(SysStats.cpu) + "%"
                        sub: SysInfo.cpuShort
                        sub2: (SysStats.temp > 0 ? Math.round(SysStats.temp) + " °C  ·  " : "") + "load " + SysStats.load
                        Item { anchors.fill: parent; Sparkline { width: parent.width; height: parent.height; values: SysStats.cpuHist } }
                    }
                    StatCard {
                        width: sysGrid.cw; height: sysGrid.ch
                        glyph: "󰍛"; label: "Memory"; tint: Theme.green
                        value: SysStats.fmtBytes(SysStats.memUsed, 1)
                        sub: "of " + SysStats.fmtBytes(SysStats.memTotal, 0) + "  ·  " + Math.round(win.memPct) + "%"
                        sub2: SysStats.swapTotal > 0 ? "swap " + SysStats.fmtBytes(SysStats.swapUsed, 1) + " / " + SysStats.fmtBytes(SysStats.swapTotal, 0) : ""
                        Item { anchors.fill: parent; Sparkline { width: parent.width; height: parent.height; values: SysStats.memHist; color: Theme.green } }
                    }
                    StatCard {
                        width: sysGrid.cw; height: sysGrid.ch
                        glyph: "󰢮"; label: "GPU"; tint: Theme.yellow
                        value: SysStats.gpuAvailable ? Math.round(SysStats.gpu) + "%" : SysStats.gpuTemp > 0 ? Math.round(SysStats.gpuTemp) + " °C" : "—"
                        sub: SysInfo.gpuShort
                        sub2: {
                            const parts = []
                            if (SysStats.gpuTemp > 0) parts.push(Math.round(SysStats.gpuTemp) + " °C")
                            if (SysStats.gpuFreq > 0) parts.push(Math.round(SysStats.gpuFreq) + " MHz")
                            if (SysStats.gpuTotal > 0) parts.push(SysStats.fmtBytes(SysStats.gpuUsed, 1) + " / " + SysStats.fmtBytes(SysStats.gpuTotal, 0))
                            return parts.join("  ·  ")
                        }
                        Item {
                            anchors.fill: parent
                            Sparkline { visible: SysStats.gpuAvailable; width: parent.width; height: parent.height; values: SysStats.gpuHist; color: Theme.yellow }
                            Rectangle { visible: !SysStats.gpuAvailable; anchors.bottom: parent.bottom; width: parent.width * Math.min(1, SysStats.gpuTemp / 100); height: 4; radius: 2; color: Theme.yellow }
                        }
                    }
                    StatCard {
                        width: sysGrid.cw; height: sysGrid.ch
                        glyph: "󰛳"; label: "Network"; tint: Theme.cyan
                        value: "󰁅 " + SysStats.fmtRate(SysStats.rx)
                        sub: "󰁝 " + SysStats.fmtRate(SysStats.tx)
                        Item { anchors.fill: parent; Sparkline { width: parent.width; height: parent.height; values: SysStats.rxHist; max: Math.max(1, ...SysStats.rxHist); color: Theme.cyan } }
                    }
                }
                Column {
                    id: sysSide
                    anchors.right: parent.right
                    width: 340; height: parent.height; spacing: 12
                    NCard {
                        width: parent.width; height: (parent.height - 12) / 2
                        NTitle { text: "Top processes" }
                        Loader {
                            width: parent.width
                            active: win.expanded && win.page === 2
                            sourceComponent: TopProcs { by: "cpu"; count: 5 }
                        }
                    }
                    NCard {
                        width: parent.width; height: (parent.height - 12) / 2
                        clip: true
                        NTitle { text: "Disks" }
                        Repeater {
                            model: SysStats.disks.slice(0, 3)
                            DiskRow { required property var modelData; width: parent.width; disk: modelData }
                        }
                    }
                }
            }

            // ================= weather =================
            Item {
                width: pager.width; height: pager.height
                Column {
                    visible: !Weather.ready
                    anchors.centerIn: parent; spacing: 6
                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: "󰖐"; color: Theme.ink(0x55); font.family: Theme.font; font.pointSize: 40 }
                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: Weather.error || "Loading weather…"; color: Theme.fg; font.family: Theme.font; font.pointSize: Theme.fontSize }
                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: Weather.city || "No city set"; color: Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.smallSize }
                }
                Column {
                    id: wx
                    visible: Weather.ready
                    anchors.fill: parent; spacing: 10
                    readonly property var c: Weather.current ?? ({})
                    readonly property var today: Weather.daily[0] ?? ({})
                    Item {
                        width: parent.width; height: 86
                        Row {
                            spacing: 14; anchors.verticalCenter: parent.verticalCenter
                            Text { anchors.verticalCenter: parent.verticalCenter; text: Weather.ready ? Weather.glyph(wx.c.code, wx.c.night) : ""; color: Theme.accent; font.family: Theme.font; font.pointSize: 40 }
                            Column {
                                anchors.verticalCenter: parent.verticalCenter; spacing: 1
                                Text { text: (wx.c.temp ?? "–") + "°"; color: Theme.fg; font.family: Theme.font; font.bold: true; font.pointSize: 28 }
                                Text { text: Weather.ready ? Weather.describe(wx.c.code) + "  ·  feels " + wx.c.feels + "°" : ""; color: Theme.fg; font.family: Theme.font; font.pointSize: Theme.fontSize }
                                Text { text: Weather.place + (Weather.updated ? "  ·  updated " + Qt.formatTime(new Date(Weather.updated), "HH:mm") : ""); color: Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.smallSize - 1 }
                            }
                        }
                        Grid {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            columns: 2; columnSpacing: 18; rowSpacing: 4
                            component WFact: Row {
                                id: fact
                                property string glyph
                                property string k
                                property string v
                                spacing: 6
                                Text { width: 16; text: fact.glyph; color: Theme.accent; font.family: Theme.font; font.pointSize: Theme.smallSize }
                                Text { width: 56; text: fact.k; color: Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.smallSize - 1 }
                                Text { width: 78; text: fact.v; color: Theme.fg; font.family: Theme.font; font.pointSize: Theme.smallSize - 1 }
                            }
                            WFact { glyph: "󰖎"; k: "Humidity"; v: (wx.c.humidity ?? "–") + "%" }
                            WFact { glyph: "󰖝"; k: "Wind"; v: (wx.c.wind ?? "–") + " km/h " + Weather.windName(wx.c.windDir) }
                            WFact { glyph: "󰖗"; k: "Rain"; v: (wx.today.pop ?? 0) + "%" }
                            WFact { glyph: "󰖙"; k: "UV"; v: String(Math.round(wx.today.uv ?? wx.c.uv ?? 0)) }
                            WFact { glyph: "󰖜"; k: "Sunrise"; v: win.hhmm(wx.today.sunrise) }
                            WFact { glyph: "󰖛"; k: "Sunset"; v: win.hhmm(wx.today.sunset) }
                        }
                    }
                    Rectangle {
                        width: parent.width; height: 92; radius: 16; color: Theme.ink(0x14)
                        Flickable {
                            id: hours
                            anchors.fill: parent; anchors.margins: 6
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
                                        width: 54; spacing: 3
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
                        width: parent.width; height: parent.height - 86 - 92 - 18; spacing: 8
                        readonly property real lo: Weather.daily.length ? Math.min(...Weather.daily.map(d => d.min)) : 0
                        readonly property real hi: Weather.daily.length ? Math.max(...Weather.daily.map(d => d.max)) : 1
                        readonly property real span: Math.max(1, hi - lo)
                        Repeater {
                            model: Weather.daily
                            Rectangle {
                                id: day
                                required property var modelData
                                required property int index
                                width: (week.width - week.spacing * (Weather.daily.length - 1)) / Math.max(1, Weather.daily.length); height: week.height
                                radius: 16; color: index === 0 ? Theme.ink(0x26) : Theme.ink(0x14)
                                Column {
                                    anchors.centerIn: parent; spacing: 4
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: win.dayName(day.modelData.date, day.index); color: day.index === 0 ? Theme.accent : Theme.fgDim; font.family: Theme.font; font.bold: day.index === 0; font.pointSize: Theme.smallSize - 1 }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: Weather.glyph(day.modelData.code, false); color: Theme.fg; font.family: Theme.font; font.pointSize: 18 }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: day.modelData.max + "°"; color: Theme.fg; font.family: Theme.font; font.bold: true; font.pointSize: Theme.smallSize }
                                    Item {
                                        width: 54; height: 4; anchors.horizontalCenter: parent.horizontalCenter
                                        Rectangle { anchors.fill: parent; radius: 2; color: Theme.bg3 }
                                        Rectangle {
                                            x: parent.width * (day.modelData.min - week.lo) / week.span
                                            width: Math.max(4, parent.width * (day.modelData.max - day.modelData.min) / week.span)
                                            height: parent.height; radius: 2; color: Theme.accent
                                        }
                                    }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: day.modelData.min + "°"; color: Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.smallSize - 1 }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: day.modelData.pop > 0 ? "󰖗 " + day.modelData.pop + "%" : " "; color: Theme.cyan; font.family: Theme.font; font.pointSize: Theme.smallSize - 2 }
                                }
                            }
                        }
                    }
                }
            }

            // ================= calendar =================
            Item {
                width: pager.width; height: pager.height
                CalendarView {
                    anchors.centerIn: parent
                    width: 660
                }
            }
        }
                    }
                }
            }
        }
    }
}
