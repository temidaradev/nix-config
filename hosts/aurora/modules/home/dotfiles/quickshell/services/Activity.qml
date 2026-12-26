pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.services

// Live activities: what the closed notch shows beside the camera. Highest
// priority first. Purely event driven; a countdown only ticks every second
// during its last minute.
Singleton {
    id: root
    readonly property var current: {
        if (Capture.recording) return { id: "rec", glyph: "󰑊", text: Media.fmtTime(Capture.recSeconds), tint: Theme.red, hint: "Stop recording" }
        if (Capture.remaining > 0) return { id: "rec", glyph: "󰑊", text: String(Capture.remaining), tint: Theme.yellow }
        if (flash) return flash
        if (timerUntil > 0) return { id: "timer", glyph: "󰔛", text: left(timerUntil - now), tint: Theme.yellow, hint: "Cancel timer" }
        if (Workbench.focusUntil > 0) return { id: "focus", glyph: "󰽥", text: left(Workbench.focusUntil - Workbench.now), tint: "#bf7af0" }
        if (Workbench.sleepUntil > 0) return { id: "sleep", glyph: "󰒲", text: left(Workbench.sleepUntil - Workbench.now), tint: Theme.cyan }
        return null
    }
    function left(ms) { return ms > 60000 ? Math.ceil(ms / 60000) + "m" : Math.max(0, Math.ceil(ms / 1000)) + "s" }
    function activate() {
        if (!current) return false
        if (current.id === "rec") Capture.toggleRecord()
        else if (current.id === "timer") setTimer(0)
        else return false
        return true
    }

    // ---- short notices ----
    property var flash: null
    function show(glyph, text, tint) { flash = { id: "flash", glyph, text, tint }; flashEnd.restart() }
    Timer { id: flashEnd; interval: 3500; onTriggered: root.flash = null }
    property bool ready: false
    Timer { interval: 5000; running: true; onTriggered: root.ready = true }
    Connections {
        target: Battery
        function onAcPluggedChanged() {
            if (!root.ready) return
            if (Battery.acPlugged) root.show("󱐋", Battery.pct + "%", "#34c759")
            else root.show(Battery.glyph, Battery.pct + "%", Battery.low ? Theme.red : Theme.fg)
        }
        function onLowChanged() { if (root.ready && Battery.low) root.show("󰂃", Battery.pct + "%", Theme.red) }
    }

    // ---- countdown timer: `/timer 10` in the launcher ----
    property real timerUntil: 0
    property real now: Date.now()
    function setTimer(minutes) { now = Date.now(); timerUntil = minutes > 0 ? now + minutes * 60000 : 0 }
    Timer {
        readonly property real rest: root.timerUntil - root.now
        running: root.timerUntil > 0; repeat: true
        interval: rest > 60000 ? Math.max(250, rest % 60000 || 60000) : 1000
        onTriggered: {
            root.now = Date.now()
            if (root.now < root.timerUntil) return
            root.timerUntil = 0
            root.show("󰔛", "Done", Theme.yellow)
            Quickshell.execDetached(["notify-send", "-u", "critical", "-a", "Timer", "Timer finished"])
        }
    }
    IpcHandler { target: "timer"; function start(minutes: real): void { root.setTimer(minutes) } function stop(): void { root.setTimer(0) } }
}
