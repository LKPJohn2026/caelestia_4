-- caelestia4: animation curves and animations (from general.lua), and the styles of Nexus > Hyprland > Windows &
-- effects > Animation style. An animation you set in custom/general.lua, which loads after this, wins in every style.
-- Nexus keeps the style's name in the shell's config.json, which is read here at every load; a change in Nexus is made
-- at once with M.apply() (quickshell/ii/modules/caelestia/adapters/WindowAnimations.qml), without a reload.

hl.config({
    animations = {
        enabled = true
    },
})

-- Curves
hl.curve("expressiveFastSpatial", {
    type = "bezier",
    points = {{0.42, 1.67}, {0.21, 0.90}}
})
hl.curve("expressiveSlowSpatial", {
    type = "bezier",
    points = {{0.39, 1.29}, {0.35, 0.98}}
})
hl.curve("expressiveDefaultSpatial", {
    type = "bezier",
    points = {{0.38, 1.21}, {0.22, 1.00}}
})
hl.curve("emphasizedDecel", {
    type = "bezier",
    points = {{0.05, 0.7}, {0.1, 1}}
})
hl.curve("emphasizedAccel", {
    type = "bezier",
    points = {{0.3, 0}, {0.8, 0.15}}
})
hl.curve("standardDecel", {
    type = "bezier",
    points = {{0, 0}, {0, 1}}
})
hl.curve("menu_decel", {
    type = "bezier",
    points = {{0.1, 1}, {0, 1}}
})
hl.curve("menu_accel", {
    type = "bezier",
    points = {{0.52, 0.03}, {0.72, 0.08}}
})
hl.curve("stall", {
    type = "bezier",
    points = {{1, -0.1}, {0.7, 0.85}}
})
-- The styles' own curves. A spring takes the time its numbers give it; the speed only counts for beziers
hl.curve("c4_snap", { type = "bezier", points = {{0.2, 0.9}, {0.25, 1}} })
hl.curve("c4_soft", { type = "bezier", points = {{0.3, 0}, {0.15, 1}} })
hl.curve("c4_even", { type = "bezier", points = {{0.35, 0.35}, {0.65, 0.65}} })
hl.curve("c4_over", { type = "bezier", points = {{0.3, 1.12}, {0.4, 1}} })
hl.curve("c4_spring", { type = "spring", mass = 1, stiffness = 210, damping = 19 })
hl.curve("c4_bounce", { type = "spring", mass = 1, stiffness = 260, damping = 13 })

local M = {}

-- The standard look, and what a style starts from
local BASE = {
    -- windows
    { leaf = "windowsIn", enabled = true, speed = 3, bezier = "emphasizedDecel", style = "popin 80%" },
    { leaf = "fadeIn", enabled = true, speed = 3, bezier = "emphasizedDecel" },
    { leaf = "windowsOut", enabled = true, speed = 2, bezier = "emphasizedDecel", style = "popin 90%" },
    { leaf = "fadeOut", enabled = true, speed = 2, bezier = "emphasizedDecel" },
    { leaf = "windowsMove", enabled = true, speed = 3, bezier = "emphasizedDecel", style = "slide" },
    { leaf = "border", enabled = true, speed = 10, bezier = "emphasizedDecel" },
    -- layers
    { leaf = "layersIn", enabled = true, speed = 2.7, bezier = "emphasizedDecel", style = "popin 93%" },
    { leaf = "layersOut", enabled = true, speed = 2.4, bezier = "menu_accel", style = "popin 94%" },
    -- fade
    { leaf = "fadeLayersIn", enabled = true, speed = 0.5, bezier = "menu_decel" },
    { leaf = "fadeLayersOut", enabled = true, speed = 2.7, bezier = "stall" },
    -- workspaces
    { leaf = "workspaces", enabled = true, speed = 7, bezier = "menu_decel", style = "slide" },
    -- specialWorkspace
    { leaf = "specialWorkspaceIn", enabled = true, speed = 2.8, bezier = "emphasizedDecel", style = "slidevert" },
    { leaf = "specialWorkspaceOut", enabled = true, speed = 1.2, bezier = "emphasizedAccel", style = "slidevert" },
    -- zoom
    { leaf = "zoomFactor", enabled = true, speed = 3, bezier = "standardDecel" },
}

-- One animation of a style
local function on(leaf, speed, curve, style)
    local spring = curve == "c4_spring" or curve == "c4_bounce"
    return { leaf = leaf, enabled = true, speed = speed, bezier = not spring and curve or nil,
        spring = spring and curve or nil, style = style }
end
local function off(leaf)
    return { leaf = leaf, enabled = false }
end

-- What each style changes from BASE. The names are saved in config.json and offered by Nexus
-- (modules/caelestia/nexus/registry/RegHyprland.qml). Three rules (tools/tests/hypr-animations):
--   no layer animations and no zoomFactor: the shell's panels, bars and popups look the same in every style.
--   never workspacesIn or workspacesOut: the lock screen changes "workspaces" (modules/ii/lock/Lock.qml) for the way to
--   its empty workspace, and one of those two set here would win over it.
--   "workspaces" takes a bezier, never a spring: the lock screen puts it back as one.
local STYLES = {
    default = {},
    quick = {
        on("windowsIn", 1.5, "c4_snap", "popin 92%"),
        on("windowsOut", 1, "c4_snap", "popin 95%"),
        on("windowsMove", 1.6, "c4_snap", "slide"),
        on("fadeIn", 1.2, "c4_snap"),
        on("fadeOut", 0.9, "c4_snap"),
        on("workspaces", 2.5, "c4_snap", "slide"),
        on("specialWorkspaceIn", 1.5, "c4_snap", "slidevert"),
        on("specialWorkspaceOut", 0.8, "c4_snap", "slidevert"),
    },
    gentle = {
        on("windowsIn", 4.5, "c4_soft", "popin 94%"),
        on("windowsOut", 3.2, "c4_soft", "popin 96%"),
        on("windowsMove", 4.5, "c4_soft", "slide"),
        on("fadeIn", 4, "c4_soft"),
        on("fadeOut", 3, "c4_soft"),
        on("workspaces", 6, "c4_soft", "slidefade 15%"),
    },
    -- (popin 100%: the window keeps its size, so only the fade is seen)
    fade = {
        on("windowsIn", 2.5, "c4_soft", "popin 100%"),
        on("windowsOut", 2.5, "c4_soft", "popin 100%"),
        on("windowsMove", 2.5, "c4_soft", "slide"),
        on("fadeIn", 2.5, "c4_soft"),
        on("fadeOut", 2, "c4_soft"),
        on("workspaces", 3, "c4_soft", "fade"),
        on("specialWorkspaceIn", 2.5, "c4_soft", "fade"),
        on("specialWorkspaceOut", 2, "c4_soft", "fade"),
    },
    minimal = {
        off("windowsIn"),
        off("windowsOut"),
        off("windowsMove"),
        on("fadeIn", 1.2, "c4_soft"),
        on("fadeOut", 1, "c4_soft"),
        on("workspaces", 1.5, "c4_soft", "fade"),
        on("specialWorkspaceIn", 1.2, "c4_soft", "fade"),
        on("specialWorkspaceOut", 1, "c4_soft", "fade"),
    },
    springy = {
        on("windowsIn", 4, "c4_spring", "popin 75%"),
        on("windowsOut", 2, "emphasizedDecel", "popin 88%"),
        on("windowsMove", 4, "c4_spring", "slide"),
    },
    bounce = {
        on("windowsIn", 5, "c4_bounce", "popin 60%"),
        on("windowsOut", 2.2, "emphasizedAccel", "popin 70%"),
        on("windowsMove", 5, "c4_bounce", "slide"),
        on("workspaces", 5, "c4_over", "slide"),
    },
    rise = {
        on("windowsIn", 3.5, "emphasizedDecel", "slide bottom"),
        on("windowsOut", 2.5, "emphasizedAccel", "slide bottom"),
    },
    unfold = {
        on("windowsIn", 3.2, "emphasizedDecel", "gnomed"),
        on("windowsOut", 2.2, "emphasizedAccel", "gnomed"),
    },
    zoom = {
        on("windowsIn", 3.5, "emphasizedDecel", "popin 20%"),
        on("windowsOut", 2.5, "emphasizedAccel", "popin 20%"),
    },
    floors = {
        on("workspaces", 5, "emphasizedDecel", "slidevert"),
    },
    machine = {
        on("windowsIn", 1.8, "c4_even", "slide"),
        on("windowsOut", 1.8, "c4_even", "slide"),
        on("windowsMove", 1.8, "c4_even", "slide"),
        on("fadeIn", 1, "c4_even"),
        on("fadeOut", 1, "c4_even"),
        on("workspaces", 3, "c4_even", "slide"),
    },
    slow = {
        on("windowsIn", 9, "c4_soft", "popin 70%"),
        on("windowsOut", 7, "c4_soft", "popin 80%"),
        on("windowsMove", 9, "c4_soft", "slide"),
        on("fadeIn", 8, "c4_soft"),
        on("fadeOut", 6, "c4_soft"),
        on("workspaces", 12, "c4_soft", "slide"),
    },
}
M.styles = STYLES

local set = hl.animation
local yours = {} -- the animations set in custom/, in their order (see below)
local current = "default"
local fading = false -- see M.fade_workspaces

-- How workspaces change now: your own animation, else the style's, else the standard one. While they have to fade, one
-- that slides sideways fades instead, and not slower than 0.35 s; one that moves up and down stays as it is
local function set_workspaces()
    local spec
    for _, list in ipairs({ BASE, STYLES[current], yours }) do
        for _, s in ipairs(list) do
            if s.leaf == "workspaces" then spec = s end
        end
    end
    local style = spec.style or "slide"
    if fading and spec.enabled ~= false and style:find("^slide") and not style:find("vert", 1, true) then
        local copy = {}
        for key, value in pairs(spec) do copy[key] = value end
        copy.style, copy.speed = "fade", math.min(spec.speed or 3.5, 3.5)
        spec = copy
    end
    set(spec)
end

-- Changes to a style; a name that isn't one gives the standard look. BASE goes first, so nothing of the last style stays
function M.apply(name)
    current = STYLES[name] and name or "default"
    for _, spec in ipairs(BASE) do set(spec) end
    for _, spec in ipairs(STYLES[current]) do set(spec) end
    for _, spec in ipairs(yours) do set(spec) end
    if fading then set_workspaces() end
end

-- For the scrolling layout (layouts.lua says why). Only "workspaces" is set, the one the lock screen puts back
function M.fade_workspaces(on)
    if on == fading then return end
    fading = on
    set_workspaces()
end

-- The style picked in Nexus. No file yet, a broken one or an unknown name: the standard look
function M.chosen()
    local dir = os.getenv("XDG_CONFIG_HOME") or (HOME .. "/.config")
    local ok, name = pcall(function()
        local f = assert(io.open(dir .. "/illogical-impulse/config.json", "r"))
        local text = f:read("a")
        f:close()
        return require("hyprland.lib.json").decode(text).caelestia.windowAnimations.style
    end)
    return ok and STYLES[name] and name or "default"
end

M.apply(M.chosen())

-- The animations your files set after this one win over every style, also when the style changes later: they are kept
-- here and set again after a style's own
hl.animation = function(spec)
    if type(spec) == "table" then
        local copy = {}
        for key, value in pairs(spec) do copy[key] = value end
        yours[#yours + 1] = copy
    end
    return set(spec)
end

-- At the end of hyprland.lua: what is set from then on (the lock screen changes "workspaces" for a while) isn't yours
function M.finish()
    hl.animation = set
end

return M
