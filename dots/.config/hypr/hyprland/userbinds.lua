-- caelestia4: a shortcut in custom/keybinds.lua takes the place of the default on the same keys. Hyprland runs every bind
-- of a key combination, so without this both would run.
--
-- hyprland.lua calls watch() before Nexus's shortcuts load and wrap() after them, then loads the files with binds through
-- file(). A bind made in the user's takes away all the defaults of its key combination in the same submap (a default often
-- has a twin: the shell's shortcut and a command for when the shell doesn't run, or a digit and its key code), but not
-- what the user's file bound itself, so two binds there on the same keys both stay. What stays on purpose:
--   * a default when the bind says so: hl.bind(keys, action, { keep_default = true })
--   * a default when the bind is for certain devices only: the default is for all the others
--   * a default when the bind says it is transparent, Hyprland's word for one that listens beside others
--   * a default that Nexus moved to these keys: the user chose that too, and Nexus shows that both run
--   * the helpers beside other shortcuts (ignore_mods, transparent), such as those that see Super let go
-- Nexus's list works out the same from same(), helper() and beside() below (scripts/caelestia4/nexus-keybinds.py).
local U = {
    -- "custom:" while a bind of the user's on a default's keys is made, for Nexus's hl.bind (nexus-keybinds.lua): what
    -- Nexus changed or turned off under the plain id is the default's, not the user's
    prefix = "",
    -- set by a nexus-keybinds.lua that knows the prefix
    nexus = false,
}

local MODS = { SUPER = "SUPER", WIN = "SUPER", LOGO = "SUPER", MOD4 = "SUPER", META = "SUPER", CTRL = "CTRL",
    CONTROL = "CTRL", ALT = "ALT", MOD1 = "ALT", SHIFT = "SHIFT", CAPS = "CAPS", MOD2 = "MOD2", MOD3 = "MOD3", MOD5 = "MOD5" }
local ORDER = { "SUPER", "CTRL", "ALT", "SHIFT", "CAPS", "MOD2", "MOD3", "MOD5" }
-- Two names of one key
local NAMES = { ctrl_l = "control_l", ctrl_r = "control_r", prior = "page_up", next = "page_down",
    quoteleft = "grave", quoteright = "apostrophe" }
for i = 1, 10 do NAMES["code:" .. (9 + i)] = tostring(i % 10) end -- the number row, bound beside the digits
-- A modifier's own key holds that modifier: "SUPER + SUPER_L" and "SUPER_L" are the same keys to Hyprland
local OWN = { super_l = "SUPER", super_r = "SUPER", alt_l = "ALT", alt_r = "ALT", control_l = "CTRL", control_r = "CTRL",
    shift_l = "SHIFT", shift_r = "SHIFT" }

-- A key combination in one spelling, whatever the order, the case and the names it was written with
function U.same(keys)
    local parts = {}
    for text in tostring(keys):gmatch("[^+]+") do
        local part = text:match("^%s*(.-)%s*$")
        if part ~= "" then parts[#parts + 1] = part end
    end
    local mods, names, out = {}, {}, {}
    for i, part in ipairs(parts) do
        local mod = i < #parts and MODS[part:upper()]
        if mod then
            mods[mod] = true
        else
            local name = NAMES[part:lower()] or part:lower()
            if OWN[name] then mods[OWN[name]] = true end
            names[#names + 1] = name
        end
    end
    for _, mod in ipairs(ORDER) do
        if mods[mod] then out[#out + 1] = mod end
    end
    for _, name in ipairs(names) do out[#out + 1] = name end
    return table.concat(out, "+")
end

-- A default that listens beside other shortcuts and isn't one itself
function U.helper(opts)
    return opts ~= nil and (opts.ignore_mods or opts.transparent) and true or false
end

-- Whether a bind of the user's leaves the default where it is
function U.beside(opts)
    return opts ~= nil and (opts.keep_default or opts.transparent or opts.device ~= nil) and true or false
end

-- Hyprland's own hl.bind; watch()'s, which notes the keys it is given (Nexus may have changed them); and those keys
local raw, noting, placed
local submap = ""
local whose = "" -- the file being loaded: "default" (keybinds.lua), "extra" (a default elsewhere), "user", or any other
-- "submap|keys" -> the defaults there that a bind of the user's takes away. listed: Nexus lists one (keybinds.lua's)
local made = {}

function U.watch()
    raw = hl.bind
    noting = function(keys, ...)
        placed = keys
        return raw(keys, ...)
    end
    hl.bind = noting
end

-- bind(...) as if the user's file called it, so a mistake Hyprland finds in it is reported with that file's line
local function from_caller(bind)
    local at = debug and debug.getinfo(3, "Sl")
    if not at or at.currentline < 1 then return bind end
    local call = load(("\n"):rep(at.currentline - 1) .. "local bind = ... return function(...) local b = bind(...) return b end",
        at.source)
    return call and call(bind) or bind
end

function U.wrap()
    local bind, define = hl.bind, hl.define_submap

    hl.define_submap = function(name, a, b)
        local fn = type(a) == "function" and a or b
        if type(fn) ~= "function" then return define(name, a, b) end
        local inside = function(...)
            local before = submap
            submap = tostring(name)
            local r = fn(...)
            submap = before
            return r
        end
        if type(a) == "function" then return define(name, inside) end
        return define(name, a, inside)
    end

    hl.bind = function(keys, action, opts)
        local at = submap .. "|" .. U.same(keys)
        if whose ~= "user" then
            placed = nil
            local b = bind(keys, action, opts)
            if whose == "" then return b end
            made[at] = made[at] or {}
            made[at].listed = made[at].listed or whose == "default"
            -- (nothing placed: turned off in Nexus. Other keys: moved there)
            if b and placed and U.same(placed) == U.same(keys) and not U.helper(opts) then table.insert(made[at], b) end
            return b
        end

        local clean = opts
        if type(opts) == "table" and opts.keep_default ~= nil then -- ours, not Hyprland's
            clean = {}
            for k, v in pairs(opts) do
                if k ~= "keep_default" then clean[k] = v end
            end
        end
        local own = made[at] ~= nil and made[at].listed
        U.prefix = own and "custom:" or ""
        -- Past Nexus when it changed nothing, or when its file is from before the prefix, which would take the user's bind
        -- for the default
        local b = from_caller((bind == noting or own and not U.nexus) and raw or bind)(keys, action, clean)
        U.prefix = ""
        -- (no bind: Hyprland found a mistake in it, and the default is better than nothing)
        if made[at] and b and not U.beside(opts) then
            while #made[at] > 0 do table.remove(made[at]):remove() end
        end
        return b
    end
end

function U.file(kind, name)
    whose = kind
    require(name)
    whose = ""
end

return U
