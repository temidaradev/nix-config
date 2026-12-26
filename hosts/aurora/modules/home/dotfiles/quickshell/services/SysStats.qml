pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.services

Singleton {
    id: root

    property real cpu: 0          // percent
    property real temp: 0         // CPU °C
    property real gpuTemp: 0
    property real nvmeTemp: 0
    property real memTotal: 0     // bytes
    property real memUsed: 0
    property real memAvail: 0
    property real memCached: 0
    property real swapTotal: 0
    property real swapUsed: 0
    property real gpu: 0          // busy percent
    property bool gpuAvailable: false
    property real gpuUsed: 0
    property real gpuTotal: 0
    property real _gpuFreqAct: 0
    property real _gpuFreqCur: 0
    readonly property real gpuFreq: _gpuFreqAct > 0 ? _gpuFreqAct : _gpuFreqCur
    property real rx: 0           // bytes/s
    property real tx: 0
    property var cpuHist: []      // last 60 samples, percent
    property var memHist: []
    property var gpuHist: []
    property var rxHist: []
    property var txHist: []
    property string load: ""
    property var disks: []        // [{mount, size, used, pct}]
    property string uptime: ""

    readonly property bool watched: Launcher.dashOpen || Launcher.notchOpen || (Launcher.sidebarOpen && ["system", "network"].includes(Launcher.sidebarTab)) || Launcher.tempOpen || Launcher.diskOpen || ["cpu", "memory", "network", "system"].indexOf(Launcher.menu) >= 0
    readonly property bool sampling: !Lock.locked && !Idle.screensOff
    readonly property int interval: Power.frugal ? (watched ? 2000 : 10000) : (watched ? 1000 : 3000)

    function fmtBytes(b, digits) {
        const d = digits === undefined ? 1 : digits
        if (b >= 1024 * 1024 * 1024) return (b / (1024 * 1024 * 1024)).toFixed(d) + " GiB"
        if (b >= 1024 * 1024) return (b / (1024 * 1024)).toFixed(d) + " MiB"
        if (b >= 1024) return (b / 1024).toFixed(d) + " KiB"
        return Math.round(b) + " B"
    }
    function fmtRate(b) { return fmtBytes(b, 1) + "/s" }
    function pct(v) { return v.toFixed(1).replace(".", ",") + "%" }
    function push(arr, v) { const a = arr.slice(-59); a.push(v); return a }

    property var sensors: ({})
    Process {
        running: true
        command: ["sh", "-c", `
            for z in /sys/class/thermal/thermal_zone*; do
                case "$(cat "$z/type" 2>/dev/null)" in
                    cpu-die-thermal) echo "temp=$z/temp" ;;
                    gpu0-thermal) echo "gpuTemp=$z/temp" ;;
                esac
            done
            for d in /sys/class/hwmon/hwmon*; do
                case "$(cat "$d/name" 2>/dev/null)" in
                    k10temp|coretemp|zenpower) echo "temp=$d/temp1_input" ;;
                    nvme) echo "nvme=$d/temp1_input" ;;
                    xe|i915|amdgpu|nouveau)
                        f=""
                        for l in "$d"/temp*_label; do
                            [ -r "$l" ] || continue
                            case "$(cat "$l")" in pkg|edge|junction) f="\${l%_label}_input" ;; esac
                        done
                        [ -z "$f" ] && [ -r "$d/temp1_input" ] && f="$d/temp1_input"
                        [ -n "$f" ] && echo "gpuTemp=$f" ;;
                esac
            done
            card=""
            for c in /sys/class/drm/card[0-9] /sys/class/drm/card[0-9][0-9]; do
                [ -d "$c/device" ] || continue
                if [ -d "$c/device/hwmon" ]; then card="$c"; break; fi
                [ -z "$card" ] && [ "$(cat "$c/device/boot_vga" 2>/dev/null)" = "1" ] && card="$c"
            done
            if [ -z "$card" ]; then
                for c in /sys/class/drm/card[0-9] /sys/class/drm/card[0-9][0-9]; do
                    [ -d "$c/device" ] && { card="$c"; break; }
                done
            fi
            for f in /sys/class/drm/card*/device/agx_stats; do
                [ -r "$f" ] && { echo "gpuStats=$f"; break; }
            done
            if [ -n "$card" ]; then
                d="$card/device"
                echo "gpuPdev=$(basename "$(readlink -f "$d")")"
                [ -r "$d/gpu_busy_percent" ] && echo "gpuBusy=$d/gpu_busy_percent"
                [ -r "$d/mem_info_vram_used" ] && echo "gpuUsed=$d/mem_info_vram_used"
                [ -r "$d/mem_info_vram_total" ] && echo "gpuTotal=$d/mem_info_vram_total"
                [ -r "$d/tile0/physical_vram_size_bytes" ] && echo "gpuTotal=$d/tile0/physical_vram_size_bytes"
                for f in "$card/gt/gt0/rps_act_freq_mhz" "$d/tile0/gt0/freq0/act_freq" "$card/gt_act_freq_mhz"; do
                    [ -r "$f" ] && { echo "gpuFreqAct=$f"; break; }
                done
                for f in "$card/gt/gt0/rps_cur_freq_mhz" "$d/tile0/gt0/freq0/cur_freq" "$card/gt_cur_freq_mhz"; do
                    [ -r "$f" ] && { echo "gpuFreqCur=$f"; break; }
                done
            fi
        `]
        stdout: StdioCollector {
            onStreamFinished: {
                const s = {}
                for (const l of text.split("\n")) {
                    const i = l.indexOf("=")
                    if (i > 0 && !s[l.slice(0, i)]) s[l.slice(0, i)] = l.slice(i + 1)
                }
                root.sensors = s
                root.sampleGpuFdinfo()
            }
        }
    }

    component Reader: FileView { printErrors: false }
    component SensorReader: Reader {
        property string key
        property real scale: 1
        path: root.sensors[key] ?? ""
        onLoaded: root[key] = (parseInt(text()) || 0) / scale
    }

    property real _total: 0
    property real _idle: 0
    Reader {
        id: stat
        path: "/proc/stat"
        onLoaded: {
            const f = text().slice(0, text().indexOf("\n")).trim().split(/\s+/).slice(1, 9).map(Number)
            const total = f.reduce((a, b) => a + b, 0), idle = f[3] + f[4]
            const dt = total - root._total, di = idle - root._idle
            if (root._total > 0 && dt > 0) {
                root.cpu = (dt - di) / dt * 100
                root.cpuHist = root.push(root.cpuHist, root.cpu)
            }
            root._total = total; root._idle = idle
        }
    }
    Reader {
        id: mem
        path: "/proc/meminfo"
        onLoaded: {
            const m = {}
            for (const l of text().split("\n")) {
                const p = l.split(/:\s+/)
                if (p.length === 2) m[p[0]] = parseInt(p[1]) * 1024
            }
            root.memTotal = m.MemTotal || 0
            root.memUsed = (m.MemTotal || 0) - (m.MemAvailable || 0)
            root.memAvail = m.MemAvailable || 0
            root.memCached = (m.Cached || 0) + (m.Buffers || 0) + (m.SReclaimable || 0)
            root.swapTotal = m.SwapTotal || 0
            root.swapUsed = (m.SwapTotal || 0) - (m.SwapFree || 0)
            root.memHist = root.push(root.memHist, root.memTotal > 0 ? root.memUsed / root.memTotal * 100 : 0)
        }
    }
    property real _rx: -1
    property real _tx: -1
    property real _netAt: 0
    Reader {
        id: net
        path: "/proc/net/dev"
        onLoaded: {
            let r = 0, t = 0
            for (const l of text().split("\n").slice(2)) {
                const i = l.indexOf(":")
                if (i < 0) continue
                const name = l.slice(0, i).trim()
                if (!/^(en|eth|wl|ww|usb)/.test(name)) continue
                const f = l.slice(i + 1).trim().split(/\s+/)
                r += Number(f[0]); t += Number(f[8])
            }
            const now = Date.now()
            if (root._rx >= 0 && now > root._netAt) {
                const s = (now - root._netAt) / 1000
                root.rx = Math.max(0, (r - root._rx) / s)
                root.tx = Math.max(0, (t - root._tx) / s)
                root.rxHist = root.push(root.rxHist, root.rx)
                root.txHist = root.push(root.txHist, root.tx)
            }
            root._rx = r; root._tx = t; root._netAt = now
        }
    }
    SensorReader { id: cpuTemp; key: "temp"; scale: 1000 }
    SensorReader { id: gpuTempR; key: "gpuTemp"; scale: 1000 }
    SensorReader { id: nvmeTempR; key: "nvmeTemp"; scale: 1000; path: root.sensors.nvme ?? "" }
    Reader {
        id: gpuBusy
        path: root.sensors.gpuBusy ?? ""
        onLoaded: {
            const v = parseInt(text())
            if (!isNaN(v)) {
                root.gpu = Math.max(0, Math.min(100, v))
                root.gpuAvailable = true
                root.gpuHist = root.push(root.gpuHist, root.gpu)
            }
        }
    }
    SensorReader { id: gpuUsedR; key: "gpuUsed" }
    SensorReader { key: "gpuTotal" }
    SensorReader { id: gpuFreqActR; key: "_gpuFreqAct"; path: root.sensors.gpuFreqAct ?? "" }
    SensorReader { id: gpuFreqCurR; key: "_gpuFreqCur"; path: root.sensors.gpuFreqCur ?? "" }

    // Unprivileged DRM fdinfo fallback for drivers without sysfs gpu_busy_percent (Intel i915 & xe).
    property var _gpuPrevE: ({})
    property var _gpuPrevC: ({})
    property real _gpuAt: 0
    property int _gpuTick: 0
    Process {
        id: gpuFdinfo
        command: ["sh", "-c", `
            find /proc/[0-9]*/fd -maxdepth 1 -lname '/dev/dri/*' 2>/dev/null | awk -v pdev="$1" '
                function to_bytes(v, u) {
                    if (u == "KiB") return v * 1024
                    if (u == "MiB") return v * 1048576
                    if (u == "GiB") return v * 1073741824
                    return v
                }
                {
                    f = $0
                    sub(/\\/fd\\//, "/fdinfo/", f)
                    seen = 0; cid = ""; cp = ""; mv = 0; ms = 0
                    delete eng; delete cyc; delete tot; delete cap
                    while ((getline line < f) > 0) {
                        n = split(line, a, /[ \\t]+/)
                        if (n < 2) continue
                        k = a[1]
                        if (k == "drm-driver:") seen = 1
                        else if (k == "drm-client-id:") cid = a[2]
                        else if (k == "drm-pdev:") cp = a[2]
                        else if (index(k, "drm-engine-capacity-") == 1) {
                            e = substr(k, 21); sub(/:$/, "", e); cap[e] = a[2] + 0
                        } else if (index(k, "drm-engine-") == 1) {
                            e = substr(k, 12); sub(/:$/, "", e); eng[e] = a[2] + 0
                        } else if (index(k, "drm-cycles-") == 1) {
                            e = substr(k, 12); sub(/:$/, "", e); cyc[e] = a[2] + 0
                        } else if (index(k, "drm-total-cycles-") == 1) {
                            e = substr(k, 18); sub(/:$/, "", e); tot[e] = a[2] + 0
                        } else if (k ~ /^drm-resident-(vram|local)/) {
                            mv += to_bytes(a[2] + 0, a[3])
                        } else if (k ~ /^drm-resident-(system|gtt)/) {
                            ms += to_bytes(a[2] + 0, a[3])
                        }
                    }
                    close(f)
                    if (!seen || cid == "" || (pdev != "" && cp != "" && cp != pdev)) next
                    ck = cp ":" cid
                    if (ck in done) next
                    done[ck] = 1
                    vram += mv; sysm += ms
                    for (e in eng) printf "E\\t%s\\t%s\\t%.0f\\t%d\\n", ck, e, eng[e], (e in cap ? cap[e] : 1)
                    for (e in cyc) if (e in tot) printf "C\\t%s\\t%s\\t%.0f\\t%.0f\\t%d\\n", ck, e, cyc[e], tot[e], (e in cap ? cap[e] : 1)
                }
                END { printf "M\\t%.0f\\t%.0f\\n", vram, sysm }
            '
        `, "_", root.sensors.gpuPdev ?? ""]
        stdout: StdioCollector {
            onStreamFinished: {
                const now = Date.now()
                const curE = {}, curC = {}
                let vram = 0, sysm = 0, hasEngines = false
                for (const l of text.trim().split("\n")) {
                    const p = l.split("\t")
                    if (p[0] === "E" && p.length >= 5) {
                        hasEngines = true
                        curE[p[1] + "|" + p[2]] = { eng: p[2], val: Number(p[3]) || 0, cap: Math.max(1, Number(p[4]) || 1) }
                    } else if (p[0] === "C" && p.length >= 6) {
                        hasEngines = true
                        curC[p[1] + "|" + p[2]] = { eng: p[2], cyc: Number(p[3]) || 0, tot: Number(p[4]) || 0, cap: Math.max(1, Number(p[5]) || 1) }
                    } else if (p[0] === "M" && p.length >= 3) {
                        vram = Number(p[1]) || 0
                        sysm = Number(p[2]) || 0
                    }
                }
                if (!root.sensors.gpuUsed && (vram > 0 || sysm > 0))
                    root.gpuUsed = root.gpuTotal > 0 ? vram : (vram > 0 ? vram : sysm)
                // xe reports cycle counters. Only show load once a client's
                // total cycles have advanced across two samples.
                let pct = -1
                if (hasEngines && root._gpuAt > 0 && now > root._gpuAt) {
                    const dtNs = (now - root._gpuAt) * 1e6
                    const engNs = {}, engCap = {}
                    for (const k in curE) {
                        const prev = root._gpuPrevE[k]
                        if (!prev || curE[k].val < prev.val) continue
                        const e = curE[k].eng
                        engNs[e] = (engNs[e] || 0) + Math.max(0, curE[k].val - prev.val)
                        engCap[e] = curE[k].cap
                    }
                    const cycSum = {}, cycTot = {}, cycCap = {}
                    for (const k in curC) {
                        const prev = root._gpuPrevC[k]
                        if (!prev || curC[k].tot <= prev.tot || curC[k].cyc < prev.cyc) continue
                        const e = curC[k].eng
                        cycSum[e] = (cycSum[e] || 0) + Math.max(0, curC[k].cyc - prev.cyc)
                        cycTot[e] = Math.max(cycTot[e] || 0, Math.max(0, curC[k].tot - prev.tot))
                        cycCap[e] = curC[k].cap
                    }
                    for (const e in engNs) pct = Math.max(pct, engNs[e] / (dtNs * engCap[e]) * 100)
                    for (const e in cycSum) pct = Math.max(pct, cycSum[e] / (cycTot[e] * cycCap[e]) * 100)
                }
                root.gpuAvailable = pct >= 0
                if (root.gpuAvailable) {
                    root.gpu = Math.min(100, pct)
                    root.gpuHist = root.push(root.gpuHist, root.gpu)
                }
                root._gpuPrevE = curE
                root._gpuPrevC = curC
                root._gpuAt = hasEngines ? now : 0
            }
        }
    }
    function sampleGpuFdinfo() {
        if (!root.sensors.gpuBusy && !root.sensors.gpuStats && root.sensors.gpuPdev && !gpuFdinfo.running)
            gpuFdinfo.running = true
    }
    property real _gpuBusyPrev: -1
    property real _gpuBusyAt: 0
    Reader {
        id: gpuStatsR
        path: root.sensors.gpuStats ?? ""
        onLoaded: {
            let valid = false, found = false, util = 0, busyNs = -1
            for (const l of text().split("\n")) {
                const p = l.trim().split(/\s+/)
                if (p[0] === "utilisation_status") valid = p[1] === "valid"
                else if (p[0] === "util_tiler_percent" || p[0] === "util_renderer_percent" || p[0] === "util_device_percent") {
                    const v = parseInt(p[1])
                    if (!isNaN(v)) { found = true; util = Math.max(util, v) }
                } else if (p[0] === "busy_ns") {
                    const v = parseFloat(p[1])
                    if (!isNaN(v)) busyNs = v
                }
            }
            if (valid && found) {
                root.gpu = Math.max(0, Math.min(100, util))
                root.gpuAvailable = true
                root.gpuHist = root.push(root.gpuHist, root.gpu)
            } else if (busyNs >= 0) {
                // Firmware reports stale utilisation while the GPU is gated;
                // the busy counter still works, so derive load from its delta.
                const now = Date.now()
                if (root._gpuBusyPrev >= 0 && busyNs >= root._gpuBusyPrev && root._gpuBusyAt > 0 && now > root._gpuBusyAt) {
                    const pct = (busyNs - root._gpuBusyPrev) / ((now - root._gpuBusyAt) * 1e6) * 100
                    root.gpu = Math.max(0, Math.min(100, pct))
                    root.gpuAvailable = true
                    root.gpuHist = root.push(root.gpuHist, root.gpu)
                }
                root._gpuBusyPrev = busyNs
                root._gpuBusyAt = now
            }
        }
    }

    Timer {
        interval: root.interval; repeat: true; triggeredOnStart: true
        running: root.sampling && (root.watched || !Niri.fullscreen)     // nobody sees the bar behind a fullscreen app
        onTriggered: {
            // the closed bar only shows network speed and temperature
            net.reload()
            if (cpuTemp.path !== "") cpuTemp.reload()
            if (root.watched) {
                stat.reload(); mem.reload()
                loadavg.reload()
                for (const r of [gpuTempR, nvmeTempR, gpuBusy, gpuUsedR, gpuFreqActR, gpuFreqCurR, gpuStatsR])
                    if (r.path !== "") r.reload()
                root._gpuTick = (root._gpuTick + 1) % 3
                if (root._gpuTick === 0) root.sampleGpuFdinfo()
            }
        }
    }
    onSamplingChanged: if (sampling) { _rx = -1; _total = 0; _gpuAt = 0; _gpuBusyPrev = -1; _gpuBusyAt = 0; _gpuPrevE = ({}); _gpuPrevC = ({}) }

    Reader {
        id: loadavg
        path: "/proc/loadavg"
        onLoaded: root.load = text().split(" ").slice(0, 3).join("  ")
    }
    Reader {
        id: up
        path: "/proc/uptime"
        onLoaded: {
            const s = parseFloat(text()) || 0
            const d = Math.floor(s / 86400), h = Math.floor(s % 86400 / 3600), m = Math.floor(s % 3600 / 60)
            root.uptime = (d > 0 ? d + "d " : "") + (h > 0 ? h + "h " : "") + m + "m"
        }
    }
    Process {
        id: df
        command: ["df", "-B1", "--output=source,target,size,used,pcent", "-x", "tmpfs", "-x", "devtmpfs", "-x", "efivarfs", "-x", "overlay", "-x", "fuse.portal"]
        stdout: StdioCollector {
            onStreamFinished: {
                const seenSrc = {}
                root.disks = text.trim().split("\n").slice(1).map(l => {
                    const p = l.trim().split(/\s+/)
                    const src = p[0]
                    const pct = parseInt(p[p.length - 1])
                    const used = parseFloat(p[p.length - 2]), size = parseFloat(p[p.length - 3])
                    const mount = p.slice(1, p.length - 3).join(" ")
                    return { src, mount, size, used, pct }
                }).filter(d => {
                    if (d.mount === "/boot" || d.mount.startsWith("/nix/store")) return false
                    if (d.src.startsWith("/") && seenSrc[d.src]) return false
                    seenSrc[d.src] = true
                    return true
                })
            }
        }
    }
    Timer { id: quick; interval: 250; onTriggered: stat.reload() }      // second sample, so CPU shows at once
    function refreshSlow() { df.running = true; up.reload() }
    Timer {
        interval: root.watched ? 30000 : Power.frugal ? 300000 : 60000
        running: root.sampling; repeat: true; triggeredOnStart: true
        onTriggered: root.refreshSlow()
    }
    onWatchedChanged: if (watched) {
        _total = 0; stat.reload(); mem.reload(); quick.restart()
        loadavg.reload()
        for (const r of [gpuTempR, nvmeTempR, gpuBusy, gpuUsedR, gpuFreqActR, gpuFreqCurR, gpuStatsR])
            if (r.path !== "") r.reload()
        refreshSlow()
        sampleGpuFdinfo()
    }
}
