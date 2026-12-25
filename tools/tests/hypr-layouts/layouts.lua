-- caelestia4: runs HYPR/hyprland/layouts.lua (arg[1] = HYPR) against a stand-in `hl` that behaves as Hyprland 0.57 does
-- here: a rule adds to the one before it and changes no workspace by itself, setting general.layout looks at all of
-- them again. HOME: a made-up one. Prints "ok: ..." / "FAIL: ..." lines.
local hypr = arg[1]
package.path = hypr .. "/?.lua;" .. hypr .. "/?/init.lua;" .. package.path
HOME = os.getenv("HOME")
local FILE = HOME .. "/.local/state/caelestia4/workspace-layouts"

local fails = 0
local function check(cond, what)
    print((cond and "ok: " or "FAIL: ") .. what)
    if not cond then fails = fails + 1 end
end
local function read()
    local f = io.open(FILE, "r")
    if not f then return nil end
    local text = f:read("a")
    f:close()
    return text
end
local function write(text)
    local f = assert(io.open(FILE, "w"))
    f:write(text)
    f:close()
end

local global, rules, spaces, front, special, sent, ran, faded, pinched
local function space(id, name)
    local ws = { id = id, name = name, special = false, tiled_layout = global,
        addressable_name = id and tostring(id) or "name:" .. name }
    spaces[#spaces + 1] = ws
    return ws
end
local function refresh()
    for _, ws in ipairs(spaces) do ws.tiled_layout = rules[ws.addressable_name] or global end
end
-- A fresh Lua state, as after a login or a reload
local function load_module(layout)
    global, rules, spaces, special, sent, ran, faded, pinched = layout, {}, {}, nil, {}, {}, nil, nil
    front = space(3, "3")
    package.loaded["hyprland.animations"] = { fade_workspaces = function(on) faded = on end }
    package.loaded["hyprland.input"] = { plain_pinch = function(on) pinched = on end }
    hl = {
        get_config = function(key) return key == "general.layout" and global or nil end,
        config = function(t) global = t.general.layout; refresh() end,
        workspace_rule = function(r) rules[r.workspace] = r.layout or rules[r.workspace] end,
        get_active_workspace = function() return front end,
        get_active_special_workspace = function() return special end,
        exec_cmd = function(cmd) ran[#ran + 1] = cmd:match("hypr%-notice%.sh (.*)$") end,
        dispatch = function(d) sent[#sent + 1] = d.layout end,
        dsp = { layout = function(message) return { layout = message } end },
    }
    local M = dofile(hypr .. "/hyprland/layouts.lua")
    M.setup()
    refresh() -- Hyprland's own, once the config has loaded
    return M
end

-- one workspace
local M = load_module("dwindle")
check(next(rules) == nil and faded == false and pinched == false,
    "nothing saved: no rules, workspaces slide and the pinch is Hyprland's, as before")
M.toggle()
check(front.tiled_layout == "scrolling" and global == "dwindle", "Super+Y: this workspace scrolls, the others don't")
check(read() == "3\tscrolling\n", "it is saved")
check(faded == true and pinched == true, "workspaces fade while one scrolls, and the pinch is ours")
check(ran[1] == "layout-scrolling", "and the notice says so")
load_module("dwindle")
check(front.tiled_layout == "scrolling" and faded == true, "it still scrolls after a reload")
M = load_module("dwindle")
M.toggle()
check(front.tiled_layout == "dwindle" and rules["3"] == "dwindle", "a second press: the layout of the others again")
check(read() == "" and faded == false and pinched == false and ran[1] == "layout-tiled",
    "nothing is saved, workspaces slide, the pinch is Hyprland's, the notice says so")

-- a named workspace, beside a numbered one
M.toggle()
front = space(nil, "my mail")
M.toggle()
check(read() == "3\tscrolling\nname:my mail\tscrolling\n", "a named workspace is saved by its name, beside the other")
M.toggle()
check(read() == "3\tscrolling\n" and faded == true, "and leaving it there keeps the other one, and the fade")

-- a special workspace in front: nothing
special = { name = "special:music", special = true, tiled_layout = "dwindle" }
local notices = #ran
M.toggle()
check(read() == "3\tscrolling\n" and #ran == notices, "a special workspace keeps its layout")

-- every workspace scrolls (Nexus)
write("")
M = load_module("scrolling")
check(faded == true, "all of them scroll: workspaces fade")
M.toggle()
check(front.tiled_layout == "dwindle" and read() == "3\tdwindle\n", "Super+Y gives this one dwindle")
M.toggle()
check(front.tiled_layout == "scrolling" and read() == "", "and back")
M.toggle()
load_module("master")
check(front.tiled_layout == "master" and next(rules) == nil and faded == false,
    "left out of the scrolling, it isn't tied to dwindle: when Nexus goes to master, it does too")
load_module("scrolling")
check(front.tiled_layout == "dwindle", "and it is left out again when all of them scroll again")
write("")
M = load_module("monocle")
M.toggle()
M.toggle()
check(front.tiled_layout == "monocle" and read() == "", "a layout only your own config sets comes back too")

-- a rule of your own that wins over the one Super+Y makes (hyprland.lua says which)
M = load_module("dwindle")
local ours = hl.workspace_rule
hl.workspace_rule = function(r) ours({ workspace = r.workspace, layout = "master" }) end
M.toggle()
M.toggle()
check(front.tiled_layout == "master" and read() == "" and faded == false and table.concat(ran, " ") ==
    "layout-scrolling layout-tiled", "where a rule of yours wins, the second press still takes the first one back")

-- a file with nonsense in it, and none
write("3 scrolling\n4\tspiral\nname:\tmaster\n-5\tscrolling\n\n5\tmaster\n6\tscrolling\textra\nname:a b\tscrolling\n")
load_module("scrolling")
local got = {}
for key, layout in pairs(rules) do got[#got + 1] = key .. "=" .. layout end
table.sort(got)
check(table.concat(got, " ") == "5=master name:a b=scrolling", "lines that make no sense are skipped")
os.remove(FILE)
check(pcall(load_module, "dwindle") and next(rules) == nil, "a missing file is nothing saved")

-- the width keys
M = load_module("dwindle")
local function says(layout, what)
    sent, front.tiled_layout = {}, layout
    what()
    return table.concat(sent, ",")
end
local function both() M.resize(-1); M.resize(1) end
check(says("dwindle", both) == "splitratio -0.1,splitratio +0.1", "dwindle: the split, as before")
check(says("master", both) == "mfact -0.05,mfact +0.05", "master: the big window")
check(says("scrolling", both) == "colresize -0.1,colresize +0.1", "scrolling: the column")
check(says("monocle", both) == "", "another layout: nothing, where Hyprland would show an error")
check(says("scrolling", M.next_width) == "colresize +conf" and says("dwindle", M.next_width) == "",
    "Super+Shift+Y: the next width, in the scrolling layout only")
special = { name = "special:music", special = true, tiled_layout = "scrolling" }
check(says("dwindle", both) == "colresize -0.1,colresize +0.1", "a special workspace in front counts, not the one behind it")

-- input.lua: fullscreen that ends when another window gets the focus, for the pinch and for programs that ask for it
local PINCH = "3 pinch"
local gestures, errors, options, asked
local function load_input(old) -- old: a Hyprland without the option (before 0.57)
    gestures, errors, options, asked = {}, {}, {}, {}
    hl = {
        get_config = function(key)
            if key == "binds.client_requested_fs_uses_layout_handler" and not old then return true end
        end,
        config = function(t) for key, value in pairs(t.binds or {}) do options[key] = value end end,
        gesture = function(g) -- as Hyprland: a second one is refused, and so is taking away one that isn't there
            local key = g.fingers .. " " .. g.direction
            if (g.action == "unset") ~= (gestures[key] ~= nil) then errors[#errors + 1] = key end
            if g.action == "unset" then gestures[key] = nil else gestures[key] = gestures[key] or g.action end
        end,
        dispatch = function(d) asked[#asked + 1] = d end,
        dsp = { window = { fullscreen = function(a) return a end } },
    }
    return dofile(hypr .. "/hyprland/input.lua")
end
local input = load_input()
check(options.client_requested_fs_uses_layout_handler == false, "a program's own fullscreen isn't left to the layout")
local stock = hl.gesture
input.finish()
check(hl.gesture ~= stock, "after your files, hl.gesture is Hyprland's again")
input.plain_pinch(false)
check(gestures[PINCH] == "fullscreen", "the pinch is Hyprland's own while nothing scrolls")
input.plain_pinch(true)
input.plain_pinch(true)
if type(gestures[PINCH]) == "function" then gestures[PINCH]() end
check(#asked == 1 and asked[1].mode == "fullscreen" and asked[1].action == "toggle" and asked[1].layout_aware == false,
    "while one scrolls it does what Super+F does")
input.plain_pinch(false)
check(gestures[PINCH] == "fullscreen" and #errors == 0, "and it is Hyprland's own again after that, without an error")
input = load_input()
hl.gesture({ fingers = 3, direction = "pinch", action = "unset" })
hl.gesture({ fingers = 3, direction = "pinch", action = "float" })
input.finish()
input.plain_pinch(true)
check(gestures[PINCH] == "float" and #errors == 0, "a pinch of your own stays")
input = load_input()
hl.gesture({ fingers = 3, direction = "pinch", action = "unset" })
input.finish()
input.plain_pinch(true)
check(gestures[PINCH] == nil and #errors == 0, "and so does none")
input = load_input()
hl.gesture({ fingers = 4, direction = "pinch", action = "float" })
hl.gesture({ fingers = 3, direction = "swipe", action = "unset" })
input.finish()
input.plain_pinch(true)
check(type(gestures[PINCH]) == "function" and #errors == 0, "other gestures of yours don't count")
load_input(true)
check(options.client_requested_fs_uses_layout_handler == nil and options.scroll_event_delay == 0,
    "a Hyprland before 0.57 isn't given an option it would show an error for")

-- the keys
local called, binds = {}, {}
package.loaded["hyprland.layouts"] = {
    toggle = function() called[#called + 1] = "toggle" end,
    next_width = function() called[#called + 1] = "next_width" end,
    resize = function(sign) called[#called + 1] = "resize " .. sign end,
}
local function proxy()
    return setmetatable({}, { __index = proxy, __call = function(_, a) return { args = a } end })
end
hl = setmetatable({ bind = function(keys, action, opts) binds[keys] = { action = action, opts = opts or {} } end,
    define_submap = function() end }, { __index = proxy })
require("hyprland.lib")
is_file_exists = function() return false end -- no custom/variables.lua
require("hyprland.keybinds")
for _, keys in ipairs({ "SUPER + Y", "SUPER + SHIFT + Y", "SUPER + Semicolon", "SUPER + Apostrophe" }) do
    binds[keys].action()
    check((binds[keys].opts.description or ""):find("^Window: "), keys .. " has a name in Nexus")
end
check(table.concat(called, ",") == "toggle,next_width,resize -1,resize 1", "and each does its part")
for _, keys in ipairs({ "SUPER + D", "SUPER + F", "SUPER + ALT + F" }) do
    check(binds[keys].action.args.layout_aware == false, keys .. ": ends when another window gets the focus, in every layout")
end

os.exit(fails == 0 and 0 or 1)
