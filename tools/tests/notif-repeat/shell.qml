import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.modules.caelestia.adapters
import qs.modules.common as E4C

// Test-only (run.sh): each step runs one gdbus call (or none), and is checked once that has ended and `until` holds
ShellRoot {
    id: root

    property int failures: 0
    property int at: -1
    property bool answered
    property bool started
    property int lastId // what Notify gave the newest one
    property string signals // what the bus said, a line for each signal
    property string saved // notifs.json as it is on disk
    property var kept: ({}) // what one step leaves for the next ones

    function check(ok: bool, what: string): void {
        console.log((ok ? "PASS " : "FAIL ") + what);
        if (!ok)
            failures++;
    }

    function cards(summary: string): var {
        return Notifs.list.filter(n => n.summary === summary);
    }

    function call(method: string, args: var): var {
        return ["gdbus", "call", "--session", "--dest", "org.freedesktop.Notifications", "--object-path", "/org/freedesktop/Notifications", "--method", `org.freedesktop.Notifications.${method}`, "--", ...args];
    }

    // One that never expires by itself during the test
    function send(summary: string, more: var): var {
        const o = Object.assign({
            app: "demo",
            body: "b",
            icon: "",
            actions: "[]",
            hints: "{}"
        }, more ?? {});
        return call("Notify", [o.app, "0", o.icon, summary, o.body, o.actions, o.hints, "100000"]);
    }

    function closedAs(id: int, reason: int): bool {
        return new RegExp(`NotificationClosed \\((uint32 )?${id}, (uint32 )?${reason}\\)`).test(signals);
    }

    readonly property var steps: [
        {
            run: () => send("same"),
            check: () => {
                kept.card = cards("same")[0];
                kept.first = lastId;
                check(kept.card.repeats === 1 && kept.card.whenStr === kept.card.timeStr && kept.card.popup, "one notification has no count");
            }
        },
        { run: () => send("other") },
        {
            run: () => send("same"),
            check: () => check(!signals.includes("NotificationClosed"), "the older one isn't ended: its app isn't told that it was seen")
        },
        {
            run: () => send("same"),
            check: () => {
                const c = cards("same");
                check(c.length === 1 && c[0] === kept.card, "three times the same: still the first card");
                check(c[0].repeats === 3 && c[0].countStr === "×3" && c[0].whenStr === `${c[0].timeStr} ×3`, `it counts them: ${c[0].whenStr}`);
                check(Notifs.list[0] === c[0] && Notifs.popups.filter(n => n.summary === "same").length === 1, "it is the newest again, with one popup");
                check(c[0].notificationId === String(lastId), "it goes by the newest one's id");
            }
        },
        {
            until: () => /"summary":"same"[^}]*"repeats":3/.test(saved),
            check: () => check(true, "the history file has the count")
        },
        // Not the same
        { run: () => send("same", { body: "another" }) },
        { run: () => send("same", { app: "demo2" }) },
        { run: () => send("same", { icon: "folder" }) },
        { run: () => send("same", { hints: "{'urgency': <byte 2>}" }) },
        { run: () => send("same", { hints: "{'transient': <true>}" }) },
        { run: () => send("same", { actions: "['open', 'Open']" }) },
        {
            run: () => send("same", { actions: "['open', 'Show']" }),
            check: () => {
                check(cards("same").length === 8 && kept.card.repeats === 3, "another text, app, icon, urgency, kind or button is another notification");
                for (const n of cards("same"))
                    n.close();
            }
        },
        // Only the progress differs
        { run: () => send("progress", { hints: "{'value': <10>}" }) },
        {
            run: () => send("progress", { hints: "{'value': <20>}" }),
            check: () => check(cards("progress").length === 1 && cards("progress")[0].hints.value === 20, "a new progress value updates the card")
        },
        // Age: the clock isn't waited for, the card is made older
        {
            run: () => {
                cards("progress")[0].time = new Date(Date.now() - 11 * 60000);
                return send("progress", { hints: "{'value': <30>}" });
            },
            check: () => check(cards("progress").length === 2, "after 10 minutes it is a new one")
        },
        // Buttons
        { run: () => send("button", { actions: "['open', 'Open']" }) },
        {
            run: () => send("button", { actions: "['open', 'Open']" }),
            check: () => {
                kept.id = lastId;
                check(cards("button")[0].repeats === 2, "with the same buttons it is a repeat");
                cards("button")[0].actions[0].invoke();
            }
        },
        {
            until: () => signals.includes("ActionInvoked") && closedAs(kept.id, 2),
            check: () => {
                check(new RegExp(`ActionInvoked \\((uint32 )?${kept.id}, 'open'\\)`).test(signals) && signals.split("ActionInvoked").length === 2, "a button answers the newest one, once");
                check(cards("button").length === 0, "and takes the card away");
            }
        },
        // The app takes its notification back
        {
            run: () => send("taken back", { actions: "['open', 'Open']" }),
            check: () => kept.first = lastId
        },
        {
            run: () => send("taken back", { actions: "['open', 'Open']" }),
            check: () => kept.id = lastId
        },
        {
            run: () => call("CloseNotification", [String(kept.first)]),
            until: () => closedAs(kept.first, 3),
            check: () => {
                const n = cards("taken back")[0];
                check(n?.repeats === 1 && n.popup && n.notificationId === String(kept.id), "taking back the older one leaves the newest, counted once less");
            }
        },
        {
            run: () => send("taken back", { actions: "['open', 'Open']" }),
            check: () => {
                kept.first = kept.id;
                kept.id = lastId;
                check(cards("taken back")[0].repeats === 2, "and it counts on");
                cards("taken back")[0].time = new Date(Date.now() + 1000); // so the two times differ
            }
        },
        {
            run: () => call("CloseNotification", [String(kept.id)]),
            until: () => closedAs(kept.id, 3),
            check: () => {
                const n = cards("taken back")[0];
                check(n?.repeats === 1 && !n.popup && Notifs.history.includes(n) && n.time <= new Date(), "taking back the newest one leaves the one before it in the history, with its time");
                n.actions[0].invoke();
            }
        },
        {
            until: () => signals.includes(`ActionInvoked (uint32 ${kept.first},`) && closedAs(kept.first, 2),
            check: () => check(cards("taken back").length === 0, "whose button still works")
        },
        // A chat read on the phone: its app takes back all of them
        { run: () => send("read"), check: () => kept.ids = [lastId] },
        { run: () => send("read"), check: () => kept.ids.push(lastId) },
        { run: () => send("read"), check: () => kept.ids.push(lastId) },
        { run: () => call("CloseNotification", [String(kept.ids[0])]) },
        { run: () => call("CloseNotification", [String(kept.ids[2])]) },
        {
            run: () => call("CloseNotification", [String(kept.ids[1])]),
            until: () => kept.ids.every(id => closedAs(id, 3)),
            check: () => check(cards("read").length === 0, "all of them taken back: the card goes")
        },
        // Closing the card is closing all of them
        { run: () => send("seen"), check: () => kept.ids = [lastId] },
        {
            run: () => send("seen"),
            check: () => {
                kept.ids.push(lastId);
                cards("seen")[0].close();
            }
        },
        {
            until: () => kept.ids.every(id => closedAs(id, 2)),
            check: () => check(cards("seen").length === 0, "closing the card dismisses each of them")
        },
        // An older one that gets other words
        { run: () => send("reworded"), check: () => kept.first = lastId },
        { run: () => send("reworded") },
        {
            run: () => call("Notify", ["demo", String(kept.first), "", "reworded", "new words", "[]", "{}", "100000"]),
            check: () => {
                const c = cards("reworded");
                check(lastId === kept.first && c.length === 2 && c.every(n => n.repeats === 1), "an older one with new words has a card of its own");
                check(c[0].body === "new words" && c[0].notificationId === String(kept.first) && c[1].body === "b", "which says them");
            }
        },
        // An app that never stops
        {
            run: () => send("endless"),
            check: () => {
                kept.first = lastId;
                cards("endless")[0].earlierLimit = 1;
            }
        },
        { run: () => send("endless") },
        {
            run: () => send("endless"),
            until: () => closedAs(kept.first, 1),
            check: () => check(cards("endless")[0].repeats === 3 && cards("endless")[0].earlier.length === 1, "past the limit the oldest expires, and still counts")
        },
        {
            run: () => send("taken back once"),
            check: () => kept.id = lastId
        },
        {
            run: () => call("CloseNotification", [String(kept.id)]),
            until: () => closedAs(kept.id, 3),
            check: () => check(cards("taken back once").length === 0, "one that came once goes, as before")
        },
        // The popup's timer
        { run: () => send("held") },
        {
            run: () => {
                cards("held")[0].timer.stop(); // as the pointer on it does
                return send("held");
            },
            check: () => {
                const n = cards("held")[0];
                check(n.repeats === 2 && n.popup && !n.timer.running, "a popup held by the pointer stays held");
                n.popup = false;
            }
        },
        {
            run: () => send("held"),
            check: () => {
                const n = cards("held")[0];
                check(n.repeats === 3 && n.popup && n.timer.running, "one that had gone down comes up again, with its timer");
                Notifs.dnd = true;
            }
        },
        // Do not disturb
        { run: () => send("quiet") },
        {
            run: () => send("quiet"),
            check: () => check(cards("quiet")[0].repeats === 2 && !cards("quiet")[0].popup, "Do not disturb: counted, no popup")
        },
        {
            run: () => send("urgent", { hints: "{'urgency': <byte 2>}" }),
            check: () => cards("urgent")[0].popup = false
        },
        {
            run: () => send("urgent", { hints: "{'urgency': <byte 2>}" }),
            check: () => {
                check(cards("urgent")[0].repeats === 2 && cards("urgent")[0].popup, "Do not disturb: an urgent one pops up again");
                Notifs.dnd = false;
            }
        },
        // The shell's own with a button are found by their ids
        { run: () => send("own", { app: "caelestia4", actions: "['show', 'Show in folder']" }) },
        {
            run: () => send("own", { app: "caelestia4", actions: "['show', 'Show in folder']" }),
            check: () => check(cards("own").length === 2, "the shell's own with a button stay apart")
        },
        { run: () => send("", { body: "" }) },
        {
            run: () => send("", { body: "" }),
            check: () => check(cards("").length === 2, "two without any text stay apart")
        },
        // The saved history
        {
            run: () => {
                check(cards("old file")[0].repeats === 1 && cards("counted")[0].repeats === 4, "the count is read from the history, and missing in an old file is 1");
                cards("counted")[0].time = new Date();
                return send("counted");
            },
            check: () => {
                kept.id = lastId;
                check(cards("counted").length === 1 && cards("counted")[0].repeats === 5 && cards("counted")[0].popup, "a saved one counts on");
            }
        },
        {
            run: () => call("CloseNotification", [String(kept.id)]),
            until: () => /"summary":"counted"[^}]*"repeats":4/.test(saved),
            check: () => {
                const n = cards("counted")[0];
                check(n?.repeats === 4 && !n.popup && n.actions.length === 0, "and is what it was when the new one is taken back, in the file, too");
            }
        },
        // How a card is drawn outlives a restart, and no other hint does
        {
            run: () => send("plain", { hints: "{'x-caelestia4-plain': <true>, 'x-caelestia4-no-copy': <true>, 'value': <5>, 'x-other': <true>}" }),
            until: () => /"summary":"plain"/.test(saved),
            check: () => {
                check(JSON.stringify(JSON.parse(saved).find(n => n.summary === "plain").hints) === '{"x-caelestia4-plain":true,"x-caelestia4-no-copy":true}', "the history file has the hints for plain text and no Copy icon alone");
                check(!("hints" in JSON.parse(saved).find(n => n.summary === "quiet")), "and none for a card without it");
                check(cards("drawn plain")[0].hints["x-caelestia4-plain"] === true, "it is read from there");
            }
        },
        // Switched off
        {
            run: () => {
                E4C.Config.options.notifications.mergeRepeated = false;
                return send("quiet");
            },
            check: () => check(cards("quiet").length === 2, "switched off: each has a card")
        }
    ]

    function next(): void {
        at++;
        if (at >= steps.length) {
            console.log("REPEAT DONE", failures);
            Qt.quit();
            return;
        }
        const argv = steps[at].run ? steps[at].run() : null;
        answered = !argv;
        if (argv)
            caller.exec(argv);
        else
            goOn();
    }

    // Asked again whenever something came
    function goOn(): void {
        if (at < 0 || at >= steps.length || !answered || (steps[at].until && !steps[at].until()))
            return;
        answered = false;
        if (steps[at].check)
            steps[at].check();
        Qt.callLater(next);
    }

    function start(): void {
        if (started || !Notifs.loaded || !signals.includes("is owned by"))
            return;
        started = true;
        GlobalConfig.utilities.toasts.dndChanged = false;
        next();
    }

    Connections {
        target: Notifs
        function onLoadedChanged(): void {
            root.start();
        }
    }

    Process {
        id: caller

        stdout: StdioCollector {
            id: answer
        }
        onExited: {
            root.lastId = Number(/uint32 (\d+)/.exec(answer.text)?.[1] ?? root.lastId);
            root.answered = true;
            root.goOn();
        }
    }

    Process {
        running: true
        command: ["gdbus", "monitor", "--session", "--dest", "org.freedesktop.Notifications"]
        stdout: SplitParser {
            onRead: line => {
                root.signals += line + "\n";
                root.start();
                root.goOn();
            }
        }
    }

    FileView {
        path: Quickshell.env("XDG_STATE_HOME") + "/caelestia/notifs.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            root.saved = text();
            root.goOn();
        }
    }
}
