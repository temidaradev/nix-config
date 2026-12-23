pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Keyboard backlight (apple::kbd_backlight on this Mac).
Singleton {
    id: root
    readonly property bool present: dev.present
    readonly property real level: dev.level
    signal osd()

    BacklightDevice { id: dev; select: ["-d", "apple::kbd_backlight"] }

    function refresh() { dev.refresh() }
    function set(v) { dev.set(v) }
    function step(up) { dev.step(up ? 0.1 : -0.1); osd() }

    IpcHandler {
        target: "kbdlight"
        function osd(): void { root.refresh(); root.osd() }
        function up(): void { root.step(true) }
        function down(): void { root.step(false) }
        function refresh(): void { root.refresh() }
    }
}
