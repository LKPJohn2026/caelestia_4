// caelestia4: two tray icons with the same id must each open their own menu, and only that one (run.sh says what is
// checked and why). Real pieces, offscreen:
//  - the icons are real programs (end4-popouts' trayapps.cpp, built by run.sh) on the test's private D-Bus, started and
//    ended from here; this Quickshell is the watcher they register with, so SystemTray.items is the real thing;
//  - Caelestia's popout wrapper with its real Content and TrayMenu, and the driver for a preset's end-4 bar, in the
//    stand-ins tools/tests/end4-popouts uses for the two windows;
//  - Caelestia's own bar (bar/Bar.qml, whole): the pointer comes onto an icon the way drawers/Interactions.qml says it,
//    bar.checkPopout(y), with the y of the icon as painted, and Caelestia's menu opens;
//  - the end-4 bar's real tray (end4pc/bar/SysTray.qml in its BarGroup) with its overflow popup: real mouse events
//    (QtTest's TestEvent) on the icon as painted. A hover opens nothing there, a right click end-4's menu.
// What is on screen is read from the two sides themselves: of Caelestia's, Content's tray popouts (the Loaders with a
// tray item), which of them are active, and the entries' texts in what they loaded; of end-4's, the icons whose menu is
// there and the entries' texts in those menus' windows. Each program's entries start with its own label.
// Prints PASS/FAIL lines, a SEEN line for every menu, and "TWINS DONE fails=N". Run by run.sh
pragma ComponentBehavior: Bound

import QtQml
import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import Quickshell.Services.SystemTray
import qs
import qs.modules.common
import qs.services
import qs.modules.end4pc as E
import qs.modules.end4pc.bar as B
import qs.modules.caelestia.adapters as CA
import qs.modules.caelestia.bar as CBar
import qs.modules.caelestia.drawers as Drawers
import qs.modules.caelestia.bar.popouts as BarPopouts

ShellRoot {
    id: root

    property int fails: 0
    function check(ok, what): void {
        console.log((ok ? "PASS " : "FAIL ") + what);
        if (!ok)
            root.fails += 1;
    }

    // The id Chromium and Electron apps give their icon (so two of them share it), one no other icon has, and
    // one with what a name built from it could trip over
    readonly property string twinId: "chrome_status_icon_1"
    readonly property string soloId: "solo-app"
    readonly property string oddId: "odd id/%1 \"q\" ${x} 'é' #&;*"

    // ---- the drawers window's stand-in (as tools/tests/end4-popouts)
    readonly property real areaW: 1280
    readonly property real areaH: 800
    readonly property real insetTop: 44
    readonly property var screen0: Quickshell.screens[0]
    readonly property var pop: clip.content
    property var slot: null

    component Edges: QtObject {
        property bool left
        property bool right
        property bool top
        property bool bottom
    }
    component Margins: QtObject {
        property real left
        property real right
        property real top
        property real bottom
    }

    FloatingWindow {
        implicitWidth: root.areaW
        implicitHeight: root.areaH
        visible: true

        Item {
            id: panels
            y: root.insetTop
            width: root.areaW
            height: root.areaH - root.insetTop

            BarPopouts.ClipWrapper {
                id: clip
                screen: root.screen0
                borderThickness: root.insetTop
            }
        }
    }

    Drawers.BarPopoutDriver {
        id: driver
        popouts: clip.content
        clip: clip
        active: E.End4PcState.caelestiaHidden
        fullscreen: false
        blocked: false
        pointerInside: false
    }
    QtObject {
        id: wrapper
        readonly property string barPopoutOwner: driver.owner
        function showBarPopout(request: var): bool {
            return driver.show(request);
        }
        function hideBarPopout(owner: string, how: string): void {
            driver.hide(owner, how);
        }
    }
    Component {
        id: slotComp
        CA.ShellState.ComponentRef {
            screen: root.screen0
            slot: "interactionWrapper"
            component: wrapper
        }
    }

    // ---- Caelestia's own bar, whole, as bar/BarWrapper.qml makes it
    FloatingWindow {
        implicitWidth: 80
        implicitHeight: root.areaH
        visible: true

        Loader {
            id: cbar
            active: false
            height: root.areaH
            sourceComponent: CBar.Bar {
                height: root.areaH
                screen: root.screen0
                screenState: CA.ShellState.forScreen(root.screen0)
                popouts: clip.content
                fullscreen: false
            }
        }
    }

    // ---- the end-4 bar window's stand-in, with the real tray in its group
    FloatingWindow {
        id: barWin
        implicitWidth: root.areaW
        implicitHeight: 60
        visible: true
        property Edges anchors: Edges {
            top: true
            left: true
            right: true
        }
        property Margins margins: Margins {}
        property real popoutEdge: 40
        property real popoutReach: 42

        MouseArea {
            id: barArea
            anchors.fill: parent
            hoverEnabled: true
            B.BarPressWatch {
                screen: root.screen0
            }
        }
        Row {
            parent: barArea
            x: 200
            height: 40

            B.BarGroup {
                id: gTray
                widgetName: "sysTray"
                Loader {
                    source: B.BarControl.getWidgetUrl("sysTray")
                }
            }
        }
    }

    TestEvent {
        id: mouse
    }

    // ---- the icons: real programs. Ended with SIGTERM, as an app that quits
    Component {
        id: appComp
        Process {
            required property string sid
            required property string label
            command: [Quickshell.env("TRAYAPPS"), `${sid}::${label}`]
            running: true
        }
    }
    property var progs: ({})
    function startIcon(id: string, label: string): void {
        root.progs[label] = appComp.createObject(root, {
            sid: id,
            label: label
        });
    }
    function endIcon(label: string): void {
        root.progs[label].running = false;
    }

    // Which program an icon is: the first word of its menu's entries (twins differ in nothing else that is read here)
    Instantiator {
        id: openers
        model: ScriptModel {
            values: SystemTray.items.values
        }
        delegate: QsMenuOpener {
            required property SystemTrayItem modelData
            menu: modelData.menu
        }
    }
    function labelOf(item: var): string {
        for (let i = 0; i < openers.count; i++) {
            const o = openers.objectAt(i);
            if (!o || o.modelData !== item)
                continue;
            const entries = o.children.values;
            for (let j = 0; j < entries.length; j++) {
                if (!entries[j].isSeparator && entries[j].text)
                    return entries[j].text.split(" ")[0];
            }
        }
        return "";
    }
    function icon(label: string): var {
        const items = SystemTray.items.values;
        for (let i = 0; i < items.length; i++) {
            if (root.labelOf(items[i]) === label)
                return items[i];
        }
        return null;
    }
    // The icons as the tray service lists them, by program
    function sysOrder(): string {
        return SystemTray.items.values.map(i => root.labelOf(i) || "?").join(",");
    }
    function sorted(order: string): string {
        return order.split(",").sort().join(",");
    }
    // Every icon is there and its menu was read
    function iconsAre(labels: var): bool {
        if (SystemTray.items.values.length !== labels.length)
            return false;
        for (let i = 0; i < labels.length; i++) {
            if (!root.icon(labels[i]))
                return false;
        }
        return true;
    }

    // ---- what Content shows
    // Its tray menu popouts: the Loaders made for a tray item (the fixed popouts have none)
    function trayPopouts(): var {
        const out = [];
        const walk = (item, depth) => {
            const kids = item.children;
            for (let i = 0; i < kids.length; i++) {
                const k = kids[i];
                if (typeof k.shouldBeActive === "boolean") {
                    if (k.modelData)
                        out.push(k);
                } else if (depth < 3) {
                    walk(k, depth + 1);
                }
            }
        };
        const content = root.pop.content.item;
        if (content)
            walk(content, 0);
        return out;
    }
    // The entries' texts inside a loaded menu ("<label> entry 1", "<label> entry 2")
    function entriesIn(item: var, out: var): void {
        if (typeof item.text === "string" && /^\S+ entry [12]$/.test(item.text))
            out.push(item.text);
        const kids = item.children;
        for (let i = 0; i < kids.length; i++)
            root.entriesIn(kids[i], out);
    }
    // { active: the programs whose menu popout is active, entries: every menu entry on screen, loaded: how many menus
    //   are loaded, sized: the program whose menu the popout takes its size from }
    function look(): var {
        const active = [];
        const entries = [];
        let loaded = 0;
        const all = root.trayPopouts();
        for (let i = 0; i < all.length; i++) {
            if (all[i].shouldBeActive)
                active.push(root.labelOf(all[i].modelData));
            if (all[i].item) {
                loaded += 1;
                root.entriesIn(all[i].item, entries);
            }
        }
        const current = root.pop.content.item?.currentPopout ?? null;
        return {
            active: active.sort(),
            entries: entries.sort(),
            loaded: loaded,
            sized: current && current.modelData ? root.labelOf(current.modelData) : ""
        };
    }
    function entriesOf(label: string): string {
        return `${label} entry 1,${label} entry 2`;
    }
    function ownOnly(seen: var, label: string): bool {
        return seen.active.join(",") === label && seen.entries.join(",") === root.entriesOf(label) && seen.sized === label;
    }
    function say(seen: var): string {
        return `${seen.active.length} menu${seen.active.length === 1 ? "" : "s"} active [${seen.active.join(", ")}], entries on screen [${seen.entries.join(", ")}], sized by [${seen.sized}], popout "${root.pop.currentName}"`;
    }
    function noMenu(): bool {
        const seen = root.look();
        return seen.loaded === 0 && seen.active.length === 0;
    }

    // ---- the pointer on an icon of Caelestia's own bar
    function findNamed(item: var, name: string): var {
        if (item.objectName === name)
            return item;
        const kids = item.children;
        for (let i = 0; i < kids.length; i++) {
            const found = root.findNamed(kids[i], name);
            if (found)
                return found;
        }
        return null;
    }
    readonly property var cTray: cbar.item ? root.findNamed(cbar.item, "taskbarTray") : null
    // The bar's icons from the top, by program
    function cOrder(): string {
        const out = [];
        for (let i = 0; root.cTray && i < root.cTray.items.count; i++) {
            const it = root.cTray.items.itemAt(i);
            out.push(it ? root.labelOf(it.modelData) : "?");
        }
        return out.join(",");
    }
    function cHover(label: string): bool {
        const item = root.icon(label);
        for (let i = 0; item && root.cTray && i < root.cTray.items.count; i++) {
            const it = root.cTray.items.itemAt(i);
            if (!it || it.modelData !== item)
                continue;
            // (as drawers/Interactions.qml: the pointer's y in the bar)
            cbar.item.checkPopout(it.mapToItem(cbar.item, 0, it.height / 2).y);
            return root.pop.hasCurrent;
        }
        return false;
    }
    function cLeave(): void {
        root.pop.hasCurrent = false;
    }

    // ---- the end-4 bar's tray: its icons (SysTrayItem), in the bar and in the overflow popup
    function eFind(from: var, test: var, out: var): var {
        if (test(from))
            out.push(from);
        const kids = from.children;
        for (let i = 0; i < kids.length; i++)
            root.eFind(kids[i], test, out);
        return out;
    }
    function eIconsIn(from: var): var {
        return from ? root.eFind(from, at => at.menuShown !== undefined && at.item !== undefined, []) : [];
    }
    readonly property var eTray: gTray.loadedWidget
    function eButton(): var {
        return root.eFind(root.eTray, at => at.downAction !== undefined, [])[0];
    }
    // (a StyledPopup: it has its icons before it is ever open)
    function ePopup(): var {
        const all = root.eButton().data;
        for (let i = 0; i < all.length; i++) {
            if (all[i].hoverTarget !== undefined)
                return all[i];
        }
        return null;
    }
    function ePopupUp(): bool {
        return root.eTray.trayOverflowOpen && !!root.ePopup().item?.backingWindowVisible;
    }
    function eIcon(label: string): var {
        const item = root.icon(label);
        const all = root.eIconsIn(root.eTray).concat(root.eIconsIn(root.ePopup().contentItem));
        return item ? all.find(i => i.item === item) ?? null : null;
    }
    // The icons in the bar from the left, and the ones behind the overflow button, by program
    function eOrder(): string {
        const all = root.eIconsIn(root.eTray).filter(i => i.visible && i.width > 0);
        all.sort((a, b) => a.mapToItem(null, 0, 0).x - b.mapToItem(null, 0, 0).x);
        return all.map(i => root.labelOf(i.item) || "?").join(",");
    }
    function eBehind(): string {
        return root.eIconsIn(root.ePopup().contentItem).map(i => root.labelOf(i.item) || "?").join(",");
    }
    // The pointer onto an icon, as painted; true: the icon knows
    function eHover(label: string): bool {
        const icon = root.eIcon(label);
        if (!icon)
            return false;
        mouse.mouseMove(icon, icon.width / 2, icon.height / 2, -1, Qt.NoButton, Qt.NoModifier);
        return icon.containsMouse;
    }
    function eClick(item: var, button = Qt.LeftButton): bool {
        if (!item)
            return false;
        mouse.mouseClick(item, item.width / 2, item.height / 2, button, Qt.NoModifier, -1);
        return true;
    }
    // The pointer off every icon, on the empty end of the bar
    function eLeave(): void {
        mouse.mouseMove(barArea, 5, 55, -1, Qt.NoButton, Qt.NoModifier);
    }
    // { open: the programs whose end-4 menu is there, entries: every entry in those menus, up: how many of their windows
    //   are on screen }
    function eLook(): var {
        const open = [];
        const entries = [];
        let up = 0;
        const all = root.eIconsIn(root.eTray).concat(root.eIconsIn(root.ePopup().contentItem));
        for (let i = 0; i < all.length; i++) {
            const kids = all[i].children;
            for (let j = 0; j < kids.length; j++) {
                const menu = kids[j].item;
                if (menu?.trayItemMenuHandle === undefined)
                    continue;
                open.push(root.labelOf(all[i].item));
                if (menu.backingWindowVisible)
                    up += 1;
                root.entriesIn(menu.contentItem, entries);
            }
        }
        return {
            open: open.sort(),
            entries: entries.sort(),
            up: up
        };
    }
    function eOwnOnly(seen: var, label: string): bool {
        return seen.open.join(",") === label && seen.entries.join(",") === root.entriesOf(label) && seen.up === 1;
    }
    function eSay(seen: var): string {
        return `${seen.open.length} end-4 menu${seen.open.length === 1 ? "" : "s"} [${seen.open.join(", ")}], ${seen.up} on screen, entries [${seen.entries.join(", ")}]`;
    }
    function eNoMenu(): bool {
        return root.eLook().open.length === 0 && !root.eTray.activeMenu;
    }
    // Nothing of Caelestia's popouts: none asked for, none held, none left on screen
    function closed(): bool {
        return clip.offsetScale === 1 && !root.pop.hasCurrent && !clip.visible && root.noMenu();
    }

    // What is seen between two steps (set by a step, read by a later one)
    property var watch: null
    property var seen: ({})

    // ---- the run: one step per tick. A step that returns false is asked again (up to 15 s), for what takes time
    property var steps: []
    property int at: 0
    property double stepSince: Date.now()
    Timer {
        interval: 25
        running: true
        repeat: true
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
            if (root.watch)
                root.watch();
            if (root.at >= root.steps.length) {
                console.log(`TWINS DONE fails=${root.fails}`);
                Qt.quit();
                return;
            }
            const step = root.steps[root.at];
            let done = true;
            try {
                done = step[1]();
            } catch (e) {
                root.check(false, step[0] + " threw: " + e);
            }
            if (done === false && Date.now() - root.stepSince < 15000)
                return;
            if (done === false)
                root.check(false, step[0] + ": never got there" + (step[2] ? ` (${step[2]()})` : ""));
            root.stepSince = Date.now();
            root.at += 1;
        }
    }

    Component.onCompleted: {
        const S = E.End4PcState;
        const P = B.PopoutControl;
        const N = BarPopouts.PopoutNames;
        const p = root.pop;
        const steps = [];
        const step = (label, fn) => steps.push([label, fn]);
        // (`is`: what to say of the state when it never comes)
        const wait = (label, fn, is) => steps.push([label, () => fn() === true, is]);
        // At least this long after the step before: for what must have had the time to happen (a second menu loading)
        let since = 0;
        const pause = (label, ms) => {
            step(label + ": from now", () => {
                since = Date.now();
            });
            wait(label, () => Date.now() - since >= ms);
        };
        const pin = ids => {
            Config.options.tray.pinnedItems = ids;
        };
        const everyId = [root.soloId, root.oddId, root.twinId];
        // Which twins are on a bar, in its order
        const twins = order => order.split(",").filter(l => l !== "Solo" && l !== "Odd");

        // Caelestia's bar, one hover: the pointer comes onto the icon of program `who` (its label, or a function that says
        // it when the step runs: `desc` names it then), its menu has the time to come up, and exactly that one must be
        // there. `name`: the popout's name, when it is to be checked
        const hoverCase = (who, when, name, desc) => {
            const label = () => typeof who === "function" ? who() : who;
            const what = `Caelestia's bar, ${when}: the pointer on ${desc ?? who + "'s icon"}`;
            step(what, () => {
                check(root.cHover(label()), `${what} opens a popout`);
            });
            wait(what + ": its menu comes up", () => root.look().entries.includes(`${label()} entry 1`) && clip.offsetScale === 0);
            pause(what + ": settled", 700);
            step(what + ": seen", () => {
                const seen = root.look();
                console.log(`SEEN ${what}: ${root.say(seen)}`);
                check(root.ownOnly(seen, label()), `${what} shows exactly one menu, ${label()}'s own (${root.say(seen)})`);
                if (name !== undefined)
                    check(p.currentName === name && N.has(name), `${what}: the popout is named as before, "${name}" (it is "${p.currentName}")`);
                root.cLeave();
            });
            wait(what + ": closes when the pointer leaves", () => root.closed());
        };

        // The end-4 bar, one icon, in the bar or in the open overflow popup: the pointer comes onto it and stays longer
        // than a popout needs to come up (hoverCase sees one in that time), and there is none, nor any menu. Then a right
        // click: exactly one menu, end-4's, with that program's entries. The same click again closes it
        const clickCase = (who, when, desc) => {
            const label = () => typeof who === "function" ? who() : who;
            const what = `end-4 bar, ${when}: ${desc ?? who + "'s icon"}`;
            step(what + ": the pointer comes", () => {
                check(root.eHover(label()), `${what}: the pointer is on it`);
            });
            pause(what + ": the pointer rests", 700);
            step(what + ": hovered", () => {
                check(root.closed() && driver.owner === "" && root.eNoMenu(), `${what}: a hover opens no popout of Caelestia's, and no menu (${root.say(root.look())}; ${root.eSay(root.eLook())})`);
                root.eClick(root.eIcon(label()), Qt.RightButton);
            });
            wait(what + ": a click opens a menu", () => root.eLook().up > 0 && root.eLook().entries.length > 0, () => root.eSay(root.eLook()));
            pause(what + ": settled", 300);
            step(what + ": clicked", () => {
                const seen = root.eLook();
                console.log(`SEEN ${what}: ${root.eSay(seen)}`);
                check(root.eOwnOnly(seen, label()), `${what}: a right click opens exactly one end-4 menu, ${label()}'s own (${root.eSay(seen)})`);
                check(root.closed() && driver.owner === "", `${what}: and no popout of Caelestia's beside it`);
                root.eClick(root.eIcon(label()), Qt.RightButton);
                check(root.eNoMenu(), `${what}: the same click again closes it`);
                root.eLeave();
            });
        };

        wait("the settings are ready", () => Config.ready);

        // ================= the icons: one with an id of its own, one with an odd id, two with the same id
        step("the slot", () => {
            root.slot = slotComp.createObject(root);
            // (the list is the icons on the bar, not the ones kept off it)
            Config.options.tray.invertPinnedItems = false;
            pin(everyId);
            root.startIcon(root.soloId, "Solo");
            root.startIcon(root.oddId, "Odd");
            root.startIcon(root.twinId, "Alpha");
            root.startIcon(root.twinId, "Beta");
        });
        wait("the four icons", () => root.iconsAre(["Solo", "Odd", "Alpha", "Beta"]), () => root.sysOrder());
        step("the icons", () => {
            const a = root.icon("Alpha");
            const b = root.icon("Beta");
            check(a !== b && a.id === root.twinId && b.id === root.twinId && a.title === "" && b.title === "" && a.hasMenu && b.hasMenu,
                `two programs, two icons, one id: "${a.id}" and "${b.id}", each with a menu of its own`);
            check(root.icon("Solo").id === root.soloId && root.icon("Odd").id === root.oddId, `the other two have the ids they were given ("${root.icon("Odd").id}")`);
            check(N.trayEligible(a) && N.trayEligible(b) && N.trayEligible(root.icon("Solo")) && N.trayEligible(root.icon("Odd")), "Caelestia has a menu popout for each of the four");
        });

        // ================= Caelestia's own bar
        step("Caelestia's bar", () => {
            check(!S.caelestiaHidden && !P.active, "no preset bar: Caelestia's own bar is the one up");
            cbar.active = true;
        });
        wait("Caelestia's bar: its tray has the four icons", () => root.cTray !== null && root.sorted(root.cOrder()) === "Alpha,Beta,Odd,Solo", () => root.cOrder());
        pause("Caelestia's bar: laid out", 500);
        hoverCase("Solo", "an id of its own", "traymenu-" + root.soloId);
        hoverCase("Odd", "an odd id", "traymenu-" + root.oddId);
        hoverCase("Alpha", "two with one id");
        hoverCase("Beta", "two with one id");
        // Pinning changes the order: the pinned icons first, the others behind the arrow, after them once it is open.
        // The icon that was first goes behind the arrow, so the order does change
        let before = "";
        step("Caelestia's bar: the first icon unpinned, the arrow open", () => {
            before = root.cOrder();
            const first = before.split(",")[0];
            pin(first === "Alpha" || first === "Beta" ? [root.soloId, root.oddId] : [root.twinId]);
            root.cTray.expanded = true;
        });
        wait("Caelestia's bar: the order changed", () => root.sorted(root.cOrder()) === "Alpha,Beta,Odd,Solo" && root.cOrder() !== before
            && root.cOrder().split(",")[0] !== before.split(",")[0], () => `${before} -> ${root.cOrder()}`);
        pause("Caelestia's bar: laid out again", 500);
        step("Caelestia's bar: the order", () => check(true, `Caelestia's bar: pinning changed the order of the icons (${before} -> ${root.cOrder()})`));
        for (const label of ["Alpha", "Beta", "Solo", "Odd"])
            hoverCase(label, "after pinning changed the order");

        // ================= a third with the same id
        step("Gamma", () => {
            pin(everyId);
            root.startIcon(root.twinId, "Gamma");
        });
        wait("Gamma's icon", () => root.iconsAre(["Solo", "Odd", "Alpha", "Beta", "Gamma"]) && root.sorted(root.cOrder()) === "Alpha,Beta,Gamma,Odd,Solo", () => root.cOrder());
        pause("three: laid out", 500);
        // (their names while all three are there, for the end)
        const named = [];
        step("three: their names", () => {
            for (const label of ["Alpha", "Beta", "Gamma"])
                named.push({
                    label: label,
                    name: N.trayName(root.icon(label))
                });
        });
        for (const label of ["Alpha", "Beta", "Gamma"])
            hoverCase(label, "three with one id");

        // ================= one of them quits while a menu is open
        let first = "";
        let last = "";
        const ends = order => {
            const there = twins(order);
            first = there[0];
            last = there[there.length - 1];
        };
        // Another one's: the first one's menu is open, the last one quits. Nothing happens to the open menu
        const other = "Caelestia's bar, one of three quits, another's menu open";
        step(other + ": the pointer on the first icon", () => {
            ends(root.cOrder());
            check(root.cHover(first), `${other}: the pointer on ${first}'s icon opens a popout`);
        });
        wait(other + ": the menu comes up", () => root.look().entries.includes(`${first} entry 1`) && clip.offsetScale === 0);
        pause(other + ": settled", 700);
        step(other + ": the last one quits", () => root.endIcon(last));
        wait(other + ": its icon is gone", () => SystemTray.items.values.length === 4 && !root.icon(last));
        pause(other + ": after it", 700);
        step(other + ": seen", () => {
            const seen = root.look();
            console.log(`SEEN ${last} quit while ${first}'s menu was open: ${root.say(seen)}`);
            check(p.hasCurrent && root.ownOnly(seen, first), `${other} (${last} quits, ${first}'s is open): that menu stays, alone (${root.say(seen)})`);
            root.cLeave();
        });
        wait(other + ": closes when the pointer leaves", () => root.closed());

        // (for one that quits with its own menu open)
        // From the moment its icon is gone: whose entries are still on screen, on any tick
        const watchOthers = entries => {
            root.seen = {
                others: [],
                ticks: 0
            };
            root.watch = () => {
                if (root.icon(last))
                    return;
                root.seen.ticks += 1;
                const there = entries();
                for (let i = 0; i < there.length; i++) {
                    if (!there[i].startsWith(last + " ") && !root.seen.others.includes(there[i]))
                        root.seen.others.push(there[i]);
                }
            };
        };
        const sawNoOther = what => {
            root.watch = null;
            console.log(`SEEN ${last} quit while its own menu was open: other programs' entries on screen after that [${root.seen.others.join(", ")}] (${root.seen.ticks} ticks)`);
            check(root.seen.ticks > 0 && root.seen.others.length === 0,
                `${what} (${last}): no other program's menu shows in its place (seen: [${root.seen.others.join(", ")}])`);
        };

        // Its own: the last one's menu is open and it quits. Its menu goes with it, and no other takes its place
        const own = "Caelestia's bar, one of two quits, its own menu open";
        step(own + ": the pointer on the last icon", () => {
            ends(root.cOrder());
            check(root.cHover(last), `${own}: the pointer on ${last}'s icon opens a popout`);
        });
        wait(own + ": the menu comes up", () => root.look().entries.includes(`${last} entry 1`) && clip.offsetScale === 0);
        pause(own + ": settled", 700);
        step(own + ": it quits", () => {
            watchOthers(() => root.look().entries);
            root.endIcon(last);
        });
        wait(own + ": its icon is gone", () => SystemTray.items.values.length === 3 && !root.icon(last));
        wait(own + ": its menu is gone", () => root.noMenu());
        pause(own + ": after it", 700);
        step(own + ": seen", () => {
            sawNoOther(own);
            // (with nothing of its own left to show, the popout is closed by the pointer leaving, as any other here)
            root.cLeave();
        });
        wait(own + ": closes", () => root.closed());
        // The one that is left
        hoverCase(() => first, "the last one left of the three", undefined, "the icon that is left");

        // ================= a name is never another icon's: one more with the same id comes after the two that left
        const names = [];
        let kept = "";
        step("Delta", () => {
            kept = N.trayName(root.icon(first));
            for (let i = 0; i < named.length; i++)
                names.push(named[i].name);
            root.startIcon(root.twinId, "Delta");
        });
        wait("Delta's icon", () => root.iconsAre(["Solo", "Odd", first, "Delta"]) && root.sorted(root.cOrder()) === root.sorted(`Solo,Odd,${first},Delta`), () => root.cOrder());
        pause("Delta: laid out", 500);
        step("Delta: its name", () => {
            const name = N.trayName(root.icon("Delta"));
            check(names.length === 3 && !names.includes(name) && N.has(name), `a new icon with the id gets a name no other ever had ("${name}"; before it: "${names.join('", "')}")`);
            check(N.trayName(root.icon(first)) === kept && kept === named.find(n => n.label === first).name, `${first}'s name is the one it always had ("${kept}")`);
            for (let i = 0; i < named.length; i++)
                check(named[i].label === first || !N.has(named[i].name), `${named[i].label} left: nothing is called "${named[i].name}" any more`);
        });
        hoverCase("Delta", "a new one after two left");

        step("Caelestia's bar goes", () => {
            pin(everyId);
            cbar.active = false;
        });

        // ================= a preset's end-4 bar: no popout of Caelestia's on a hover, one menu, end-4's, by a click
        step("preset on, two new twins", () => {
            Config.options.panelFamily = "ii";
            Config.options.background.presetsEnabled = true;
            root.endIcon(first);
            root.endIcon("Delta");
            root.startIcon(root.twinId, "Echo");
            root.startIcon(root.twinId, "Fox");
        });
        wait("the end-4 bar is up", () => S.barActive && P.active && !!root.eTray);
        wait("end-4 bar: its tray has the four icons", () => root.iconsAre(["Solo", "Odd", "Echo", "Fox"]) && root.sorted(root.eOrder()) === "Echo,Fox,Odd,Solo", () => root.eOrder());
        pause("end-4 bar: laid out", 300);
        // Seeing none on a hover says something only if one could be seen: asked for by name, Echo's popout does open here
        step("end-4 bar: Caelestia's popout by name", () => {
            check(driver.show({
                owner: "twins",
                name: N.trayName(root.icon("Echo")),
                edge: "top",
                start: 46,
                center: 400,
                margin: 10
            }), "end-4 bar: Caelestia still has a popout for the icon, for who asks by name");
        });
        wait("end-4 bar: Caelestia's popout by name: seen", () => root.ownOnly(root.look(), "Echo") && !root.closed(), () => root.say(root.look()));
        step("end-4 bar: Caelestia's popout by name: closed again", () => driver.hide("", "now"));
        wait("end-4 bar: nothing open", () => root.closed());

        for (const label of ["Solo", "Odd"])
            clickCase(label, "an id of its own");
        for (const label of ["Echo", "Fox"])
            clickCase(label, "two with one id");
        // Here pinning moves icons off the bar, behind the overflow button: the ones left move up
        step("end-4 bar: Solo and Odd unpinned", () => pin([root.twinId]));
        wait("end-4 bar: the two twins are left", () => root.sorted(root.eOrder()) === "Echo,Fox" && root.sorted(root.eBehind()) === "Odd,Solo", () => root.eOrder());
        pause("end-4 bar: laid out again", 300);
        for (const label of ["Echo", "Fox"])
            clickCase(label, "two with one id, after pinning moved the icons");

        step("Golf", () => root.startIcon(root.twinId, "Golf"));
        wait("Golf's icon", () => root.iconsAre(["Solo", "Odd", "Echo", "Fox", "Golf"]) && root.sorted(root.eOrder()) === "Echo,Fox,Golf", () => root.eOrder());
        pause("end-4 bar, three: laid out", 300);
        for (const label of ["Echo", "Fox", "Golf"])
            clickCase(label, "three with one id");

        // The twins themselves behind the overflow button (one id: they go there together), and back
        step("end-4 bar: the twins unpinned", () => pin([root.soloId, root.oddId]));
        wait("end-4 bar: the twins are behind the button", () => root.sorted(root.eOrder()) === "Odd,Solo" && root.sorted(root.eBehind()) === "Echo,Fox,Golf", () => root.eBehind());
        step("end-4 bar: the overflow popup", () => root.eClick(root.eButton()));
        wait("end-4 bar: the overflow popup is up", () => root.ePopupUp() && !!root.eIcon("Echo").QsWindow?.window);
        pause("end-4 bar: the popup laid out", 300);
        for (const label of ["Echo", "Fox", "Golf"])
            clickCase(label, "three with one id, behind the overflow button");
        step("end-4 bar: the overflow popup closes", () => {
            check(root.ePopupUp(), "end-4 bar: the overflow popup was open all the while");
            root.eClick(root.eButton());
            pin([root.twinId]);
        });
        wait("end-4 bar: the twins are in the bar again", () => root.sorted(root.eOrder()) === "Echo,Fox,Golf" && !root.ePopupUp(), () => root.eOrder());
        pause("end-4 bar: laid out once more", 300);
        for (const label of ["Echo", "Fox", "Golf"])
            clickCase(label, "three with one id, pinned again");

        // ================= one of them quits while an end-4 menu is open: the same two cases
        const eOther = "end-4 bar, one of three quits, another's menu open";
        step(eOther + ": a click on the first icon", () => {
            ends(root.eOrder());
            root.eClick(root.eIcon(first), Qt.RightButton);
        });
        wait(eOther + ": the menu comes up", () => root.eOwnOnly(root.eLook(), first), () => root.eSay(root.eLook()));
        step(eOther + ": the last one quits", () => root.endIcon(last));
        wait(eOther + ": its icon is gone", () => SystemTray.items.values.length === 4 && !root.icon(last));
        pause(eOther + ": after it", 700);
        step(eOther + ": seen", () => {
            const seen = root.eLook();
            console.log(`SEEN ${last} quit while ${first}'s end-4 menu was open: ${root.eSay(seen)}`);
            check(root.eOwnOnly(seen, first) && root.closed(), `${eOther} (${last} quits, ${first}'s is open): that menu stays, alone (${root.eSay(seen)})`);
            root.eClick(root.eIcon(first), Qt.RightButton);
            check(root.eNoMenu(), `${eOther}: a click on its icon still closes it`);
        });
        for (const which of ["first", "last"])
            clickCase(() => twins(root.eOrder())[which === "first" ? 0 : 1], "two left of three", `the ${which} icon`);

        const eOwn = "end-4 bar, one of two quits, its own menu open";
        step(eOwn + ": a click on the last icon", () => {
            ends(root.eOrder());
            root.eClick(root.eIcon(last), Qt.RightButton);
        });
        wait(eOwn + ": the menu comes up", () => root.eOwnOnly(root.eLook(), last), () => root.eSay(root.eLook()));
        step(eOwn + ": it quits", () => {
            watchOthers(() => root.eLook().entries.concat(root.look().entries));
            root.endIcon(last);
        });
        wait(eOwn + ": its icon is gone", () => SystemTray.items.values.length === 3 && !root.icon(last));
        wait(eOwn + ": its menu is gone", () => root.eNoMenu() && !P.openTray);
        pause(eOwn + ": after it", 700);
        step(eOwn + ": seen", () => {
            sawNoOther(eOwn);
            check(root.eNoMenu() && root.closed(), `${eOwn}: and nothing is open after it`);
        });
        clickCase(() => first, "the last one left of the three", "the icon that is left");
        step("Hotel", () => root.startIcon(root.twinId, "Hotel"));
        wait("Hotel's icon", () => root.iconsAre(["Solo", "Odd", first, "Hotel"]) && root.sorted(root.eOrder()) === root.sorted(`${first},Hotel`), () => root.eOrder());
        pause("Hotel: laid out", 300);
        clickCase("Hotel", "a new one after two left");
        clickCase(() => first, "a new one after two left", "the icon that stayed");

        // ================= behind the overflow button too, another app that quits leaves the open menu alone
        const eBack = "end-4 bar, one of two behind the overflow button quits, the other's menu open";
        step(eBack + ": unpinned", () => pin([root.soloId, root.oddId]));
        wait(eBack + ": both are there", () => root.sorted(root.eBehind()) === root.sorted(`${first},Hotel`), () => root.eBehind());
        step(eBack + ": the popup", () => root.eClick(root.eButton()));
        wait(eBack + ": the popup is up", () => root.ePopupUp() && !!root.eIcon("Hotel").QsWindow?.window);
        pause(eBack + ": laid out", 300);
        step(eBack + ": a click", () => root.eClick(root.eIcon("Hotel"), Qt.RightButton));
        wait(eBack + ": the menu comes up", () => root.eOwnOnly(root.eLook(), "Hotel"), () => root.eSay(root.eLook()));
        step(eBack + ": the other quits", () => root.endIcon(first));
        wait(eBack + ": its icon is gone", () => SystemTray.items.values.length === 3 && !root.icon(first));
        pause(eBack + ": after it", 700);
        step(eBack + ": seen", () => {
            const seen = root.eLook();
            check(root.eOwnOnly(seen, "Hotel") && root.ePopupUp(), `${eBack}: that menu stays, alone (${root.eSay(seen)})`);
        });

        root.steps = steps;
    }
}
