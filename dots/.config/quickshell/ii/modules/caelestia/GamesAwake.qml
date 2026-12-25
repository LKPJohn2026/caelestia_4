import QtQuick
import Quickshell
import qs.modules.caelestia.adapters
import qs.modules.common as E4C // caelestia4: keep

// caelestia4: Nexus > Power & idle > Stay awake during fullscreen games (caelestia.games.keepAwake, off by default). The
// work is done by Hyprland's own rule game-keep-awake (hypr/hyprland/gaming.lua): while a window with the "game" tag is
// fullscreen on a workspace that is shown, the timers of hypridle don't run. This only switches that rule, so nothing
// here watches windows. Not with Hyprlock: it leaves the workspaces as they are, so the game would still count behind the
// lock and the screens would stay on.
Scope {
    id: root

    readonly property bool wanted: E4C.Config.ready && E4C.Config.options.caelestia.games.keepAwake && !E4C.Config.options.lock.useHyprlock

    function apply(): void {
        if (Hypr.usingLua)
            Hypr.extras.message(`eval if GAMING and GAMING.set_keep_awake then GAMING.set_keep_awake(${root.wanted ? "true" : "false"}) end`);
    }

    onWantedChanged: apply()
    Component.onCompleted: {
        if (wanted)
            apply();
    }

    Connections {
        // Quickshell may only know a moment after the start that the config is Lua
        function onUsingLuaChanged(): void {
            if (root.wanted)
                root.apply();
        }

        // A reload (game mode's off switch does one too) makes the rule again, switched off
        function onConfigReloaded(): void {
            if (root.wanted)
                root.apply();
        }

        target: Hypr
    }
}
