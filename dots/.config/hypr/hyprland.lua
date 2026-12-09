-- This file sources other files in `hyprland` and `custom` folders
-- You wanna add your stuff in files in `custom`

-- Internal stuff --
require("hyprland.lib")
require("hyprland.services")

-- Variables (apps, workspaceGroupSize) --
-- caelestia4: loaded first, so every file below and the custom/ files can use them and your overrides
require("hyprland.variables")
if is_file_exists(HOME .. "/.config/hypr/custom/variables.lua") then
    require("custom.variables")
end

-- Environment variables --
require("hyprland.env")
if is_file_exists(HOME .. "/.config/hypr/custom/env.lua") then
    require("custom.env")
end

-- Default configurations --
require("hyprland.execs")
require("hyprland.general")
require("hyprland.input") -- caelestia4: keyboard, mouse, touchpad, gestures, cursor (split from general.lua)
require("hyprland.animations") -- caelestia4: curves and animations (split from general.lua)
require("hyprland.rules")
require("hyprland.gaming") -- caelestia4: the "game" tag and what games get (tearing, VRR, background frames)
require("hyprland.colors")
if is_file_exists(HOME .. "/.config/hypr/custom/nexus-keybinds.lua") then require("custom.nexus-keybinds") end -- caelestia4: shortcuts changed in Nexus (before the keybinds: it changes them as they are made)
require("hyprland.keybinds")
require("hyprland.resizer") -- caelestia4: Caelestia's window resizer (PiP, Bitwarden, size tags)
require("hyprland.session") -- caelestia4: reopen apps on their workspaces at login

-- Custom configurations --
if is_file_exists(HOME .. "/.config/hypr/custom/execs.lua") then
    require("custom.execs")
end
if is_file_exists(HOME .. "/.config/hypr/custom/general.lua") then
    require("custom.general")
end
if is_file_exists(HOME .. "/.config/hypr/custom/rules.lua") then
    require("custom.rules")
end
if is_file_exists(HOME .. "/.config/hypr/custom/keybinds.lua") then
    require("custom.keybinds")
end

-- Workspace rules and screens (monitors.lua is saved by Nexus > Display) --
if is_file_exists(HOME .. "/.config/hypr/workspaces.lua") then
    require("workspaces")
end
if is_file_exists(HOME .. "/.config/hypr/monitors.lua") then
    require("monitors")
end

-- Shell overrides --
require("hyprland.shellOverrides.main")
