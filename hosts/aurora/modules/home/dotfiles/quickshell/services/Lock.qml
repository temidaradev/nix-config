pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Lock state; the surface lives in bar/LockScreen.qml. `qs ipc call lock lock`.
// There is deliberately no IPC to unlock: only PAM may do that.
Singleton {
    id: root
    property bool locked: false
    signal woke()                    // back from suspend: re-arm Touch ID
    function lock() { locked = true }
    IpcHandler {
        target: "lock"
        function lock(): void { root.lock() }
        function woke(): void { root.woke() }
    }
}
