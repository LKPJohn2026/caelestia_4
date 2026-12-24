-- caelestia4: tells X11 programs (Steam, older Qt and Electron apps...) how big to draw. With xwayland.force_zero_scaling
-- (general.lua) Hyprland leaves their windows unscaled, so they are sharp but tiny unless they know the screen's scale:
-- Xft.dpi, 96 times the scale, is where toolkits look for it. libXcursor counts in the screen's pixels too, so
-- the pointer's size gets the same factor. The focused screen counts, where a new window opens: with screens at
-- different scales, a program started on another one gets that one's. Programs read this when they start.
-- scripts/x11-scale.sh publishes it, and only when the X server doesn't have those values already.
-- Hyprland announces a login, a config reload (which starts a fresh Lua state) and a new scale through the events below,
-- so nothing here has to be remembered, and nothing waits: a handler or timer may only take 50 ms.

local SETTLE = 400 -- ms: a login or a mode change comes as a burst of events, before the new scale is in place
local SCRIPT = "$HOME/.config/hypr/hyprland/scripts/x11-scale.sh"

local function shell_quote(s)
    return "'" .. s:gsub("'", "'\\''") .. "'"
end

local published = nil -- what this Lua state last asked for

local function publish()
    local screen = hl.get_active_monitor()
    local scale = screen and tonumber(screen.scale)
    if not scale or scale <= 0 or screen.name == "FALLBACK" then
        return -- no screen yet, or the last one is off (Hyprland's stand-in is FALLBACK): monitor.added comes with the next
    end
    -- Off (Nexus > Hyprland > Rendering): Hyprland enlarges X11 windows itself, so they must not do it as well
    local unscaled = hl.get_config("xwayland.force_zero_scaling")
    if unscaled == false or unscaled == 0 then
        scale = 1
    end
    local args = string.format("%d %d %s", math.floor(96 * scale + 0.5),
        math.floor((tonumber(cursorSize) or 24) * scale + 0.5), shell_quote(tostring(cursorTheme or "")))
    if args ~= published then
        published = args
        hl.exec_cmd(SCRIPT .. " " .. args)
    end
end

-- One look per burst: a new event makes the waiting one do nothing
local waiting = 0
local function later()
    waiting = waiting + 1
    local mine = waiting
    hl.timer(function()
        if mine == waiting then publish() end
    end, { timeout = SETTLE, type = "oneshot" })
end

for _, event in ipairs({ "config.reloaded", "monitor.added", "monitor.removed", "monitor.focused", "monitor.layout_changed" }) do
    hl.on(event, later)
end
