-- caelestia4: how Hyprland looks and behaves: the fallback monitor rule, gaps and borders, decoration, layout,
-- misc, Xwayland and render. Border colours are in colors.lua (from the wallpaper), keyboard / mouse / touchpad,
-- gestures and the cursor in input.lua, curves and animations in animations.lua. Change them in
-- custom/general.lua, which loads after these.

-- Any screen without a rule of its own (monitors.lua, saved by Nexus > Display)
hl.monitor({
    output = "",
    mode = "preferred",
    position = "auto",
    scale = 1
})

hl.config({
    general = {
        -- Gaps and border
        gaps_in = 4,
        gaps_out = 5,
        gaps_workspaces = 50,

        border_size = 1,

        resize_on_border = true,

        no_focus_fallback = true,
        allow_tearing = true, -- This just allows the `immediate` window rule to work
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

    misc = {
        disable_hyprland_logo = true,
        disable_splash_rendering = true,
        vrr = 0,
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
        force_zero_scaling = true
    },

    -- caelestia4: Hyprland's default (1) puts an HDR-capable screen in HDR mode whenever a fullscreen window asks
    -- for it (a browser playing an HDR video), and on many screens that mode looks grey and washed out. Off: the
    -- browser maps the video to SDR. Nexus > Display > HDR changes it
    render = {
        cm_auto_hdr = 0
    }
})
