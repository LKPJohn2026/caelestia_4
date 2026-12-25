// caelestia4: the bar's workspaces against a fake Hyprland 0.57 (fake_hypr.py): numbered workspaces 1, 2 and 4 and two
// special ones, special:comms (one window, shown) and special:magic (two), with no id as on 0.57. The real Hypr
// adapter and the real bar components (Workspaces with its SpecialWorkspaces), built offscreen in a window and clicked
// for real with QtTest's TestEvent. Checks: the adapter's helpers; each special row has only its own windows (upstream
// #2261); a click on magic, which is not the first special Hypr lists, shows magic (#2235); the numbered rows go by
// address, with and without the unoccupied ones, gap markers only between non-consecutive numbers, and a click on one
// focuses it. run.sh checks the dispatches the fake got. Prints PASS/FAIL lines and "WSADDR DONE fails=N".
// The settle waits (1.5 s) let the bar's async loaders and scale animations finish before a click. Run by run.sh
import QtQuick
import QtTest
import Quickshell
import Caelestia.Config
import qs.modules.caelestia.adapters
import qs.modules.caelestia.bar.components.workspaces

ShellRoot {
    id: root

    property int fails: 0
    property int at: 0
    property real since: Date.now()
    property Item bar: null

    function check(ok, what) {
        console.log((ok ? "PASS " : "FAIL ") + what);
        if (!ok)
            root.fails += 1;
    }
    function find(item, test) {
        if (!item)
            return null;
        if (test(item))
            return item;
        for (const child of item.children) {
            const f = find(child, test);
            if (f)
                return f;
        }
        return null;
    }
    function findAll(item, test, out) {
        if (!item)
            return out;
        if (test(item))
            out.push(item);
        for (const child of item.children)
            findAll(child, test, out);
        return out;
    }
    function specials() {
        return find(root.bar, x => x.hasOwnProperty("activeSpecialAddress"));
    }
    // The delegates of a LazyListView, by index
    function rows(owner, count) {
        const view = find(owner, x => x.hasOwnProperty("itemAtIndex") && x.hasOwnProperty("itemsDirty"));
        const out = [];
        for (let i = 0; i < count; i++)
            out.push(view?.itemAtIndex(i) ?? null);
        return out;
    }
    // A real click (press and release through the window) 20 px into a row: a row's own height is 0, its list
    // lays it out (LazyListView), and the bar's MouseArea finds the row under the point
    function click(item) {
        const p = item.mapToItem(win.contentItem, item.width / 2, 20);
        root.check(events.mouseClick(win.contentItem, p.x, p.y, Qt.LeftButton, Qt.NoModifier, -1), `click at ${Math.round(p.x)},${Math.round(p.y)} delivered`);
    }
    function mark(name) {
        // A dispatch the fake only logs, so run.sh can tell which dispatches each step made
        Hypr.dispatch(`hl.dsp.no_op("${name}")`);
    }

    TestEvent {
        id: events
    }

    FloatingWindow {
        id: win

        implicitWidth: 200
        implicitHeight: 800
        visible: true
    }

    Component {
        id: barComp

        Workspaces {
            screen: Quickshell.screens[0]
            fullscreen: false
            width: 40
            y: 50
        }
    }

    property var plan: [
        {
            name: "data",
            wait: () => Hypr.workspaces.values.length === 5 && Hypr.toplevels.values.length === 6 && Hypr.focusedMonitor !== null && Hypr.specialWorkspaceFor(Hypr.focusedMonitor) !== null,
            run: () => {
                const magic = Hypr.workspaceByAddress("special:magic");
                const comms = Hypr.workspaceByAddress("special:comms");
                root.check(magic !== null && magic.name === "special:magic", "workspaceByAddress finds a special by its address");
                root.check(Hypr.workspaceByAddress("4")?.name === "4", "workspaceByAddress finds a numbered one by its number");
                root.check(Hypr.workspaceByAddress("") === null && Hypr.workspaceByAddress("3") === null, "workspaceByAddress gives null for none or a missing one");
                root.check(Hypr.isSpecialWorkspace(magic) && !Hypr.isSpecialWorkspace(Hypr.workspaceByAddress("2")) && !Hypr.isSpecialWorkspace(null), "isSpecialWorkspace");
                root.check(Hypr.specialWorkspaceFor(Hypr.focusedMonitor) === comms && Hypr.focusedSpecialWorkspace === comms, "specialWorkspaceFor and focusedSpecialWorkspace give the shown special");
                root.check(Hypr.lastSpecialWorkspace === comms, "lastSpecialWorkspace is the shown special");
                root.check(Hypr.activeWsNumber === 2, `activeWsNumber is 2 (${Hypr.activeWsNumber})`);
                const counts = ["special:magic", "special:comms", "2", ""].map(a => Hypr.toplevelsForWs(a).length).join(",");
                root.check(counts === "2,1,1,0", `toplevelsForWs by address: magic, comms, 2, none (${counts})`);
                root.check(Hypr.luaString('a"b\\c\n') === '"a\\034b\\092c\\010"', `luaString escapes (${Hypr.luaString('a"b\\c\n')})`);
                root.mark("escape");
                Hypr.toggleSpecial('special:x"y');
                root.bar = barComp.createObject(win.contentItem);
            }
        },
        {
            name: "special rows",
            wait: () => Date.now() - root.since > 1500 && root.specials() !== null && root.rows(root.specials(), 2).every(r => r !== null && r.width > 0),
            run: () => {
                const sp = root.specials();
                root.check(root.bar.onSpecial, "the bar is on its special view");
                root.check(JSON.stringify(sp.wsAddresses) === '["special:comms","special:magic"]', `one row per special, sorted (${JSON.stringify(sp.wsAddresses)})`);
                const [comms, magic] = root.rows(sp, 2);
                root.check(comms.ws === "special:comms" && magic.ws === "special:magic", "each row has its own address");
                root.check(comms.toplevels.length === 1 && magic.toplevels.length === 2, `each row has only its own windows: comms ${comms.toplevels.length}, magic ${magic.toplevels.length} (#2261)`);
                root.check(comms.focused && !magic.focused, "only the shown special's row is focused");
                // Keyed on id every special was -1, and a click went to the first one Hypr lists: click another
                const first = Hypr.workspaces.values.find(w => Hypr.isSpecialWorkspace(w))?.address;
                root.check(first === "special:comms", `the clicked row (magic) is not the first special Hypr lists (${first})`);
                root.mark("click magic");
                root.click(magic);
            }
        },
        {
            name: "magic shown",
            wait: () => root.specials()?.activeSpecialAddress === "special:magic",
            run: () => {
                const [comms, magic] = root.rows(root.specials(), 2);
                root.check(magic.focused && !comms.focused, "a click on the magic row shows magic, not the first special (#2235)");
                root.check(Hypr.lastSpecialWorkspace?.address === "special:magic", "lastSpecialWorkspace follows the shown special");
                root.mark("click magic again");
                root.click(magic);
            }
        },
        {
            name: "no special",
            wait: () => !root.bar.onSpecial,
            run: () => {
                root.check(Hypr.focusedSpecialWorkspace === null, "no special shown: focusedSpecialWorkspace is null");
                root.check(Hypr.lastSpecialWorkspace?.address === "special:magic", "lastSpecialWorkspace stays on the last one shown");
                root.check(JSON.stringify(root.bar.wsAddresses) === '["1","2","3","4","5"]', `numbered rows by address, unoccupied shown (${JSON.stringify(root.bar.wsAddresses)})`);
                root.check(root.bar.activeWsAddress === "2" && root.bar.activeWsIdx === 1, "the active one is 2, the second row");
                const r = root.rows(root.bar, 5);
                root.check(r.map(x => x?.toplevels.length).join(",") === "1,1,0,1,0", `each numbered row has its windows (${r.map(x => x?.toplevels.length).join(",")})`);
                root.check(r[1].focused && r.filter(x => x.focused).length === 1, "only row 2 is focused");
                root.bar.Config.bar.workspaces.showUnoccupied = false;
            }
        },
        {
            name: "occupied only",
            wait: () => Date.now() - root.since > 1500 && root.specials() === null && JSON.stringify(root.bar.wsAddresses) === '["1","2","4"]' && root.rows(root.bar, 3).every(r => r !== null && r.ws !== "" && r.width > 0),
            run: () => {
                root.check(true, "occupied only: rows 1, 2 and 4, no special");
                const r = root.rows(root.bar, 3);
                root.check(r.map(x => x.ws).join(",") === "1,2,4", `the rows' addresses (${r.map(x => x.ws).join(",")})`);
                // Gap markers between rows whose numbers are not consecutive: only before 4
                const gaps = root.findAll(root.bar, x => x.hasOwnProperty("shift") && x.hasOwnProperty("modelData"), []).sort((x, y) => x.index - y.index).map(x => x.opacity).join(",");
                root.check(gaps === "0,0,1", `a gap marker only between 2 and 4 (${gaps})`);
                root.mark("click 4");
                root.click(r[2]);
            }
        },
        {
            name: "4 focused",
            wait: () => root.bar.activeWsAddress === "4",
            run: () => {
                const r = root.rows(root.bar, 3);
                root.check(r[2].focused && !r[1].focused, "a click on row 4 focuses workspace 4");
                root.check(Hypr.activeWsNumber === 4, "activeWsNumber follows");
                root.mark("click active");
                root.click(r[2]);
            }
        },
        {
            name: "done",
            wait: () => Date.now() - root.since > 500,
            run: () => {
                root.mark("end");
            }
        }
    ]

    Timer {
        interval: 50
        repeat: true
        running: true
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
            if (root.at >= root.plan.length) {
                stop();
                console.log("WSADDR DONE fails=" + root.fails);
                Qt.quit();
                return;
            }
            const step = root.plan[root.at];
            if (step.wait && !step.wait()) {
                if (Date.now() - root.since > 20000) {
                    const sp = root.specials();
                    root.check(false, `timed out waiting for: ${step.name} (onSpecial ${root.bar?.onSpecial}, special rows ${JSON.stringify(sp?.wsAddresses)}, rows ${JSON.stringify(root.bar?.wsAddresses)})`);
                    root.at = root.plan.length;
                }
                return;
            }
            step.run();
            root.at += 1;
            root.since = Date.now();
        }
    }
}
