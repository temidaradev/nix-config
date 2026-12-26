pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Files and emoji for the launcher. Nothing is indexed: fd runs once typing
// pauses, for at most a second, and the emoji list loads on first use.
Singleton {
    id: root
    property var files: []           // absolute paths
    property string query: ""
    function search(q) {
        query = q
        if (q.length < 2) { files = []; wait.stop(); return }
        wait.restart()
    }
    Timer {
        id: wait; interval: 220
        onTriggered: {
            if (fd.running) { fd.running = false; restart(); return }
            fd.q = root.query
            fd.command = ["timeout", "1", "fd", "--fixed-strings", "--ignore-case", "--max-results", "40", "--threads", "4", "--exclude", "node_modules", "--exclude", "target", "--", fd.q, Quickshell.env("HOME")]
            fd.running = true
        }
    }
    Process {
        id: fd
        property string q
        stdout: StdioCollector {
            onStreamFinished: {
                if (fd.q !== root.query) return
                const q = fd.q.toLowerCase(), name = p => p.replace(/\/$/, "").split("/").pop().toLowerCase()
                root.files = text.split("\n").filter(l => l !== "").sort((a, b) => (name(b).startsWith(q) - name(a).startsWith(q)) || a.length - b.length)
            }
        }
    }

    property bool wantEmoji: false
    property var emoji: []           // [[char, name]]
    FileView {
        path: root.wantEmoji ? Quickshell.shellDir + "/emoji.tsv" : ""
        printErrors: false
        onLoaded: root.emoji = text().split("\n").filter(l => l !== "").map(l => l.split("\t"))
    }
}
