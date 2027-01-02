// caelestia4: Caelestia's bar popouts opened from a preset's end-4 bar, both sides built for real offscreen (run.sh
// has the list of what is checked). Two stand-ins for what needs a compositor:
//  - the drawers window: `panels` is laid out like drawers/Panels.qml (inset from each edge) and holds the real
//    bar/popouts/ClipWrapper.qml; the real drawers/BarPopoutDriver.qml is wired as Interactions wires it, and registered
//    with the real ShellState as this screen's interaction wrapper, so the end-4 side reaches it the real way;
//  - the bar window: `barWin` has what PopoutControl reads of a bar window (anchors, margins, popoutReach) and holds
//    real BarGroups with real items and the real BarPressWatch. Most hovers are put on a hook through the two members
//    it keeps for that (CaelestiaPopoutHover.over / at) and its follow(); the first one after start, and every press and
//    wheel, are Qt's own mouse events into these windows (QtTest's TestEvent), through the real handlers.
// The offscreen screen has no name, so "the island is open on this screen" and "Super+J hid this screen's bar" are
// written into End4PcState's per-screen maps under "" (their setters refuse an empty name).
// Prints PASS/FAIL lines and "POPOUTS DONE fails=N". Run by run.sh
pragma ComponentBehavior: Bound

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
import qs.modules.end4pc.dock as D
import qs.modules.end4pc.services as ES
import qs.modules.end4pc.widgets as W
import qs.modules.caelestia.adapters as CA
import qs.modules.caelestia.drawers as Drawers
import qs.modules.caelestia.bar.popouts as BarPopouts
import qs.testgrab as TestGrab

ShellRoot {
    id: root

    property int fails: 0
    function check(ok, what): void {
        console.log((ok ? "PASS " : "FAIL ") + what);
        if (!ok)
            root.fails += 1;
    }
    function near(a: real, b: real): bool {
        return Math.abs(a - b) < 0.51;
    }

    // ---- the drawers window's stand-in
    readonly property real areaW: 1280
    readonly property real areaH: 800
    property real insetTop: 44
    property real insetBottom: 0
    property real insetLeft: 0
    property real insetRight: 0
    property bool pointerInside: false
    property bool blocked: false
    property bool fullscreen: false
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
        id: drawersWin
        implicitWidth: root.areaW
        implicitHeight: root.areaH
        visible: true

        Item {
            id: panels
            x: root.insetLeft
            y: root.insetTop
            width: root.areaW - root.insetLeft - root.insetRight
            height: root.areaH - root.insetTop - root.insetBottom

            BarPopouts.ClipWrapper {
                id: clip
                screen: root.screen0
                borderThickness: root.insetTop
                insetLeft: root.insetLeft
                insetRight: root.insetRight
                insetBottom: root.insetBottom
            }
        }
    }

    Drawers.BarPopoutDriver {
        id: driver
        popouts: clip.content
        clip: clip
        active: E.End4PcState.caelestiaHidden
        fullscreen: root.fullscreen
        blocked: root.blocked
        pointerInside: root.pointerInside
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

    // ---- the bar window's stand-in
    FloatingWindow {
        id: barWin
        implicitWidth: root.areaW
        // (the bar is 40 of it; the rest is for the app list when it is laid out for a vertical bar, one icon under the other)
        implicitHeight: 300
        visible: true
        property Edges anchors: Edges {
            top: true
            left: true
            right: true
        }
        property Margins margins: Margins {}
        // the bar as painted ends at 40, its input area at 42: the popout starts PopoutControl.gap past the paint
        property real popoutEdge: 40
        property real popoutReach: 42

        // As both bars: on the area under all of the items
        MouseArea {
            id: barArea
            anchors.fill: parent
            hoverEnabled: true
            B.BarPressWatch {
                screen: root.screen0
            }
            // Keys into the bar's window
            TestEvent {
                id: barKeys
            }
        }
        Row {
            id: barRow
            parent: barArea
            x: 200
            height: 40
            spacing: 6

            B.BarGroup {
                id: gIcons
                widgetName: "systemIcons"
                Loader {
                    source: B.BarControl.getWidgetUrl("systemIcons")
                }
            }
            B.BarGroup {
                id: gKb
                widgetName: "hyprlandXkbIndicator"
                Loader {
                    source: B.BarControl.getWidgetUrl("hyprlandXkbIndicator")
                }
            }
            B.BarGroup {
                id: gNet
                widgetName: "networkSpeed"
                Loader {
                    source: B.BarControl.getWidgetUrl("networkSpeed")
                }
            }
            B.BarGroup {
                id: gBattery
                widgetName: "batteryIndicator"
                Loader {
                    source: B.BarControl.getWidgetUrl("batteryIndicator")
                }
            }
            B.BarGroup {
                id: gUtil
                widgetName: "utilButtons"
                Loader {
                    source: B.BarControl.getWidgetUrl("utilButtons")
                }
            }
            B.BarGroup {
                id: gTray
                widgetName: "sysTray"
                Loader {
                    source: B.BarControl.getWidgetUrl("sysTray")
                }
            }
            B.BarGroup {
                id: gClock
                widgetName: "clockWidget"
                Loader {
                    source: B.BarControl.getWidgetUrl("clockWidget")
                }
            }
            // (last, so that it moves none of the others when its icons come)
            B.BarGroup {
                id: gApps
                widgetName: "docktoPanel"
                Loader {
                    source: B.BarControl.getWidgetUrl("docktoPanel")
                }
            }
        }
    }
    // Two buttons to press on the bar: the fork's own kind and a plain area
    property int pressed1: 0
    property int pressed2: 0
    W.PcRippleButton {
        id: button1
        parent: barArea
        x: 20
        width: 30
        height: 30
        onClicked: root.pressed1 += 1
    }
    MouseArea {
        id: button2
        parent: barArea
        x: 60
        width: 30
        height: 30
        onClicked: root.pressed2 += 1
    }
    TestEvent {
        id: mouse
    }
    function moveTo(item: Item, x: real, y: real): void {
        mouse.mouseMove(item, x, y, -1, Qt.NoButton, Qt.NoModifier);
    }
    function click(item: Item): void {
        mouse.mouseClick(item, item.width / 2, item.height / 2, Qt.LeftButton, Qt.NoModifier, -1);
    }
    // Apps' tray icons (trayapps.cpp): three pinned in the bar, two behind the overflow button
    Process {
        id: trayApps
        command: [Quickshell.env("TRAYAPPS"), "e4-app", "e4-plain:nomenu", "e4-only:onlymenu", "e4-over1", "e4-over2"]
    }
    // The first item in there, itself included, that `test` is true of (or null)
    function findItem(from: Item, test: var): Item {
        const places = [from];
        while (places.length > 0) {
            const at = places.shift();
            if (test(at))
                return at;
            for (let i = 0; i < at.children.length; i++)
                places.push(at.children[i]);
        }
        return null;
    }
    // The tray's overflow button and its popup (a StyledPopup: it has its icons before it is ever open)
    function trayButton(): Item {
        return root.findItem(gTray.loadedWidget, at => at.downAction !== undefined);
    }
    function trayPopup(): var {
        const all = root.trayButton().data;
        for (let i = 0; i < all.length; i++) {
            if (all[i].hoverTarget !== undefined)
                return all[i];
        }
        return null;
    }
    // The clock's popup, which a hover opens
    function clockPopup(): var {
        const places = [gClock.loadedWidget];
        while (places.length > 0) {
            const at = places.shift();
            const all = at.data ?? [];
            for (let i = 0; i < all.length; i++) {
                if (all[i]?.hoverTarget !== undefined)
                    return all[i];
                if (all[i]?.children !== undefined)
                    places.push(all[i]);
            }
        }
        return null;
    }
    // The tray's icon of that app, in the bar or in the overflow popup
    function trayIcon(id: string): Item {
        const test = at => at.menuShown !== undefined && at.item?.id === id;
        return root.findItem(gTray.loadedWidget, test) ?? root.findItem(root.trayPopup().contentItem, test);
    }
    // Which apps' menus are open, in the order of the icons
    function trayMenus(): string {
        const open = [];
        for (const id of ["e4-app", "e4-plain", "e4-only", "e4-over1", "e4-over2"]) {
            if (root.trayIcon(id)?.menuShown)
                open.push(id.slice(3));
        }
        return open.join(",");
    }
    function trayClick(id: string, button: int): void {
        const icon = root.trayIcon(id);
        mouse.mouseClick(icon, icon.width / 2, icon.height / 2, button, Qt.NoModifier, -1);
    }
    // The end-4 tooltip of a tray icon: its text while it shows, else ""
    function trayTip(id: string): string {
        const kids = root.trayIcon(id).children;
        for (let i = 0; i < kids.length; i++) {
            if (kids[i].internalVisibleCondition !== undefined)
                return kids[i].internalVisibleCondition ? kids[i].text : "";
        }
        return "no tooltip";
    }
    // The rows of a tray icon's open menu that stand for the app's entries, in the app's order
    function trayRows(id: string): var {
        const win = root.trayMenu(id);
        const rows = [];
        const places = win ? [win.contentItem] : [];
        while (places.length > 0) {
            const at = places.shift();
            if (at.menuEntry !== undefined)
                rows.push(at);
            for (let i = 0; i < at.children.length; i++)
                places.push(at.children[i]);
        }
        return rows;
    }
    // The menu has grown over all of its rows: until then it cuts them off, and a click there reaches none
    function trayGrown(id: string): bool {
        const rows = root.trayRows(id);
        let box = rows.length > 0 ? rows[0] : null;
        while (box && !box.clip)
            box = box.parent;
        return !!box && rows.every(r => r.width > 0 && r.height > 0 && box.contains(r.mapToItem(box, r.width / 2, r.height)));
    }
    function trayMenu(id: string): var {
        const kids = root.trayIcon(id).children;
        for (let i = 0; i < kids.length; i++) {
            if (kids[i].item?.trayItemMenuHandle !== undefined)
                return kids[i].item;
        }
        return null;
    }
    // The focus grab that is up, which ends with a press anywhere outside its windows (Hyprland then says `cleared`)
    function grabHas(win: var): bool {
        return root.grabWindows().includes(win);
    }
    function grabWindows(): var {
        const windows = TestGrab.Compositor.grab?.windows ?? [];
        const out = [];
        for (let i = 0; i < windows.length; i++)
            out.push(windows[i]);
        return out;
    }
    // The keyboard comes to the bar's window with a grab, and goes to another one (here the drawers' stands for an app's)
    Connections {
        target: TestGrab.Compositor
        function onComes(): void {
            barArea.Window.window.requestActivate();
        }
        function onGoes(): void {
            panels.Window.window.requestActivate();
        }
    }
    // Escape, pressed in the window that item is in
    Component {
        id: keysIn
        TestEvent {}
    }
    function escapeIn(item: var): void {
        keysIn.createObject(item).keyClick(Qt.Key_Escape, Qt.NoModifier, -1);
    }
    // The window that item is in has the keyboard; asked for it if not
    function keysAreIn(item: var): bool {
        const win = item?.Window.window;
        if (win && !win.active)
            win.requestActivate();
        return !!win?.active;
    }
    // The overflow popup is open, or a menu: what the grab is there for
    function trayOpen(): bool {
        return gTray.loadedWidget.trayOverflowOpen || root.trayMenus() !== "";
    }
    // ---- the bar's app list (DocktoPanel), with windows that are made up here: run.sh installed the apps
    component AppWindow: QtObject {
        property string appId
        property bool activated: false
        property int activations: 0
        property int closes: 0
        function activate(): void {
            activations += 1;
        }
        function close(): void {
            closes += 1;
        }
    }
    AppWindow {
        id: winRun
        appId: "e4-run"
    }
    AppWindow {
        id: winTwo
        appId: "e4-two"
    }
    AppWindow {
        id: winPin
        appId: "e4-pin"
    }
    // (a window that names no app: some do)
    AppWindow {
        id: winNone
        appId: ""
    }
    property var appWindows: []
    // The app's icon there, pinned or running: the button, whose parent is the icon's place in the list
    function appIcon(id: string): Item {
        return root.findItem(gApps.loadedWidget, at => at.altAction !== undefined
            && ES.TaskbarApps.keyOf(at.parent.appId ?? at.parent.modelData?.appId ?? "") === id);
    }
    function appClick(id: string, button: int): void {
        const icon = root.appIcon(id);
        if (icon)
            mouse.mouseClick(icon, icon.width / 2, icon.height / 2, button, Qt.NoModifier, -1);
    }
    // The list's menu (widgets/DockContextMenu.qml, the dock's own), or null, and its window while it is open
    function appMenu(): Item {
        return root.findItem(gApps.loadedWidget, at => at.isOpen !== undefined && at.anchorRect !== undefined);
    }
    function menuWindow(menu: Item): var {
        const kids = menu?.children ?? [];
        for (let i = 0; i < kids.length; i++) {
            if (kids[i].item?.anchor !== undefined)
                return kids[i].item;
        }
        return null;
    }
    // The app whose menu is open, or ""
    function appOpen(): string {
        const menu = root.appMenu();
        return menu?.isOpen && root.menuWindow(menu) ? ES.TaskbarApps.keyOf(menu.appId) : "";
    }
    // What a menu shows from top to bottom: each row's label, "-" for a line between them
    function menuRows(menu: Item): var {
        const win = root.menuWindow(menu);
        const row = win ? root.findItem(win.contentItem, at => at.label !== undefined && at.iconName !== undefined) : null;
        const all = row?.parent.children ?? [];
        const rows = [];
        for (let i = 0; i < all.length; i++) {
            if (all[i].visible && (all[i].label !== undefined || all[i].implicitHeight === 9))
                rows.push(all[i]);
        }
        return rows;
    }
    function menuText(menu: Item): string {
        return root.menuRows(menu).map(r => r.label ?? "-").join("|");
    }
    function rowClick(label: string): bool {
        const row = root.menuRows(root.appMenu()).find(r => r.label === label);
        if (!row)
            return false;
        mouse.mouseClick(row, row.width / 2, row.height / 2, Qt.LeftButton, Qt.NoModifier, -1);
        return true;
    }
    // The menu has grown to its full size: before that a click on a row can miss it. Not open: nothing to wait for (the
    // step after says so)
    function menuGrown(): bool {
        if (root.appOpen() === "")
            return true;
        const rows = root.menuRows(root.appMenu());
        return !!root.menuWindow(root.appMenu()).backingWindowVisible && rows.length > 0
            && rows.every(r => r.height > 0 && root.near(r.mapToItem(null, 0, r.height).y - r.mapToItem(null, 0, 0).y, r.height));
    }
    // Where a menu's window hangs: on that side of this item, in the bar's window
    function hangsOn(menu: Item, side: int, icon: Item): bool {
        const at = root.menuWindow(menu)?.anchor;
        const from = icon.mapToItem(null, 0, 0);
        return !!at && at.window === barWin && at.edges === side && at.gravity === side
            && root.near(at.rect.x, from.x) && root.near(at.rect.y, from.y) && root.near(at.rect.width, icon.width) && root.near(at.rect.height, icon.height);
    }
    // The dock's menu on its own, as Dock.qml makes it
    Component {
        id: dockMenuComp
        W.DockContextMenu {
            screen: root.screen0
        }
    }
    // An item with two parts of its own (as the status icons), either of which can go
    Component {
        id: partsComp
        B.BarGroup {
            id: partsGroup
            widgetName: "utilButtons"
            property alias partA: partA
            property alias partB: partB
            Loader {
                sourceComponent: Item {
                    implicitWidth: 60
                    implicitHeight: 30
                    property bool caelestiaPopoutHold: false
                    function caelestiaPopoutAt(x: real, y: real): var {
                        const a = partsGroup.partA;
                        if (a.visible && x < 30)
                            return {
                                name: "network",
                                anchor: a
                            };
                        return {
                            name: "kblayout",
                            anchor: partsGroup.partB
                        };
                    }
                }
            }
            Item {
                id: partA
                width: 30
                height: 30
            }
            Item {
                id: partB
                width: 30
                height: 30
            }
        }
    }
    // The window title's group (its real item needs a compositor's windows)
    Component {
        id: titleComp
        B.BarGroup {
            widgetName: "activeWindow"
            Loader {
                sourceComponent: Item {
                    implicitWidth: 60
                    implicitHeight: 30
                }
            }
        }
    }
    // A group made and destroyed during the run (a preset rebuilding the bar's items)
    Component {
        id: groupComp
        B.BarGroup {
            widgetName: "hyprlandXkbIndicator"
            Loader {
                source: B.BarControl.getWidgetUrl("hyprlandXkbIndicator")
            }
        }
    }

    // ---- helpers
    function clampAlong(off: real, room: real, size: real): real {
        const diff = room - Math.floor(off + size);
        if (diff < 0)
            return off + diff;
        return Math.max(off, 0);
    }
    // Where on `group` the part that opens `name` is (a point just inside it), or null
    function findPart(group: Item, name: string): var {
        for (let x = 0; x <= group.width; x += 1) {
            const hit = B.PopoutControl.resolve(group.widgetName, group.loadedWidget, group, x, group.height / 2, group.box);
            if (hit && hit.name === name)
                return {
                    x: x + 1,
                    anchor: hit.anchor
                };
        }
        return null;
    }
    // The pointer comes onto the part of `group` that opens `name`. True: the hook holds that popout now
    function hover(group: Item, name: string): bool {
        const part = root.findPart(group, name);
        if (!part)
            return false;
        const hook = group.popoutHover;
        hook.at = Qt.point(part.x, group.height / 2);
        hook.over = true;
        hook.follow();
        return hook.holding && hook.owns && root.pop.currentName === name;
    }
    function leave(group: Item): void {
        group.popoutHover.over = false;
        group.popoutHover.follow();
    }
    // The centre of a part on the screen (the bar window is anchored top and left, with no frame and no margin)
    function centreOf(group: Item, name: string): point {
        const anchor = root.findPart(group, name).anchor;
        return anchor.mapToItem(null, anchor.width / 2, anchor.height / 2);
    }
    function isClosed(): bool {
        return clip.offsetScale === 1 && !root.pop.hasCurrent && !root.pop.barDriven && !clip.visible;
    }
    // Open and at rest: the size and the place have stopped moving
    function isOpen(): bool {
        const p = root.pop;
        return clip.offsetScale === 0 && p.hasCurrent && p.nonAnimWidth > 0 && p.nonAnimHeight > 0
            && Math.abs(p.implicitWidth - p.nonAnimWidth) < 0.01 && Math.abs(p.implicitHeight - p.nonAnimHeight) < 0.01 && root.still;
    }
    // The popout did not move since the tick before
    property bool still: false
    property real lastX: -1
    property real lastY: -1
    // Straight to the driver, as the end-4 side would ask: for the edges no test bar is on
    function ask(owner: string, name: string, edge: string, start: real, centre: real): bool {
        return driver.show({
            owner: owner,
            name: name,
            edge: edge,
            start: start,
            center: centre,
            margin: 10
        });
    }
    // Where a popout the end-4 bar opened sits along its bar: centred, 10 px (PopoutControl.sideMargin) off the ends
    function keepAlong(off: real, room: real, size: real): real {
        return Math.max(10, Math.min(off, room - size - 10));
    }
    // The drawer area as with a bar reserving that edge
    function setEdge(edge: string): void {
        root.insetTop = edge === "top" ? 44 : 0;
        root.insetBottom = edge === "bottom" ? 44 : 0;
        root.insetLeft = edge === "left" ? 44 : 0;
        root.insetRight = edge === "right" ? 44 : 0;
    }
    // What is seen while the popout opens and closes (set by a step, read by the next ones)
    property var seen: ({})
    property var watch: null
    property double mark: 0

    // ---- the run: one step per tick. A step that returns false is asked again (up to 15 s), for what takes time
    property var steps: []
    property int at: 0
    property double stepSince: Date.now()
    Timer {
        interval: 25
        running: true
        repeat: true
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
            root.still = clip.x === root.lastX && clip.y === root.lastY;
            root.lastX = clip.x;
            root.lastY = clip.y;
            if (root.watch)
                root.watch();
            if (root.at >= root.steps.length) {
                console.log(`POPOUTS DONE fails=${root.fails}`);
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
                root.check(false, step[0] + ": never got there");
            root.stepSince = Date.now();
            root.at += 1;
        }
    }

    Component.onCompleted: {
        const S = E.End4PcState;
        const P = B.PopoutControl;
        const bar = Config.options.end4pc.bar;
        const p = root.pop;
        const hookIcons = gIcons.popoutHover;
        const hookKb = gKb.popoutHover;
        const hookNet = gNet.popoutHover;
        const steps = [];
        const step = (label, fn) => steps.push([label, fn]);
        const wait = (label, fn) => steps.push([label, () => fn() === true]);

        // The home is empty, so the shell first writes config.json with the defaults. A setting changed before that write
        // is done goes back to its default with it (FileView loads what it wrote), and then no preset bar ever comes
        wait("the settings are ready", () => Config.ready);

        // ================= the Caelestia bar up: nothing of this is live, and the geometry is upstream's
        step("start", () => {
            root.slot = slotComp.createObject(root);
            check(!S.caelestiaHidden && !P.active, "no preset bar: PopoutControl is not active");
            check(!hookIcons.live && !hookIcons.tipHold && !hookNet.tipHold && gNet.loadedWidget.caelestiaPopoutHold === false,
                "no preset bar: no hook is live and no tooltip is held back");
            check(!root.hover(gIcons, "audio") && !p.hasCurrent && driver.owner === "", "no preset bar: a hover opens nothing");
            root.leave(gIcons);
            check(!root.ask("t", "audio", "top", 46, 600) && !p.hasCurrent, "no preset bar: the driver refuses a request");
            check(clip.barGeom === false && clip.x === 0 && clip.offsetScale === 1 && !clip.visible, "the Caelestia bar's popout, closed: at the left, no width");
        });
        step("names", () => {
            const N = BarPopouts.PopoutNames;
            check(N.has("audio") && N.has("network") && N.has("updates") && N.has("activewindow") && !N.has("nope") && !N.has("traymenu-none"),
                "PopoutNames: the fixed popouts by name, nothing else, no tray menu without its icon");
            check(N.trayEligible({ hasMenu: true, status: Status.Active, id: "e4pc-a" }) && !N.trayEligible({ hasMenu: false, status: Status.Active, id: "e4pc-a" })
                && !N.trayEligible({ hasMenu: true, status: Status.Passive, id: "e4pc-a" }) && !N.trayEligible(null),
                "PopoutNames.trayEligible: an icon with a menu that is not passive");
            check(P.maps("systemIcons") && P.maps("utilButtons") && P.maps("networkSpeed") && P.maps("activeWindow")
                && P.maps("batteryIndicator") && P.maps("bluetooth") && P.maps("hyprlandXkbIndicator") && P.maps("updatesCount")
                && !P.maps("clockWidget") && !P.maps("dynamicIsland") && !P.maps("workspaces") && !P.maps("toString")
                && !P.maps("sysTray"),
                "PopoutControl.maps: the eight mapped items, no other id");
            let ok = true;
            for (const id in P.itemPopouts)
                ok = ok && N.has(P.itemPopouts[id]);
            check(ok, "PopoutControl.itemPopouts: every popout named is one Caelestia has");
            // where the popout starts: the gap past the bar as painted, but never inside the bar's input area
            const starts = [P.edgeStart(barWin)];
            barWin.popoutReach = 60;
            starts.push(P.edgeStart(barWin));
            barWin.popoutReach = 42;
            barWin.margins.top = 5;
            starts.push(P.edgeStart(barWin));
            barWin.margins.top = 0;
            check(starts.join(",") === "46,60,51", "PopoutControl.edgeStart: 6 px past the painted bar, past its input area, with the window's margin (" + starts.join(",") + ")");
        });

        // ================= a preset's end-4 bar comes up
        step("preset on", () => {
            Config.options.end4pc.bar.utilButtons.showMicToggle = true;
            Config.options.panelFamily = "ii";
            Config.options.background.presetsEnabled = true;
            check(S.caelestiaHidden && !S.barActive && !P.active && !root.hover(gIcons, "audio"),
                "switch on, in the gap: no end-4 bar yet, a hover opens nothing");
            root.leave(gIcons);
        });
        wait("the end-4 bar is up", () => S.barActive);
        step("cold open", () => {
            check(P.active && P.edge === "top" && hookIcons.live && hookKb.live && hookNet.live && !gClock.popoutHover.live,
                "the end-4 bar up: the mapped items' hooks are live, the clock's is not");
            const found = [!!root.findPart(gIcons, "audio"), !!root.findPart(gIcons, "network"), !!root.findPart(gIcons, "bluetooth") === BluetoothStatus.available,
                !root.findPart(gIcons, "updates"), !!root.findPart(gNet, "network"), !!root.findPart(gKb, "kblayout"), !!root.findPart(gUtil, "audio"),
                !root.findPart(gUtil, "network")];
            check(found.every(f => f), "the map on real items: systemIcons' volume, network and bluetooth icons, networkSpeed, the layout item, the mic toggle (" + found.join(",") + ")");
            // the layout code inside systemIcons has no height in a horizontal bar (the port's item), so the row never
            // places it: a part that takes no room opens nothing (the item of its own, above, does)
            check(!root.findPart(gIcons, "kblayout"), "a part that takes no room (systemIcons' layout code here) opens nothing");
            check(gKb.loadedWidget.visible && gKb.loadedWidget.height === 0 && gKb.loadedWidget.width > 0,
                "(the layout item of its own has a width but no height in a horizontal bar: its group's hover still opens its popout)");
            check(!root.findPart(gBattery, "battery") && !gBattery.loadedWidget.visible, "an item that takes no room (no battery here) opens nothing");
            check(hookIcons.tipHold && hookNet.tipHold && gNet.loadedWidget.caelestiaPopoutHold === true,
                "a mapped item's tooltip is held back until its popout was asked for");
            // The first hover after start: Content is in a Loader that was never active, and the popout must open
            check(p.content.active === false && p.content.item === null, "before the first popout: no Content (an inactive Loader)");
            root.setEdge("top");
            root.seen = {
                mid: 0,
                bad: "",
                top: 46 - root.insetTop
            };
            root.watch = () => {
                if (clip.offsetScale > 0 && clip.offsetScale < 1) {
                    root.seen.mid += 1;
                    const s = clip.offsetScale;
                    // the visible part: against the bar's edge, as wide as the content, as tall as it has grown; the
                    // content slides down into it from behind the edge
                    if (clip.y !== root.seen.top || !root.near(clip.height, p.implicitHeight * (1 - s)) || clip.width !== p.implicitWidth
                            || !root.near(p.y, (-p.implicitHeight - 5) * s) || p.x !== 0 || clip.y + root.insetTop < 46)
                        root.seen.bad = `y ${clip.y} h ${clip.height} of ${p.implicitHeight} at ${s}, inner ${p.x},${p.y}`;
                }
            };
            // with a real pointer: the hook's HoverHandler has to see it arrive
            const part = root.findPart(gIcons, "audio");
            check(!hookIcons.hovered, "cold open: the pointer is not on the bar yet");
            root.moveTo(gIcons, part.x, gIcons.height / 2);
            check(hookIcons.hovered && hookIcons.holding && hookIcons.owns && p.hasCurrent && p.currentName === "audio",
                "cold open: the first hover right after start, by a real pointer, opens the popout");
            check(driver.owner === hookIcons.owner && hookIcons.owner !== "" && hookIcons.owner !== hookKb.owner && p.barDriven && clip.barGeom
                && p.edge === "top" && p.edgeStart === 46 && root.near(p.currentCenterX, root.centreOf(gIcons, "audio").x),
                `cold open: held by the hook, on the top edge, past the bar (start ${p.edgeStart}), centred on the icon (${p.currentCenterX})`);
            check(P.openOn(root.screen0) && P.ownerOn(root.screen0) === hookIcons.owner, "PopoutControl.openOn: an auto-hiding bar is told to stay shown");
            check(hookIcons.tipHold && !hookKb.owns, "the holder's tooltip stays held back");
        });
        wait("the popout opens", () => root.isOpen());
        step("top geometry", () => {
            const x = root.keepAlong(root.centreOf(gIcons, "audio").x - root.insetLeft - p.nonAnimWidth / 2, panels.width, p.nonAnimWidth);
            // (No picture from the middle is fine here: the first opening loads the whole content, which can take a slow
            // machine longer than the animation. The top edge is watched again below, with the content there)
            check(root.seen.bad === "", "top bar, in the middle of opening: the visible part grows down from the bar's edge, never over the bar"
                + (root.seen.bad ? ": " + root.seen.bad : ` (${root.seen.mid} frames)`));
            check(root.near(clip.x, x) && clip.y === 2 && clip.width === p.nonAnimWidth && clip.height === p.nonAnimHeight && root.near(p.x, 0) && root.near(p.y, 0),
                `top bar, open: under the icon, 2 px past the reserved edge (${clip.x}, ${clip.y}; ${clip.width} x ${clip.height})`);
            check(p.edgeMargin === 10 && clip.x >= 10 && clip.x + clip.width <= panels.width - 10, "top bar: it keeps 10 px from the screen's sides");
            root.watch = null;
            root.moveTo(barArea, 5, 50);
            check(!hookIcons.hovered && !hookIcons.over && driver.closeTimer.running, "the real pointer leaves the item: the hand-off runs");
            check(root.hover(gIcons, "audio") && !driver.closeTimer.running, "... and is back on it: stopped");
        });

        // ================= closed by something else while the pointer rests on the button (the utilities drawer of a
        // right click on bluetooth, Escape): it stays closed until the pointer has left the button
        step("closed on purpose", () => {
            driver.hide("", "now");
            check(!p.hasCurrent && driver.owner === "", "closed on purpose, with the pointer still on the button");
            hookIcons.at = Qt.point(hookIcons.at.x + 1, hookIcons.at.y);
            hookIcons.follow();
            check(!p.hasCurrent && !hookIcons.retry.running, "... the next move on the same button does not bring it back, and nothing asks again");
            check(!hookIcons.tipHold, "... and the button's own tooltip is let through");
            root.mark = Date.now();
        });
        wait("closed on purpose: a while", () => Date.now() - root.mark > 400);
        step("closed on purpose: leaving ends it", () => {
            check(!p.hasCurrent, "... it is still closed after a while");
            root.leave(gIcons);
            check(root.hover(gIcons, "audio"), "... and opens again once the pointer has left the button and come back");
        });

        // ================= the window title with no focused window: Caelestia's popout for it would be empty
        step("title: made", () => {
            root.leave(gIcons);
            driver.hide("", "now");
            root.seen = {
                group: titleComp.createObject(barRow)
            };
        });
        wait("title: laid out", () => root.isClosed() && root.seen.group.loadedWidget !== null && root.seen.group.width > 20);
        step("title: no window", () => {
            const g = root.seen.group;
            check(P.hasWindow === false, "title: no compositor, so no focused window");
            check(!root.hover(g, "activewindow") && !p.hasCurrent && driver.owner === "", "title: with no focused window a hover opens nothing");
            g.popoutHover.at = Qt.point(g.width / 2, g.height / 2);
            g.popoutHover.over = true;
            g.popoutHover.follow();
            check(!p.hasCurrent && driver.owner === "" && !g.popoutHover.holding, "title: nor does the pointer resting on it");
            root.leave(g);
            P.hasWindow = true;
            check(root.hover(g, "activewindow") && driver.owner === g.popoutHover.owner, "title: with one it opens");
            P.hasWindow = false;
            check(!g.popoutHover.holding && !driver.ownerHovered, "title: the last window closed under it: let go");
        });
        wait("title: closed", () => root.isClosed());
        step("title: gone", () => {
            root.leave(root.seen.group);
            root.seen.group.destroy();
            check(root.hover(gIcons, "audio"), "title: another item's popout opens again after it");
        });

        // ================= a part that goes away under a resting pointer
        step("a part goes", () => {
            root.seen = {
                group: partsComp.createObject(barRow)
            };
        });
        wait("a part goes: laid out", () => root.findPart(root.seen.group, "network") !== null);
        step("a part goes: hidden", () => {
            const g = root.seen.group;
            root.leave(gIcons);
            check(root.hover(g, "network") && driver.owner === g.popoutHover.owner, "a part's popout is open");
            g.partA.visible = false;
            check(!g.popoutHover.holding && !driver.ownerHovered && driver.closeTimer.running && g.popoutHover.retry.running,
                "the part goes (an icon that left) with no pointer event: it is let go");
        });
        wait("a part goes: what is there now opens", () => root.pop.hasCurrent && root.pop.currentName === "kblayout" && driver.owner === root.seen.group.popoutHover.owner);
        step("a part goes: destroyed", () => {
            const g = root.seen.group;
            check(g.popoutHover.holding && driver.ownerHovered, "... and the part the pointer is on now takes over, with no pointer move");
            g.partB.destroy();
        });
        wait("a part goes: destroyed, let go", () => driver.owner === "" && !root.pop.hasCurrent);
        step("a part goes: done", () => {
            check(true, "a destroyed part is let go too, and with nothing else there the popout closes");
            root.leave(root.seen.group);
            root.seen.group.destroy();
        });
        wait("a part goes: closed", () => root.isClosed());
        step("a popout with nothing to show", () => {
            check(root.hover(gIcons, "audio"), "a popout is open");
            p.currentName = "traymenu-none";
            check(!p.hasCurrent && driver.owner === "", "the popout's own thing is gone (a tray icon's menu): it closes, and lets an auto-hiding bar go");
            root.leave(gIcons);
        });
        wait("nothing to show: closed", () => root.isClosed());

        // ================= taller than the screen has room for: it stops there, and the wheel reaches the rest
        step("tall", () => {
            check(root.ask("t-tall", "kblayout", "top", 740, 400), "tall: a popout with 50 px of room");
        });
        wait("tall: open", () => root.isOpen());
        step("tall: capped", () => {
            check(p.nonAnimHeight > 50 && clip.height === 50 && clip.y + root.insetTop === 740 && root.near(p.y, 0),
                `tall: the visible part ends 10 px off the screen's edge (${clip.height} of ${p.nonAnimHeight}), from its top`);
            mouse.mouseWheel(clip, 20, 20, Qt.NoButton, Qt.NoModifier, 0, -240, -1);
            const some = p.y;
            for (let i = 0; i < 40; i++)
                mouse.mouseWheel(clip, 20, 20, Qt.NoButton, Qt.NoModifier, 0, -240, -1);
            check(some < 0 && root.near(p.y, 50 - p.nonAnimHeight), `tall: the wheel moves the content up to its last entry (${some}, ${p.y})`);
            check(clip.wheelStep(-120, -15) === -60 && clip.wheelStep(240, 30) === 120 && clip.wheelStep(-120, 0) === -60,
                "tall: 60 px a wheel notch, also when Qt calls the wheel a touchpad and adds its 15 px");
            check(clip.wheelStep(-24, -3) === -3 && clip.wheelStep(30, 0) === 15, "tall: a touchpad's own pixels, and part of a notch as such");
            mouse.mouseWheel(clip, 20, 20, Qt.NoButton, Qt.NoModifier, 0, 120000, -1);
            check(root.near(p.y, 0), "tall: and back to its first");
            driver.hide("", "now");
        });
        wait("tall: closed", () => root.isClosed());

        // ================= a dock on the bar's own edge
        step("dock", () => {
            const plain = P.edgeStart(barWin);
            Config.options.end4pc.dock.enable = true;
            bar.bottom = true;
            S.barReservedBottom = 40;
            S.dockReservedBottom = 70;
            const past = P.edgeStart(barWin);
            S.dockReservedBottom = 0;
            const unpinned = P.edgeStart(barWin);
            S.dockReservedBottom = 70;
            bar.bottom = false;
            const other = P.edgeStart(barWin);
            check(plain === 46 && past === 116 && unpinned === 46 && other === 46,
                `dock: a popout starts past a dock that keeps its room on the bar's edge, and only then (${plain}, ${past}, ${unpinned}, ${other})`);
            bar.bottom = true;
            barWin.anchors.top = false;
            barWin.anchors.bottom = true;
            check(root.hover(gIcons, "audio") && p.edgeStart === 116 && driver.closeTimer.interval === driver.handOff + 280,
                `dock: and the pointer gets the time to cross it (${driver.closeTimer.interval} ms)`);
            root.leave(gIcons);
            driver.hide("", "snap");
            S.dockReservedBottom = 0;
            S.barReservedBottom = 0;
            Config.options.end4pc.dock.enable = false;
            bar.bottom = false;
            barWin.anchors.top = true;
            barWin.anchors.bottom = false;
        });
        wait("dock: closed", () => root.isClosed());
        step("an ordinary popout again", () => {
            check(root.hover(gIcons, "audio") && driver.closeTimer.interval === driver.handOff, "the next popout has the plain hand-off");
        });
        wait("an ordinary popout: open", () => root.isOpen());

        // ================= who holds it: late exits, the hand-off
        step("the next button, then the late exit of the first", () => {
            check(root.hover(gKb, "kblayout") && driver.owner === hookKb.owner, "moving on: the next button's hover takes the popout over");
            root.leave(gIcons);
            check(p.hasCurrent && p.currentName === "kblayout" && driver.owner === hookKb.owner && driver.ownerHovered && !driver.closeTimer.running,
                "the late exit of the first button does not let go of the second's popout, and starts no timer");
            root.mark = Date.now();
        });
        wait("well past the hand-off", () => Date.now() - root.mark > driver.handOff * 2);
        step("still open", () => {
            check(p.hasCurrent && p.currentName === "kblayout", "... and it is still open long after the hand-off time");
            // the order a real pointer gives when the two buttons are apart: left the one, then onto the other
            root.leave(gKb);
            check(p.hasCurrent && driver.closeTimer.running && !driver.ownerHovered, "leaving the button: not closed at once, the hand-off runs");
            check(root.hover(gIcons, "network") && !driver.closeTimer.running && driver.owner === hookIcons.owner,
                "onto another button within the hand-off: its popout, and the earlier timer is stopped");
            root.mark = Date.now();
        });
        wait("well past the hand-off again", () => Date.now() - root.mark > driver.handOff * 2);
        step("part to part", () => {
            check(p.hasCurrent && p.currentName === "network", "... and that one stays open");
            check(root.hover(gIcons, "audio") && driver.owner === hookIcons.owner, "from one icon to the next in one item: the same holder, the other popout");
        });
        wait("the popout has moved under the other icon", () => root.isOpen() && root.pop.currentName === "audio");
        step("onto the popout", () => {
            root.leave(gIcons);
            check(driver.closeTimer.running, "leaving the bar for the popout: the hand-off runs");
            root.pointerInside = true;
            check(!driver.closeTimer.running, "the pointer turns up on the popout: the hand-off is stopped");
            root.mark = Date.now();
        });
        wait("resting on the popout", () => Date.now() - root.mark > driver.handOff * 2);
        step("off the popout", () => {
            check(p.hasCurrent && driver.owner === hookIcons.owner, "on the popout it stays open, held by the button it came from");
            root.pointerInside = false;
            check(p.hasCurrent && driver.closeTimer.running, "leaving the popout: not closed at once");
            root.mark = Date.now();
        });
        wait("the popout closes after the hand-off", () => !root.pop.hasCurrent);
        step("closed by the hand-off", () => {
            const took = Date.now() - root.mark;
            check(took >= driver.handOff - 30 && took < driver.handOff + 400, `it closes one hand-off later (${took} ms of ${driver.handOff})`);
            check(driver.owner === "" && !P.openOn(root.screen0), "closed: nobody holds it, and the auto-hiding bar is let go");
            check(p.barDriven && clip.growEdge === "top" && clip.offsetScale < 1, "while it shrinks it keeps its edge");
        });
        wait("fully closed", () => root.isClosed());
        step("back to upstream's geometry", () => {
            check(!clip.barGeom && clip.growEdge === "left" && clip.x === 0, "closed: the geometry is upstream's again (what opens next without the end-4 bar is where it was)");
        });

        // ================= the other edges straight at the driver: they open at the edge and, above all, close
        for (const edge of ["top", "bottom", "left", "right"]) {
            step(edge + ": open", () => {
                root.setEdge(edge);
                root.seen = {
                    mid: 0,
                    bad: ""
                };
                root.watch = () => {
                    if (!(clip.offsetScale > 0 && clip.offsetScale < 1))
                        return;
                    root.seen.mid += 1;
                    const s = clip.offsetScale;
                    let bad = false;
                    if (edge === "top")
                        bad = clip.y !== 46 - root.insetTop || !root.near(clip.height, p.implicitHeight * (1 - s)) || !root.near(p.y, (-p.implicitHeight - 5) * s) || p.x !== 0;
                    else if (edge === "bottom")
                        bad = !root.near(clip.y + clip.height, panels.height + root.insetBottom - 46) || !root.near(clip.height, p.implicitHeight * (1 - s))
                            || !root.near(p.y, 5 * s) || p.x !== 0;
                    else if (edge === "left")
                        bad = clip.x !== 46 - root.insetLeft || !root.near(clip.width, p.implicitWidth * (1 - s)) || !root.near(p.x, (-p.implicitWidth - 5) * s);
                    else
                        bad = !root.near(clip.x + clip.width, panels.width + root.insetRight - 46) || !root.near(clip.width, p.implicitWidth * (1 - s))
                            || !root.near(p.x, 5 * s);
                    if (bad)
                        root.seen.bad = `${clip.x},${clip.y} ${clip.width}x${clip.height} at ${s}, inner ${p.x},${p.y}`;
                };
                check(root.ask("t-" + edge, "kblayout", edge, 46, 400) && p.edge === edge && clip.growEdge === edge, edge + " bar: the driver opens a popout on that edge");
            });
            wait(edge + ": opens", () => root.isOpen());
            step(edge + ": geometry", () => {
                check(root.seen.mid > 0 && root.seen.bad === "", edge + " bar, in the middle of opening: against the bar's edge all the way"
                    + (root.seen.bad ? ": " + root.seen.bad : ` (${root.seen.mid} frames)`));
                const w = p.nonAnimWidth;
                const h = p.nonAnimHeight;
                const want = edge === "top" ? [root.keepAlong(400 - root.insetLeft - w / 2, panels.width, w), 46 - root.insetTop]
                    : edge === "bottom" ? [root.keepAlong(400 - root.insetLeft - w / 2, panels.width, w), panels.height + root.insetBottom - 46 - h]
                    : edge === "left" ? [46 - root.insetLeft, root.keepAlong(400 - root.insetTop - h / 2, panels.height, h)]
                    : [panels.width + root.insetRight - 46 - w, root.keepAlong(400 - root.insetTop - h / 2, panels.height, h)];
                check(root.near(clip.x, want[0]) && root.near(clip.y, want[1]) && clip.width === w && clip.height === h && root.near(p.x, 0) && root.near(p.y, 0),
                    `${edge} bar, open: 2 px past the reserved edge, centred on 400 (${clip.x}, ${clip.y}; wanted ${want[0]}, ${want[1]})`);
                driver.hide("", "now");
                check(!p.hasCurrent && driver.owner === "", edge + " bar: asked to close");
                root.seen.mid = 0;
                root.seen.bad = "";
            });
            wait(edge + ": closes", () => root.isClosed());
            step(edge + ": closed", () => {
                check(root.seen.mid > 0 && root.seen.bad === "", edge + " bar: it closes (upstream's x > 0 would hold it open), against the bar's edge all the way"
                    + (root.seen.bad ? ": " + root.seen.bad : ` (${root.seen.mid} frames)`));
                root.watch = null;
            });
        }

        // ================= the Wi-Fi password step
        const toPassword = label => {
            step(label + ": network popout", () => {
                root.setEdge("top");
                root.pointerInside = false;
                check(root.hover(gIcons, "network"), label + ": the network popout from the status icon");
                // what picking a secured network in that popout does
                p.currentName = "wirelesspassword";
                check(driver.typing && driver.owner === hookIcons.owner, label + ": the password step is held, by the same button");
                check(p.takingKeyboard, label + ": its window takes the keyboard as the step shows");
            });
        };
        toPassword("password");
        step("password: protected", () => {
            check(!root.hover(gKb, "kblayout") && p.currentName === "wirelesspassword" && driver.owner === hookIcons.owner,
                "password: another button's hover does not replace it");
            check(hookKb.settled && !hookKb.owns && !hookKb.tipHold && !hookKb.holding,
                "... and that button's own tooltip is let through (its popout was refused)");
            root.leave(gKb);
            root.leave(gIcons);
            check(!driver.closeTimer.running && !driver.ownerHovered, "password: the pointer leaving its button starts no timer");
            root.pointerInside = true;
            root.pointerInside = false;
            check(!driver.closeTimer.running, "password: nor does the pointer leaving the popout");
            root.mark = Date.now();
        });
        wait("password: well past the hand-off", () => Date.now() - root.mark > driver.handOff * 2);
        step("password: Escape", () => {
            check(p.hasCurrent && p.currentName === "wirelesspassword", "password: still there long after, with the pointer nowhere near");
            check(!p.takingKeyboard, "password: the keyboard was taken for a moment only (then a click on a window gets it back)");
            // Escape in the password field goes back to the network list (WirelessPassword.closeDialog)
            p.currentName = "network";
            check(!driver.typing && driver.closeTimer.running, "Escape: back to the network list, an ordinary popout again, which the pointer has left");
        });
        wait("Escape: it closes", () => root.isClosed());
        // the bar is inside the drawers' focus grab, so a press there never clears it: real presses on the stand-in bar
        for (const target of [[button2, "a mouse area", () => root.pressed2], [button1, "a button", () => root.pressed1], [barArea, "the empty bar", null]]) {
            toPassword("a press on " + target[1]);
            step("a press on " + target[1] + ": ends it", () => {
                const before = target[2] ? target[2]() : 0;
                root.leave(gIcons);
                if (target[2])
                    root.click(target[0]);
                else
                    mouse.mouseClick(barArea, 5, 55, Qt.LeftButton, Qt.NoModifier, -1);
                check(!p.hasCurrent && driver.owner === "", "password: a press on " + target[1] + " of the bar ends it");
                if (target[2])
                    check(target[2]() === before + 1, "... and the click still did its own thing, once");
            });
            wait("a press on " + target[1] + ": closed", () => root.isClosed());
        }
        step("a press with an ordinary popout", () => {
            check(root.hover(gIcons, "audio"), "press: an ordinary popout is open");
            root.click(button2);
            check(p.hasCurrent && driver.owner === hookIcons.owner, "press: it stays, the hover decides (the mic button's own popout, while it is clicked)");
            root.leave(gIcons);
            driver.hide("", "now");
        });
        wait("a press with an ordinary popout: closed", () => root.isClosed());
        // two parts of one item: the tooltip follows the part whose popout it is, not the item
        step("password: another part of the same item", () => {
            root.seen = {
                group: partsComp.createObject(barRow)
            };
        });
        wait("another part: laid out", () => root.findPart(root.seen.group, "kblayout") !== null);
        step("another part: refused", () => {
            const g = root.seen.group;
            const hook = g.popoutHover;
            check(root.hover(g, "network") && hook.tipHold, "same item: the network part's popout is open, its tooltip held back");
            p.currentName = "wirelesspassword";
            check(hook.tipHold, "same item: also in the password step");
            check(!root.hover(g, "kblayout") && driver.owner === hook.owner && p.currentName === "wirelesspassword" && !hook.tipHold,
                "same item: its other part is refused then, and that part's tooltip is let through");
            root.hover(g, "network");
            check(p.currentName === "wirelesspassword" && hook.tipHold, "same item: back on the network part: held back again");
            root.leave(g);
            driver.hide("", "now");
            g.destroy();
        });
        wait("another part: closed", () => root.isClosed());
        // what ends it, how to undo that, whether it goes without the closing animation, whether it keeps the next
        // hover from opening one while it lasts
        const ends = [
            ["the sidebar opening", () => root.blocked = true, () => root.blocked = false, false, true],
            ["a fullscreen window", () => root.fullscreen = true, () => root.fullscreen = false, false, true],
            ["the shell's lock", () => GlobalStates.screenLocked = true, () => GlobalStates.screenLocked = false, true, true],
            ["Hyprlock starting", () => GlobalStates.hyprlockAt = Date.now(), () => {}, true, false],
            ["the bar moving to another edge", () => bar.bottom = true, () => bar.bottom = false, false, true],
            ["a click outside (the focus grab cleared)", () => p.hasCurrent = false, () => {}, false, false],
            ["the owner's switch going off", () => Config.options.caelestia.presetBarPopouts = false, () => Config.options.caelestia.presetBarPopouts = true, false, true]
        ];
        for (const end of ends) {
            toPassword(end[0]);
            step(end[0] + ": ends it", () => {
                end[1]();
                check(!p.hasCurrent && driver.owner === "" && !driver.typing, "password: " + end[0] + " ends it");
                if (end[3])
                    check(clip.offsetScale === 1 && !clip.visible, "... at once, with no closing animation");
                root.leave(gIcons);
                if (end[4])
                    check(!root.hover(gIcons, "audio") && !p.hasCurrent, "... and no popout opens while that lasts");
                root.leave(gIcons);
                end[2]();
            });
            wait(end[0] + ": closed", () => root.isClosed());
        }

        // ================= an edge change of the same bar (top to bottom): closed on the old edge, opened on the new
        // one only after that
        step("edge flip: top to bottom", () => {
            root.setEdge("top");
            check(root.hover(gIcons, "audio"), "edge flip: a popout on the top bar");
        });
        wait("edge flip: open", () => root.isOpen());
        step("edge flip: the bar goes to the bottom", () => {
            bar.bottom = true;
            barWin.anchors.top = false;
            barWin.anchors.bottom = true;
            check(P.edge === "bottom" && !p.hasCurrent && driver.owner === "", "edge flip: the popout closes when its bar moves to the bottom");
            check(p.barDriven && p.edge === "top" && clip.growEdge === "top" && clip.offsetScale === 0, "edge flip: it shrinks on the edge it opened from");
            // the pointer is on the button again at once (the bar came back under it)
            root.leave(gIcons);
            check(!root.hover(gIcons, "audio") && !p.hasCurrent && p.edge === "top", "edge flip: no popout on the new edge while the old one still shrinks");
            check(hookIcons.wantName === "audio" && !hookIcons.holding && hookIcons.retry.running, "edge flip: the hook keeps asking while the pointer rests");
            root.seen = {
                early: false
            };
            root.watch = () => {
                if (p.hasCurrent && p.edge === "top")
                    root.seen.early = true;
                // the drawer area follows the bar to its new edge once the old popout is gone
                if (p.edge === "bottom")
                    root.setEdge("bottom");
            };
        });
        wait("edge flip: reopens on the bottom by itself", () => root.isOpen() && root.pop.edge === "bottom");
        step("edge flip: bottom geometry", () => {
            root.watch = null;
            check(!root.seen.early && driver.owner === hookIcons.owner, "edge flip: it opened on the bottom edge, with no pointer move, never on the old edge");
            check(root.near(clip.y + clip.height, panels.height + root.insetBottom - 46) && clip.height === p.nonAnimHeight,
                `edge flip: against the bottom bar (${clip.y} + ${clip.height} of ${panels.height})`);
            bar.bottom = false;
            barWin.anchors.top = true;
            barWin.anchors.bottom = false;
            check(!p.hasCurrent && p.edge === "bottom", "edge flip: and back to the top closes it on the bottom edge");
            root.leave(gIcons);
        });
        wait("edge flip: closed", () => root.isClosed());

        // ================= the turn to a vertical bar, and left to right
        step("vertical: the turn", () => {
            root.setEdge("top");
            check(root.hover(gIcons, "audio"), "vertical: a popout on the top bar");
            bar.vertical = true;
            check(S.orientationHeld && !P.active && !p.hasCurrent && driver.owner === "", "vertical: the turn to the other bar closes the popout");
            check(!hookIcons.live && !root.hover(gIcons, "audio"), "vertical: in the gap between the two bars no hook is live");
            root.leave(gIcons);
        });
        wait("vertical: the bar is up", () => S.verticalBarActive && root.isClosed());
        step("vertical: left", () => {
            barWin.anchors.right = false;
            root.setEdge("left");
            check(P.active && P.edge === "left" && root.hover(gIcons, "audio") && p.edge === "left"
                && root.near(p.currentCenter, root.centreOf(gIcons, "audio").y), "vertical: a left bar's popout, centred on the icon down the bar");
        });
        wait("vertical: open on the left", () => root.isOpen());
        step("vertical: left to right", () => {
            check(clip.x === 46 - root.insetLeft && clip.width === p.nonAnimWidth, `vertical: against the left bar (${clip.x})`);
            bar.bottom = true;
            barWin.anchors.left = false;
            barWin.anchors.right = true;
            check(P.edge === "right" && !p.hasCurrent && p.edge === "left", "left to right: the popout closes on the left edge");
            root.leave(gIcons);
            check(!root.hover(gIcons, "audio") && p.edge === "left", "left to right: none opens on the right while it shrinks");
            root.watch = () => {
                if (p.edge === "right")
                    root.setEdge("right");
            };
        });
        wait("vertical: reopens on the right by itself", () => root.isOpen() && root.pop.edge === "right");
        step("vertical: right geometry", () => {
            root.watch = null;
            check(root.near(clip.x + clip.width, panels.width + root.insetRight - 46), `left to right: against the right bar (${clip.x} + ${clip.width} of ${panels.width})`);
            root.leave(gIcons);
            bar.bottom = false;
            bar.vertical = false;
            barWin.anchors.left = true;
            barWin.anchors.right = true;
            check(!p.hasCurrent, "back to a horizontal bar: closed");
        });
        wait("horizontal again", () => S.horizontalBarActive && root.isClosed());

        // ================= the island, Super+J
        step("island: opening", () => {
            root.setEdge("top");
            check(root.hover(gIcons, "audio"), "island: a popout is open");
        });
        wait("island: popout open", () => root.isOpen());
        step("island: the panel opens", () => {
            S.islandExpandedScreens = {
                "": true
            };
            check(!p.hasCurrent && driver.owner === "" && clip.offsetScale === 1 && !clip.visible,
                "island: its panel opening shuts the popout at once (nothing left of it on screen)");
            root.leave(gIcons);
            check(!root.hover(gIcons, "audio") && !p.hasCurrent, "island: no popout opens while the panel is open");
            check(hookIcons.settled && !hookIcons.tipHold, "island: the item's own tooltip is let through meanwhile");
            S.islandClosingScreens = {
                "": true
            };
            S.islandExpandedScreens = ({});
            root.mark = Date.now();
        });
        wait("island: shrinking", () => Date.now() - root.mark > 400);
        step("island: closing", () => {
            check(!p.hasCurrent && hookIcons.retry.running, "island: nor while the panel shrinks back (the hook keeps asking)");
            S.islandClosingScreens = ({});
        });
        wait("island: the popout opens by itself once the panel is gone", () => root.isOpen());
        step("Super+J", () => {
            check(driver.owner === hookIcons.owner, "island gone: the resting pointer's popout is open, with no pointer move");
            S.barHiddenScreens = {
                "": true
            };
            check(!p.hasCurrent && driver.owner === "", "Super+J hiding this screen's bar closes its popout");
            root.leave(gIcons);
            check(!root.hover(gIcons, "audio"), "... and none opens on a screen whose bar is hidden");
            root.leave(gIcons);
            S.barHiddenScreens = ({});
        });
        wait("Super+J: closed", () => root.isClosed());

        // the pointer went from the icon to the island: the popout is already closing, with no holder, when the panel opens
        for (const how of [["the island opening", () => S.islandExpandedScreens = {
                        "": true
                    }, () => S.islandExpandedScreens = ({})], ["the lock", () => GlobalStates.screenLocked = true, () => GlobalStates.screenLocked = false]]) {
            step("closing already: open", () => {
                check(root.hover(gIcons, "audio"), "closing already: a popout is open");
            });
            wait("closing already: opened", () => root.isOpen());
            step("closing already: let go", () => {
                root.leave(gIcons);
                driver.hide("", "now");
            });
            wait("closing already: shrinking", () => clip.offsetScale > 0 && clip.offsetScale < 1);
            step("closing already: snap", () => {
                check(driver.owner === "" && clip.visible, "closing already: nobody holds it, and it is still on screen");
                how[1]();
                check(clip.offsetScale === 1 && !clip.visible, "closing already: " + how[0] + " leaves nothing of it");
                how[2]();
            });
            wait("closing already: closed", () => root.isClosed());
        }

        // ================= detached: the panel is no longer the bar's
        step("detach", () => {
            check(root.hover(gIcons, "audio"), "detach: a popout is open");
        });
        wait("detach: open", () => root.isOpen());
        step("detach: into the panel", () => {
            p.detach("network");
            check(p.isDetached && driver.owner === "" && !P.openOn(root.screen0), "detach: the panel is nobody's (the bar may hide, tooltips are free)");
            check(!root.ask("t", "kblayout", "top", 46, 400) && p.isDetached, "detach: no hover replaces a detached panel");
            driver.hide("", "now");
            check(p.isDetached, "detach: and the end-4 side's reasons to close leave it alone");
            root.leave(gIcons);
        });
        wait("detach: in the middle of the screen", () => clip.detachProg === 1 && Math.abs(root.pop.implicitWidth - root.pop.nonAnimWidth) < 0.01
            && Math.abs(root.pop.implicitHeight - root.pop.nonAnimHeight) < 0.01 && root.still);
        step("detach: centred", () => {
            check(root.near(clip.x, (panels.width - clip.width) / 2) && root.near(clip.y, (panels.height - clip.height) / 2) && clip.width === 640,
                `detach: the panel sits in the middle (${clip.x}, ${clip.y}; ${clip.width} x ${clip.height})`);
            p.close();
        });
        wait("detach: closed", () => root.isClosed());

        // ================= the owner's switch going off while a popout is open
        step("switch off", () => {
            check(root.hover(gNet, "network") && gNet.loadedWidget.caelestiaPopoutHold === true, "switch: networkSpeed's popout is open, its own popup held back");
            Config.options.caelestia.presetBarPopouts = false;
            check(!P.active && !p.hasCurrent && driver.owner === "", "switch off: the open popout closes");
            check(!hookNet.live && !hookNet.tipHold && gNet.loadedWidget.caelestiaPopoutHold === false && !hookIcons.live && !hookIcons.tipHold,
                "switch off: no hook is live and every tooltip is free again");
            root.leave(gNet);
            check(!root.hover(gNet, "network") && !root.hover(gIcons, "audio") && !p.hasCurrent, "switch off: a hover opens nothing");
            root.leave(gNet);
            root.leave(gIcons);
        });
        wait("switch off: closed", () => root.isClosed());
        step("switch on again", () => {
            Config.options.caelestia.presetBarPopouts = true;
            check(P.active && hookNet.live && root.hover(gNet, "network"), "switch on again: the hover opens the popout");
            root.leave(gNet);
            driver.hide("", "now");
        });
        wait("switch on again: closed", () => root.isClosed());

        // ================= an item rebuilt, a monitor going
        step("delegate removal", () => {
            root.seen = {
                group: groupComp.createObject(barRow)
            };
        });
        wait("delegate: laid out", () => root.findPart(root.seen.group, "kblayout") !== null);
        step("delegate: destroyed", () => {
            check(root.hover(root.seen.group, "kblayout") && driver.owner === root.seen.group.popoutHover.owner, "a new item's hook opens its popout");
            root.seen.group.destroy();
        });
        wait("delegate: its popout goes with it", () => !root.pop.hasCurrent && driver.owner === "");
        wait("delegate: closed", () => root.isClosed());
        step("monitor removal", () => {
            check(root.hover(gIcons, "audio"), "monitor: a popout is open");
            // the screen's drawers window goes (its monitor was unplugged): ShellState has nothing for that screen
            root.slot.destroy();
            root.slot = null;
        });
        wait("monitor: the drawers window is gone", () => !CA.ShellState.componentsFor(root.screen0)?.interactionWrapper);
        step("monitor: nothing to talk to", () => {
            check(P.ownerOn(root.screen0) === "" && !P.openOn(root.screen0) && !hookIcons.owns, "monitor gone: nobody holds a popout there");
            root.leave(gIcons);
            check(!root.hover(gIcons, "audio") && !hookIcons.holding, "monitor gone: a hover is refused, nothing breaks");
            root.leave(gIcons);
            P.closeAll("now");
            P.closeOn(root.screen0);
            P.drop("e4pc-none", root.screen0);
            P.leave("e4pc-none", null);
            check(P.ownerOn(null) === "" && !P.show("e4pc-none", "audio", null), "monitor gone: closing and asking with no screen do nothing");
            // the stand-in's own popout is still up (its real window would be gone with the monitor)
            driver.hide("", "now");
            root.slot = slotComp.createObject(root);
        });
        wait("monitor: closed", () => root.isClosed());

        // ================= the tray: every icon has one menu, end-4's, and a right click opens it
        step("tray: the apps start", () => {
            Config.options.tray.invertPinnedItems = false;
            Config.options.tray.pinnedItems = ["e4-app", "e4-plain", "e4-only"];
            trayApps.running = true;
        });
        wait("tray: the icons are there", () => SystemTray.items.values.length === 5 && !!root.trayIcon("e4-app")?.width && !!root.trayIcon("e4-only")?.width
            && !!root.trayIcon("e4-over2")?.item.hasMenu && root.trayIcon("e4-only").item.onlyMenu && !root.trayIcon("e4-plain").item.hasMenu && root.still);
        step("tray: hover", () => {
            const icon = root.trayIcon("e4-app");
            root.moveTo(icon, icon.width / 2, icon.height / 2);
            check(icon.containsMouse && root.trayTip("e4-app") === "e4-app" && !gTray.popoutHover.live && !p.hasCurrent && driver.owner === "",
                `tray: a hover shows the end-4 tooltip with the app's name ("${root.trayTip("e4-app")}"), and opens no popout of Caelestia's`);
            check(root.trayMenus() === "", "tray: a hover opens no menu");
            root.trayClick("e4-app", Qt.RightButton);
            check(root.trayMenus() === "app" && root.trayTip("e4-app") === "", `tray: a right click opens the icon's menu, in place of its tooltip (${root.trayMenus()})`);
        });
        wait("tray: the menu's window is up", () => !!gTray.loadedWidget.activeMenu?.backingWindowVisible);
        step("tray: the same icon again", () => {
            check(root.trayIcon("e4-app").item.title === "", "tray: the right click did not activate the app");
            check(root.grabHas(barWin) && root.grabHas(gTray.loadedWidget.activeMenu),
                "tray: the bar's window is in the menu's grab: a press on the bar reaches the icon under it, and does not end the grab first");
            root.trayClick("e4-app", Qt.RightButton);
            check(root.trayMenus() === "", "tray: a right click on the icon whose menu is open closes it");
        });
        step("tray: closed for good", () => {
            check(root.trayMenus() === "" && !gTray.loadedWidget.activeMenu, "tray: and it does not come back");
            root.trayClick("e4-app", Qt.RightButton);
            root.trayClick("e4-only", Qt.RightButton);
            check(root.trayMenus() === "only", `tray: a right click on another icon moves to that one's menu (${root.trayMenus()})`);
            root.trayClick("e4-only", Qt.LeftButton);
            check(root.trayMenus() === "", "tray: an item that is only a menu: a left click closes it too");
            root.trayClick("e4-only", Qt.LeftButton);
            check(root.trayMenus() === "only", "tray: and opens it");
            root.trayClick("e4-only", Qt.RightButton);
            check(root.trayMenus() === "", "tray: and a right click closes that");
            root.trayClick("e4-app", Qt.LeftButton);
            root.trayClick("e4-plain", Qt.RightButton);
            check(root.trayMenus() === "", "tray: a left click, or a right click on an item with no menu, opens none");
        });
        wait("tray: a left click opens the app's window", () => root.trayIcon("e4-app").item.title === "activated 1");
        wait("tray: so does a right click with no menu", () => root.trayIcon("e4-plain").item.title === "activated 1");
        step("tray: activating", () => {
            check(root.trayIcon("e4-only").item.title === "", "tray: a left click activates the app, a right click one with no menu, and nothing activates an item that is only a menu");
            root.trayClick("e4-app", Qt.RightButton);
            root.trayClick("e4-plain", Qt.LeftButton);
            check(root.trayMenus() === "", "tray: a left click on another icon closes the open menu");
            root.trayClick("e4-app", Qt.RightButton);
            root.trayClick("e4-app", Qt.LeftButton);
            check(root.trayMenus() === "", "tray: a left click on the icon whose menu is open closes the menu");
        });
        wait("tray: and activates", () => root.trayIcon("e4-app").item.title === "activated 2" && root.trayIcon("e4-plain").item.title === "activated 2");

        // ----- while a menu is open no icon of the tray shows its tooltip, which would be drawn over the menu
        step("tray: no tooltip beside a menu", () => {
            root.trayClick("e4-app", Qt.RightButton);
            const other = root.trayIcon("e4-only");
            root.moveTo(other, other.width / 2, other.height / 2);
            check(root.trayMenus() === "app" && other.containsMouse && root.trayTip("e4-only") === "",
                `tray: the pointer on another icon while a menu is open: no tooltip ("${root.trayTip("e4-only")}")`);
            TestGrab.Compositor.grab.cleared();
            check(root.trayMenus() === "" && other.containsMouse && root.trayTip("e4-only") === "e4-only",
                `tray: it is there once the menu is closed ("${root.trayTip("e4-only")}")`);
        });

        // ----- an entry the app has turned off (each menu's second one) is grey and does nothing
        step("tray: entries: a menu", () => root.trayClick("e4-only", Qt.RightButton));
        wait("tray: entries: there", () => root.trayRows("e4-only").length === 2 && root.trayGrown("e4-only") && !!root.trayMenu("e4-only").backingWindowVisible);
        step("tray: entries", () => {
            const [on, off] = root.trayRows("e4-only");
            check(on.menuEntry.text === "e4-only entry 1" && on.menuEntry.enabled && off.menuEntry.text === "e4-only entry 2" && !off.menuEntry.enabled,
                "tray: the app's two entries, the second turned off");
            check(on.contentItem.opacity === 1 && off.contentItem.opacity > 0 && off.contentItem.opacity < 0.6,
                `tray: the one turned off is grey (opacity ${off.contentItem.opacity}, the other's ${on.contentItem.opacity})`);
            root.click(off);
            check(root.trayMenus() === "only", "tray: a click on it leaves the menu open");
            if (root.trayMenus() === "only")
                root.click(on);
            check(root.trayMenus() === "", "tray: a click on the other one closes it");
        });
        // (the app hears of clicks in their order, so one on the entry that is off would be in there too)
        wait("tray: entries: the app was told", () => root.trayIcon("e4-only").item.title.startsWith("chose "));
        step("tray: entries: what the app was told", () => {
            check(root.trayIcon("e4-only").item.title === "chose 1", `tray: the app heard of the first entry alone ("${root.trayIcon("e4-only").item.title}")`);
        });

        step("tray: a popout makes way", () => {
            check(root.hover(gIcons, "audio") && p.hasCurrent, "tray: another item's popout is open");
            root.leave(gIcons);
            check(p.hasCurrent && driver.owner === hookIcons.owner, "tray: and still is in the hand-off after the pointer left it");
            root.trayClick("e4-app", Qt.RightButton);
            check(!p.hasCurrent && driver.owner === "" && root.trayMenus() === "app", "tray: a menu that opens closes it at once");
            check(P.openOn(root.screen0), "tray: an auto-hiding bar stays shown under the menu");
            check(!root.hover(gIcons, "audio") && !p.hasCurrent && hookIcons.retry.running, "tray: no popout opens beside an open menu");
            root.trayClick("e4-app", Qt.RightButton);
        });
        wait("tray: the popout the pointer rests on opens after the menu", () => p.hasCurrent && p.currentName === "audio" && hookIcons.owns);
        step("tray: the popout after the menu", () => {
            check(root.trayMenus() === "", "tray: with the menu closed, hovering opens popouts again");
            root.leave(gIcons);
        });
        wait("tray: no popout", () => root.isClosed() && !P.openOn(root.screen0));

        step("tray: a press elsewhere", () => {
            const before = root.pressed1;
            root.trayClick("e4-app", Qt.RightButton);
            root.click(button1);
            check(root.trayMenus() === "" && root.pressed1 === before + 1, "tray: a press elsewhere on the bar closes the menu, and the button still does its own thing");
            root.trayClick("e4-app", Qt.RightButton);
            mouse.mouseClick(barArea, 150, 50, Qt.LeftButton, Qt.NoModifier, -1);
            check(root.trayMenus() === "", "tray: so does a press on the empty bar");
            root.trayClick("e4-app", Qt.RightButton);
            TestGrab.Compositor.grab.cleared();
            check(root.trayMenus() === "" && !gTray.loadedWidget.activeMenu, "tray: and a press outside all of it");
        });

        // ----- the icons behind the overflow button
        step("tray: overflow", () => {
            root.trayClick("e4-app", Qt.RightButton);
            root.click(root.trayButton());
            check(gTray.loadedWidget.trayOverflowOpen && root.trayMenus() === "", "tray: the overflow button opens its popup, and a pinned icon's menu makes way");
        });
        wait("tray: the overflow popup is up", () => !!root.trayPopup().item?.backingWindowVisible && root.trayIcon("e4-over1").width > 0 && !!root.trayIcon("e4-over1").QsWindow?.window);
        step("tray: overflow menus", () => {
            const tray = gTray.loadedWidget;
            check(root.grabHas(root.trayPopup().item) && root.grabHas(barWin), "tray: the popup and the bar are in the grab");
            root.trayClick("e4-over1", Qt.RightButton);
            check(root.trayMenus() === "over1" && root.grabHas(tray.activeMenu) && root.grabHas(root.trayPopup().item),
                `tray: a right click on an icon in the popup opens its end-4 menu (${root.trayMenus()})`);
            root.trayClick("e4-over2", Qt.RightButton);
            check(root.trayMenus() === "over2" && tray.trayOverflowOpen, `tray: on another one there, it moves to that one's (${root.trayMenus()})`);
            root.trayClick("e4-over2", Qt.RightButton);
            check(root.trayMenus() === "" && tray.trayOverflowOpen && P.openTray === tray,
                "tray: on the same one it closes, and the popup stays, still closing with a press outside it");
            root.trayClick("e4-over1", Qt.RightButton);
            tray.activeMenu.close();
            check(root.trayMenus() === "" && tray.trayOverflowOpen && P.openTray === tray, "tray: the same after an entry of the menu was chosen");
            root.trayClick("e4-over1", Qt.RightButton);
            TestGrab.Compositor.grab.cleared();
            check(!root.trayOpen() && !P.openTray, "tray: a press outside closes the popup and the menu of its icon");
        });
        step("tray: overflow tooltips: the popup", () => root.click(root.trayButton()));
        wait("tray: overflow tooltips: it is up", () => !!root.trayPopup().item?.backingWindowVisible && !!root.trayIcon("e4-over2").QsWindow?.window);
        step("tray: overflow tooltips", () => {
            const other = root.trayIcon("e4-over2");
            root.trayClick("e4-over1", Qt.RightButton);
            root.moveTo(other, other.width / 2, other.height / 2);
            check(root.trayMenus() === "over1" && other.containsMouse && root.trayTip("e4-over2") === "",
                `tray: in the popup too, no tooltip on another icon while a menu is open ("${root.trayTip("e4-over2")}")`);
            root.trayClick("e4-over1", Qt.RightButton);
            root.moveTo(other, other.width / 2, other.height / 2);
            check(root.trayMenus() === "" && gTray.loadedWidget.trayOverflowOpen && root.trayTip("e4-over2") === "e4-over2",
                `tray: and it is there with the menu closed ("${root.trayTip("e4-over2")}")`);
            root.click(root.trayButton());
        });
        step("tray: overflow and the bar", () => {
            const tray = gTray.loadedWidget;
            root.click(root.trayButton());
            root.trayClick("e4-over1", Qt.RightButton);
            root.trayClick("e4-app", Qt.RightButton);
            check(root.trayMenus() === "app" && !tray.trayOverflowOpen, `tray: a pinned icon's menu takes the place of the popup and its menu (${root.trayMenus()})`);
            root.click(root.trayButton());
            root.trayClick("e4-over1", Qt.RightButton);
            root.click(root.trayButton());
            check(!root.trayOpen() && !P.openTray, "tray: the overflow button closes its popup, with the menu in it");
            root.click(root.trayButton());
            root.click(button1);
            check(!root.trayOpen(), "tray: a press elsewhere on the bar closes the popup");
        });
        // ----- opening an app from the popup: it, a menu in it and the grab (the keyboard) make way for the app's window
        step("tray: overflow: opening an app: the popup", () => root.click(root.trayButton()));
        wait("tray: overflow: opening an app: it is up", () => !!root.trayPopup().item?.backingWindowVisible && !!root.trayIcon("e4-over2").QsWindow?.window);
        step("tray: overflow: opening an app", () => {
            root.trayClick("e4-over1", Qt.RightButton);
            check(root.trayMenus() === "over1" && root.trayIcon("e4-over2").item.title === "", "tray: a menu is open in the popup, and no app there was opened yet");
            root.trayClick("e4-over2", Qt.LeftButton);
            check(!root.trayOpen() && !P.openTray, `tray: a left click on another icon there closes the menu and the popup (${root.trayMenus()})`);
        });
        wait("tray: overflow: the app is opened", () => SystemTray.items.values.find(i => i.id === "e4-over2")?.title === "activated 1");

        // ================= the bar's app list: a right click opens the dock's menu, and nothing is pinned without it
        const pins = () => W.DockPins.current().join(",");
        // One step on its own: after it the menu is closed and the pins are as before, whatever it did
        const appStep = (label, fn) => {
            step("apps: " + label, fn);
            step("apps: " + label + ": after", () => {
                root.appMenu()?.close();
                if (pins() !== "e4-pin")
                    Config.options.end4pc.dock.pinnedApps = ["e4-pin"];
                root.appWindows = [winRun, winTwo];
            });
            wait("apps: " + label + ": as before", () => root.appIcon("e4-two")?.parent.x > root.appIcon("e4-run")?.parent.x);
        };
        step("apps: the apps", () => {
            root.seen = { pins: W.DockPins.current() };
            ES.TaskbarApps.apps = Qt.binding(() => ES.TaskbarApps.appsWith(root.appWindows));
            Config.options.end4pc.dock.pinnedApps = ["e4-pin"];
            root.appWindows = [winRun, winTwo];
        });
        wait("apps: the icons are there", () => W.DockPins.canPin("e4-run") && W.DockPins.canPin("e4-two") && root.appIcon("e4-pin")?.width > 0
            && root.appIcon("e4-two")?.parent.x > root.appIcon("e4-run")?.parent.x);
        for (const id of ["e4-run", "e4-pin"]) {
            const kind = id === "e4-pin" ? "a pinned app" : "a running app";
            appStep(kind, () => {
                root.appClick(id, Qt.RightButton);
                check(root.appOpen() === id, `apps: a right click on ${kind} opens its menu ("${root.appOpen()}")`);
                check(pins() === "e4-pin", `apps: and pins or unpins nothing (${pins()})`);
                const windows = root.grabWindows();
                check(windows.includes(barWin) && windows.includes(root.menuWindow(root.appMenu())),
                    "apps: the bar's window is in the menu's grab: a press on the bar reaches the button there, and does not end the grab first");
                check(P.openOn(root.screen0), "apps: an auto-hiding bar stays shown under the menu");
                root.appClick(id, Qt.RightButton);
                check(root.appMenu() !== null && root.appOpen() === "" && pins() === "e4-pin" && !P.openOn(root.screen0), `apps: a right click on the same icon closes it ("${root.appOpen()}", pins ${pins()})`);
                root.appClick(id, Qt.RightButton);
                check(root.appOpen() === id, "apps: and the next one opens it again");
            });
        }

        // ----- pinning is in the menu
        for (const [id, label, after] of [["e4-run", "Pin to dock", "e4-pin,e4-run"], ["e4-pin", "Unpin", ""]]) {
            step(`apps: ${label}: the menu`, () => root.appClick(id, Qt.RightButton));
            wait(`apps: ${label}: it has grown`, () => root.menuGrown());
            appStep(label, () => {
                const before = pins();
                check(root.rowClick(label) && before === "e4-pin" && pins() === after && root.appOpen() === "" && !P.openOn(root.screen0),
                    `apps: "${label}" in the menu does it, and the menu closes (pins "${before}", then "${pins()}")`);
            });
        }

        // ----- one thing is open at a time, and the pressed button still works
        appStep("another icon", () => {
            root.appClick("e4-run", Qt.RightButton);
            root.appClick("e4-two", Qt.RightButton);
            check(root.appOpen() === "e4-two", `apps: a right click on another app moves to that one's menu ("${root.appOpen()}")`);
            root.appClick("e4-pin", Qt.RightButton);
            check(root.appOpen() === "e4-pin" && P.openOn(root.screen0), `apps: also from a running app to a pinned one ("${root.appOpen()}")`);
        });
        appStep("a left click", () => {
            const run = winRun.activations, two = winTwo.activations;
            root.appClick("e4-run", Qt.RightButton);
            const open = root.appOpen();
            root.appClick("e4-two", Qt.LeftButton);
            check(open === "e4-run" && root.appOpen() === "" && winTwo.activations === two + 1 && winRun.activations === run,
                "apps: a left click on another app closes the menu, and brings that app's window up, once");
            root.appClick("e4-run", Qt.RightButton);
            const again = root.appOpen();
            root.appClick("e4-run", Qt.LeftButton);
            check(again === "e4-run" && root.appOpen() === "" && winRun.activations === run + 1, "apps: a left click on the menu's own icon does the same");
            root.appClick("e4-pin", Qt.RightButton);
            const pinned = root.appOpen();
            root.appClick("e4-pin", Qt.LeftButton);
            check(pinned === "e4-pin" && root.appOpen() === "", "apps: also on a pinned app's own icon");
            for (const id of ["e4-run", "e4-pin"]) {
                root.appClick(id, Qt.RightButton);
                const shown = root.appOpen();
                root.appClick(id, Qt.MiddleButton);
                check(shown === id && root.appOpen() === "", `apps: a middle click on the menu's own icon (a new instance) closes it (${id})`);
            }
        });
        appStep("a press elsewhere", () => {
            const before = root.pressed1;
            root.appClick("e4-run", Qt.RightButton);
            let open = root.appOpen();
            root.click(button1);
            check(open === "e4-run" && root.appOpen() === "" && root.pressed1 === before + 1, "apps: a press elsewhere on the bar closes the menu, and the button still does its own thing");
            root.appClick("e4-run", Qt.RightButton);
            open = root.appOpen();
            mouse.mouseClick(barArea, 120, 30, Qt.LeftButton, Qt.NoModifier, -1);
            check(open === "e4-run" && root.appOpen() === "", "apps: so does a press on the empty bar");
            root.appClick("e4-run", Qt.RightButton);
            open = root.appOpen();
            TestGrab.Compositor.grab.cleared();
            check(open === "e4-run" && root.appOpen() === "" && !P.openOn(root.screen0), "apps: and a press outside all of it");
        });
        appStep("with the tray", () => {
            root.appClick("e4-run", Qt.RightButton);
            const open = root.appOpen();
            const other = root.trayIcon("e4-only");
            root.moveTo(other, other.width / 2, other.height / 2);
            check(open === "e4-run" && other.containsMouse && root.trayTip("e4-only") === "", `apps: no tooltip of a tray icon beside the menu ("${root.trayTip("e4-only")}")`);
            root.trayClick("e4-app", Qt.RightButton);
            check(open === "e4-run" && root.trayMenus() === "app" && root.appOpen() === "", `apps: a tray icon's menu takes the place of the app's ("${root.trayMenus()}", "${root.appOpen()}")`);
            root.appClick("e4-run", Qt.RightButton);
            check(root.appOpen() === "e4-run" && root.trayMenus() === "" && P.openOn(root.screen0), `apps: and the other way round ("${root.trayMenus()}", "${root.appOpen()}")`);
            root.click(root.trayButton());
            check(gTray.loadedWidget.trayOverflowOpen && root.appMenu() !== null && root.appOpen() === "", "apps: the tray's overflow popup takes its place too");
            root.appClick("e4-run", Qt.RightButton);
            check(root.appOpen() === "e4-run" && !gTray.loadedWidget.trayOverflowOpen, "apps: and the app's menu the popup's");
            gTray.loadedWidget.trayOverflowOpen = false;
        });
        appStep("a popout makes way", () => {
            check(root.hover(gIcons, "audio") && p.hasCurrent, "apps: another item's popout is open");
            root.leave(gIcons);
            root.appClick("e4-run", Qt.RightButton);
            check(root.appOpen() === "e4-run" && !p.hasCurrent && driver.owner === "", "apps: a menu that opens closes it at once");
            check(!root.hover(gIcons, "audio") && !p.hasCurrent, "apps: no popout opens beside an open menu");
            root.leave(gIcons);
        });
        wait("apps: no popout", () => root.isClosed());

        // ----- the app goes while its menu is open
        step("apps: a window comes", () => {
            root.appClick("e4-two", Qt.RightButton);
            root.seen.open = root.appOpen();
            root.appWindows = [winRun, winPin, winTwo];
        });
        step("apps: another app's window", () => {
            check(root.seen.open === "e4-two" && root.appOpen() === "e4-two", "apps: a window of another app coming leaves the menu open");
            root.appWindows = [winRun, winPin];
        });
        step("apps: the app is gone", () => {
            check(root.seen.open === "e4-two" && root.appOpen() === "" && !P.openOn(root.screen0), `apps: the app's last window closing closes its menu, and nothing keeps the keyboard ("${root.appOpen()}")`);
            root.appClick("e4-pin", Qt.RightButton);
            root.seen.open = root.menuText(root.appMenu());
            root.appWindows = [winRun];
        });
        appStep("a pinned app's window closes", () => {
            const rows = root.menuText(root.appMenu());
            check(root.seen.open.includes("Close window") && root.appOpen() === "e4-pin" && !rows.includes("Close window"),
                `apps: a pinned app's menu stays when its window closes, without the rows for windows (${root.seen.open}, then ${rows})`);
        });

        // ----- away from the bar's edge, whichever the dock is on
        for (const [edge, side] of [["top", Edges.Bottom], ["bottom", Edges.Top], ["left", Edges.Right], ["right", Edges.Left]]) {
            const upright = edge === "left" || edge === "right";
            step(`apps: ${edge}: the bar`, () => {
                bar.vertical = upright;
                bar.bottom = edge === "bottom" || edge === "right";
                gApps.loadedWidget.vertical = upright;
            });
            wait(`apps: ${edge}: it is up`, () => P.active && P.edge === edge && S.verticalBarActive === upright
                && (upright ? root.appIcon("e4-two").parent.y > root.appIcon("e4-run").parent.y : root.appIcon("e4-two").parent.x > root.appIcon("e4-run").parent.x));
            step(`apps: ${edge}`, () => {
                for (const id of ["e4-run", "e4-pin"]) {
                    root.appClick(id, Qt.RightButton);
                    const at = root.menuWindow(root.appMenu())?.anchor;
                    check(root.appOpen() === id && root.hangsOn(root.appMenu(), side, root.appIcon(id)) && at.adjustment === (upright ? PopupAdjustment.SlideY : PopupAdjustment.SlideX),
                        `apps: a bar on the ${edge} edge: the menu of ${id} opens away from it, at its icon (side ${at?.edges}, wanted ${side})`);
                }
                root.appMenu()?.close();
                Config.options.end4pc.dock.pinnedApps = ["e4-pin"];
            });
        }
        step("apps: back to the top", () => {
            bar.vertical = false;
            bar.bottom = false;
            gApps.loadedWidget.vertical = false;
        });
        wait("apps: the top bar is up", () => P.active && P.edge === "top" && S.horizontalBarActive && root.appIcon("e4-two").parent.x > root.appIcon("e4-run").parent.x);

        step("apps: the bar moves", () => {
            root.appClick("e4-run", Qt.RightButton);
            const open = root.appOpen();
            bar.bottom = true;
            check(open === "e4-run" && root.appOpen() === "" && !P.openOn(root.screen0), "apps: the bar moving to another edge closes the menu");
            root.appMenu()?.close();
            Config.options.end4pc.dock.pinnedApps = ["e4-pin"];
            bar.bottom = false;
        });
        wait("apps: the bar is back", () => P.active && P.edge === "top" && root.appIcon("e4-two")?.parent.x > root.appIcon("e4-run")?.parent.x);

        appStep("a drag", () => {
            const icon = root.appIcon("e4-pin");
            root.appClick("e4-pin", Qt.RightButton);
            const open = root.appOpen();
            mouse.mousePress(icon, 14, 14, Qt.LeftButton, Qt.NoModifier, -1);
            for (let d = 2; d <= 40; d += 2)
                mouse.mouseMove(icon, 14 + d, 14, Qt.LeftButton, Qt.NoModifier, -1);
            const dragging = gApps.loadedWidget.dragging;
            const during = root.appOpen();
            mouse.mouseRelease(icon, 54, 14, Qt.LeftButton, Qt.NoModifier, -1);
            check(open === "e4-pin" && dragging && during === "" && !gApps.loadedWidget.dragging,
                `apps: a drag that starts on the menu's own icon closes the menu (open "${open}", dragging ${dragging}, then "${during}")`);
        });
        // ----- Escape, with the keyboard on the bar's window and not on the menu's (both are in the grab)
        step("apps: Escape: the menu", () => {
            root.appClick("e4-run", Qt.RightButton);
            barArea.Window.window.requestActivate();
        });
        wait("apps: Escape: the bar has the keyboard", () => barArea.Window.window.active);
        appStep("Escape", () => {
            const open = root.appOpen();
            barKeys.keyClick(Qt.Key_Escape, Qt.NoModifier, -1);
            check(open === "e4-run" && root.appOpen() === "" && !P.openOn(root.screen0), `apps: Escape closes the menu when the bar has the keyboard ("${root.appOpen()}")`);
            barKeys.keyClick(Qt.Key_Escape, Qt.NoModifier, -1);
            check(root.appOpen() === "", "apps: and does nothing with no menu open");
        });
        // ----- Escape closes what the tray has open as well: an icon's menu, the overflow popup, and the menu of an icon
        // in it with the popup. The key comes to the bar's window, to the popup's and to the menu's in turn: all three
        // are in the grab, and any of them may have the keyboard
        for (const upright of [false, true]) {
            const where = upright ? "vertical" : "horizontal";
            step(`tray: Escape, ${where}: a menu`, () => {
                gTray.loadedWidget.vertical = upright;
                root.trayClick("e4-app", Qt.RightButton);
                barArea.Window.window.requestActivate();
            });
            wait(`tray: Escape, ${where}: the bar has the keyboard`, () => barArea.Window.window.active && !!gTray.loadedWidget.activeMenu?.backingWindowVisible);
            step(`tray: Escape, ${where}: the menu closes`, () => {
                const open = root.trayMenus();
                barKeys.keyClick(Qt.Key_Escape, Qt.NoModifier, -1);
                check(open === "app" && !root.trayOpen() && !gTray.loadedWidget.activeMenu && !P.openTray,
                    `tray: Escape in the bar's window closes an icon's menu, ${where} (open "${open}", then "${root.trayMenus()}")`);
                gTray.loadedWidget.closeMenu();
                root.click(root.trayButton());
            });
            wait(`tray: Escape, ${where}: the overflow popup is up`, () => !!root.trayPopup().item?.backingWindowVisible && !!root.trayIcon("e4-over1").QsWindow?.window
                && root.keysAreIn(root.trayPopup().item.contentItem));
            step(`tray: Escape, ${where}: the popup closes`, () => {
                const tray = gTray.loadedWidget;
                const open = tray.trayOverflowOpen;
                root.escapeIn(root.trayPopup().item.contentItem);
                check(open && !root.trayOpen() && !P.openTray, `tray: Escape in the overflow popup's window closes it, ${where} (open ${open}, then ${tray.trayOverflowOpen})`);
                // (closed by hand where Escape did not, so that the next case starts from a closed popup whatever this one did)
                tray.trayOverflowOpen = false;
                root.click(root.trayButton());
            });
            wait(`tray: Escape, ${where}: the popup is up again`, () => gTray.loadedWidget.trayOverflowOpen && !!root.trayPopup().item?.backingWindowVisible && !!root.trayIcon("e4-over1").QsWindow?.window);
            step(`tray: Escape, ${where}: a menu in the popup`, () => root.trayClick("e4-over1", Qt.RightButton));
            wait(`tray: Escape, ${where}: the menu in the popup is up`, () => !!gTray.loadedWidget.activeMenu?.backingWindowVisible && root.keysAreIn(gTray.loadedWidget.activeMenu.contentItem));
            step(`tray: Escape, ${where}: the popup and its menu close`, () => {
                const tray = gTray.loadedWidget;
                const open = root.trayMenus();
                root.escapeIn(tray.activeMenu.contentItem);
                check(open === "over1" && !root.trayOpen() && !tray.activeMenu && !P.openTray,
                    `tray: Escape in the menu's window closes the popup and the menu of an icon in it, ${where} (open "${open}", then "${root.trayMenus()}", popup ${tray.trayOverflowOpen})`);
                barKeys.keyClick(Qt.Key_Escape, Qt.NoModifier, -1);
                check(!root.trayOpen() && !P.openTray, `tray: and does nothing with nothing open, ${where}`);
                tray.trayOverflowOpen = false;
                tray.closeMenu();
                tray.vertical = false;
            });
        }
        // ----- from one open thing to another: the press closes the first, and the icon under it still gets its click, held
        // as long as a finger holds it. The keyboard goes back to the window below when a grab ends, and a press in a
        // window that loses it is dropped: nothing may take it between the press and the release
        const app1 = () => root.appClick("e4-run", Qt.RightButton);
        const menu1 = () => root.trayClick("e4-app", Qt.RightButton);
        const popup1 = () => root.click(root.trayButton());
        const title = id => root.trayIcon(id).item.title;
        for (const [name, open, icon, button, done] of [
                ["an app's menu, then a right click on a tray icon", app1, () => root.trayIcon("e4-app"), Qt.RightButton, () => root.trayMenus() === "app"],
                ["an app's menu, then a left click on a tray icon", app1, () => root.trayIcon("e4-plain"), Qt.LeftButton, () => title("e4-plain") !== root.seen.title],
                ["an app's menu, then a left click on another app", app1, () => root.appIcon("e4-two"), Qt.LeftButton, () => winTwo.activations === root.seen.two + 1],
                ["a tray icon's menu, then a right click on another tray icon", menu1, () => root.trayIcon("e4-only"), Qt.RightButton, () => root.trayMenus() === "only"],
                ["a tray icon's menu, then a left click on an app", menu1, () => root.appIcon("e4-two"), Qt.LeftButton, () => winTwo.activations === root.seen.two + 1],
                ["a tray icon's menu, then a right click on an app", menu1, () => root.appIcon("e4-run"), Qt.RightButton, () => root.appOpen() === "e4-run"],
                ["the overflow popup, then a right click on a tray icon", popup1, () => root.trayIcon("e4-app"), Qt.RightButton, () => root.trayMenus() === "app"],
                ["the overflow popup, then a left click on a tray icon", popup1, () => root.trayIcon("e4-plain"), Qt.LeftButton, () => title("e4-plain") !== root.seen.title],
                ["the overflow popup, then a right click on an app", popup1, () => root.appIcon("e4-run"), Qt.RightButton, () => root.appOpen() === "e4-run"]]) {
            const at = (fn, buttons) => fn(icon(), icon().width / 2, icon().height / 2, buttons, Qt.NoModifier, -1);
            step(`switch: ${name}: the first`, open);
            wait(`switch: ${name}: it has the keyboard`, () => P.openTray !== null && barArea.Window.window.active
                && (open !== popup1 || !!root.trayPopup().item?.backingWindowVisible));
            step(`switch: ${name}: the press`, () => {
                Object.assign(root.seen, { title: title("e4-plain"), two: winTwo.activations, mark: Date.now() });
                at(mouse.mousePress, button);
            });
            wait(`switch: ${name}: held`, () => Date.now() - root.seen.mark > 120);
            step(`switch: ${name}: the release`, () => at(mouse.mouseRelease, button));
            // (the app hears of a click over D-Bus; longer than the popup's closing takes, whose window goes after it)
            wait(`switch: ${name}: over`, () => (done() && Date.now() - root.seen.mark > 700) || Date.now() - root.seen.mark > 2000);
            step(`switch: ${name}`, () => {
                check(done(), `switch: ${name}: the click does its own thing`);
                const opened = P.openTray !== null;
                check(barArea.Window.window.active === opened, `switch: ${name}: the keyboard is ${opened ? "with what opened" : "back in a window, as nothing is open"}`);
                check(!root.trayPopup().item || (opened && root.trayPopup().item.mask.item === null),
                    `switch: ${name}: nothing is left of the popup that could take a click`);
                root.appMenu().close();
                gTray.loadedWidget.trayOverflowOpen = false;
                gTray.loadedWidget.closeMenu();
            });
            wait(`switch: ${name}: all closed`, () => P.openTray === null && !TestGrab.Compositor.grab && !root.trayPopup().item && !barArea.Window.window.active);
        }
        // ----- an end-4 popup that a hover opens (the clock's) goes while an app's menu is open beside it
        step("a popup goes: the menu", app1);
        wait("a popup goes: it has the keyboard", () => root.appOpen() === "e4-run" && barArea.Window.window.active);
        step("a popup goes: the clock", () => root.moveTo(gClock, gClock.width / 2, gClock.height / 2));
        wait("a popup goes: its popup is up", () => !!root.clockPopup()?.item?.backingWindowVisible);
        // (offscreen it is a plain window and takes the keyboard as it opens; the real one never does)
        step("a popup goes: the keyboard is with the menu", () => barArea.Window.window.requestActivate());
        wait("a popup goes: it is there", () => barArea.Window.window.active);
        step("a popup goes: the pointer leaves", () => {
            root.seen.mark = Date.now();
            root.moveTo(barArea, 5, 100);
        });
        wait("a popup goes: it closed", () => Date.now() - root.seen.mark > 700);
        step("a popup goes", () => {
            check(root.appOpen() === "e4-run" && barArea.Window.window.active,
                `a popup beside an app's menu that closes leaves the keyboard with the menu (menu "${root.appOpen()}", keyboard there ${barArea.Window.window.active}, its window kept ${!!root.clockPopup().item})`);
            root.appMenu().close();
        });
        wait("a popup goes: its window goes with the menu's grab", () => !root.clockPopup().item);
        // ----- a window that names no app: no menu could say anything about it
        step("apps: no app id: the window", () => {
            root.appWindows = [winRun, winTwo, winNone];
        });
        wait("apps: no app id: its icon", () => root.appIcon("") !== null && root.appIcon("e4-two")?.width > 0);
        appStep("no app id", () => {
            root.appClick("", Qt.RightButton);
            check(!root.appMenu().isOpen && P.openTray === null, `apps: a right click on a window that names no app opens nothing (open ${root.appMenu().isOpen})`);
        });
        // ----- the list goes (the bar is rebuilt) in the very moment the menu's app does
        step("apps: the list goes", () => {
            root.appClick("e4-two", Qt.RightButton);
            root.seen.open = root.appOpen();
            root.seen.loader = gApps.loadedWidget.parent;
            root.appWindows = [winRun];
            root.seen.loader.active = false;
        });
        step("apps: the list is gone", () => {
            check(root.seen.open === "e4-two" && P.openTray === null && !P.openOn(root.screen0), `apps: the list going with its menu open frees the bar (${P.openTray})`);
            root.seen.loader.active = true;
            root.appWindows = [winRun, winTwo];
        });
        wait("apps: the list is back", () => root.appIcon("e4-pin")?.width > 0 && root.appIcon("e4-two")?.parent.x > root.appIcon("e4-run")?.parent.x);

        // ----- the dock's own menu: as it was, but for the second row that does what "New Window" does
        step("the dock's menu", () => {
            const menu = dockMenuComp.createObject(barArea);
            for (const [edge, side] of [["bottom", Edges.Top], ["left", Edges.Right], ["right", Edges.Left]]) {
                D.DockStyle.position = edge;
                menu.open(button1, "e4-run");
                check(menu.isOpen && root.hangsOn(menu, side, button1), `the dock's menu: a dock on the ${edge} edge: it opens away from it`);
            }
            const windows = root.grabWindows();
            check(windows.length === 1 && windows[0] === root.menuWindow(menu), "the dock's menu: its grab is for the menu alone");
            menu.open(button1, "e4-run");
            check(menu.isOpen, "the dock's menu: the same app again leaves it open");
            root.seen.menu = menu;
        });
        for (const [id, want] of [["e4-run", "New Window|New Private Window|-|Move to workspace|Pin to dock|-|Close window"],
                ["e4-two", "New Window|-|Move to workspace|Pin to dock|-|Close window"],
                ["e4-term", "New Terminal|-|Pin to dock"],
                ["e4-pin", "New Private Window|-|Open new instance|-|Unpin"]]) {
            step(`the dock's menu: ${id}`, () => root.seen.menu.open(button1, id));
            step(`the dock's menu: ${id}: its rows`, () => {
                const rows = root.menuText(root.seen.menu);
                check(rows === want, `the dock's menu: one row for a new window, and no line beside a line, for ${id} (${rows})`);
            });
        }
        step("the dock's menu: done", () => {
            root.seen.menu.close();
            check(!root.seen.menu.isOpen, "the dock's menu: closed");
            root.seen.menu.destroy();
            D.DockStyle.position = Qt.binding(() => D.DockStyle.edgeOf(D.DockStyle.dock.position));
            Config.options.end4pc.dock.pinnedApps = root.seen.pins;
            root.appWindows = [];
        });
        wait("apps: done", () => root.appIcon("e4-run") === null && !P.openOn(root.screen0));

        // ----- a tray icon that goes while its menu is open: nothing may keep the grab (and with it the keyboard)
        step("tray: unpinned", () => {
            root.trayClick("e4-app", Qt.RightButton);
            check(P.openTray === gTray.loadedWidget && root.trayMenus() === "app", "tray: a menu is open");
            Config.options.tray.pinnedItems = ["e4-plain", "e4-only"];
        });
        wait("tray: unpinned from its own menu, the grab is over", () => !P.openTray && !gTray.loadedWidget.activeMenu && root.trayMenus() === "");
        step("tray: the app goes", () => {
            gTray.loadedWidget.vertical = true;
            root.trayClick("e4-only", Qt.RightButton);
            check(P.openTray === gTray.loadedWidget && root.trayMenus() === "only", "tray: the same click in a vertical bar's tray");
            trayApps.running = false;
        });
        wait("tray: the app went with its menu open, the grab is over", () => SystemTray.items.values.length === 0 && !P.openTray && !gTray.loadedWidget.activeMenu);
        step("tray: done", () => {
            gTray.loadedWidget.vertical = false;
            check(root.isClosed(), "tray: the apps are gone, nothing is open");
        });

        // ================= the preset is turned off from the panel a popout became (Nexus)
        step("preset off, detached: a popout", () => {
            check(root.hover(gIcons, "audio"), "preset off, detached: a popout is open");
        });
        wait("preset off, detached: open", () => root.isOpen());
        step("preset off, detached: the panel", () => {
            root.leave(gIcons);
            p.detach("audio");
        });
        wait("preset off, detached: centred", () => clip.detachProg === 1 && Math.abs(root.pop.implicitWidth - root.pop.nonAnimWidth) < 0.01
            && Math.abs(root.pop.implicitHeight - root.pop.nonAnimHeight) < 0.01 && root.still);
        step("preset off, detached: off", () => {
            root.seen = {
                x: clip.x,
                y: clip.y
            };
            Config.options.background.presetsEnabled = false;
        });
        wait("preset off, detached: the Caelestia bar is back", () => !S.caelestiaHidden);
        step("preset off, detached: upstream's from here", () => {
            check(p.isDetached && !p.barDriven && root.near(clip.x, root.seen.x) && root.near(clip.y, root.seen.y) && clip.offsetScale === 0,
                "preset off, detached: the panel stays where it is, and is the Caelestia bar's now");
            p.close();
        });
        wait("preset off, detached: closed", () => root.isClosed());
        step("preset off, detached: on again", () => {
            Config.options.background.presetsEnabled = true;
        });
        wait("preset off, detached: the end-4 bar is up", () => S.barActive);

        // ================= the preset goes: the Caelestia bar is back
        step("preset off: a popout", () => {
            check(root.hover(gIcons, "audio"), "preset off: a popout is open");
        });
        wait("preset off: open", () => root.isOpen());
        step("preset off", () => {
            Config.options.background.presetsEnabled = false;
            check(!S.barActive && S.caelestiaHidden && !P.active && !p.hasCurrent && driver.owner === "",
                "preset off: the end-4 bar going closes the popout at once, before the Caelestia bar is back");
            check(p.barDriven && p.edge === "top", "preset off: it shrinks on the edge it opened from");
            root.leave(gIcons);
        });
        wait("the Caelestia side is back", () => {
            if (S.caelestiaHidden) {
                root.seen.last = clip.offsetScale;
                return false;
            }
            return true;
        });
        step("the Caelestia bar's hover at once", () => {
            // (closed is 1 to the bit; just before it the animation goes a little past it)
            check(root.seen.last !== undefined && root.seen.last !== 1, `preset off: the popout was still closing when the Caelestia bar came (${root.seen.last})`);
            check(!p.barDriven && !clip.barGeom && !clip.visible, "preset off: nothing of the end-4 geometry is left in that moment");
            p.currentCenter = 300;
            p.currentName = "kblayout";
            p.hasCurrent = true;
            check(!clip.barGeom && clip.growEdge === "left" && clip.x === 0, "preset off: a hover on the Caelestia bar right then opens on the left edge");
        });
        wait("the Caelestia bar's hover at once: open", () => root.isOpen());
        step("the Caelestia bar's hover at once: place", () => {
            check(clip.x === 0 && root.near(clip.y, root.clampAlong(300 - root.insetTop - p.nonAnimHeight / 2, panels.height, p.nonAnimHeight)),
                `preset off: and sits where upstream's does (${clip.x}, ${clip.y})`);
            p.hasCurrent = false;
        });
        wait("the Caelestia side is back, nothing open", () => root.isClosed());
        step("upstream again", () => {
            check(!driver.active && !clip.barGeom && clip.x === 0 && !root.ask("t", "audio", "top", 46, 600) && !root.hover(gIcons, "audio"),
                "the Caelestia bar back: upstream's geometry, and the end-4 side opens nothing");
            root.leave(gIcons);
            root.setEdge("top");
        });
        // ================= and the Caelestia bar's own popout is upstream's, number for number
        step("upstream geometry", () => {
            // the Caelestia bar opens its popout its own way
            p.currentCenter = 300;
            p.currentName = "kblayout";
            p.hasCurrent = true;
            root.seen = {
                mid: 0,
                bad: ""
            };
            root.watch = () => {
                if (clip.offsetScale > 0 && clip.offsetScale < 1) {
                    root.seen.mid += 1;
                    const want = (-p.implicitWidth - 5) * clip.offsetScale;
                    if (clip.x !== 0 || !root.near(p.x, want) || !root.near(clip.width, p.implicitWidth * (1 - clip.offsetScale)) || clip.height !== p.implicitHeight)
                        root.seen.bad = `x ${clip.x} inner ${p.x} (want ${want}) w ${clip.width} h ${clip.height}`;
                }
            };
        });
        wait("the Caelestia bar's popout opens", () => root.isOpen());
        step("upstream geometry, open", () => {
            const y = root.clampAlong(300 - root.insetTop - p.nonAnimHeight / 2, panels.height, p.nonAnimHeight);
            check(root.seen.mid > 0 && root.seen.bad === "", "the Caelestia bar's popout while opening: upstream's numbers (grows from x 0, slides in from the left)"
                + (root.seen.bad ? ": " + root.seen.bad : ` (${root.seen.mid} frames)`));
            check(!clip.barGeom && clip.x === 0 && clip.y === y && clip.width === p.nonAnimWidth && clip.height === p.nonAnimHeight && root.near(p.x, 0) && root.near(p.y, 0),
                `the Caelestia bar's popout, open: upstream's place (${clip.x}, ${clip.y}; ${clip.width} x ${clip.height})`);
            check(driver.owner === "" && !driver.typing, "the Caelestia bar's popout has no holder in the end-4 driver");
            // (what picking a secured network in the Caelestia bar's network popout does)
            p.currentName = "wirelesspassword";
            check(p.takingKeyboard && !driver.typing, "the Caelestia bar's password step takes the keyboard as it shows, too");
            p.hasCurrent = false;
            check(!p.takingKeyboard, "and gives it up when the popout goes");
        });
        wait("the Caelestia bar's popout closes", () => clip.offsetScale === 1 && !clip.visible);
        step("upstream geometry: done", () => {
            root.watch = null;
            check(driver.owner === "" && !root.pop.barDriven, "the Caelestia bar's popout never became the end-4 driver's");
        });
        root.steps = steps;
    }
}
