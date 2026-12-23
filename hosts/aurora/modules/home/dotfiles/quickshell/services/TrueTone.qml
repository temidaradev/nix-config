pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Hardware True Tone white-point adaptation (VD6286 color ALS -> Hyprland CTM).
// Persists enabled state in ~/.local/state/quickshell/truetone.json and starts/stops
// aurora-truetone.service cleanly so disabled mode holds zero CPU/RAM/Wayland lock.
Singleton {
    id: root
    property bool available: false
    property bool enabled: false
    property int appliedTemp: 6500
    property int ambientTemp: 0
    property string pausedReason: ""

    readonly property string statePath: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/quickshell/truetone.json"
    readonly property string statusPath: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/aurora-truetone-status.json"

    FileView {
        id: stateFile
        path: root.statePath
        printErrors: false
        onLoaded: {
            try {
                const j = JSON.parse(text())
                if (typeof j.enabled === "boolean") root.enabled = j.enabled
            } catch (e) {}
        }
    }

    FileView {
        id: statusFile
        path: root.statusPath
        printErrors: false
        onLoaded: {
            try {
                const j = JSON.parse(text())
                if (typeof j.applied_k === "number") root.appliedTemp = Math.round(j.applied_k)
                if (typeof j.ambient_k === "number") root.ambientTemp = Math.round(j.ambient_k)
                root.pausedReason = typeof j.paused_reason === "string" ? j.paused_reason : ""
            } catch (e) {}
        }
    }

    Process {
        id: probe
        command: ["sh", "-c", `
            has_als=0
            for f in /sys/bus/iio/devices/iio:device*/in_colortemp_input; do
                [ -r "$f" ] && { has_als=1; break; }
            done
            if [ "$has_als" = 1 ] && (systemctl --user cat aurora-truetone.service >/dev/null 2>&1 || command -v aurora-truetone >/dev/null 2>&1); then
                echo avail=1
                systemctl --user is-active -q aurora-truetone.service && echo active=1 || echo active=0
            else
                echo avail=0
            fi
        `]
        stdout: StdioCollector {
            onStreamFinished: {
                for (const l of text.trim().split("\n")) {
                    if (l === "avail=1") root.available = true
                    else if (l === "avail=0") root.available = false
                    else if (l === "active=1") root.enabled = true
                }
                if (root.enabled) statusFile.reload()
                else { root.appliedTemp = 6500; root.pausedReason = "" }
            }
        }
    }

    Process {
        id: toggleProc
        command: []
        onExited: {
            stateFile.reload()
            if (!probe.running) probe.running = true
        }
    }

    function refresh() {
        stateFile.reload()
        if (enabled) statusFile.reload()
        if (!probe.running) probe.running = true
    }

    Component.onCompleted: refresh()

    function setEnabled(on) {
        if (!available || toggleProc.running) return
        enabled = on
        if (!on) { appliedTemp = 6500; pausedReason = "" }
        const val = on ? "true" : "false"
        const action = on ? "start" : "stop"
        toggleProc.command = [
            "sh", "-c",
            'd="${XDG_STATE_HOME:-$HOME/.local/state}/quickshell"; mkdir -p "$d"; printf "{\\"enabled\\":%s}\\n" "$1" > "$d/truetone.json.tmp" && mv -f "$d/truetone.json.tmp" "$d/truetone.json"; systemctl --user "$2" aurora-truetone.service >/dev/null 2>&1 || true',
            "sh", val, action
        ]
        toggleProc.running = true
    }

    function toggle() {
        setEnabled(!enabled)
    }

    IpcHandler {
        target: "truetone"
        function toggle(): void { root.toggle() }
        function refresh(): void { root.refresh() }
    }
}
