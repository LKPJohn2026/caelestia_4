pragma Singleton

// caelestia4 ADAPTER: SystemUpdates
// One source for every updates UI: the bar's updates icon and popout and Nexus > Updates. Data comes from
// utils/scripts/system.py (`updates`: Arch repo via checkupdates, AUR via yay/paru, new commits for this caelestia_4
// clone; `cached`: the last result). Replaces end-4's Updates service (repo packages only) for the Caelestia panels.
// end-4's settings still apply: updates.enableCheck, updates.checkInterval (minutes) and the advise thresholds.

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.I18n
import qs.modules.common as E4C // caelestia4: keep (end-4's updates.* settings)
import qs.services as E4 // caelestia4: keep (Translation: dates and times in the chosen language)

Singleton {
    id: root

    readonly property string script: Quickshell.shellPath("modules/caelestia/utils/scripts/system.py")

    property var data: ({})
    readonly property bool checking: checkProc.running
    readonly property bool terminalOpen: terminalProc.running
    property bool passwordlessChecked
    // The repo upgrade runs with no password (the rule of tools/update-sudo-rule.sh, or another); with the wide one any
    // pacman command does (that tool's older rule, or one from another sudoers file, passwordlessEntry, which that tool
    // can't change), else AUR updates (unless aurService, below) and rebuilds still ask. Unknown: sudo doesn't say (taken
    // as off). Temporary: Passwordless sudo is on (PasswordlessSudo) and lets everything through until it ends; the others
    // then say what stays after it
    property bool passwordlessUpdates
    property bool passwordlessWide
    property bool passwordlessWideOther
    property bool passwordlessUnknown
    property bool passwordlessTemporary
    property string passwordlessEntry
    // tools/aur-update-service.sh status: AUR updates through caelestia4-aur-update.service (no password, no root for
    // this account). Outdated: on, but installed from another version of this clone (enable again). Other: on for another
    // account, which polkit alone allows (aurService stays false: this account's updates ask)
    property bool aurServiceChecked
    property bool aurService
    property bool aurServiceOutdated
    property bool aurServiceOther
    // tools/update-at-shutdown-service.sh status: the shutdown service, which updates at a power-off or restart from
    // anywhere (a plain systemctl poweroff too) while Update before shutting down is on. Outdated: installed from another
    // version of this clone, or not running (enable again). Other: installed for another account. shutdownLast: its last
    // run, "EPOCH KIND RESULT COUNT" (tools/update-at-shutdown/update-at-shutdown.sh), empty when there is none
    property bool shutdownServiceChecked
    property bool shutdownService
    property bool shutdownServiceOutdated
    property bool shutdownServiceOther
    property string shutdownLast
    readonly property string checked: data.checked ?? ""
    readonly property var repoPackages: data.repo?.packages ?? []
    readonly property var aurPackages: data.aur?.packages ?? []
    readonly property string aurHelper: data.aur?.helper ?? ""
    readonly property var caelestia4: data.caelestia4 ?? ({})
    readonly property int caelestia4Behind: caelestia4.behind ?? 0
    // Packages waiting (repo + AUR); the bar shows this number
    readonly property int count: repoPackages.length + aurPackages.length
    readonly property bool pending: count > 0 || caelestia4Behind > 0
    // The last check failed (offline, or checkupdates / the AUR helper erred): its empty lists don't mean up to date
    readonly property string error: data.repo?.error || data.aur?.error || ""
    readonly property bool updateAdvised: count > (E4C.Config.options.updates.adviseUpdateThreshold ?? 75)
    readonly property bool updateStronglyAdvised: count > (E4C.Config.options.updates.stronglyAdviseUpdateThreshold ?? 200)

    // system.py's errors are English (also for its CLI use); these are the ones it can return, translated. An empty or
    // missing error comes back as it is
    function errorText(error: var): var {
        if (!error)
            return error;
        const aur = /^(\S+) -Qua failed \(offline\?\)$/.exec(error);
        if (aur)
            return Tr.tr("%1 -Qua failed (offline?)").arg(aur[1]);
        return {
            "checkupdates is not installed (pacman-contrib)": Tr.tr("checkupdates is not installed (pacman-contrib)"),
            "checkupdates failed (offline?)": Tr.tr("checkupdates failed (offline?)"),
            "clone not found (run tools/install-main.sh once)": Tr.tr("clone not found (run tools/install-main.sh once)"),
            "the branch has no upstream": Tr.tr("the branch has no upstream"),
            "git fetch failed (offline?): showing the last fetch": Tr.tr("git fetch failed (offline?): showing the last fetch"),
            "The server asked for a sign-in, often a temporary limit on bots: try again later, and if it lasts check the clone's remote. Showing the last fetch": Tr.tr("The server asked for a sign-in, often a temporary limit on bots: try again later, and if it lasts check the clone's remote. Showing the last fetch")
        }[error] ?? error;
    }

    function refresh(): void {
        checkProc.running = true;
    }

    // In the default terminal (uwsm -T), kept open at the end; a check follows once it's closed. Text (translations) is
    // never part of the command: it comes in as bash's $1 ("Done...") and $2, $3, ... (`texts`), so a quote or $(...)
    // in a translation stays text
    function runInTerminal(command: string, texts: var): void {
        if (terminalProc.running) // (the Process would queue it, and run it when that terminal closes)
            return;
        terminalProc.command = ["uwsm-app", "-T", "--", "bash", "-c", `${command}; echo; read -rp "$1"`, "bash", Tr.tr("Done. Press Enter to close."), ...(texts ?? [])];
        terminalProc.running = true;
    }

    // Asks only for the password, where sudo needs it (scripts/caelestia4/system-update.sh), and closes by itself unless
    // something failed
    function updatePackages(): void {
        if (terminalProc.running)
            return;
        terminalProc.command = ["uwsm-app", "-T", "--", Quickshell.shellPath("scripts/caelestia4/system-update.sh")];
        terminalProc.running = true;
    }

    // tools/update-sudo-rule.sh, which has to ask for the password to give up asking for it
    function setPasswordlessUpdates(on: bool): void {
        if (caelestia4.path)
            runInTerminal(`sudo '${caelestia4.path}/tools/update-sudo-rule.sh' ${on ? "enable" : "disable"}`);
    }

    // tools/aur-update-service.sh, in a terminal (sudo asks for the password)
    function setAurService(on: bool): void {
        if (caelestia4.path)
            runInTerminal(`sudo '${caelestia4.path}/tools/aur-update-service.sh' ${on ? "enable" : "disable"}`);
    }

    function checkAurService(): void {
        if (caelestia4.path) {
            aurServiceProc.command = ["bash", `${caelestia4.path}/tools/aur-update-service.sh`, "status"];
            aurServiceProc.running = true;
        }
    }

    // tools/update-at-shutdown-service.sh, in a terminal (sudo asks for the password)
    function setShutdownService(on: bool): void {
        if (caelestia4.path)
            runInTerminal(`sudo '${caelestia4.path}/tools/update-at-shutdown-service.sh' ${on ? "enable" : "disable"}`);
    }

    function checkShutdownService(): void {
        if (caelestia4.path) {
            shutdownServiceProc.command = ["bash", `${caelestia4.path}/tools/update-at-shutdown-service.sh`, "status"];
            shutdownServiceProc.running = true;
        }
        shutdownLastProc.running = true;
    }

    function updateCaelestia4(): void {
        if (caelestia4.path)
            runInTerminal(`cd '${caelestia4.path}' && { git pull --ff-only || { printf '%s\\n' "$2"; false; }; } && tools/install-main.sh`, [Tr.tr("git pull failed. If the server asked for a sign-in, try again later: see Updating in docs/install.md")]);
    }

    // Asked of sudo itself (scripts/caelestia4/update-sudo-state.sh, which runs nothing as root), only where it's shown:
    // when a password is needed, every try is an alert in sudo's log
    function checkPasswordless(): void {
        // (Asked while sudo is still answering: that answer may be from before the change, so ask once more after it)
        if (passwordlessProc.running)
            passwordlessProc.again = true;
        else
            passwordlessProc.running = true;
    }

    // caelestia4: Passwordless sudo turned on, turned off or ended by itself: sudo's answer changed with it. Only when a page
    // has asked before (see checkPasswordless). Asked at once, except where the time ran out by itself (the grant is still
    // there then): sudo lets everything through to the end of that very second. And asked a moment later, then and after
    // turning it on, as the helper writes the state this follows just before the rule
    Connections {
        function onActiveChanged(): void {
            if (!root.passwordlessChecked && !passwordlessProc.running)
                return;
            const timeIsUp = !PasswordlessSudo.active && PasswordlessSudo.grant !== null;
            if (!timeIsUp)
                root.checkPasswordless();
            if (timeIsUp || PasswordlessSudo.active)
                settledTimer.restart();
            else
                settledTimer.stop();
        }

        target: PasswordlessSudo
    }

    Timer {
        id: settledTimer

        interval: 2000
        onTriggered: root.checkPasswordless()
    }

    function since(): string {
        if (!checked)
            return Tr.tr("Never checked");
        const mins = Math.round((Date.now() - new Date(checked).getTime()) / 60000);
        if (mins < 1)
            return Tr.tr("Checked just now");
        if (mins < 60)
            return Tr.tr("Checked %1 min ago").arg(mins);
        // caelestia4: the time as the clock is set
        const when = new Date(checked);
        const checkedText = `${E4.Translation.formatDate(when, "weekdayShort")} ${E4.Translation.formatTime(when)}`;
        return Tr.tr("Checked %1").arg(checkedText);
    }

    // The last result right away; a fresh check when it's older than the check interval
    Process {
        running: true
        command: [root.script, "cached"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.data = JSON.parse(text);
                } catch (e) {
                    root.data = {};
                }
                const interval = (E4C.Config.options.updates.checkInterval ?? 120) * 60000;
                if (!root.checked || root.error || Date.now() - new Date(root.checked).getTime() > interval)
                    root.refresh();
            }
        }
    }

    Process {
        id: checkProc

        command: [root.script, "updates"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.data = JSON.parse(text);
                } catch (e) {}
            }
        }
    }

    Process {
        id: terminalProc

        // uwsm-app -T returns when the terminal window closes
        onExited: {
            root.refresh();
            if (root.passwordlessChecked)
                root.checkPasswordless();
            if (root.aurServiceChecked)
                root.checkAurService();
            if (root.shutdownServiceChecked)
                root.checkShutdownService();
            if (PasswordlessSudo.setupChecked)
                PasswordlessSudo.checkSetup();
        }
    }

    Process {
        id: passwordlessProc

        property bool again

        command: ["bash", Quickshell.shellPath("scripts/caelestia4/update-sudo-state.sh")]
        stdout: StdioCollector {
            id: passwordlessOut
        }
        stderr: StdioCollector {}
        onExited: code => {
            // The state (split, wide own, wide other, wide temporary, off, off unlisted or unknown), then the deciding
            // sudoers file
            const lines = code === 0 ? passwordlessOut.text.split("\n") : [];
            const words = (lines[0] ?? "off").trim().split(" ");
            const state = words[0] || "off";
            const entry = (lines[1] ?? "").trim();
            // While Passwordless sudo is on, any command runs with no password. That ends by itself: not the older
            // pacman-wide rule, nor another file's. The second line still names the repo upgrade's own rule when that one
            // is there (sudo reads it last), so its switch keeps showing the truth
            const temporary = state === "wide" && words[1] === "temporary";
            const wide = state === "wide" && !temporary;
            root.passwordlessTemporary = temporary;
            root.passwordlessUpdates = state === "split" || wide || (temporary && entry.endsWith("/zz-caelestia4-update"));
            root.passwordlessWide = wide;
            root.passwordlessWideOther = wide && words[1] !== "own";
            root.passwordlessUnknown = state === "unknown";
            root.passwordlessEntry = entry;
            root.passwordlessChecked = true;
            if (again) {
                again = false;
                Qt.callLater(root.checkPasswordless);
            }
        }
    }

    Process {
        id: aurServiceProc

        stdout: StdioCollector {
            id: aurServiceOut
        }
        stderr: StdioCollector {}
        onExited: code => {
            const state = code === 0 ? aurServiceOut.text.trim() : "off";
            root.aurService = state === "on" || state === "outdated";
            root.aurServiceOutdated = state === "outdated";
            root.aurServiceOther = state === "other";
            root.aurServiceChecked = true;
        }
    }

    Process {
        id: shutdownServiceProc

        stdout: StdioCollector {
            id: shutdownServiceOut
        }
        stderr: StdioCollector {}
        onExited: code => {
            const state = code === 0 ? shutdownServiceOut.text.trim() : "off";
            root.shutdownService = state === "on" || state === "outdated";
            root.shutdownServiceOutdated = state === "outdated";
            root.shutdownServiceOther = state === "other";
            root.shutdownServiceChecked = true;
        }
    }

    // (Readable by everyone; missing until the service's first update)
    Process {
        id: shutdownLastProc

        command: ["cat", "/var/log/caelestia4/update-at-shutdown.last"]
        stdout: StdioCollector {
            id: shutdownLastOut
        }
        stderr: StdioCollector {}
        onExited: code => root.shutdownLast = code === 0 ? shutdownLastOut.text.trim() : ""
    }

    // A failed check (e.g. the network not back yet after waking) is tried again in 5 minutes, not at the next interval
    Timer {
        interval: 5 * 60000
        running: !!root.error && !root.checking
        onTriggered: root.refresh()
    }

    Timer {
        interval: Math.max(5, E4C.Config.options.updates.checkInterval ?? 120) * 60000
        repeat: true
        running: E4C.Config.ready && (E4C.Config.options.updates.enableCheck ?? true)
        onTriggered: root.refresh()
    }
}
