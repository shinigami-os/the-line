-- The Line: Hyprland configuration. Part of The Line: every update replaces this file, don't change it.
-- Square corners, 1px borders, one curve (quartic ease-out) shared with the shell's motion.
-- Your own settings go in ~/.config/the-line/hypr/: monitors.lua, apps.lua (your app keys), custom.lua (loaded last).
-- Settings writes input.lua and keys.lua there (from config.json); see ~/.config/the-line/README.md.

local HOME = os.getenv("HOME")
local SHELL = os.getenv("THE_LINE_DIR") or "/usr/share/the-line"
local QS = "qs -p " .. SHELL

-- A setting from The Line's own config (~/.config/the-line/config.json, written by the shell and its settings).
-- Only true / false values are read here; nil when unset. The shell reloads Hyprland when one of them changes.
local function the_line_setting(key)
    local f = io.open(HOME .. "/.config/the-line/config.json", "r")
    if not f then
        return nil
    end
    local text = f:read("*a")
    f:close()
    local v = text:match('"' .. key .. '"%s*:%s*(%a+)')
    if v == "true" then return true end
    if v == "false" then return false end
    return nil
end

-- A text setting from the same file ("accent": "#9A5CFF"), or `default`.
local function the_line_text(key, default)
    local f = io.open(HOME .. "/.config/the-line/config.json", "r")
    if not f then
        return default
    end
    local text = f:read("*a")
    f:close()
    return text:match('"' .. key .. '"%s*:%s*"([^"]*)"') or default
end

local function load_user(name)
    local path = HOME .. "/.config/the-line/hypr/" .. name .. ".lua"
    local f = io.open(path, "r")
    if f then
        f:close()
        -- a mistake in one of these files must not take the rest of this one with it (keys.lua is loaded before every bind)
        local ok, err = pcall(dofile, path)
        if not ok then
            hl.notification.create({ text = "The Line: " .. name .. ".lua was skipped, it has an error:\n" .. tostring(err), timeout = 20000 })
        end
    end
end

-- Keyboard layout from the console's: XKBLAYOUT where the distribution writes it (systemd), else the keymap (Kira).
local layout = "us"
local vconsole = io.open("/etc/vconsole.conf", "r")
if vconsole then
    local keys = {}
    for line in vconsole:lines() do
        local key, value = line:match("^%s*([%u_]+)%s*=%s*(.-)%s*$")
        if key then
            keys[key] = value:gsub("^['\"]", ""):gsub("['\"]$", ""):lower()
        end
    end
    vconsole:close()
    -- a console keymap is often named after its layout, with a variant: fr-latin9, de-nodeadkeys
    local found = keys.XKBLAYOUT or (keys.KEYMAP and keys.KEYMAP:match("^[^%-]+"))
    if found and found ~= "" then
        layout = found
    end
end

------------- Environment -------------

hl.env("QT_QPA_PLATFORM", "wayland")
hl.env("QT_STYLE_OVERRIDE", "kvantum")
-- qt6ct, when installed, gives Qt apps the icon theme (Settings > Appearance writes qt6ct.conf)
for _, lib in ipairs({ "/usr/lib/qt6", "/usr/lib64/qt6", "/usr/lib/x86_64-linux-gnu/qt6" }) do
    local f = io.open(lib .. "/plugins/platformthemes/libqt6ct.so")
    if f then
        f:close()
        hl.env("QT_QPA_PLATFORMTHEME", "qt6ct")
        break
    end
end
hl.env("XDG_SESSION_TYPE", "wayland")
hl.env("GDK_BACKEND", "wayland,x11")
hl.env("SDL_VIDEODRIVER", "wayland")
hl.env("CLUTTER_BACKEND", "wayland")
hl.env("MOZ_ENABLE_WAYLAND", "1")
hl.env("XCURSOR_THEME", "TheLine")   -- The Line's cursors (cursor/build.py)
hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_THEME", "TheLine")   -- the same theme in hyprcursor form: Hyprland animates that one
hl.env("HYPRCURSOR_SIZE", "24")

------------- Look -------------

hl.config({
    general = {
        gaps_in = 2,
        gaps_out = 12,   -- around a group of windows; gaps_in is between windows of the same group
        border_size = 1,
        col = {
            -- the accent (config.json); a change applies live, through session/the-line-apply accent
            active_border = "rgba(" .. the_line_text("accent", "#9A5CFF"):gsub("#", ""):lower() .. "ff)",
            inactive_border = "rgba(3a3631ff)", -- border
        },
        resize_on_border = true,
        no_focus_fallback = true,
        allow_tearing = false,
    },
    decoration = {
        rounding = 0,
        shadow = { enabled = false },
        -- Glass for content windows that ask for transparency (the terminal).
        blur = {
            enabled = true,
            size = 8,
            passes = 2,
            noise = 0.07,
            contrast = 1,
            brightness = 1,
            new_optimizations = true,
            popups = false,
        },
        dim_inactive = false,
    },
    dwindle = {
        preserve_split = true,
    },
    -- Tells a TV what it shows (the HDMI "IT content" flag): Graphics on the desktop, a fullscreen app's own type
    -- otherwise. Many TVs stop cutting off the edges for it. It is Hyprland's default; kept here on purpose.
    render = { send_content_type = true },
    misc = {
        disable_hyprland_logo = true,
        disable_splash_rendering = true,
        background_color = "rgba(000000ff)",
        vrr = 2,
        mouse_move_enables_dpms = true,
        key_press_enables_dpms = true,
        animate_manual_resizes = false,
        animate_mouse_windowdragging = false,
        on_focus_under_fullscreen = 2,
        allow_session_lock_restore = true,
        initial_workspace_tracking = false,
        focus_on_activate = true,
        disable_xdg_env_checks = true,
    },
    input = {
        kb_layout = layout,
        numlock_by_default = true,
        repeat_delay = 250,
        repeat_rate = 35,
        follow_mouse = 1,
        touchpad = {
            natural_scroll = false,
            disable_while_typing = true,
            clickfinger_behavior = true,
            scroll_factor = 0.5,
        },
    },
    xwayland = {
        force_zero_scaling = true,
    },
    ecosystem = {
        no_update_news = true,
        no_donation_nag = true,
    },
})

------------- Motion -------------
-- One curve everywhere, the shell's quartic ease-out. Speeds are in tenths of a second and match the shell's
-- tokens: window open 260 ms, close 180 ms, relayout 260 ms, workspace switch 340 ms, border colour 120 ms.

hl.curve("line", { type = "bezier", points = { { 0.25, 1 }, { 0.5, 1 } } })
hl.curve("linear", { type = "bezier", points = { { 0, 0 }, { 1, 1 } } })

hl.config({ animations = { enabled = true } })
hl.animation({ leaf = "windowsIn", enabled = true, speed = 2.6, bezier = "line", style = "popin 96%" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 1.8, bezier = "line", style = "popin 96%" })
hl.animation({ leaf = "windowsMove", enabled = true, speed = 2.6, bezier = "line", style = "slide" })
hl.animation({ leaf = "fade", enabled = true, speed = 1.8, bezier = "line" })
hl.animation({ leaf = "border", enabled = true, speed = 1.2, bezier = "linear" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 3.4, bezier = "line", style = "slide" })
hl.animation({ leaf = "specialWorkspace", enabled = true, speed = 2.6, bezier = "line", style = "slidevert" })

-- The shell animates itself: no compositor fade on its surfaces.
hl.layer_rule({ match = { namespace = "^the-line" }, no_anim = true })

------------- Workspaces across screens -------------
-- The ten workspaces are shared out evenly: each screen starts on its own one, from left to right
-- (1 screen: 1; 2 screens: 1 and 5; 3 screens: 1, 4 and 7). The main screen goes first: Settings > Displays
-- ("primaryScreen" in config.json), or `primary_monitor = "DP-2"` in custom.lua.
-- Global: Settings runs it again when the main screen changes.

local function the_line_screens()
    local setting = the_line_text("primaryScreen", "")
    local primary = setting ~= "" and setting or primary_monitor
    local monitors = hl.get_monitors()
    table.sort(monitors, function(a, b)
        if a.name == primary then return true end
        if b.name == primary then return false end
        if a.x ~= b.x then return a.x < b.x end
        return a.y < b.y
    end)
    return monitors
end

local function the_line_first_workspace(i, count)
    return 1 + math.floor((i - 1) * 9 / count)
end

-- Each screen's own workspace is its default. Also made when the config is read (end of this file, once custom.lua has
-- said which screen is the main one): a reload throws the rules away, and the spread below only ran at login.
local function the_line_workspace_rules()
    local monitors = the_line_screens()
    for i, m in ipairs(monitors) do
        hl.workspace_rule({ workspace = tostring(the_line_first_workspace(i, #monitors)), monitor = m.name, default = true })
    end
    return monitors
end

-- Shows `ws` on `monitor`. A workspace that already lives on another screen stays there when it is only focused (the
-- focus would go to that screen instead), so it is moved to this one first.
local function the_line_show_workspace(monitor, ws)
    hl.dispatch(hl.dsp.focus({ monitor = monitor }))
    hl.dispatch(hl.dsp.workspace.move({ workspace = ws, monitor = monitor }))
    hl.dispatch(hl.dsp.focus({ workspace = ws }))
end

function the_line_spread_workspaces()
    local monitors = the_line_workspace_rules()
    for i, m in ipairs(monitors) do
        the_line_show_workspace(m.name, the_line_first_workspace(i, #monitors))
    end
    if #monitors > 0 then
        hl.dispatch(hl.dsp.focus({ monitor = monitors[1].name }))
    end
end

-- Screens showing up while the session starts (one on the other graphics card comes late): nothing is open yet, the
-- whole spread is made again each time, so the result is the one above whatever the order they came in.
-- A screen plugged in or out later: only the new one is dealt with (its own workspace, or the first one nobody is
-- showing), and the focus goes back to where it was. Sharing everything out again at each hotplug put every screen back
-- on its first workspace and took the keyboard away from the window you were typing in.
local booting_until = 0
local known_monitors = {}
for _, m in ipairs(hl.get_monitors()) do
    known_monitors[m.name] = true
end

function the_line_monitor_changed()
    if os.time() < booting_until then
        for _, m in ipairs(hl.get_monitors()) do
            known_monitors[m.name] = true
        end
        the_line_spread_workspaces()
        return
    end
    local focused = hl.get_active_monitor()
    local present, shown = {}, {}
    for _, m in ipairs(hl.get_monitors()) do
        present[m.name] = true
        if m.active_workspace then
            shown[m.active_workspace.id] = true
        end
    end
    for name in pairs(known_monitors) do
        if not present[name] then
            known_monitors[name] = nil
        end
    end
    local monitors = the_line_workspace_rules()
    for i, m in ipairs(monitors) do
        if not known_monitors[m.name] then
            known_monitors[m.name] = true
            local ws = the_line_first_workspace(i, #monitors)
            while shown[ws] and ws < 10 do
                ws = ws + 1
            end
            shown[ws] = true
            the_line_show_workspace(m.name, ws)
        end
    end
    if focused then
        hl.dispatch(hl.dsp.focus({ monitor = focused.name }))
    end
end

hl.on("monitor.added", the_line_monitor_changed)
hl.on("monitor.removed", the_line_monitor_changed)

------------- Startup -------------

hl.on("hyprland.start", function()
    booting_until = os.time() + 20
    the_line_spread_workspaces()
    hl.exec_cmd("if [ -d /run/systemd/system ]; then dbus-update-activation-environment --systemd --all; systemctl --user start the-line-session.target; else dbus-update-activation-environment --all; fi")
    hl.exec_cmd("hyprctl setcursor TheLine 24")
    -- apps that draw their own title bar keep only close: tiling has no use for minimise and maximise
    hl.exec_cmd("gsettings set org.gnome.desktop.wm.preferences button-layout :close")
    hl.exec_cmd(SHELL .. "/session/the-line-shell")   -- the shell, started again if it ever crashes
    hl.exec_cmd(SHELL .. "/session/the-line-clipboard --login")   -- clipboard history, with its settings
    hl.exec_cmd(SHELL .. "/session/the-line-apply idle")     -- hypridle, with your idle times (config.json)
    hl.exec_cmd("command -v udiskie >/dev/null && udiskie --no-tray")   -- USB sticks mount by themselves
    hl.exec_cmd(SHELL .. "/session/the-line-apply readme")   -- ~/.config/the-line/README.md: what each file holds
end)

------------- Keys -------------
-- The list these come from, with what each one does: Kira-Linux/THE_LINE_SHORTCUTS.md (the owner's choices).
-- Every desc is "Group: what it does": the cheat sheet (SUPER+F1) reads them live from Hyprland and groups them.
-- A bind without a group lands in "Apps".
-- U / H / J / K mirror the arrows (up / left / down / right) wherever arrows are used.
-- Settings > Shortcuts can move any of them to other keys, or turn them off: keys.lua (written from config.json)
-- sets `the_line_keys`, original keys to new ones ("" = off), and bind() below follows it.

load_user("keys")
local rebinds = the_line_keys or {}

-- "ctrl+super+n" and "SUPER+CTRL+N" are the same keys: modifiers in one order and case, the key as written.
local mod_order = { SUPER = 1, CTRL = 2, CONTROL = 2, ALT = 3, SHIFT = 4 }
local function canon(combo)
    local mods, key = {}, nil
    for part in combo:gmatch("[^+]+") do
        local up = part:upper()
        if mod_order[up] then
            mods[#mods + 1] = up == "CONTROL" and "CTRL" or up
        else
            key = part
        end
    end
    table.sort(mods, function(a, b) return mod_order[a] < mod_order[b] end)
    mods[#mods + 1] = key
    return table.concat(mods, "+")
end

local function bind(combo, action, opts)
    local to = rebinds[canon(combo)]
    if to == "" then
        return
    end
    hl.bind(to or combo, action, opts)
end

local dirs = {
    { "Up", "U", "up", 0, -40 },
    { "Left", "H", "left", -40, 0 },
    { "Down", "J", "down", 0, 40 },
    { "Right", "K", "right", 40, 0 },
}

-- The Line
bind("SUPER+Super_L", hl.dsp.global("the-line:launcherTap"), { release = true, desc = "The Line: launcher (tap Super)" })
bind("SUPER+N", hl.dsp.global("the-line:notifications"), { desc = "The Line: notifications and calendar" })
bind("SUPER+A", hl.dsp.global("the-line:quicksettings"), { desc = "The Line: quick settings" })
bind("SUPER+P", hl.dsp.global("the-line:performance"), { desc = "The Line: performance" })
-- the-line-shell starts it again; without it running (a session from before it existed), start it
bind("SUPER+End", hl.dsp.exec_cmd("pkill -u \"$(id -u)\" -f '^qs -p " .. SHELL:gsub("[%^%$%(%)%%%.%[%]%*%+%?|{}\\]", "\\%0") .. "$'; pgrep -f '^/bin/sh .*/session/the-line-shell$' >/dev/null || " .. SHELL .. "/session/the-line-shell"), { desc = "The Line: restart the shell" })
bind("SUPER+F1", hl.dsp.global("the-line:cheatsheet"), { desc = "The Line: every shortcut, in one sheet" })
bind("SUPER+V", hl.dsp.global("the-line:clipboard"), { desc = "The Line: clipboard history" })
bind("SUPER+T", hl.dsp.global("the-line:wallpapers"), { desc = "The Line: wallpaper picker" })
bind("SUPER+M", hl.dsp.global("the-line:visualiser"), { desc = "The Line: music visualiser on the line (again to stop)" })
bind("SUPER+SHIFT+A", hl.dsp.global("the-line:apps"), { desc = "The Line: every installed app" })
bind("SUPER+semicolon", hl.dsp.global("the-line:emoji"), { desc = "The Line: emoji picker" })
bind("SUPER+I", hl.dsp.exec_cmd(SHELL .. "/session/the-line-settings"), { desc = "The Line: settings" })
bind("CTRL+ALT+Delete", hl.dsp.global("the-line:power"), { desc = "The Line: power menu" })
bind("XF86PowerOff", hl.dsp.global("the-line:powerButton"), { locked = true, desc = "The Line: power menu (asks first)" })

-- Add-ons (the-line-addons/<id>/hypr.lua, listed by the shell in hypr/addons.lua): their keys go through bind() too, so
-- Settings > Shortcuts can move them.
the_line_bind = bind
load_user("addons")

-- Session
bind("SUPER+L", hl.dsp.global("the-line:lock"), { desc = "Session: Lock" })
-- locked: the password may need the other layout
bind("SUPER+Space", hl.dsp.exec_cmd("hyprctl switchxkblayout all next"), { locked = true, desc = "Session: Next keyboard layout" })

-- Volume and brightness: the line itself shows the level, no popup.
bind("XF86AudioMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"), { locked = true, desc = "Volume and brightness: Mute" })
bind("SUPER+XF86AudioMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"), { locked = true, desc = "Volume and brightness: Mute the microphone" })
-- The step size is the shell's "levelStep" setting (2% by default).
local LINE = QS .. " ipc call line "
bind("XF86AudioRaiseVolume", hl.dsp.global("the-line:volumeUp"), { locked = true, repeating = true, desc = "Volume and brightness: Volume up" })
bind("XF86AudioLowerVolume", hl.dsp.global("the-line:volumeDown"), { locked = true, repeating = true, desc = "Volume and brightness: Volume down" })
bind("XF86MonBrightnessUp", hl.dsp.global("the-line:brightnessUp"), { locked = true, repeating = true, desc = "Volume and brightness: Brightness up" })
bind("XF86MonBrightnessDown", hl.dsp.global("the-line:brightnessDown"), { locked = true, repeating = true, desc = "Volume and brightness: Brightness down" })
bind("XF86KbdBrightnessUp", hl.dsp.global("the-line:kbdBacklightUp"), { locked = true, repeating = true, desc = "Volume and brightness: Keyboard backlight up" })
bind("XF86KbdBrightnessDown", hl.dsp.global("the-line:kbdBacklightDown"), { locked = true, repeating = true, desc = "Volume and brightness: Keyboard backlight down" })

-- Media
bind("XF86AudioPlay", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true, desc = "Media: Play / pause" })
bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true, desc = "Media: Play / pause" })
bind("XF86AudioNext", hl.dsp.exec_cmd("playerctl next"), { locked = true, desc = "Media: Next track" })
bind("XF86AudioPrev", hl.dsp.exec_cmd("playerctl previous"), { locked = true, desc = "Media: Previous track" })

-- Screenshots and tools
bind("Print", hl.dsp.exec_cmd(SHELL .. "/session/the-line-shot"), { desc = "Screenshots and tools: Screenshot an area (Flameshot, on this screen)" })
bind("SUPER+SHIFT+S", hl.dsp.exec_cmd(SHELL .. "/session/the-line-shot"), { desc = "Screenshots and tools: Screenshot an area (Flameshot, on this screen)" })
bind("CTRL+Print", hl.dsp.exec_cmd(SHELL .. "/session/the-line-ocr"), { desc = "Screenshots and tools: Text from an area (OCR) to the clipboard" })
bind("SHIFT+Print", hl.dsp.exec_cmd(SHELL .. "/session/the-line-qr"), { desc = "Screenshots and tools: Scan a QR code on the screen (copied)" })
bind("ALT+Print", hl.dsp.exec_cmd("hyprpicker -a"), { desc = "Screenshots and tools: Colour picker to the clipboard" })
bind("SUPER+ALT+R", hl.dsp.exec_cmd(SHELL .. "/session/the-line-record"), { desc = "Screenshots and tools: Record an area (again to stop)" })

-- Windows
bind("SUPER+Q", hl.dsp.window.close(), { desc = "Windows: Close the window" })
bind("SUPER+SHIFT+Q", hl.dsp.exec_cmd("hyprctl kill"), { desc = "Windows: Kill a window (pick it)" })
bind("SUPER+F", hl.dsp.window.fullscreen(), { desc = "Windows: Fullscreen" })
bind("SUPER+ALT+Space", hl.dsp.exec_cmd(LINE .. "toggleFloat"), { desc = "Windows: Float / tile (floated apps are remembered)" })
bind("SUPER+SHIFT+Space", hl.dsp.window.center(), { desc = "Windows: Centre a floating window" })
bind("SUPER+Y", hl.dsp.layout("togglesplit"), { desc = "Windows: Toggle split" })
-- Sleeve (the shell's services/Sleeve.qml): a tap puts the focused floating window away (it keeps running, out of
-- sight), a hold opens the container at the pointer: flick toward the window's old place and let go. The shell gets the
-- release as well as the press, so it works on any key or mouse button (Settings > Shortcuts).
bind("SUPER+S", hl.dsp.global("the-line:sleeve"), { desc = "Windows: Put a floating window away (hold: bring one back)" })
-- SUPER+SHIFT+arrow: a tiled window moves in the layout (past the edge of a screen, to the next screen);
-- a floating one goes straight to the screen that way, at the same place on it.
local function move_window(dir)
    return function()
        local w = hl.get_active_window()
        if w and w.floating then
            -- named by address: Hyprland then keeps its place on the new screen
            hl.dispatch(hl.dsp.window.move({ monitor = dir:sub(1, 1), window = "address:" .. w.address }))
        else
            hl.dispatch(hl.dsp.window.move({ direction = dir }))
        end
    end
end

for _, d in ipairs(dirs) do
    local arrow, letter, dir = d[1], d[2], d[3]
    for _, key in ipairs({ arrow, letter }) do
        bind("SUPER+" .. key, hl.dsp.focus({ direction = dir }), { desc = "Windows: Focus " .. dir })
        bind("SUPER+SHIFT+" .. key, move_window(dir), { desc = "Windows: Move the window " .. dir })
    end
end
bind("SUPER+mouse:272", hl.dsp.window.drag(), { mouse = true, desc = "Windows: Move with the mouse" })
bind("SUPER+mouse:273", hl.dsp.window.resize(), { mouse = true, desc = "Windows: Resize with the mouse" })

-- Resize mode: SUPER+R, then arrows (or U/H/J/K) resize, Esc / Enter / SUPER+R leave.
-- While it is on, The Line draws a loading ring around the focused window (modules/desktop/ResizeRing.qml).
bind("SUPER+R", hl.dsp.submap("resize"), { desc = "Windows: Resize mode" })
hl.define_submap("resize", function()
    for _, d in ipairs(dirs) do
        for _, key in ipairs({ d[1], d[2] }) do
            bind(key, hl.dsp.window.resize({ x = d[4], y = d[5], relative = true }), { repeating = true, desc = "Resize mode: Resize " .. d[3] })
        end
    end
    bind("Escape", hl.dsp.submap("reset"), { desc = "Resize mode: Leave" })
    bind("Return", hl.dsp.submap("reset"), { desc = "Resize mode: Leave" })
    bind("SUPER+R", hl.dsp.submap("reset"), { desc = "Resize mode: Leave" })
end)

-- Settings > Shortcuts listens for a new shortcut in this empty submap: no bind fires, every key reaches the app.
-- The app leaves it as soon as it has the keys (or after 15 s, even if it closed meanwhile). Hyprland only knows a
-- submap with a bind in it: its one bind is a way out nobody would want as a shortcut.
hl.define_submap("the-line-keys", function()
    hl.bind("SUPER+CTRL+ALT+SHIFT+Escape", hl.dsp.submap("reset"))
end)

-- Workspaces 1-10 (keys 1 to 0): Super to go, Super+Ctrl to send the window there, Super+Shift to send and follow.
for i = 1, 10 do
    local code = i + 9
    bind("SUPER+code:" .. code, hl.dsp.focus({ workspace = i }), { desc = "Workspaces: Go to workspace " .. i })
    bind("SUPER+CTRL+code:" .. code, hl.dsp.window.move({ workspace = i, follow = false }), { desc = "Workspaces: Send the window to workspace " .. i })
    bind("SUPER+SHIFT+code:" .. code, hl.dsp.window.move({ workspace = i, follow = true }), { desc = "Workspaces: Send the window to workspace " .. i .. " and follow" })
end
-- Next / previous workspace: one step per scroll notch or key press. Scroll up goes to the next one, unless the
-- "workspaceScrollInverted" setting is on. The ten workspaces are a ring: after 10 comes 1, before 1 comes 10
-- (Hyprland's own "r+1" went on to 11, 12... workspaces with no key and no place on the line).
local function step_workspace(delta)
    return function()
        local ws = hl.get_active_workspace()
        local id = math.max(1, math.min(10, ws and ws.id or 1))
        hl.dispatch(hl.dsp.focus({ workspace = (id - 1 + delta) % 10 + 1 }))
    end
end
local scroll_inverted = the_line_setting("workspaceScrollInverted") == true
bind(scroll_inverted and "SUPER+mouse_down" or "SUPER+mouse_up", step_workspace(1), { desc = "Workspaces: Next workspace" })
bind(scroll_inverted and "SUPER+mouse_up" or "SUPER+mouse_down", step_workspace(-1), { desc = "Workspaces: Previous workspace" })
for _, key in ipairs({ "Right", "K" }) do
    bind("SUPER+ALT+" .. key, step_workspace(1), { desc = "Workspaces: Next workspace" })
end
for _, key in ipairs({ "Left", "H" }) do
    bind("SUPER+ALT+" .. key, step_workspace(-1), { desc = "Workspaces: Previous workspace" })
end

-- Touchpad: 4 fingers sideways for workspaces, up or down for fullscreen. Hyprland's own swipe, which follows the fingers
-- (so it does not loop like the keys: a stepped swipe that looped lost that motion, the owner preferred the motion).
hl.gesture({ fingers = 4, direction = "horizontal", action = "workspace" })
hl.gesture({ fingers = 4, direction = "vertical", action = "fullscreen" })

------------- Yours -------------

-- Screens whose edges a TV or a projector cuts off (Settings > Displays > Hidden edges, config.json's screenEdges: the %
-- of the screen at each edge): every rule of such a screen reserves that much at its edges, so windows stay inside. The
-- shell keeps its line and tiles inside the same frame.
local screen_edges = {}
do
    local f = io.open(HOME .. "/.config/the-line/config.json", "r")
    if f then
        local block = f:read("*a"):match('"screenEdges"%s*:%s*(%b{})')
        f:close()
        for name, pct in (block or ""):gmatch('"([^"]+)"%s*:%s*([%d%.]+)') do
            screen_edges[name] = tonumber(pct)
        end
    end
end

local function live_monitor(name)
    for _, m in ipairs(hl.get_monitors()) do
        if m.name == name then
            return m
        end
    end
end

-- the reserved area of `name` under `rule`: its mode and scale, or the screen as it is now for "preferred" and the like
local function edge_area(name, rule)
    local pct = screen_edges[name]
    if not pct or pct <= 0 then
        return nil
    end
    local w, h = tostring(rule.mode or ""):match("^(%d+)x(%d+)")
    local scale, transform = tonumber(rule.scale), tonumber(rule.transform) or 0
    if not w then
        local m = live_monitor(name)
        if not m then
            return nil
        end
        w, h, scale, transform = m.width, m.height, m.scale, m.transform
    end
    scale = scale or 1
    w, h = tonumber(w) / scale, tonumber(h) / scale
    if transform % 2 == 1 then
        w, h = h, w
    end
    local x, y = math.floor(w * pct / 100 + 0.5), math.floor(h * pct / 100 + 0.5)
    return { top = y, right = x, bottom = y, left = x }
end

local edged = {}
local hl_monitor = hl.monitor
hl.monitor = function(rule)
    if type(rule) == "table" and rule.output and rule.output ~= "" then
        edged[rule.output] = true
        rule.reserved_area = edge_area(rule.output, rule) or rule.reserved_area
    end
    return hl_monitor(rule)
end

-- Every screen starts at 125%; monitors.lua (Settings > Displays) overrides it per screen.
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1.25 })
load_user("monitors")
-- a screen with hidden edges but no rule of its own (the one above): one, as it is now, with the edges
for name in pairs(screen_edges) do
    local m = not edged[name] and live_monitor(name)
    if m then
        hl.monitor({ output = name, mode = "preferred", position = "auto", scale = m.scale })
    end
end
load_user("input")     -- written by The Line from config.json (Settings > Input)
load_user("apps")
-- The settings app floats at the size it is drawn for, centred.
hl.window_rule({ match = { class = "^(the-line-settings)$" }, float = true, size = "1120 740" })
-- Flameshot's capture (session/the-line-shot) covers its screen from its first frame: mapped fullscreen, not tiled
-- first and then grown, and with no animation.
hl.window_rule({ match = { class = "^(flameshot)$" }, fullscreen = true, no_anim = true })
-- howdy's "Identifying you... Scanned 15 frames" window (howdy-gtk, opened by the face scan on the lock screen): never
-- seen, never focused. Its title is translated by howdy, so the class howdy gives it is matched too.
hl.window_rule({ match = { title = "^Howdy Authentication" }, float = true, opacity = "0 override 0 override", no_anim = true, no_focus = true, no_shadow = true, no_blur = true, border_size = 0, move = "-4000 -4000" })
hl.window_rule({ match = { class = "^(howdy-gtk|init\\.py)$" }, float = true, opacity = "0 override 0 override", no_anim = true, no_focus = true, no_shadow = true, no_blur = true, border_size = 0, move = "-4000 -4000" })
load_user("floating")   -- written by The Line: the apps you float, where you left them
load_user("workspaces") -- written by The Line from config.json: apps that open on their workspace
load_user("custom")
the_line_workspace_rules()
