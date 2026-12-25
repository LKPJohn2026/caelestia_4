-- ######## Window rules ########
-- caelestia4: one rule per window kind, with all its effects (end-4 had one rule per effect)

-- The size of small dialogs and tool windows
local dialogSize = {"(monitor_w*0.45)", "(monitor_h*0.45)"}
-- caelestia4: the shell's own window titles, each as a pattern of its translations (title_patterns in lib/init.lua)
local titles = title_patterns({ "Choose wallpaper", "Select files to send", "Send via Bluetooth", "Shell conflicts killer" })

-- Disable blur for every window (Xwayland context menus included)
hl.window_rule({match = {class = ".*" }, no_blur = true })

-- Floating
-- caelestia4: the portal's file pickers (Wormhole, GTK's as the fallback) by their class: their titles come from the
-- app that asks, in any language
hl.window_rule({match = {class = "^(wormhole|xdg-desktop-portal-gtk)$" }, float = true, center = true})
-- File pickers and save dialogs (Gale's "Select the mod file to import" too)
hl.window_rule({match = {title = "^(Open File|Select a File|Open Folder|Select the mod file to import|Save As|Library|File Upload)(.*)$" },
    float = true, center = true})
hl.window_rule({match = {title = "^(.*)(wants to save|wants to open)$" }, float = true, center = true})
hl.window_rule({match = {title = "^" .. titles["Choose wallpaper"] .. "( .*)?$" },
    float = true, center = true, size = {"(monitor_w*0.60)", "(monitor_h*0.65)"} })
hl.window_rule({match = {class = "^(blueberry\\.py)$" },                     float = true})
hl.window_rule({match = {class = "^(guifetch)$" },                           float = true}) -- FlafyDev/guifetch
hl.window_rule({match = {class = "^(pavucontrol|org\\.pulseaudio\\.pavucontrol|nm-connection-editor)$" },
    float = true, size = dialogSize, center = true})
hl.window_rule({match = {class = "kcm_.*" },                                  float = true}) -- KDE settings modules (KDE Connect's)
-- Caelestia's Nexus control centre sizes itself from the screen height; float it centred like upstream
hl.window_rule({match = {class = "^(org.quickshell)$", title = "^(Nexus — .*)$" }, float = true, center = true})
hl.window_rule({match = {class = "^(org\\.quickshell)$", title = "^" .. titles["Send via Bluetooth"] .. "$" }, float = true, center = true})
hl.window_rule({match = {title = "^" .. titles["Select files to send"] .. "( .*)?$" }, float = true, size = dialogSize, center = true})
hl.window_rule({match = {title = "^" .. titles["Shell conflicts killer"] .. "$" }, float = true})
hl.window_rule({match = {class = "^(Zotero)$" },                             float = true, size = dialogSize})

-- Tiling
-- Ignore app maximize requests so restored window states do not override tiling.
hl.window_rule({match = {class = ".*" }, suppress_event = "maximize"})
hl.window_rule({match = {class = "^dev\\.warp\\.Warp$" }, tile = true})

-- Picture-in-Picture (caelestia4: size and corner come from resizer.lua, which also catches the title set late)
hl.window_rule({match = {title = "^([Pp]icture[-\\s]?[Ii]n[-\\s]?[Pp]icture)$" }, float = true, keep_aspect_ratio = true, pin = true})

-- Screen sharing
hl.window_rule({match = {title = ".*is sharing (a window|your screen).*" },
    float = true, pin = true, move = {"(monitor_w*.5-window_w*.5)", "(monitor_h-window_h-12)"} })

-- No shadow for tiled windows
hl.window_rule({match = {float = false }, no_shadow = true})

-- ######## Workspace rules ########
hl.workspace_rule({ workspace = "special:special", gaps_out = 30 })

-- ######## Layer rules ########
hl.layer_rule({ match = { namespace = ".*" }, xray = true})
hl.layer_rule({ match = { namespace = "selection" }, no_anim = true}) -- slurp (region screenshots)
hl.layer_rule({ match = { namespace = "hyprpicker" }, no_anim = true})

hl.layer_rule({ match = { namespace = "noanim" }, no_anim = true})
hl.layer_rule({ match = { namespace = "gtk-layer-shell" }, blur = true, ignore_alpha = 0})
hl.layer_rule({ match = { namespace = "launcher" }, blur = true, ignore_alpha = 0.5})
hl.layer_rule({ match = { namespace = "notifications" }, blur = true, ignore_alpha = 0.69})
hl.layer_rule({ match = { namespace = "logout_dialog" }, blur = true}) -- wlogout

-- Quickshell (caelestia4: only the layers this shell still has; Caelestia's own are caelestia-*)
hl.layer_rule({ match = { namespace = "quickshell:.*" }, blur_popups = true, blur = true, ignore_alpha = 0.79})
hl.layer_rule({ match = { namespace = "quickshell:cheatsheet" }, animation = "slide bottom"})
hl.layer_rule({ match = { namespace = "quickshell:overlay" }, no_anim = true, ignore_alpha = 1})
hl.layer_rule({ match = { namespace = "quickshell:popup" }, xray = false, ignore_alpha = 1}) -- No weird colour for bar tooltips (xray off should do; ignore_alpha is needed too)
hl.layer_rule({ match = { namespace = "quickshell:reloadPopup" }, animation = "slide"})
hl.layer_rule({ match = { namespace = "quickshell:regionSelector" }, no_anim = true})
-- Pinned pictures (modules/caelestia/shot): one appears exactly where it was selected, so nothing may move or fade
hl.layer_rule({ match = { namespace = "caelestia-pins" }, no_anim = true})
-- A preset's end-4 bar (modules/end4pc/bar, or modules/end4pc/verticalBar for a vertical preset) slides in from its
-- edge ("slide" with no direction takes the layer's nearest edge: top or bottom, left or right)
hl.layer_rule({ match = { namespace = "quickshell:bar" }, animation = "slide"})
hl.layer_rule({ match = { namespace = "quickshell:verticalBar" }, animation = "slide"})
-- Its island grown into a panel (modules/end4pc/bar/IslandPanel.qml) starts and ends as the pill's exact picture and
-- moves by itself: a fade of the layer on top would show the bar without its pill for a moment
hl.layer_rule({ match = { namespace = "quickshell:islandPanel" }, no_anim = true})
-- Its screen frame (modules/end4pc/frame) is drawn in Caelestia's per-edge exclusion windows (caelestia-border-exclusion,
-- 1 px and transparent while the Caelestia bar is up), as strips that appear in place. They get the quickshell:.* blur
-- the fork's frame windows had, as in upstream end-4: a frame colour with alpha then looks like the fork's
hl.layer_rule({ match = { namespace = "caelestia-border-exclusion" }, no_anim = true, blur = true, ignore_alpha = 0.79})
-- The preset's end-4 dock (modules/end4pc/dock) slides in from its own edge: "slide" with no direction takes the
-- layer's nearest edge, so one rule covers a bottom, left or right dock (end4pc.dock.position)
hl.layer_rule({ match = { namespace = "quickshell:dock" }, animation = "slide"})

-- Launchers need to be FAST
hl.layer_rule({ match = { namespace = "gtk4-layer-shell" }, no_anim = true})


-- caelestia4: Caelestia's special workspaces (toggles in specialws.lua). These apps open on their special workspace
-- however they're started; the toggle keys show / hide it (Ctrl+Shift+Esc, Ctrl+Super+M, Super+Alt+D, Super+R).
hl.window_rule({match = {class = "^(btop)$" },                                                           workspace = "special:sysmon"})
hl.window_rule({match = {class = "^(feishin|Supersonic|Plexamp|Spotify|Cider|com.github.th-ch.youtube-music|com-maxrave-simpmusic-MainKt)$" }, workspace = "special:music"})
hl.window_rule({match = {initial_title = "^(Spotify|Spotify Free)$" },                                   workspace = "special:music"})
-- silent: chat clients start at login (caelestia4-vesktop.service) and run there without popping up; the toggle
-- shows the workspace before it starts one, so opening it by hand still shows it
hl.window_rule({match = {class = "^(discord|equibop|vesktop|whatsapp)$" },                               workspace = "special:communication silent"})
hl.window_rule({match = {class = "^(todoist)$" },                                                        workspace = "special:todo"})
