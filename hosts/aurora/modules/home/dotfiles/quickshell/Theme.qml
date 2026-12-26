pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.services

// Colours, type and shape shared by the whole shell.
Singleton {
    id: root
    readonly property var a: Settings.s.appearance

    readonly property real opacity: a.panelOpacity
    readonly property color _panel: "#1b1e20"
    readonly property color panelBg: Qt.rgba(_panel.r, _panel.g, _panel.b, opacity)
    readonly property color cardBg: panelBg
    readonly property color bg0: _panel
    readonly property color cardBorder: "#20ffffff"
    readonly property color bg2: "#292c30"
    readonly property color bg3: "#31363b"
    readonly property color fg: "#fcfcfc"
    readonly property color fgDim: "#a9aeb3"
    readonly property color accent: a.accentFromWallpaper && Wallpaper.accent !== "" ? Wallpaper.accent : a.accent
    readonly property color onAccent: Qt.color("#1b1e20")     // text on an accent fill; a bare string would parse as a signal handler
    readonly property color accentSoft: Qt.rgba(accent.r, accent.g, accent.b, 0.28)
    readonly property color cyan: accent
    readonly property color green: "#27ae60"
    readonly property color yellow: "#f6c744"
    readonly property color red: "#da4453"
    readonly property color ringTrack: "#2c3033"
    readonly property color desktopBg: "#6e84ac"
    readonly property color backdropBg: "#3d4a63"

    // Translucent highlight; alpha is 0..255.
    readonly property color _ink: "#ffffff"
    function ink(alpha) { return Qt.rgba(_ink.r, _ink.g, _ink.b, alpha / 255) }
    function panel(alpha) { return Qt.rgba(_panel.r, _panel.g, _panel.b, alpha) }

    readonly property string font: a.font
    readonly property string iconFont: "JetBrainsMono Nerd Font"     // glyphs; also what missing ones fall back to
    readonly property real fontSize: a.fontSize
    readonly property real smallSize: a.fontSize - 1

    readonly property int barHeight: a.barHeight
    readonly property int notchWidth: a.notchWidth ?? 0
    readonly property int notchHeight: a.notchHeight ?? 48
    readonly property int notchRadius: a.notchRadius ?? 15
    readonly property int radius: a.radius
    readonly property int panelRadius: a.panelRadius
    readonly property bool islands: a.islands === true   // floating bar sections
    readonly property bool reducedMotion: a.reducedMotion === "auto" ? Power.eco : a.reducedMotion === true

    readonly property string wallpaper: Settings.s.wallpaper !== "" ? Settings.s.wallpaper : Quickshell.shellDir + "/wallpaper.png"
}
