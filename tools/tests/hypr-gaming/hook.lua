-- caelestia4: runs hyprland/gaming.lua (arg[1]) with a stand-in `hl` and checks its pointer hook (hyprwm/Hyprland#5992):
-- when it moves the cursor, where to, and when it does nothing; and which windows it tags as native Steam games, against
-- a made-up /proc. Prints "ok: ..." / "FAIL: ..." lines.
local handlers, timers, moves, rules = {}, {}, {}, {}
local state = { cursor = { x = 10.7, y = 20.2 }, ws = { id = 3 }, hyprlock = false, pgrep = 0 }
local function proxy(p)
    return setmetatable({}, { __index = function(_, k) return proxy(p .. "." .. k) end,
        __call = function(_, a) return { dsp = p, args = a } end })
end
hl = setmetatable({
    config = function() end,
    -- a rule is on until its handle says otherwise
    window_rule = function(spec)
        local r = { spec = spec, on = true, set_enabled = function(self, on) self.on = on end }
        rules[#rules + 1] = spec
        return r
    end,
    on = function(ev, fn) handlers[ev] = fn end,
    timer = function(fn, o) timers[#timers + 1] = { fn = fn, o = o } end,
    get_active_window = function() return state.win end,
    get_active_workspace = function() return state.ws end,
    get_cursor_pos = function() return state.cursor end,
    get_windows = function() return state.windows end,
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
-- /proc: proc[path] is a file's text; reading any other file fails. opened: what was asked for, in order
local proc, opened = {}, {}
local realOpen = io.open
io.open = function(path)
    if path:sub(1, 6) ~= "/proc/" then return realOpen(path) end
    opened[#opened + 1] = path
    local text = proc[path]
    return text and { read = function() return text end, close = function() end } or nil, "No such file"
end
local mod = dofile(arg[1])
-- the look at the windows that were open when the file loaded waits in a timer; it is run by hand further down
local atLoad = timers
timers = {}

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
check(pcall(GAMING.set_keep_awake, true) and GAMING_RULES.keep_awake == nil, "set_keep_awake() before addEffects(): nothing, no error")
GAMING.effects.immediate = false
mod.addEffects()
local r = effectsRule()
check(r and r.match.tag == "game" and r.immediate == false and r.render_unfocused == true and r.no_shortcuts_inhibit == true
    and GAMING_RULES.effects ~= nil, "addEffects(): one rule on the tag, with GAMING.effects as custom/gaming.lua left it")
GAMING.effects.immediate = true
check(r.idle_inhibit == nil, "game-effects itself never keeps the screen on")

-- Stay awake during fullscreen games: a rule of its own that the shell switches (GamesAwake.qml)
local awake = GAMING_RULES.keep_awake
check(awake and awake.spec.name == "game-keep-awake" and awake.spec.match.tag == "game" and awake.spec.idle_inhibit == "fullscreen",
    "one rule on the tag keeps the screen on, only while the game is fullscreen")
check(awake.on == false, "it is off by default")
GAMING.set_keep_awake(true)
check(awake.on == true, "set_keep_awake(true) turns it on")
GAMING.set_keep_awake(false)
check(awake.on == false, "set_keep_awake(false) turns it off")
GAMING.effects.idle_inhibit = true
mod.addEffects()
awake = GAMING_RULES.keep_awake
check(awake.on == true, "GAMING.effects.idle_inhibit = true: on from the start")
GAMING.set_keep_awake(false)
check(awake.on == true, "and the shell's switch doesn't turn it off")
GAMING.effects.idle_inhibit = false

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

-- native Steam games: a window whose process is below Steam's "reaper SteamLaunch AppId=..."
local function process(pid, name, parent, cmdline)
    proc["/proc/" .. pid .. "/stat"] = pid .. " (" .. name .. ") S " .. parent .. " 1 1 0 -1"
    if cmdline then proc["/proc/" .. pid .. "/cmdline"] = table.concat(cmdline, "\0") .. "\0" end
end
-- opens a window, and gives the windows that were tagged for it
local function open(w)
    opened = {}
    local tagged = {}
    for _, d in ipairs(fire("window.open", w)) do
        check(d.dsp == "dsp.window.tag" and d.args.tag == "+game", "the only thing done to a window that opens is +game")
        tagged[#tagged + 1] = d.args.window
    end
    return tagged
end
local function window(pid, class, tags) return { pid = pid, class = class, initial_class = class, tags = tags or {} } end

process(100, "steam", 1)
process(101, "reaper", 100, { "/home/me/.steam/reaper", "SteamLaunch", "AppId=1", "--", "/games/game.sh" })
process(102, "game.sh", 101)
process(103, "odd) R 7 (name", 102)
local w = window(103, "Dota 2")
local tagged = open(w)
check(#tagged == 1 and tagged[1] == w, "a native Steam game is tagged once, through a name with spaces and brackets")
check(table.concat(opened, " ") == "/proc/103/stat /proc/102/stat /proc/101/stat /proc/101/cmdline",
    "only the processes up to reaper are read, and only reaper's command line")
check(#open(window(102, "wrapper")) == 1, "a game reaper started without anything in between")

process(110, "reaper", 1, { "reaper", "--SteamLaunch", "SteamLauncher" })
process(111, "other", 110)
check(#open(window(111, "Other")) == 0, "a reaper that isn't Steam's (SteamLaunch must be a whole argument)")
process(120, "editor", 1, { "editor", "SteamLaunch" })
check(#open(window(120, "editor")) == 0 and #opened == 1, "a program that has nothing to do with Steam")
check(#open(window(100, "steam")) == 0, "Steam's own window")

for _, c in ipairs({
    { "a window that is tagged already", window(103, "steam_app_1", { "game*" }) },
    { "the same with the tags as a string", window(103, "steam_app_1", "game*") },
    { "Blender from Steam", window(103, "Blender") },
    { "OBS from Steam", window(103, "com.obsproject.Studio") },
    { "a browser a game opened a link in", window(103, "firefox") },
    { "a window whose first class is in not_games", { pid = 103, class = "x", initial_class = "krita", tags = {} } },
    { "process 0", window(0, "x") },
    { "process 1", window(1, "x") },
    { "a window without a process", window(nil, "x") },
}) do
    check(#open(c[2]) == 0 and #opened == 0, c[1] .. ": not tagged, and nothing is read")
end
GAMING.steam_native = false
check(#open(w) == 0 and #opened == 0, "steam_native = false: not tagged, and nothing is read")
GAMING.steam_native = true
table.insert(GAMING.not_games, "^Dota")
check(#open(w) == 0, "a class added to not_games")
GAMING.not_games = { "[" }
check(pcall(open, w) and #open(w) == 0, "a wrong pattern in not_games raises no error")
GAMING.not_games = nil
check(#open(w) == 1, "no not_games at all")

process(130, "a", 131)
process(131, "b", 130)
check(#open(window(130, "loop")) == 0 and #opened == 32, "a loop of parents ends after 32 steps")
process(132, "self", 132)
check(#open(window(132, "self")) == 0 and #opened == 1, "a process that is its own parent")
check(#open(window(999, "gone")) == 0 and #opened == 1, "a process that has ended")
proc["/proc/133/stat"] = "nonsense"
check(#open(window(133, "nonsense")) == 0, "a file that can't be understood")
process(140, "reaper", 1)
process(141, "game", 140)
check(#open(window(141, "game")) == 0, "a reaper whose command line can't be read")

-- the windows that were open before
check(#atLoad == 1 and atLoad[1].o.type == "oneshot", "one look at the open windows after loading")
state.windows = { window(103, "Native"), window(120, "editor"), window(103, "steam_app_1", { "game*" }) }
atLoad[1].fn()
check(#moves == 1 and moves[1].args.window == state.windows[1], "a native game that was open already is tagged, nothing else")
moves = {}
state.windows = nil
check(pcall(atLoad[1].fn) and #moves == 0, "no window open at that time")

if fails > 0 then os.exit(1) end
