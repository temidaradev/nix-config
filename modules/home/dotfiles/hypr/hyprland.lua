local home  = os.getenv("HOME")
local state = home .. "/.local/state/quickshell"

local function readFile(path)
    local f = io.open(path)
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
end

local hostname = (readFile("/proc/sys/kernel/hostname") or ""):match("%S+")

local function lidClosed()
    local s = readFile("/proc/acpi/button/lid/LID/state")
    return s ~= nil and s:find("closed") ~= nil
end

local steins = (readFile(state .. "/theme") or ""):find("steinsgate") ~= nil

local border = {}
for l in (readFile(state .. "/border") or ""):gmatch("%x%x%x%x%x%x") do border[#border + 1] = l end
local activeBorder   = border[1] and ("rgba(" .. border[1] .. "ff)") or "rgba(3daee9ff)"
local inactiveBorder = border[2] and ("rgba(" .. border[2] .. "ff)") or "rgba(404448ff)"

------------------
---- MONITORS ----
------------------

hl.monitor({ output = "", mode = "highrr", position = "auto", scale = 1 })

if lidClosed() then
    hl.monitor({ output = "eDP-1", disabled = true })
else
    hl.monitor({ output = "eDP-1", mode = "1920x1200@60", position = "0x0", scale = 1 })
end

hl.monitor({
    output   = "desc:GIGA-BYTE TECHNOLOGY CO. LTD. GS27QA 0x01010101",
    mode     = "2560x1440@143.97",
    position = "auto-right",
    scale    = 1,
})

hl.monitor({ output = "DP-3", mode = "2560x1440@180", position = "auto", scale = 1, vrr = 2 })

-------------------
---- AUTOSTART ----
-------------------

hl.on("hyprland.start", function()
    hl.exec_cmd("niri-polkit-agent")
    hl.exec_cmd("niri-gtk-settings")
    hl.exec_cmd("shell-theme apply")
    hl.exec_cmd("wl-paste --type text --watch shell-clipboard-store")
    hl.exec_cmd("wl-paste --type image --watch shell-clipboard-store")
end)

hl.env("XCURSOR_THEME", "Bibata-Modern-Classic")
hl.env("XCURSOR_SIZE", "32")
hl.env("HYPRCURSOR_THEME", "Bibata-Modern-Classic")
hl.env("HYPRCURSOR_SIZE", "32")
hl.env("QT_QPA_PLATFORM", "wayland")
hl.env("QT_QPA_PLATFORMTHEME", "kde")
hl.env("ELECTRON_OZONE_PLATFORM_HINT", "auto")

-----------------------
---- LOOK AND FEEL ----
-----------------------

hl.config({
    general = {
        gaps_in     = 4,
        gaps_out    = 8,
        border_size = 2,
        col = {
            active_border   = steins and { colors = { "rgba(ffc46bff)", "rgba(ff7a1aff)" }, angle = 135 } or activeBorder,
            inactive_border = steins and "rgba(3a2616ff)" or inactiveBorder,
        },
        layout = "scrolling",
    },
    decoration = {
        rounding     = 8,
        dim_inactive = true,
        dim_strength = 0.12,
        shadow = {
            enabled      = true,
            range        = steins and 36 or 30,
            render_power = 3,
            offset       = "0 5",
            color        = steins and 0x18ff6a00 or 0x60000000,
        },
        blur = {
            enabled = false,
        },
    },
    animations = {
        enabled = true,
    },
    scrolling = {
        column_width             = 0.5,
        explicit_column_widths   = "0.33333, 0.5, 0.66667",
        fullscreen_on_one_column = false,
        focus_fit_method         = 1,
        wrap_swapcol             = false,
        wrap_focus               = false,
    },
    group = {
        col = {
            border_active   = steins and "rgba(ff9e2cff)" or activeBorder,
            border_inactive = steins and "rgba(3a2616ff)" or inactiveBorder,
            border_locked_active   = steins and "rgba(ff9e2cff)" or activeBorder,
            border_locked_inactive = steins and "rgba(3a2616ff)" or inactiveBorder,
        },
        groupbar = {
            font_family          = "JetBrainsMono Nerd Font",
            font_size            = 10,
            font_weight_active   = "bold",
            font_weight_inactive = "normal",
            height               = 20,
            indicator_height     = 0,
            gradients            = true,
            rounding             = 3,
            gradient_rounding    = 3,
            gaps_in              = 4,
            gaps_out             = 4,
            text_color           = steins and "rgba(160b03ff)" or "rgba(10131aff)",
            text_color_inactive  = steins and "rgba(a88760ff)" or "rgba(b9bfccff)",
            col = {
                active   = steins and "rgba(ff9e2cff)" or activeBorder,
                inactive = steins and "rgba(1f150cff)" or inactiveBorder,
            },
        },
    },
    misc = {
        disable_hyprland_logo    = true,
        disable_splash_rendering = true,
        force_default_wallpaper  = 0,
    },
    cursor = {
        hide_on_key_press = false,
        hide_on_touch     = true,
    },
    input = {
        kb_layout     = "us,tr",
        kb_options    = "grp:win_space_toggle",
        numlock_by_default = true,
        repeat_delay  = 250,
        repeat_rate   = 50,
        accel_profile = "flat",
        follow_mouse  = 1,
        touchpad = {
            natural_scroll       = true,
            tap_to_click         = true,
            clickfinger_behavior = true,
        },
    },
})

hl.curve("expo", { type = "bezier", points = { {0.16, 1}, {0.3, 1} } })
hl.curve("quad", { type = "bezier", points = { {0.25, 0.46}, {0.45, 0.94} } })
hl.animation({ leaf = "windowsIn",  enabled = true, speed = 1.6, bezier = "expo", style = "popin 90%" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 1.4, bezier = "quad", style = "popin 90%" })
hl.animation({ leaf = "windowsMove", enabled = true, speed = 2.5, bezier = "expo" })
hl.animation({ leaf = "fade",       enabled = true, speed = 2,   bezier = "quad" })
hl.animation({ leaf = "workspaces", enabled = hostname ~= "thinkpad", speed = 2.5, bezier = "expo", style = "slidevert" })

hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })

---------------------
---- WINDOW RULES ----
---------------------

hl.window_rule({
    name  = "float-utilities",
    match = { class = "^(org\\.pulseaudio\\.pavucontrol|qalculate-gtk|polkit-gnome-authentication-agent-1|nm-connection-editor)$" },
    float = true,
})

hl.window_rule({
    name  = "pip",
    match = { title = "^(Picture-in-Picture|Picture in picture)$" },
    float = true,
    pin   = true,
    no_initial_focus = true,
    move  = "monitor_w-window_w-16 monitor_h-window_h-16",
})

hl.window_rule({
    name  = "steam-dialogs",
    match = { class = "^steam$", title = "^(Friends List|Steam Settings|Special Offers|Screenshot Manager|Steam - .*|notificationtoasts.*)$" },
    float = true,
})

hl.window_rule({
    name  = "suppress-maximize-events",
    match = { class = ".*" },
    suppress_event = "maximize",
})

hl.window_rule({
    name  = "fix-xwayland-drags",
    match = { class = "^$", title = "^$", xwayland = true, float = true, fullscreen = false, pin = false },
    no_focus = true,
})

---------------------
---- KEYBINDINGS ----
---------------------

local mod  = "SUPER"
local exec = hl.dsp.exec_cmd
local lay  = hl.dsp.layout
local qs   = "qs ipc call "
local shotDir = "mkdir -p ~/Pictures/Screenshots; f=~/Pictures/Screenshots/\"$(date '+%Y-%m-%d %H-%M-%S')\".png; "
local shotDone = " \"$f\" && wl-copy < \"$f\" && notify-send -i \"$f\" 'Screenshot saved' \"$f\""

hl.bind(mod .. " + T",      exec("ghostty"))
hl.bind(mod .. " + RETURN", exec("ghostty"))
hl.bind(mod .. " + D",      exec(qs .. "launcher toggle"))
hl.bind("ALT + SPACE",      exec(qs .. "launcher toggle"))
hl.bind(mod .. " + A",      exec(qs .. "control toggle"))
hl.bind(mod .. " + S",      exec(qs .. "sidebar toggle"))
hl.bind(mod .. " + E",      exec("dolphin"))
hl.bind(mod .. " + SHIFT + L", exec(qs .. "lock lock"))

local locked = { locked = true }
local lockedRepeat = { locked = true, repeating = true }
hl.bind("XF86AudioRaiseVolume", exec("wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+"), lockedRepeat)
hl.bind("XF86AudioLowerVolume", exec("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"),        lockedRepeat)
hl.bind("XF86AudioMute",        exec("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),       locked)
hl.bind("XF86AudioMicMute",     exec("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"),     locked)
hl.bind("XF86AudioPlay",        exec("playerctl play-pause"), locked)
hl.bind("XF86AudioPause",       exec("playerctl pause"),      locked)
hl.bind("XF86AudioStop",        exec("playerctl stop"),       locked)
hl.bind("XF86AudioNext",        exec("playerctl next"),       locked)
hl.bind("XF86AudioPrev",        exec("playerctl previous"),   locked)
hl.bind("XF86AudioForward",     exec("playerctl position 5+"), locked)
hl.bind("XF86AudioRewind",      exec("playerctl position 5-"), locked)

hl.bind("CTRL + P",            exec("playerctl play-pause"))
hl.bind("CTRL + bracketright", exec("playerctl next"))
hl.bind("CTRL + bracketleft",  exec("playerctl previous"))

hl.bind("XF86MonBrightnessUp",   exec("brightnessctl set 5%+ && " .. qs .. "brightness osd"), lockedRepeat)
hl.bind("XF86MonBrightnessDown", exec("brightnessctl set 5%- && " .. qs .. "brightness osd"), lockedRepeat)
hl.bind("XF86KbdBrightnessUp",   exec("brightnessctl -d tpacpi::kbd_backlight set 1+"), locked)
hl.bind("XF86KbdBrightnessDown", exec("brightnessctl -d tpacpi::kbd_backlight set 1-"), locked)

hl.bind(mod .. " + Q", hl.dsp.window.close())

hl.bind(mod .. " + left",  lay("focus l"))
hl.bind(mod .. " + right", lay("focus r"))
hl.bind(mod .. " + H",     lay("focus l"))
hl.bind(mod .. " + L",     lay("focus r"))
hl.bind(mod .. " + J",     lay("focus d"))
hl.bind(mod .. " + K",     lay("focus u"))
hl.bind(mod .. " + down",  hl.dsp.focus({ workspace = "r+1" }))
hl.bind(mod .. " + up",    hl.dsp.focus({ workspace = "r-1" }))

hl.bind(mod .. " + CTRL + left",  lay("swapcol l"))
hl.bind(mod .. " + CTRL + right", lay("swapcol r"))
hl.bind(mod .. " + CTRL + H",     lay("swapcol l"))
hl.bind(mod .. " + CTRL + L",     lay("swapcol r"))
hl.bind(mod .. " + CTRL + J",     hl.dsp.window.move({ direction = "down" }))
hl.bind(mod .. " + CTRL + K",     hl.dsp.window.move({ direction = "up" }))
hl.bind(mod .. " + CTRL + down",  hl.dsp.window.move({ workspace = "r+1" }))
hl.bind(mod .. " + CTRL + up",    hl.dsp.window.move({ workspace = "r-1" }))

hl.bind(mod .. " + Page_Down",        hl.dsp.focus({ workspace = "r+1" }))
hl.bind(mod .. " + Page_Up",          hl.dsp.focus({ workspace = "r-1" }))
hl.bind(mod .. " + U",                hl.dsp.focus({ workspace = "r+1" }))
hl.bind(mod .. " + I",                hl.dsp.focus({ workspace = "r-1" }))
hl.bind(mod .. " + CTRL + Page_Down", hl.dsp.window.move({ workspace = "r+1" }))
hl.bind(mod .. " + CTRL + Page_Up",   hl.dsp.window.move({ workspace = "r-1" }))
hl.bind(mod .. " + CTRL + U",         hl.dsp.window.move({ workspace = "r+1" }))
hl.bind(mod .. " + CTRL + I",         hl.dsp.window.move({ workspace = "r-1" }))

hl.bind(mod .. " + mouse_down",        hl.dsp.focus({ workspace = "r+1" }))
hl.bind(mod .. " + mouse_up",          hl.dsp.focus({ workspace = "r-1" }))
hl.bind(mod .. " + CTRL + mouse_down", hl.dsp.window.move({ workspace = "r+1" }))
hl.bind(mod .. " + CTRL + mouse_up",   hl.dsp.window.move({ workspace = "r-1" }))

for i = 1, 9 do
    hl.bind(mod .. " + " .. i,          hl.dsp.focus({ workspace = i }))
    hl.bind(mod .. " + CTRL + " .. i,   hl.dsp.window.move({ workspace = i }))
end

hl.bind(mod .. " + TAB", hl.dsp.focus({ workspace = "previous" }))
hl.bind(mod .. " + O", exec(qs .. "overview toggle"))

-- Razer Basilisk thumb trigger, stored as F13 in the mouse (basilisk-thumb.py in the aurora config):
-- hold it and move left / right for the previous / next workspace, click it for
-- all windows. The pointer stays put while the trigger is down, and is only
-- watched then. The MX Master does the same through logid (modules/nixos/hardware/mx-master).
local thumb = nil
local thumbWatch = nil     -- made on first use: a timer created while this file loads crashes Hyprland
local function thumbStep()
    if not thumb then return end
    local now = hl.get_cursor_pos()
    if not now then return end
    local dx, dy = now.x - thumb.x, now.y - thumb.y
    if math.abs(dx) < 0.01 and math.abs(dy) < 0.01 then return end
    thumb.dx, thumb.dy = thumb.dx + dx, thumb.dy + dy
    hl.dispatch(hl.dsp.cursor.move({ x = thumb.x, y = thumb.y }))
    if thumb.done or math.abs(thumb.dx) < 90 or math.abs(thumb.dx) < math.abs(thumb.dy) then return end
    thumb.done = true
    hl.dispatch(hl.dsp.focus({ workspace = thumb.dx > 0 and "r+1" or "r-1" }))
end
hl.bind("code:191", function()
    local at = hl.get_cursor_pos()
    if not at then return end
    thumb = { x = at.x, y = at.y, dx = 0, dy = 0, done = false }
    if thumbWatch then
        thumbWatch:set_enabled(true)
    else
        thumbWatch = hl.timer(thumbStep, { timeout = 4, type = "repeat" })
    end
end)
hl.bind("code:191", function()
    thumbStep()
    if thumbWatch then thumbWatch:set_enabled(false) end
    local click = thumb and not thumb.done and math.abs(thumb.dx) < 40 and math.abs(thumb.dy) < 40
    thumb = nil
    if not click then return end
    hl.dispatch(exec(qs .. "overview toggle"))
end, { release = true })

local function columns()
    local ws = hl.get_active_workspace()
    local cols = {}
    if not ws then return cols end
    for _, w in ipairs(hl.get_workspace_windows(ws)) do
        if w.mapped and not w.floating then cols[#cols + 1] = w end
    end
    table.sort(cols, function(a, b) return a.at.x < b.at.x end)
    return cols
end

local function focusEdge(last)
    return function()
        local cols = columns()
        local w = last and cols[#cols] or cols[1]
        if w then hl.dispatch(hl.dsp.focus({ window = "address:" .. w.address })) end
    end
end

local function moveToEdge(last)
    return function()
        local active = hl.get_active_window()
        if not active or active.floating then return end
        local cols, idx = columns(), 0
        for i, w in ipairs(cols) do if w.address == active.address then idx = i end end
        local steps = last and (#cols - idx) or (idx - 1)
        for _ = 1, steps do hl.dispatch(lay(last and "swapcol r" or "swapcol l")) end
    end
end

hl.bind(mod .. " + Home",        focusEdge(false))
hl.bind(mod .. " + End",         focusEdge(true))
hl.bind(mod .. " + CTRL + Home", moveToEdge(false))
hl.bind(mod .. " + CTRL + End",  moveToEdge(true))

hl.bind(mod .. " + bracketleft",  lay("consume_or_expel prev"))
hl.bind(mod .. " + bracketright", lay("consume_or_expel next"))
hl.bind(mod .. " + comma",        lay("consume"))
hl.bind(mod .. " + period",       lay("expel"))

hl.bind(mod .. " + R",            lay("colresize +conf"))
hl.bind(mod .. " + SHIFT + R",    lay("colresize -conf"))
hl.bind(mod .. " + F",            hl.dsp.window.fullscreen({ mode = "maximized" }))
hl.bind(mod .. " + SHIFT + F",    hl.dsp.window.fullscreen({ mode = "fullscreen" }))
hl.bind(mod .. " + CTRL + F",     lay("fit expand"))
hl.bind(mod .. " + C",            lay("center"))
hl.bind(mod .. " + CTRL + C",     lay("fit visible"))
hl.bind(mod .. " + minus",        lay("colresize -0.1"))
hl.bind(mod .. " + equal",        lay("colresize +0.1"))
hl.bind(mod .. " + SHIFT + minus", hl.dsp.window.resize({ x = 0, y = -80, relative = true }), { repeating = true })
hl.bind(mod .. " + SHIFT + equal", hl.dsp.window.resize({ x = 0, y = 80, relative = true }), { repeating = true })

hl.bind(mod .. " + V", hl.dsp.window.float({ action = "toggle" }))
hl.bind(mod .. " + W", hl.dsp.group.toggle())

hl.bind(mod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true })
hl.bind(mod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

hl.bind("Print",               exec("niri-screenshot"))
hl.bind(mod .. " + SHIFT + S", exec("niri-screenshot"))
hl.bind("CTRL + Print",        exec(shotDir .. "grim -o \"$(hyprctl monitors | awk '/^Monitor/{m=$2} /focused: yes/{print m}')\"" .. shotDone))
hl.bind("ALT + Print",         exec(shotDir .. "grim -g \"$(hyprctl activewindow | awk '$1==\"at:\"{a=$2} $1==\"size:\"{s=$2} END{sub(\",\",\"x\",s); print a\" \"s}')\"" .. shotDone))
hl.bind(mod .. " + SHIFT + G", exec("shell-theme toggle && hyprctl reload"))

hl.bind(mod .. " + SHIFT + E", exec(qs .. "session toggle"))
hl.bind("CTRL + ALT + Delete", exec(qs .. "session toggle"))
hl.bind(mod .. " + SHIFT + P", hl.dsp.dpms({ action = "off" }))

hl.bind("switch:on:Lid Switch",  exec(qs .. "lock lock; hyprctl eval 'hl.monitor({ output = \"eDP-1\", disabled = true })'"), locked)
hl.bind("switch:off:Lid Switch", exec("hyprctl reload"), locked)
