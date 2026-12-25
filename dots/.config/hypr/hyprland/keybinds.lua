-- caelestia4: hyprland.lua loads the variables first (these requires then do nothing). They stay for Nexus's
-- keybinds dump (nexus-keybinds-dump.lua), which runs this file on its own
require("hyprland.lib")
require("hyprland.variables")
if is_file_exists(HOME .. "/.config/hypr/custom/variables.lua") then
    require("custom.variables")
end

local qsScripts = "$HOME/.config/quickshell/$qsConfig/scripts"
local hyprScripts = "$HOME/.config/hypr/hyprland/scripts"
local qsIpcCall = "qs -c $qsConfig ipc call"
local qsIsAlive = qsIpcCall .. " TEST_ALIVE"

-- caelestia4: tap Super = launcher. A release bind, because Hyprland cancels one when another key is used while Super is
-- held (Super+Q, Super+scroll...); a press bind on hl.dsp.global gets its release whatever came between
hl.bind("SUPER + SUPER_L", hl.dsp.global("quickshell:searchToggleRelease"), { release = true, description = "Shell: Toggle search" })
hl.bind("SUPER + SUPER_R", hl.dsp.global("quickshell:searchToggleRelease"), { release = true })
hl.bind("SUPER + SUPER_L", hl.dsp.exec_cmd(qsIsAlive .. " || pkill fuzzel || fuzzel"))
hl.bind("SUPER + SUPER_R", hl.dsp.exec_cmd(qsIsAlive .. " || pkill fuzzel || fuzzel"))

hl.bind("SUPER_L", hl.dsp.global("quickshell:workspaceNumber"), { ignore_mods = true, transparent = true })
hl.bind("SUPER_R", hl.dsp.global("quickshell:workspaceNumber"), { ignore_mods = true, transparent = true })
hl.bind("SUPER_L", hl.dsp.global("quickshell:workspaceNumber"),
    { ignore_mods = true, transparent = true, release = true })
hl.bind("SUPER_R", hl.dsp.global("quickshell:workspaceNumber"),
    { ignore_mods = true, transparent = true, release = true })
-- caelestia4: window switcher (windowSwitcher/WindowSwitcher.qml, end-4 PR #3693): hold Super, Tab = next window,
-- Shift+Tab = previous, release Super = switch. The release comes from the transparent Super binds below
hl.bind("SUPER + Tab", hl.dsp.global("quickshell:windowSwitcherNext"), { description = "Shell: Window switcher" })
hl.bind("SUPER + SHIFT + Tab", hl.dsp.global("quickshell:windowSwitcherPrev"), { description = "Shell: Window switcher (back)" })
hl.bind("SUPER_L", hl.dsp.global("quickshell:windowSwitcherSuper"), { ignore_mods = true, transparent = true })
hl.bind("SUPER_R", hl.dsp.global("quickshell:windowSwitcherSuper"), { ignore_mods = true, transparent = true })
-- caelestia4: Windows-style Alt+Tab over workspaces (overview/Overview.qml): hold Alt, Tab = next workspace,
-- Shift+Tab = previous, release Alt = switch. The release binds only act while Alt+Tabbing.
-- Hyprland only fires a key's release bind if a press bind of that key saw the press, hence the no-op press
-- binds; non_consuming so apps still get Alt.
hl.bind("ALT + Tab", hl.dsp.global("quickshell:overviewAltTabNext"), { description = "Shell: Alt+Tab workspaces" })
hl.bind("ALT + SHIFT + Tab", hl.dsp.global("quickshell:overviewAltTabPrev"))
hl.bind("ALT_L", hl.dsp.global("quickshell:overviewAltPressed"), { ignore_mods = true, transparent = true, non_consuming = true })
hl.bind("ALT_R", hl.dsp.global("quickshell:overviewAltPressed"), { ignore_mods = true, transparent = true, non_consuming = true })
hl.bind("ALT_L", hl.dsp.global("quickshell:overviewAltTabCommit"), { ignore_mods = true, transparent = true, release = true, non_consuming = true })
hl.bind("ALT_R", hl.dsp.global("quickshell:overviewAltTabCommit"), { ignore_mods = true, transparent = true, release = true, non_consuming = true })
hl.bind("SUPER + V", hl.dsp.global("quickshell:overviewClipboardToggle"))
hl.bind("SUPER + Period", hl.dsp.global("quickshell:overviewEmojiToggle"))
hl.bind("SUPER + A", hl.dsp.global("quickshell:sidebarLeftToggle"), { description = "Shell: Toggle left sidebar" })
hl.bind("SUPER + ALT + A", hl.dsp.global("quickshell:sidebarLeftToggleDetach"))
hl.bind("SUPER + B", hl.dsp.global("quickshell:sidebarLeftToggle"))
hl.bind("SUPER + O", hl.dsp.global("quickshell:sidebarLeftToggle"))
hl.bind("SUPER + N", hl.dsp.global("quickshell:sidebarRightToggle"), { description = "Shell: Toggle right sidebar" })
hl.bind("SUPER + Slash", hl.dsp.global("quickshell:cheatsheetToggle"), { description = "Shell: Toggle cheatsheet" })
hl.bind("SUPER + K", hl.dsp.global("quickshell:oskToggle"), { description = "Shell: Toggle on-screen keyboard" })
hl.bind("SUPER + M", hl.dsp.global("quickshell:mediaControlsToggle"), { description = "Shell: Toggle media controls" })
hl.bind("SUPER + G", hl.dsp.global("quickshell:overlayToggle"), { description = "Shell: Toggle widget overlay" })
hl.bind("CTRL + ALT + Delete", hl.dsp.global("quickshell:sessionToggle"), { description = "Shell: Toggle session menu" })
hl.bind("SUPER + J", hl.dsp.global("quickshell:barToggle"), { description = "Shell: Toggle bar" })
hl.bind("CTRL + ALT + Delete", hl.dsp.exec_cmd(qsIsAlive .. " || pkill wlogout || wlogout -p layer-shell"))
-- caelestia4: the agent (the Assistant's ACP backend; modules/caelestia/KeybindBridge.qml). Super+Ctrl+A opens it,
-- Super+Ctrl+Shift+A continues its session in a terminal, Super+Ctrl+D dictates into the assistant (Voxtype, when on),
-- Super+Ctrl+E puts the text selected in any window in its input (nothing is sent by it; not on the lock screen).
-- The panic key stops the agent and its computer-use tools, on the lock screen and in any submap too: the global tells
-- the shell, and its exec twin runs agent-panic.py on its own, so it works when the shell is stuck. No qsIsAlive guard
hl.bind("SUPER + CTRL + A", hl.dsp.global("quickshell:assistantAgent"), { description = "Shell: Open the agent" })
hl.bind("SUPER + CTRL + SHIFT + A", hl.dsp.global("quickshell:assistantTerminal"),
    { description = "Shell: Continue the agent's session in a terminal" })
hl.bind("SUPER + CTRL + D", hl.dsp.global("quickshell:assistantDictate"),
    { description = "Shell: Dictate into the assistant" })
hl.bind("SUPER + CTRL + E", hl.dsp.global("quickshell:assistantSelection"),
    { description = "Shell: Ask about the selected text" })
hl.bind("SUPER + SHIFT + Escape", hl.dsp.global("quickshell:agentPanic"),
    { locked = true, submap_universal = true,
      description = "Shell: Stop the agent, its computer-use tools and running reviews" })
hl.bind("SUPER + SHIFT + Escape",
    hl.dsp.exec_cmd("/usr/bin/env python3 -I " .. qsScripts .. "/caelestia4/agent-panic.py"),
    { locked = true, submap_universal = true })

-- caelestia4 (upstream #2218): next / previous dashboard tab while the dashboard (Super+M) is open
hl.bind("SUPER + ALT + Right", hl.dsp.global("caelestia:dashNext"), { repeating = true, description = "Shell: Next dashboard tab" })
hl.bind("SUPER + ALT + Left", hl.dsp.global("caelestia:dashPrev"), { repeating = true, description = "Shell: Previous dashboard tab" })
hl.bind("XF86MonBrightnessUp", hl.dsp.global("caelestia:brightnessUp"),
    { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.global("caelestia:brightnessDown"),
    { locked = true, repeating = true })
-- caelestia4: by Nexus > Audio's Volume step, up to its Highest volume (the script reads both at each press)
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd(qsScripts .. "/caelestia4/volume.sh up"),
    { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd(qsScripts .. "/caelestia4/volume.sh down"),
    { locked = true, repeating = true })

hl.bind("CTRL + SUPER + T", hl.dsp.global("quickshell:wallpaperSelectorToggle"),
    { description = "Shell: Change wallpaper" })
hl.bind("CTRL + SUPER + ALT + T", hl.dsp.global("quickshell:wallpaperSelectorRandom"),
    { description = "Shell: Random wallpaper" })
-- caelestia4: end4-pC presets (wallpaper, desktop widgets, colours, lock screen), the next or previous one installed
-- (Nexus > Wallpaper & style > Presets lists them in this order)
hl.bind("CTRL + SUPER + P", hl.dsp.exec_cmd("python3 " .. qsScripts .. "/presets/preset-import.py --next"),
    { description = "Shell: Next preset" })
hl.bind("CTRL + SUPER + SHIFT + P", hl.dsp.exec_cmd("python3 " .. qsScripts .. "/presets/preset-import.py --previous"),
    { description = "Shell: Previous preset" })
hl.bind("CTRL + SUPER + SHIFT + D", hl.dsp.global("quickshell:toggleLightDark"),
    { description = "Shell: Toggle light/dark mode" })
hl.bind("CTRL + SUPER + T", hl.dsp.exec_cmd(qsIsAlive .. " || " .. qsScripts .. "/colors/switchwall.sh"))
-- caelestia4: the shell is a unit (caelestia4-shell.service), restart it through systemd
hl.bind("CTRL + SUPER + R", hl.dsp.exec_cmd("systemctl --user restart caelestia4-shell.service"),
    { description = "Shell: Restart widgets" })
-- caelestia4: for when there is no sound: PipeWire and WirePlumber again (Nexus > Audio > Restart sound). By the script
-- alone when the shell is down
hl.bind("CTRL + SUPER + SHIFT + R", hl.dsp.global("caelestia:restartSound"), { description = "Shell: Restart sound" })
hl.bind("CTRL + SUPER + SHIFT + R", hl.dsp.exec_cmd(qsIsAlive .. " || " .. qsScripts .. "/caelestia4/restart-audio.sh"))

--##! Utilities
--# Screenshot, Record, OCR, Color picker, Clipboard history
hl.bind("SUPER + V", hl.dsp.exec_cmd(
        qsIsAlive .. " || pkill fuzzel || cliphist list | fuzzel --match-mode fzf --dmenu | cliphist decode | wl-copy"),
    { description = "Utilities: Clipboard history >> clipboard" })
hl.bind("SUPER + Period", hl.dsp.exec_cmd(
        qsIsAlive .. " || pkill fuzzel || " .. hyprScripts .. "/fuzzel-emoji.sh copy"),
    { description = "Utilities: Emoji >> clipboard" })
hl.bind("SUPER + SHIFT + S", hl.dsp.global("quickshell:regionScreenshot"), { description = "Utilities: Screen snip" })
hl.bind("SUPER + SHIFT + S",
    hl.dsp.exec_cmd(qsIsAlive .. " || pidof slurp || hyprshot --freeze --clipboard-only --mode region --silent"))
hl.bind("SUPER + SHIFT + A", hl.dsp.global("quickshell:regionSearch"), { description = "Utilities: Google Lens" })
hl.bind("SUPER + SHIFT + A", hl.dsp.exec_cmd(qsIsAlive .. " || pidof slurp || " .. hyprScripts .. "/snip_to_search.sh"))
--# OCR
hl.bind("SUPER + SHIFT + X", hl.dsp.global("quickshell:regionOcr"),
    { description = "Utilities: Character recognition >> clipboard" })
hl.bind("SUPER + SHIFT + T", hl.dsp.global("quickshell:screenTranslate"),
    { description = "Utilities: Translate screen content" })
hl.bind("SUPER + SHIFT + X", hl.dsp.exec_cmd(qsIsAlive .. " || pidof slurp || " .. hyprScripts .. "/ocr_region.sh"))
--# QR code: no other program for when the shell isn't running
hl.bind("SUPER + SHIFT + D", hl.dsp.global("quickshell:regionQr"),
    { description = "Utilities: Read a QR code >> clipboard" })
--# Pinned pictures: the region selector makes them. No other program for when the shell isn't running
hl.bind("SUPER + ALT + P", hl.dsp.global("quickshell:pinsToggle"),
    { description = "Utilities: Hide or show pinned pictures" })
--# Color picker
hl.bind("SUPER + SHIFT + C", hl.dsp.exec_cmd("hyprpicker -a"),
    { description = "Utilities: Pick color #RRGGBB >> clipboard" })
--# Recording stuff
hl.bind("SUPER + SHIFT + R", hl.dsp.global("quickshell:regionRecord"),
    { locked = true, description = "Utilities: Record region (no sound)" })
hl.bind("SUPER + SHIFT + R", hl.dsp.exec_cmd(qsIsAlive .. " || " .. qsScripts .. "/videos/record.sh"), { locked = true })
hl.bind("SUPER + ALT + R", hl.dsp.global("quickshell:regionRecord"), { locked = true })
hl.bind("SUPER + ALT + R", hl.dsp.exec_cmd(qsIsAlive .. " || " .. qsScripts .. "/videos/record.sh"), { locked = true })
hl.bind("CTRL + ALT + R", hl.dsp.exec_cmd(qsScripts .. "/videos/record.sh --fullscreen"), { locked = true })
hl.bind("SUPER + SHIFT + ALT + R", hl.dsp.exec_cmd(qsScripts .. "/videos/record.sh --fullscreen --sound"),
    { locked = true, description = "Utilities: Record screen (with sound)" })
--# Fullscreen screenshot
local grimhyprctl = "grim -o \"$(hyprctl activeworkspace -j | jq -r '.monitor')\""
hl.bind("Print", hl.dsp.exec_cmd(grimhyprctl .. " - | wl-copy"),
    { locked = true, description = "Utilities: Screenshot >> clipboard" })
-- One picture for the file and the clipboard, into Nexus' "Save screenshots to" when that is set
hl.bind("CTRL + Print", hl.dsp.exec_cmd(qsScripts .. "/images/screenshot.sh --screen"),
    { locked = true, non_consuming = true, description = "Utilities: Screenshot >> clipboard & file" })

--##! Screen
--# Zoom
local function zoomfunction(value)
    local zoomvalue = hl.get_config("cursor:zoom_factor")
    if (zoomvalue + value) > 3.0 then
        hl.config({ cursor = { zoom_factor = 3.0 } })
    elseif (zoomvalue + value) < 1.0 then
        hl.config({ cursor = { zoom_factor = 1.0 } })
    else
        hl.config({ cursor = { zoom_factor = zoomvalue + value } })
    end
end
hl.bind("SUPER + Minus", function() zoomfunction(-0.3) end, { repeating = true, description = "Screen: Zoom out" })
hl.bind("SUPER + Equal", function() zoomfunction(0.3) end, { repeating = true, description = "Screen: Zoom in" })

--# Zoom with keypad
hl.bind("SUPER + code:82", function() zoomfunction(-0.3) end, { repeating = true })
hl.bind("SUPER + code:86", function() zoomfunction(0.3) end, { repeating = true })

--##! Media
-- caelestia4: the shell controls the player it shows (modules/caelestia/adapters/Players.qml), on the lock screen too.
-- playerctl, which takes the first player it finds, only runs when the shell doesn't
local mediaNextCommand = qsIsAlive ..
    " || playerctl next || playerctl position `bc <<< \"100 * $(playerctl metadata mpris:length) / 1000000 / 100\"`"
local mediaPrevCommand = qsIsAlive .. " || playerctl previous"
local mediaToggleCommand = qsIsAlive .. " || playerctl play-pause"
hl.bind("SUPER + SHIFT + N", hl.dsp.global("caelestia:mediaNext"), { locked = true, description = "Media: Next track" })
hl.bind("SUPER + SHIFT + N", hl.dsp.exec_cmd(mediaNextCommand), { locked = true })
hl.bind("XF86AudioNext", hl.dsp.global("caelestia:mediaNext"), { locked = true })
hl.bind("XF86AudioNext", hl.dsp.exec_cmd(mediaNextCommand), { locked = true })
hl.bind("XF86AudioPrev", hl.dsp.global("caelestia:mediaPrev"), { locked = true })
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd(mediaPrevCommand), { locked = true })
hl.bind("SUPER + SHIFT + ALT + mouse:275", hl.dsp.global("caelestia:mediaPrev"))
hl.bind("SUPER + SHIFT + ALT + mouse:275", hl.dsp.exec_cmd(mediaPrevCommand))
hl.bind("SUPER + SHIFT + ALT + mouse:276", hl.dsp.global("caelestia:mediaNext"))
hl.bind("SUPER + SHIFT + ALT + mouse:276", hl.dsp.exec_cmd(mediaNextCommand))
hl.bind("SUPER + SHIFT + B", hl.dsp.global("caelestia:mediaPrev"),
    { locked = true, description = "Media: Previous track" })
hl.bind("SUPER + SHIFT + B", hl.dsp.exec_cmd(mediaPrevCommand), { locked = true })
hl.bind("SUPER + SHIFT + P", hl.dsp.global("caelestia:mediaToggle"),
    { locked = true, description = "Media: Play/pause media" })
hl.bind("SUPER + SHIFT + P", hl.dsp.exec_cmd(mediaToggleCommand), { locked = true })
-- caelestia4 (caelestia-dots/caelestia#484): seek the active player 5 s / 10 s (the shell's Players picks it)
hl.bind("SUPER + SHIFT + Period", hl.dsp.global("caelestia:mediaSeekForward"),
    { locked = true, repeating = true, description = "Media: Seek forward 5 s" })
hl.bind("SUPER + SHIFT + Comma", hl.dsp.global("caelestia:mediaSeekBackward"),
    { locked = true, repeating = true, description = "Media: Seek backward 5 s" })
hl.bind("CTRL + SUPER + SHIFT + Period", hl.dsp.global("caelestia:mediaSeekForwardLong"),
    { locked = true, repeating = true, description = "Media: Seek forward 10 s" })
hl.bind("CTRL + SUPER + SHIFT + Comma", hl.dsp.global("caelestia:mediaSeekBackwardLong"),
    { locked = true, repeating = true, description = "Media: Seek backward 10 s" })
hl.bind("XF86AudioPlay", hl.dsp.global("caelestia:mediaToggle"), { locked = true })
hl.bind("XF86AudioPlay", hl.dsp.exec_cmd(mediaToggleCommand), { locked = true })
hl.bind("XF86AudioPause", hl.dsp.global("caelestia:mediaToggle"), { locked = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd(mediaToggleCommand), { locked = true })
hl.bind("XF86AudioMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_SINK@ toggle"), { locked = true })
hl.bind("SUPER + SHIFT + M", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_SINK@ toggle"),
    { locked = true, description = "Media: Toggle mute" })
hl.bind("ALT + XF86AudioMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_SOURCE@ toggle"), { locked = true })
hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_SOURCE@ toggle"), { locked = true })
hl.bind("SUPER + ALT + M", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_SOURCE@ toggle"),
    { locked = true, description = "Media: Toggle mic" })

--#!
--##! Window
--# Focusing
hl.bind("SUPER + mouse:272", hl.dsp.window.drag(), { mouse = true, description = "Window: Move" })
hl.bind("SUPER + mouse:274", hl.dsp.window.drag(), { mouse = true })
hl.bind("SUPER + mouse:273", hl.dsp.window.resize(), { mouse = true, description = "Window: Resize" })
--#/# bind = SUPER + ←/↑/→/↓,, -- Focus in direction
for i = 1, 4 do
    local arrowkey = { "Left", "Right", "Up", "Down" }
    local focusdir = { "l", "r", "u", "d" }
    hl.bind("SUPER + " .. arrowkey[i], hl.dsp.focus({ direction = focusdir[i] }),
        { description = "Window: Focus " .. arrowkey[i] })
end
for i = 1, 2 do
    local arrowkey = { "BracketLeft", "BracketRight" }
    local focusdir = { "l", "r" }
    hl.bind("SUPER + " .. arrowkey[i], hl.dsp.focus({ direction = focusdir[i] }))
end
--#/# bind = SUPER + SHIFT, ←/↑/→/↓,, -- Move in direction
for i = 1, 4 do
    local arrowkey = { "Left", "Right", "Up", "Down" }
    local focusdir = { "l", "r", "u", "d" }
    hl.bind("SUPER + SHIFT + " .. arrowkey[i], hl.dsp.window.move({ direction = focusdir[i] }),
        { description = "Window: Move " .. arrowkey[i] })
end

hl.bind("ALT + F4",
    function()
        hl.exec_cmd(
            qsScripts .. "/caelestia4/hypr-notice.sh close-key")
    end,
    { non_consuming = true })
hl.bind("SUPER + Q", hl.dsp.window.close(), { description = "Window: Close" })
hl.bind("SUPER + SHIFT + ALT + Q", hl.dsp.exec_cmd("hyprctl kill"), { description = "Window: Forcefully zap a window" })

--# Window split ratio
--#/# binde = SUPER, ;/',, -- Adjust split ratio
-- caelestia4: in the words of the layout in front, and the scrolling layout for one workspace (layouts.lua)
hl.bind("SUPER + Semicolon", function() require("hyprland.layouts").resize(-1) end,
    { repeating = true, description = "Window: Smaller split or column" })
hl.bind("SUPER + Apostrophe", function() require("hyprland.layouts").resize(1) end,
    { repeating = true, description = "Window: Larger split or column" })
hl.bind("SUPER + Y", function() require("hyprland.layouts").toggle() end,
    { description = "Window: Scrolling layout on this workspace" })
hl.bind("SUPER + SHIFT + Y", function() require("hyprland.layouts").next_width() end,
    { description = "Window: Next column width" })
--# Positioning mode
hl.bind("SUPER + ALT + Space", hl.dsp.window.float({ action = "toggle" }), { description = "Window: Float/Tile" })
-- caelestia4: layout_aware = false: focusing another window ends it in the scrolling layout too, as in the others
-- (input.lua, at client_requested_fs_uses_layout_handler, has the reason, and does the same for the pinch)
hl.bind("SUPER + D", hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle", layout_aware = false }),
    { description = "Window: Maximize" })
hl.bind("SUPER + F", hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle", layout_aware = false }),
    { description = "Window: Fullscreen" })
hl.bind("SUPER + ALT + F", hl.dsp.window.fullscreen_state({ internal = 0, client = 3, action = "toggle", layout_aware = false }),
    { description = "Window: Fullscreen spoof" })
hl.bind("SUPER + P", hl.dsp.window.pin(), { description = "Window: Pin" })

--#/# bind = SUPER+ALT, Hash,, -- Send to workspace -- (1, 2, 3,...)
for i = 1, 10 do
    hl.bind("SUPER + ALT + " .. (i % 10), function()
        hl.dispatch(hl.dsp.window.move({ workspace = workspace_in_group(i), follow = false }))
    end, { description = "Window: Send to workspace " .. i })
end
--# We also use raw keycodes because some keyboard layouts register number keys as different chars. The codes can be verified with `wev`
-- for i = 1, 10 do
--     local numberkey = { 10, 11, 12, 13, 14, 15, 16, 17, 18, 19 }
--     hl.bind("SUPER + ALT + code:" .. numberkey[i], function()
--         hl.dispatch(hl.dsp.window.move({ workspace = workspace_in_group(i), follow = false }))
--     end)
-- end
--# keypad numbers
for i = 1, 10 do
    local numpadkey = { 87, 88, 89, 83, 84, 85, 79, 80, 81, 90 }
    hl.bind("SUPER + ALT + code:" .. numpadkey[i], function()
        hl.dispatch(hl.dsp.window.move({ workspace = workspace_in_group(i), follow = false }))
    end)
end

--# #/# bind = SUPER+SHIFT, Scroll ↑/↓,, -- Send to workspace left/right
for i = 1, 4 do
    local key = { "SUPER + SHIFT + mouse_", "SUPER + ALT + mouse_" }
    local keycombos = { key[1] .. "up", key[1] .. "down", key[2] .. "up", key[2] .. "down" }
    local prefix = { "r-", "r+", "r-", "r+" }
    hl.bind(keycombos[i], hl.dsp.window.move({ workspace = prefix[i] .. "1" }))
end

--#/# bind = SUPER+SHIFT, Page_↑/↓,, -- Send to workspace left/right
for i = 1, 2 do
    local keydirs = { "Up", "Down" }
    local prefix = { "r-", "r+" }
    local descdir = { "left", "right" }
    hl.bind("SUPER + SHIFT + Page_" .. keydirs[i], hl.dsp.window.move({ workspace = prefix[i] .. "1" }), {description = "Window: Send to workspace " .. descdir[i]})
end
for i = 1, 4 do
    local key = { "SUPER + ALT + Page_", "CTRL + SUPER + SHIFT + " }
    local keycombos = { key[1] .. "down", key[1] .. "up", key[2] .. "Right", key[2] .. "Left" }
    local prefix = { "r+", "r-", "r+", "r-" }
    hl.bind(keycombos[i], hl.dsp.window.move({ workspace = prefix[i] .. "1" })) -- # [hidden]
end

hl.bind("SUPER + ALT + S",
    hl.dsp.window.move({ workspace = "special:special", follow = false }), { description = "Window: Send to scratchpad" })
hl.bind("CTRL + SUPER + S", hl.dsp.workspace.toggle_special("special"))

--##! Workspace
--# Switching
--#/# bind = SUPER, Hash,, -- Focus workspace -- (1, 2, 3,...)
for i = 1, 10 do
    hl.bind("SUPER + " .. (i % 10), function()
        hl.dispatch(hl.dsp.focus({ workspace = workspace_in_group(i) }))
    end, { description = "Workspace: Focus " .. i })
end
--# We also use raw keycodes because some keyboard layouts register number keys as different chars. The codes can be verified with `wev`
for i = 1, 10 do
    local numberkey = { 10, 11, 12, 13, 14, 15, 16, 17, 18, 19 }
    hl.bind("SUPER + code:" .. numberkey[i], function()
        hl.dispatch(hl.dsp.focus({ workspace = workspace_in_group(i) }))
    end)
end
--# keypad numbers
for i = 1, 10 do
    local numpadkey = { 87, 88, 89, 83, 84, 85, 79, 80, 81, 90 }
    hl.bind("SUPER + code:" .. numpadkey[i], function()
        hl.dispatch(hl.dsp.focus({ workspace = workspace_in_group(i) }))
    end)
end

--#/# bind = CTRL+SUPER, ←/→,, -- Focus left/right
--#/# bind = CTRL+SUPER+ALT, ←/→,, -- # [hidden] Focus busy left/right
for i = 1, 2 do
    local keys = { "Left", "Right" }
    local prefix = { "r-", "r+" }
    local descdir = { "left", "right" }
    hl.bind("CTRL + SUPER + " .. keys[i], hl.dsp.focus({ workspace = prefix[i] .. "1" }), {description = "Workspace: Focus " .. descdir[i]})
end
for i = 1, 2 do
    local keys = { "Left", "Right" }
    local prefix = { "m-", "m+" }
    hl.bind("CTRL + SUPER + ALT + " .. keys[i], hl.dsp.focus({ workspace = prefix[i] .. "1" }))
end
--#/# bind = SUPER, Page_↑/↓,, -- Focus left/right
for i = 1, 4 do
    local key = { "SUPER + Page_Down", "SUPER + Page_Up" }
    local keycombos = { key[1], key[2], "CTRL + " .. key[1], "CTRL + " .. key[2] }
    local prefix = { "r+", "r-", "r+", "r-" }
    hl.bind(keycombos[i], hl.dsp.focus({ workspace = prefix[i] .. "1" }))
end
--#/# bind = SUPER, Scroll ↑/↓,, -- Focus left/right
for i = 1, 4 do
    local key = { "SUPER + mouse_down", "SUPER + mouse_up" }
    local keycombos = { key[1], key[2], "CTRL + " .. key[1], "CTRL + " .. key[2] }
    local prefix = { "+", "-", "r+", "r-" }
    hl.bind(keycombos[i], hl.dsp.focus({ workspace = prefix[i] .. "1" }))
end
--## Special
-- caelestia4: hides whichever special workspace is shown (music, communication...), else shows the scratchpad, or the
-- special workspace used last when the scratchpad is empty
hl.bind("SUPER + S", function() require("hyprland.specialws").toggle("specialws")() end, { description = "Workspace: Show or hide a special workspace" })
hl.bind("SUPER + mouse:275", hl.dsp.workspace.toggle_special("special"))
for i = 1, 4 do
    local key = { "BracketLeft", "BracketRight", "Up", "Down" }
    local prefix = { "-1", "+1", "r-5", "r+5" }
    hl.bind("CTRL + SUPER + " .. key[i], hl.dsp.focus({ workspace = prefix[i] }))
end

--##! Virtual machines
hl.define_submap("virtual-machine", function()
    hl.bind("SUPER + ALT + F1", function()
        local currentsubmap = hl.get_current_submap()
        if currentsubmap == "virtual-machine" then
            hl.dispatch(hl.dsp.exec_cmd(
                qsScripts .. "/caelestia4/hypr-notice.sh vm-off"))
            hl.dispatch(hl.dsp.submap("reset"))
        elseif currentsubmap == "" then
            hl.dispatch(hl.dsp.exec_cmd(
                qsScripts .. "/caelestia4/hypr-notice.sh vm-on"))
            hl.dispatch(hl.dsp.submap("virtual-machine"))
        end
    end, { submap_universal = true })
end)


--##! Session
hl.bind("SUPER + L", hl.dsp.exec_cmd("loginctl lock-session"), { description = "Session: Lock" })
hl.bind("SUPER + SHIFT + L", hl.dsp.exec_cmd("systemctl suspend || loginctl suspend"),
    { locked = true, description = "Session: Sleep" }) -- Sleep
-- hl.bind("switch:on:Lid Switch", hl.dsp.exec_cmd("systemctl suspend || loginctl suspend"), {locked = true} ) -- # [hidden] Suspend when laptop lid is closed, uncomment if for whatever reason it's not the default behavior

hl.bind("CTRL + SHIFT + ALT + SUPER + Delete", hl.dsp.exec_cmd("systemctl poweroff || loginctl poweroff"),
    { description = "Session: Shut down" }) -- # [hidden] Power off


--##! Apps
hl.bind("SUPER + Return", hl.dsp.exec_cmd(terminal), { description = "App: Terminal" })
hl.bind("SUPER + T", hl.dsp.exec_cmd(terminal))
hl.bind("CTRL + ALT + T", hl.dsp.exec_cmd(terminal))
hl.bind("SUPER + E", hl.dsp.exec_cmd(fileManager), { description = "App: File manager" })
hl.bind("SUPER + W", hl.dsp.exec_cmd(browser), { description = "App: Browser" })
hl.bind("SUPER + C", hl.dsp.exec_cmd(codeEditor), { description = "App: Code editor" })
hl.bind("CTRL + SUPER + SHIFT + ALT + W", hl.dsp.exec_cmd(officeSoftware), { description = "App: Office software" })
hl.bind("SUPER + X", hl.dsp.exec_cmd(textEditor), { description = "App: Text editor" })
hl.bind("CTRL + SUPER + V", hl.dsp.exec_cmd(volumeMixer), { description = "App: Volume mixer" })
hl.bind("SUPER + I", hl.dsp.exec_cmd(settingsApp), { description = "App: Settings (Nexus)" })
-- caelestia4: Ctrl+Shift+Esc shows the system-monitor special workspace (btop) instead, see below; the task manager
-- moved to Ctrl+Shift+Alt+Esc
hl.bind("CTRL + SHIFT + ALT + Escape", hl.dsp.exec_cmd(taskManager), { description = "App: Task manager" })

-- caelestia4: Caelestia's special workspaces; each opens its app on first use (specialws.lua, apps in
-- ~/.config/caelestia/cli.json "toggles"). Super+S shows the last one used when the scratchpad is empty.
local specialws = require("hyprland.specialws")
hl.bind("CTRL + SHIFT + Escape", specialws.toggle("sysmon"), { description = "Workspace: System monitor (btop)" })
hl.bind("CTRL + SUPER + M", specialws.toggle("music"), { description = "Workspace: Music" })
hl.bind("SUPER + ALT + D", specialws.toggle("communication"), { description = "Workspace: Communication (Discord)" })
hl.bind("SUPER + R", specialws.toggle("todo"), { description = "Workspace: Todo" })
-- caelestia4: hide every window of the workspace, and show them again (hidewindows.lua)
hl.bind("SUPER + H", function() require("hyprland.hidewindows").toggle() end, { description = "Workspace: Hide or show all its windows" })

--# Cursed stuff
--## Make window not amogus large
-- caelestia4: an exact size (relative = false, Hyprland's default; the old positional "exact" was ignored)
hl.bind("CTRL + SUPER + Backslash", hl.dsp.window.resize({ x = 640, y = 480, relative = false }))
