import QtQuick
import qs
import qs.services

// Brief system status under the single bar status button.
BarPopup {
    id: pop
    visible: Launcher.menu === "system"
    anchorX: Launcher.menuAnchorX
    panelWidth: 360
    onDismissed: Launcher.menu = ""

    PopupTitle {
        glyph: "󰓅"; text: "System status"
        sub: SysInfo.host + (SysInfo.cpuShort ? "  ·  " + SysInfo.cpuShort : "")
        Text { text: Math.round(SysStats.cpu) + "%"; color: Theme.fg; font.bold: true; font.family: Theme.font; font.pointSize: Theme.fontSize + 6 }
    }
    Sparkline { anchors.verticalCenter: undefined; width: parent.width; height: 36; values: SysStats.cpuHist }
    Column {
        width: parent.width; spacing: 3
        PopupKV { k: "CPU"; v: Math.round(SysStats.cpu) + "%" + (SysStats.temp > 0 ? "  ·  " + Math.round(SysStats.temp) + " °C" : "") }
        PopupKV { visible: SysStats.gpuAvailable || SysStats.gpuTemp > 0; k: "GPU"; v: (SysStats.gpuAvailable ? Math.round(SysStats.gpu) + "%" : "—") + (SysStats.gpuTemp > 0 ? "  ·  " + Math.round(SysStats.gpuTemp) + " °C" : "") }
        PopupKV { k: "Memory"; v: SysStats.fmtBytes(SysStats.memUsed, 1) + " / " + SysStats.fmtBytes(SysStats.memTotal, 0) + "  ·  " + Math.round(SysStats.memTotal > 0 ? SysStats.memUsed / SysStats.memTotal * 100 : 0) + "%" }
        PopupKV { visible: Fan.present; k: "Fan"; v: Fan.rpm + " RPM  ·  " + Fan.status }
        PopupKV { visible: SysStats.disks.some(d => d.mount === "/"); k: "Disk /"; v: (() => { const d = SysStats.disks.find(x => x.mount === "/"); return d ? d.pct + "%  ·  " + SysStats.fmtBytes(d.used, 0) + " / " + SysStats.fmtBytes(d.size, 0) : "" })() }
        PopupKV { k: "Network"; v: "󰁅 " + SysStats.fmtRate(SysStats.rx) + "   󰁝 " + SysStats.fmtRate(SysStats.tx) }
        PopupKV { visible: Battery.present; k: "Battery"; v: Battery.pct + "%" + (Battery.onAc ? (Battery.charging ? "  ·  charging" : "  ·  AC power") : "  ·  on battery") }
        PopupKV { k: "Uptime"; v: SysStats.uptime }
    }
    Row {
        spacing: 6; topPadding: 4
        PopupButton { label: "󰍛  System monitor"; onClicked: { Launcher.menu = ""; Apps.spawn(["ghostty", "--title=btop", "-e", "btop"]) } }
        PopupButton { label: "Details"; onClicked: { Launcher.menu = ""; Launcher.openSidebar("system") } }
    }
}
