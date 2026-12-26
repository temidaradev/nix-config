pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs.services

// The laptop's own battery (UPower display device) + Apple SMC charge limit
// and AC/battery power-source controls. `present` is false on desktops.
Singleton {
    id: root
    readonly property var dev: UPower.displayDevice
    readonly property var battery: UPower.devices.values.find(d => d.isLaptopBattery) ?? null
    readonly property bool present: dev !== null && dev.isLaptopBattery && dev.isPresent
    readonly property int pct: hasChargeControl && smcCapacity >= 0 ? smcCapacity : (present ? Math.round(dev.percentage * 100) : 0)
    readonly property bool charging: present && dev.state === UPowerDeviceState.Charging
    readonly property bool pending: present && dev.state === UPowerDeviceState.PendingCharge
    readonly property bool full: present && dev.state === UPowerDeviceState.FullyCharged
    readonly property bool onAc: charging || pending || full || (present && UPower.onBattery === false)
    // Like macOS, prefer the SMC's own averaged estimate (B0TE/B0TF) over UPower's.
    readonly property real timeLeft: present ? (charging ? (smcTimeToFull > 0 ? smcTimeToFull : dev.timeToFull)
                                                         : (smcTimeToEmpty > 0 ? smcTimeToEmpty : dev.timeToEmpty)) : 0   // seconds
    readonly property bool low: present && !onAc && pct <= 15
    readonly property bool saving: present && !onAc

    // Apple SMC charge control (/sys/class/power_supply/macsmc-battery)
    property bool hasChargeControl: false
    property int smcCapacity: -1
    property real watts: 0                    // live, positive either way
    property int cycleCount: -1
    property string condition: ""             // SMC health: Good, Overheat, Dead, ...
    property int smcTimeToEmpty: -1           // seconds
    property int smcTimeToFull: -1            // seconds
    property bool acOnline: false
    property int chargeLimit: 80
    property int defaultLimit: 80
    property string chargeBehaviour: "auto"   // auto | inhibit-charge | force-discharge
    property string sourceMode: "auto"        // auto | ac | battery
    property string controlError: ""
    property bool controlBusy: false
    readonly property bool acPlugged: hasChargeControl ? acOnline : onAc

    readonly property string glyph: {
        if (!present) return ""
        if (charging) return "󰂄"
        if (full) return "󰁹"
        const g = ["󰂎", "󰁺", "󰁻", "󰁼", "󰁽", "󰁾", "󰁿", "󰂀", "󰂁", "󰂂", "󰁹"]
        return g[Math.min(10, Math.floor(pct / 10))]
    }
    readonly property string statusText: {
        if (!present) return ""
        if (!acPlugged) return "On battery"
        if (chargeBehaviour === "force-discharge") return "On battery (forced)"
        if (chargeBehaviour === "inhibit-charge")
            return sourceMode === "ac" ? "On power brick (manual)" : ("On power brick · limit " + chargeLimit + "%")
        if (charging) return chargeLimit < 100 ? ("Charging to " + chargeLimit + "%") : "Charging"
        if (full) return "Fully charged"
        return chargeLimit < 100 ? ("On AC · limit " + chargeLimit + "%") : "On AC power"
    }
    readonly property string timeText: {
        if (!present) return ""
        if (timeLeft > 0) {
            const h = Math.floor(timeLeft / 3600), m = Math.floor(timeLeft % 3600 / 60)
            return (h > 0 ? h + "h " : "") + m + "m " + (charging ? "to full" : "left")
        }
        if (!acPlugged) return ""
        if (chargeBehaviour === "force-discharge") return "Forced on battery"
        if (chargeBehaviour === "inhibit-charge")
            return sourceMode === "ac" ? "Power brick (manual)" : ("Power brick · held at " + chargeLimit + "%")
        return full ? "Full" : (!charging ? ("On AC · limit " + chargeLimit + "%") : "")
    }

    function refreshChargeControl() {
        for (const f of [limitF, capF, powerF, cycleF, healthF, tteF, ttfF, behF, acF, modeF]) if (f.path !== "") f.reload()
    }
    function _runChargeCmd(args) {
        if (controlBusy) return
        controlBusy = true
        controlError = ""
        chargeCtl.command = ["charge-limit"].concat(args)
        chargeCtl.running = true
    }
    function setChargeFull() { _runChargeCmd(["full"]) }
    function setChargeLimit(pct) { _runChargeCmd([String(pct === undefined ? defaultLimit : pct)]) }
    function setPowerSource(mode) { _runChargeCmd(["source", mode]) }

    SysFile { id: limitF; path: "/sys/class/power_supply/macsmc-battery/charge_control_end_threshold"; onLoaded: { root.hasChargeControl = true; root.chargeLimit = num(root.chargeLimit) } }
    SysFile { id: capF; path: "/sys/class/power_supply/macsmc-battery/capacity"; onLoaded: root.smcCapacity = num(root.smcCapacity) }
    SysFile { id: powerF; path: "/sys/class/power_supply/macsmc-battery/power_now"; onLoaded: root.watts = Math.abs(num(0)) / 1e6 }
    SysFile { id: cycleF; path: "/sys/class/power_supply/macsmc-battery/cycle_count"; onLoaded: root.cycleCount = num(-1) }
    SysFile { id: healthF; path: "/sys/class/power_supply/macsmc-battery/health"; onLoaded: root.condition = text().trim() }
    // the SMC only answers these in the matching state
    SysFile { id: tteF; path: !root.present || root.onAc ? "" : "/sys/class/power_supply/macsmc-battery/time_to_empty_now"; onLoaded: root.smcTimeToEmpty = num(-1); onLoadFailed: root.smcTimeToEmpty = -1 }
    SysFile { id: ttfF; path: root.charging ? "/sys/class/power_supply/macsmc-battery/time_to_full_now" : ""; onLoaded: root.smcTimeToFull = num(-1); onLoadFailed: root.smcTimeToFull = -1 }
    SysFile { id: behF; path: "/sys/class/power_supply/macsmc-battery/charge_behaviour"; onLoaded: root.chargeBehaviour = (text().match(/\[([^\]]*)\]/) || ["", "auto"])[1] }
    SysFile { id: acF; path: "/sys/class/power_supply/macsmc-ac/online"; onLoaded: root.acOnline = text().trim() === "1" }
    SysFile {
        id: modeF
        path: "/run/aurora-battery/mode"
        onLoaded: { const m = text().trim(); root.sourceMode = ["ac", "battery"].includes(m) ? m : "auto" }
        onLoadFailed: root.sourceMode = "auto"
    }

    Process {
        id: chargeCtl
        command: []
        stderr: StdioCollector {
            onStreamFinished: {
                const msg = text.trim()
                if (msg !== "") root.controlError = msg
            }
        }
        onExited: (code) => {
            root.controlBusy = false
            if (code !== 0 && root.controlError === "")
                root.controlError = "Rebuild/reboot needed to enable battery source control"
            root.refreshChargeControl()
        }
    }

    readonly property bool watched: Launcher.menu === "battery" || Launcher.notchOpen || Launcher.controlOpen || (Launcher.sidebarOpen && Launcher.sidebarTab === "power")
    readonly property real _upowerPct: present ? dev.percentage : -1
    onPresentChanged: if (present) refreshChargeControl()
    on_UpowerPctChanged: if (present) refreshChargeControl()
    onWatchedChanged: if (watched) refreshChargeControl()
    onOnAcChanged: if (present) refreshChargeControl()
    Component.onCompleted: refreshChargeControl()
    Timer {
        interval: root.watched ? 5000 : 30000; repeat: true; running: root.present && root.hasChargeControl && !Idle.screensOff && !Lock.locked
        onTriggered: root.refreshChargeControl()
    }

    property bool warned: false
    onLowChanged: {
        if (low && !warned) { warned = true; Quickshell.execDetached(["notify-send", "-u", "critical", "-a", "Battery", "Battery low", pct + "% remaining"]) }
        if (!low) warned = false
    }
}
