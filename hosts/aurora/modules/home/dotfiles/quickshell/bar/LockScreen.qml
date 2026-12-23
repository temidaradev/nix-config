import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Pam
import Quickshell.Widgets
import qs
import qs.desktop
import qs.services

// Session lock drawn by the shell: blurred wallpaper, clock, password.
Scope {
    id: root

    // Touch ID. pam_fprintd gives up after ~30 s, and at once while the Mac is
    // going to sleep (closing the lid locks right then); the stack then falls
    // through to a password prompt nobody answers. Treat that as "not armed"
    // and start again, instead of leaving a dead session behind.
    property bool fpArmed: false     // the reader is really waiting for a finger
    property int fpFails: 0          // sessions in a row that never got that far
    property int fpMisses: 0         // wrong fingers; like macOS, 5 means password
    readonly property bool fpWanted: Lock.locked && fpMisses < 5 && !(Power.eco && Idle.screensOff)
    onFpWantedChanged: fpWanted ? fpRestart() : fpStop()
    function fpStop() { fpRetry.stop(); fpArmed = false; if (fpPam.active) fpPam.abort() }
    function fpRestart() { fpStop(); fpFails = 0; fpRetry.interval = 50; fpRetry.start() }
    function fpEnded() {
        if (!fpArmed) fpFails++
        else fpFails = 0
        fpArmed = false
        if (!fpWanted || fpFails > 8) return
        fpRetry.interval = Math.min(5000, 300 * Math.pow(2, fpFails))
        fpRetry.start()
    }
    Timer { id: fpRetry; onTriggered: if (root.fpWanted && !fpPam.active) fpPam.start() }
    Connections {
        target: Lock
        function onLockedChanged() { root.fpMisses = 0 }
        function onWoke() { if (root.fpWanted) root.fpRestart() }
    }
    PamContext {
        id: fpPam
        config: "kde-fingerprint"
        user: Quickshell.env("USER")
        onPamMessage: {
            if (responseRequired) { abort(); root.fpEnded(); return }
            if (messageIsError) { if (/match/i.test(message)) root.fpMisses++ }
            else root.fpArmed = true
        }
        onCompleted: result => {
            if (result === PamResult.Success) { root.fpArmed = false; Lock.locked = false }
            else root.fpEnded()
        }
    }

    WlSessionLock {
        id: lock
        locked: Lock.locked

        WlSessionLockSurface {
            id: surface
            color: Theme.bg0

            property string password: ""
            property string error: ""
            property bool busy: false

            SystemClock { id: clock; precision: SystemClock.Minutes }

            PamContext {
                id: pam
                config: "login"
                user: Quickshell.env("USER")
                onPamMessage: { if (responseRequired) respond(surface.password) }
                onCompleted: result => {
                    surface.busy = false
                    if (result === PamResult.Success) { surface.password = ""; surface.error = ""; Lock.locked = false }
                    else { surface.error = "Wrong password"; surface.password = ""; shake.restart() }
                }
            }
            function submit() {
                if (busy || password === "") return
                busy = true; error = ""
                pam.start()
            }

            Image {
                anchors.fill: parent
                visible: !Wallpaper.isScene && Wallpaper.blurred !== ""
                source: visible ? "file://" + Wallpaper.blurred : ""
                sourceSize: Qt.size(Math.min(1920, Math.max(1, Math.round(surface.width))), Math.min(1200, Math.max(1, Math.round(surface.height))))
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                smooth: true
                cache: false
            }
            Image {
                anchors.fill: parent
                visible: !Wallpaper.isScene && Wallpaper.blurred === ""
                source: visible ? "file://" + Wallpaper.current : ""
                sourceSize: Qt.size(Math.max(1, surface.width / 10), Math.max(1, surface.height / 10))
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                smooth: true
                cache: false
            }
            Loader {
                anchors.fill: parent
                active: Theme.steins && Wallpaper.isScene
                sourceComponent: SteinsScene { showMeter: false; showText: false; interactive: false }
            }
            Rectangle { anchors.fill: parent; color: "#40000000" }

            Column {
                x: (parent.width - width) / 2
                y: Theme.steins ? (parent.height - height) / 2 - 125 : parent.height * 0.1
                spacing: Theme.steins ? 12 : 6
                Text {
                    visible: !Theme.steins
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Qt.formatDateTime(clock.date, "dddd, d MMMM")
                    color: "#e6ffffff"; font.family: Theme.font; font.pointSize: 18; font.weight: Font.Medium
                }
                Text {
                    visible: !Theme.steins
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Qt.formatDateTime(clock.date, "HH:mm")
                    color: "#f2ffffff"; font.family: Theme.font; font.pointSize: 96; font.bold: true
                }

                // Steins;Gate: the divergence meter, centred and large
                Loader {
                    active: Theme.steins
                    visible: active
                    anchors.horizontalCenter: parent.horizontalCenter
                    sourceComponent: NixieMeter {
                        text: Worldline.display
                        tubeWidth: Math.round(Math.min(84, surface.width / 16, surface.height / 13))
                    }
                }
                Text {
                    visible: Theme.steins
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "El Psy Kongroo."
                    color: "#ffe4bd"; font.family: Theme.font; font.italic: true
                    font.pointSize: Theme.fontSize + 10; font.letterSpacing: 4
                    style: Text.Outline; styleColor: "#60000000"
                }
                Text {
                    visible: Theme.steins
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Qt.formatDateTime(clock.date, "HH:mm") + "   ·   " + Qt.formatDateTime(clock.date, "dddd d MMMM").toUpperCase()
                    color: Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.fontSize + 1; font.letterSpacing: 3
                }
            }

            Column {   // who is logging in
                visible: !Theme.steins
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: box.top; anchors.bottomMargin: 16
                spacing: 10
                ClippingRectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 76; height: 76; radius: 38; color: Theme.accent
                    Text { anchors.centerIn: parent; text: (Quickshell.env("USER") || "?")[0].toUpperCase(); color: Theme.onAccent; font.family: Theme.font; font.bold: true; font.pointSize: 28 }
                    Image { anchors.fill: parent; source: "file://" + Quickshell.env("HOME") + "/.face"; sourceSize: Qt.size(152, 152); fillMode: Image.PreserveAspectCrop; visible: status === Image.Ready }
                }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: Quickshell.env("USER"); color: "#ffffff"; font.family: Theme.font; font.bold: true; font.pointSize: Theme.fontSize + 2 }
            }

            Plate {
                id: box
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: Theme.steins ? 110 : parent.height * 0.3
                width: Theme.steins ? 340 : 260; height: 44
                radius: Theme.r(22)
                color: Theme.panelBg
                stroke: surface.error !== "" ? Theme.red : (input.activeFocus ? Theme.accent : Theme.cardBorder); strokeWidth: 1

                SequentialAnimation {
                    id: shake
                    NumberAnimation { target: box; property: "anchors.horizontalCenterOffset"; to: -10; duration: 40 }
                    NumberAnimation { target: box; property: "anchors.horizontalCenterOffset"; to: 10; duration: 60 }
                    NumberAnimation { target: box; property: "anchors.horizontalCenterOffset"; to: -6; duration: 50 }
                    NumberAnimation { target: box; property: "anchors.horizontalCenterOffset"; to: 0; duration: 40 }
                }

                Row {
                    anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 12; spacing: 10
                    Text { anchors.verticalCenter: parent.verticalCenter; text: "󰌾"; color: Theme.fgDim; font.family: Theme.font; font.pointSize: 13 }
                    TextInput {
                        id: input
                        width: parent.width - 60
                        anchors.verticalCenter: parent.verticalCenter
                        echoMode: TextInput.Password
                        passwordCharacter: "●"
                        color: Theme.fg; font.family: Theme.font; font.pointSize: Theme.fontSize + 1
                        focus: true
                        enabled: !surface.busy
                        text: surface.password
                        onTextChanged: surface.password = text
                        onAccepted: surface.submit()
                        Text { visible: input.text === ""; anchors.verticalCenter: parent.verticalCenter; text: surface.busy ? (Theme.steins ? "Leaping…" : "Checking…") : (Theme.steins ? "Password, Lab Mem" : "Password"); color: Theme.ink(0x66); font.family: Theme.font; font.pointSize: Theme.fontSize }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "󰁔"; color: surface.password !== "" ? Theme.accent : Theme.ink(0x44); font.family: Theme.font; font.pointSize: 14
                        MouseArea { anchors.fill: parent; anchors.margins: -6; onClicked: surface.submit() }
                    }
                }
                Component.onCompleted: input.forceActiveFocus()
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: box.bottom; anchors.topMargin: 12
                text: surface.error !== "" ? surface.error : Theme.steins ? Quickshell.env("USER") + "@" + Niri.hostname : root.fpArmed ? "Touch ID or enter password" : ""
                color: surface.error !== "" ? Theme.red : Theme.fgDim
                font.family: Theme.font; font.pointSize: Theme.smallSize
            }

            Row {   // bottom-left: keyboard layout + Touch ID indicator
                anchors.left: parent.left; anchors.bottom: parent.bottom; anchors.margins: 24
                spacing: 14
                Text { visible: Niri.layout !== ""; text: "󰌌  " + Niri.layout.toUpperCase(); color: Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.smallSize }
                Text { visible: root.fpArmed && Theme.steins; text: "󰈷  Touch ID ready"; color: Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.smallSize }
            }

            Row {   // bottom-right: battery + now playing, when relevant
                anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 24
                spacing: 18
                Text { visible: Media.player !== null && Media.playing; text: "󰝚  " + Media.title; color: Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.smallSize }
                Text { visible: Battery.present; text: Battery.glyph + "  " + Battery.pct + "%"; color: Battery.low ? Theme.red : Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.smallSize }
            }
        }
    }
}
