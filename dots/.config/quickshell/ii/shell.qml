//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000
// caelestia4: no widget style from qtengine (Darkly): the shell draws no widgets, and Darkly watches the colour scheme
// file by its absolute path, which KConfig doesn't support ("Watching absolute paths is not supported")
// This one also picks the style of Qt Quick's controls, over QT_QUICK_CONTROLS_STYLE above: a text field without a
// background of its own gets Fusion's box, in the Qt theme's colours (tools/lint-caelestia.sh looks for those).
//@ pragma Env QT_STYLE_OVERRIDE=Fusion
// caelestia4: QML disk cache for the shell's own files (packaging/caelestia4-quickshell/qml-disk-cache.patch): loaded
// from a file mirror in the runtime dir, which Qt's disk cache takes, so a start no longer compiles every file again;
// Qt checks each cached file against its source's content. Pragmas must stay above the first import line.
//@ pragma DiskCache

// Remove two slashes below and adjust the value to change the UI scale
////@ pragma Env QT_SCALE_FACTOR=1

import "modules/common"
import "services"
import "panelFamilies"

import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Caelestia4.Native

ShellRoot {
    id: root

    // Stuff for every panel family
    ReloadPopup {}

    // caelestia4: Han characters (直, 骨) in the shapes of the shell's language, live. With a language that has none,
    // fontconfig chooses for them, from LANG
    Binding {
        target: FontFallback
        property: "language"
        value: Translation.languageCode
    }

    Component.onCompleted: {
        // caelestia4: no hot reload when the config files change. After a reload, icons looked up through the icon
        // theme (tray items, launcher app icons) render blank until a full restart (Qt icon engine state
        // doesn't survive Quickshell's in-process reload). Installs restart the unit instead (tools/install-main.sh,
        // Ctrl+Super+R: systemctl --user restart caelestia4-shell).
        Quickshell.watchFiles = false
        MaterialThemeLoader.reapplyTheme()
        Hyprsunset.load()
        ConflictKiller.load()
        Cliphist.refresh()
        Wallpapers.load()
        WorkspacePresets.load()
        WallpaperShuffle.load() // caelestia4: the wallpaper that changes by itself (background.wallpaperShuffle)
        ShellGuard.load() // caelestia4: marks this version as one that runs, and tells about a return to it
        CalendarEvents.load() // caelestia4: reminders, also with no calendar on the screen
        CrashWatch.load() // caelestia4: the crash hand-off's watch (ai.handoff.crashes)
    }


    // caelestia4: one panel set. end-4's ii family (the Ctrl+Super+P fallback) was removed 2026-10-12, Waffle 2026-10-11;
    // under uwsm systemd restarts the shell if it crashes.
    LazyLoader {
        active: Config.ready
        component: CaelestiaFamily {}
    }
}

