import QtQuick
import Quickshell
import Quickshell.Services.Pipewire
import qs
import qs.services

BarPopup {
    id: pop
    visible: Launcher.menu === "volume"
    anchorX: Launcher.menuAnchorX
    panelWidth: 380
    onDismissed: Launcher.menu = ""

    readonly property var audioInfo: Workbench.audio?.active || ({})
    readonly property var audioClock: Workbench.audio?.clock || ({})
    readonly property int forcedRate: Number(audioClock["clock.force-rate"] || 0)
    readonly property int liveRate: Number(audioInfo.rate || audioClock["clock.rate"] || 48000)
    readonly property var supportedRates: audioInfo.supportedRates || [44100, 48000, 88200, 96000]
    readonly property var supportedFormats: audioInfo.supportedFormats || []
    readonly property string configuredFormat: audioInfo.configuredFormat || ""
    readonly property bool isBluetooth: !!audioInfo.isBluetooth
    readonly property var btProfiles: audioInfo.btProfiles || []
    readonly property string btProfile: audioInfo.btProfile || ""
    readonly property string ldacQuality: audioInfo.ldacQuality || "auto"
    readonly property bool isLdac: isBluetooth && btProfile.toLowerCase().indexOf("ldac") >= 0
    function rateLabel(r) {
        if (r === 0) return "Auto"
        const k = r / 1000
        return (k === Math.floor(k) ? String(k) : k.toFixed(1)) + "k"
    }
    function formatLabel(f) {
        if (!f) return "Auto"
        if (f.indexOf("16") >= 0) return "16-bit"
        if (f.indexOf("24") >= 0) return "24-bit"
        if (f.indexOf("32") >= 0) return "32-bit"
        return f
    }
    readonly property string qualitySummary: {
        const parts = []
        if (isBluetooth) {
            const p = btProfiles.find(x => x.name === btProfile)
            if (p) parts.push(p.label)
            if (isLdac) parts.push(({ auto: "ABR", mq: "330k", sq: "660k", hq: "990k" })[ldacQuality] || ldacQuality)
        } else if (audioInfo.bits > 0) {
            parts.push(audioInfo.bits + "-bit")
        }
        if (liveRate > 0) parts.push(rateLabel(liveRate) + "Hz")
        if (!isBluetooth && audioInfo.pcmKbps > 0) parts.push(audioInfo.pcmKbps + " kbps")
        return parts.join(" · ")
    }

    readonly property PwNode sink: Pipewire.defaultAudioSink
    readonly property PwNode source: Pipewire.defaultAudioSource
    function isInternal(n) {
        const p = n.properties || {}
        const mc = p["media.class"] || ""
        const nn = p["node.name"] || n.name || ""
        return mc.endsWith("/Internal") || nn.startsWith("sgv2.speaker.") || nn.startsWith("sgv2.hold.") || nn.startsWith("sgv2.sense.") || nn.startsWith("sgv2.mic.raw.") || nn === "alsa_output.platform-sound.RawSpeakers"
    }
    readonly property var nodes: Pipewire.nodes.values.filter(n => n.audio)
    readonly property var sinks: nodes.filter(n => !n.isStream && n.isSink && !isInternal(n))
    readonly property var sources: nodes.filter(n => !n.isStream && !n.isSink && !isInternal(n))
    readonly property var streams: nodes.filter(n => n.isStream && n.isSink && !(n.name || "").startsWith("sgv2."))
    PwObjectTracker { objects: pop.nodes }
    function name(n) { return n ? (n.nickname || n.description || n.name) : "none" }
    function appName(n) { const p = n.properties || {}; return (p["application.name"] || p["node.name"] || n.name) + (p["media.name"] ? "  ·  " + p["media.name"] : "") }
    readonly property bool muted: sink?.audio?.muted ?? false
    readonly property real volume: sink?.audio?.volume ?? 0

    PopupTitle {
        glyph: pop.muted ? "󰖁" : pop.volume < 0.01 ? "󰕿" : pop.volume < 0.5 ? "󰖀" : "󰕾"
        text: "Sound"; sub: pop.name(pop.sink)
        PopupButton { label: pop.muted ? "Unmute" : "Mute"; on: pop.muted; onClicked: if (pop.sink?.audio) pop.sink.audio.muted = !pop.muted }
    }
    PopupSlider {
        glyph: pop.muted ? "󰖁" : "󰕾"; muted: pop.muted; target: pop.volume
        onMoved: if (pop.sink?.audio) pop.sink.audio.volume = value
        onToggleMute: if (pop.sink?.audio) pop.sink.audio.muted = !pop.muted
    }
    PopupSlider {
        readonly property bool m: pop.source?.audio?.muted ?? false
        glyph: m ? "󰍭" : "󰍬"; muted: m; target: pop.source?.audio?.volume ?? 0
        onMoved: if (pop.source?.audio) pop.source.audio.volume = value
        onToggleMute: if (pop.source?.audio) pop.source.audio.muted = !m
    }

    PopupSection { text: "Output" }
    Column {
        width: parent.width; spacing: 1
        Repeater {
            model: pop.sinks
            PopupRow { required property var modelData; glyph: modelData === pop.sink ? "󰄬" : "󰓃"; label: pop.name(modelData); active: modelData === pop.sink; onClicked: { Pipewire.preferredDefaultAudioSink = modelData; Qt.callLater(() => Workbench.refresh("audio")) } }
        }
    }

    PopupSection { text: pop.qualitySummary !== "" ? ("Sample rate  ·  " + pop.qualitySummary) : "Sample rate" }
    Flow {
        width: parent.width; spacing: 4
        Repeater {
            model: [0].concat(pop.supportedRates)
            PopupButton {
                required property int modelData
                label: pop.rateLabel(modelData)
                on: pop.forcedRate === modelData
                padding: 9; implicitHeight: 24; radius: 12
                onClicked: Workbench.act({ op: "audio-rate", value: modelData }, true)
            }
        }
    }

    PopupSection { text: "Bit depth"; visible: !pop.isBluetooth && pop.supportedFormats.length > 1 }
    Flow {
        visible: !pop.isBluetooth && pop.supportedFormats.length > 1
        width: parent.width; spacing: 4
        Repeater {
            model: [""].concat(pop.supportedFormats)
            PopupButton {
                required property string modelData
                label: pop.formatLabel(modelData)
                on: pop.configuredFormat === modelData
                padding: 10; implicitHeight: 24; radius: 12
                onClicked: Workbench.act({ op: "audio-format", nodeId: pop.audioInfo.nodeId || 0, value: modelData }, true)
            }
        }
    }

    PopupSection { text: "Bluetooth codec"; visible: pop.isBluetooth && pop.btProfiles.length > 1 }
    Flow {
        visible: pop.isBluetooth && pop.btProfiles.length > 1
        width: parent.width; spacing: 4
        Repeater {
            model: pop.btProfiles
            PopupButton {
                required property var modelData
                label: modelData.label
                on: pop.btProfile === modelData.name
                padding: 10; implicitHeight: 24; radius: 12
                onClicked: Workbench.act({ op: "audio-profile", card: pop.audioInfo.btCard, profile: modelData.name }, true)
            }
        }
    }

    PopupSection { text: "LDAC bitrate"; visible: pop.isLdac }
    Flow {
        visible: pop.isLdac
        width: parent.width; spacing: 4
        Repeater {
            model: [
                { id: "auto", label: "Auto" },
                { id: "mq", label: "330 kbps" },
                { id: "sq", label: "660 kbps" },
                { id: "hq", label: "990 kbps" }
            ]
            PopupButton {
                required property var modelData
                label: modelData.label
                on: pop.ldacQuality === modelData.id
                padding: 9; implicitHeight: 24; radius: 12
                onClicked: Workbench.act({ op: "audio-ldac", value: modelData.id }, true)
            }
        }
    }
    PopupSection { text: "Input"; visible: pop.sources.length > 1 }
    Column {
        visible: pop.sources.length > 1
        width: parent.width; spacing: 1
        Repeater {
            model: pop.sources
            PopupRow { required property var modelData; glyph: modelData === pop.source ? "󰄬" : "󰍬"; label: pop.name(modelData); active: modelData === pop.source; onClicked: Pipewire.preferredDefaultAudioSource = modelData }
        }
    }

    PopupSection { text: "Applications"; visible: pop.streams.length > 0 }
    Repeater {
        model: pop.streams
        Column {
            required property var modelData
            width: parent.width; spacing: 0
            Text { width: parent.width; elide: Text.ElideRight; text: pop.appName(modelData); color: Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.smallSize - 2 }
            PopupSlider {
                readonly property bool m: modelData.audio?.muted ?? false
                glyph: m ? "󰖁" : "󰕾"; muted: m; target: modelData.audio?.volume ?? 0
                onMoved: if (modelData.audio) modelData.audio.volume = value
                onToggleMute: if (modelData.audio) modelData.audio.muted = !m
            }
        }
    }

    Row {
        spacing: 6; topPadding: 4
        PopupButton { label: "󰕾  Audio settings"; onClicked: Launcher.openSidebar("audio") }
        PopupButton { label: "Mixer"; onClicked: { Launcher.menu = ""; Apps.spawn(["pavucontrol"]) } }
    }
}
