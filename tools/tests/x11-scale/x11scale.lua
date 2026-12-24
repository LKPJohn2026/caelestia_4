-- caelestia4: runs hyprland/x11scale.lua (arg[1] is dots/.config/hypr) with a stand-in `hl` and made-up time, across
-- config reloads (a fresh Lua state). Prints "ok: ..." / "FAIL: ..." lines.
local fails = 0
local function check(cond, what)
    print((cond and "ok: " or "FAIL: ") .. what)
    if not cond then fails = fails + 1 end
end

local now, handlers, timers, execs = 0, {}, {}, {}
local screen, unscaled = nil, true
os.execute = function(cmd) error("waits for another program: " .. cmd) end
io.popen = function(cmd) error("waits for another program: " .. cmd) end
hl = {
    on = function(ev, fn) handlers[ev] = fn end,
    timer = function(fn, o) timers[#timers + 1] = { fn = fn, at = now + o.timeout } end,
    get_active_monitor = function() return screen end,
    get_config = function(key) assert(key == "xwayland.force_zero_scaling"); return unscaled end,
    exec_cmd = function(cmd) execs[#execs + 1] = cmd:gsub("^.*/scripts/x11%-scale%.sh ", "") end,
}
local function load() -- a login or a reload: no handler, timer or variable is left from before
    handlers, timers = {}, {}
    dofile(arg[1] .. "/hyprland/x11scale.lua")
    handlers["config.reloaded"]()
end
local function pass(ms)
    now = now + ms
    local due, left = {}, {}
    for _, t in ipairs(timers) do table.insert(t.at <= now and due or left, t) end
    timers = left
    for _, t in ipairs(due) do t.fn() end
end
local function got() local s = table.concat(execs, " | "); execs = {}; return s end

cursorTheme, cursorSize = "Some-Cursor", 24
load()
check(#execs == 0, "nothing runs while the config loads")
pass(1000)
check(got() == "", "no screen yet: nothing is published")

screen = { scale = 3 / 2 }
handlers["monitor.added"](screen); handlers["monitor.layout_changed"](); handlers["monitor.focused"](screen)
check(#execs == 0, "nor right at an event")
pass(1000)
check(got() == "144 36 'Some-Cursor'", "a screen comes, in a burst of events: published once, 96 times its scale")
handlers["monitor.layout_changed"](); handlers["monitor.focused"](screen); pass(1000)
check(got() == "", "the same scale again: nothing runs")

screen = { scale = 5 / 3 }
handlers["monitor.layout_changed"](); pass(1000)
check(got() == "160 40 'Some-Cursor'", "a new scale is published, in whole numbers")
screen = { scale = 1 }
handlers["monitor.focused"](screen); pass(1000)
check(got() == "96 24 'Some-Cursor'", "the focus on a screen with another scale")
screen = nil
handlers["monitor.removed"]({}); pass(1000)
check(got() == "", "the last screen goes: nothing")
screen = { name = "FALLBACK", scale = 1 }
handlers["monitor.focused"](screen); pass(1000)
check(got() == "", "nor for Hyprland's stand-in while no screen is on")

screen = { scale = 2 }
load(); pass(1000)
check(got() == "192 48 'Some-Cursor'", "after a reload, without hyprland.start, it is published again")
unscaled = false
load(); pass(1000)
check(got() == "96 24 'Some-Cursor'", "with Hyprland stretching X11 windows they draw at 96")
unscaled = true
cursorTheme, cursorSize = "it's; touch x", "junk"
load(); pass(1000)
check(got() == "192 48 'it'\\''s; touch x'", "a theme with a quote stays one argument, a size that isn't one is 24")
if fails > 0 then os.exit(1) end
