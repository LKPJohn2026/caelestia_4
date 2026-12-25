-- caelestia4: runs HYPR/hyprland/animations.lua (arg[1] = HYPR) against a stand-in `hl` that refuses what Hyprland
-- refuses. arg[2]: the settings catalogue; HOME: a made-up one. Prints "ok: ..." / "FAIL: ..." lines.
local hypr, catalogue = arg[1], arg[2]
package.path = hypr .. "/?.lua;" .. package.path
HOME = os.getenv("HOME")
local CONFIG = HOME .. "/.config/illogical-impulse/config.json"
local json = require("hyprland.lib.json")

local fails = 0
local function check(cond, what)
    print((cond and "ok: " or "FAIL: ") .. what)
    if not cond then fails = fails + 1 end
end

-- What Hyprland 0.57 takes for a style, by leaf (styleValidInConfigVar in its AnimationManager.cpp)
local SIDES = { left = true, right = true, top = true, bottom = true }
local function valid_style(leaf, style)
    if style == nil then return true end
    local percent = tonumber(style:match("^%a+ (%d+)%%$"))
    if leaf:find("^windows") then
        return style == "slide" or style == "gnomed" or SIDES[style:match("^slide (%a+)$")] ~= nil
            or (style:find("^popin ") and percent ~= nil and percent <= 100)
    elseif leaf:find("^workspaces") or leaf:find("^specialWorkspace") then
        return style == "slide" or style == "slidevert" or style == "fade"
            or (style:find("^slidefade") ~= nil and percent ~= nil and percent <= 100)
    elseif leaf:find("^layers") then
        return style:find("^popin ") and percent ~= nil
    end
    return false -- fades, the border and the zoom have none
end

-- Loads the module as a fresh Lua state would. Returns it, the last spec of each leaf, every spec in order, and what
-- was wrong with them
local function load_module()
    local curves, last, calls, wrong = {}, {}, {}, {}
    local function bad(what) wrong[#wrong + 1] = what end
    hl = {
        config = function(t) last.enabled = t.animations.enabled end,
        curve = function(name, c)
            if c.type == "bezier" then
                for _, p in ipairs(c.points) do
                    if #p ~= 2 or p[1] < -1 or p[1] > 2 or p[2] < -1 or p[2] > 2 then bad("curve " .. name) end
                end
                if #c.points ~= 2 then bad("curve " .. name) end
            elseif not (c.type == "spring" and c.mass > 0.5 and c.stiffness > 0.5 and c.damping > 0.5) then
                bad("curve " .. name)
            end
            curves[name] = c.type
        end,
        animation = function(a)
            calls[#calls + 1] = a
            last[a.leaf] = a
            if a.enabled == false then return end
            if type(a.speed) ~= "number" or a.speed <= 0 or a.speed > 100 then bad(a.leaf .. ": speed") end
            local kind = a.spring and "spring" or "bezier"
            if (a.spring and a.bezier) or curves[a[kind] or ""] ~= kind then bad(a.leaf .. ": curve") end
            if not valid_style(a.leaf, a.style) then bad(a.leaf .. ": style " .. tostring(a.style)) end
        end,
    }
    package.loaded["hyprland.animations"] = nil
    local M = require("hyprland.animations")
    return M, last, calls, wrong
end
local function config(text)
    os.remove(CONFIG)
    if text then
        local f = assert(io.open(CONFIG, "w"))
        f:write(text)
        f:close()
    end
end
local function with_style(style)
    config(json.encode({ caelestia = { windowAnimations = { style = style } } }))
end
local function text(a)
    if a == nil then return "(none)" end
    return table.concat({ a.leaf, tostring(a.enabled), tostring(a.speed), a.bezier or "", a.spring or "", a.style or "" }, "|")
end
local function all(last)
    local out = {}
    for leaf, a in pairs(last) do if leaf ~= "enabled" then out[#out + 1] = text(a) end end
    table.sort(out)
    return table.concat(out, "\n")
end

-- The look before there were styles, as it was written then
local TODAY = [[
windowsIn|true|3|emphasizedDecel||popin 80%
fadeIn|true|3|emphasizedDecel||
windowsOut|true|2|emphasizedDecel||popin 90%
fadeOut|true|2|emphasizedDecel||
windowsMove|true|3|emphasizedDecel||slide
border|true|10|emphasizedDecel||
layersIn|true|2.7|emphasizedDecel||popin 93%
layersOut|true|2.4|menu_accel||popin 94%
fadeLayersIn|true|0.5|menu_decel||
fadeLayersOut|true|2.7|stall||
workspaces|true|7|menu_decel||slide
specialWorkspaceIn|true|2.8|emphasizedDecel||slidevert
specialWorkspaceOut|true|1.2|emphasizedAccel||slidevert
zoomFactor|true|3|standardDecel||
]]
config(nil)
local M, last, calls, wrong = load_module()
local lines = {}
for _, a in ipairs(calls) do lines[#lines + 1] = text(a) .. "\n" end
check(table.concat(lines) == TODAY, "without a setting: today's 14 animations, in their order, and nothing else")
check(last.enabled == true and #wrong == 0, "animations are on, and Hyprland takes all of it " .. table.concat(wrong, ", "))
local standard = all(last)

-- every style
local SHELL_OWN = { layersIn = true, layersOut = true, fadeLayersIn = true, fadeLayersOut = true, zoomFactor = true }
local names = {}
for name in pairs(M.styles) do names[#names + 1] = name end
table.sort(names)
local seen = {}
for _, name in ipairs(names) do
    local problems = {}
    for _, a in ipairs(M.styles[name]) do
        if SHELL_OWN[a.leaf] or not standard:find("%f[%w]" .. a.leaf .. "|") then problems[#problems + 1] = "sets " .. a.leaf end
        if a.leaf == "workspaces" and not a.bezier then problems[#problems + 1] = "workspaces without a bezier" end
    end
    with_style(name)
    local _, now, _, bad = load_module()
    for _, b in ipairs(bad) do problems[#problems + 1] = b end
    local look = all(now)
    if seen[look] then problems[#problems + 1] = "looks like " .. seen[look] end
    seen[look] = name
    -- live, from another style and back
    config(nil)
    local m2, live = load_module()
    m2.finish()
    m2.apply("minimal")
    m2.apply(name)
    if all(live) ~= look then problems[#problems + 1] = "differs when picked live" end
    m2.apply("default")
    if all(live) ~= standard then problems[#problems + 1] = "leaves something behind" end
    check(#problems == 0, name .. " " .. table.concat(problems, ", "))
end

-- the names Nexus offers
local offered
local f = assert(io.open(catalogue, "r"))
for line in f:lines() do
    if line:find('"id": "e4:caelestia.windowAnimations.style"', 1, true) then
        offered = {}
        for _, o in ipairs(json.decode((line:gsub(",%s*$", ""))).options) do offered[#offered + 1] = o.value or o end
        table.sort(offered)
    end
end
f:close()
check(offered and table.concat(offered, " ") == table.concat(names, " "), "Nexus offers exactly these styles")

-- what config.json may hold
for what, content in pairs({
    ["an unknown style"] = '{"caelestia":{"windowAnimations":{"style":"nope"}}}',
    ["a number"] = '{"caelestia":{"windowAnimations":{"style":5}}}',
    ["a file without the setting"] = '{"caelestia":{}}',
    ["a half-written file"] = '{"caelestia":{"windowAnimations":{"style":"bou',
    ["an empty file"] = "",
}) do
    config(content)
    local _, now, _, bad = load_module()
    check(all(now) == standard and #bad == 0, what .. " gives the standard look")
end

-- your own, from custom/
with_style("bounce")
local own = { leaf = "windowsIn", enabled = true, speed = 1, bezier = "menu_decel", style = "slide" }
M, last = load_module()
hl.animation(own)
check(text(last.windowsIn) == text(own), "an animation from custom/ is set at once")
own.speed = 50 -- a table you use again for the next one
M.finish()
M.apply("slow")
check(last.windowsIn.speed == 1 and last.windowsIn.style == "slide" and last.windowsOut.speed == 7,
    "and stays yours in another style, which sets the rest")
hl.animation({ leaf = "workspaces", enabled = true, speed = 7, bezier = "menu_decel", style = "slidevert" }) -- the lock
M.apply("slow")
check(last.workspaces.style == "slide" and last.workspaces.speed == 12, "what is set after the config has loaded isn't kept")

-- the fade the scrolling layout asks for
M.finish()
for _, name in ipairs(names) do
    with_style(name)
    M, last = load_module()
    local before = all(last)
    local ws = last.workspaces
    local sideways = ws.style == "slide" or ws.style:find("^slidefade ") ~= nil
    M.fade_workspaces(true)
    local now = last.workspaces
    local good = sideways and now.style == "fade" and now.speed == math.min(ws.speed, 3.5) and now.bezier == ws.bezier
        or not sideways and text(now) == text(ws)
    M.apply("minimal")
    M.apply(name)
    good = good and text(last.workspaces) == text(now)
    M.fade_workspaces(false)
    check(good and all(last) == before, name .. ": " .. (sideways and "fades instead of sliding sideways" or "stays as it is")
        .. ", also when picked live, and then as before")
end
with_style("default")
M, last = load_module()
hl.animation({ leaf = "workspaces", enabled = true, speed = 2, bezier = "stall" })
M.finish()
M.fade_workspaces(true)
check(last.workspaces.style == "fade" and last.workspaces.speed == 2 and last.workspaces.bezier == "stall",
    "your own, which slides when it names no style, fades too")
M, last = load_module()
hl.animation({ leaf = "workspaces", enabled = false })
M.finish()
M.fade_workspaces(true)
check(last.workspaces.enabled == false, "switched off by you, it stays off")

os.exit(fails == 0 and 0 or 1)
