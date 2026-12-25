-- This file sources other files in `hyprland` and `custom` folders
-- You wanna add your stuff in files in `custom`
-- caelestia4: who wins. Later files win, in this order:
--   1. the defaults in hyprland/ (replaced at every update: don't edit them)
--   2. your files in custom/ (never overwritten): they win over the defaults
--   3. workspaces.lua, monitors.lua (Nexus > Display saves the screens)
--   4. hyprland/shellOverrides/main.lua: the settings you change in Nexus. They win over custom/ too, so a
--      key set both in Nexus and in custom/general.lua takes Nexus's value; reset it in Nexus to let yours apply.
--      The animation style picked in Nexus is the exception: an hl.animation of yours in custom/ wins in every style.
--   5. the layout Super+Y gave a workspace (hyprland/layouts.lua): it wins over a rule of yours for that workspace.
--      Only a rule for several ("r[1-9]") with a layout, after one of yours for just that workspace, still wins over it.
-- Shortcuts are the exception: Nexus's (custom/nexus-keybinds.lua) load before the default keybinds, so yours in
-- custom/keybinds.lua come after both. One of yours on a default's keys takes the default's place (hyprland/userbinds.lua).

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
require("hyprland.x11scale") -- caelestia4: the screen's scale for X11 programs
local input = require("hyprland.input") -- caelestia4: keyboard, mouse, touchpad, gestures, cursor (split from general.lua)
local animations = require("hyprland.animations") -- caelestia4: curves, animations and their styles (split from general.lua)
require("hyprland.rules")
local gaming = require("hyprland.gaming") -- caelestia4: the "game" tag and what games get (tearing, VRR, background frames)
require("hyprland.colors")
local userbinds = require("hyprland.userbinds") -- caelestia4: your shortcuts take the place of the defaults on their keys
userbinds.watch()
if is_file_exists(HOME .. "/.config/hypr/custom/nexus-keybinds.lua") then require("custom.nexus-keybinds") end -- caelestia4: shortcuts changed in Nexus (before the keybinds: it changes them as they are made)
userbinds.wrap()
userbinds.file("default", "hyprland.keybinds")
userbinds.file("extra", "hyprland.resizer") -- caelestia4: Caelestia's window resizer (PiP, Bitwarden, size tags)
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
if is_file_exists(HOME .. "/.config/hypr/custom/gaming.lua") then -- caelestia4: your games (see hyprland/gaming.lua)
    require("custom.gaming")
end
gaming.addEffects() -- caelestia4: after every rule that adds the "game" tag, custom/gaming.lua's too (see gaming.lua)
if is_file_exists(HOME .. "/.config/hypr/custom/keybinds.lua") then
    userbinds.file("user", "custom.keybinds")
end

-- Workspace rules and screens (monitors.lua is saved by Nexus > Display) --
if is_file_exists(HOME .. "/.config/hypr/workspaces.lua") then
    require("workspaces")
end
if is_file_exists(HOME .. "/.config/hypr/monitors.lua") then
    require("monitors")
end

-- Shell overrides --
-- caelestia4: last on purpose, so a setting changed in Nexus wins over the defaults and over custom/ (see the top)
require("hyprland.shellOverrides.main")
animations.finish() -- caelestia4: every hl.animation of yours is known now (see animations.lua)
input.finish() -- caelestia4: and every hl.gesture (see input.lua)
require("hyprland.layouts").setup() -- caelestia4: the workspaces whose layout Super+Y changed (general.layout is final now)
