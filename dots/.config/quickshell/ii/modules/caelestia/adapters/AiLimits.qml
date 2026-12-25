pragma Singleton
pragma ComponentBehavior: Bound

// caelestia4 ADAPTER: AiLimits
// How much of the Claude and Codex plans' limits is used, for the bar's icon and its popout (Nexus > Panels > Assistant >
// AI limits, off by default: ai.limits). scripts/caelestia4/ai-limits.py asks the claude and codex programs, which use
// their own sign-in; nothing here or there reads a login, and no number is written to disk or to the log.
//   Whoever shows this asks for it only while the setting is on, so with it off this isn't even made.
//   A program is asked `refreshMin` minutes after the last time, later after failures, and not while the screen is
// locked, nobody is there or a game runs: then the time that is due waits. Opening the popout asks too when the numbers
// are over a minute old. A chat with Claude in the Assistant tells its limits by itself (GlobalStates.claudeLimits), which
// counts as an answer.
//   A program that isn't installed is looked for again only when asked for: the popout opens, "Check now" there or in
// Nexus, or its setting is turned on. Turned off and on, a program's failures are forgotten too.

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Caelestia.I18n
import Caelestia.Services as CS
import qs as E4Root // caelestia4: keep (GlobalStates: the lock, a chat's limits)
import qs.modules.common as E4C // caelestia4: keep (ai.limits, policies.ai)
import qs.services as E4 // caelestia4: keep (Translation: times in the chosen language)
import qs.modules.caelestia.adapters
import "ailimits.js" as Limits

Singleton {
    id: root

    readonly property var options: E4C.Config.options.ai.limits
    // Not with AI off, nor with local models only: the programs contact Anthropic and OpenAI
    readonly property bool enabled: E4C.Config.ready && options.bar && E4C.Config.options.policies.ai === 1
    readonly property bool held: E4Root.GlobalStates.screenLocked || GameMode.enabled || idle.isIdle

    // The ones asked, in the order shown
    readonly property var services: [claude, codex].filter(s => s.active)
    readonly property bool asking: services.some(s => s.asking)
    // The highest percent used of any limit, for the bar; -1 while no number is known
    readonly property int percent: services.reduce((top, s) => Math.max(top, Limits.worst(s.windows, nowS)), -1)
    readonly property string level: Limits.level(percent)
    // Why numbers are missing, a line for each program
    readonly property var problems: services.map(s => s.problem).filter(p => p)

    // The time the numbers are looked at: moves when one of them resets, and while the popout is open
    property real nowS: Date.now() / 1000

    // (Tests set these two)
    property int firstWait: 30000 // the shell has enough to do when it starts, and the network may not be there yet
    property int freshFor: 60000

    function levelOf(percent: int): string {
        return Limits.level(percent);
    }

    // A program's windows still running
    function windowsOf(service: var): var {
        return Limits.live(service.windows, nowS);
    }

    // How much of the window's time is over (0 to 1), -1 when that isn't known
    function pace(w: var): real {
        return Limits.pace(w, nowS) ?? -1;
    }

    // "Weekly limit (Fable)": by its length, since the programs' own words for one differ
    function windowName(w: var): string {
        const m = w.minutes ?? 0;
        const name = m === 300 ? Tr.tr("5-hour limit") : m === 10080 ? Tr.tr("Weekly limit") : m > 0 && m % 1440 === 0 ? Tr.trN("%n-day limit", "%n-day limits", m / 1440) : m > 0 && m % 60 === 0 ? Tr.trN("%n-hour limit", "%n-hour limits", m / 60) : Tr.trCtx("Limit", "how much of an AI plan can be used");
        return w.label ? Tr.trCtx("%1 (%2)", "an AI plan's limit, and the model it is for").arg(name).arg(w.label) : name;
    }

    function resetText(w: var): string {
        return w.resetsAt === null ? "" : Tr.trCtx("Resets %1", "a time, or a day and a time").arg(E4.Translation.formatDayTime(new Date(w.resetsAt * 1000)));
    }

    // The popout opened: numbers of over a minute ago are asked for again, and a missing program is looked for
    function opened(): void {
        nowS = Date.now() / 1000;
        for (const s of services)
            if (Date.now() - Math.max(s.askedMs, s.checkedMs) > freshFor)
                s.ask();
    }

    // The button in the popout and in Nexus: at most twice a minute, whatever is pressed
    function check(): void {
        for (const s of services)
            if (Date.now() - s.askedMs > freshFor / 2)
                s.ask();
    }

    Service {
        id: claude

        program: "claude"
        name: "Claude"
        wanted: root.options.claude
    }

    Service {
        id: codex

        program: "codex"
        name: "Codex"
        wanted: root.options.codex
    }

    Connections {
        function onClaudeLimitsChanged(): void {
            const told = E4Root.GlobalStates.claudeLimits;
            const news = Limits.fromAcp(told?.limits);
            if (!claude.active || !news.length)
                return;
            claude.take({
                windows: Limits.merge(claude.windows, news),
                checkedMs: told.at,
                error: "",
                failures: 0
            });
            claude.plan();
        }

        target: E4Root.GlobalStates
    }

    // A window's end: its number goes then
    Timer {
        readonly property real next: Limits.nextReset([...claude.windows, ...codex.windows], root.nowS)

        running: root.enabled && next > 0
        repeat: true
        interval: Math.max(1000, Math.min(86400000, (next - root.nowS) * 1000 + 1000)) // (a day at most: a longer one doesn't fit an int)
        onTriggered: root.nowS = Date.now() / 1000
    }

    // Timers stand still while the computer sleeps
    Connections {
        function onResumed(): void {
            root.nowS = Date.now() / 1000;
            claude.plan();
            codex.plan();
        }

        target: CS.SessionManager
    }

    // (Hyprlock is no lock the shell knows of, but it comes when nobody is there)
    IdleMonitor {
        id: idle

        enabled: root.enabled
        timeout: 300
        respectInhibitors: false
    }

    component Service: Scope {
        id: service

        required property string program
        required property string name
        required property bool wanted
        readonly property bool active: root.enabled && wanted
        readonly property alias asking: asker.running

        property var windows: []
        property real checkedMs // when the numbers are from; 0: never
        property real askedMs // when it was last asked, whatever came of it
        property string error
        property int failures
        // Asked, and not answered yet. Turned off meanwhile, what still comes is of no use
        property bool pending

        readonly property string problem: {
            if (error && root.windowsOf(service).length)
                return Tr.tr("Couldn't ask %1. These are the last numbers").arg(name);
            switch (error) {
            case "":
                return "";
            case "notInstalled":
                return Tr.tr("%1 is not installed").arg(program);
            case "notSignedIn":
                return Tr.tr("Not signed in to %1. Run %2 in a terminal and sign in").arg(name).arg(program);
            case "unsupported":
                return Tr.tr("%1 reported no limits").arg(name);
            default:
                return Tr.tr("Couldn't ask %1").arg(name);
            }
        }

        function take(state: var): void {
            windows = state.windows;
            checkedMs = state.checkedMs;
            error = state.error;
            failures = state.failures;
            root.nowS = Date.now() / 1000;
        }

        function ask(): void {
            if (!active || asker.running)
                return;
            due.stop();
            askedMs = Date.now();
            pending = true;
            asker.running = true;
        }

        function answered(line: string): void {
            if (!pending) {
                plan();
                return;
            }
            pending = false;
            take(Limits.after(service, Limits.parse(line), Date.now()));
            plan();
        }

        // The next time it is asked by itself
        function plan(): void {
            due.stop();
            if (!active || asker.running || root.held || error === "notInstalled")
                return;
            due.interval = Limits.wait(Date.now(), Math.max(checkedMs, askedMs), failures, Math.max(5, root.options.refreshMin), root.firstWait);
            due.start();
        }

        onActiveChanged: {
            if (!active) {
                pending = false;
                asker.running = false; // (the script ends the program with it)
                // Whoever turns it on again wants it asked soon: they may just have installed it or signed in. Numbers
                // that are there keep their time
                error = "";
                failures = 0;
                askedMs = checkedMs;
            }
            plan();
        }
        Component.onCompleted: plan()

        Connections {
            function onHeldChanged(): void {
                service.plan();
            }

            target: root
        }

        Connections {
            function onRefreshMinChanged(): void {
                service.plan();
            }

            target: root.options
        }

        Timer {
            id: due

            onTriggered: service.ask()
        }

        Process {
            id: asker

            command: ["python3", "-I", Quickshell.shellPath("scripts/caelestia4/ai-limits.py"), service.program]
            stdout: StdioCollector {
                id: said
            }
            onExited: service.answered(said.text)
            // After onExited, and also where it couldn't start at all
            onRunningChanged: {
                if (!running)
                    Qt.callLater(() => {
                        if (service?.pending && !asker.running)
                            service.answered("");
                    });
            }
        }
    }
}
