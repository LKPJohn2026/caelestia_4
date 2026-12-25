-- caelestia4: loads HYPR/hyprland.lua (arg[1]) with a stand-in `hl` that keeps binds as Hyprland 0.57 does (test.py):
-- hl.bind returns a handle with remove(), or records a mistake with the line it was made on and returns nothing. Prints
-- each bind that is left, in order: submap, keys, action, options, separated by tabs; then the mistakes
local hypr = arg[1]
package.path = hypr .. "/?.lua;" .. hypr .. "/?/init.lua;" .. package.path

local function proxy(path)
    return setmetatable({}, {
        __index = function(_, k) return proxy(path .. "." .. k) end,
        __call = function(_, a) return { name = path, arg = a } end,
    })
end
local handle = setmetatable({}, { __index = function() return function() return true end end })
local binds, mistakes, submap = {}, {}, ""
local known = { repeating = 1, locked = 1, release = 1, non_consuming = 1, transparent = 1, ignore_mods = 1, submap_universal = 1,
    mouse = 1, description = 1, desc = 1, device = 1, click = 1, drag = 1, long_press = 1, dont_inhibit = 1 }

local function mistake(what)
    local at = debug.getinfo(3, "Sl") -- the caller of hl.bind, as in Hyprland (no tail call above)
    mistakes[#mistakes + 1] = ("%s:%d: %s"):format(at.source:match("[^/]*/[^/]*$"), at.currentline, what)
end
local real = {
    bind = function(keys, action, opts)
        if tostring(keys):find("Bogus", 1, true) then mistake("Unknown key") return end
        for k in pairs(opts or {}) do
            if not known[k] then mistake("Unknown option " .. k) return end
        end
        local b = { submap = submap, keys = keys, action = action, opts = opts or {} }
        binds[#binds + 1] = b
        return { remove = function()
            for i, other in ipairs(binds) do
                if other == b then table.remove(binds, i) break end
            end
        end }
    end,
    define_submap = function(name, a, b)
        local before = submap
        submap = name;
        (type(a) == "function" and a or b)()
        submap = before
    end,
    get_config = function() return 1 end,
    get_monitors = function() return {} end,
    version = function() return "0.57.2" end,
}
for _, n in ipairs({ "config", "on", "timer", "window_rule", "layer_rule", "workspace_rule", "monitor", "curve", "animation",
    "gesture", "env", "exec_cmd", "dispatch", "device", "permission", "unbind" }) do
    real[n] = function() return handle end
end
hl = setmetatable({}, { __index = function(_, k) return real[k] or proxy(k) end })
os.execute = function() return true end
io.popen = function() return nil end

dofile(hypr .. "/hyprland.lua")
for _, b in ipairs(binds) do
    local action = type(b.action) == "table" and tostring(b.action.arg) or "function"
    local opts = {}
    for k, v in pairs(b.opts) do opts[#opts + 1] = k .. "=" .. tostring(v) end
    table.sort(opts)
    print(table.concat({ "BIND", b.submap, tostring(b.keys), (action:gsub("%s+", " ")), table.concat(opts, " ") }, "\t"))
end
for _, m in ipairs(mistakes) do print("MISTAKE\t" .. m) end
