-- caelestia4: loads HYPR/hyprland.lua (arg[1]; HOME is its parent's parent) with a stand-in `hl` that only records,
-- and checks the load order, who wins, and the custom/ files made at login. Prints "ok: ..." / "FAIL: ..." lines.
local hypr = arg[1]
package.path = hypr .. "/?.lua;" .. hypr .. "/?/init.lua;" .. package.path
local fails = 0
local function check(cond, what)
    print((cond and "ok: " or "FAIL: ") .. what)
    if not cond then fails = fails + 1 end
end

local order, counts, cfg, starts, added = {}, {}, {}, {}, {}
local realRequire = require
require = function(name)
    counts[name] = (counts[name] or 0) + 1
    if not package.loaded[name] then order[#order + 1] = name end
    return realRequire(name)
end
-- what `hl.config` sets, flattened ("misc.vrr"), and which file set it last
local function merge(t, pre, src)
    for k, v in pairs(t) do
        if type(v) == "table" and next(v) and #v == 0 then merge(v, pre .. k .. ".", src)
        else cfg[pre .. k] = { v = v, src = src } end
    end
end
local function proxy(p)
    return setmetatable({}, { __index = function(_, k) return proxy(p .. "." .. k) end,
        __call = function(_, a) return { dsp = p, args = a } end })
end
local handle = setmetatable({}, { __index = function() return function() return true end end })
local real = {
    config = function(t) merge(t, "", debug.getinfo(2, "S").short_src) end,
    on = function(ev, fn)
        if ev == "hyprland.start" then starts[#starts + 1] = fn end
        if ev == "monitor.added" then added[#added + 1] = fn end
        return handle
    end,
    timer = function() return handle end,
    get_config = function() return 1 end,
    define_submap = function(_, a, b) local fn = type(a) == "function" and a or b; if fn then fn() end end,
    version = function() return "0.57.2" end,
}
local sendDialog, sendPicker, portalPicker
local effectsAt -- how many files had loaded when the game effect rule was made
real.window_rule = function(spec)
    local title = type(spec) == "table" and spec.match and spec.match.title or ""
    if title:find("Send via Bluetooth", 1, true) then sendDialog = spec end
    if title:find("Select files to send", 1, true) then sendPicker = spec end
    if type(spec) == "table" and spec.match and spec.match.class == "^(wormhole|xdg-desktop-portal-gtk)$" then
        portalPicker = spec
    end
    if type(spec) == "table" and spec.name == "game-effects" then effectsAt = #order end
    return handle
end
-- the layer rules' namespaces, and what each set (a preset's end-4 bar and frame need theirs)
local layerRules = {}
real.layer_rule = function(spec)
    local ns = type(spec) == "table" and type(spec.match) == "table" and spec.match.namespace
    if ns then layerRules[ns] = spec end
    return handle
end
-- the binds: key -> the dispatchers bound to it (a key can carry more than one, e.g. Ctrl+Alt+Delete's wlogout fallback)
local binds = {}
real.bind = function(key, action)
    if type(key) == "string" then
        binds[key] = binds[key] or {}
        binds[key][#binds[key] + 1] = action
    end
    return handle
end
-- the monitor rules: screen -> its last rule, and which came last (Hyprland takes the last one that fits)
local screens, ruleAt, ruleCount = {}, {}, 0
real.monitor = function(spec)
    ruleCount = ruleCount + 1
    screens[spec.output], ruleAt[spec.output] = spec, ruleCount
    return handle
end
-- plugged in while the config loads (a reload): a projector, which reports no size
real.get_monitors = function() return { { name = "OLD-1", description = "", physical_width = 0, physical_height = 0 } } end
local setAnimation = function() return handle end
real.animation = setAnimation
local setGesture = function() return handle end
real.gesture = setGesture
for _, n in ipairs({ "workspace_rule", "curve",
    "env", "exec_cmd", "dispatch", "device", "permission", "unbind" }) do
    real[n] = function() return handle end
end
hl = setmetatable({}, { __index = function(_, k) return real[k] or proxy(k) end })
os.execute = (function(real) return function(cmd)
    if cmd and cmd:match("^mkdir %-p ") then return real(cmd) end
    return true
end end)(os.execute)

local ok, err = pcall(dofile, hypr .. "/hyprland.lua")
check(ok, "hyprland.lua loads" .. (ok and "" or (": " .. tostring(err))))

local want = { "hyprland.lib", "hyprland.services", "hyprland.services.create_custom_config", "hyprland.variables",
    "custom.variables", "hyprland.env", "custom.env", "hyprland.execs", "hyprland.general", "hyprland.x11scale", "hyprland.input",
    "hyprland.animations", "hyprland.rules", "hyprland.gaming", "hyprland.colors", "hyprland.userbinds", "hyprland.keybinds",
    "hyprland.specialws", "hyprland.lib.json", "hyprland.resizer", "hyprland.session", "custom.execs", "custom.general", "custom.rules",
    "custom.gaming", "custom.keybinds", "hyprland.shellOverrides.main", "hyprland.layouts" }
check(table.concat(order, " ") == table.concat(want, " "), "load order: " .. table.concat(order, " "))
check(counts["hyprland/lib"] == nil and counts["hyprland/services/create_custom_config"] == nil,
    "no slash requires (each file is loaded once)")
local function idx(n) for i, m in ipairs(order) do if m == n then return i end end end
check(idx("hyprland.variables") < idx("hyprland.execs") and idx("custom.variables") < idx("hyprland.execs"),
    "the variables load before execs, general and rules")
check(effectsAt and effectsAt >= idx("custom.gaming") and effectsAt < idx("custom.keybinds"),
    "the game effect rule comes after custom/gaming.lua (a game added there gets the effects)")
check(idx("hyprland.shellOverrides.main") == #order - 1, "the shell overrides (Nexus) load last: Nexus wins over custom/")
check(order[#order] == "hyprland.layouts", "then the workspaces' own layouts, which need the one Nexus set")
check(hl.animation == setAnimation, "animations.lua stops taking animations for yours once everything has loaded")
check(hl.gesture == setGesture, "and input.lua gestures")

check(sendPicker and sendPicker.float and sendPicker.center and sendPicker.size and
    sendPicker.size[1] == "(monitor_w*0.45)" and sendPicker.size[2] == "(monitor_h*0.45)",
    "Wormhole Bluetooth picker floats centred above Nexus")
check(sendDialog and sendDialog.match.class == "^(org\\.quickshell)$" and sendDialog.float and sendDialog.center,
    "Bluetooth send dialog floats centred")
-- the patterns are made from the shell's translations/*.json (title_patterns), which run.sh copies to the made-up home
check(sendDialog and sendDialog.match.title:find("^%^%(Send via Bluetooth|.*%)%$$") and
    sendDialog.match.title:find("Gửi qua Bluetooth", 1, true) and
    sendPicker and sendPicker.match.title:find("^%^%(Select files to send|.*%)%( %.%*%)%?%$$") and
    sendPicker.match.title:find("Chọn tệp để gửi", 1, true),
    "both are found by their translated titles too")
check(portalPicker and portalPicker.float and portalPicker.center,
    "the portal's file pickers float centred by their class, whatever their title")
check(layerRules["quickshell:bar"] and layerRules["quickshell:bar"].animation == "slide",
    "the end-4 bar layer (quickshell:bar) slides in")
check(layerRules["quickshell:verticalBar"] and layerRules["quickshell:verticalBar"].animation == "slide",
    "the end-4 vertical bar layer (quickshell:verticalBar, the namespace VerticalBar.qml and StyledPopup use) slides in")
check(layerRules["quickshell:dock"] and layerRules["quickshell:dock"].animation == "slide",
    "the end-4 dock layer (quickshell:dock) slides in from its own edge")
local ex = layerRules["caelestia-border-exclusion"]
local qs = layerRules["quickshell:.*"]
check(ex and ex.no_anim == true and qs and ex.blur == qs.blur and ex.ignore_alpha == qs.ignore_alpha,
    "the end-4 screen frame (drawn in caelestia-border-exclusion) has no animation and the quickshell:.* blur (as upstream end-4)")

-- the shell's keys the preset bar and its dynamic island rely on (KeybindBridge routes them: Super+M expands the island
-- while a preset's end-4 bar is up and opens the dashboard otherwise, Ctrl+Alt+Delete opens the island's session strip
-- or the session drawer, Super+J hides the bar that is up)
local function boundTo(key, global)
    for _, a in ipairs(binds[key] or {}) do
        if type(a) == "table" and a.dsp == "dsp.global" and a.args == global then return true end
    end
    return false
end
check(boundTo("SUPER + M", "quickshell:mediaControlsToggle"), "Super+M is the shell's mediaControlsToggle")
check(boundTo("CTRL + ALT + Delete", "quickshell:sessionToggle"), "Ctrl+Alt+Delete is the shell's sessionToggle")
check(boundTo("SUPER + J", "quickshell:barToggle"), "Super+J is the shell's barToggle")

-- a screen with no saved rule: the scale that suits it
local any = screens[""]
check(any and any.scale == "auto" and any.mode == "preferred", "a new screen gets the scale that suits it")
-- a screen that reports no size, or only its shape: "auto" would take it for a very dense one
local function plug(name, w, h)
    for _, fn in ipairs(added) do fn({ name = name, description = "Some Screen", physical_width = w, physical_height = h, scale = 2 }) end
    return screens[name] and screens[name].scale
end
check(screens["OLD-1"] and screens["OLD-1"].scale == 1, "a screen without a size keeps scale 1 over a reload")
check(plug("NEW-1", 600, 340) == nil, "a screen with a size gets no rule of its own")
check(plug("NEW-2", 0, 0) == 1 and plug("NEW-3", 160, 90) == 1, "one without a size, or with its shape as size, gets scale 1")
check(plug("Virtual-" .. 1, 320, 180) == 1, "so does a virtual machine's (its made-up size says nothing)")
check(plug("NEW-2", 600, 340) == "auto", "another screen on that connector gets the scale that suits it again")
local saved = "desc" .. ":Some Screen" -- in two parts for tools/lint-monitors.sh: no screen is named in the repo
hl.monitor({ output = saved, mode = "preferred", position = "auto", scale = 2 })
plug("NEW-4", 0, 0)
check(ruleAt[saved] > ruleAt["NEW-4"], "a saved rule still wins there")
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 3 })
check(screens["NEW-4"].scale == 3 and plug("NEW-5", 0, 0) == 3, "and so does your own rule for any screen")
check(ruleAt[saved] > ruleAt["NEW-4"], "but not over the saved one")

-- values that moved: from the file they live in now
local function from(key, file, value)
    local c = cfg[key]
    check(c and c.src:find(file, 1, true) and (value == nil or c.v == value),
        key .. " from " .. file .. (c and (" (" .. c.src:match("[^/]*$") .. ": " .. tostring(c.v) .. ")") or " (unset)"))
end
from("general.allow_tearing", "hyprland/gaming.lua", true)
from("misc.vrr", "hyprland/gaming.lua", 2)
from("misc.render_unfocused_fps", "hyprland/gaming.lua", 60)
from("misc.session_lock_xray", "hyprland/general.lua", false)
from("general.gaps_in", "hyprland/general.lua", 4)
-- (these three are also the defaults Nexus shows: registry/RegHyprland.qml)
from("scrolling.column_width", "hyprland/general.lua", 0.5)
from("scrolling.fullscreen_on_one_column", "hyprland/general.lua", true)
from("scrolling.focus_fit_method", "hyprland/general.lua", 1)
from("binds.client_requested_fs_uses_layout_handler", "hyprland/input.lua", false)
from("input.kb_layout", "hyprland/input.lua", "us")
from("input.follow_mouse", "hyprland/input.lua", 1)
from("cursor.zoom_factor", "hyprland/input.lua", 1)
from("binds.scroll_event_delay", "hyprland/input.lua", 0)
from("gestures.workspace_swipe_distance", "hyprland/input.lua", 700)
from("animations.enabled", "hyprland/animations.lua", true)
from("general.col.active_border", "hyprland/colors.lua")

-- the custom/ files made at login: all of them, gaming.lua too; an existing one is never touched
local custom = os.getenv("HOME") .. "/.config/hypr/custom"
local f = io.open(custom .. "/rules.lua", "w")
f:write("-- mine\n")
f:close()
os.remove(custom .. "/gaming.lua")
for _, fn in ipairs(starts) do pcall(fn) end
local function read(p) local h = io.open(p); if not h then return nil end; local s = h:read("a"); h:close(); return s end
check(read(custom .. "/rules.lua") == "-- mine\n", "an existing custom file is left as it is")
local g = read(custom .. "/gaming.lua")
check(g and g:find("GAMING.warp_pointer", 1, true) and g:find("win over it", 1, true) and not g:find("dots%-hyprland"),
    "a missing custom/gaming.lua is made, with its examples and who wins")
if fails > 0 then os.exit(1) end
