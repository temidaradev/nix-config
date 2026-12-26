pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.services

// Synced lyrics of the current song from Kopuz's own cache. One lookup per
// song, then a timer that sleeps until the next line. Off on battery and in
// power saver, unless the media page is open.
Singleton {
    id: root
    readonly property var player: Media.player
    readonly property bool shown: Launcher.notchOpen && Launcher.notchPage === 1
    readonly property bool active: player !== null && Media.playing && /kopuz/i.test(player.identity) && !Lock.locked && !Idle.screensOff
        && (shown || (Settings.s.bar.lyrics && !Power.frugal && !Niri.fullscreen))
    property var lines: []           // [[seconds, text]]
    property int index: -1
    readonly property string line: index >= 0 && index < lines.length ? lines[index][1] : ""

    readonly property string song: player ? Media.title + "\n" + Media.artist : ""
    property string loaded: ""
    onSongChanged: { lines = []; index = -1; loaded = ""; load.restart() }
    onActiveChanged: active ? load.restart() : tick.stop()
    // titles and artists arrive separately; wait for both
    Timer { id: load; interval: 250; onTriggered: root.fetch() }
    function fetch() {
        if (!active) return
        if (loaded === song) { sync(); return }
        if (query.running) { load.restart(); return }
        query.song = song
        query.command = ["python3", "-I", Quickshell.shellDir + "/scripts/lyrics.py", Media.title, Media.artist]
        query.running = true
    }
    Process {
        id: query
        property string song
        stdout: StdioCollector {
            onStreamFinished: {
                if (query.song !== root.song) return
                try { root.lines = JSON.parse(text) } catch (e) { root.lines = [] }
                root.loaded = query.song
                root.sync()
            }
        }
    }

    function sync() {
        tick.stop()
        if (!active || lines.length === 0) { index = -1; return }
        const t = player.position + 0.15
        let i = -1
        while (i + 1 < lines.length && lines[i + 1][0] <= t) i++
        index = i
        if (i + 1 < lines.length) { tick.interval = Math.max(60, Math.min(60000, (lines[i + 1][0] - t) * 1000)); tick.start() }
    }
    Timer { id: tick; onTriggered: root.sync() }
    Connections {
        target: root.player
        enabled: root.active && root.lines.length > 0
        function onPositionChanged() { root.sync() }      // seeks
    }
    function seek(i) { if (player?.canSeek && lines[i]) player.position = lines[i][0] }
}
