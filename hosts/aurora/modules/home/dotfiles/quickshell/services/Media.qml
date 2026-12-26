pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import qs.services

// Picks the "interesting" MPRIS player: the one chosen in the popup if still
// alive, else a playing one, else the first one.
Singleton {
    id: root

    readonly property var players: Mpris.players.values
    property MprisPlayer chosen: null
    readonly property MprisPlayer player: {
        const ps = players
        if (chosen && ps.indexOf(chosen) >= 0) return chosen
        for (const p of ps) if (p.isPlaying) return p
        return ps.length > 0 ? ps[0] : null
    }

    readonly property string title: player ? (player.trackTitle || "") : ""
    readonly property string artist: player ? (player.trackArtist || "") : ""
    readonly property string album: player ? (player.trackAlbum || "") : ""
    readonly property string artUrl: player ? (player.trackArtUrl || "") : ""
    readonly property bool playing: player ? player.isPlaying : false

    // cava only runs outside power saver; one shared process feeds all screens' notch/island equalizers
    readonly property bool visualizer: Settings.s.dashboard.visualizer && !Power.frugal
    property var notchEqLevels: [18, 18, 18, 18, 18]
    property string _lastEqLine: ""

    Process {
        id: sharedNotchCava
        running: root.visualizer && !Niri.fullscreen && root.player !== null && root.playing && Activity.current === null && !Launcher.notchOpen && !Lock.locked && !Idle.screensOff
        command: ["cava", "-p", Quickshell.shellDir + "/scripts/cava-notch.conf"]
        stdout: SplitParser {
            onRead: line => {
                if (line === root._lastEqLine) return
                root._lastEqLine = line
                const parts = line.split(";").filter(s => s !== "")
                if (parts.length >= 5) {
                    const next = []
                    for (let i = 0; i < 5; i++) {
                        const v = Number(parts[i]) || 0
                        next.push(Math.max(18, Math.min(100, v)))
                    }
                    root.notchEqLevels = next
                }
            }
        }
        onRunningChanged: if (!running) { root._lastEqLine = ""; root.notchEqLevels = [18, 18, 18, 18, 18] }
    }

    function select(p) { chosen = p }

    function fmtTime(s) {
        s = Math.max(0, Math.floor(s))
        const m = Math.floor(s / 60), r = s % 60
        return m + ":" + (r < 10 ? "0" : "") + r
    }

    // MPRIS doesn't push position updates; only poll while a seekbar is visible.
    readonly property bool positionWatched: Launcher.dashOpen || (Launcher.notchOpen && Launcher.notchPage === 1) || (Launcher.sidebarOpen && Launcher.sidebarTab === "media")
    Timer {
        interval: Power.frugal ? 2000 : 1000; repeat: true
        running: root.positionWatched && root.player !== null && root.playing && !Idle.screensOff && !Lock.locked
        onTriggered: root.player.positionChanged()
    }
}
