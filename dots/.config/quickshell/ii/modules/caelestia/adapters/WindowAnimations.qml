pragma Singleton

import Quickshell
import qs.modules.common as E4C // caelestia4: keep (caelestia.windowAnimations.style)
import qs.modules.caelestia.adapters

// caelestia4: a new window animation style (Nexus > Hyprland > Windows & effects) goes to Hyprland at once. The styles are
// in hypr/hyprland/animations.lua, which reads the saved one itself whenever Hyprland loads its config. No reload here:
// one right after the change could still find the old config.json, and it would end what game mode has set
Singleton {
    id: root

    readonly property string style: E4C.Config.ready ? E4C.Config.options.caelestia.windowAnimations.style : ""
    // What Hyprland has: at start the saved style, which it read from the file
    property string sent

    onStyleChanged: {
        if (style === "" || style === sent)
            return;
        // Any text is safe: luaString quotes it, and a name animations.lua doesn't know gives the standard look
        if (sent !== "")
            Hypr.extras.message(`eval require("hyprland.animations").apply(${Hypr.luaString(style)})`);
        sent = style;
    }
}
