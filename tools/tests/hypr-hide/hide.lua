-- caelestia4: runs hyprland/hidewindows.lua (arg[1]) against a stand-in `hl` whose window.move really moves the
-- window, and checks Super+H's toggle. Prints "ok: ..." / "FAIL: ..." lines.
local state = { ws = nil, windows = {} }
local function ws_obj(name)
    local id = tonumber(name)
    return { name = name, id = id or (name:find("^special:") and -1 or -2), special = name:find("^special:") ~= nil,
        addressable_name = id and name or (name:find("^special:") and name or "name:" .. name) }
end
-- a move's workspace argument -> the workspace's name
local function resolve(target)
    return (target:gsub("^name:", ""))
end
hl = {
    get_active_workspace = function() return state.ws end,
    get_windows = function() return state.windows end,
    dispatch = function(d) assert(d and d.fn, "dispatch without a dispatcher"); d.fn() end,
    dsp = { window = { move = function(a)
        return { fn = function()
            assert(a.follow == false, "a move follows the window")
            a.window.workspace = ws_obj(resolve(a.workspace))
        end }
    end } },
}
local mod = dofile(arg[1])

local fails = 0
local function check(cond, what)
    print((cond and "ok: " or "FAIL: ") .. what)
    if not cond then fails = fails + 1 end
end
local function win(t, ws, pinned)
    return { title = t, workspace = ws_obj(ws), pinned = pinned or false }
end
local function where(w) return w.workspace.name end

local a, b, p, other = win("a", "1"), win("b", "1"), win("pinned", "1", true), win("other", "2")
state.windows = { a, b, p, other }
state.ws = ws_obj("1")
mod.toggle()
check(where(a) == "special:hidden-1" and where(b) == "special:hidden-1", "hides the workspace's windows on special:hidden-1")
check(where(p) == "1", "a pinned window stays")
check(where(other) == "2", "another workspace's window stays")
mod.toggle()
check(where(a) == "1" and where(b) == "1", "a second press brings them back")
check(where(other) == "2", "nothing comes from another workspace")

-- a window opened while the others are hidden: the press hides it too, the next brings all of them back
mod.toggle()
local c = win("c", "1")
table.insert(state.windows, c)
mod.toggle()
check(where(c) == "special:hidden-1" and where(a) == "special:hidden-1", "a new window is hidden with the others")
mod.toggle()
check(where(a) == "1" and where(c) == "1", "and all come back")

-- on workspace 2, workspace 1's hidden windows stay hidden
mod.toggle() -- hide 1's
state.ws = ws_obj("2")
mod.toggle() -- hide 2's
check(where(other) == "special:hidden-2", "workspace 2 has its own")
mod.toggle()
check(where(other) == "2" and where(a) == "special:hidden-1", "showing 2's leaves 1's hidden")
state.ws = ws_obj("1")
mod.toggle()
check(where(a) == "1", "1's come back on 1")

-- a named workspace: a safe special name, and back by name:<name>
local n = win("n", "my ws")
table.insert(state.windows, n)
state.ws = ws_obj("my ws")
mod.toggle()
check(where(n) == "special:hidden-my_ws", "a named workspace's go to special:hidden-my_ws")
mod.toggle()
check(where(n) == "my ws", "and back by its name")

-- a special workspace shown: nothing moves
state.ws = ws_obj("special:special")
local s = win("s", "special:special")
table.insert(state.windows, s)
mod.toggle()
check(where(s) == "special:special", "does nothing on a special workspace")

check(mod.is_hidden("special:hidden-1") and not mod.is_hidden("special:music") and not mod.is_hidden(nil), "is_hidden")

os.exit(fails == 0 and 0 or 1)
