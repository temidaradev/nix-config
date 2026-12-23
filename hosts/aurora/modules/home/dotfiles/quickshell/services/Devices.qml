pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Services.UPower

// Batteries of peripherals: UPower (Logitech via hidpp, headsets…) + BlueZ.
Singleton {
    id: root

    function glyphFor(type, name) {
        const n = (name || "").toLowerCase()
        if (type === UPowerDeviceType.Mouse || n.includes("mouse")) return "󰍽"
        if (type === UPowerDeviceType.Keyboard || n.includes("keyboard")) return "󰌌"
        if (type === UPowerDeviceType.Headset || type === UPowerDeviceType.Headphones || n.includes("head") || n.includes("buds")) return "󰋋"
        if (type === UPowerDeviceType.GamingInput || n.includes("controller")) return "󰊴"
        if (type === UPowerDeviceType.Phone) return "󰄜"
        return "󰂯"
    }

    readonly property var upower: UPower.devices.values
        .filter(d => d.isPresent && !d.isLaptopBattery && d.type !== UPowerDeviceType.LinePower && d.percentage > 0)
        .map(d => ({ key: "up:" + d.nativePath, name: d.model || d.nativePath, pct: Math.round(d.percentage * 100), glyph: glyphFor(d.type, d.model), charging: d.state === UPowerDeviceState.Charging }))
    readonly property var bluetooth: Bluetooth.devices.values
        .filter(d => d.connected && d.batteryAvailable)
        .map(d => ({ key: "bt:" + d.address, name: d.name, pct: Math.round(d.battery * 100), glyph: glyphFor(null, d.name), charging: false }))

    function norm(s) { return (s || "").toLowerCase().replace(/[^a-z0-9]/g, "") }
    function same(a, b) {
        const x = norm(a), y = norm(b)
        return x !== "" && y !== "" && (x === y || (x.length > 4 && y.length > 4 && (x.endsWith(y) || y.endsWith(x))))
    }

    // BlueZ, UPower and the vendor helpers can all report the same device;
    // keep one entry per device, preferring the helper that can control it.
    readonly property var all: {
        const out = upower.slice()
        const names = out.map(d => d.name)
        function drop(name) {
            for (let i = out.length - 1; i >= 0; i--)
                if (same(out[i].name, name)) out.splice(i, 1)
        }
        function has(name) { return names.some(n => same(n, name)) }
        if (Buds.connected && Buds.level >= 0) {
            drop(Buds.state.name); names.push(Buds.state.name)
            out.unshift({ key: "buds", name: Buds.state.name, pct: Buds.level, glyph: "󱡏", charging: Buds.charging })
        }
        if (Sony.connected && Sony.level >= 0) {
            drop(Sony.state.name); names.push(Sony.state.name)
            out.unshift({ key: "sony", name: Sony.state.name, pct: Sony.level, glyph: "󰋋", charging: Sony.charging })
        }
        if (AirPods.connected && AirPods.level >= 0) {
            drop(AirPods.state.name); names.push(AirPods.state.name)
            out.unshift({ key: "airpods", name: AirPods.state.name, pct: AirPods.level, glyph: "󱡏", charging: AirPods.charging })
        }
        for (const m of Mouse.mice) {
            drop(m.name); names.push(m.name)
            out.push({ key: "mouse:" + m.id, name: m.name, pct: m.level, glyph: "󰍽", charging: m.charging })
        }
        for (const d of bluetooth) if (!has(d.name)) { names.push(d.name); out.push(d) }
        return out
    }
    readonly property bool hasBuds: all.some(d => d.key === "buds")
    readonly property bool hasSony: all.some(d => d.key === "sony")
    readonly property bool hasAirPods: all.some(d => d.key === "airpods")

    property bool powerOnAppear: false
    readonly property var btAdapter: Bluetooth.defaultAdapter
    onBtAdapterChanged: if (btAdapter && powerOnAppear) { powerOnAppear = false; btAdapter.enabled = true }

    function setBluetooth(on) {
        if (btAdapter) { btAdapter.enabled = on; return }
        if (!on) return
        powerOnAppear = true
        Quickshell.execDetached(["rfkill", "unblock", "bluetooth"])
    }
}
