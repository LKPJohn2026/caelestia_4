pragma Singleton

import ".."
import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Services
import qs.modules.caelestia.adapters
import qs.modules.caelestia.utils
import qs.modules.caelestia.nexus

Searcher {
    id: root

    function transformSearch(search: string): string {
        return search.slice(GlobalConfig.launcher.actionPrefix.length);
    }

    // caelestia4: plus "Search settings", which types ">settings " (see NexusSettings), and "Restart sound". Here, not in
    // the plugin's default list, so that they are there for whoever has a list of their own too
    list: [...variants.instances, searchSettings, restartSound]
    key: "searchText" // caelestia4
    useFuzzy: GlobalConfig.launcher.useFuzzy.actions

    Variants {
        id: variants

        model: {
            const enableDangerous = GlobalConfig.launcher.enableDangerousActions;
            return GlobalConfig.launcher.actions.values.filter(a => a.enabled && (enableDangerous || !a.dangerous));
        }

        Action {}
    }

    readonly property Action searchSettings: Action {
        modelData: ({
                name: Tr.markCtx("Search settings", "launcher action"),
                description: Tr.mark("Find a setting and open it"),
                icon: "manage_search",
                command: ["autocomplete", "settings"]
            })
    }

    readonly property Action restartSound: Action {
        modelData: ({
                name: Tr.mark("Restart sound"),
                description: Tr.mark("Restart PipeWire when there is no sound"),
                icon: "restart_alt",
                command: ["caelestia", "shell", "restartSound"]
            })
    }

    component Action: QtObject {
        required property var modelData
        readonly property string name: modelData.name ? Tr.trMarked(modelData.name) : Tr.trCtx("Unnamed", "launcher action with no name")
        // caelestia4: a default action is also found by its English name, whatever the language (">shutdown" needs no
        // input method). A marked name ends with its English text (util/i18n.hpp); the owner's own names are not marked
        readonly property string englishName: String(modelData.name ?? "").split(/[\x01-\x04]/).pop()
        readonly property string searchText: englishName && englishName !== name ? `${name} ${englishName}` : name
        readonly property string desc: modelData.description ? Tr.trMarked(modelData.description) : Tr.trCtx("No description", "launcher action with no description")
        readonly property string icon: modelData.icon ?? "help_outline"
        readonly property list<string> command: modelData.command ?? []
        readonly property bool enabled: modelData.enabled ?? true
        readonly property bool dangerous: modelData.dangerous ?? false

        function onClicked(list: AppList): void {
            if (command.length === 0)
                return;

            if (command[0] === "autocomplete" && command.length > 1) {
                list.search.text = `${GlobalConfig.launcher.actionPrefix}${command[1]} `;
            } else if (command[0] === "setMode" && command.length > 1) {
                list.screenState.launcher = false;
                Colours.setMode(command[1]);
            } else if (command[0] === "caelestia") {
                // caelestia4: caelestia-cli isn't installed; redirect its actions to end-4
                list.screenState.launcher = false;
                if (command[1] === "wallpaper" && command.includes("-r"))
                    Wallpapers.setRandom(); // random wallpaper from the list -> end-4 switchwall + colours
                else if (command[1] === "shell" && command[2] === "nexus")
                    WindowFactory.create(); // Nexus control centre
                else if (command[1] === "shell" && command[2] === "restartSound")
                    SoundRestart.restart();
                else
                    console.warn("[caelestia4] launcher action needs caelestia-cli, not available:", command.join(" "));
            } else {
                list.screenState.launcher = false;
                // caelestia4: through SessionCommands (Shutdown and Reboot update first when that option is on)
                SessionCommands.exec(command);
            }
        }
    }
}
