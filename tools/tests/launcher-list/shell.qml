//@ pragma UseQApplication
// caelestia4: the launcher's real content (launcher/Content.qml: the search field, AppList.qml, its rows and sources) in
// a window without a desktop (run.sh). A step types, presses Enter or changes what is installed or open; the next one
// runs once what it waits for is there. Prints PASS/FAIL lines and "LIST DONE fails=N".
import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Config
import qs.services as E4
import qs.modules.common as E4C
import qs.modules.caelestia.components
import qs.modules.caelestia.nexus
import qs.modules.caelestia.launcher
import qs.modules.caelestia.launcher.services

ShellRoot {
    id: root

    property int fails: 0
    property int at: 0
    property real since: Date.now()
    property var mark: ({})
    property int stateChanges: 0
    property var dispatched: []

    readonly property var content: loader.item
    readonly property var search: content ? find(content, i => i.objectName === "launcherSearch") : null
    readonly property var list: content ? find(content, i => i.objectName === "launcherAppList") : null

    function check(ok: bool, what: string): void {
        console.log((ok ? "PASS " : "FAIL ") + what);
        if (!ok)
            root.fails += 1;
    }
    function find(item: var, test: var): var {
        if (test(item))
            return item;
        for (const child of item.children ?? []) {
            const found = find(child, test);
            if (found)
                return found;
        }
        return null;
    }
    // What the list shows: the keys of its rows, without a kind's prefix for apps
    function keys(): string {
        return root.list.shownResults.map(r => r.key ?? r.name).join(" ");
    }
    function names(): string {
        return root.list.shownResults.map(r => r.entry?.name ?? r.result?.name ?? r.name).join(" | ");
    }
    function selected(): string {
        return root.list.shownResults[root.list.currentIndex]?.key ?? "";
    }
    function shownResultIndex(key: string): int {
        return root.list.shownResults.findIndex(r => r.key === key);
    }
    function type(text: string): void {
        root.search.text = text;
    }
    // The delegates follow the rows: each item that is there shows the row at its index
    function itemsAgree(): bool {
        for (let i = 0; i < root.list.count; i++) {
            const item = root.list.itemAtIndex(i);
            if (item && item.modelData?.key !== root.list.shownResults[i].key)
                return false;
        }
        return root.list.count === root.list.shownResults.length;
    }
    function open(): void {
        E4.AppLauncher.calls = [];
        drawers.launcher = true;
    }
    function win(address: string, title: string, cls: string, focus: int, extra: var): var {
        return Object.assign({ address, title, "class": cls, "mapped": true, "hidden": false, "focusHistoryID": focus,
            "workspace": { "id": 2, "name": "2" } }, extra ?? {});
    }

    readonly property var plan: [
        { name: "apps loaded", wait: () => root.list && root.list.count === 6, run: () => {
            check(root.list.state === "apps" && root.itemsAgree(), "nothing typed: every app: " + root.keys());
            root.stateChanges = 0;
            E4.HyprlandData.windowList = [win("0xa1", "Fire drill - Notes", "notes", 0), win("0xa2", "Campfire songs", "firefox", 2),
                win("0xa3", "Fire and water", "mpv", 1, { "workspace": { "id": -98, "name": "special:hidden-mpv" } }),
                win("0xa4", "Fire hidden", "x", 3, { "hidden": true }), win("0xa5", "Something else", "kitty", 4)];
            root.type("f");
        } },
        { name: "one letter", run: () => {
            check(root.keys().startsWith("app:firefox app:fire-safety") && !root.keys().includes("win:"),
                "one letter: apps that start with it, no windows yet: " + root.keys());
            root.type("fire");
            check(root.keys() === "app:firefox app:fire-safety win:0xa3 win:0xa2 win:0xa1 app:filer",
                "fire: the apps, its windows (the one used last first, the one you are in last), then an app with only the letters: " + root.keys());
            check(root.list.currentIndex === 0 && root.selected() === "app:firefox", "the first app is selected");
        } },
        { name: "window row", wait: () => root.itemsAgree() && root.list.itemAtIndex(2) !== null, run: () => {
            const row = root.list.shownResults[2].result;
            check(row.name === "Fire and water" && row.type === "Window" && row.comment === "mpv · Workspace hidden-mpv" && row.verb === "Go to",
                "a window's row: title, app, workspace: " + JSON.stringify(row));
            check(root.list.itemAtIndex(2).implicitHeight === root.list.itemAtIndex(0).implicitHeight && root.list.itemAtIndex(0).implicitHeight > 20,
                "every kind of row has the same height");
            // Another window opens and one closes while the list is shown: the selected row stays selected, its item too
            root.list.currentIndex = 3;
            root.mark = { item: root.list.itemAtIndex(3), key: root.selected() };
            const open = E4.HyprlandData.windowList;
            E4.HyprlandData.windowList = [win("0xb1", "Fire new", "x", 1), ...open.filter(w => w.address !== "0xa3")];
        } },
        { name: "windows changed", wait: () => root.keys().includes("win:0xb1"), run: () => {
            check(root.selected() === root.mark.key && root.mark.key === "win:0xa2", "a window opened, one closed: still selected: " + root.selected() + " of " + root.keys());
            E4.HyprlandData.windowList = [win("0xb1", "Fire new", "x", 1), win("0xb2", "Fire newer", "x", 0), win("0xa2", "Campfire songs 2", "firefox", 3)];
        } },
        { name: "title changed", wait: () => root.names().includes("songs 2"), run: () => {
            check(root.selected() === "win:0xa2" && root.list.currentItem === root.mark.item && root.list.currentItem.modelData.result.name === "Campfire songs 2",
                "its title changed: the same item shows the new one: " + root.names());
            E4.HyprlandData.windowList = E4.HyprlandData.windowList.filter(w => w.address !== "0xa2");
        } },
        { name: "selected gone", wait: () => !root.keys().includes("0xa2"), run: () => {
            check(root.list.currentIndex === 0, "the selected window closed: the first row");
            // An app is installed while a text is typed: the list of apps is made again from Quickshell's side
            root.list.currentIndex = 1;
            sh.exec(["bash", "-c", 'printf "[Desktop Entry]\nType=Application\nName=Firewall\nExec=true\n" > "$1/firewall.desktop"; rm "$1/notes.desktop"',
                "bash", Quickshell.env("XDG_DATA_HOME") + "/applications"]);
        } },
        { name: "rescan", wait: () => root.keys().includes("app:firewall"), run: () => {
            check(root.selected() === "app:fire-safety" && root.itemsAgree(), "an app installed, one removed: no crash, the selection stays: " + root.keys());
            check(root.stateChanges === 0, "typing and all of this never changed the list's state (no fade)");
            // Enter: the first row, and a selected window
            root.type("firefox");
            root.search.accepted();
            check(E4.AppLauncher.calls.join() === "app firefox" && !drawers.launcher, "Enter on the first row starts the app: " + E4.AppLauncher.calls);
            root.open();
        } },
        { name: "open again", wait: () => drawers.launcher && root.search.text === "", run: () => {
            root.type("fire new");
            check(root.keys() === "win:0xb1 win:0xb2", "two words in a title: " + root.keys());
            root.search.accepted();
        } },
        { name: "window focused", wait: () => root.dispatched.length > 0, run: () => {
            check(root.dispatched.join() === 'hl.dsp.focus({ window = "address:0xb1" })' && !drawers.launcher && E4.AppLauncher.calls.length === 0,
                "Enter on a window goes to it: " + root.dispatched);
            Windows.focus("0x1\" })");
            root.open();
            root.dispatched = [];
        } },
        // Settings: the real index and registry
        { name: "settings", wait: () => drawers.launcher && root.search.text === "", run: () => {
            check(root.dispatched.length === 0, "an address that isn't one is not dispatched");
            const start = Date.now();
            root.type("transparency");
            console.log("NOTE the settings' index and the first search: " + (Date.now() - start) + " ms");
            const rows = root.list.shownResults;
            check(rows.length >= 1 && rows.length <= 3 && rows.every(r => r.key.startsWith("set:") && r.result.name.toLowerCase().includes("transparen")),
                "a setting's name: at most three settings, by their titles: " + root.names());
            check(rows[0].result.type === "Setting" && rows[0].result.comment !== "", "each with where it is: " + rows[0].result.comment);
            root.search.accepted();
            check(WindowFactory.calls.length === 1 && WindowFactory.calls[0].endsWith("#" + rows[0].key.slice(4)) && !drawers.launcher,
                "Enter opens Nexus at it: " + WindowFactory.calls);
            root.open();
        } },
        { name: "typo", wait: () => drawers.launcher && root.search.text === "", run: () => {
            root.type("is:changed");
            check(!root.keys().includes("set:"), "is:changed is no filter here");
            const open = E4.HyprlandData.windowList;
            E4.HyprlandData.windowList = open.concat([win("0xc1", "notes-zw.txt", "x", 5)]);
            root.type("zw");
            check(root.keys() === "win:0xc1", "a word after a sign, which node's and QML's regular expressions split unlike: " + root.keys());
            E4.HyprlandData.windowList = open;
            root.type("dong ho");
            check(root.keys().startsWith("app:clock"), "without accents: " + root.keys());
            // What a key press costs, to read in the log: no check looks at it
            let worst = 0, sum = 0;
            const texts = ["t", "tr", "tra", "tran", "trans", "transp", "f", "fi", "fir", "fire", "firef", "v", "vs", "vsc", "s", "sc", "scr", "scre", "screen"];
            for (const t of texts) {
                const start = Date.now();
                root.type(t);
                const took = Date.now() - start;
                worst = Math.max(worst, took);
                sum += took;
            }
            console.log("NOTE a key press: " + (sum / texts.length).toFixed(1) + " ms on average, " + worst + " ms at most");
            root.type("vsc");
            check(root.keys().startsWith("app:code"), "an abbreviation still finds the app: " + root.keys());
            // Maths
            root.type("12+30");
            check(root.keys().startsWith("calc") && root.list.currentIndex === 0, "a sum: its own row first: " + root.keys());
        } },
        { name: "sum", wait: () => root.list.shownResults[0].result.name.includes("42"), run: () => {
            check(root.keys().startsWith("calc") && root.list.currentIndex === 0, "its answer: " + root.names());
            Quickshell.clipboardText = "";
            root.type("12+31");
            root.search.accepted(); // at once: Qalculator still has the last answer
            check(Quickshell.clipboardText === "43", "Enter right after the last key copies this sum's answer: " + Quickshell.clipboardText);
            root.open();
        } },
        { name: "conversion", wait: () => drawers.launcher && root.search.text === "", run: () => root.type("5 km to m") },
        { name: "converted", wait: () => root.list.shownResults[0].result?.name.includes("5000") || root.list.shownResults[0].result?.name.includes("5 000"), run: () => {
            check(true, "a conversion: " + root.names());
            root.type("30 c to f");
        } },
        { name: "temperature", wait: () => root.list.shownResults[0].result.name.includes("86"), run: () => {
            check(true, "degrees: " + root.names());
            // The exchange rates here are from 2020 (run.sh): Qalculate's first answer is only a warning about that
            root.type("100 usd to eur");
        } },
        { name: "currency", wait: () => root.list.shownResults[0].result.name.includes("50"), run: () => {
            check(root.keys().startsWith("calc") && !Qalculator.result.includes("warning"), "a currency with old rates, asked first: " + root.names());
            // No sum that maths() knows, and nothing else matches: worked out as well, before the command
            Quickshell.clipboardText = "";
            root.type("2 m + 30 cm");
            check(root.keys() === "calc fb:0 fb:1" && root.list.shownResults[1].result.type === "Command", "a text that begins with a digit: the answer, then the command: " + root.keys());
            root.search.accepted();
            check(Quickshell.clipboardText === "2.3 m" && E4.AppLauncher.calls.length === 0, "Enter copies it and runs nothing: " + Quickshell.clipboardText + " " + E4.AppLauncher.calls);
            root.open();
        } },
        { name: "digits", wait: () => drawers.launcher && root.search.text === "", run: () => {
            check(Maths.maybeRow === null, "nothing typed: no sum");
            root.type("1/0");
        } },
        { name: "no answer", wait: () => !Qalculator.busy, run: () => {
            console.log("NOTE 1/0: " + root.names());
            // Nothing matches: the command and the web search, in the same state
            root.type("zzqq --now");
            check(root.list.state === "apps" && root.names() === "zzqq --now | zzqq --now" && root.list.shownResults[0].result.type === "Command"
                && root.list.shownResults[1].result.type === "Web search", "nothing matches: run it, or search the web: " + root.keys());
            E4C.Config.options.search.prefix.showDefaultActionsWithoutPrefix = false;
        } },
        { name: "no offers", wait: () => root.list.count === 0, run: () => {
            check(true, "without the offers: no result");
            E4C.Config.options.search.prefix.showDefaultActionsWithoutPrefix = true;
            root.type("zzqq");
            root.search.accepted();
            check(E4.AppLauncher.calls.join() === "bash -c zzqq", "Enter runs it, as before: " + E4.AppLauncher.calls);
            check(root.stateChanges === 0, "still one state");
            sh.exec(["cat", Quickshell.env("COMMANDS")]);
        } },
        { name: "no process", wait: () => !sh.running && sh.ended, run: () => {
            check(!/^(qalc|hyprctl|uwsm-app|wl-copy)/m.test(sh.out), "no qalc or other process for a plain text: " + JSON.stringify(sh.out));
            root.open();
        } },
        // The prefixes: the state each had, whatever is on
        { name: "prefixes", wait: () => drawers.launcher && root.search.text === "", run: () => {
            const want = { ";": "e4", ":smile": "e4", "=1+1": "e4", "$ls": "e4", "?cats": "e4", "/dark": "e4", ">": "actions", ">sh": "actions", ">calc 1": "calc",
                ">scheme ": "scheme", ">variant ": "variant", ">settings tray": "settings", "@c zzqq": "e4", "@i fire": "apps", "": "apps", "  ": "apps", "fire": "apps", "zzqq": "apps" };
            for (const text in want)
                check(root.list.stateForText(text) === want[text], JSON.stringify(text) + " goes to " + want[text] + ": " + root.list.stateForText(text));
            for (const text of [";x", ":x", "=1+1", "$x", "?x", "/x", ">x", "@c x", "", " "])
                check(!root.list.isPlain(text), JSON.stringify(text) + " is not for the mixed list");
            root.type("@i fire-saf");
            check(root.keys() === "app:fire-safety", "@i: apps by their id only: " + root.keys());
            root.type(";");
        } },
        { name: "clipboard", wait: () => root.list.displayState === "e4" && root.list.count === 2, run: () => {
            check(root.names() === "first copied text | second copied text", "; is the clipboard history: " + root.names());
            root.type("");
            // Enter while the clipboard's rows are still fading out does nothing
            check(root.list.state === "apps" && root.list.displayState === "e4", "the text is gone, its rows not yet");
            root.search.accepted();
            check(drawers.launcher && E4.AppLauncher.calls.length === 0, "Enter then does nothing");
        } },
        { name: "back", wait: () => root.list.displayState === "apps" && root.list.itemAtIndex(0) !== null, run: () => {
            // The other way round, as with Super+V and Enter: the first app would be started
            root.type(";");
            check(root.list.state === "e4" && root.list.displayState === "apps" && root.list.currentItem !== null, "; is typed, the apps are still there");
            root.search.accepted();
            check(drawers.launcher && E4.AppLauncher.calls.length === 0, "Enter then starts none: " + E4.AppLauncher.calls);
            root.type(">settings transparency");
        } },
        { name: "settings search", wait: () => root.list.displayState === "settings" && root.list.count > 0, run: () => {
            check(root.list.count > 3, ">settings still lists more, by every match: " + root.list.count);
            root.type("");
        } },
        // Files: the real script over a folder of the made-up home. It answers late, below what is there
        { name: "files", wait: () => root.list.displayState === "apps" && root.search.text === "", run: () => {
            check(Files.lister === null && !Files.gone, "nothing was started to list files, as they were off until now");
            E4C.Config.options.search.unified.files = true;
            root.type("fi");
            root.mark = { short: Files.lister };
            root.type("fire");
            root.list.currentIndex = 1;
            root.mark.first = root.keys();
            root.mark.key = root.selected();
        } },
        { name: "files answered", wait: () => root.keys().includes("file:"), run: () => {
            const home = Quickshell.env("HOME") + "/Documents";
            check(root.mark.short === null, "two letters start nothing");
            check(root.selected() === root.mark.key && root.mark.key.startsWith("app:"), "a late answer moves no selection: " + root.selected());
            check(root.keys().startsWith(root.mark.first.split(" ")[0] + " ") && root.keys().includes(`win:0xb2 file:${home}/fire file:${home}/Fire plan.pdf file:`)
                && root.keys().endsWith("app:filer"), "the files are below the windows and above the apps with only the letters: " + root.keys());
            const [folder, pdf] = root.list.shownResults.filter(r => r.kind === "file").map(r => r.result);
            check(folder.type === "Folder" && folder.iconName === "folder" && pdf.type === "File" && pdf.iconName === "picture_as_pdf" && pdf.comment === "~/Documents",
                "their rows: " + JSON.stringify([folder, pdf]));
            root.mark.item = root.shownResultIndex(`file:${home}/Fire plan.pdf`);
            root.list.currentIndex = root.mark.item;
        } },
        { name: "file row", wait: () => root.list.currentIndex === root.mark.item && root.list.currentItem?.modelData.kind === "file", run: () => {
            const home = Quickshell.env("HOME") + "/Documents";
            const button = root.find(root.list.currentItem, i => i.icon === "folder_open");
            check(button !== null && button.parent.visible, "the selected file has a button for its folder");
            button.clicked();
            check(E4.AppLauncher.calls.join("|") === `xdg-open ${home}` && !drawers.launcher, "it opens the folder: " + E4.AppLauncher.calls);
            root.open();
            root.type("fire");
        } },
        { name: "files again", wait: () => root.keys().includes("file:"), run: () => {
            const home = Quickshell.env("HOME") + "/Documents";
            root.type("fire p");
            check(root.shownResultIndex(`file:${home}/Fire plan.pdf`) >= 0 && root.shownResultIndex(`file:${home}/fire`) < 0,
                "typing on keeps the files that still match, until the next answer: " + root.keys());
            root.list.currentIndex = root.shownResultIndex(`file:${home}/Fire plan.pdf`);
            root.search.accepted();
            check(E4.AppLauncher.calls.join("|") === `xdg-open ${Quickshell.env("HOME")}/Documents/Fire plan.pdf`, "Enter opens it: " + E4.AppLauncher.calls);
            root.open();
            // The lister dies: this opening goes on without files, and doesn't start it again
            root.mark.pid = Files.lister.processId;
            Files.lister.signal(9);
        } },
        { name: "lister gone", wait: () => Files.gone, run: () => {
            root.type("fire");
            check(root.keys().startsWith("app:"), "without it the rest is as before: " + root.keys());
            root.type("fire pl");
            check(Files.lister === null, "it is not started again");
            root.type("");
            // Closed and opened again: it is
            loader.active = false;
            loader.active = true;
        } },
        { name: "opened anew", wait: () => root.list && root.list.count > 0, run: () => root.type("fire") },
        { name: "started anew", wait: () => root.keys().includes("file:"), run: () => {
            root.mark.pid = Files.lister.processId;
            loader.active = false;
            check(Files.lister === null && Files.rows.length === 0 && Files.text === "", "the launcher closed: nothing is kept");
            sh.ended = false;
            sh.exec(["bash", "-c", 'while kill -0 "$1" 2>/dev/null; do sleep 0.05; done; echo gone', "bash", String(root.mark.pid)]);
        } },
        { name: "lister ended", wait: () => sh.ended, run: () => {
            check(root.mark.pid > 0 && sh.out === "gone\n", "and the process has ended");
            loader.active = true;
        } },
        // One source off, then the mixed list off: the list it was
        { name: "sources off", wait: () => root.list?.displayState === "apps" && root.list.count > 0, run: () => {
            const u = E4C.Config.options.search.unified;
            u.files = false;
            u.windows = false;
            root.type("fire");
            check(!root.keys().includes("win:") && root.keys().startsWith("app:"), "windows off: " + root.keys());
            u.settings = false;
            root.type("transparency");
            check(!root.keys().includes("set:"), "settings off: " + root.keys());
            u.windows = true;
            u.settings = true;
            u.perKind = 1;
            root.type("transparen");
            check((root.keys().match(/set:/g) ?? []).length === 1, "one of each kind: " + root.keys());
            root.type("fire");
            u.enable = false;
        } },
        { name: "off", wait: () => !root.keys().includes("win:"), run: () => {
            check(root.keys() === Apps.search("fire").map(e => "app:" + e.id).join(" "), "off: the apps alone: " + root.keys());
            check(root.list.stateForText("1+1") === "e4" && root.list.stateForText("zzqq") === "e4" && root.list.stateForText("fire") === "apps",
                "off: end-4's rows when no app matches");
            root.type("zzqq");
        } },
        { name: "off, no app", wait: () => root.list.displayState === "e4" && root.list.count > 0, run: () => {
            check(root.names().includes("zzqq") && root.list.shownResults.some(r => r.type === "Web search"), "off: " + root.names());
            drawers.launcher = false;
            root.search.text = "";
            loader.active = false;
            check(Maths.text === "" && NexusSettings.plainText === "" && E4.LauncherSearch.query === "" && Files.text === "", "closed: nothing is searched for any more");
            // Two screens: the launcher of one is still closing when the other's is typed in
            E4C.Config.options.search.unified.enable = true;
            E4C.Config.options.search.unified.files = true;
            drawers.launcher = true;
            loader.active = true;
        } },
        { name: "first screen", wait: () => root.list !== null && root.search.text === "", run: () => {
            root.type("12+30");
            drawers.launcher = false;
            other.active = true;
        } },
        { name: "second screen", wait: () => other.item && root.find(other.item, i => i.objectName === "launcherAppList"), run: () => {
            root.find(other.item, i => i.objectName === "launcherSearch").text = "12+31";
            loader.active = false;
            check(Maths.text === "12+31" && NexusSettings.plainText === "12+31" && Files.text === "12+31", "the first one ends: the second one's text is still searched for: " + Maths.text);
            other.active = false;
            check(Maths.text === "" && NexusSettings.plainText === "" && Files.text === "" && TypedList.list === null, "the second one ends: nothing is");
        } }
    ]

    readonly property var win0: Window {
        width: 700
        height: 900
        visible: true

        Loader {
            id: loader

            width: 640
            sourceComponent: Content {
                screenState: drawers
                panels: ({})
                maxHeight: 800
            }
        }
        // The launcher of another screen
        Loader {
            id: other

            active: false
            width: 640
            sourceComponent: Content {
                screenState: otherDrawers
                panels: ({})
                maxHeight: 800
            }
        }
    }

    ScreenState {
        id: drawers
        launcher: true
    }
    ScreenState {
        id: otherDrawers
        launcher: true
    }

    Connections {
        target: root.list
        function onStateChanged() {
            root.stateChanges += 1;
        }
    }

    Process {
        id: sh
        property string out: ""
        property bool ended: false
        onStarted: ended = false
        stdout: StdioCollector {
            onStreamFinished: {
                sh.out = this.text;
                sh.ended = true;
            }
        }
    }

    // Looks whether the next step's condition holds; the limit is only for a step that never comes
    Timer {
        interval: 5
        running: true
        repeat: true
        onTriggered: {
            const step = root.plan[root.at];
            if (!step) {
                stop();
                console.log("LIST DONE fails=" + root.fails);
                Qt.quit();
                return;
            }
            if (Date.now() - root.since > 30000) {
                stop();
                root.check(false, "nothing came at: " + step.name + " (" + (root.list ? root.keys() : "no list") + ")");
                console.log("LIST DONE fails=" + root.fails);
                Qt.quit();
                return;
            }
            if (step.wait && !step.wait())
                return;
            root.at += 1;
            root.since = Date.now();
            step.run();
        }
    }

    Component.onCompleted: {
        Windows.dispatch = request => root.dispatched = root.dispatched.concat([request]);
        Windows.focusDelay = 0;
        Files.delay = 0;
        // Off until their own steps, so the others see the same rows at any speed
        E4C.Config.options.search.unified.files = false;
    }
}
