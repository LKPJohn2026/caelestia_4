import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import qs.services as E4 // caelestia4: keep (the language of the scripts' texts)
import qs.modules.common as E4C // caelestia4: keep (end-4 keys that follow Caelestia's, see end4Wanted)
import qs.modules.caelestia.adapters
import qs.modules.caelestia.utils

Scope {
    id: root

    // caelestia4: settings that exist as a Caelestia key (shell.json) and an end-4 key (config.json) are shown once in
    // Nexus, as the Caelestia key (decision D2). Here the end-4 key follows it, one way: on start, when the Caelestia
    // value changes, and when config.json is (re)loaded with another value. Keys are end-4 option paths; a value of
    // undefined means "leave it alone". Reads the global layer (GlobalConfig), not a screen's Config.
    // Clock format: Auto follows the locale; end-4's clocks use time.format (desktop cookie / digital clock, DateTime)
    readonly property var end4Wanted: ({
            // One language for the whole shell. This one can also be taken over from config.json, see adoptLanguage
            // (a name by hand that is no language gives the system's, for the scripts that read this copy too)
            "language.ui": root.isLanguage(GlobalConfig.general.language) ? GlobalConfig.general.language : "auto",
            "time.format": Units.twelveHourClock ? "h:mm AP" : "hh:mm",
            // AI chat, settings app, overlay
            "appearance.transparency.enable": GlobalConfig.appearance.transparency.enabled,
            // end-4 widgets' fixed-width text; an empty family would break their fonts, so keep the last good one
            "appearance.fonts.monospace": GlobalConfig.appearance.font.mono.family.trim() || undefined,
            // end-4's weather service (desktop weather, daily clock, user card); empty = automatic location
            "bar.weather.city": GlobalConfig.services.weatherLocation.trim(),
            // end-4 has only metric or US units: Fahrenheit (also Auto in a US/UK locale) -> US, °C and K -> metric
            "bar.weather.useUSCS": Units.resolveTempUnit(GlobalConfig.services.weatherUnits) === TemperatureUnit.Fahrenheit,
            // end-4's MprisController picks the player for the whole shell (Players.active is its choice): the Default
            // player, matched there by a part of its name
            "bar.media.preferredPlayer": root.playerName(GlobalConfig.services.defaultPlayer)
        })

    // caelestia4: the Default player names a player as Caelestia shows it, which may be an alias (services.playerAliases,
    // {from: identity, to: shown name}); MprisController matches the player's own identity, so an alias goes back to it
    function playerName(shown: string): string {
        const aliases = GlobalConfig.services.playerAliases.values;
        const n = aliases?.length ?? 0;
        for (let i = 0; i < n; i++) {
            if (aliases[i]?.to === shown)
                return String(aliases[i].from ?? "").trim();
        }
        return (shown ?? "").trim();
    }

    // caelestia4: the end-4 values now, so a reload of config.json with other values syncs again
    readonly property var end4Current: E4C.Config.ready ? Object.keys(end4Wanted).map(k => end4Value(k)) : []

    function end4Value(path: string): var {
        let node = E4C.Config.options;
        for (const part of path.split("."))
            node = node?.[part];
        return node;
    }

    // caelestia4: whether Qt knows a language of this name (an empty name would be the system's)
    function isLanguage(name: string): bool {
        return name.trim() !== "" && Qt.locale(name).name !== "C";
    }

    // caelestia4: the language goes both ways. language.ui was a setting of its own, scripts/ai/gemini-translate.sh writes
    // it, and an edit of either file by hand should count. language.synced holds what both last agreed on, so whichever
    // differs from it is the one that was changed; with both changed, Caelestia's wins. On the first start with one
    // language setting it is "auto": a language picked for the end-4 parts alone, and none for the panels, becomes the shell's.
    // True when general.language was changed here, which brings syncEnd4 back
    function adoptLanguage(): bool {
        const language = E4C.Config.options.language;
        const wanted = end4Wanted["language.ui"];
        const found = language.ui.trim() || "auto";
        if (found !== wanted && wanted === language.synced && (found === "auto" || isLanguage(found))) {
            language.synced = found;
            GlobalConfig.general.language = found === "auto" ? "" : found;
            return true;
        }
        if (language.synced !== wanted)
            language.synced = wanted;
        return false;
    }

    function syncEnd4(): void {
        // caelestia4: before config.json is loaded the options are end-4's defaults; a write then would be lost
        if (!E4C.Config.ready)
            return;
        if (adoptLanguage())
            return;
        for (const [path, want] of Object.entries(end4Wanted)) {
            if (want === undefined || end4Value(path) === want)
                continue;
            const parts = path.split(".");
            const leaf = parts.pop();
            let node = E4C.Config.options;
            for (const part of parts)
                node = node?.[part];
            // Plain assignment: setNestedValue would turn a string like "10001" into a number
            if (node)
                node[leaf] = want;
        }
    }

    // caelestia4: the label of "Set as wallpaper" in Atlas' menu follows the language (it writes only when it differs)
    Connections {
        function onLanguageCodeChanged(): void {
            if (E4C.Config.ready)
                Quickshell.execDetached([Quickshell.shellPath("scripts/caelestia4/atlas-actions.sh"), E4.Translation.languageCode]);
        }

        target: E4.Translation
    }

    onEnd4WantedChanged: Qt.callLater(syncEnd4)
    onEnd4CurrentChanged: Qt.callLater(syncEnd4)

    Component.onCompleted: {
        // caelestia4: caelestia-cli normally creates these; without them the plugin's app DB (apps.sqlite) can't open
        Quickshell.execDetached(["mkdir", "-p", Paths.state, Paths.cache, Paths.notifimagecache]);
        // Force certain singletons to load on shell init instead of lazily

        IdleInhibitor;
        GameMode;
        WindowAnimations; // caelestia4: sends a new animation style to Hyprland
        Notifs;
        Players;
        Brightness;
        SessionCommands; // caelestia4: keeps the shutdown service's copy of updates.updateBeforePowerOff in step
        Weather.reload();
        syncEnd4();

        if (GlobalConfig.utilities.vpn.enabled)
            VPN;
    }
}
