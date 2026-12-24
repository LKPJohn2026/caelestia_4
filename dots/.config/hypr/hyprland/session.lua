-- caelestia4: KDE-style session restore for Hyprland.
-- Remembers which apps are open and on which workspace, and at login reopens them on the same workspaces.
--  - Save: every SAVE_INTERVAL ms, once the window layout has stayed the same for one interval. Transient states
--    (apps closing during logout/shutdown) are therefore never saved. Nor is anything while the shell updates before a
--    shutdown (update-before-power-off.sh): its terminal would come back empty at every login after one.
--  - Restore: shortly after login, each saved app is relaunched through its .desktop entry (so flags files and
--    wrappers apply) or its original command line, and every new window of that app is moved to its saved workspace.
--    Apps that restore their own windows (browsers, Electron apps) are launched once; apps listed in MULTI_INSTANCE
--    (terminals, file managers) are launched once per saved window.
--  - A config reload starts a fresh Lua state, and the shell causes some at login (the first workspace's preset rewrites
--    colors.lua). How far the restore has got is therefore kept in a file, and picked up from it: without that, a
--    reload before the restore meant no restore at all, and the next save replaced the session it should have opened.
-- State: $XDG_STATE_HOME/caelestia4/hypr-session.lua (~/.local/state); what a login restored stays beside it as
-- hypr-session-login.lua until the next one, and the progress is $XDG_RUNTIME_DIR/caelestia4-session-restore.lua
-- Opt out: touch ~/.config/caelestia4/no-session-restore

local STATE_HOME = os.getenv("XDG_STATE_HOME")
local STATE_DIR = ((STATE_HOME and STATE_HOME ~= "") and STATE_HOME or (HOME .. "/.local/state")) .. "/caelestia4"
local STATE_FILE = STATE_DIR .. "/hypr-session.lua"
local LOGIN_FILE = STATE_DIR .. "/hypr-session-login.lua"
local POWER_OFF_PHASE = (os.getenv("XDG_RUNTIME_DIR") or "") .. "/caelestia4-power-off/phase"
local OPT_OUT = HOME .. "/.config/caelestia4/no-session-restore"

local SAVE_INTERVAL = 10000   -- ms
local RESTORE_DELAY = 2500    -- ms after login, so the shell and portals are up
local RESTORE_WINDOW = 60000  -- ms during which new windows are matched to saved workspaces

-- Windows that are never saved (Lua patterns, matched against the class)
local IGNORE = {
    "^$",
    "^org%.quickshell",
    "^xdg%-desktop%-portal",
    "polkit",
    "^gcr%-prompter$", -- the keyring's password prompt
    "^org%.fcitx",
    "^org%.kde%.kdeconnect%.daemon$",
    "^c4test$",
}

-- Apps launched once per saved window (they don't restore their own windows)
local MULTI_INSTANCE = {
    ["kitty"] = true,
    ["foot"] = true,
    ["Alacritty"] = true,
    ["com.mitchellh.ghostty"] = true,
    ["org.wezfurlong.wezterm"] = true,
    ["org.kde.konsole"] = true,
    ["org.kde.dolphin"] = true,
    ["org.gnome.Nautilus"] = true,
    ["thunar"] = true,
    ["atlas"] = true,
}

local APP_DIRS = {
    HOME .. "/.local/share/applications",
    HOME .. "/.local/share/flatpak/exports/share/applications",
    "/var/lib/flatpak/exports/share/applications",
    "/usr/share/applications",
}

local function ignored(class)
    for _, pat in ipairs(IGNORE) do
        if class:match(pat) then
            return true
        end
    end
    return false
end

local function shell_quote(s)
    return "'" .. s:gsub("'", "'\\''") .. "'"
end

local function note(msg) -- journalctl -t caelestia4-session
    hl.exec_cmd("logger -t caelestia4-session " .. shell_quote(msg)) -- (not os.execute: see launch_next)
end

local function read_first_line(cmd)
    local p = io.popen(cmd)
    if not p then
        return nil
    end
    local line = p:read("*l")
    p:close()
    if line and line ~= "" then
        return line
    end
    return nil
end

-- .desktop entry for a window class: StartupWMClass match first, then a file named after the class
local function desktop_id(class)
    local dirs = {}
    for _, d in ipairs(APP_DIRS) do
        dirs[#dirs + 1] = shell_quote(d)
    end
    dirs = table.concat(dirs, " ")
    local path = read_first_line("for d in " .. dirs .. "; do [ -d \"$d\" ] && grep -lixF "
        .. shell_quote("StartupWMClass=" .. class) .. " \"$d\"/*.desktop 2>/dev/null; done | head -n1")
        or read_first_line("for d in " .. dirs .. "; do [ -d \"$d\" ] && find \"$d\" -maxdepth 1 -iname "
            .. shell_quote(class .. ".desktop") .. " 2>/dev/null; done | head -n1")
    if path then
        return path:match("([^/]+)%.desktop$")
    end
    return nil
end

-- Original command line of a process, shell-quoted
local function proc_cmdline(pid)
    local f = io.open("/proc/" .. pid .. "/cmdline", "rb")
    if not f then
        return nil
    end
    local raw = f:read("*a")
    f:close()
    local args = {}
    for arg in raw:gmatch("([^%z]+)") do
        args[#args + 1] = shell_quote(arg)
    end
    if #args == 0 then
        return nil
    end
    return table.concat(args, " ")
end

local launch_cache = {} -- class -> launch command

local function launch_command(class, pid)
    if launch_cache[class] == nil then
        local id = desktop_id(class)
        if id then
            launch_cache[class] = "gtk-launch " .. shell_quote(id)
        else
            launch_cache[class] = proc_cmdline(pid) or false
        end
    end
    return launch_cache[class] or nil
end

-- ---------------------------------------------------------------- progress of the restore, across config reloads

local RUNTIME_DIR = os.getenv("XDG_RUNTIME_DIR") or ""
local PROGRESS_FILE = RUNTIME_DIR .. "/caelestia4-session-restore.lua"

local function signature()
    return os.getenv("HYPRLAND_INSTANCE_SIGNATURE") or ""
end

-- phase: "login" (this login's restore has not begun), "restoring" (until restore_ends) or "done"; nil when unknown: the
-- first load of this Hyprland before hyprland.start, or a session older than the file
local phase = nil
local pending = {}     -- saved windows not placed yet: { class, title, workspace }
local launches = {}    -- apps not launched yet: { cmd, workspace }
local restore_ends = 0 -- when the restore under way ends, by clock()

-- Seconds since the boot: the time of day can jump at login, when the network sets it
local function clock()
    local f = io.open("/proc/uptime", "r")
    local up = f and f:read("*n")
    if f then
        f:close()
    end
    return math.floor(up or os.time())
end

local function set_progress(new)
    phase = new
    if RUNTIME_DIR == "" then
        return
    end
    local function rows(list)
        local out = {}
        for _, e in ipairs(list) do
            local fields = {}
            for _, k in ipairs({ "class", "title", "workspace", "cmd" }) do
                if e[k] then
                    fields[#fields + 1] = string.format("%s = %q", k, e[k])
                end
            end
            out[#out + 1] = "    { " .. table.concat(fields, ", ") .. " },\n"
        end
        return table.concat(out)
    end
    local f = io.open(PROGRESS_FILE .. ".tmp", "w")
    if f then
        f:write(string.format("return { signature = %q, phase = %q, ends = %d,\n  pending = {\n%s  },\n  launches = {\n%s  } }\n",
            signature(), new, restore_ends, rows(pending), rows(launches)))
        f:close()
        os.rename(PROGRESS_FILE .. ".tmp", PROGRESS_FILE)
    end
end

-- The progress, and whether it is another Hyprland's (one before this in the same login: crashed, or logged out of)
local function read_progress()
    if RUNTIME_DIR == "" then
        return nil
    end
    local ok, p = pcall(dofile, PROGRESS_FILE)
    if not ok or type(p) ~= "table" or type(p.pending) ~= "table" or type(p.launches) ~= "table" then
        return nil
    end
    return p, p.signature ~= signature()
end

-- ---------------------------------------------------------------- save

local restoring = false
local last_tick = nil  -- serialized layout seen at the previous tick
local last_saved = nil -- serialized layout last written to disk

local function serialize(list)
    local out = { "return {\n" }
    for _, e in ipairs(list) do
        out[#out + 1] = string.format("    { class = %q, workspace = %q, title = %q, cmd = %q },\n",
            e.class, e.workspace, e.title, e.cmd)
    end
    out[#out + 1] = "}\n"
    return table.concat(out)
end

local function layout()
    local list = {}
    for _, w in ipairs(hl.get_windows()) do
        if w.mapped and w.workspace and not ignored(w.class) then
            list[#list + 1] = { class = w.class, workspace = w.workspace.name, title = w.title or "", pid = w.pid }
        end
    end
    table.sort(list, function(a, b)
        if a.workspace ~= b.workspace then
            return a.workspace < b.workspace
        end
        if a.class ~= b.class then
            return a.class < b.class
        end
        return a.pid < b.pid
    end)
    return list
end

-- Layout key without titles (titles change constantly, e.g. browser tabs)
local function layout_key(list)
    local parts = {}
    for _, e in ipairs(list) do
        parts[#parts + 1] = e.workspace .. "\t" .. e.class
    end
    return table.concat(parts, "\n")
end

-- Whether an update before a shutdown is under way: the worker writes its phase there. "finished" and "cancelled" are
-- not (the shutdown was refused or cancelled, and the session goes on)
local function power_off_update()
    local f = io.open(POWER_OFF_PHASE, "r")
    if not f then
        return false
    end
    local phase = f:read("*l")
    f:close()
    return phase == "checking" or phase == "countdown" or phase == "waiting" or phase == "updating"
end

local function save_tick()
    -- Until this login's restore has begun, the file is what it will reopen
    if phase == "login" or restoring or power_off_update() then
        return
    end
    local list = layout()
    -- Nothing is open before hyprland.start either, which comes with the first frame drawn
    if phase == nil and #list == 0 then
        return
    end
    local key = layout_key(list)
    local stable = key == last_tick
    last_tick = key
    if not stable or key == last_saved then
        return
    end
    for _, e in ipairs(list) do
        e.cmd = launch_command(e.class, e.pid) or ""
    end
    os.execute("mkdir -p " .. shell_quote(STATE_DIR))
    local tmp = STATE_FILE .. ".tmp"
    local f = io.open(tmp, "w")
    if not f then
        return
    end
    f:write(serialize(list))
    f:close()
    os.rename(tmp, STATE_FILE)
    last_saved = key
end

-- ---------------------------------------------------------------- restore

local special_config = nil -- specialws.lua's app workspaces, read when this file loads

-- specialws.lua's owns(), nil (no say) if it can't be loaded
local function load_special_config()
    local ok, mod = pcall(require, "hyprland.specialws")
    return ok and type(mod) == "table" and mod.owns and { mod = mod, config = mod.load_config() } or nil
end

local function owns_special(workspace_name, window)
    if not special_config then
        return nil
    end
    return special_config.mod.owns(workspace_name, window, special_config.config)
end

local function place(w)
    if not w or not w.class or #pending == 0 then
        return
    end
    -- Prefer an entry with the same title, else the first one of that class
    local idx = nil
    for i, e in ipairs(pending) do
        if e.class == w.class then
            if e.title == w.title then
                idx = i
                break
            end
            idx = idx or i
        end
    end
    if not idx then
        return
    end
    local e = table.remove(pending, idx)
    set_progress("restoring")
    local ws = w.workspace and w.workspace.name
    if e.workspace then
        if ws and ws ~= e.workspace then
            hl.dispatch(hl.dsp.window.move({ workspace = e.workspace, window = "address:" .. w.address, follow = false }))
        end
    elseif ws and owns_special(ws, w) == false then
        -- Saved on an app workspace it doesn't belong to (see restore), and it opened on one: to the regular one
        local regular = hl.get_active_workspace()
        if regular and regular.name and not regular.name:find("^special:") then
            hl.dispatch(hl.dsp.window.move({ workspace = regular.name, window = "address:" .. w.address, follow = false }))
        end
    end
    -- An app's window rule shows its workspace (Spotify's shows special:music). Shown while the restore opens the other
    -- apps, it takes their windows too, and the next save records them there. A restore never shows one: hide it
    local shown = hl.get_active_special_workspace()
    if shown and shown.name and shown.name == ws then
        hl.dispatch(hl.dsp.workspace.toggle_special((shown.name:gsub("^special:", ""))))
    end
end

-- One app per call: Hyprland stops a timer's function after 50 ms, and what it had left to do is lost. That is also why
-- nothing here waits for another program
local function launch_next()
    local e = table.remove(launches, 1)
    if not e then
        return
    end
    set_progress("restoring") -- first: a reload must not launch it again
    if #launches > 0 then
        hl.timer(launch_next, { timeout = 1, type = "oneshot" })
    end
    -- caelestia4: own unit under uwsm
    if e.workspace then
        hl.exec_cmd(app(e.cmd), { workspace = e.workspace .. " silent" })
    else
        hl.exec_cmd(app(e.cmd)) -- (no nil argument: Hyprland's Lua API counts it)
    end
end

local window_sub = nil

-- The windows that open from now on are placed. Apart from run_restore, as a reload during a restore needs it at once: a
-- window can open before any timer runs
local function watch_windows()
    restoring = true
    window_sub = hl.on("window.open", place)
end

-- The rest of a restore: launch what is left, and end it when its time is over
local function run_restore()
    -- Launched apps ask for focus (xdg-activation); with misc.focus_on_activate that would pull the view to
    -- every restored workspace. Keep the user where they are until the restore window ends.
    local focus_on_activate = hl.get_config("misc.focus_on_activate")
    hl.config({ misc = { focus_on_activate = false } })
    hl.timer(function()
        window_sub:remove()
        pending, launches = {}, {}
        restoring = false
        set_progress("done")
        hl.config({ misc = { focus_on_activate = focus_on_activate } })
    end, { timeout = math.min(RESTORE_WINDOW, math.max(1, restore_ends - clock()) * 1000), type = "oneshot" })
    launch_next()
end

local function restore(file)
    if restoring then
        return
    end
    local ok, saved = pcall(dofile, file or STATE_FILE)
    if not ok or type(saved) ~= "table" or #saved == 0 then
        note("session restore: nothing saved" .. (ok and "" or " (" .. tostring(saved) .. ")"))
        set_progress("done")
        return
    end

    -- An app workspace (music, communication, sysmon, todo) only takes its own apps back. Another window saved there
    -- got there because that workspace was shown when it opened; it is restored to a regular workspace instead
    -- (workspace nil: launched without a workspace, so it opens on the current one)
    special_config = special_config or load_special_config()
    pending, launches = {}, {}
    for _, e in ipairs(saved) do
        local ws = e.workspace
        if owns_special(ws, { class = e.class, title = e.title, initial_title = e.title }) == false then
            ws = nil
        end
        e.target = ws
        pending[#pending + 1] = { class = e.class, workspace = ws, title = e.title }
    end
    restore_ends = clock() + math.floor(RESTORE_WINDOW / 1000)
    set_progress("restoring")

    -- Windows already open (autostarted apps) just get moved
    local running = {}
    for _, w in ipairs(hl.get_windows()) do
        running[w.class] = true
        place(w)
    end

    local launched = {}
    for _, e in ipairs(saved) do
        if e.cmd ~= "" and not running[e.class] and (MULTI_INSTANCE[e.class] or not launched[e.cmd]) then
            launched[e.cmd] = true
            launches[#launches + 1] = { cmd = e.cmd, workspace = e.target }
        end
    end
    set_progress("restoring")
    watch_windows()
    run_restore()
end

-- This login's restore, once: it can be asked for twice (after a crash, see the end of this file), or have been run by
-- hand meanwhile. What it reopens is kept: the next save replaces it, also when an app didn't come back
local function restore_login()
    if phase ~= "login" then
        return
    end
    local from = io.open(STATE_FILE, "r")
    local saved = from and from:read("*a") or ""
    if from then
        from:close()
    end
    local to = saved:find("class", 1, true) and io.open(LOGIN_FILE, "w")
    if to then
        to:write(saved)
        to:close()
    end
    note("restoring the saved session")
    restore()
end

-- ---------------------------------------------------------------- wiring

-- Manual use: hyprctl dispatch 'function() C4_SESSION.save() end'   (or .restore(), .restore_login(): what the last
-- login reopened)
C4_SESSION = {
    save = function()
        last_tick = layout_key(layout()) -- treat the current layout as stable
        last_saved = nil
        save_tick()
    end,
    restore = function() restore() end,
    restore_login = function() restore(LOGIN_FILE) end,
}

if not is_file_exists(OPT_OUT) then
    special_config = load_special_config()

    local function begin_login()
        if phase and phase ~= "login" then
            return -- begun already: hyprland.start can come after the restore, when the first frame is late
        end
        set_progress("login")
        hl.timer(restore_login, { timeout = RESTORE_DELAY, type = "oneshot" })
    end
    hl.on("hyprland.start", begin_login)
    -- After a reload hyprland.start doesn't come again: go on from where the restore was. Nor does it after a crash, when
    -- Hyprland starts in its safe mode and loads this config on "Load config": nothing is restored yet then
    local progress, others = read_progress()
    if progress and (others or progress.phase == "login") then
        begin_login()
    elseif progress then
        phase = progress.phase
        if phase == "restoring" then
            pending, launches, restore_ends = progress.pending, progress.launches, progress.ends
            watch_windows()
            -- Once the whole config is loaded: files after this one set misc.focus_on_activate
            hl.timer(function()
                note("config reloaded during the session restore: " .. #pending .. " windows still to place")
                run_restore()
            end, { timeout = 1, type = "oneshot" })
        end
    end
    -- `hyprctl reload` starts a fresh Lua state, so this never runs twice
    hl.timer(save_tick, { timeout = SAVE_INTERVAL, type = "repeat" })
end
