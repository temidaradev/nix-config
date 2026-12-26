import QtQuick
import QtQuick.Controls
import qs
import qs.services
import ".."

Column {
    width: parent.width; spacing: 8
    SHeading { text: "Battery health & charging"; visible: Battery.present }
    Repeater {
        model: Workbench.power.batteries || []
        SCard {
            required property var modelData
            SLabel { text: modelData.name + " · " + modelData.status; font.bold: true }
            SHint { text: modelData.watts + " W · " + (modelData.health ? modelData.health + "% health" : "Health unavailable") + " · " + modelData.cycles + " cycles" }
            SHint { visible: modelData.end !== ""; text: "Actual charge thresholds: " + modelData.start + "–" + modelData.end + "%" }
            Flow { visible: Battery.hasChargeControl; width: parent.width; spacing: 6
                SAction { text: "Limit 80%"; selected: Battery.chargeLimit < 100; onClicked: Battery.setChargeLimit(80) }
                SAction { text: "Charge full (100%)"; selected: Battery.chargeLimit >= 100; onClicked: Battery.setChargeFull() }
            }
            Flow { visible: Battery.hasChargeControl && (Battery.acPlugged || Battery.chargeBehaviour !== "auto"); width: parent.width; spacing: 6
                SAction { text: "Auto"; selected: Battery.sourceMode === "auto"; onClicked: Battery.setPowerSource("auto") }
                SAction { text: "Power brick"; selected: Battery.sourceMode === "ac"; onClicked: Battery.setPowerSource("ac") }
                SAction { text: "Battery"; selected: Battery.sourceMode === "battery"; onClicked: Battery.setPowerSource("battery") }
            }
            SHint { visible: Battery.controlError !== ""; text: Battery.controlError; color: Theme.red }
        }
    }
    SCard {
        visible: Battery.present
        SHint { text: "Power draw while this page is open · watts" }
        Sparkline { width: parent.width; height: 60; anchors.verticalCenter: undefined; values: Workbench.wattHistory; max: Math.max(5, ...Workbench.wattHistory) }
    }
    SHeading { text: "Fan control"; visible: Fan.present }
    SCard {
        visible: Fan.present
        SLabel { text: Fan.rpm + " RPM  ·  " + Fan.status; font.bold: true }
        Slider {
            id: fanSlider
            enabled: Fan.writable && !Fan.busy
            opacity: Fan.writable ? 1 : 0.45
            readonly property real targetRpm: Fan.manual ? Fan.activeRpm : Math.max(Fan.minRpm, Math.min(Fan.maxRpm, Fan.rpm > 0 ? Fan.rpm : Fan.minRpm))
            width: parent.width; from: Fan.minRpm; to: Math.max(Fan.minRpm + 100, Fan.maxRpm); stepSize: 100
            onTargetRpmChanged: if (!pressed) value = targetRpm
            Component.onCompleted: value = targetRpm
            onMoved: Fan.draft = Math.round(value / 100) * 100
            onPressedChanged: if (!pressed && Fan.present && Fan.writable && !Fan.busy) Fan.set(Math.round(value / 100) * 100)
        }
        Flow { visible: Fan.writable; width: parent.width; spacing: 6
            SAction { text: "Auto"; onClicked: Fan.auto() }
            SAction { text: "5200"; onClicked: Fan.set(5200) }
            SAction { text: "Max"; onClicked: Fan.set(Fan.maxRpm) }
        }
        SHint {
            visible: !Fan.writable || Fan.error !== ""
            text: !Fan.writable ? "Manual fan control is read-only in this kernel (missing apple,fan-guard-keys in DT)." : Fan.error
            color: Fan.error !== "" ? Theme.red : Theme.fgDim
        }
    }
    SHeading { text: "Current power policy" }
    SCard {
        SHint { text: "Governor: " + (Workbench.power.governor || "—") + "\nEnergy preference: " + (Workbench.power.epp || "—") + "\nPlatform: " + (Workbench.power.profile || "—") }
        SSelect { label: "Keep awake temporarily"; options: ["Disabled", "15 minutes", "30 minutes", "1 hour", "2 hours"]; values: [0, 15, 30, 60, 120]; current: Workbench.awakeMinutes; onChosen: value => Workbench.awake(value) }
        SHint { visible: Workbench.awakeUntil > 0; text: "Ends in " + Media.fmtTime(Math.max(0, (Workbench.awakeUntil - Workbench.now) / 1000)) }
    }
}
