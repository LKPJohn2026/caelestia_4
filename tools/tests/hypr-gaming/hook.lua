-- caelestia4: runs hyprland/gaming.lua (arg[1]) with a stand-in `hl` and checks its pointer hook (hyprwm/Hyprland#5992):
-- when it moves the cursor, where to, and when it does nothing. Prints "ok: ..." / "FAIL: ..." lines.
local handlers, timers, moves, rules = {}, {}, {}, {}
local state = { cursor = { x = 10.7, y = 20.2 }, ws = { id = 3 }, hyprlock = false, pgrep = 0 }
local function proxy(p)
    return setmetatable({}, { __index = function(_, k) return proxy(p .. "." .. k) end,
        __call = function(_, a) return { dsp = p, args = a } end })
end
hl = setmetatable({
    config = function() end,
    window_rule = function(spec) rules[#rules + 1] = spec; return { set_enabled = function() end } end,
    on = function(ev, fn) handlers[ev] = fn end,
    timer = function(fn, o) timers[#timers + 1] = { fn = fn, o = o } end,
    get_active_window = function() return state.win end,
    get_active_workspace = function() return state.ws end,
    get_cursor_pos = function() return state.cursor end,
    dispatch = function(d) moves[#moves + 1] = d end,
}, { __index = function(_, k) return proxy(k) end })
-- the hook's only command: pgrep for a running hyprlock, read from its output. os.execute behaves as inside Hyprland,
-- which never gives it the exit status
os.execute = function() return nil, "No child processes", 10 end
io.popen = function(cmd)
    state.pgrep = state.pgrep + 1
    assert(cmd:find("pgrep", 1, true) and cmd:find("hyprlock", 1, true), "unexpected command: " .. cmd)
    local out = state.hyprlock and "4242\n" or ""
    return { read = function() return out end, close = function() return nil end }
end
local mod = dofile(arg[1])

local fails = 0
local function check(cond, what)
    print((cond and "ok: " or "FAIL: ") .. what)
    if not cond then fails = fails + 1 end
end
local function fire(ev, w)
    if handlers[ev] then handlers[ev](w or {}) end
    local t = timers
    timers = {}
    for _, x in ipairs(t) do x.fn() end
    local m = moves
    moves = {}
    return m
end
local function at(m)
    local d = m[#m]
    return d and d.dsp == "dsp.cursor.move" and (d.args.x .. "," .. d.args.y) or "none"
end

check(handlers["workspace.active"] and handlers["window.active"], "listens to workspace.active and window.active")
check(type(GAMING) == "table" and GAMING.warp_pointer == true and GAMING.warp_delay == 60, "GAMING = { warp_pointer = true, warp_delay = 60 }")

-- the effect rule is made by addEffects() (hyprland.lua calls it after custom/gaming.lua), from GAMING.effects
local function effectsRule()
    for _, r in ipairs(rules) do if r.name == "game-effects" then return r end end
end
check(effectsRule() == nil and type(mod) == "table" and type(mod.addEffects) == "function",
    "no effect rule while the file loads: addEffects() makes it")
GAMING.effects.immediate = false
mod.addEffects()
local r = effectsRule()
check(r and r.match.tag == "game" and r.immediate == false and r.render_unfocused == true and r.no_shortcuts_inhibit == true
    and GAMING_RULES.effects ~= nil, "addEffects(): one rule on the tag, with GAMING.effects as custom/gaming.lua left it")
GAMING.effects.immediate = true

local game = { mapped = true, visible = true, hidden = false, tags = { "game*" }, at = { x = 0, y = 0 }, size = { x = 100, y = 100 } }
state.win = game
check(at(fire("workspace.active")) == "10,20", "cursor inside a game: moved to the same point, whole pixels")
state.cursor = { 500, 500 }
game.tags = "game*"
check(at(fire("workspace.active")) == "50,50", "cursor outside: moved to the window's centre (tags as a string too)")
game.at, game.size = { 11, 21 }, { 101, 51 }
check(at(fire("workspace.active")) == "61,46", "the centre of an odd-sized window is whole pixels")
game.at, game.size = { x = 0, y = 0 }, { x = 100, y = 100 }
game.tags = { "game" }
check(at(fire("window.active", game)) == "50,50", "a game becoming the active window (static tag) gets the move")
game.tags = { "gamer*", "other" }
check(#fire("workspace.active") == 0 and #fire("window.active", game) == 0, "never for a window without the game tag")
game.tags = { "game*" }
state.win = nil
check(#fire("workspace.active") == 0, "nothing on an empty workspace")
state.win = game
game.visible = false
check(#fire("workspace.active") == 0, "nothing for a game that isn't visible")
game.visible = true
game.mapped = false
check(#fire("workspace.active") == 0, "nothing for a game that isn't mapped")
game.mapped = true

-- a burst of events: one move, after the delay
handlers["workspace.active"]({})
handlers["window.active"](game)
handlers["workspace.active"]({})
check(#timers == 3 and timers[1].o.type == "oneshot" and timers[1].o.timeout == 60, "each event waits warp_delay (60 ms), oneshot")
for _, x in ipairs(timers) do x.fn() end
timers = {}
check(#moves == 1, "a burst of events moves the cursor once")
moves = {}

GAMING.warp_delay = 120
handlers["workspace.active"]({})
check(timers[1].o.timeout == 120, "warp_delay is read when the event fires")
timers = {}
GAMING.warp_pointer = false
check(#fire("workspace.active") == 0 and #fire("window.active", game) == 0, "warp_pointer = false: nothing")
GAMING.warp_pointer = true

-- locks
state.pgrep = 0
state.ws = { id = 2147483647 - 3 }
check(#fire("workspace.active") == 0 and state.pgrep == 0, "the shell's lock (parking workspace): nothing")
state.ws = { id = 3 }
state.hyprlock = true
check(#fire("workspace.active") == 0, "Hyprlock running: nothing")
state.hyprlock = false
state.pgrep = 0
game.tags = { "other" }
fire("workspace.active")
check(state.pgrep == 0, "pgrep only runs for a game")

if fails > 0 then os.exit(1) end
