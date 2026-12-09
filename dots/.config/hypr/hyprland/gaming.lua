-- caelestia4: games. Every game window gets the "game" tag (a dynamic tag: `hyprctl clients` shows it as game*), and
-- one rule on that tag gives games what they need. Settings for games live here too.
-- Yours go in ~/.config/hypr/custom/gaming.lua, which loads after this file: add a game with one tag rule
--   hl.window_rule({ match = { class = "^(MyGame)$" }, tag = "+game", content = "game" })
-- or turn a rule below off through its handle: GAMING_RULES.wine:set_enabled(false). Nexus's settings
-- (hyprland/shellOverrides) load after both, so a setting changed in Nexus wins over this file and yours.

-- Options, read each time an event fires, so custom/gaming.lua can change them after this file has loaded
GAMING = {
    warp_pointer = true, -- put the pointer back into a game when it becomes the active window (the hook below)
    warp_delay = 60,     -- ms to wait after the switch before that
}

hl.config({
    general = {
        allow_tearing = true, -- lets the game rule's `immediate` tear (lowest input lag)
    },
    misc = {
        vrr = 2,                    -- adaptive sync for fullscreen windows only
        render_unfocused_fps = 60,  -- frame rate of a game you can't see (render_unfocused below)
    },
})

-- The "game" tag. content = "game" also tells the screen it's a game (misc.vrr = 3 keys on it); content is a static
-- effect, so it only sticks in rules that match the window when it opens, like these.
GAMING_RULES = {
    -- Steam and Proton games (steam_app_<id>; umu without a numeric GAMEID gives steam_app_default), and gamescope
    steam = hl.window_rule({
        name = "game-steam",
        match = { class = "^(steam_app_\\d+|steam_app_default|gamescope)$" },
        tag = "+game",
        content = "game",
    }),
    -- Windows games under Wine or Proton (Lutris, Heroic, Bottles...): an Xwayland window whose class is the .exe
    wine = hl.window_rule({
        name = "game-wine",
        match = { xwayland = true, class = "(?i)^.*\\.exe$" },
        tag = "+game",
        content = "game",
    }),
    -- Minecraft (Java): GLFW names the window class after the first title, "Minecraft 1.21.4" or "Minecraft* 1.20.1"
    -- (modded); with the WM_CLASS fix or on Wayland it is plain "minecraft". Not the launcher (minecraft-launcher)
    minecraft = hl.window_rule({
        name = "game-minecraft",
        match = { class = "(?i)^minecraft\\*?( [0-9].*)?$" },
        tag = "+game",
        content = "game",
    }),
    minecraft_title = hl.window_rule({
        name = "game-minecraft-title",
        match = { initial_title = "(?i)^minecraft\\*? [0-9].*$" },
        tag = "+game",
        content = "game",
    }),

    -- What a game gets: tearing allowed (immediate), drawn while you can't see it (render_unfocused, at
    -- misc.render_unfocused_fps), and no shortcut inhibiting, so Super+number and the shell's keys always reach
    -- Hyprland even when the game grabs the keyboard
    effects = hl.window_rule({
        name = "game-effects",
        match = { tag = "game" },
        immediate = true,
        render_unfocused = true,
        no_shortcuts_inhibit = true,
    }),
}
