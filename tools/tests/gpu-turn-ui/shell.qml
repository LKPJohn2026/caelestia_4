pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.caelestia
import qs.modules.caelestia.adapters
import qs.modules.caelestia.nexus as Nexus
import qs.modules.common as E4C
import "modules/caelestia/nexus/pages" as Pages

// caelestia4: see run.sh. Each step waits until what it looks at is so (20 s at most), then the next one starts. One that
// checks that nothing happens gives it `quiet` ticks to happen in. T_CASE "started": only what the shell asks of systemd
// when it starts with the switch already on
ShellRoot {
    id: root

    readonly property var games: E4C.Config.options.caelestia.games
    readonly property string dir: Quickshell.env("T_DIR")
    readonly property string stateFile: `${Quickshell.env("XDG_RUNTIME_DIR")}/caelestia4/gpu-turn/state.json`
    readonly property string unit: "caelestia4-gpu-turn.service"
    property int fails: 0
    property int step: 0
    property int ticks: 0
    property real marked: 0
    property color quietColour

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
    // What systemctl was asked so far, one request a line
    function asked(): var {
        log.reload();
        log.waitForJob();
        return log.text().trim().split("\n").filter(l => l);
    }
    function sh(script: string): void {
        tool.exec(["sh", "-c", script]);
    }
    // The watcher's file, written as the watcher does: by rename
    function put(text: string): void {
        tool.exec(["sh", "-c", 'mkdir -p "${1%/*}" && printf %s "$2" >"$1.new" && mv "$1.new" "$1"', "sh", root.stateFile, text]);
    }
    function state(more: var, age: var): string {
        return JSON.stringify(Object.assign({
            v: 1,
            at: Date.now() / 1000 - (age ?? 0),
            holder: null,
            heavy: [],
            waiting: [],
            ollama: "open",
            fans: {
                state: "off",
                gpu: [0, 2],
                board: [0, 3],
                why: ""
            }
        }, more ?? {}));
    }
    function job(name: string, kind: string): var {
        return {
            job: "j",
            name: name,
            kind: kind,
            server: null,
            since: 1,
            run: null,
            pid: 1,
            start: 1,
            by: "watch"
        };
    }
    function fansState(s: string, why: string): var {
        return {
            fans: {
                state: s,
                gpu: [2, 2],
                board: [0, 3],
                why: why
            }
        };
    }
    function row(id: string): var {
        return root.find(page.item, i => i.setting === id);
    }
    readonly property var card: page.item ? root.find(page.item, i => i.label === "Graphics card" && typeof i.subtext === "string") : null

    FileView {
        id: log

        path: `${root.dir}/systemctl.log`
        blockLoading: true
        printErrors: false
    }

    Process {
        id: tool
    }

    OneHeavyApp {}

    readonly property var started: [
        {
            quiet: 10,
            until: () => E4C.Config.ready && root.asked().length > 0,
            then: () => root.check("a shell that starts with the switch on asks for the watcher's start, and for nothing else", root.asked().join("|") === `--user --no-block start ${root.unit}`, root.asked())
        }
    ]

    readonly property var whole: [
        {
            quiet: 10,
            until: () => E4C.Config.ready && page.item && root.asked().length > 0,
            then: () => {
                root.check("both switches are off by default", root.games.oneHeavyApp === false && root.games.fansFull === false);
                root.check("off at the start: the watcher is stopped, once", root.asked().join("|") === `--user --no-block stop ${root.unit}`, root.asked());
                root.check("the page has both switches and the row, which is hidden", root.row("e4:caelestia.games.oneHeavyApp") && root.row("e4:caelestia.games.fansFull") && root.card && !root.card.visible);
                root.check("the fans' switch needs the first one", root.row("e4:caelestia.games.fansFull").link.blocked === true);
                root.check("off: a state file that is there isn't read", GpuTurn.shown === 1 && !GpuTurn.watching && GpuTurn.state === null);
                root.sh('rm -rf "$XDG_RUNTIME_DIR/caelestia4"');
            }
        },
        {
            // (Gone before the switch is turned on: that state is new, and one look at it would end the wait below)
            until: () => !tool.running,
            then: () => root.row("e4:caelestia.games.oneHeavyApp").keyToggle()
        },
        {
            quiet: 10,
            until: () => root.games.oneHeavyApp && root.asked().length === 2,
            then: () => {
                root.check("the switch on the page turns it on: the watcher is started", root.asked()[1] === `--user --no-block start ${root.unit}`, root.asked());
                // The watcher writes its first state seconds after its start: no alarm in that time
                root.check("no state file yet, just turned on: the row says nothing, and not in the colour of an error", GpuTurn.watching && !GpuTurn.running && GpuTurn.starting && root.card.visible && root.card.subtext === "", root.card.subtext);
                root.check("10 seconds are given for the first state", GpuTurn.startSeconds === 10);
                root.quietColour = root.card.iconColour;
                root.check("the fans' switch can be used now", root.row("e4:caelestia.games.fansFull").link.blocked === false);
                root.check("15 seconds make a state old", GpuTurn.staleSeconds === 15);
                root.put(root.state());
            }
        },
        {
            until: () => GpuTurn.running,
            then: () => {
                root.check("a state that comes later, in a folder that wasn't there: nothing heavy", root.card.subtext === "Nothing heavy is running", root.card.subtext);
                root.check("the row's colour is the one it had while it waited for the first state", !GpuTurn.starting && Qt.colorEqual(root.card.iconColour, root.quietColour), root.card.iconColour);
                root.marked = Date.now();
                root.put(root.state({
                    holder: root.job("Elden <b>Ring</b> &amp;\n\u0007x " + "y".repeat(80), "game"),
                    heavy: [root.job("ignored: the holder is named", "game")],
                    waiting: ["ComfyUI"]
                }));
            }
        },
        {
            until: () => GpuTurn.waiting.length === 1,
            then: () => {
                const name = "Elden <b>Ring</b> &amp; x " + "y".repeat(34);
                root.check("who has the card and who waits; a name is one line of 60 characters, shown as it is", name.length === 60 && root.card.subtext === `${name} is using it, ComfyUI is waiting`, root.card.subtext);
                // (The timer only reads again when the state is 6 seconds old, and looks every 3)
                root.check("a new state is seen through the watch on the file, not at the timer's next look", Date.now() - root.marked < 1500, Date.now() - root.marked);
                root.put(root.state({
                    heavy: [root.job("llama-server", "ai"), root.job("second", "ai")]
                }));
            }
        },
        {
            until: () => GpuTurn.user === "llama-server",
            then: () => {
                root.check("no holder yet: the oldest heavy app is named", root.card.subtext === "llama-server is using it", root.card.subtext);
                root.put(root.state(Object.assign({
                    holder: root.job("llama-server", "ai")
                }, root.fansState("full", ""))));
                root.row("e4:caelestia.games.fansFull").keyToggle();
            }
        },
        {
            until: () => root.games.fansFull && GpuTurn.fans === "full",
            then: () => {
                root.check("the second switch adds the fans' line", root.card.subtext === "llama-server is using it\nFans: full speed", root.card.subtext);
                root.put(root.state(root.fansState("not-set-up", "")));
            }
        },
        {
            until: () => GpuTurn.fans === "not-set-up",
            then: () => {
                root.check("no root part: the row gives the command to set it up", root.card.subtext === "Nothing heavy is running\nFans: not set up. Run once: sudo tools/fans-full-setup.sh enable", root.card.subtext);
                root.put(root.state(root.fansState("partial", "driver")));
            }
        },
        {
            until: () => GpuTurn.fans === "partial",
            then: () => {
                root.check("the board's fans left alone", GpuTurn.fansText === "Fans: only the graphics card's. The fan driver doesn't know this board yet", GpuTurn.fansText);
                root.put(root.state(root.fansState("partial", "refused")));
            }
        },
        {
            until: () => GpuTurn.state?.fans.why === "refused",
            then: () => {
                root.check("a fan that should have gone up and didn't", GpuTurn.fansText === "Fans: couldn't be set", GpuTurn.fansText);
                root.put(root.state(root.fansState("failed", "")));
            }
        },
        {
            until: () => GpuTurn.fans === "failed",
            then: () => {
                root.check("failed", GpuTurn.fansText === "Fans: couldn't be set", GpuTurn.fansText);
                root.put(root.state(root.fansState("soon", "")));
            }
        },
        {
            until: () => GpuTurn.fans === "soon",
            then: () => {
                root.check("nothing heavy yet and no stamp of the root part: not set up, before the first heavy app says so", GpuTurn.fansText.startsWith("Fans: not set up."), GpuTurn.fansText);
                root.sh('mkdir -p "${T_STAMP%/*}" && : >"$T_STAMP"');
            }
        },
        {
            until: () => !GpuTurn.fansMissing,
            then: () => {
                root.check("set up meanwhile: seen without opening the page again, and the fans are normal", GpuTurn.fansText === "Fans: normal", GpuTurn.fansText);
                root.put("{\"v\":1,\"at\":");
            }
        },
        {
            until: () => GpuTurn.state === null,
            then: () => {
                root.check("half a file is no state", !GpuTurn.running && root.card.subtext === "The watcher isn't running: nothing is held back", root.card.subtext);
                root.check("that is said at once, in the colour of an error: the watcher had written since the switch was turned on", !GpuTurn.starting && !Qt.colorEqual(root.card.iconColour, root.quietColour), root.card.iconColour);
                const bad = [root.state({ v: 2 }), root.state({ at: "now" }), root.state({ heavy: {} }), root.state({ heavy: [3] }), root.state({ waiting: "x" }), root.state({ waiting: [7] }), root.state({ holder: 3 }), root.state({ holder: [] }), root.state({ fans: null }),
                    root.state(root.fansState("slow", "")), "[]", "null", "7", ""];
                root.check("nor is one with a part that isn't as agreed", bad.every(t => GpuTurn.parse(t) === null), bad.filter(t => GpuTurn.parse(t) !== null));
                root.check("one from the watcher is", GpuTurn.parse(root.state({ holder: root.job("a", "ai") }))?.holder.name === "a");
                const unnamed = GpuTurn.parse(root.state({ holder: {}, heavy: [{ name: 5 }], waiting: ["\n"] }));
                root.check("an app without a name is still an app", unnamed?.holder.name === "?" && unnamed.heavy[0].name === "?" && unnamed.waiting[0] === "?", unnamed);
                root.put(root.state({}, 60));
            }
        },
        {
            quiet: 4,
            until: () => GpuTurn.state !== null,
            then: () => {
                root.check("a state from a minute ago: the watcher isn't running", !GpuTurn.running && root.card.subtext === "The watcher isn't running: nothing is held back", root.card.subtext);
                GpuTurn.staleSeconds = 2;
                root.put(root.state());
            }
        },
        {
            until: () => GpuTurn.running,
            then: () => root.marked = Date.now()
        },
        {
            // Nothing writes any more: it gets old by the clock alone
            until: () => !GpuTurn.running,
            then: () => {
                root.check("a watcher that stops writing is seen, with no change of the file", GpuTurn.state !== null && Date.now() - root.marked >= 1000, Date.now() - root.marked);
                GpuTurn.staleSeconds = 15;
                page.active = false;
            }
        },
        {
            quiet: 4,
            until: () => GpuTurn.shown === 0,
            then: () => {
                root.check("the page closed: nothing is read", !GpuTurn.watching && GpuTurn.state === null);
                root.put(root.state());
            }
        },
        {
            quiet: 80,
            until: () => true,
            then: () => {
                root.check("for 4 seconds, with a new state there", GpuTurn.state === null);
                root.check("the switch and the watcher don't depend on the page", root.asked().length === 2 && root.games.oneHeavyApp, root.asked());
                page.active = true;
            }
        },
        {
            until: () => GpuTurn.running,
            then: () => {
                root.check("opened again: read again", GpuTurn.shown === 1);
                root.games.oneHeavyApp = false;
            }
        },
        {
            quiet: 10,
            until: () => root.asked().length === 3,
            then: () => {
                root.check("the switch off: the watcher is stopped", root.asked()[2] === `--user --no-block stop ${root.unit}`, root.asked());
                root.check("the row goes, and with it the reading", !root.card.visible && !GpuTurn.watching && GpuTurn.state === null);
                root.check("the fans' switch is held back again", root.row("e4:caelestia.games.fansFull").link.blocked === true);
                // systemctl takes its time from here on
                root.sh(': >"$T_DIR/slow"');
            }
        },
        {
            until: () => !tool.running,
            then: () => {
                root.games.oneHeavyApp = true;
                root.games.oneHeavyApp = false;
                root.games.oneHeavyApp = true;
            }
        },
        {
            quiet: 30,
            until: () => root.asked().length >= 4,
            then: () => {
                const all = root.asked();
                root.check("flipped three times at once: it ends as it was left, on", all[all.length - 1] === `--user --no-block start ${root.unit}`, all);
                root.check("and nothing is asked twice in a row", all.every((l, i) => i === 0 || l !== all[i - 1]), all);
                root.games.oneHeavyApp = false;
            }
        },
        {
            quiet: 20,
            until: () => root.asked()[root.asked().length - 1].includes(" stop "),
            then: () => {
                root.marked = root.asked().length;
                // No such unit: the user's systemd refuses
                root.sh('rm "$T_DIR/slow"; : >"$T_DIR/fail"; rm -rf "$XDG_RUNTIME_DIR/caelestia4"');
            }
        },
        {
            until: () => !tool.running,
            then: () => {
                GpuTurn.startSeconds = 8;
                root.games.oneHeavyApp = true;
            }
        },
        {
            quiet: 40,
            until: () => root.asked().length > root.marked,
            then: () => {
                root.check("a start that fails is asked once, not again and again", root.asked().length === root.marked + 1, root.asked());
                root.check("turned on again: the row waits for a first state again", GpuTurn.starting && root.card.subtext === "", root.card.subtext);
            }
        },
        {
            until: () => !GpuTurn.starting,
            then: () => {
                root.check("no state in the time given: the row says that nothing is held back, in the colour of an error", root.games.oneHeavyApp && root.card.visible && root.card.subtext.startsWith("The watcher isn't running: nothing is held back") && !Qt.colorEqual(root.card.iconColour, root.quietColour), root.card.subtext);
                root.check("and the shell goes on", GpuTurn.state === null && !GpuTurn.running);
                root.games.oneHeavyApp = false;
            }
        },
        {
            quiet: 10,
            until: () => root.asked().length === root.marked + 2,
            then: () => root.check("off again: stopped, whatever the start said", root.asked()[root.marked + 1].includes(" stop "), root.asked())
        }
    ]

    readonly property var steps: Quickshell.env("T_CASE") === "started" ? started : whole

    FloatingWindow {
        implicitWidth: 800
        implicitHeight: 1400

        Nexus.NexusState {
            id: nexus
        }

        Loader {
            id: page

            width: 800
            height: 1400
            sourceComponent: Pages.PowerPage {
                nState: nexus
            }
        }
    }

    Timer {
        property int calm: 0
        // A made-up key lets other events in, this timer's too: never a step inside a step
        property bool inStep: false

        running: true
        repeat: true
        interval: 50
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
                root.check(`step ${root.step}: asked ${root.asked().join("|")}; state ${JSON.stringify(GpuTurn.state)}; row "${root.card?.subtext}"`, false);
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
            console.log(`GPUTURN DONE fails=${root.fails}`);
            Qt.quit();
        }
    }
}
