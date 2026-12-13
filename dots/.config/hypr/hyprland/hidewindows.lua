-- caelestia4: Super+H hides every window of the focused workspace, and shows them again (a "show desktop").
-- Hyprland has no minimising: the windows go to a special workspace of the workspace's own (special:hidden-<name>),
-- which is never shown, and come back from it to the workspace they left on the next press there. Pinned windows
-- (on every workspace anyway) stay.

local PREFIX = "special:hidden-"

-- The special workspace a workspace's windows hide on: its name, with anything but letters, digits, - and _ as _
local function hidden_name(ws)
    return PREFIX .. tostring(ws.name):gsub("[^%w%-_]", "_")
end

-- How to name the workspace in a move: its number, else "name:<its name>"
local function target_of(ws)
    if type(ws.id) == "number" and ws.id > 0 then
        return tostring(ws.id)
    end
    return ws.addressable_name or ("name:" .. tostring(ws.name))
end

local function toggle()
    local ws = hl.get_active_workspace()
    if not (ws and ws.name) or ws.special then
        return
    end
    local hidden = hidden_name(ws)
    local shown, stashed = {}, {}
    for _, w in ipairs(hl.get_windows() or {}) do
        local name = w.workspace and w.workspace.name
        if name == ws.name and not w.pinned then
            table.insert(shown, w)
        elseif name == hidden then
            table.insert(stashed, w)
        end
    end

    if #shown > 0 then
        for _, w in ipairs(shown) do
            hl.dispatch(hl.dsp.window.move({ window = w, workspace = hidden, follow = false }))
        end
    else
        local back = target_of(ws)
        for _, w in ipairs(stashed) do
            hl.dispatch(hl.dsp.window.move({ window = w, workspace = back, follow = false }))
        end
    end
end

-- Whether a special workspace is one of these (Super+S doesn't show them as "the special workspace used last")
local function is_hidden(name)
    return type(name) == "string" and name:sub(1, #PREFIX) == PREFIX
end

return { toggle = toggle, is_hidden = is_hidden, PREFIX = PREFIX }
