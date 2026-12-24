pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Caelestia.Config
import qs.services as E4
import qs.modules.caelestia.adapters
import qs.modules.caelestia.components.containers

Scope {
    id: root

    readonly property var service: E4.BluetoothReceiveService
    readonly property bool showing: service.showing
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

    Variants {
        model: root.showing ? Screens.real.filter(s => s.name === root.dialogOn) : []

        StyledWindow {
            id: win

            required property ShellScreen modelData
            readonly property int gap: contentItem.Tokens.padding.large

            screen: modelData
            name: "bluetooth-files"
            implicitWidth: Math.min(Math.round(420 * Math.max(1, contentItem.Config.appearance.font.scale)), modelData.width - 2 * gap)
            implicitHeight: Math.min(content.implicitHeight, modelData.height - 2 * gap)
            // Beside the bar, in a corner: progress can stay up for minutes.
            anchors.bottom: true
            anchors.left: true
            margins.bottom: gap
            margins.left: gap
            exclusiveZone: 0
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

            Flickable {
                anchors.fill: parent
                contentHeight: content.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: content

                    width: parent.width
                    spacing: win.gap

                    ReceiveCard {
                        service: root.service
                        width: parent.width
                    }

                    TransferList {
                        transfers: root.service.transfers
                        width: parent.width
                        onCancelRequested: id => root.service.cancel(id)
                    }
                }
            }
        }
    }
}
