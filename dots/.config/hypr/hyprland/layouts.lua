-- caelestia4: Hyprland's scrolling layout: windows stand side by side in a strip that runs past the screen's edges. Nexus
-- (Tiling layout) picks it for every workspace; Super+Y picks it, or leaves it, for the one in front, and that is kept
-- in a file of its own, since Nexus's file for Hyprland (shellOverrides/main.lua) can't hold workspace rules.
-- hyprland.lua calls setup() last, keybinds.lua the rest.
-- State: $XDG_STATE_HOME/caelestia4/workspace-layouts (~/.local/state), "WORKSPACE<TAB>LAYOUT" per line, for the
-- workspaces that differ from the layout set in Nexus.

local animations = require("hyprland.animations")
local input = require("hyprland.input")

local STATE_HOME = os.getenv("XDG_STATE_HOME")
local STATE_DIR = ((STATE_HOME and STATE_HOME ~= "") and STATE_HOME or (HOME .. "/.local/state")) .. "/caelestia4"
local STATE_FILE = STATE_DIR .. "/workspace-layouts"
local LAYOUTS = { dwindle = true, master = true, scrolling = true }

-- Lines that make no sense are skipped, and without a file there is nothing saved
local function read()
    local saved = {}
    local f = io.open(STATE_FILE, "r")
    if not f then return saved end
    for line in f:lines() do
        local key, layout = line:match("^([^\t]+)\t(%a+)$")
        if key and LAYOUTS[layout] and (key:match("^%d+$") or key:match("^name:[^%c]+$")) then
            saved[key] = layout
        end
    end
    f:close()
    return saved
end

local function each(saved) -- in the same order every time
    local keys, i = {}, 0
    for key in pairs(saved) do keys[#keys + 1] = key end
    table.sort(keys)
    return function()
        i = i + 1
        return keys[i], saved[keys[i]]
    end
end

-- When it can't be written the layout still changes, until Hyprland loads its config again
local function write(saved)
    local tmp = STATE_FILE .. ".tmp"
    local f = io.open(tmp, "w")
    if not f then -- the folder isn't there yet
        os.execute("mkdir -p '" .. STATE_DIR:gsub("'", "'\\''") .. "'")
        f = io.open(tmp, "w")
    end
    if not f then return end
    for key, layout in each(saved) do f:write(key, "\t", layout, "\n") end
    if f:close() then os.rename(tmp, STATE_FILE) end
end

-- How a rule names the workspace: its number, else "name:<its name>" (Hyprland 0.57 refuses "name:3" for number 3)
local function key_of(ws)
    if type(ws.id) == "number" and ws.id > 0 then
        return tostring(ws.id)
    end
    return ws.addressable_name or ("name:" .. tostring(ws.name))
end

-- A workspace that slides away takes its whole strip with it, so the columns past the edge would run over the one that
-- comes in. While any workspace scrolls, all of them fade instead: Hyprland moves both workspaces of a switch by one
-- animation, so one that only a scrolling workspace had would still slide the strip out when you leave it.
-- The three-finger pinch changes with it (input.lua says why): a gesture is the same on every workspace too
local function update_shared(saved)
    local scrolls = hl.get_config("general.layout") == "scrolling"
    for _, layout in pairs(saved) do scrolls = scrolls or layout == "scrolling" end
    animations.fade_workspaces(scrolls)
    input.plain_pinch(scrolls)
end

local M = {}

-- The saved layouts, each time Hyprland loads its config. After Nexus's file: general.layout is only known then.
-- One that isn't scrolling was saved while all the others scrolled, and only says "not here". Without that it is left
-- out, or the workspace would stay on dwindle when Nexus goes to master
function M.setup()
    local saved, all_scroll = read(), hl.get_config("general.layout") == "scrolling"
    for key, layout in each(saved) do
        if all_scroll or layout == "scrolling" then hl.workspace_rule({ workspace = key, layout = layout }) end
    end
    update_shared(saved)
end

-- Super+Y: the workspace in front scrolls, or goes back to the layout of the others (dwindle when they all scroll).
-- Not a special workspace: those follow the layout set in Nexus
function M.toggle()
    local ws = hl.get_active_workspace()
    if not ws or hl.get_active_special_workspace() then return end
    local global = hl.get_config("general.layout")
    local key, saved = key_of(ws), read()
    local target = "scrolling"
    -- (saved but not scrolling: a broader rule of yours wins, see hyprland.lua. The second press still takes it back)
    if ws.tiled_layout == "scrolling" or saved[key] == "scrolling" then
        target = global ~= "scrolling" and global or "dwindle"
    end
    saved[key] = target ~= global and target or nil
    write(saved)
    -- Always with a layout, the common one too: a rule adds to the one before it, and only a reload takes it back
    hl.workspace_rule({ workspace = key, layout = target })
    -- A workspace rule alone doesn't change the layout of a workspace that exists. Setting general.layout does look at
    -- all of them again, also when it is set to what it was
    hl.config({ general = { layout = global } })
    update_shared(saved)
    -- With one window on the workspace nothing on the screen changes, so say it
    hl.exec_cmd("$HOME/.config/quickshell/$qsConfig/scripts/caelestia4/hypr-notice.sh layout-"
        .. (target == "scrolling" and "scrolling" or "tiled"))
end

local function send(message)
    if message then hl.dispatch(hl.dsp.layout(message)) end
end
local function layout_in_front()
    local ws = hl.get_active_special_workspace() or hl.get_active_workspace()
    return ws and ws.tiled_layout
end

-- Super+; and Super+': each layout has its own word for it, and an error for the others'. In small steps, since the key
-- repeats: a column's preset widths start again after the last one
local SMALLER = { dwindle = "splitratio -0.1", master = "mfact -0.05", scrolling = "colresize -0.1" }
local LARGER = { dwindle = "splitratio +0.1", master = "mfact +0.05", scrolling = "colresize +0.1" }
function M.resize(sign)
    send((sign < 0 and SMALLER or LARGER)[layout_in_front()])
end

-- Super+Shift+Y: the next of the preset widths (a third, half, two thirds, the whole screen, and round again)
function M.next_width()
    if layout_in_front() == "scrolling" then send("colresize +conf") end
end

return M
