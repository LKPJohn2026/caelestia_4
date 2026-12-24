-- caelestia4: session.lua across config reloads. Hyprland gives every reload a fresh Lua state, in which hyprland.start
-- doesn't come again and no timer, handler or variable is left: load() below does the same. Time is made up, so that a
-- minute passes at once. The shell causes such reloads at login (a workspace's preset rewrites colors.lua).
local hypr = arg[1]
package.path = hypr .. "/?.lua;" .. hypr .. "/?/init.lua;" .. package.path
local state_dir = os.getenv("XDG_STATE_HOME") .. "/caelestia4"
local session, login = state_dir .. "/hypr-session.lua", state_dir .. "/hypr-session-login.lua"
local progress = os.getenv("XDG_RUNTIME_DIR") .. "/caelestia4-session-restore.lua"

local fails = 0
local function check(cond, what)
    print((cond and "ok: " or "FAIL: ") .. what)
    if not cond then fails = fails + 1 end
end

local now, windows, execs, focus = 1000000, {}, {}, true
local handlers, timers
local time_of_day = 0 -- what the clock on the wall is off by; the time since the boot is always right
os.time = function() return math.floor(now + time_of_day) end
local io_open = io.open
io.open = function(path, mode)
    if path == "/proc/uptime" then return { read = function() return now end, close = function() end } end
    return io_open(path, mode)
end
os.execute = function(cmd)
    if not cmd:find("^mkdir ") then error("session.lua waits for another program: " .. cmd) end
end
local function ws_obj(name) return { name = name, special = name:find("^special:") ~= nil } end
hl = {
    get_windows = function() return windows end,
    get_active_workspace = function() return ws_obj("1") end,
    get_active_special_workspace = function() return nil end,
    get_config = function() return focus end,
    config = function(c) if c.misc then focus = c.misc.focus_on_activate end end,
    exec_cmd = function(cmd, opts)
        if not cmd:find("^logger ") then execs[#execs + 1] = { cmd = cmd, opts = opts } end
    end,
    on = function(ev, fn)
        handlers[ev] = fn
        return { remove = function() handlers[ev] = nil end }
    end,
    timer = function(fn, o)
        local t = { fn = fn, at = now + o.timeout / 1000, every = o.type == "repeat" and o.timeout / 1000 or nil }
        timers[#timers + 1] = t
        return t
    end,
    dispatch = function(d) d.fn() end,
    dsp = { window = { move = function(a)
        return { fn = function()
            for _, w in ipairs(windows) do
                if "address:" .. w.address == a.window then w.workspace = ws_obj(a.workspace) end
            end
        end }
    end } },
}

local function load(first)
    handlers, timers, C4_SESSION = {}, {}, nil
    package.loaded["hyprland.specialws"] = nil
    dofile(hypr .. "/hyprland/lib/init.lua")
    dofile(hypr .. "/hyprland/session.lua")
    focus = true -- custom/general.lua, loaded after session.lua
    if first then handlers["hyprland.start"]() end
end
local function pass(seconds)
    local to = now + seconds
    while true do
        local nxt
        for _, t in ipairs(timers) do
            if not t.gone and t.at <= to and (not nxt or t.at < nxt.at) then nxt = t end
        end
        if not nxt then break end
        now = math.max(now, nxt.at)
        if nxt.every then nxt.at = nxt.at + nxt.every else nxt.gone = true end
        nxt.fn()
    end
    now = to
end
local n = 0
local function open(class, title, ws)
    n = n + 1
    local w = { class = class, title = title, initial_title = title, address = "0x" .. n, workspace = ws_obj(ws), pid = n, mapped = true }
    windows[#windows + 1] = w
    if handlers["window.open"] then handlers["window.open"](w) end
    return w
end
local function put(path, text) local f = assert(io.open(path, "w")); f:write(text); f:close() end
local function classes(path)
    local ok, t = pcall(dofile, path)
    if not ok then return "none" end
    local c = {}
    for _, e in ipairs(t) do c[#c + 1] = e.class .. "@" .. e.workspace end
    table.sort(c)
    return table.concat(c, " ")
end
local SAVED = 'return {\n{ class = "brave", workspace = "2", title = "News", cmd = "brave" },\n'
    .. '{ class = "kitty", workspace = "3", title = "a", cmd = "kitty" },\n{ class = "kitty", workspace = "4", title = "b", cmd = "kitty" },\n}\n'
local ALL = "brave@2 kitty@3 kitty@4"
local function fresh() -- a new login: nothing open, the session above saved
    os.remove(progress); os.remove(login)
    windows, execs = {}, {}
    put(session, SAVED)
end

-- 1. Reloads before the restore begins
fresh()
load(true)
pass(1); load(); pass(1); load()
check(#execs == 0 and classes(session) == ALL, "reloads right after the login: nothing yet, nothing saved over it")
pass(3)
check(#execs == 3, "the apps are launched all the same, once each")
check(classes(login) == ALL, "what the login reopens is kept")

-- 2. A reload in the middle of the restore
local brave = open("brave", "News", "1")
check(brave.workspace.name == "2", "a window goes to its workspace")
load()
pass(1)
check(#execs == 3, "a reload during the restore launches nothing again")
check(focus == false, "and focus stays where the user is")
local b = open("kitty", "b", "1")
load(); pass(1)
local a = open("kitty", "a", "1")
check(b.workspace.name == "4" and a.workspace.name == "3", "windows that open after it still go to their workspaces")
local other = open("kitty", "new", "1")
check(other.workspace.name == "1", "one that wasn't saved stays where it opened")
pass(25)
check(classes(session) == ALL, "nothing is saved until the restore ends")
pass(45)
check(focus == true, "then focus is as configured")
check(classes(session) == ALL:gsub("kitty@3", "kitty@1 kitty@3"), "and saving goes on")
local late = open("kitty", "a", "1")
check(late.workspace.name == "1", "later windows are left alone")

-- 3. A reload after it
load(); pass(30)
check(#execs == 3 and late.workspace.name == "1", "a reload later restores nothing again")
check(classes(session) == "brave@2 kitty@1 kitty@1 kitty@3 kitty@4", "and saving goes on after it")
check(classes(login) == ALL, "the login's session is still there")

-- 4. A reload that outlasts the restore, and a damaged file
fresh()
load(true); pass(3); now = now + 300; load(); pass(20)
local x = open("kitty", "a", "1")
check(x.workspace.name == "1", "a restore whose time is over places nothing")
fresh()
put(progress, "return { signature = ")
load(); pass(30)
check(#execs == 0, "a damaged file is ignored")

-- 5. Nothing saved
fresh()
put(login, SAVED); put(session, "return {\n}\n")
load(true); pass(5); open("kitty", "a", "1"); load(); pass(30)
check(classes(session) == "kitty@1", "with nothing saved, saving begins at once")
check(classes(login) == ALL, "and the last session that was reopened is kept")
C4_SESSION.restore_login()
check(#execs == 1 and execs[1].cmd:find("brave", 1, true), "it can be reopened by hand (what already runs is not launched)")

-- 6. A window that opens before any timer has run after a reload
fresh()
load(true); pass(3); load()
local early = open("kitty", "b", "1")
check(early.workspace.name == "4", "a window that opens right after a reload goes to its workspace")
-- ... and a reload between two launches
fresh()
load(true)
while #execs < 1 do pass(0.0005) end
local before = #execs
load(); pass(1)
local names = {}
for _, x in ipairs(execs) do names[#names + 1] = x.cmd:match("%a+$") end
table.sort(names)
check(table.concat(names, " ") == "brave kitty kitty", "a reload between two launches: each app once (" .. before .. " before it)")

-- 7. The clock on the wall jumps during the restore
for _, jump in ipairs({ -21600, 21600 }) do
    fresh()
    load(true); pass(3); time_of_day = jump; load(); pass(2)
    local w = open("kitty", "b", "1")
    check(w.workspace.name == "4", "the clock set " .. (jump < 0 and "back" or "forward") .. " 6 h: still restoring")
    pass(90)
    check(focus == true and classes(session) == "kitty@4", "and it ends in time")
end
time_of_day = 0

-- 8. Hyprland crashed: its safe mode loads this config later, without hyprland.start
fresh()
put(progress, 'return { signature = "crashed", phase = "done", ends = 0, pending = {}, launches = {} }')
load(); pass(5)
check(#execs == 3, "after a crash the session is restored")
-- ... as at a second login, where hyprland.start does come: once
fresh()
put(progress, 'return { signature = "before", phase = "done", ends = 0, pending = {}, launches = {} }')
load(true); pass(5)
check(#execs == 3, "at a second login too, once")
fresh()
put(progress, 'return { signature = "before", phase = "done", ends = 0, pending = {}, launches = {} }')
load(); pass(5); handlers["hyprland.start"](); pass(5)
check(#execs == 3, "also when the first frame comes after it")

-- 9. The first frame comes late (another screen is shown), and a restore by hand before the login's
fresh()
load(); pass(60)
check(classes(session) == ALL, "nothing is saved while nothing can be open yet")
handlers["hyprland.start"](); pass(3)
check(#execs == 3, "and the restore still comes")
fresh()
load(true); C4_SESSION.restore(); pass(5)
check(#execs == 3, "a restore by hand just before: not twice")
os.exit(fails == 0 and 0 or 1)
