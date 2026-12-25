// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/DiSession.qml; caelestia4 changes: lock and sleep through end-4's Session functions and reboot and shutdown through Caelestia's session commands (what Caelestia's session drawer runs), closed through its host's sessionDone() instead of GlobalStates.diSessionOpen, the labels as accessible names, Reboot and Shutdown held to confirm when that is asked for
import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config as CC
import qs.services
import qs.modules.caelestia.adapters as CA // caelestia4: keep (SessionCommands)
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions as E4F
import qs.modules.end4pc.widgets

// caelestia4: the fork's session strip: Lock, Sleep, Reboot and Shutdown as four cookie buttons, the hovered one
// filled, a click runs it and closes the strip. Shown in the island's pill (Ctrl+Alt+Delete while the island is on
// that screen, End4PcState.islandSessionOn) and in the island's expanded panel (IslandPanel.qml).
// - The fork called Session.reboot() / poweroff(), which here (modules/common/functions/Session.qml) first close every
//   window by PID and run through bash. Reboot and shutdown run what Caelestia's own session drawer runs instead
//   (session.commands.reboot / shutdown, an argument list, through SessionCommands, as modules/caelestia/session/Content.qml
//   does: an update first when Update before shutting down is on, then SessionManager or else Quickshell.execDetached),
//   so the owner's session settings in Nexus hold for these buttons too. Lock
//   and sleep are end-4's Session.lock() / suspend(), as Caelestia's drawer uses for its own lock and sleep buttons.
// - The fork took keyboard focus but had no key handler, so its strip was hover and click only; so is this one (no
//   focus is taken: the bar window takes none).
// - With Hold to confirm on (caelestia.session.holdToConfirm), Reboot and Shutdown run once they were held until their
//   ring is full, as in Caelestia's drawer; a click only says so.
// - `di` is whatever hosts the strip: the island or the expanded panel. It has sessionDone(), called after an action.
Item {
    id: diSessionRoot
    required property Item di
    anchors.fill: parent

    function runCommand(command: var): void {
        CA.SessionCommands.exec(command ?? []);
    }

    readonly property var actions: [
        { icon: "lock", label: Translation.tr("Lock"), action: () => E4F.Session.lock() },
        { icon: "dark_mode", label: Translation.tr("Sleep"), action: () => E4F.Session.suspend() },
        { icon: "restart_alt", label: Translation.tr("Reboot"), hold: true, action: () => diSessionRoot.runCommand(CC.GlobalConfig.session?.commands?.reboot) },
        { icon: "power_settings_new", label: Translation.tr("Shutdown"), hold: true, action: () => diSessionRoot.runCommand(CC.GlobalConfig.session?.commands?.shutdown) }
    ]

    property int focusedIndex: 0

    // The strip closes first, then the action runs (a lock or a suspend must not find the strip still open on return)
    function confirmCurrent(): void {
        const entry = diSessionRoot.actions[diSessionRoot.focusedIndex];
        diSessionRoot.di.sessionDone();
        entry.action();
    }

    RowLayout {
        anchors.centerIn: parent
        spacing: Appearance.scaled(8)

        Repeater {
            model: diSessionRoot.actions
            delegate: Item {
                id: actionDelegate
                required property var modelData
                required property int index
                implicitWidth: Appearance.scaled(34)
                implicitHeight: Appearance.scaled(34)

                readonly property bool isFocused: diSessionRoot.focusedIndex === actionDelegate.index
                readonly property bool needsHold: (modelData.hold ?? false) && Config.options.caelestia.session.holdToConfirm

                function confirm(): void {
                    diSessionRoot.focusedIndex = actionDelegate.index;
                    diSessionRoot.confirmCurrent();
                }

                MaterialShapeWrappedMaterialSymbol {
                    anchors.fill: parent
                    wrappedShape: MaterialShape.Shape.Cookie12Sided
                    text: actionDelegate.modelData.icon
                    iconSize: Appearance.scaled(18)
                    fill: actionDelegate.isFocused ? 1 : 0
                    padding: Appearance.scaled(4)
                    color: actionDelegate.isFocused ? Appearance.colors.colPrimary : Appearance.colors.colLayer1
                    colSymbol: actionDelegate.isFocused ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer1

                    Behavior on color {
                        ColorAnimation {
                            duration: 150
                        }
                    }
                    Behavior on colSymbol {
                        ColorAnimation {
                            duration: 150
                        }
                    }
                }

                MouseArea {
                    id: actionArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    // The label is the button's name for assistive tools (no tooltip: it would be cut off by the
                    // 32 px bar window the pill sits in)
                    Accessible.role: Accessible.Button
                    Accessible.name: actionDelegate.modelData.label
                    onEntered: diSessionRoot.focusedIndex = actionDelegate.index
                    onPressed: diSessionRoot.focusedIndex = actionDelegate.index
                    onClicked: {
                        if (!actionDelegate.needsHold)
                            actionDelegate.confirm();
                    }
                }

                HoldToConfirm {
                    id: hold
                    objectName: "hold"
                    needed: actionDelegate.needsHold
                    holding: actionArea.pressed && actionArea.containsMouse
                    onConfirmed: actionDelegate.confirm()
                    // Dragged off the button to let go elsewhere: a change of mind, which needs no hint
                    onTooShort: {
                        if (!actionArea.pressed)
                            CA.SessionCommands.showHoldHint();
                    }
                }

                // Inside the cookie, not around it: the pill is lower than the cookie and would cut a ring outside it
                Loader {
                    anchors.centerIn: parent
                    active: actionDelegate.needsHold
                    sourceComponent: CircularProgress {
                        implicitSize: Appearance.scaled(32)
                        lineWidth: Appearance.scaled(2)
                        visible: hold.progress > 0
                        value: hold.progress
                        enableAnimation: false
                        gapAngle: 0
                        colPrimary: Appearance.colors.colOnPrimary
                        colSecondary: "transparent"
                    }
                }
            }
        }
    }
}
