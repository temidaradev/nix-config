import QtQuick
import Quickshell
import qs
import qs.services

BarPopup {
    id: pop
    visible: Launcher.menu === "battery"
    anchorX: Launcher.menuAnchorX
    panelWidth: 380
    onDismissed: Launcher.menu = ""
    Component.onCompleted: { Power.refresh(); Brightness.refresh(); Battery.refreshChargeControl() }

    readonly property var bat: Battery.battery ?? Battery.dev
    readonly property color tint: Battery.low ? Theme.red : Battery.charging ? Theme.green : Theme.accent

    PopupTitle {
        glyph: Battery.glyph; glyphColor: pop.tint
        text: Battery.pct + "%"
        sub: Battery.statusText + (Battery.timeLeft > 0 ? "  ·  " + Battery.timeText : "")
    }
    PopupMeter { pct: Battery.pct; accent: pop.tint }
    Column {
        width: parent.width; spacing: 3; topPadding: 4
        PopupKV { visible: Battery.watts > 0.05; k: Battery.charging ? "Charging at" : "Power draw"; v: Battery.watts.toFixed(1) + " W" }
        PopupKV { visible: pop.bat && pop.bat.energyCapacity > 0; k: "Energy left"; v: pop.bat ? pop.bat.energy.toFixed(1) + " Wh" : "" }
        PopupKV { visible: Battery.condition !== ""; k: "Condition"; v: Battery.condition === "Good" ? "Normal" : Battery.condition }
        PopupKV { visible: pop.bat?.healthSupported ?? false; k: "Maximum capacity"; v: pop.bat ? Math.round(pop.bat.healthPercentage) + "%" : "" }
        PopupKV { visible: Battery.cycleCount >= 0; k: "Cycle count"; v: String(Battery.cycleCount) }
    }

    PopupSection { text: "Charge limit"; visible: Battery.hasChargeControl }
    Row {
        visible: Battery.hasChargeControl
        spacing: 6
        PopupButton {
            label: "Limit 80%"
            on: Battery.chargeLimit < 100
            onClicked: Battery.setChargeLimit(80)
        }
        PopupButton {
            label: "Charge full (100%)"
            on: Battery.chargeLimit >= 100
            onClicked: Battery.setChargeFull()
        }
    }

    PopupSection { text: "Power source"; visible: Battery.hasChargeControl && (Battery.acPlugged || Battery.chargeBehaviour !== "auto") }
    Row {
        visible: Battery.hasChargeControl && (Battery.acPlugged || Battery.chargeBehaviour !== "auto")
        spacing: 6
        PopupButton {
            label: "Auto"
            on: Battery.sourceMode === "auto"
            onClicked: Battery.setPowerSource("auto")
        }
        PopupButton {
            label: "Power brick"
            on: Battery.sourceMode === "ac"
            onClicked: Battery.setPowerSource("ac")
        }
        PopupButton {
            label: "Battery"
            on: Battery.sourceMode === "battery"
            onClicked: Battery.setPowerSource("battery")
        }
    }
    Text {
        visible: Battery.hasChargeControl && (Battery.acPlugged || Battery.chargeBehaviour !== "auto")
        width: parent.width; wrapMode: Text.Wrap
        text: Battery.controlError !== ""
            ? Battery.controlError
            : Battery.sourceMode === "ac"
                ? "Manual: running from power brick, holding at " + Battery.pct + "%"
                : Battery.sourceMode === "battery"
                    ? "Manual: discharging on battery while plugged in"
                    : (Battery.chargeLimit < 100
                        ? "Auto: charges to " + Battery.chargeLimit + "%, switches to power brick only at " + Battery.chargeLimit + "%"
                        : "Auto: charging to 100%")
        color: Battery.controlError !== "" ? Theme.red : Theme.fgDim
        font.family: Theme.font; font.pointSize: Theme.smallSize - 2
    }

    PopupSection { text: Power.watt ? "Power policy" : "Power mode" }
    Row {
        visible: !Power.watt
        spacing: 6
        Repeater {
            model: Power.profiles
            PopupButton { required property string modelData; label: modelData.replace("-", " "); on: Power.profile === modelData; onClicked: Power.set(modelData) }
        }
    }
    Text {
        visible: Power.watt
        width: parent.width; wrapMode: Text.Wrap
        text: (Battery.onAc ? "Plugged in: maximum performance" : "On battery: power saving") + ", managed by watt"
        color: Theme.fg; font.family: Theme.font; font.pointSize: Theme.smallSize - 1
    }

    PopupSection { text: Theme.lab("PCIe link power"); visible: Power.watt && Power.aspm !== "" }
    Flow {
        visible: Power.watt && Power.aspm !== ""
        width: parent.width; spacing: 6
        Repeater {
            model: Power.aspmModes
            PopupButton { required property string modelData; label: Power.aspmLabel(modelData); on: Power.aspmMode === modelData; onClicked: Power.setAspm(modelData) }
        }
    }
    Text {
        visible: Power.watt && Power.aspm !== ""
        width: parent.width; wrapMode: Text.Wrap
        text: "Active: " + Power.aspmLabel(Power.aspm) + (Power.aspmPinned ? "  ·  pinned" : "  ·  auto: balanced on AC, powersupersave on battery")
        color: Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.smallSize - 2
    }

    PopupSection { text: Theme.lab("Brightness"); visible: Brightness.present }
    PopupSlider {
        id: bri
        visible: Brightness.present
        glyph: "󰃠"; target: Brightness.level
        onMoved: Brightness.set(value)
    }

    PopupToggle {
        label: "Stay awake"
        sub: Idle.inhibit ? "Dimming, locking and sleep are paused" : "Dim " + Idle.fmt(Idle.cur.dim) + "  ·  lock " + Idle.fmt(Idle.cur.lock) + "  ·  sleep " + Idle.fmt(Idle.cur.suspend)
        on: Idle.inhibit; onToggled: v => Idle.inhibit = v
    }

    Row {
        spacing: 6; topPadding: 4
        PopupButton { label: "󰁹  Power settings"; onClicked: Launcher.openSidebar("power") }
    }
}
