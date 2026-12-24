pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import qs.modules.caelestia.adapters
import qs.modules.caelestia.components
import qs.modules.caelestia.bar.components as Bar
import qs.modules.caelestia.bar.popouts as Pop
import qs.modules.caelestia.utilities.cards as Cards
import qs.modules.caelestia.nexus as Nexus
import qs.modules.caelestia.nexus.pages as Pages
import qs.modules.common as E4C

// Says every change of what the adapter shows and every toast; run.sh plays the helper, pkexec and sudo. With UI=1 the
// bar's icons, the popout and the quick toggles' panel are built too, and pressed over IPC
ShellRoot {
    id: root

    readonly property string state: `active=${PasswordlessSudo.active} left=${PasswordlessSudo.remaining || "-"} until=${PasswordlessSudo.untilText || "-"}`
    property int toasts: 0

    function find(item: var, test: var): var {
        for (const k of [...(item?.children ?? []), ...(item?.item ? [item.item] : [])]) {
            const hit = test(k) ? k : root.find(k, test);
            if (hit)
                return hit;
        }
        return null;
    }
    function button(item: var, text: string): var {
        return root.find(item, i => i.text === text && typeof i.clicked === "function");
    }

    onStateChanged: console.log("STATE", state)

    Connections {
        function onNowChanged(): void {
            console.log("NOW");
        }
        function onInstalledChanged(): void {
            console.log("INSTALLED", PasswordlessSudo.installed);
        }
        function onBusyChanged(): void {
            console.log("BUSY", PasswordlessSudo.busy);
        }

        target: PasswordlessSudo
    }

    Connections {
        function onToastsChanged(): void {
            // (the newest is first)
            if (Toaster.toasts.length > root.toasts)
                console.log("TOAST", Toaster.toasts[0].title, "|", Toaster.toasts[0].message, "|", Toaster.toasts[0].icon);
            root.toasts = Toaster.toasts.length;
        }

        target: Toaster
    }

    IpcHandler {
        function on(choice: string): void {
            PasswordlessSudo.turnOn(choice);
        }
        function labels(): string {
            return Array.from(PasswordlessSudo.choices, c => PasswordlessSudo.choiceLabel(c)).join("|");
        }
        function parse(text: string): string {
            return JSON.stringify(PasswordlessSudo.parse(text));
        }
        function powerOff(): string {
            E4C.Config.options.updates.updateBeforePowerOff = true;
            return updates.item.page.powerOffSubtext();
        }
        function look(): void {
            PasswordlessSudo.look();
        }
        function bar(): string {
            const icon = root.find(ui.item, i => i.objectName === "barPasswordlessSudo");
            const texts = [];
            root.find(icon, i => {
                if (i.text && i.visible)
                    texts.push(i.text);
                return false;
            });
            return `${icon ? icon.implicitHeight > 0 : "none"} ${texts.join("|")}`;
        }
        function popout(): string {
            const p = ui.item.popout;
            return `${p.implicitWidth > 100} ${p.implicitHeight > 50} ${root.button(p, "Turn off now")?.visible}`;
        }
        function popoutOff(): void {
            root.button(ui.item.popout, "Turn off now").clicked();
        }
        function popoutOpen(): bool {
            return ui.item.popState.hasCurrent;
        }
        function panel(text: string): string {
            const b = root.button(ui.item.panel, text);
            b?.clicked();
            return b ? ui.item.chosen : "none";
        }
        function toggle(): string {
            const t = ui.item.toggles;
            return `${t.availableIds.includes("passwordlessSudo")} ${t.passwordlessSudoOpen} ${t.eyeProtectionOpen} ${ui.item.screenState.utilities}`;
        }
        // The toggle itself: its tooltip names it
        function press(how: string): void {
            const t = root.find(ui.item.toggles, i => i.modelData?.id === "passwordlessSudo");
            how === "right" ? t.secondary() : t.clicked();
        }
        function lit(): string {
            const t = root.find(ui.item.toggles, i => i.modelData?.id === "passwordlessSudo");
            return `${t.internalChecked} ${t.icon} ${t.tip}`;
        }
        function choose(text: string): void {
            root.button(ui.item.toggles, text).clicked();
        }

        function quit(): void {
            Qt.quit();
        }

        target: "test"
    }

    Loader {
        id: ui

        active: Quickshell.env("UI") === "1"
        sourceComponent: FloatingWindow {
            id: win

            property alias popout: popout
            property alias panel: panel
            property alias toggles: toggles
            property alias popState: popState
            property alias screenState: screenState
            readonly property var children: win.contentItem.children
            property string chosen: ""

            implicitWidth: 900
            implicitHeight: 900

            Pop.PopoutState {
                id: popState

                hasCurrent: true
            }
            ScreenState {
                id: screenState

                modelData: Quickshell.screens[0]
                utilities: true
            }

            Bar.StatusIcons {}
            Pop.PasswordlessSudoPopout {
                id: popout

                x: 100
                popouts: popState
            }
            Cards.PasswordlessSudoPanel {
                id: panel

                x: 450
                width: 400
                onChosen: choice => win.chosen = choice
                onCloseRequested: win.chosen = "close"
            }
            Cards.Toggles {
                id: toggles

                y: 450
                width: 420
                screenState: screenState
                popouts: null
            }
        }
    }

    // UPDATES=1: Nexus > Updates itself, which asks how sudo treats the updates (SystemUpdates)
    Loader {
        id: updates

        active: Quickshell.env("UPDATES") === "1"
        sourceComponent: FloatingWindow {
            property alias page: page

            implicitWidth: 900
            implicitHeight: 900

            Pages.UpdatesPage {
                id: page

                anchors.fill: parent
                nState: Nexus.NexusState {}
            }

            Connections {
                function onPasswordlessTemporaryChanged(): void {
                    console.log("TEMPORARY", SystemUpdates.passwordlessTemporary);
                }
                function onPasswordlessCheckedChanged(): void {
                    console.log("CHECKED");
                }

                target: SystemUpdates
            }
        }
    }

    Component.onCompleted: console.log("UP")
}
