-- caelestia4: input: keyboard, mouse and touchpad, touchpad gestures, the cursor and bind options (from
-- general.lua). Change them in custom/general.lua, which loads after this.

local M = {}

hl.gesture({
    fingers = 3,
    direction = "swipe",
    action = "move"
})
hl.gesture({
    fingers = 3,
    direction = "pinch",
    action = "fullscreen"
})
hl.gesture({
    fingers = 4,
    direction = "horizontal",
    action = "workspace"
})
hl.gesture({
    fingers = 4,
    direction = "up",
    action = function()
        hl.dispatch(hl.dsp.global("quickshell:overviewWorkspacesToggle"))
    end
})
hl.gesture({
    fingers = 4,
    direction = "down",
    action = function()
        hl.dispatch(hl.dsp.global("quickshell:overviewWorkspacesToggle"))
    end
})

hl.config({
    gestures = {
        workspace_swipe_distance = 700,
        workspace_swipe_cancel_ratio = 0.2,
        workspace_swipe_min_speed_to_force = 5,
        workspace_swipe_direction_lock = true,
        workspace_swipe_direction_lock_threshold = 10,
        workspace_swipe_create_new = true
    },
    input = {
        kb_layout = "us",
        numlock_by_default = true,
        repeat_delay = 250,
        repeat_rate = 35,

        follow_mouse = 1,
        off_window_axis_events = 2,

        touchpad = {
            natural_scroll = true,
            disable_while_typing = true,
            clickfinger_behavior = true,
            scroll_factor = 0.7
        }
    },

    binds = {
        scroll_event_delay = 0,
        hide_special_on_workspace_change = true
    },

    cursor = {
        zoom_factor = 1,
        zoom_rigid = false,
        zoom_disable_aa = true,
        hotspot_padding = 1
    },
})

-- caelestia4: a game or a video that goes fullscreen by itself: as in the other layouts, focusing another window ends it.
-- The scrolling layout would keep it fullscreen and scroll it away, and the shell, which takes a fullscreen window for a
-- covered screen, would leave the bar and the notifications hidden. Hyprland has the option since 0.57; before that,
-- setting it would show a config error
if hl.get_config("binds.client_requested_fs_uses_layout_handler") ~= nil then
    hl.config({ binds = { client_requested_fs_uses_layout_handler = false } })
end

-- caelestia4: the same for the three-finger pinch. Hyprland's own always leaves it to the layout, so while a workspace
-- scrolls (layouts.lua calls this) the pinch does what Super+F does, when the fingers are lifted. Otherwise it is
-- Hyprland's, where the window follows the fingers. A three-finger pinch your own files set or unset is left alone
local set = hl.gesture
local yours, plain = false, false
hl.gesture = function(spec)
    if type(spec) == "table" and spec.fingers == 3 then
        local direction = tostring(spec.direction):lower()
        yours = yours or direction:find("^pinch") ~= nil or direction:find("^zoom") ~= nil -- (two names for the same)
    end
    return set(spec)
end

function M.plain_pinch(on)
    if yours or on == plain then return end
    plain = on
    set({ fingers = 3, direction = "pinch", action = "unset" }) -- Hyprland refuses a second one beside it
    set({
        fingers = 3,
        direction = "pinch",
        action = on and function()
            hl.dispatch(hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle", layout_aware = false }))
        end or "fullscreen"
    })
end

-- At the end of hyprland.lua: your files have all loaded
function M.finish()
    hl.gesture = set
end

return M
