pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.services

// Compositor state for the shell. Mirrors niri's `niri msg -j event-stream`,
// or Hyprland's event and command sockets when running under Hyprland, in the
// same shape so the rest of the shell doesn't care which one it is.
Singleton {
    id: root

    readonly property string hyprSig: Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") ?? ""
    readonly property bool hyprland: hyprSig !== ""
    readonly property string name: hyprland ? "Hyprland" : "niri"

    property var windows: []          // [{id, title, app_id, workspace_id, is_focused, is_floating}]
    property var workspaces: []       // [{id, idx, name, output, is_active, is_focused}]
    property real focusedWindow: -1
    property var layoutNames: []
    property var outputs: []          // Hyprland only: [{name, x, y, width, height, id, focused}] in logical px
    property int layoutIdx: 0
    readonly property string layout: layoutNames.length > layoutIdx ? shortLayout(layoutNames[layoutIdx]) : ""

    readonly property string focusedOutput: workspaces.find(w => w.is_focused)?.output ?? ""
    property var wsApps: ({})
    property string _wsSig: ""
    property string _winSig: ""
    property string _spacesSig: ""

    property var _win: ({})
    readonly property bool fullscreen: windows.find(w => w.id === focusedWindow)?.fullscreen ?? false
    property string hostname: "nixos"
    Process { running: true; command: ["hostname"]; stdout: StdioCollector { onStreamFinished: root.hostname = text.trim() } }

    readonly property var _layoutCodes: ({ "us": "English (US)", "tr": "Turkish", "de": "German", "fr": "French" })

    function shortLayout(name) {
        const map = { "English (US)": "us", "Turkish": "tr", "German": "de", "French": "fr" }
        if (map[name]) return map[name]
        return name.slice(0, 2).toLowerCase()
    }

    function _publish() {
        const arr = Object.values(_win)
        arr.sort((a, b) => a.id - b.id)
        const winSig = JSON.stringify(arr)
        if (winSig === _winSig) return
        _winSig = winSig
        windows = arr
        const m = {}
        for (const w of arr) {
            if (!w.app_id) continue
            const l = m[w.workspace_id] = m[w.workspace_id] || []
            if (l.length < 4 && l.indexOf(w.app_id) < 0) l.push(w.app_id)
        }
        const sig = JSON.stringify(m)
        if (sig !== _wsSig) { _wsSig = sig; wsApps = m }
    }

    // ---------------- actions (niri action names, translated for Hyprland) ----------------

    function _addr(id) { return "address:0x" + Number(id).toString(16) }
    function _flag(args, flag) { const i = args.indexOf(flag); return i >= 0 ? args[i + 1] : undefined }
    function hypr(lua) { Quickshell.execDetached(["hyprctl", "dispatch", lua]) }
    function hyprEval(lua) { Quickshell.execDetached(["hyprctl", "eval", lua]) }
    function _win_(args, flag) { const id = _flag(args, flag); return id !== undefined ? ", window = \"" + _addr(id) + "\"" : "" }

    function action(...args) {
        if (!hyprland) { Quickshell.execDetached(["niri", "msg", "action", ...args]); return }
        const a = args[0]
        const last = args[args.length - 1]
        switch (a) {
        case "focus-window": hypr(`hl.dsp.focus({ window = "${_addr(_flag(args, "--id"))}" })`); break
        case "close-window": hypr(`hl.dsp.window.close({ ${_win_(args, "--id").slice(2)} })`); break
        case "switch-layout": Quickshell.execDetached(["hyprctl", "switchxkblayout", "all", String(last)]); break
        case "focus-workspace": hypr(`hl.dsp.focus({ workspace = ${Number(last)} })`); break
        case "focus-workspace-up": hypr(`hl.dsp.focus({ workspace = "r-1" })`); break
        case "focus-workspace-down": hypr(`hl.dsp.focus({ workspace = "r+1" })`); break
        case "fullscreen-window": hypr(`hl.dsp.window.fullscreen({ mode = "fullscreen"${_win_(args, "--id")} })`); break
        case "maximize-column": hypr(`hl.dsp.window.fullscreen({ mode = "maximized" })`); break
        case "toggle-window-floating": hypr(`hl.dsp.window.float({ action = "toggle"${_win_(args, "--id")} })`); break
        case "center-column": hypr(`hl.dsp.layout("center")`); break
        case "move-window-to-workspace": hypr(`hl.dsp.window.move({ workspace = ${Number(last)}, follow = ${_flag(args, "--focus") !== "false"}${_win_(args, "--window-id")} })`); break
        case "quit": hypr(`hl.dsp.exit()`); break
        case "power-off-monitors": hypr(`hl.dsp.dpms({ action = "off" })`); break
        case "power-on-monitors": hypr(`hl.dsp.dpms({ action = "on" })`); break
        default: console.log("Niri.action: no Hyprland mapping for", a)
        }
    }
    function focusWindow(id) { action("focus-window", "--id", String(id)) }
    function closeWindow(id) { action("close-window", "--id", String(id)) }
    function nextLayout() { action("switch-layout", "next") }
    function focusWorkspace(idx) { action("focus-workspace", String(idx)) }
    function quit() { action("quit", "--skip-confirmation") }
    function powerOffMonitors() { action("power-off-monitors") }
    function powerOnMonitors() { action("power-on-monitors") }
    function screenshotWindow() {
        if (!hyprland) { action("screenshot-window"); return }
        Quickshell.execDetached(["sh", "-c", "mkdir -p ~/Pictures/Screenshots; f=~/Pictures/Screenshots/\"$(date '+%Y-%m-%d %H-%M-%S')\".png; g=$(hyprctl activewindow | awk '$1==\"at:\"{a=$2} $1==\"size:\"{s=$2} END{sub(\",\",\"x\",s); print a\" \"s}'); grim -g \"$g\" \"$f\" && wl-copy < \"$f\" && qs ipc call shot thumb \"$f\""])
    }
    function screenshotScreen() {
        if (!hyprland) { action("screenshot-screen"); return }
        Quickshell.execDetached(["sh", "-c", "mkdir -p ~/Pictures/Screenshots; f=~/Pictures/Screenshots/\"$(date '+%Y-%m-%d %H-%M-%S')\".png; grim -o \"" + focusedOutput + "\" \"$f\" && wl-copy < \"$f\" && qs ipc call shot thumb \"$f\""])
    }

    // ---------------- niri ----------------

    function _handle(ev) {
        if (ev.WorkspacesChanged) {
            const ws = ev.WorkspacesChanged.workspaces.slice()
            ws.sort((a, b) => a.idx - b.idx)
            workspaces = ws
        } else if (ev.WorkspaceActivated) {
            const {id, focused} = ev.WorkspaceActivated
            const out = workspaces.find(w => w.id === id)?.output
            workspaces = workspaces.map(w => {
                const o = Object.assign({}, w)
                if (w.output === out) o.is_active = (w.id === id)
                if (focused) o.is_focused = (w.id === id)
                return o
            })
        } else if (ev.WindowsChanged) {
            const m = {}
            for (const w of ev.WindowsChanged.windows) { m[w.id] = w; if (w.is_focused) focusedWindow = w.id }
            _win = m; _publish()
        } else if (ev.WindowOpenedOrChanged) {
            const w = ev.WindowOpenedOrChanged.window
            _win[w.id] = w
            if (w.is_focused) focusedWindow = w.id
            _publish()
        } else if (ev.WindowClosed) {
            delete _win[ev.WindowClosed.id]
            if (focusedWindow === ev.WindowClosed.id) focusedWindow = -1
            _publish()
        } else if (ev.WindowFocusChanged) {
            const id = ev.WindowFocusChanged.id
            focusedWindow = id === null ? -1 : id
            for (const k in _win) _win[k].is_focused = (_win[k].id === id)
            _publish()
        } else if (ev.KeyboardLayoutsChanged) {
            layoutNames = ev.KeyboardLayoutsChanged.keyboard_layouts.names
            layoutIdx = ev.KeyboardLayoutsChanged.keyboard_layouts.current_idx
        } else if (ev.KeyboardLayoutSwitched) {
            layoutIdx = ev.KeyboardLayoutSwitched.idx
        }
    }

    Process {
        id: stream
        running: !root.hyprland
        command: ["niri", "msg", "-j", "event-stream"]
        stdout: SplitParser {
            onRead: data => {
                try { root._handle(JSON.parse(data)) } catch (e) { console.log("niri event parse:", e, data) }
            }
        }
        onExited: if (!root.hyprland) restart.start()
    }
    Timer { id: restart; interval: 2000; onTriggered: stream.running = true }

    // ---------------- Hyprland ----------------

    function _applyHypr(s) {
        const active = s.a && s.a.address ? parseInt(s.a.address, 16) : -1
        const m = {}
        for (const c of s.c ?? []) {
            if (!c.mapped || !c.workspace || c.workspace.id < 0) continue
            const id = parseInt(c.address, 16)
            m[id] = { id, title: c.title, app_id: c.class || c.initialClass, workspace_id: c.workspace.id, is_focused: id === active, is_floating: c.floating, fullscreen: (c.fullscreen & 2) !== 0, at: c.at, size: c.size, monitor: c.monitor, focus_history: c.focusHistoryID }
        }
        focusedWindow = active
        _win = m
        _publish()

        const mons = s.m ?? []
        const outs = mons.filter(o => !o.disabled).map(o => ({ name: o.name, x: o.x, y: o.y, width: o.width / o.scale, height: o.height / o.scale, id: o.id, focused: o.focused }))
        if (JSON.stringify(outs) !== JSON.stringify(outputs)) outputs = outs
        const real = (s.w ?? []).filter(w => w.id > 0).sort((a, b) => a.id - b.id).map(w => {
            const mon = mons.find(x => x.name === w.monitor)
            const isActive = mon ? mon.activeWorkspace.id === w.id : false
            return { id: w.id, idx: w.id, name: w.name === String(w.id) ? "" : w.name, output: w.monitor, is_active: isActive, is_focused: isActive && mon.focused, windows: w.windows }
        })
        let next = real.reduce((n, w) => Math.max(n, w.id), 0)
        const blanks = []
        for (const o of outputs) {
            const mine = real.filter(w => w.output === o.name)
            const last = mine[mine.length - 1]
            if (!last || last.windows > 0) {
                next += 1
                blanks.push({ id: next, idx: next, name: "", output: o.name, is_active: false, is_focused: false, windows: 0 })
            }
        }
        // only publish real changes: the pills are rebuilt on every assignment
        const spaces = real.concat(blanks), spacesSig = JSON.stringify(spaces)
        if (spacesSig !== _spacesSig) { _spacesSig = spacesSig; workspaces = spaces }

        const kbs = s.d?.keyboards ?? []
        const kb = kbs.find(k => k.main) ?? kbs.find(k => k.layout && k.layout.indexOf(",") >= 0) ?? kbs[0]
        if (kb) {
            const names = kb.layout.split(",").map(c => _layoutCodes[c.trim()] ?? c.trim())
            if (JSON.stringify(names) !== JSON.stringify(layoutNames)) layoutNames = names
            const i = kb.active_layout_index ?? names.indexOf(kb.active_keymap)
            layoutIdx = i >= 0 ? i : 0
        }
    }

    // One batched request on Hyprland's command socket, instead of a shell and
    // a hyprctl per query (~46 ms of CPU) on every focus change.
    property bool _refreshPending: false
    property bool _wantDevices: true
    property bool _queryDevices: false
    property bool _queryBusy: false
    property string _queryData: ""
    function _refreshHypr(withDevices) {
        if (withDevices) _wantDevices = true
        if (_queryBusy || hyprQuery.connected) { _refreshPending = true; return }
        _queryBusy = true
        _queryDevices = _wantDevices
        _wantDevices = false
        _queryData = ""
        queryGuard.restart()
        hyprQuery.connected = true
    }
    // Complete once every reply parses. Hang up first then: letting Hyprland
    // close the socket makes Quickshell log an error for each query.
    function _queryRead(data) {
        _queryData += data
        const p = _queryData.split("\n\n\n")
        if (p.length < (_queryDevices ? 5 : 4)) return
        let r
        try { r = p.map(x => JSON.parse(x)) } catch (e) { return }
        _queryDone(r)
        hyprQuery.connected = false
    }
    function _queryDone(r) {
        if (!_queryBusy) return
        _queryBusy = false
        queryGuard.stop()
        _queryData = ""
        if (r) _applyHypr({ c: r[0], w: r[1], m: r[2], a: r[3], d: r[4] })
        else {
            if (_queryDevices) _wantDevices = true
            console.log("hyprland state query failed")
        }
    }
    Socket {
        id: hyprQuery
        path: hyprEvents.path.replace(".socket2.sock", ".socket.sock")
        parser: SplitParser { splitMarker: ""; onRead: data => root._queryRead(data) }
        onConnectedChanged: {
            if (connected) {
                write("[[BATCH]]j/clients;j/workspaces;j/monitors;j/activewindow" + (root._queryDevices ? ";j/devices" : ""))
                flush()
            } else {
                root._queryDone(null)
                if (root._refreshPending) { root._refreshPending = false; hyprDebounce.start() }
            }
        }
    }
    Timer { id: queryGuard; interval: 1000; onTriggered: { root._queryDone(null); hyprQuery.connected = false } }
    // Not restarted by later events, so a burst can't hold the update back.
    Timer { id: hyprDebounce; interval: 20; onTriggered: root._refreshHypr(false) }

    // Titles can change many times a second (terminal spinners); batch them.
    property var _titles: ({})
    function _updateTitle(addrHex, title) {
        const id = parseInt(addrHex, 16)
        if (!_win[id] || _win[id].title === title) { delete _titles[id]; return }
        _titles[id] = title
        if (!titleTimer.running) titleTimer.start()
    }
    Timer {
        id: titleTimer
        interval: Power.eco ? 1000 : 200
        onTriggered: {
            let changed = false
            for (const id in root._titles) {
                const w = root._win[id]
                if (!w) continue
                root._win[id] = Object.assign({}, w, { title: root._titles[id] })
                changed = true
            }
            root._titles = {}
            if (changed) root._publish()
        }
    }

    Socket {
        id: hyprEvents
        path: root.hyprland ? (Quickshell.env("XDG_RUNTIME_DIR") + "/hypr/" + root.hyprSig + "/.socket2.sock") : ""
        connected: root.hyprland
        parser: SplitParser {
            onRead: line => {
                const i = line.indexOf(">>")
                const ev = i > 0 ? line.slice(0, i) : line
                const payload = i > 0 ? line.slice(i + 2) : ""
                if (ev === "activelayout") { root._wantDevices = true; hyprDebounce.start(); return }
                if (ev === "windowtitlev2") {
                    const c = payload.indexOf(",")
                    if (c > 0) root._updateTitle(payload.slice(0, c), payload.slice(c + 1))
                    return
                }
                if (ev === "windowtitle") return
                switch (ev) {
                case "workspace": case "workspacev2": case "focusedmon": case "focusedmonv2":
                case "activewindow": case "activewindowv2": case "openwindow": case "closewindow":
                case "movewindow": case "movewindowv2":
                case "changefloatingmode": case "fullscreen": case "monitoradded": case "monitorremoved":
                case "createworkspace": case "createworkspacev2": case "destroyworkspace": case "destroyworkspacev2":
                case "renameworkspace": case "moveworkspace": case "moveworkspacev2":
                    hyprDebounce.start()
                    break
                }
            }
        }
        onConnectedChanged: if (root.hyprland && !connected) hyprReconnect.start()
    }
    Timer { id: hyprReconnect; interval: 2000; onTriggered: { hyprEvents.connected = true; root._refreshHypr(true) } }

    Component.onCompleted: if (hyprland) _refreshHypr(true)
}
