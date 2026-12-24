pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Caelestia
import Caelestia.Components
import Caelestia.Config
import qs.modules.caelestia.components
import qs.modules.caelestia.adapters
import qs // caelestia4: keep
import qs.modules.common as E4C // caelestia4: keep

ClipRect {
    id: root

    // caelestia4: end-4's "hold Super to see workspace numbers": GlobalStates.superDown comes from the SUPER_L/R
    // press/release binds (quickshell:workspaceNumber). Shown after end-4's showNumberDelay so a quick Super+key
    // shortcut doesn't flash the bar; cancelled when Super is used for a shortcut (superReleaseMightTrigger).
    property bool showNumbers: E4C.Config.options.bar.workspaces.alwaysShowNumbers || superHeld
    property bool superHeld: false

    Timer {
        id: superHeldTimer

        interval: E4C.Config.options.bar.workspaces.showNumberDelay
        onTriggered: root.superHeld = true
    }

    Connections {
        target: GlobalStates

        function onSuperDownChanged(): void {
            if (GlobalStates.superDown) {
                superHeldTimer.restart();
            } else {
                superHeldTimer.stop();
                root.superHeld = false;
            }
        }

        function onSuperReleaseMightTriggerChanged(): void {
            superHeldTimer.stop(); // Super was combined with another key: a shortcut, not a hold
        }
    }

    required property ShellScreen screen
    required property bool fullscreen

    readonly property HyprlandMonitor monitor: Hypr.monitorFor(screen)
    readonly property bool onSpecial: !!Hypr.specialWorkspaceFor(monitor)
    // By address since Hyprland 0.57: the number as a string for a numbered workspace, the name for any other
    readonly property string activeWsAddress: monitor?.activeWorkspace?.address ?? ""
    readonly property int activeWsIdx: activeWsAddress ? workspaceIndex(activeWsAddress) : -1
    readonly property int shown: Math.max(1, Config.bar.workspaces.shown)

    readonly property var wsAddresses: {
        if (Config.bar.workspaces.showUnoccupied)
            return Array.from({
                length: shown
            }, (_, i) => String(i + 1));

        // Numbered workspaces only (as id > 0 was): no special or named one
        const allMonitors = !Config.bar.workspaces.perMonitor;
        const ignoredTags = GlobalConfig.bar.workspaces.ignoredTags;
        const workspaces = Hypr.workspaces.values.filter(w => Number.isInteger(Number(w.address)) && Number(w.address) > 0 && (allMonitors || w.monitor === root.monitor) && (w.address === activeWsAddress || w.toplevels.values.some(t => !Hypr.isToplevelIgnored(t, ignoredTags))));
        const currentIdx = workspaces.findIndex(w => w.address === activeWsAddress);
        if (currentIdx < 0)
            return [];

        const end = CUtils.clamp(currentIdx + 1, Math.min(shown, workspaces.length), workspaces.length);
        const start = Math.max(0, end - shown);

        return workspaces.slice(start, end).map(w => w.address);
    }

    readonly property var workspaces: {
        workspaces.itemsDirty;
        return wsAddresses.map(ws => workspaces.itemAtIndex(workspaceIndex(ws)));
    }

    // Only relevant for when showUnoccupied is true
    readonly property int groupOffset: {
        if (!Config.bar.workspaces.showUnoccupied)
            return 0;
        return Math.floor((Math.max(1, Number(activeWsAddress) || 0) - 1) / shown) * shown;
    }

    property real blur: onSpecial ? 1 : 0

    function workspaceIndex(ws: string): int {
        if (!Config.bar.workspaces.showUnoccupied)
            return wsAddresses.indexOf(ws);

        const number = Number(ws);
        if (!Number.isInteger(number))
            return -1;

        let index = number - 1;
        while (index < 0)
            index += shown;
        return index % shown;
    }

    implicitWidth: Math.round(Tokens.sizes.bar.innerWidth * Math.max(1, Config.appearance.font.scale)) // caelestia4: the bar grows with the text size (Nexus)
    implicitHeight: workspaces.layoutHeight + workspaces.anchors.margins * 2

    color: Colours.tPalette.m3surfaceContainer
    radius: Tokens.rounding.full

    Item {
        anchors.fill: parent
        scale: root.onSpecial ? 0.8 : 1
        opacity: root.onSpecial ? 0.5 : 1
        visible: !root.fullscreen

        layer.enabled: root.blur > 0
        layer.effect: MultiEffect {
            blurEnabled: true
            blur: root.blur
            blurMax: 32
        }

        Loader {
            asynchronous: true
            opacity: Config.bar.workspaces.occupiedBg ? 1 : 0
            active: opacity > 0

            anchors.fill: parent
            anchors.margins: Tokens.padding.extraSmall

            sourceComponent: OccupiedBg {
                workspaces: root.workspaces
                wsSpacing: workspaces.spacing
            }

            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }
        }

        LazyListView {
            id: workspaces

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Tokens.padding.extraSmall
            implicitHeight: contentHeight

            spacing: Tokens.spacing.extraSmall
            removeDuration: Tokens.anim.durations.expressiveDefaultEffects

            model: ScriptModel {
                values: root.wsAddresses
            }

            delegate: Workspace {
                activeWsAddress: root.activeWsAddress
                ws: String(Config.bar.workspaces.showUnoccupied ? root.groupOffset + index + 1 : modelData)
                monitor: root.monitor

                // caelestia4: plain numbers while Super is held (end-4 behaviour, see showNumbers)
                displayType: root.showNumbers ? BarWorkspaceDisplay.Text : Config.bar.workspaces.displayType
                showWindows: Config.bar.workspaces.showWindows
                iconRules: GlobalConfig.bar.workspaces.workspaceIcons
                activeLabel: root.showNumbers ? "" : Config.bar.workspaces.activeLabel
                occupiedLabel: root.showNumbers ? "" : Config.bar.workspaces.occupiedLabel
                label: root.showNumbers ? "" : Config.bar.workspaces.label
            }
        }

        Loader {
            asynchronous: true
            opacity: Config.bar.workspaces.showUnoccupied ? 0 : 1
            active: opacity > 0

            anchors.fill: parent
            anchors.margins: Tokens.padding.extraSmall

            sourceComponent: GapMarkers {
                workspaces: root.workspaces
                wsSpacing: workspaces.spacing
            }

            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }
        }

        Loader {
            asynchronous: true
            anchors.left: workspaces.left
            anchors.right: workspaces.right
            active: Config.bar.workspaces.activeIndicator

            sourceComponent: ActiveIndicator {
                activeWs: {
                    workspaces.itemsDirty;
                    return workspaces.itemAtIndex(root.activeWsIdx) as Workspace;
                }
                mask: workspaces
            }
        }

        MouseArea {
            anchors.fill: workspaces
            onClicked: event => {
                const ws = (workspaces.itemAt(event.x, event.y) as Workspace)?.ws;
                if (!ws)
                    return;
                if (Hypr.focusedWorkspace?.address !== ws)
                    Hypr.focusWorkspace(ws);
                else
                    Hypr.toggleSpecial("special");
            }
        }

        Behavior on scale {
            Anim {}
        }

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }

    Loader {
        id: specialWs

        anchors.fill: parent

        asynchronous: true
        active: opacity > 0
        opacity: root.onSpecial ? 1 : 0

        sourceComponent: Item {
            StyledRect {
                anchors.fill: parent
                radius: Tokens.rounding.full
                color: Qt.alpha(Colours.palette.m3scrim, Colours.light ? 0 : 0.2)
            }

            SpecialWorkspaces {
                anchors.fill: parent
                anchors.margins: Tokens.padding.extraSmall
                monitor: root.monitor

                scale: 0.5
                Component.onCompleted: scale = Qt.binding(() => root.onSpecial ? 1 : 0.5)

                Behavior on scale {
                    Anim {}
                }
            }
        }

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }

    Behavior on blur {
        Anim {
            type: Anim.StandardSmall
        }
    }

    Behavior on implicitHeight {
        Anim {}
    }
}
