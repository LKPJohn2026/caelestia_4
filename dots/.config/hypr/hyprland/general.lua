-- caelestia4: how Hyprland looks and behaves: the fallback monitor rule, gaps and borders, decoration, layout,
-- misc, Xwayland and render. Border colours are in colors.lua (from the wallpaper), keyboard / mouse / touchpad,
-- gestures and the cursor in input.lua, curves and animations in animations.lua, tearing and
-- VRR for games in gaming.lua. Change them in custom/general.lua, which loads after these.

-- Any screen without a rule of its own (monitors.lua, saved by Nexus > Display). caelestia4: "auto" lets Hyprland take
-- the scale from the screen's pixels per inch; a fixed 1 left everything tiny on a dense laptop or 4K screen
hl.monitor({
    output = "",
    mode = "preferred",
    position = "auto",
    scale = "auto"
})
-- "auto" needs the size the screen reports. A projector or a headless output reports none, some TVs only their shape
-- (160x90 mm): that looks extremely dense and would give scale 2. A virtual machine's screens (Virtual-N) make one up.
-- They all get a rule with scale 1. The last rule that names a screen wins, and one for the same output adds to it: the
-- hl.monitor below keeps the rules that come after this (custom/, monitors.lua, Nexus) to put them on top of ours again
local SHAPES = { ["1600x900"] = true, ["1600x1000"] = true, ["160x90"] = true, ["160x100"] = true, ["16x9"] = true, ["16x10"] = true }
local add_rule, yours, ours = hl.monitor, {}, {}
local function put_rule(name, scale)
    ours[name] = scale
    add_rule({ output = name, mode = "preferred", position = "auto", scale = scale })
    for _, spec in ipairs(yours) do
        if spec.output == "" then -- for any screen, but Hyprland takes a rule with a name first: so for this name too
            local copy = {}
            for key, value in pairs(spec) do copy[key] = value end
            copy.output = name
            add_rule(copy)
        end
    end
    for _, spec in ipairs(yours) do
        if spec.output ~= "" then add_rule(spec) end
    end
end
hl.monitor = function(spec)
    if type(spec) == "table" and type(spec.output) == "string" then
        yours[#yours + 1] = spec
        if spec.output == "" then
            for name, scale in pairs(ours) do put_rule(name, scale) end
        end
    end
    return add_rule(spec) -- Hyprland's message about a mistake in a rule names this line, wherever the rule is
end
local function check_size(screen)
    local w, h = screen.physical_width or 0, screen.physical_height or 0
    if w <= 0 or h <= 0 or SHAPES[w .. "x" .. h] or screen.name:match("^Virtual%-") then
        put_rule(screen.name, 1)
    elseif ours[screen.name] then
        put_rule(screen.name, "auto") -- another screen on that connector now
    end
end
hl.on("monitor.added", check_size)
-- After a reload no screen is added, and Hyprland applies the rules before config.reloaded: now, before yours load
for _, screen in ipairs(hl.get_monitors()) do check_size(screen) end

hl.config({
    general = {
        -- Gaps and border
        gaps_in = 4,
        gaps_out = 5,
        gaps_workspaces = 50,

        border_size = 1,

        resize_on_border = true,

        no_focus_fallback = true,
        snap = {
            enabled = true,
            window_gap = 4,
            monitor_gap = 5,
            respect_gaps = true
        }
    },
    decoration = {
        -- 2 = circle, higher = squircle, 4 = very obvious squircle
        -- Fuck clearly visible squircles. 100% Apple brainrot.
        rounding_power = 2.5,
        rounding = 18,

        blur = {
            enabled = true,
            xray = true,
            special = false,
            new_optimizations = true,
            size = 10,
            passes = 3,
            brightness = 1,
            noise = 0.05,
            contrast = 0.89,
            vibrancy = 0.5,
            vibrancy_darkness = 0.5,
            popups = false,
            popups_ignorealpha = 0.6,
            input_methods = true,
            input_methods_ignorealpha = 0.8
        },
        shadow = {
            enabled = true,
            range = 20,
            offset = {0, 2},
            render_power = 4, -- 1 to 4; end-4 had 10, which Hyprland clamped to 4 until 0.57 made it an error
            color = "rgba(00000020)"

        },
        -- Dim
        dim_inactive = true,
        dim_strength = 0.05,
        dim_special = 0.2
    },
    dwindle = {
        preserve_split = true,
        smart_split = false,
        smart_resizing = false
        -- precise_mouse_move = true,
    },
    -- caelestia4: the layout Nexus and Super+Y can pick (layouts.lua). With a second screen beside this one, a column
    -- past the edge lies where that screen is. Hyprland 0.57 neither draws it there nor gives it the pointer (it looks
    -- only at the windows of the workspace that screen shows), so nothing of ours guards against that
    scrolling = {
        column_width = 0.5,
        fullscreen_on_one_column = true,
        focus_fit_method = 1 -- 0 centres the column you focus, 1 moves the strip as little as possible
    },

    misc = {
        disable_hyprland_logo = true,
        disable_splash_rendering = true,
        mouse_move_enables_dpms = true,
        key_press_enables_dpms = true,
        animate_manual_resizes = false,
        animate_mouse_windowdragging = false,
        enable_swallow = false,
        swallow_regex = "(foot|kitty|allacritty|Alacritty)",
        on_focus_under_fullscreen = 2,
        allow_session_lock_restore = true,
        -- caelestia4: off. With xray the windows stay drawn under the shell's transparent lock surface, and only an
        -- async move to an empty workspace hides them: a window opened or pinned while locked, or a monitor with no
        -- data yet, showed the desktop through the lock screen. Off, nothing of the desktop is drawn under the lock
        -- (the background layer neither), so the shell's lock draws the wallpaper and its widgets itself
        -- (quickshell/ii/modules/ii/lock/LockBackdrop.qml)
        session_lock_xray = false,
        initial_workspace_tracking = false,
        focus_on_activate = true,
        -- caelestia4: XDG_CURRENT_DESKTOP is set by the uwsm env (Hyprland; it was Hyprland:KDE while the keys were
        -- in KWallet); don't warn about it at every start
        disable_xdg_env_checks = true
    },

    xwayland = {
        force_zero_scaling = true -- X11 windows sharp, not stretched; x11scale.lua tells the programs the scale
    },

    -- caelestia4: Hyprland's default (1) puts an HDR-capable screen in HDR mode whenever a fullscreen window asks
    -- for it (a browser playing an HDR video), and on many screens that mode looks grey and washed out. Off: the
    -- browser maps the video to SDR. Nexus > Display > HDR changes it
    render = {
        cm_auto_hdr = 0
    }
})
