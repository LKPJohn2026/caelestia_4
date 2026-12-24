-- caelestia4: runs hyprland/session.lua (in arg[1], the hypr folder) against a stand-in `hl` whose window.move really
-- moves the window, writes a saved session, restores it, opens the restored apps' windows and checks where they end
-- up. Prints "ok: ..." / "FAIL: ..." lines.
local hypr = arg[1]
package.path = hypr .. "/?.lua;" .. hypr .. "/?/init.lua;" .. package.path

local state = { active = "1", special = nil, windows = {}, execs = {}, toggled = {}, handlers = {} }
local function ws_obj(name)
    return { name = name, special = name:find("^special:") ~= nil }
end
hl = {
    get_windows = function() return state.windows end,
    get_active_workspace = function() return ws_obj(state.active) end,
    get_active_special_workspace = function() return state.special and ws_obj(state.special) or nil end,
    get_config = function() return true end,
    config = function() end,
    exec_cmd = function(cmd, opts)
        if not cmd:find("^logger ") then state.execs[#state.execs + 1] = { cmd = cmd, opts = opts } end
    end,
    on = function(ev, fn)
        state.handlers[ev] = fn
        return { remove = function() state.handlers[ev] = nil end }
    end,
    -- the short ones launch the next app: at once; the long one is the end of the restore
    timer = function(fn, o)
        if o.timeout <= 1 then fn() else state.last_timer = fn end
        return {}
    end,
    dispatch = function(d) assert(d and d.fn, "dispatch without a dispatcher"); d.fn() end,
    dsp = {
        window = { move = function(a)
            return { fn = function()
                assert(a.follow == false, "a move follows the window")
                for _, w in ipairs(state.windows) do
                    if "address:" .. w.address == a.window then w.workspace = ws_obj(a.workspace) end
                end
            end }
        end },
        workspace = { toggle_special = function(name)
            return { fn = function()
                state.toggled[#state.toggled + 1] = name
                if state.special == "special:" .. name then state.special = nil else state.special = "special:" .. name end
            end }
        end },
    },
}
dofile(hypr .. "/hyprland/lib/init.lua") -- HOME, is_file_exists, app()
local saved = {
    { class = "Spotify", workspace = "special:music", title = "Spotify Premium", cmd = "spotify" },
    { class = "brave-origin", workspace = "special:music", title = "News - Brave", cmd = "gtk-launch brave-origin" },
    { class = "Chatgpt", workspace = "special:music", title = "ChatGPT", cmd = "gtk-launch chatgpt" },
    { class = "kitty", workspace = "3", title = "zsh", cmd = "gtk-launch kitty" },
    { class = "vesktop", workspace = "special:communication", title = "Discord", cmd = "gtk-launch vesktop" },
    { class = "notes", workspace = "special:special", title = "notes", cmd = "notes" },
}
local out = { "return {\n" }
for _, e in ipairs(saved) do
    out[#out + 1] = string.format("{ class = %q, workspace = %q, title = %q, cmd = %q },\n", e.class, e.workspace, e.title, e.cmd)
end
out[#out + 1] = "}\n"
local f = assert(io.open(os.getenv("XDG_STATE_HOME") .. "/caelestia4/hypr-session.lua", "w"))
f:write(table.concat(out)); f:close()

dofile(hypr .. "/hyprland/session.lua")
local fails = 0
local function check(cond, what)
    print((cond and "ok: " or "FAIL: ") .. what)
    if not cond then fails = fails + 1 end
end
C4_SESSION.restore()

local function exec_for(fragment)
    for _, x in ipairs(state.execs) do
        if x.cmd:find(fragment, 1, true) then return x end
    end
end
check(exec_for("spotify") and exec_for("spotify").opts and exec_for("spotify").opts.workspace == "special:music silent",
    "Spotify is launched for its own workspace, silently")
check(exec_for("brave-origin") and exec_for("brave-origin").opts == nil, "Brave, saved on the music workspace, is launched without one")
check(exec_for("chatgpt") and exec_for("chatgpt").opts == nil, "so is ChatGPT")
check(exec_for("vesktop") and exec_for("vesktop").opts.workspace == "special:communication silent", "Vesktop keeps its own workspace")
check(exec_for("notes") and exec_for("notes").opts.workspace == "special:special silent", "the scratchpad keeps what was saved there")
check(exec_for("kitty").opts.workspace == "3 silent", "a regular workspace is kept")

local n = 0
local function open(class, title, ws, shows)
    n = n + 1
    local w = { class = class, title = title, initial_title = title, address = "0x" .. n, workspace = ws_obj(ws) }
    state.windows[#state.windows + 1] = w
    if shows then state.special = ws end -- the app's window rule shows its workspace (not silent)
    state.handlers["window.open"](w)
    return w
end
-- Spotify's rule opens special:music and shows it; the restore hides it again
local spotify = open("Spotify", "Spotify Premium", "special:music", true)
check(spotify.workspace.name == "special:music", "Spotify stays on the music workspace")
check(state.special == nil and state.toggled[1] == "music", "the music workspace a rule showed is hidden again")
-- had it stayed shown, Brave would have opened on it: it goes to the regular workspace instead
state.special = "special:music"
local brave = open("brave-origin", "News - Brave", "special:music", false)
check(brave.workspace.name == "1", "a Brave window that still opened on the music workspace goes to the current regular one")
state.special = nil
local chat = open("Chatgpt", "ChatGPT", "1", false)
check(chat.workspace.name == "1", "ChatGPT stays on the regular workspace it opened on")
local term = open("kitty", "zsh", "1", false)
check(term.workspace.name == "3", "kitty goes to its saved workspace 3")
local discord = open("vesktop", "Discord", "special:communication", false)
check(discord.workspace.name == "special:communication", "Vesktop stays on the communication workspace")
local notes = open("notes", "notes", "1", false)
check(notes.workspace.name == "special:special", "the scratchpad window goes back to the scratchpad")

-- Saving: not while the shell updates before a shutdown (its terminal is open then), again after a cancel
state.last_timer() -- (the restore window ends)
local file = os.getenv("XDG_STATE_HOME") .. "/caelestia4/hypr-session.lua"
local phase = os.getenv("XDG_RUNTIME_DIR") .. "/caelestia4-power-off/phase"
local function put(path, text) local h = assert(io.open(path, "w")); h:write(text); h:close() end
local function saved_count() return #dofile(file) end
state.windows = { { class = "kitty", title = "update", address = "0xa", pid = 1, mapped = true, workspace = ws_obj("1") } }
for _, p in ipairs({ "checking", "countdown", "waiting", "updating" }) do
    put(phase, p .. "\n")
    C4_SESSION.save()
    check(saved_count() == #saved, "nothing is saved while the update before a shutdown is " .. p)
end
put(phase, "cancelled\n")
C4_SESSION.save()
check(saved_count() == 1, "saved again after a cancel")
os.exit(fails == 0 and 0 or 1)
