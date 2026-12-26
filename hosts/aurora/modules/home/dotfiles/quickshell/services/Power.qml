pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower

// power-profiles-daemon; also the NixOS maintenance actions (run in a terminal).
Singleton {
    id: root
    property string profile: ""
    property bool watt: false          // watt daemon active: AC = max performance, battery = power save
    // Power saver: the shell drops every effect and polls as little as it can.
    // Balanced and performance get animations and the audio visualizer.
    readonly property bool eco: profile !== "" ? profile === "power-saver" : Battery.saving
    // Background work also slows down on battery in the other two profiles.
    readonly property bool frugal: eco || Battery.saving
    // hyprland.lua makes the same choice when it loads
    onEcoChanged: if (Niri.hyprland) Niri.hyprEval(`hl.config({ animations = { enabled = ${!eco} } })`)
    readonly property var profiles: ["power-saver", "balanced", "performance"]
    readonly property string flake: Quickshell.env("HOME") + "/dotfiles"

    Process { id: get; command: ["powerprofilesctl", "get"]; stdout: StdioCollector { onStreamFinished: root.profile = text.trim() } }
    Process { id: wattCheck; command: ["systemctl", "is-active", "watt"]; stdout: StdioCollector { onStreamFinished: root.watt = text.trim() === "active" } }

    // Stay in sync when aurora-power-modes switches profile automatically on AC/battery changes.
    FileView {
        id: modesStatus
        path: "/run/aurora-power-modes/status.json"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const s = JSON.parse(text())
                if (typeof s.profile === "string" && s.profile !== "") root.profile = s.profile
            } catch (e) {}
            acRefreshDelay.restart()
        }
    }
    Timer {
        id: acRefreshDelay
        interval: 400
        onTriggered: root.refresh()
    }
    Connections {
        target: UPower
        function onOnBatteryChanged() { acRefreshDelay.restart() }
    }
    Connections {
        target: PowerProfiles
        function onProfileChanged() { acRefreshDelay.restart() }
    }
    property string aspm: ""
    property string aspmPinned: ""
    readonly property var aspmModes: ["auto", "performance", "default", "powersave", "powersupersave"]
    function aspmLabel(m) { return m === "default" ? "balanced" : m }
    readonly property string aspmMode: aspmPinned || "auto"

    Process {
        id: aspmGet
        command: ["sh", "-c", "cat /sys/module/pcie_aspm/parameters/policy; cat /var/lib/power-tune/aspm 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.split("\n")
                root.aspm = (lines[0].match(/\[(\w+)\]/) || ["", ""])[1]
                root.aspmPinned = root.aspmModes.includes((lines[1] || "").trim()) ? lines[1].trim() : ""
            }
        }
    }
    Process { id: aspmSet; onExited: aspmGet.running = true }
    function setAspm(mode) {
        aspmPinned = mode === "auto" ? "" : mode
        aspmSet.command = ["sudo", "-n", "/run/current-system/sw/bin/power-tune", "aspm", mode]
        aspmSet.running = true
    }

    function refresh() { get.running = true; wattCheck.running = true; aspmGet.running = true }
    function set(p) { Quickshell.execDetached(["powerprofilesctl", "set", p]); profile = p }
    Component.onCompleted: refresh()

    function term(title, cmd) {
        Apps.spawn(["ghostty", "--title=" + title, "-e", "sh", "-c", cmd + "; echo; echo '--- done, press enter ---'; read _"])
    }
    function rebuild() { term("nixos rebuild", "cd " + flake + " && nh os switch . && systemctl --user restart quickshell-niri") }
    function update() { term("flake update", "cd " + flake + " && nix flake update && git diff --stat") }
    function clean() { term("nix clean", "nh clean all --keep 3") }
}
