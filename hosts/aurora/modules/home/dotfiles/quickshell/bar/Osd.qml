import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Pipewire
import qs
import qs.services

// Volume, microphone, brightness and layout changes. On the built-in screen
// it slides out of the camera housing; on other screens it expands out of the
// centered Dynamic Island pill.
PanelWindow {
    id: osd
    readonly property bool physicalNotch: screen !== null && screen.name === "eDP-1" && Theme.notchWidth > 0
    readonly property int islandH: physicalNotch ? Theme.notchHeight : Math.max(28, Theme.barHeight - 8)
    readonly property int lip: islandH
    anchors { top: true }
    readonly property real rest: Math.max(physicalNotch ? Theme.notchWidth : 132, Launcher.notchSpanFor(screen))
    readonly property real full: Math.max(physicalNotch ? Theme.notchWidth + 60 : 284, rest)
    implicitWidth: Math.max(300, full + 16)
    implicitHeight: lip + 44 + (physicalNotch ? 0 : 8)
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    mask: Region {}
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "qs-osd"
    visible: shown || slide.running

    property bool shown: false
    property bool ready: false
    property string kind: "volume"          // volume | mic | layout | brightness | kbdlight

    readonly property PwNode sink: Pipewire.defaultAudioSink
    readonly property PwNode source: Pipewire.defaultAudioSource
    PwObjectTracker { objects: [osd.sink, osd.source] }
    readonly property real volume: sink?.audio?.volume ?? 0
    readonly property bool muted: sink?.audio?.muted ?? false
    readonly property real micVolume: source?.audio?.volume ?? 0
    readonly property bool micMuted: source?.audio?.muted ?? false
    readonly property string layout: Niri.layout

    readonly property real level: kind === "mic" ? micVolume : kind === "brightness" ? Brightness.level : kind === "kbdlight" ? KbdLight.level : volume
    readonly property bool isMuted: kind === "mic" ? micMuted : kind === "volume" ? muted : false
    readonly property string glyph: kind === "layout" || kind === "kbdlight" ? "󰌌"
        : kind === "brightness" ? (level < 0.34 ? "󰃞" : level < 0.67 ? "󰃟" : "󰃠")
        : kind === "mic" ? (micMuted ? "󰍭" : "󰍬")
        : (muted ? "󰖁" : (volume < 0.01 ? "󰕿" : volume < 0.5 ? "󰖀" : "󰕾"))

    Timer { interval: 1500; running: true; onTriggered: osd.ready = true }
    Timer { id: hide; interval: Settings.s.osd.timeoutMs; onTriggered: osd.shown = false }

    function ping(k) {
        // the open notch and control center already show these sliders
        if (!ready || Launcher.notchOpen || Launcher.controlOpen) return
        kind = k; shown = true; hide.restart()
    }
    onVolumeChanged: ping("volume")
    onMutedChanged: ping("volume")
    onMicVolumeChanged: ping("mic")
    onMicMutedChanged: ping("mic")
    onLayoutChanged: ping("layout")
    Connections { target: Brightness; function onOsd() { osd.ping("brightness") } }
    Connections { target: KbdLight; function onOsd() { osd.ping("kbdlight") } }

    Rectangle {
        id: pill
        anchors.top: parent.top
        anchors.topMargin: osd.physicalNotch ? 0 : 4
        anchors.horizontalCenter: parent.horizontalCenter
        readonly property real t: osd.shown ? 1 : 0
        property real p: t
        Behavior on p { enabled: !Theme.reducedMotion; NumberAnimation { id: slide; duration: 200; easing.type: Easing.OutCubic } }
        width: osd.rest + (osd.full - osd.rest) * p
        height: osd.lip + 44 * p
        opacity: 1
        clip: true
        color: "#000000"
        border.width: osd.physicalNotch ? 0 : 1
        border.color: "#20ffffff"
        topLeftRadius: osd.physicalNotch ? 0 : (osd.islandH / 2 + (22 - osd.islandH / 2) * p)
        topRightRadius: topLeftRadius
        bottomLeftRadius: osd.physicalNotch ? 22 : (osd.islandH / 2 + (22 - osd.islandH / 2) * p)
        bottomRightRadius: bottomLeftRadius

        Item {
            width: osd.full; height: 44
            anchors.horizontalCenter: parent.horizontalCenter
            y: osd.lip - 4 * (osd.physicalNotch ? 1 : 0)
            opacity: pill.p
            Text {
                id: icon
                x: 20; anchors.verticalCenter: parent.verticalCenter; width: 24
                text: osd.glyph
                color: osd.isMuted ? Theme.fgDim : "#ffffff"
                font.family: Theme.font; font.pointSize: 15
            }
            Rectangle {
                visible: osd.kind !== "layout"
                anchors.left: icon.right; anchors.leftMargin: 10; anchors.right: num.left; anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                height: 6; radius: 3; color: "#33ffffff"
                Rectangle { width: parent.width * Math.max(0, Math.min(1, osd.level)); height: parent.height; radius: 3; color: osd.isMuted ? Theme.fgDim : Theme.accent }
            }
            Text {
                visible: osd.kind === "layout"
                anchors.centerIn: parent
                text: Niri.layoutNames[Niri.layoutIdx] || osd.layout.toUpperCase()
                color: "#ffffff"; font.bold: true; font.family: Theme.font; font.pointSize: Theme.smallSize
            }
            Text {
                id: num
                visible: osd.kind !== "layout"
                anchors.right: parent.right; anchors.rightMargin: 20; anchors.verticalCenter: parent.verticalCenter
                width: 34; horizontalAlignment: Text.AlignRight
                text: osd.isMuted ? "off" : Math.round(osd.level * 100)
                color: "#b0ffffff"; font.family: Theme.font; font.pointSize: Theme.smallSize
            }
        }
    }
}
