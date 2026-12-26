pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.services

Singleton {
    id: root
    readonly property var s: Settings.s.idle
    // Power saver uses the battery timeouts even when plugged in, except sleep:
    // a Mac on the charger may be busy with something long-running.
    readonly property var cur: Battery.saving ? s.battery : Power.eco ? Object.assign({}, s.battery, { suspend: s.ac.suspend }) : s.ac
    property bool inhibit: false
    property bool screensOff: false
    property bool dimmed: false
    readonly property bool away: awayMon.isIdle
    readonly property int awaySec: 120

    function fmt(sec) { return sec <= 0 ? "never" : sec < 60 ? sec + " s" : Math.round(sec / 60) + " min" }

    function dim() {
        if (dimmed || !Brightness.present) return
        dimmed = true
        Quickshell.execDetached(["sh", "-c", "brightnessctl -q -c backlight -s && brightnessctl -q -c backlight set \"$(brightnessctl -c backlight -m | awk -F, '{v=int($4*0.3); print (v<1?1:v)\"%\"}')\"; brightnessctl -q -d apple::kbd_backlight -s && brightnessctl -q -d apple::kbd_backlight set 0 2>/dev/null || true"])
    }
    function undim() {
        if (!dimmed) return
        dimmed = false
        restore.running = true
    }
    Process { id: restore; command: ["sh", "-c", "brightnessctl -q -c backlight -r; brightnessctl -q -d apple::kbd_backlight -r 2>/dev/null || true"]; onExited: { Brightness.refresh(); KbdLight.refresh() } }
    function powerOff() {
        screensOff = true
        Niri.powerOffMonitors()
    }
    function powerOn() {
        screensOff = false
        Niri.powerOnMonitors()
        if (Lock.locked) Lock.woke()
    }

    component Monitor: IdleMonitor {
        property real sec: 0
        property bool when: true
        enabled: sec > 0 && when
        timeout: Math.max(1, sec)
        respectInhibitors: true
    }

    Monitor { id: awayMon; sec: root.awaySec }
    Monitor {
        sec: root.cur.dim; when: !root.inhibit && Brightness.present
        onIsIdleChanged: isIdle ? root.dim() : root.undim()
    }
    Monitor {
        sec: root.cur.lock; when: !root.inhibit && !Lock.locked
        onIsIdleChanged: if (isIdle) Lock.lock()
    }
    Monitor {
        sec: root.cur.screenOff; when: !root.inhibit
        onIsIdleChanged: isIdle ? root.powerOff() : root.powerOn()
    }
    Monitor {
        sec: root.s.lockedScreenOff; when: Lock.locked
        onIsIdleChanged: isIdle ? root.powerOff() : root.powerOn()
    }
    Monitor {
        sec: root.cur.suspend; when: !root.inhibit
        onIsIdleChanged: if (isIdle) { Lock.lock(); Quickshell.execDetached(["systemctl", "suspend"]) }
    }
    Connections {
        target: Lock
        function onLockedChanged() { if (!Lock.locked) root.undim() }
    }

    Process {
        running: true
        command: ["swayidle", "-w", "before-sleep", "echo lock; sleep 0.5", "after-resume", "echo resume", "lock", "echo lock"]
        stdout: SplitParser {
            onRead: line => {
                const s = line.trim()
                if (s === "lock") Lock.lock()
                else if (s === "resume") { root.powerOn(); root.undim(); Lock.woke() }
            }
        }
    }

    IpcHandler {
        target: "idle"
        function toggleInhibit(): void { root.inhibit = !root.inhibit }
        function inhibit(on: bool): void { root.inhibit = on }
    }
}
