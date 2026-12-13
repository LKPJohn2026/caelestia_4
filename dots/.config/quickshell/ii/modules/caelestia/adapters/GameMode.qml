pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.adapters

Singleton {
    id: root

    property alias enabled: props.enabled

    function isOff(value: var): bool {
        return value === 0 || value === false;
    }

    // caelestia4: the options come from utilities.gameMode.options (upstream b9a15ba9); the plugin's default is the
    // list this file used to apply. The state at start-up is still read from animations:enabled, so with a list
    // that leaves animations on, game mode reads as off after a shell restart
    function setDynamicConfs(): void {
        Hypr.extras.applyOptions(GlobalConfig.utilities.gameMode.options);
    }

    onEnabledChanged: {
        if (enabled) {
            setDynamicConfs();
            if (GlobalConfig.utilities.toasts.gameModeChanged)
                Toaster.toast(Tr.tr("Game mode enabled"), Tr.tr("Disabled Hyprland animations, blur, gaps and shadows"), "gamepad");
        } else {
            Hypr.extras.message("reload");
            if (GlobalConfig.utilities.toasts.gameModeChanged)
                Toaster.toast(Tr.tr("Game mode disabled"), Tr.tr("Hyprland settings restored"), "gamepad");
        }
    }

    PersistentProperties {
        id: props

        // caelestia4: Hyprland 0.57's descriptions give a bool option as a JSON bool (false), older ones as 0, so
        // both count as off; anything else (1, true, not read yet) is on
        property bool enabled: root.isOff(Hypr.options["animations:enabled"]) // qmllint disable missing-property

        reloadableId: "gameMode"
    }

    Connections {
        function onConfigReloaded(): void {
            if (props.enabled)
                root.setDynamicConfs();
        }

        target: Hypr
    }

    IpcHandler {
        function isEnabled(): bool {
            return props.enabled;
        }

        function toggle(): void {
            props.enabled = !props.enabled;
        }

        function enable(): void {
            props.enabled = true;
        }

        function disable(): void {
            props.enabled = false;
        }

        target: "gameMode"
    }
}
