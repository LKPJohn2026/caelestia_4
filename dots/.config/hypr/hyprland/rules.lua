-- ######## Window rules ########
-- caelestia4: one rule per window kind, with all its effects (end-4 had one rule per effect)

-- The size of small dialogs and tool windows
local dialogSize = {"(monitor_w*0.45)", "(monitor_h*0.45)"}

-- Disable blur for every window (Xwayland context menus included)
hl.window_rule({match = {class = ".*" }, no_blur = true })

-- Floating
-- File pickers and save dialogs (Gale's "Select the mod file to import" too)
hl.window_rule({match = {title = "^(Open File|Select a File|Open Folder|Select the mod file to import|Save As|Library|File Upload)(.*)$" },
    float = true, center = true})
hl.window_rule({match = {title = "^(.*)(wants to save|wants to open)$" }, float = true, center = true})
hl.window_rule({match = {title = "^(Choose wallpaper)(.*)$" },
    float = true, center = true, size = {"(monitor_w*0.60)", "(monitor_h*0.65)"} })
hl.window_rule({match = {class = "^(blueberry\\.py)$" },                     float = true})
hl.window_rule({match = {class = "^(guifetch)$" },                           float = true}) -- FlafyDev/guifetch
hl.window_rule({match = {class = "^(pavucontrol|org\\.pulseaudio\\.pavucontrol|nm-connection-editor)$" },
    float = true, size = dialogSize, center = true})
hl.window_rule({match = {class = ".*plasmawindowed.*" },                     float = true})
hl.window_rule({match = {class = "kcm_.*" },                                  float = true})
hl.window_rule({match = {class = ".*bluedevilwizard" },                      float = true})
hl.window_rule({match = {title = ".*Welcome" },                              float = true})
hl.window_rule({match = {title = "^(illogical-impulse Settings)$" },         float = true})
-- Caelestia's Nexus control centre sizes itself from the screen height; float it centred like upstream
hl.window_rule({match = {class = "^(org.quickshell)$", title = "^(Nexus — .*)$" }, float = true, center = true})
hl.window_rule({match = {title = ".*Shell conflicts.*" },                    float = true})
hl.window_rule({match = {class = "org.freedesktop.impl.portal.desktop.kde" }, float = true})
-- caelestia4 (end-4 PR #3721): no size rule; it hit the picker's Rename / New Folder dialogs too, and the picker
-- restores its own size
hl.window_rule({match = {class = "^(Zotero)$" },                             float = true, size = dialogSize})

-- Move
-- stupid dolphin copy
hl.window_rule({match = {title = "^(Copying — Dolphin)$" }, move = {40, 80}})

-- Tiling
-- Ignore app maximize requests so restored window states do not override tiling.
hl.window_rule({match = {class = ".*" }, suppress_event = "maximize"})
hl.window_rule({match = {class = "^dev\\.warp\\.Warp$" }, tile = true})

-- Picture-in-Picture (caelestia4: size and corner come from resizer.lua, which also catches the title set late)
hl.window_rule({match = {title = "^([Pp]icture[-\\s]?[Ii]n[-\\s]?[Pp]icture)$" }, float = true, keep_aspect_ratio = true, pin = true})

-- Screen sharing
hl.window_rule({match = {title = ".*is sharing (a window|your screen).*" },
    float = true, pin = true, move = {"(monitor_w*.5-window_w*.5)", "(monitor_h-window_h-12)"} })

-- --- Tearing ---
hl.window_rule({match = {title = ".*\\.exe" }, immediate = true})
hl.window_rule({match = {title = ".*minecraft.*" }, immediate = true})
hl.window_rule({match = {class = "^(steam_app).*" }, immediate = true})

-- No shadow for tiled windows
hl.window_rule({match = {float = false }, no_shadow = true})

-- ######## Workspace rules ########
hl.workspace_rule({ workspace = "special:special", gaps_out = 30 })

-- ######## Layer rules ########
hl.layer_rule({ match = { namespace = ".*" }, xray = true})
hl.layer_rule({ match = { namespace = "walker" }, no_anim = true})
hl.layer_rule({ match = { namespace = "selection" }, no_anim = true})
hl.layer_rule({ match = { namespace = "overview" }, no_anim = true})
hl.layer_rule({ match = { namespace = "anyrun" }, no_anim = true})
hl.layer_rule({ match = { namespace = "indicator.*" }, no_anim = true})
hl.layer_rule({ match = { namespace = "osk" }, no_anim = true})
hl.layer_rule({ match = { namespace = "hyprpicker" }, no_anim = true})

hl.layer_rule({ match = { namespace = "noanim" }, no_anim = true})
hl.layer_rule({ match = { namespace = "gtk-layer-shell" }, blur = true, ignore_alpha = 0})
hl.layer_rule({ match = { namespace = "launcher" }, blur = true, ignore_alpha = 0.5})
hl.layer_rule({ match = { namespace = "notifications" }, blur = true, ignore_alpha = 0.69})
hl.layer_rule({ match = { namespace = "logout_dialog" }, blur = true}) -- wlogout

-- ags
hl.layer_rule({ match = { namespace = "sideleft.*" }, animation = "slide left"})
hl.layer_rule({ match = { namespace = "sideright.*" }, animation = "slide right"})
hl.layer_rule({ match = { namespace = "session[0-9]*" }, blur = true})
hl.layer_rule({ match = { namespace = "bar[0-9]*" }, blur = true, ignore_alpha = 0.6})
hl.layer_rule({ match = { namespace = "barcorner.*" }, blur = true, ignore_alpha = 0.6})
hl.layer_rule({ match = { namespace = "dock[0-9]*" }, blur = true, ignore_alpha = 0.6})
hl.layer_rule({ match = { namespace = "indicator.*" }, blur = true, ignore_alpha = 0.6})
hl.layer_rule({ match = { namespace = "overview[0-9]*" }, blur = true, ignore_alpha = 0.6})
hl.layer_rule({ match = { namespace = "cheatsheet[0-9]*" }, blur = true, ignore_alpha = 0.6})
hl.layer_rule({ match = { namespace = "sideright[0-9]*" }, blur = true, ignore_alpha = 0.6})
hl.layer_rule({ match = { namespace = "sideleft[0-9]*" }, blur = true, ignore_alpha = 0.6})
hl.layer_rule({ match = { namespace = "osk[0-9]*" }, blur = true, ignore_alpha = 0.6})

-- Quickshell
-- Quickshell: illogical-impulse
hl.layer_rule({ match = { namespace = "quickshell:.*" }, blur_popups = true, blur = true, ignore_alpha = 0.79})
hl.layer_rule({ match = { namespace = "quickshell:background" }, blur = false})
hl.layer_rule({ match = { namespace = "quickshell:bar" }, animation = "slide"})
hl.layer_rule({ match = { namespace = "quickshell:actionCenter" }, no_anim = true})
hl.layer_rule({ match = { namespace = "quickshell:cheatsheet" }, animation = "slide bottom"})
hl.layer_rule({ match = { namespace = "quickshell:dock" }, animation = "slide bottom"})
hl.layer_rule({ match = { namespace = "quickshell:screenCorners" }, animation = "popin 120%"})
hl.layer_rule({ match = { namespace = "quickshell:lockWindowPusher" }, no_anim = true})
hl.layer_rule({ match = { namespace = "quickshell:notificationPopup" }, animation = "fade"})
hl.layer_rule({ match = { namespace = "quickshell:overlay" }, no_anim = true, ignore_alpha = 1})
hl.layer_rule({ match = { namespace = "quickshell:overview" }, no_anim = true})
hl.layer_rule({ match = { namespace = "quickshell:osk" }, animation = "slide bottom", order = -1})
hl.layer_rule({ match = { namespace = "quickshell:polkit" }, no_anim = true})
hl.layer_rule({ match = { namespace = "quickshell:popup" }, xray = false, ignore_alpha = 1}) -- No weird colour for bar tooltips (xray off should do; ignore_alpha is needed too)
hl.layer_rule({ match = { namespace = "quickshell:mediaControls" }, ignore_alpha = 1}) -- Same as above
hl.layer_rule({ match = { namespace = "quickshell:reloadPopup" }, animation = "slide"})
hl.layer_rule({ match = { namespace = "quickshell:regionSelector" }, no_anim = true})
hl.layer_rule({ match = { namespace = "quickshell:screenshot" }, no_anim = true})
hl.layer_rule({ match = { namespace = "quickshell:session" }, blur = true, no_anim = true, ignore_alpha = 0})
hl.layer_rule({ match = { namespace = "quickshell:sidebarRight" }, animation = "slide right"})
hl.layer_rule({ match = { namespace = "quickshell:sidebarLeft" }, animation = "slide left"})
hl.layer_rule({ match = { namespace = "quickshell:verticalBar" }, animation = "slide"})
-- Quickshell: waffles
hl.layer_rule({ match = { namespace = "quickshell:wallpaperSelector" }, animation = "slide top"})
hl.layer_rule({ match = { namespace = "quickshell:wNotificationCenter" }, no_anim = true})
hl.layer_rule({ match = { namespace = "quickshell:wOnScreenDisplay" }, no_anim = true})
hl.layer_rule({ match = { namespace = "quickshell:wStartMenu" }, no_anim = true})
hl.layer_rule({ match = { namespace = "quickshell:wTaskView" }, ignore_alpha = 0, no_anim = true})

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
