import QtQuick
import Quickshell
import Quickshell.Io

// One backlight. Reads sysfs in-process; writes go through brightnessctl (the
// node is root-owned), at most one at a time and always the newest value, so
// dragging a slider or holding a key can't pile up processes.
// `level` is perceptual: raw = floor + (max - floor) * level ^ gamma.
Scope {
    id: root
    property var select: []          // brightnessctl device selector
    property real gamma: 1
    property real floorFraction: 0   // lowest raw value `level` 0 maps to
    property string device: ""
    property string sysClass: ""
    property int max: 0
    property int raw: 0
    readonly property bool present: device !== "" && max > 0
    readonly property int floor: Math.ceil(max * floorFraction)
    readonly property real level: max > floor ? Math.pow(Math.max(0, Math.min(1, (raw - floor) / (max - floor))), 1 / gamma) : 0
    property int _pending: -1

    function set(v) {
        if (!present) return
        const next = Math.round(floor + (max - floor) * Math.pow(Math.max(0, Math.min(1, v)), gamma))
        raw = next
        if (writer.running) { _pending = next; return }
        _write(next)
    }
    // Re-read first: something else (auto brightness, idle dim) may have moved it.
    function step(delta) {
        if (!present) return
        if (!writer.running) { file.reload(); file.waitForJob(); raw = parseInt(file.text()) || 0 }
        const before = raw
        // snap to the step grid so up/down always land on the same values
        const n = Math.round(1 / Math.abs(delta))
        set((Math.round(level * n) + (delta > 0 ? 1 : -1)) / n)
        // coarse devices: never get stuck on the same raw value
        if (raw === before && raw + (delta > 0 ? 1 : -1) >= floor && raw < max) set(Math.pow((raw - floor + (delta > 0 ? 1 : -1)) / (max - floor), 1 / gamma))
    }
    function refresh() { if (present) file.reload(); else if (!probe.running) probe.running = true }

    function _write(v) {
        writer.command = ["brightnessctl", "-q", "-c", sysClass, "-d", device, "set", String(v)]
        writer.running = true
    }
    Process {
        id: writer
        onExited: if (root._pending >= 0) { const v = root._pending; root._pending = -1; root._write(v) }
    }
    Process {
        id: probe
        running: true
        command: ["brightnessctl", "-m"].concat(root.select)
        stdout: StdioCollector {
            onStreamFinished: {
                const p = text.split("\n")[0].split(",")
                if (p.length < 5) return
                root.max = parseInt(p[4]) || 0
                root.raw = parseInt(p[2]) || 0
                root.sysClass = p[1]
                root.device = p[0]
            }
        }
    }
    FileView {
        id: file
        path: root.present ? "/sys/class/" + root.sysClass + "/" + root.device + "/brightness" : ""
        printErrors: false
        onLoaded: if (!writer.running) root.raw = parseInt(text()) || 0
    }
}
