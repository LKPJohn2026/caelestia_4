pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.services as E4
import qs.modules.caelestia.adapters
import qs.modules.caelestia.components.containers

Scope {
    id: root

    readonly property var service: E4.BluetoothAgentService
    readonly property bool showing: service.active && !service.inlinePrompt
    property string preferredScreen
    readonly property string dialogOn: {
        const names = Screens.real.map(s => s.name);
        if (names.includes(preferredScreen))
            return preferredScreen;
        const focused = Hypr.focusedMonitor?.name ?? "";
        return names.includes(focused) ? focused : (names[0] ?? "");
    }

    onShowingChanged: {
        if (showing)
            preferredScreen = Hypr.focusedMonitor?.name ?? "";
    }

    // A card-sized surface leaves the rest of the desktop interactive.
    Variants {
        model: root.showing ? Screens.real.filter(s => s.name === root.dialogOn) : []

        StyledWindow {
            id: win

            required property ShellScreen modelData
            screen: modelData
            name: "bluetooth-pairing"
            implicitWidth: Math.min(420, modelData.width)
            implicitHeight: Math.min(card.implicitHeight, modelData.height)
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: root.service.needsInput ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            Flickable {
                anchors.fill: parent
                contentHeight: card.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                PairingRequestCard {
                    id: card
                    service: root.service
                    width: win.width
                }
            }
        }
    }
}
