pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.components
import qs.modules.caelestia.adapters
import qs.modules.caelestia.nexus.common
import qs.modules.caelestia.nexus.pages.network // caelestia4: ActionMark
import qs.services as E4 // caelestia4: keep (Translation: dates and times in the shell's language)

// caelestia4: Nexus > System check: what scripts/caelestia4/system-check.py found, in plain words. The script gives ids,
// states and names only; every sentence is here, by the check's id (tools/tests/system-check compares the two lists).
// What needs a look comes first, each with its repair, where there is one, and an Ignore of its own; the rest is folded up.
PageBase {
    id: root

    readonly property int shownItems: 5
    readonly property var fine: SystemCheck.results.filter(r => r.state === "ok")
    readonly property var unknown: SystemCheck.results.filter(r => r.state === "unknown")
    // (also the ones that found nothing this time: this is where the choice is taken back)
    readonly property var ignored: SystemCheck.results.filter(r => SystemCheck.ignored.includes(r.id))

    // name: what is looked at. title: what was found, and hint: what that means or what to do about it
    readonly property var texts: ({
            "user-units": {
                name: Tr.tr("Your background services"),
                title: Tr.tr("A background service of yours failed"),
                hint: Tr.tr("What it does may be missing until it runs again")
            },
            "system-units": {
                name: Tr.tr("System services"),
                title: Tr.tr("A system service failed"),
                hint: Tr.tr("It isn't one of the shell's. The system's log says why")
            },
            "rebuild": {
                name: Tr.tr("The shell's parts and Qt"),
                title: Tr.tr("The shell's parts were built for another Qt version"),
                hint: Tr.tr("The shell may not start next time. Rebuild them under Plugins")
            },
            "shell-units": {
                name: Tr.tr("The shell's services"),
                title: Tr.tr("A service of the shell is missing, off or out of date"),
                hint: Tr.tr("Repair installs and turns on all of them again")
            },
            "shell-copies": {
                name: Tr.tr("Copies of the shell"),
                title: Tr.tr("A second copy of the shell is running"),
                hint: Tr.tr("The two get in each other's way: shortcuts can act twice, and notifications can go missing")
            },
            "packages": {
                name: Tr.tr("Packages"),
                title: Tr.tr("A package the shell needs isn't installed"),
                hint: Tr.tr("Running the installer again installs it")
            },
            "disk": {
                name: Tr.tr("Disk space"),
                title: Tr.tr("Little free disk space"),
                hint: Tr.tr("With a full disk, updates fail and settings can't be saved")
            },
            "disk-errors": {
                name: Tr.tr("Disk errors"),
                title: Tr.tr("The disk reported errors"),
                hint: Tr.tr("Back up your files, then look into the disk")
            },
            "kernel": {
                name: Tr.tr("Kernel"),
                title: Tr.tr("A new kernel is installed"),
                hint: Tr.tr("Restart when you can: until then, a newly connected device may not work")
            },
            "pacnew": {
                name: Tr.tr("Settings files from updates"),
                title: Tr.tr("Settings files from updates wait to be merged"),
                hint: Tr.tr("An update brought new versions of files that had been changed here, and kept the ones you have")
            },
            "helpers": {
                name: Tr.tr("Password-free helpers"),
                title: Tr.tr("A password-free helper is from an older version"),
                hint: Tr.tr("Update it under Updates")
            },
            "settings-files": {
                name: Tr.tr("The shell's settings files"),
                title: Tr.tr("A settings file can't be read"),
                hint: Tr.tr("Until the mistake in it is corrected, the shell can't use or save what is in it")
            },
            "heavy-app": {
                name: Tr.tr("One heavy app at a time"),
                title: Tr.tr("A part of One heavy app at a time isn't working"),
                hint: Tr.tr("Without the watcher nothing is held back and the fans stay as they are. Turning the switch off and on under Power & idle starts it")
            },
            "hyprland": {
                name: Tr.tr("Hyprland's settings"),
                title: Tr.tr("Hyprland's settings have errors"),
                hint: Tr.tr("What it can't read has no effect")
            },
            "portals": {
                name: Tr.tr("Keyring and file dialogs"),
                title: Tr.tr("The keyring or a file dialog service isn't set up right"),
                hint: Tr.tr("Apps may forget that you signed in, or can't open a file")
            },
            "fonts": {
                name: Tr.tr("Fonts"),
                title: Tr.tr("Fonts of the shell are missing"),
                hint: Tr.tr("Other fonts stand in for them")
            },
            "last-good": {
                name: Tr.tr("Last good version"),
                title: Tr.tr("The shell went back to its last good version"),
                hint: Tr.tr("A newer one failed to start three times. The next update may bring one that works")
            },
            "crashes": {
                name: Tr.tr("Crashes"),
                title: Tr.tr("The shell crashed in the last 7 days"),
                hint: Tr.tr("If it happens again and again, Save diagnostics under About makes a file for a bug report")
            }
        })

    function shortWhen(d: date): string {
        return Tr.trCtx("%1 %2", "a date, then a time").arg(E4.Translation.formatDate(d, "weekdayMonthDayShort")).arg(E4.Translation.formatTime(d));
    }

    function hint(result: var): string {
        // The fans alone: the watcher runs then, so what its absence means and what starts it again is no help
        if (result.id === "heavy-app" && !result.items.some(i => i.key === "watcher"))
            return Tr.tr("Taking turns works without it. The command below sets up what the fans need");
        return root.texts[result.id]?.hint ?? "";
    }

    // One thing a check found, in words. Names of units, packages and files stay as they are
    function itemText(id: string, item: var): string {
        const known = {
            "Caelestia plugin": Tr.tr("Caelestia plugin"),
            "Caelestia4 native": Tr.tr("Caelestia4 native module"),
            "aur": Tr.tr("AUR updates without a password"),
            "shutdown": Tr.tr("Update before shutting down"),
            "sudo": Tr.tr("Passwordless sudo"),
            "watcher": Tr.tr("The watcher")
        };
        const why = {
            "missing": Tr.tr("not installed"),
            "off": Tr.tr("turned off"),
            "masked": Tr.tr("turned off"),
            "old": Tr.tr("from an older version"),
            "rebuild": Tr.tr("needs a rebuild"),
            "backend": Tr.tr("nothing installed answers it"),
            "failed": Tr.tr("failed"),
            "stopped": Tr.tr("not running")
        };
        if (id === "disk")
            return Tr.tr("%1 GiB free on %2").arg(item.detail).arg(item.key);
        if (id === "last-good")
            return root.shortWhen(new Date(item.key));
        if (id === "shell-copies")
            return Tr.tr("Process %1").arg(item.key);
        // (with the command that sets them up, as Power & idle shows it: nothing here can run it, as it needs sudo)
        if (id === "heavy-app" && item.key === "fans")
            return (item.detail === "old" ? Tr.tr("Fans: set up by another version. Run again: %1") : Tr.tr("Fans: not set up. Run once: %1")).arg(GpuTurn.setupCommand);
        const name = known[item.key] ?? item.key;
        if (!item.detail)
            return name;
        const detail = id === "settings-files" ? Tr.tr("line %1").arg(item.detail) : why[item.detail] ?? item.detail;
        return Tr.trCtx("%1: %2", "a name, then what is wrong with it").arg(name).arg(detail);
    }

    function itemTexts(result: var): string {
        const lines = result.items.slice(0, shownItems).map(i => itemText(result.id, i));
        const more = (result.values.total ?? 0) - lines.length;
        if (more > 0)
            lines.push(Tr.trN("and %n more", "and %n more", more));
        if (result.id === "crashes" && result.values.count)
            lines.push(Tr.trN("%n time, the last one %1", "%n times, the last one %1", result.values.count).arg(shortWhen(new Date(result.values.last * 1000))));
        return lines.join("\n");
    }

    // What can be done about a finding here, [{action, key, icon, text, subtext}]. The script never says what to run:
    // `run` has all there is. No "repair all", as most of these restart something
    function repairs(result: var): var {
        const terminal = Tr.tr("In a terminal; asks for the password");
        const keys = result.items.slice(0, shownItems).map(i => i.key);
        const each = (icon, list, text, subtext) => list.map(key => ({
                    action: result.id,
                    key,
                    icon,
                    text: text(key),
                    subtext: subtext ?? ""
                }));
        switch (result.id) {
        case "user-units":
            // (the script restarts no others)
            return each("restart_alt", keys.filter(k => /^(caelestia4-|xdg-desktop-portal)[^\/]*\.service$/.test(k)), k => Tr.tr("Restart %1").arg(k));
        case "shell-copies":
            return each("cancel", keys, k => Tr.tr("End process %1").arg(k));
        case "shell-units":
            // (one run puts all of them right, so any key will do)
            return each("build", keys.slice(0, 1), () => Tr.tr("Repair"), Tr.tr("What was off starts at the next login"));
        case "rebuild":
            return each("extension", keys.slice(0, 1), () => Tr.tr("Open Plugins"));
        case "pacnew":
            return each("merge", keys.slice(0, 1), () => Tr.tr("Merge them"), Tr.tr("In a terminal, one by one; asks for the password"));
        case "helpers":
            return each("upgrade", keys, k => k === "aur" ? Tr.tr("Update the AUR service") : k === "shutdown" ? Tr.tr("Update the shutdown service") : Tr.tr("Update passwordless sudo"), terminal);
        case "settings-files":
            return each("edit", keys, k => Tr.tr("Open %1").arg(k));
        case "heavy-app":
            return each("power_settings_new", keys.slice(0, 1), () => Tr.tr("Open Power & idle"));
        case "fonts":
            return each("download", keys.slice(0, 1), () => Tr.tr("Install the fonts"), terminal);
        }
        return [];
    }

    readonly property bool terminalFree: !SystemUpdates.terminalOpen
    readonly property bool hasClone: !!SystemUpdates.caelestia4.path

    function canRun(action: string): bool {
        if (action === "rebuild" || action === "settings-files" || action === "heavy-app")
            return true;
        if (SystemCheck.busy)
            return false;
        if (action === "pacnew")
            return terminalFree;
        return action === "helpers" || action === "fonts" ? terminalFree && hasClone : true;
    }

    function run(action: string, key: string): void {
        switch (action) {
        case "user-units":
        case "shell-copies":
        case "shell-units":
            return SystemCheck.repair(action, key);
        case "rebuild":
            return nState.navigate("plugins");
        case "heavy-app":
            return nState.navigate("power");
        case "pacnew":
            return SystemCheck.mergeFiles();
        case "helpers":
            return SystemCheck.repairInTerminal(() => key === "aur" ? SystemUpdates.setAurService(true) : key === "shutdown" ? SystemUpdates.setShutdownService(true) : PasswordlessSudo.setUp(true));
        case "settings-files":
            return Quickshell.execDetached(["xdg-open", `${Quickshell.env("HOME")}/.config/${key === "shell.json" ? "caelestia/shell.json" : "illogical-impulse/config.json"}`]);
        case "fonts":
            return SystemCheck.installFonts();
        }
    }

    title: Tr.tr("System check")

    Component.onCompleted: SystemCheck.checkIfOld()

    RowGroup {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth

        Connections {
            function onRepairEnded(outcome: string, reason: string): void {
                NexusActions.toast({
                    fixed: Tr.tr("Fixed"),
                    still: Tr.tr("It is still there"),
                    gone: Tr.tr("That is no longer needed"),
                    unknown: Tr.tr("Couldn't check")
                }[outcome] ?? Tr.tr("The repair failed: %1").arg(reason));
            }

            target: SystemCheck
        }

        InfoRow {
            readonly property int count: SystemCheck.found.length

            icon: SystemCheck.busy ? "sync" : SystemCheck.failed ? "error" : count > 0 ? "health_and_safety" : "check_circle"
            label: SystemCheck.repairing && !SystemCheck.running ? Tr.tr("Repairing…") : SystemCheck.running ? Tr.tr("Checking…") : SystemCheck.failed ? Tr.tr("The check didn't run") : count > 0 ? Tr.trN("%n thing needs a look", "%n things need a look", count) : SystemCheck.checkedAt ? Tr.tr("Everything looks fine") : Tr.tr("Not checked yet")
            subtext: SystemCheck.failed && !SystemCheck.running ? Tr.tr("In a terminal: %1").arg("~/.config/quickshell/ii/scripts/caelestia4/system-check.py --text") : SystemCheck.checkedAt ? Tr.tr("Last check: %1").arg(root.shortWhen(SystemCheck.checkedAt)) : ""
        }

        RowButton {
            icon: "refresh"
            text: Tr.tr("Check now")
            subtext: Tr.tr("Only looks: nothing is changed")
            disabled: SystemCheck.busy
            onClicked: SystemCheck.check()

            ActionMark {
                sid: "x:health.check"
            }
        }

        SectionHeader {
            visible: SystemCheck.found.length > 0
            text: Tr.tr("Needs a look")
        }

        Repeater {
            model: SystemCheck.found

            RowGroup {
                id: finding

                required property var modelData
                required property int index
                readonly property var text: root.texts[modelData.id]
                readonly property string items: root.itemTexts(modelData)

                Layout.fillWidth: true
                Layout.topMargin: index > 0 ? Tokens.spacing.medium : 0

                InfoRow {
                    icon: finding.modelData.state === "problem" ? "error" : "info"
                    iconColour: finding.modelData.state === "problem" ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant
                    label: finding.text?.title ?? finding.modelData.id
                    subtext: root.hint(finding.modelData)
                }

                InfoRow {
                    visible: finding.items !== ""
                    label: finding.items
                }

                Repeater {
                    model: root.repairs(finding.modelData)

                    RowButton {
                        required property var modelData

                        icon: modelData.icon
                        text: modelData.text
                        subtext: modelData.subtext
                        disabled: !root.canRun(modelData.action)
                        onClicked: root.run(modelData.action, modelData.key)
                    }
                }

                RowButton {
                    icon: "visibility_off"
                    text: Tr.tr("Ignore")
                    onClicked: SystemCheck.setIgnored(finding.modelData.id, true)
                }
            }
        }

        Item {
            visible: root.fine.length + root.unknown.length + root.ignored.length > 0
            implicitHeight: Tokens.spacing.large
        }

        CollapsibleGroup {
            visible: root.unknown.length > 0
            key: "unknown"
            title: Tr.tr("Couldn't check")
            summary: root.unknown.map(r => root.texts[r.id]?.name ?? r.id).join(" · ")

            Repeater {
                model: root.unknown

                InfoRow {
                    required property var modelData

                    icon: "help"
                    label: root.texts[modelData.id]?.name ?? modelData.id
                }
            }
        }

        CollapsibleGroup {
            visible: root.fine.length > 0
            key: "fine"
            title: Tr.tr("Fine")
            summary: Tr.trN("%n check found nothing", "%n checks found nothing", root.fine.length)

            Repeater {
                model: root.fine

                InfoRow {
                    required property var modelData

                    icon: "check"
                    label: root.texts[modelData.id]?.name ?? modelData.id
                }
            }
        }

        CollapsibleGroup {
            visible: root.ignored.length > 0
            key: "ignored"
            title: Tr.tr("Ignored")
            summary: root.ignored.map(r => root.texts[r.id]?.name ?? r.id).join(" · ")

            Repeater {
                model: root.ignored

                RowButton {
                    required property var modelData

                    icon: "visibility"
                    text: root.texts[modelData.id]?.name ?? modelData.id
                    subtext: Tr.tr("Show again")
                    onClicked: SystemCheck.setIgnored(modelData.id, false)
                }
            }
        }
    }
}
