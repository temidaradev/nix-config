pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire

// AirPods over Apple's AAP channel (see pkgs/airpods).
//
// Some things an iPhone/Mac does host-side are done here instead:
//  * pause media when an AirPod comes out, resume when it goes back in
//  * lower the volume while you talk (Conversation Awareness only *reports* speech)
//  * warn once when a bud runs low
Singleton {
    id: root

    readonly property var empty: ({ connected: false, name: "", address: "", model: "", modelName: "", info: null, left: null, right: null, case: null, leftEar: null, rightEar: null, anc: null, strength: null, conversation: null, adaptiveVolume: null, offOption: null, oneBud: null, swipe: null, earDetect: null, caseTone: null, sleepDetect: null, chime: null, cycle: null, headTracking: false, headPose: null, spatial: "off", spatialAvailable: false, eq: null, speaking: false, mic: null, pressSpeed: null, holdDuration: null, swipeSpeed: null, callControl: null, nearby: null, pairedAddress: "", pairedName: "", controls: ({}) })
    property var state: empty

    readonly property bool connected: state.connected
    readonly property var nearby: state.nearby ?? null
    readonly property var btDevice: {
        const devs = Bluetooth.devices.values
        for (let i = 0; i < devs.length; i++) {
            const d = devs[i]
            if (!d || !d.paired) continue
            const nm = (d.name || d.deviceName || "").toLowerCase()
            if (nm.includes("airpods") || (state.pairedAddress && d.address === state.pairedAddress)) return d
        }
        return null
    }
    readonly property string displayName: {
        const raw = state.name || state.pairedName || btDevice?.name || btDevice?.deviceName || nearby?.modelName || "AirPods"
        return raw.replace(/\s*-\s*Find My$/i, "").trim() || "AirPods"
    }
    readonly property string modelName: state.modelName || nearby?.modelName || state.info?.model || (state.model ? "0x" + state.model : "AirPods 5")
    // the lower bud is what runs out first
    readonly property int level: {
        const pods = [state.left, state.right].filter(p => p)
        return pods.length ? Math.min(...pods.map(p => p.level)) : -1
    }
    readonly property bool charging: [state.left, state.right].some(p => p?.charging)

    function ancLabel(mode) {
        return ({ off: "Off", nc: "Noise Cancellation", transparency: "Transparency", adaptive: "Adaptive" })[mode] || "—"
    }
    function ancShort(mode) {
        return ({ off: "Off", nc: "Cancel", transparency: "Transparent", adaptive: "Adaptive" })[mode] || "—"
    }
    function ancGlyph(mode) {
        return ({ off: "󰋋", nc: "󰂯", transparency: "󰕾", adaptive: "󰓃" })[mode] || "󱡏"
    }
    function cycleAnc() {
        const order = state.offOption === false ? ["nc", "transparency", "adaptive"] : ["off", "nc", "transparency", "adaptive"]
        const idx = order.indexOf(state.anc)
        setAnc(order[(idx + 1) % order.length])
    }

    // ── host-side preferences, kept in ~/.local/state/quickshell/airpods.json
    readonly property string stateDir: Quickshell.env("HOME") + "/.local/state/quickshell"
    // "one" pause when either comes out, "both" only when both are out, "off"
    property string autoPause: "one"
    property bool autoSwitch: true
    property bool duck: true
    property int duckTo: 20          // percent of the volume before you spoke
    function savePrefs() { prefs.setText(JSON.stringify({ autoPause: root.autoPause, autoSwitch: root.autoSwitch, duck: root.duck, duckTo: root.duckTo })) }
    function setAutoPause(v) { root.autoPause = v; savePrefs() }
    function setAutoSwitch(v) { root.autoSwitch = v; savePrefs() }
    function setDuck(v) { root.duck = v; savePrefs() }

    function send(line) { if (proc.running) proc.write(line + "\n") }
    function setAnc(mode) { send("anc " + mode) }
    function setStrength(v) { send("strength " + v) }
    function setChime(v) { send("chime " + v) }
    function setCycle(mask) { send("cycle " + mask) }
    function setFlag(name, on) { send(name + " " + (on ? "on" : "off")) }
    function setHeadTracking(on) { send("headtrack " + (on ? "on" : "off")) }
    function recenterHeadTracking() { send("headtrack recenter") }
    function setSpatial(mode) { send("spatial " + mode) }
    function setEq(on) { send("eq " + (on ? "on" : "off")) }
    function setEqBands(low, mid, high) { send(["eqbands", low, mid, high].join(" ")) }
    function resetEqFlat() { setEqBands(50, 50, 50) }
    function connect() {
        if (state.pairedAddress !== "") send("connect")
        else if (btDevice) { btDevice.trusted = true; btDevice.connect() }
        else send("connect")
    }
    function disconnect() {
        if (connected) send("disconnect")
        else if (btDevice) btDevice.disconnect()
    }
    function setNumber(name, v) { send(name + " " + v) }     // mic, pressspeed, holdduration, swipespeed
    function setCallControl(v) { send("callcontrol " + v) }
    function rename(name) { if (name.trim() !== "") send("rename " + name.trim()) }
    function refresh() { send("refresh") }

    // ── is audio actually going to the AirPods?
    readonly property PwNode sink: Pipewire.defaultAudioSink
    readonly property var audioSinks: Pipewire.nodes.values.filter(n => n.audio && !n.isStream && n.isSink)
    readonly property PwNode airpodsSink: {
        if (!connected || state.address === "") return null
        const tag = state.address.replace(/:/g, "_")
        return audioSinks.find(n => (n.name || "").includes(tag)) ?? null
    }
    PwObjectTracker { objects: [root.sink, root.airpodsSink].filter(x => x) }
    readonly property bool isOutput: connected && state.address !== ""
        && ((sink?.name ?? "").includes(state.address.replace(/:/g, "_"))
            || (sink?.name ?? "") === "airpods.spatial.in")
    property string previousSinkName: ""
    function useAsOutput() {
        if (!airpodsSink) return
        if (sink && sink !== airpodsSink) previousSinkName = sink.name || ""
        Pipewire.preferredDefaultAudioSink = airpodsSink
    }
    function restoreSpeakerOutput() {
        const fallback = audioSinks.find(n => n.name === previousSinkName && n !== airpodsSink)
            ?? audioSinks.find(n => (n.name || "") === "sgv2.voicing.j614")
            ?? audioSinks.find(n => n !== airpodsSink && !(n.name || "").startsWith("sgv2.speaker.") && !(n.name || "").startsWith("sgv2.hold.") && (n.name || "") !== "alsa_output.platform-sound.RawSpeakers")
        if (fallback) Pipewire.preferredDefaultAudioSink = fallback
    }

    // ── pause / resume & auto-route on ear detection
    readonly property bool leftIn: state.leftEar === "ear"
    readonly property bool rightIn: state.rightEar === "ear"
    readonly property bool anyInEar: leftIn || rightIn
    readonly property bool bothInCase: state.leftEar === "case" && state.rightEar === "case"
    readonly property bool earKnown: state.leftEar !== null || state.rightEar !== null
    readonly property bool wantPaused: autoPause === "one" ? !(leftIn && rightIn) : !(leftIn || rightIn)
    property var pausedByUs: []
    onAnyInEarChanged: {
        if (connected && autoSwitch && anyInEar && airpodsSink && !isOutput) useAsOutput()
    }
    onAirpodsSinkChanged: {
        if (connected && autoSwitch && airpodsSink && (!earKnown || anyInEar) && !isOutput) useAsOutput()
    }
    onBothInCaseChanged: {
        if (connected && autoSwitch && bothInCase && isOutput) restoreSpeakerOutput()
    }
    onWantPausedChanged: {
        if (!connected || !earKnown || autoPause === "off") return
        if (wantPaused) {
            if (!isOutput) return
            const playing = Mpris.players.values.filter(p => p.isPlaying && p.canPause)
            for (const p of playing) p.pause()
            pausedByUs = playing
        } else {
            for (const p of pausedByUs) if (p && p.canPlay) p.play()
            pausedByUs = []
        }
    }
    onConnectedChanged: if (!connected) { pausedByUs = []; restoreVolume() }

    // ── duck while speaking
    property real volumeBefore: -1
    function restoreVolume() {
        if (volumeBefore >= 0 && sink?.audio) sink.audio.volume = volumeBefore
        volumeBefore = -1
    }
    readonly property bool speaking: state.speaking
    onSpeakingChanged: {
        if (speaking && duck && isOutput && sink?.audio && volumeBefore < 0) {
            volumeBefore = sink.audio.volume
            sink.audio.volume = volumeBefore * duckTo / 100
        } else if (!speaking) {
            restoreVolume()
        }
    }

    // ── Dynamic Island / Notch HUD triggers
    property string hudEvent: ""     // "connected" | "anc" | "case_open" | "low_battery"
    property int hudSeq: 0
    property bool _seenInitial: false
    property bool _wasConnected: false
    property string _lastAnc: ""
    property bool _wasLidOpen: false
    property real _lidSeen: 0            // last time an open case was heard
    property bool _pendingConnectHud: false
    function triggerHud(ev) { hudEvent = ev; hudSeq = hudSeq + 1 }

    // ── low battery warning, once per bud per discharge
    property var warned: ({})
    function checkBattery(side, pod) {
        if (!pod) return
        if (pod.charging || pod.level > 20) { if (warned[side]) { const w = Object.assign({}, warned); delete w[side]; warned = w } return }
        if (pod.level <= 15 && !warned[side]) {
            warned = Object.assign({}, warned, { [side]: true })
            triggerHud("low_battery")
            Quickshell.execDetached(["notify-send", "-a", "AirPods", "-i", "audio-headphones", "AirPods battery low",
                (side === "left" ? "Left" : "Right") + " AirPod is at " + pod.level + "%"])
        }
    }
    onStateChanged: {
        checkBattery("left", state.left)
        checkBattery("right", state.right)
        const nowConn = !!state.connected
        const nowAnc = state.anc ?? ""
        // Pods in use elsewhere broadcast too, with a meaningless lid bit and no
        // case battery. Broadcasts also drop out for a while and come back, so an
        // opened case only counts after a minute without one.
        const lidHeard = !!(state.nearby && state.nearby.lidOpen && state.nearby.case)
        const nowLid = lidHeard && Date.now() - _lidSeen > 60000 && !(Buds.connected || Sony.connected)
        if (lidHeard) _lidSeen = Date.now()
        if (!_seenInitial) {
            _seenInitial = true
            _wasConnected = nowConn
            _lastAnc = nowAnc
            _wasLidOpen = nowLid
            return
        }
        if (nowConn && !_wasConnected) {
            _pendingConnectHud = true
            if (state.left || state.right) { _pendingConnectHud = false; triggerHud("connected") }
        } else if (nowConn && _pendingConnectHud && (state.left || state.right)) {
            _pendingConnectHud = false
            triggerHud("connected")
        } else if (nowConn && nowAnc !== "" && _lastAnc !== "" && nowAnc !== _lastAnc) {
            triggerHud("anc")
        } else if (nowLid && !_wasLidOpen) {
            triggerHud(nowConn ? "connected" : "case_open")
        }
        if (!nowConn) _pendingConnectHud = false
        _wasConnected = nowConn
        _lastAnc = nowAnc
        _wasLidOpen = nowLid
    }

    Process { command: ["mkdir", "-p", root.stateDir]; running: true }
    FileView {
        id: prefs
        path: root.stateDir + "/airpods.json"
        printErrors: false
        onLoaded: {
            try {
                const p = JSON.parse(text())
                if (typeof p.autoPause === "string") root.autoPause = p.autoPause
                if (typeof p.autoSwitch === "boolean") root.autoSwitch = p.autoSwitch
                if (typeof p.duck === "boolean") root.duck = p.duck
                if (typeof p.duckTo === "number") root.duckTo = p.duckTo
            } catch (e) {}
        }
    }

    Process {
        id: proc
        running: true
        command: ["airpods"]
        stdinEnabled: true
        stdout: SplitParser {
            onRead: data => {
                try { root.state = JSON.parse(data) } catch (e) { console.log("airpods:", e, data) }
            }
        }
        onExited: { root.state = root.empty; restart.start() }
    }
    Timer { id: restart; interval: 5000; onTriggered: proc.running = true }
}
