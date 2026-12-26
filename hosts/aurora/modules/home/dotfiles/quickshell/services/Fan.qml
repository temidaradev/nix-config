pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.services

// SMC fan control through the privileged aurora-fans helper. Reads the hwmon
// fan inputs directly and only calls the helper for changes (pkexec prompts
// once, then its daemon renews the lease until Auto).
Singleton {
    id: root
    property bool present: false
    property bool writable: false
    property bool manualActive: false
    property int fan1Rpm: 0
    property int fan2Rpm: 0
    property int fan1Target: 0
    property int fan2Target: 0
    property int minRpm: 2317
    property int maxRpm: 7826
    property var paths: ({})
    property bool busy: false
    property string error: ""
    property int draft: 5200

    readonly property int rpm: Math.max(fan1Rpm, fan2Rpm)
    readonly property bool manual: writable && manualActive && (fan1Target > 0 || fan2Target > 0)
    readonly property int activeRpm: Math.max(fan1Target, fan2Target)
    readonly property string status: busy ? "Applying…" : (!writable ? "Automatic" : (manual ? "Fixed " + activeRpm + " RPM" : "Automatic"))
    readonly property string rpmText: rpm + " / " + Math.max(fan1Rpm, fan2Rpm) + " RPM"

    function reload() {
        if (!present) return
        fan1In.reload(); fan2In.reload(); fan1TargetF.reload(); fan2TargetF.reload()
    }
    function refresh() {
        if (!writable) { error = ""; manualActive = false; reload(); return }
        read.running = true
    }
    function set(rpm) {
        if (!present || !writable || busy) return
        if (rpm > 0 && rpm < maxRpm) rpm = Math.round(rpm / 100) * 100
        if (rpm > 0) rpm = Math.max(minRpm, Math.min(maxRpm, rpm))
        if (rpm > 0) draft = rpm
        error = ""
        busy = true
        busyGuard.restart()
        setter.command = ["aurora-fans", rpm + "," + rpm]
        setter.running = true
    }
    function auto() { set(0) }

    Process {
        id: read
        command: ["aurora-fans", "read"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const r = JSON.parse(text)
                    root.error = r.error ? r.error : ""
                    root.manualActive = Array.isArray(r.active) && r.active.some(v => v > 0)
                    if (Array.isArray(r.fans) && r.fans.length >= 2) {
                        root.minRpm = r.fans[0].low
                        root.maxRpm = r.fans[0].high
                        root.fan1Rpm = r.fans[0].rpm
                        root.fan2Rpm = r.fans[1].rpm
                        root.fan1Target = r.fans[0].target
                        root.fan2Target = r.fans[1].target
                        root.draft = Math.max(root.minRpm, Math.min(root.maxRpm, root.draft))
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: discover
        running: true
        command: ["sh", "-c", `
            d=""
            for h in /sys/class/hwmon/hwmon*; do
                [ "$(cat "$h/name" 2>/dev/null)" = macsmc_hwmon ] && { d="$h"; break; }
            done
            [ -n "$d" ] || exit 0
            [ -r "$d/fan1_input" ] || exit 0
            echo "present=1"
            mode=$(stat -c '%a' "$d/fan1_target" 2>/dev/null)
            case "$mode" in [2367]??) echo "writable=1" ;; *) echo "writable=0" ;; esac
            echo "min=$(cat "$d/fan1_min" 2>/dev/null)"
            echo "max=$(cat "$d/fan1_max" 2>/dev/null)"
            for i in 1 2; do
                [ -r "$d/fan\${i}_input" ] || continue
                echo "fan\${i}_in=$d/fan\${i}_input"
                echo "fan\${i}_target=$d/fan\${i}_target"
            done
        `]
        stdout: StdioCollector {
            onStreamFinished: {
                const p = {}
                for (const l of text.trim().split("\n")) {
                    const i = l.indexOf("=")
                    if (i > 0) p[l.slice(0, i)] = l.slice(i + 1)
                }
                if (p.present) {
                    root.paths = p
                    root.present = true
                    root.writable = p.writable === "1"
                    if (parseInt(p.min)) root.minRpm = parseInt(p.min)
                    if (parseInt(p.max)) root.maxRpm = parseInt(p.max)
                    root.reload()
                    root.refresh()
                }
            }
        }
    }

    component FanFile: FileView {
        printErrors: false
    }
    FanFile { id: fan1In; path: root.paths.fan1_in ?? ""; onLoaded: root.fan1Rpm = parseInt(text()) || 0 }
    FanFile { id: fan2In; path: root.paths.fan2_in ?? ""; onLoaded: root.fan2Rpm = parseInt(text()) || 0 }
    FanFile { id: fan1TargetF; path: root.paths.fan1_target ?? ""; onLoaded: root.fan1Target = parseInt(text()) || 0 }
    FanFile { id: fan2TargetF; path: root.paths.fan2_target ?? ""; onLoaded: root.fan2Target = parseInt(text()) || 0 }

    Process {
        id: setter
        command: []
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const r = JSON.parse(text)
                    root.error = r.error ? r.error : ""
                    if (Array.isArray(r.active) && r.active.length >= 2) {
                        root.fan1Target = r.active[0]
                        root.fan2Target = r.active[1]
                        root.manualActive = r.active.some(v => v > 0)
                    } else if (!r.error) {
                        root.manualActive = false
                    }
                } catch (e) {}
                busyGuard.stop()
                if (root.busy) { root.busy = false; root.reload(); root.refresh() }
            }
        }
        onExited: {
            busyGuard.stop()
            if (root.busy) { root.busy = false; root.reload(); root.refresh() }
        }
    }

    Timer {
        id: busyGuard
        interval: 15000
        repeat: false
        onTriggered: {
            if (root.busy) {
                root.busy = false
                root.error = "Timed out"
                root.reload()
            }
        }
    }

    // The helper daemon drops a manual target 30 s after its last client
    // request; a lightweight ping keeps the lease alive while manual.
    Process {
        id: pinger
        command: ["aurora-fans", "ping"]
        stdout: StdioCollector { onStreamFinished: {} }
    }
    Timer {
        interval: 12000
        repeat: true
        running: root.present && root.manual && !root.busy
        triggeredOnStart: true
        onTriggered: if (!pinger.running) pinger.running = true
    }

    // Hot with the fans standing still means the controller is stuck: say so.
    property int _hot: 0
    property real _warned: 0
    Connections {
        target: SysStats
        function onTempChanged() {
            if (!root.present || SysStats.temp < 95) { root._hot = 0; return }
            root.reload()
            if (++root._hot < 4 || root.rpm > 0 || Date.now() - root._warned < 600000) return
            root._warned = Date.now()
            Activity.show("󰈸", Math.round(SysStats.temp) + "°", "#ff453a")
            Quickshell.execDetached(["notify-send", "-u", "critical", "-a", "Cooling", "The fans are not running",
                "The CPU is at " + Math.round(SysStats.temp) + " °C. Stop heavy work, and shut down fully if they stay at 0 RPM."])
        }
    }

    readonly property bool uiWatched: Launcher.notchOpen || Launcher.controlOpen || Launcher.menu === "system" || (Launcher.sidebarOpen && Launcher.sidebarTab === "system")
    readonly property bool watched: uiWatched || root.manual

    Timer {
        interval: root.uiWatched ? 2000 : 12000
        repeat: true
        running: root.present && root.watched && !Idle.screensOff
        triggeredOnStart: true
        onTriggered: root.reload()
    }
}
