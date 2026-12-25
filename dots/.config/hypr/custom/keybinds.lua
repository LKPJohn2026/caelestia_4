-- caelestia4: your shortcuts (hl.bind). They load after the defaults and after the ones changed in Nexus.
-- One of yours on the keys of a default takes that default's place. To have both, say keep_default:
--   hl.bind("SUPER + Q", hl.dsp.exec_cmd("..."), { keep_default = true, description = "Mine: ..." })
-- This file is yours: updates never overwrite it. It loads after the defaults in ~/.config/hypr/hyprland/, so what you
-- set here wins over them. Settings changed in Nexus load after it (hyprland/shellOverrides/main.lua) and win over it:
-- to use your value for a key Nexus has set, reset that row in Nexus.

hl.bind("CTRL+SUPER+ALT+Slash", hl.dsp.exec_cmd(app("xdg-open ~/.config/hypr/custom/keybinds.lua")), {description = "Edit user keybinds"} )
