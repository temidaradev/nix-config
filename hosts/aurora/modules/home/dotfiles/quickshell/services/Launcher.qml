pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.services

// Popup state for every bar popup. Only one is open at a time.
// niri binds use: qs ipc call launcher|control|media toggle
Singleton {
    id: root
    property bool open: false            // app drawer
    property bool controlOpen: false
    property bool notchOpen: false
    property int notchPage: 0
    property var notchScreen: null
    property real notchSpan: 0           // current width of the closed notch, wings included
    property var notchSpans: ({})        // per-screen closed notch/island widths
    signal airPodsHudRequested(string mode)

    function setNotchSpan(s, w) {
        if (!s || !s.name) return
        const next = Object.assign({}, notchSpans)
        next[s.name] = w
        notchSpans = next
        if (s === focusedScreen || notchSpan === 0) notchSpan = w
    }
    function notchSpanFor(s) {
        return (s && s.name && notchSpans[s.name]) ? notchSpans[s.name] : notchSpan
    }
    property bool mediaOpen: false
    property bool dashOpen: false
    property real dashAnchorX: 0
    property int dashTab: 0
    property bool wallpaperOpen: false
    property bool sidebarOpen: false
    property string sidebarTab: "home"
    property bool diskOpen: false
    property bool notifOpen: false
    property bool tempOpen: false
    property bool sessionOpen: false
    property bool overviewOpen: false
    property bool switching: false       // the overview is acting as Alt+Tab
    signal switchNext
    property bool dockOpen: false
    property var dockScreen: null
    function showDock(s) { dockScreen = s; dockOpen = true }
    property string query: ""            // text the launcher opens with
    function openWith(q) { closeAll(); query = q; open = true }
    signal switchCommit
    property real notifAnchorX: 0
    property real tempAnchorX: 0
    property real diskAnchorX: 0
    property var trayItem: null          // SystemTrayItem whose menu is open
    property real mediaAnchorX: 0
    property real trayAnchorX: 0
    property string menu: ""
    property real menuAnchorX: 0
    signal locate(string name)

    readonly property var focusedScreen: Quickshell.screens.find(s => s.name === Niri.focusedOutput) ?? Quickshell.screens[0] ?? null
    property var pointerScreen: null
    property var screen: focusedScreen
    property bool _keyboard: false

    function closeAll() {
        open = false; controlOpen = false; mediaOpen = false; dashOpen = false; wallpaperOpen = false; sidebarOpen = false
        notchOpen = false; diskOpen = false; notifOpen = false; tempOpen = false; sessionOpen = false; trayItem = null; menu = ""; closeOverview()
        screen = !_keyboard && pointerScreen ? pointerScreen : focusedScreen
        _keyboard = false
    }
    function closeOthersForNotch() {
        open = false; controlOpen = false; mediaOpen = false; dashOpen = false; wallpaperOpen = false; sidebarOpen = false
        diskOpen = false; notifOpen = false; tempOpen = false; sessionOpen = false; trayItem = null; menu = ""; closeOverview()
    }
    function closeOverview() { overviewOpen = false; switching = false }
    function toggleOverview() { const o = !overviewOpen; closeAll(); overviewOpen = o }
    function switcher() {
        if (overviewOpen) { switchNext(); return }
        closeAll(); switching = true; overviewOpen = true
    }
    function fromKeyboard() { _keyboard = true; return root }

    function toggle() { const o = !open; closeAll(); open = o }
    function show() { closeAll(); open = true }
    function hide() { open = false }
    function toggleControl() { const o = !controlOpen; closeAll(); controlOpen = o }
    function hideControl() { controlOpen = false }
    function toggleMedia(x) { toggleDash(x) }
    function toggleDash(x) { const o = !dashOpen; closeAll(); dashOpen = o; dashAnchorX = x }
    function openNotch(page) {
        const target = !_keyboard && pointerScreen ? pointerScreen : focusedScreen
        const same = notchOpen && notchPage === page && notchScreen === target
        closeAll()
        if (!same) { notchScreen = target; notchPage = page; notchOpen = true }
    }
    function toggleSidebar() { const o = !sidebarOpen; closeAll(); sidebarOpen = o }
    function openSidebar(tab) { closeAll(); sidebarTab = tab; sidebarOpen = true }
    function toggleNotifs(x) { const o = !notifOpen; closeAll(); notifOpen = o; notifAnchorX = x }
    function toggleTemps(x) { const o = !tempOpen; closeAll(); tempOpen = o; tempAnchorX = x }
    function toggleSession() { const o = !sessionOpen; closeAll(); sessionOpen = o }
    function toggleDisks(x) { const o = !diskOpen; closeAll(); diskOpen = o; diskAnchorX = x }
    function toggleWallpaper() { const o = !wallpaperOpen; closeAll(); wallpaperOpen = o }
    function toggleMenu(name, x) { const o = menu !== name; closeAll(); if (o) { menu = name; menuAnchorX = x } }
    function openTrayMenu(item, x) { const same = trayItem === item; closeAll(); if (!same) { trayItem = item; trayAnchorX = x } }

    IpcHandler {
        target: "launcher"
        function toggle(): void { root.fromKeyboard().toggle() }
        function show(): void { root.fromKeyboard().show() }
        function hide(): void { root.hide() }
        function search(text: string): void { root.openWith(text) }
    }
    IpcHandler { target: "media"; function toggle(): void { root.fromKeyboard().toggleMedia(root.focusedScreen ? root.focusedScreen.width / 2 : 0) } }
    IpcHandler {
        target: "control"
        function toggle(): void { root.fromKeyboard().toggleControl() }
        function hide(): void { root.hideControl() }
    }
    IpcHandler { target: "notifications"; function toggle(): void { root.fromKeyboard().toggleNotifs(root.notifAnchorX) } }
    IpcHandler { target: "dock"; function toggle(): void { root.dockOpen ? root.dockOpen = false : root.showDock(root.focusedScreen) } }
    IpcHandler { target: "overview"; function toggle(): void { root.fromKeyboard().toggleOverview() } function next(): void { root.fromKeyboard().switcher() } }
    IpcHandler { target: "session"; function toggle(): void { root.fromKeyboard().toggleSession() } }
    IpcHandler {
        target: "sidebar"
        function toggle(): void { root.fromKeyboard().toggleSidebar() }
        function open(tab: string): void { root.fromKeyboard().openSidebar(tab) }
    }
    IpcHandler { target: "menu"; function toggle(name: string): void { root.fromKeyboard().toggleMenu(name, root.focusedScreen ? root.focusedScreen.width / 2 : 0); if (root.menu === name) root.locate(name) } }
    IpcHandler { target: "dashboard"; function toggle(): void { root.fromKeyboard().toggleDash(root.focusedScreen ? root.focusedScreen.width / 2 : 0) } }
    IpcHandler {
        target: "notch"
        function openAt(page: int): void {
            root.fromKeyboard()
            root.closeOthersForNotch()
            root.notchScreen = root.focusedScreen
            root.notchPage = Math.max(0, Math.min(4, page))
            root.notchOpen = true
        }
        function closeNow(): void { root.notchOpen = false }
        function toggle(): void {
            if (root.notchOpen) {
                root.notchOpen = false
            } else {
                root.fromKeyboard()
                root.closeOthersForNotch()
                root.notchScreen = root.focusedScreen
                root.notchOpen = true
            }
        }
        function go(page: int): void { root.notchPage = Math.max(0, Math.min(4, page)) }
        function airpodsHud(mode: string): void { root.airPodsHudRequested(mode) }
    }
}
