pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.caelestia.adapters
import qs.modules.caelestia.bar.components as Bar
import qs.modules.caelestia.bar.popouts as Pop
import qs.modules.caelestia.nexus as Nexus
import qs.modules.common as E4C
import "modules/caelestia/nexus/pages/panels" as Panels

// caelestia4: see run.sh. Each step waits until what it looks at is so (20 s at most), then the next one starts. One that
// checks that nothing happens gives it `quiet` ticks to happen in
ShellRoot {
    id: root

    readonly property var limits: E4C.Config.options.ai.limits
    property int fails: 0
    property int step: 0
    property int ticks: 0
    property var pressed: null // Nexus' button, once pressed
    property var said: [] // what it said from then on

    function check(what: string, ok: bool, more: var): void {
        console.log(ok ? "ok:" : "FAIL:", what, ok ? "" : `(${JSON.stringify(more ?? null)})`);
        if (!ok)
            fails++;
    }
    function find(item: var, test: var): var {
        for (const k of item?.children ?? []) {
            const hit = test(k) ? k : root.find(k, test);
            if (hit)
                return hit;
        }
        return null;
    }
    function all(item: var, test: var): var {
        const out = [];
        root.find(item, i => {
            if (test(i))
                out.push(i);
            return false;
        });
        return out;
    }
    // "claude codex" and so on, every run so far
    function runs(): string {
        runsFile.reload();
        runsFile.waitForJob();
        return runsFile.text().trim().split("\n").sort().join(" ");
    }
    function icon(): var {
        return root.find(icons, i => i.objectName === "barAiLimits");
    }
    function shown(): string {
        const i = root.icon();
        return i?.implicitHeight > 0 ? root.all(i, t => typeof t.text === "string").map(t => t.text).join(" ") : "";
    }
    // Nexus' button for it: as in the popout
    function button(): var {
        return root.find(panel, i => i.icon === "refresh" && typeof i.keyClick === "function");
    }
    // The popout's texts that show, in order
    function lines(): var {
        return root.all(popout, t => typeof t.text === "string" && t.text && t.visible).map(t => t.text);
    }

    Connections {
        function onTextChanged(): void {
            root.said.push(root.pressed.text);
        }

        target: root.pressed
    }

    FileView {
        id: runsFile

        path: `${Quickshell.env("T_ANSWERS")}/runs`
        blockLoading: true
    }

    readonly property var steps: [
        {
            quiet: 10,
            until: () => E4C.Config.ready,
            then: () => {
                root.check("off by default: nothing is asked, and no icon", !root.limits.bar && root.runs() === "" && root.icon() && root.shown() === "", root.shown());
                AiLimits.firstWait = 0;
                root.limits.bar = true;
            }
        },
        {
            until: () => root.shown() === "data_usage 42%" && !AiLimits.asking,
            then: () => {
                root.check("on: both are asked once, and the bar shows the highest", root.runs() === "claude codex", root.runs());
                root.check("in the bar's own colour", Qt.colorEqual(root.icon().colour, icons.colour));
                popState.currentName = "ailimits";
                popState.hasCurrent = true;
            }
        },
        {
            quiet: 6,
            until: () => root.all(popout, i => i.objectName === "aiLimitBar").length === 7,
            then: () => {
                root.check("fresh numbers aren't asked for again when the popout opens", root.runs() === "claude codex", root.runs());
                const text = root.lines().join("|");
                root.check("the popout: each limit by its length, and the model it is for", text.startsWith("Claude|5-hour limit|42% used|Resets ") && text.includes("|Weekly limit (Fable)|3% used|Codex|") === false
                    && ["|Weekly limit|7% used|Resets ", "|Weekly limit (Fable)|3% used|Checked at ", "|Codex|Weekly limit|30% used|", "|1-day limit (Mini)|", "|5-day limits|", "|Limit|0% used|"].every(t => text.includes(t)), text);
                root.check("one that has reset isn't there", !text.includes("99%") && !text.includes("1-hour"));
                const bars = root.all(popout, i => i.objectName === "aiLimitBar");
                root.check("a screen reader gets the name, the percent and the reset", bars[0].Accessible.name === "Claude, 5-hour limit" && bars[0].Accessible.description.startsWith("42% used. Resets "), bars[0].Accessible.description);
                root.check("the mark: half of the 5 hours are over", Math.abs(bars[0].pace - 0.5) < 0.05 && bars[2].pace === -1, bars[0].pace);
                AiLimits.check();
                root.check("nor by Check now, right after", !AiLimits.asking);
                AiLimits.freshFor = 0;
                AiLimits.opened();
                AiLimits.opened();
            }
        },
        {
            quiet: 6,
            until: () => root.shown() === "data_usage 76%" && !AiLimits.asking,
            then: () => {
                root.check("opened twice, asked once", root.runs() === "claude claude codex codex", root.runs());
                root.check("from 75 % in the warning colour", Qt.colorEqual(root.icon().colour, Colours.palette.m3tertiary));
                const text = root.lines().join("|");
                root.check("one that fails keeps its last numbers, and says so", text.includes("|Codex|Weekly limit|30% used|") && text.includes("|Couldn't ask Codex. These are the last numbers|"), text);
                root.limits.codex = false;
                AiLimits.check();
            }
        },
        {
            quiet: 6,
            until: () => root.shown() === "data_usage 95%" && !AiLimits.asking,
            then: () => {
                root.check("Codex turned off: only Claude is asked, and only Claude shown", root.runs() === "claude claude claude codex codex" && !root.lines().includes("Codex"), root.runs());
                root.check("from 90 % in the error colour", Qt.colorEqual(root.icon().colour, Colours.palette.m3error));
                GlobalStates.claudeLimits = { limits: { fiveHour: { utilization: 0.12, resetsAt: Date.now() / 1000 + 600 }, sevenDay: null }, at: Date.now() };
            }
        },
        {
            quiet: 6,
            until: () => root.shown() === "data_usage 12%",
            then: () => {
                root.check("what a chat with Claude tells is taken without asking, a model's own limit stays", root.runs() === "claude claude claude codex codex" && root.lines().includes("Weekly limit (Fable)"), root.lines());
                E4C.Config.options.policies.ai = 2;
            }
        },
        {
            quiet: 10,
            until: () => root.shown() === "",
            then: () => {
                root.check("local models only: no icon, no popout, nothing asked", !popState.hasCurrent && !AiLimits.enabled);
                E4C.Config.options.policies.ai = 0;
            }
        },
        {
            quiet: 10,
            until: () => root.shown() === "",
            then: () => {
                root.check("nor with AI off", root.runs() === "claude claude claude codex codex", root.runs());
                E4C.Config.options.policies.ai = 1;
                AiLimits.check();
            }
        },
        {
            quiet: 6,
            until: () => AiLimits.problems.length > 0,
            then: () => {
                root.check("one that isn't installed: no icon, and Nexus can say why", root.shown() === "" && AiLimits.problems.join() === "claude is not installed", AiLimits.problems);
                root.check("it isn't looked for again by itself", root.runs() === "claude claude claude claude codex codex", root.runs());
                root.limits.claude = false;
                root.check("neither of them wanted: nothing to check in Nexus", !root.button().visible);
                root.limits.claude = true;
            }
        },
        {
            quiet: 10,
            until: () => AiLimits.problems.join() === "Couldn't ask Claude" && !AiLimits.asking,
            then: () => {
                root.check("turned off and on it is asked again, and a failure isn't repeated at once", root.runs() === "claude claude claude claude claude codex codex", root.runs());
                root.check("Nexus says why there is no icon", root.find(panel, i => i.label === "Couldn't ask Claude" && i.visible));
                root.limits.bar = false;
                root.check("off: neither the reason nor the button", !root.button().visible && !root.find(panel, i => i.label === "Couldn't ask Claude" && i.visible));
                root.limits.bar = true;
            }
        },
        {
            quiet: 10,
            until: () => root.shown() === "data_usage 51%" && !AiLimits.asking,
            then: () => {
                root.check("the whole setting off and on after a failure asks again too", root.runs().split(" claude").length === 6 && !AiLimits.problems.length, root.runs());
                root.check("Check now in Nexus", root.button().visible && root.button().text === "Check now" && !root.button().disabled);
                root.pressed = root.button();
                root.pressed.keyClick();
            }
        },
        {
            until: () => root.shown() === "data_usage 52%" && !AiLimits.asking,
            then: () => root.check("asks, and says so meanwhile", root.said.join() === "Checking…,Check now", root.said)
        }
    ]

    FloatingWindow {
        implicitWidth: 1000
        implicitHeight: 900

        Pop.PopoutState {
            id: popState
        }

        Bar.StatusIcons {
            id: icons
        }

        Nexus.NexusState {
            id: nexus
        }

        Panels.AssistantPanel {
            id: panel

            x: 300
            width: 700
            height: 900
            nState: nexus
        }

        // As Content.qml: made once its name comes up, and it stays
        Loader {
            id: popout

            x: 100
            active: popState.currentName === "ailimits"
            sourceComponent: Pop.AiLimitsPopout {
                popouts: popState
            }
        }
    }

    Timer {
        property int calm: 0

        running: true
        repeat: true
        interval: 50
        // A made-up key or click lets other events in, this timer's too: never a step inside a step
        property bool inStep: false
        onTriggered: {
            if (inStep)
                return;
            inStep = true;
            try {
                turn();
            } finally {
                inStep = false;
            }
        }
        function turn(): void {
            const s = root.steps[root.step];
            root.ticks++;
            if (!s.until()) {
                calm = 0;
                if (root.ticks < 400)
                    return;
                root.check(`step ${root.step}: bar "${root.shown()}", runs "${root.runs()}", ${root.lines().join("|")}`, false);
            } else {
                if (calm++ < (s.quiet ?? 0))
                    return;
                calm = 0;
                s.then();
                root.step++;
                root.ticks = 0;
                if (root.step < root.steps.length)
                    return;
            }
            running = false;
            console.log(`LIMITS DONE fails=${root.fails}`);
            Qt.quit();
        }
    }
}
