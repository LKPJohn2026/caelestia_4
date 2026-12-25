import QtQuick
import Caelestia.I18n

// caelestia4: Nexus registry entries for the "updates" page (merged by Registry.qml). See RegPanels.qml for the format
QtObject {
    readonly property var entries: ({
            // Updates (pages/UpdatesPage.qml). A sudoers rule, not a config option: the page gives the value
            // (SystemUpdates.passwordlessUpdates) and turns it on or off with tools/update-sudo-rule.sh
            "x:updates.passwordless": {
                route: "updates",
                section: Tr.mark("System"),
                title: Tr.mark("Repo upgrades without a password"),
                desc: Tr.mark("Adds a sudoers rule for the repo upgrade and its signing keys alone, signed packages only: nothing under this account can become root through it. Shell rebuilds still ask for the password, and AUR updates too unless AUR updates without a password is on"),
                keywords: [Tr.mark("sudo"), Tr.mark("sudoers"), Tr.mark("password"), Tr.mark("pacman"), Tr.mark("root"), Tr.mark("passwordless"), Tr.mark("updates")],
                type: "bool",
                default: false
            },
            // A system service, not a config option: the page gives the value (SystemUpdates.aurService) and turns it on or
            // off with tools/aur-update-service.sh
            "x:updates.aurService": {
                route: "updates",
                section: Tr.mark("System"),
                title: Tr.mark("AUR updates without a password"),
                desc: Tr.mark("A system service builds AUR updates under an account of its own and installs them, started with no password: nothing under this account can become root through it. AUR build scripts aren't reviewed"),
                keywords: [Tr.mark("aur"), Tr.mark("yay"), Tr.mark("password"), Tr.mark("polkit"), Tr.mark("root"), Tr.mark("passwordless"), Tr.mark("updates")],
                type: "bool",
                default: false
            },
            // caelestia4: end-4's config.json key, read by SessionCommands (every Shutdown and Restart of the shell). The
            // shutdown service for a power-off from anywhere else (tools/update-at-shutdown-service.sh) is a system
            // service, shown and installed by the page, not a setting
            "e4:updates.updateBeforePowerOff": {
                route: "updates",
                section: Tr.mark("System"),
                title: Tr.mark("Update before shutting down"),
                desc: Tr.mark("Shutdown and Restart first install repo and AUR updates, only what needs no password; they power off anyway if it fails. Shell rebuilds wait for Update everything"),
                keywords: [Tr.mark("updates"), Tr.mark("shutdown"), Tr.mark("restart"), Tr.mark("reboot"), Tr.mark("power off"), Tr.mark("poweroff"), Tr.mark("automatic"), Tr.mark("pacman"), Tr.mark("aur")],
                type: "bool"
            },
            // caelestia4: end-4's config.json key, read by scripts/caelestia4/shell-guard.sh when the shell's unit has ended
            "e4:updates.returnToLastGood": {
                route: "updates",
                section: Tr.mark("System"),
                title: Tr.mark("Return to the last good version"),
                desc: Tr.mark("If a new version of the shell fails to start three times, the version that worked before comes back by itself. The new one is kept"),
                keywords: [Tr.mark("updates"), Tr.mark("rollback"), Tr.mark("restore"), Tr.mark("recovery"), Tr.mark("backup"), Tr.mark("crash")],
                type: "bool"
            },
            // caelestia4: Passwordless sudo for a while: not a setting (it ends by itself), so a title and search words only;
            // the page's row is found through ActionMark
            "x:updates.passwordlessSudo": {
                route: "updates",
                section: Tr.mark("Passwordless sudo"),
                title: Tr.mark("Passwordless sudo"),
                desc: Tr.mark("sudo runs with no password for 15 minutes, 1 hour, 4 hours or until restart. Any program running as you can then change anything on this computer"),
                keywords: [Tr.mark("sudo"), Tr.mark("password"), Tr.mark("root"), Tr.mark("admin"), Tr.mark("administrator"), Tr.mark("passwordless"), Tr.mark("terminal")]
            },
            // caelestia4: end-4's update check settings, used by SystemUpdates (the bar icon, its popout, this page)
            "e4:updates.enableCheck": {
                route: "updates",
                section: Tr.mark("Automatic checks"),
                title: Tr.mark("Check for updates"),
                desc: Tr.mark("Look for new packages on a schedule. Off: only when you press Check now"),
                keywords: [Tr.mark("updates"), Tr.mark("check"), Tr.mark("automatic"), Tr.mark("schedule"), Tr.mark("pacman"), Tr.mark("aur"), Tr.mark("packages")],
                type: "bool"
            },
            "e4:updates.checkInterval": {
                route: "updates",
                section: Tr.mark("Automatic checks"),
                title: Tr.mark("Check every"),
                desc: Tr.mark("Time between update checks"),
                keywords: [Tr.mark("updates"), Tr.mark("check"), Tr.mark("interval"), Tr.mark("frequency"), Tr.mark("schedule"), Tr.mark("hours")],
                type: "duration",
                unit: "min",
                min: 5,
                max: 1440,
                requires: {
                    id: "e4:updates.enableCheck",
                    value: true
                }
            },
            "e4:updates.adviseUpdateThreshold": {
                route: "updates",
                section: Tr.mark("Advanced"),
                title: Tr.mark("Suggest updating at"),
                desc: Tr.mark("With more pending packages than this, the bar's updates popout says updating soon is advised"),
                keywords: [Tr.mark("updates"), Tr.mark("advise"), Tr.mark("threshold"), Tr.mark("pending"), Tr.mark("packages"), Tr.mark("warning")],
                type: "int",
                min: 1,
                max: 1000,
                step: 5,
                advanced: true
            },
            "e4:updates.stronglyAdviseUpdateThreshold": {
                route: "updates",
                section: Tr.mark("Advanced"),
                title: Tr.mark("Warn about updates at"),
                desc: Tr.mark("With more pending packages than this, the bar's updates icon turns red"),
                keywords: [Tr.mark("updates"), Tr.mark("advise"), Tr.mark("threshold"), Tr.mark("pending"), Tr.mark("packages"), Tr.mark("warning"), Tr.mark("red")],
                type: "int",
                min: 1,
                max: 2000,
                step: 10,
                advanced: true
            }
        })
}
