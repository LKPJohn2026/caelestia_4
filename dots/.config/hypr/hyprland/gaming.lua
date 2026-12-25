-- caelestia4: games. Every game window gets the "game" tag (a dynamic tag: `hyprctl clients` shows it as game*), and
-- one rule on that tag gives games what they need. Settings for games live here too.
-- Yours go in ~/.config/hypr/custom/gaming.lua, which loads after this file: add a game with one tag rule
--   hl.window_rule({ match = { class = "^(MyGame)$" }, tag = "+game", content = "game" })
-- or turn a rule below off through its handle: GAMING_RULES.wine:set_enabled(false), or an effect with
-- GAMING.effects.immediate = false. Nexus's settings
-- (hyprland/shellOverrides) load after both, so a setting changed in Nexus wins over this file and yours.

-- Options. custom/gaming.lua can change them: the hook reads them each time an event fires, and `effects` is read
-- after custom/gaming.lua has loaded
GAMING = {
    warp_pointer = true, -- put the pointer back into a game when it becomes the active window (the hook below)
    warp_delay = 60,     -- ms to wait after the switch before that
    steam_native = true, -- a window of any program Steam started is a game too (native Linux games; tagSteamGame below)
    -- What isn't a game although Steam started it: Lua patterns for the window class. These never get the tag from
    -- steam_native
    not_games = {
        -- programs Steam sells
        "^[Bb]lender", "^krita", "^org%.kde%.krita", "^[Gg]odot", "^obs$", "^com%.obsproject",
        -- browsers, chat and music: a game's link opens the browser below the game's own process when none runs yet, and
        -- people add these to Steam themselves
        "^firefox", "^org%.mozilla%.", "^[Ll]ibre[Ww]olf", "^io%.gitlab%.librewolf", "^zen$", "^zen%-", "^app%.zen_browser",
        "^[Cc]hromium$", "^chromium%-browser", "^org%.chromium%.", "^google%-chrome", "^com%.google%.[Cc]hrome",
        "^brave%-", "^com%.brave%.", "^vivaldi%-", "^com%.vivaldi%.", "^microsoft%-edge", "^com%.microsoft%.[Ee]dge", "^[Oo]pera$",
        "^discord", "^com%.discordapp%.", "^vesktop$", "^dev%.vencord%.", "^[Ss]lack$", "^[Ss]ignal$", "^org%.telegram%.",
        "^[Ss]potify$",
    },
    -- What every game gets (the rule on the tag below); set one to false to turn it off:
    effects = {
        immediate = true,            -- tearing allowed (lowest input lag)
        render_unfocused = true,     -- drawn while you can't see it, at misc.render_unfocused_fps
        no_shortcuts_inhibit = true, -- Super+number and the shell's keys reach Hyprland even when the game grabs the keyboard
        -- Set to true: no lock, screen off or sleep by itself while a game is fullscreen. Nexus > Power & idle > Stay
        -- awake during fullscreen games does the same; with true here it is on whatever that switch says
        idle_inhibit = false,
    },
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
}

-- What a game gets, from one rule on the tag (GAMING_RULES.effects). hyprland.lua adds it after custom/gaming.lua:
-- Hyprland applies window rules in order, so a rule that adds the tag only counts for the rules after it, and a game
-- you add in custom/ would get the tag but none of this.
local function addEffects()
    local e = GAMING.effects or {}
    GAMING_RULES.effects = hl.window_rule({
        name = "game-effects",
        match = { tag = "game" },
        immediate = e.immediate ~= false,
        render_unfocused = e.render_unfocused ~= false,
        no_shortcuts_inhibit = e.no_shortcuts_inhibit ~= false,
    })
    -- A rule of its own, so that it can be switched while everything runs. "fullscreen": only while the game is really
    -- fullscreen (not maximised) on a workspace that is shown, so not behind the shell's own lock, which moves every
    -- screen to an empty workspace.
    GAMING_RULES.keep_awake = hl.window_rule({
        name = "game-keep-awake",
        match = { tag = "game" },
        idle_inhibit = "fullscreen",
    })
    GAMING.set_keep_awake(false)
end

-- For the shell's switch (modules/caelestia/GamesAwake.qml, through `eval`). Hyprland looks at the rule again when a
-- window gets the focus or changes to fullscreen, which going back to the game always does.
function GAMING.set_keep_awake(on)
    local rule = GAMING_RULES.keep_awake
    if rule then rule:set_enabled(on == true or (GAMING.effects or {}).idle_inhibit == true) end
end

-- The pointer comes back to a game without a click (hyprwm/Hyprland#5992). After a switch by keyboard (Super+number,
-- Alt+Tab, the overview) a Proton or Xwayland game that had grabbed the mouse doesn't get it back until you click in
-- it: Hyprland gives it the keyboard but doesn't send pointer focus again while the pointer hasn't moved. So a moment
-- after a game becomes the active window, move the cursor: to the same point when it's already inside the window (no
-- visible jump, so hovering into a game never yanks the cursor), else to the window's centre. Hyprland's cursor move
-- warps and then simulates a mouse movement (Actions::moveCursor), which sends pointer focus to the game again.
-- Never for other windows, and not while the screen is locked. GAMING.warp_pointer = false turns it off.

-- Whether window `w` has tag `tag` (Hyprland gives the tags as a table or a string; a dynamic tag ends in *)
local function hasTag(w, tag)
    local tags = w and w.tags
    if type(tags) == "string" then
        for t in tags:gmatch("[^%s,]+") do
            if t == tag or t == tag .. "*" then return true end
        end
    elseif type(tags) == "table" then
        for _, t in pairs(tags) do
            if t == tag or t == tag .. "*" then return true end
        end
    end
    return false
end

-- Native Linux games from Steam. Each has a window class of its own, so no rule above can know them; what they share is
-- who started them: Steam runs every game as "reaper SteamLaunch AppId=<id> -- ...", and reaper adopts the processes a
-- game leaves behind, so the game's window always belongs to a process below it. A window that opens is looked up in
-- /proc, from its process upwards. No command is started, and nothing is remembered, because process ids are reused.
-- The tag added here is as good as a rule's for everything keyed on it (game-effects, the pointer hook, the shell's
-- "Mute games while in the background"). Only content = "game" can't be added to a window that is already open (a static
-- effect), so the screen isn't told that such a window is a game: misc.vrr = 3 passes it by, the default 2 doesn't.

-- The name and the parent of process `pid`, or nil. In "pid (name) state parent ..." the name can hold spaces and
-- brackets itself, so it ends at the last bracket
local function process(pid)
    local f = io.open("/proc/" .. pid .. "/stat", "rb")
    if not f then return nil end
    local stat = f:read("*a") or ""
    f:close()
    local name, parent = stat:match("^%d+ %((.*)%) %S+ (%d+)")
    return name, tonumber(parent)
end

local function fromSteam(pid)
    for _ = 1, 32 do -- far more than a game has above it; it only ends a loop that shouldn't be there
        if not pid or pid <= 1 then return false end
        local name, parent = process(pid)
        if not name or parent == pid then return false end
        if name == "reaper" then
            local f = io.open("/proc/" .. pid .. "/cmdline", "rb")
            local args = f and f:read("*a") or ""
            if f then f:close() end
            if ("\0" .. args):find("\0SteamLaunch\0", 1, true) then return true end
        end
        pid = parent
    end
    return false
end

local function notGame(class)
    if type(class) ~= "string" then return false end
    for _, pattern in ipairs(GAMING.not_games or {}) do
        if class:find(pattern) then return true end
    end
    return false
end

local function tagSteamGame(w)
    if not (GAMING.steam_native and w) or hasTag(w, "game") then return end
    local pid = w.pid
    if type(pid) ~= "number" or pid <= 1 or notGame(w.class) or notGame(w.initial_class) then return end
    if fromSteam(math.floor(pid)) then hl.dispatch(hl.dsp.window.tag({ tag = "+game", window = w })) end
end

-- pcall: this runs in the compositor for every window, and a process that ends meanwhile, or a wrong pattern in
-- custom/gaming.lua, must not put an error on the screen each time
hl.on("window.open", function(w) pcall(tagSteamGame, w) end)
-- The windows that are open already when this file loads (a config reload, or the update that brought it)
hl.timer(function()
    for _, w in ipairs(hl.get_windows() or {}) do pcall(tagSteamGame, w) end
end, { timeout = 1, type = "oneshot" })

-- x, y of a Hyprland vector ({x =, y =} or {x, y}), or nil
local function xy(v)
    if type(v) ~= "table" then return nil end
    local x, y = v.x or v[1], v.y or v[2]
    if type(x) ~= "number" or type(y) ~= "number" then return nil end
    return x, y
end

-- The same two locks the shell knows of: its own lock moves every screen to an empty parking workspace
-- (2147483647 - its workspace, quickshell/ii/modules/ii/lock/Lock.qml), and Hyprlock runs as this user's process
-- (the check AcpClient.qml makes). Only asked right before a move, so pgrep runs at most once per switch to a game.
-- pgrep's output, not its exit status: inside Hyprland os.execute never gets the status (it always returns nil,
-- "No child processes"), so a status check would never see hyprlock
local function screenLocked()
    local ws = hl.get_active_workspace()
    if ws and type(ws.id) == "number" and ws.id > 2147483647 - 100000 then return true end
    local p = io.popen('pgrep -u "$(id -u)" -x hyprlock 2>/dev/null')
    if not p then return false end
    local out = p:read("a") or ""
    p:close()
    return out:find("%d") ~= nil
end

local function regrab()
    if not GAMING.warp_pointer then return end
    local w = hl.get_active_window()
    if not (w and w.mapped and w.visible and not w.hidden and hasTag(w, "game")) then return end
    local wx, wy = xy(w.at)
    local ww, wh = xy(w.size)
    if not (wx and ww and ww > 0 and wh > 0) then return end
    if screenLocked() then return end
    local cx, cy = xy(hl.get_cursor_pos())
    local inside = cx and cx >= wx and cx < wx + ww and cy >= wy and cy < wy + wh
    local x = math.floor(inside and cx or wx + ww / 2)
    local y = math.floor(inside and cy or wy + wh / 2)
    hl.dispatch(hl.dsp.cursor.move({ x = x, y = y }))
end

-- One check per burst of events: a new event makes the waiting one do nothing
local pending = 0
local function later()
    pending = pending + 1
    local mine = pending
    hl.timer(function()
        if mine == pending then regrab() end
    end, { timeout = math.max(1, math.floor(tonumber(GAMING.warp_delay) or 60)), type = "oneshot" })
end

hl.on("workspace.active", function() if GAMING.warp_pointer then later() end end)
hl.on("window.active", function(w) if GAMING.warp_pointer and hasTag(w, "game") then later() end end)

return { addEffects = addEffects }
