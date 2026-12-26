import Quickshell
import Quickshell.Hyprland
import qs.services

// Keys Hyprland hands straight to the shell (hl.dsp.global in hyprland.lua).
// `qs ipc call` works too, but starts a whole Qt process (~40 ms) per press.
Scope {
    component Key: GlobalShortcut { appid: "quickshell" }

    Key { name: "launcher"; description: "App launcher"; onPressed: Launcher.fromKeyboard().toggle() }
    Key { name: "control"; description: "Control center"; onPressed: Launcher.fromKeyboard().toggleControl() }
    Key { name: "sidebar"; description: "Sidebar"; onPressed: Launcher.fromKeyboard().toggleSidebar() }
    Key { name: "session"; description: "Session menu"; onPressed: Launcher.fromKeyboard().toggleSession() }
    Key { name: "clipboard"; description: "Clipboard history"; onPressed: Launcher.fromKeyboard().openWith("/clip ") }
    Key { name: "notifications"; description: "Notifications"; onPressed: Launcher.fromKeyboard().toggleNotifs(0) }
    Key { name: "overview"; description: "All windows"; onPressed: Launcher.fromKeyboard().toggleOverview() }
    Key { name: "switcher"; description: "Next window (Alt+Tab)"; onPressed: Launcher.fromKeyboard().switcher() }
    Key {   // Alt let go: bound on release, which arrives as `released`
        name: "switcher-commit"; description: "Switch to the selected window"
        onPressed: if (Launcher.switching) Launcher.switchCommit()
        onReleased: if (Launcher.switching) Launcher.switchCommit()
    }
    Key { name: "lock"; description: "Lock the screen"; onPressed: Lock.lock() }
    Key { name: "brightness-up"; description: "Brightness up"; onPressed: Brightness.step(true) }
    Key { name: "brightness-down"; description: "Brightness down"; onPressed: Brightness.step(false) }
    Key { name: "kbdlight-up"; description: "Keyboard light up"; onPressed: KbdLight.step(true) }
    Key { name: "kbdlight-down"; description: "Keyboard light down"; onPressed: KbdLight.step(false) }
}
