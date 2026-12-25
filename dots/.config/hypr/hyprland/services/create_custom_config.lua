require("hyprland.lib") -- caelestia4: a dot, as hyprland.lua has it (with a slash Lua loaded the lib a second time)

-- caelestia4: the custom/ files a new install gets, made at login when missing (install-main.sh copies custom/ only
-- when the folder is missing, so a file added later, like gaming.lua, reaches existing installs this way). A file that
-- exists is never touched. The repo's copies in dots/.config/hypr/custom/ have the same headers.
local WHO_WINS = [[
-- This file is yours: updates never overwrite it. It loads after the defaults in ~/.config/hypr/hyprland/, so what you
-- set here wins over them. Settings changed in Nexus load after it (hyprland/shellOverrides/main.lua) and win over it:
-- to use your value for a key Nexus has set, reset that row in Nexus.
]]
local TEMPLATES = {
   ["env.lua"] = [[
-- caelestia4: your environment variables (hl.env). Under uwsm the session environment is ~/.config/uwsm/env-hyprland
-- and its env-hyprland.d/ instead; this file only matters for a plain Hyprland session.
]],
   ["execs.lua"] = [[
-- caelestia4: your commands to run at login: hl.on("hyprland.start", function() hl.exec_cmd(app("...")) end).
]],
   ["general.lua"] = [[
-- caelestia4: your Hyprland settings (hl.config), over the defaults in ~/.config/hypr/hyprland/general.lua,
-- input.lua and animations.lua.
]],
   ["keybinds.lua"] = [[
-- caelestia4: your shortcuts (hl.bind). They load after the defaults and after the ones changed in Nexus.
-- One of yours on the keys of a default takes that default's place. To have both, say keep_default:
--   hl.bind("SUPER + Q", hl.dsp.exec_cmd("..."), { keep_default = true, description = "Mine: ..." })
]],
   ["rules.lua"] = [[
-- caelestia4: your window, layer and workspace rules (hl.window_rule, hl.layer_rule, hl.workspace_rule).
]],
   ["gaming.lua"] = [[
-- caelestia4: your games, over ~/.config/hypr/hyprland/gaming.lua. Examples (remove the -- to use one):
--   add a game:            hl.window_rule({ match = { class = "^(MyGame)$" }, tag = "+game", content = "game" })
--   a program from Steam that isn't a game:  table.insert(GAMING.not_games, "^myprogram$")   (a Lua pattern)
--   only the games the rules know, not every program Steam starts:  GAMING.steam_native = false
--   no pointer move:       GAMING.warp_pointer = false
--   wait longer for it:    GAMING.warp_delay = 120
--   turn a rule off:       GAMING_RULES.wine:set_enabled(false)   (steam, wine, minecraft, minecraft_title)
--   no tearing for games:  GAMING.effects.immediate = false   (immediate, render_unfocused, no_shortcuts_inhibit)
--   no lock or sleep while a game is fullscreen:  GAMING.effects.idle_inhibit = true   (also in Nexus > Power & idle)
--   VRR for games only:    hl.config({ misc = { vrr = 3 } })
]],
   ["variables.lua"] = [[
-- caelestia4: your apps and variables: copy a line from ~/.config/hypr/hyprland/variables.lua and change it.
-- They load before everything else, so every file can use them.
]],
}
local ORDER = { "env.lua", "execs.lua", "general.lua", "keybinds.lua", "rules.lua", "gaming.lua", "variables.lua" }

hl.on("hyprland.start", function()
   local homeDir = os.getenv("HOME")
   if not homeDir or string.len(homeDir) == 0 then
      return
   end
   local baseCustomDir = homeDir .. "/.config/hypr/custom"
   for _, name in ipairs(ORDER) do
      create_if_not_exists(baseCustomDir .. "/" .. name, TEMPLATES[name] .. WHO_WINS)
   end
end)
