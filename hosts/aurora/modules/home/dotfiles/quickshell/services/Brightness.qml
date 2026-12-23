pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Screen backlight. `present` is false without one. The panel is linear, so
// levels are squared: equal steps look equal, like the macOS brightness keys.
Singleton {
    id: root
    readonly property bool present: dev.present
    readonly property real level: dev.level          // 0..1, perceptual
    property bool autoAvailable: false
    property bool auto: false
    signal osd()

    BacklightDevice { id: dev; select: ["-c", "backlight"]; gamma: 2; floorFraction: 0.01 }

    Process {
        id: readAuto
        command: ["sh", "-c", "if systemctl --user cat aurora-display-light.service >/dev/null 2>&1 || [ -L ~/.config/systemd/user/aurora-display-light.service ]; then echo avail=1; systemctl --user is-active -q aurora-display-light.service && echo active=1 || echo active=0; fi"]
        stdout: StdioCollector {
            onStreamFinished: {
                for (const l of text.trim().split("\n")) {
                    if (l === "avail=1") root.autoAvailable = true
                    else if (l === "active=1") root.auto = true
                    else if (l === "active=0") root.auto = false
                }
            }
        }
    }
    Process {
        id: setAutoProc
        command: []
        onExited: readAuto.running = true
    }
    function refresh() { dev.refresh(); if (!readAuto.running) readAuto.running = true }
    Component.onCompleted: readAuto.running = true

    function setAuto(on) {
        if (!autoAvailable || setAutoProc.running) return
        auto = on
        setAutoProc.command = on
            ? ["sh", "-c", "systemctl --user unmask aurora-display-light.service >/dev/null 2>&1 || true; systemctl --user start aurora-display-light.service"]
            : ["sh", "-c", "systemctl --user mask --now aurora-display-light.service"]
        setAutoProc.running = true
    }

    function set(v) { dev.set(v) }
    function step(up) { dev.step(up ? 1 / 16 : -1 / 16); osd() }

    IpcHandler {
        target: "brightness"
        function osd(): void { dev.refresh(); root.osd() }
        function up(): void { root.step(true) }
        function down(): void { root.step(false) }
        function refresh(): void { root.refresh() }
    }
}
