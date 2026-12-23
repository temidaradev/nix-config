pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.services

// Apple Force Touch trackpad click feel via hid_magicmouse module parameters.
// Reads sysfs directly and applies changes passwordlessly through aurora-trackpad.
Singleton {
    id: root
    property bool present: false
    property string level: "medium"
    property int strength: 0
    property int draftStrength: 0
    property bool busy: false
    property string error: ""
    property bool restored: false

    readonly property string levelLabel: level === "light" ? "Light" : (level === "firm" ? "Firm" : "Medium")
    readonly property string status: busy ? "Applying…" : (error !== "" ? error : (strength > 0 ? levelLabel + " · " + strength : levelLabel))

    function reload() {
        levelFile.reload()
        strengthFile.reload()
    }

    function apply(newLevel, newStrength, persist) {
        if (!present || busy) return
        if (newLevel !== "light" && newLevel !== "medium" && newLevel !== "firm") newLevel = "medium"
        newStrength = Math.max(0, Math.min(255, Math.round(newStrength)))
        draftStrength = newStrength
        error = ""
        busy = true
        busyGuard.restart()
        setter.persistAfter = persist !== false
        setter.targetLevel = newLevel
        setter.targetStrength = newStrength
        setter.command = ["aurora-trackpad", "set", newLevel, String(newStrength)]
        setter.running = true
    }

    function setPreset(newLevel) {
        apply(newLevel, 0, true)
    }

    function setStrength(newStrength) {
        apply(level, newStrength, true)
    }

    FileView {
        id: levelFile
        path: "/sys/module/hid_magicmouse/parameters/haptic_click_level"
        printErrors: false
        onLoaded: {
            const v = text().trim()
            if (v === "light" || v === "medium" || v === "firm") {
                root.level = v
                root.present = true
            }
        }
    }

    FileView {
        id: strengthFile
        path: "/sys/module/hid_magicmouse/parameters/haptic_strength"
        printErrors: false
        onLoaded: {
            const v = parseInt(text().trim())
            if (!isNaN(v)) {
                root.strength = Math.max(0, Math.min(255, v))
                root.draftStrength = root.strength
                root.present = true
            }
        }
    }

    // Restore saved preference once at shell startup (persists across reboots).
    Process {
        id: restoreProc
        running: true
        command: ["sh", "-c", `
            f="\${XDG_STATE_HOME:-\$HOME/.local/state}/quickshell/trackpad.json"
            [ -r /sys/module/hid_magicmouse/parameters/haptic_click_level ] || exit 0
            cur_l=$(cat /sys/module/hid_magicmouse/parameters/haptic_click_level 2>/dev/null)
            cur_s=$(cat /sys/module/hid_magicmouse/parameters/haptic_strength 2>/dev/null)
            echo "present=1"
            echo "level=$cur_l"
            echo "strength=$cur_s"
            [ -r "$f" ] && echo "saved=$(cat "$f" 2>/dev/null)"
        `]
        stdout: StdioCollector {
            onStreamFinished: {
                let saved = null
                for (const line of text.trim().split("\n")) {
                    const i = line.indexOf("=")
                    if (i <= 0) continue
                    const k = line.slice(0, i), v = line.slice(i + 1)
                    if (k === "present") root.present = true
                    else if (k === "level" && (v === "light" || v === "medium" || v === "firm")) root.level = v
                    else if (k === "strength") {
                        const n = parseInt(v)
                        if (!isNaN(n)) { root.strength = n; root.draftStrength = n }
                    } else if (k === "saved") {
                        try { saved = JSON.parse(v) } catch (e) {}
                    }
                }
                if (root.present && !root.restored && saved) {
                    root.restored = true
                    const sl = (saved.level === "light" || saved.level === "medium" || saved.level === "firm") ? saved.level : root.level
                    const ss = typeof saved.strength === "number" ? Math.max(0, Math.min(255, Math.round(saved.strength))) : 0
                    if (sl !== root.level || ss !== root.strength) {
                        root.apply(sl, ss, false)
                    }
                } else {
                    root.restored = true
                }
            }
        }
    }

    Process {
        id: saver
        command: []
    }

    function saveState(lvl, str) {
        const payload = JSON.stringify({ level: lvl, strength: str })
        saver.command = ["sh", "-c", 'd="${XDG_STATE_HOME:-$HOME/.local/state}/quickshell"; mkdir -p "$d"; printf "%s\n" "$1" > "$d/trackpad.json.tmp" && mv -f "$d/trackpad.json.tmp" "$d/trackpad.json"', "sh", payload]
        saver.running = true
    }

    Process {
        id: setter
        property bool persistAfter: true
        property string targetLevel: "medium"
        property int targetStrength: 0
        command: []
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const r = JSON.parse(text)
                    if (r.error) root.error = r.error
                    if (r.level === "light" || r.level === "medium" || r.level === "firm") root.level = r.level
                    if (typeof r.strength === "number") {
                        root.strength = r.strength
                        root.draftStrength = r.strength
                    }
                    if (!r.error && setter.persistAfter) {
                        root.saveState(root.level, root.strength)
                    }
                } catch (e) {}
                busyGuard.stop()
                if (root.busy) { root.busy = false; root.reload() }
            }
        }
        onExited: {
            busyGuard.stop()
            if (root.busy) { root.busy = false; root.reload() }
        }
    }

    Timer {
        id: busyGuard
        interval: 10000
        repeat: false
        onTriggered: {
            if (root.busy) {
                root.busy = false
                root.error = "Timed out"
                root.reload()
            }
        }
    }
}
