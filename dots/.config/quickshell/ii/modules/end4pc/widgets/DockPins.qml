// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), services/TaskbarApps.qml and modules/common/widgets/DragApps.qml (their pin writes); caelestia4 changes: new helper: every dock pin change shows at once and is kept for the preset in use through preset-import --set-pins (argv only), pins only for apps with an installed desktop entry
pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import qs.services
import qs.modules.common
import qs.modules.end4pc.services

// caelestia4: the one place the end-4 dock, its context menu, its drag-to-reorder (DragApps) and the bar's docktoPanel
// change the pinned apps. The owner's choice (plan Q3): pins changed by hand are kept per preset, not reset on the next
// apply. So a change
//  1. goes into the in-memory end4pc.dock.pinnedApps at once, so the dock and docktoPanel show it straight away (the
//     config also saves it to config.json, but the next apply rewrites that block), and
//  2. is kept for the preset in use: scripts/presets/preset-import.py --set-pins <preset> <app...> stores it in
//     ~/.local/state/caelestia4/dock-pins.json, and the next apply of that preset uses it over the preset's own pins.
// The preset in use is the name in ~/.local/state/caelestia4/preset-current, kept for only when preset-import applied
// it from the library (preset-current-library holds the same name then). preset-import keeps pins only for an
// installed library preset (a folder of ~/.local/share/caelestia4/presets); for anything else (a preset applied from a
// path, even one named like an installed preset, no preset at all, a name the command line could misread) the change
// stays in memory only and a toast says why.
//
// The script runs with an argument list (Process.command), never through a shell, and only with app ids that pass
// preset-import's own APP_ID rule, so it never refuses a whole list over one odd entry. Pins are app ids, never
// commands: TaskbarApps shows a pin only with an installed desktop entry (or an open window) and starts it only through
// AppLauncher (critique D1). togglePin() pins only an app with an installed entry (canPin): its pin would be hidden.
Singleton {
    id: root

    readonly property string script: Quickshell.shellPath("scripts/presets/preset-import.py")
    readonly property string stateDir: `${Quickshell.env("XDG_STATE_HOME") || `${Quickshell.env("HOME")}/.local/state`}/caelestia4`

    // preset-import's limits (APP_ID and MAX_PINS in preset-import.py): a pin outside them is never written
    readonly property int maxPins: 32
    function validAppId(appId: var): bool {
        return typeof appId === "string" && /^[A-Za-z0-9][A-Za-z0-9._+-]{0,127}$/.test(appId) && appId.indexOf("..") === -1;
    }
    // Can this app be pinned: an app id preset-import accepts, with an installed desktop entry (exact id or
    // StartupWMClass, TaskbarApps.desktopEntryFor; never a fuzzy guess)
    function canPin(appId: var): bool {
        return root.validAppId(appId) && TaskbarApps.desktopEntryFor(appId) !== null;
    }

    // The applied preset's name, as preset-import wrote it last ("" for none). Read on demand from a blocking FileView:
    // the first pin change can come right as this singleton is created, before an async read would have finished,
    // and must not be taken for "no preset applied".
    readonly property string currentPreset: currentFile.text().trim()
    // The same name again when preset-import applied it from the library, "" (or no file) when it came from a folder
    // given by path. preset-current holds only the folder's name, and a folder can share its name with an installed
    // preset: pins kept under that name would go to the library preset, which is not the one on screen.
    readonly property string currentLibraryPreset: libraryFile.text().trim()
    function fromLibrary(current: string, library: string): bool {
        return current !== "" && library === current;
    }
    // A name preset-import could keep pins for: one folder name that argparse cannot take for an option. preset-import
    // checks that the folder is an installed library preset itself and refuses otherwise (handled in the exit below).
    function pinnablePreset(name: string): bool {
        return name !== "" && !name.startsWith("-") && name.indexOf("/") === -1 && name.indexOf("\\") === -1
            && !name.startsWith(".") && !/[\x00-\x1f\x7f]/.test(name);
    }

    // The pins as a plain JS array (the config holds a Qt sequence: no JS array methods on it)
    function current(): var {
        const pins = Config.options.end4pc.dock.pinnedApps;
        const out = [];
        const n = pins?.length ?? 0;
        for (let i = 0; i < n; i++)
            out.push(pins[i]);
        return out;
    }

    function isPinned(appId: string): bool {
        return TaskbarApps.isPinned(appId);
    }

    // Pin or unpin an app (the dock's context menu, docktoPanel), by whatever name the caller knows it (TaskbarApps.keyOf).
    // A new pin is the installed entry's id, or the name given when preset-import would refuse that id (a game's desktop
    // file with a space in its name). Unpinning always works, and takes every pin of that app.
    function togglePin(appId: string): void {
        if (!appId || appId === "SEPARATOR")
            return;
        let pins = root.current();
        if (root.isPinned(appId)) {
            const key = TaskbarApps.keyOf(appId);
            pins = pins.filter(p => TaskbarApps.keyOf(p) !== key);
        } else {
            if (!root.canPin(appId)) {
                root.note(Translation.tr("This app cannot be pinned"),
                    Translation.tr("It has no installed app entry, so a pin could not start it."));
                return;
            }
            if (pins.length >= root.maxPins) {
                root.note(Translation.tr("Dock is full"),
                    Translation.tr("A dock holds at most %1 pinned apps.").arg(root.maxPins));
                return;
            }
            const id = TaskbarApps.desktopEntryFor(appId).id;
            pins.push(root.validAppId(id) ? id : appId);
        }
        root.setPins(pins);
    }

    // A whole new list (DragApps and docktoPanel after a drag; togglePin). Entries that are not app ids, repeats (also an
    // app's second pin under another name) and anything past the limit are left out, as preset-import would refuse them.
    function setPins(list: var): void {
        const next = [];
        const keys = new Set();
        const n = list?.length ?? 0;
        for (let i = 0; i < n && next.length < root.maxPins; i++) {
            const pin = list[i];
            if (!root.validAppId(pin) || keys.has(TaskbarApps.keyOf(pin)))
                continue;
            keys.add(TaskbarApps.keyOf(pin));
            next.push(pin);
        }
        // 1. shown at once
        Config.options.end4pc.dock.pinnedApps = next;
        // 2. kept for the preset, once the changes settle (a drag can reorder several times in a row)
        root.pendingPins = next;
        root.pendingPreset = root.currentPreset;
        root.pendingFromLibrary = root.fromLibrary(root.currentPreset, root.currentLibraryPreset);
        saveSettle.restart();
    }

    property var pendingPins: null
    property string pendingPreset: ""
    property bool pendingFromLibrary: false

    Timer {
        id: saveSettle
        interval: 400
        onTriggered: root.save()
    }

    function save(): void {
        if (root.pendingPins === null)
            return;
        // One run at a time, always with the latest list: a change made while one runs is written after it
        if (saver.running) {
            root.saveAgain = true;
            return;
        }
        const name = root.pendingPreset;
        const pins = root.pendingPins;
        saver.preset = name;
        root.pendingPins = null;
        if (name === "") {
            root.noteOnce(name, Translation.tr("Dock pins changed for now only"),
                Translation.tr("No preset is applied, so there is no preset to keep them for."));
            return;
        }
        if (!root.pinnablePreset(name) || !root.pendingFromLibrary) {
            root.noteOnce(name, Translation.tr("Dock pins changed for now only"),
                Translation.tr("The preset in use is not an installed library preset, so its pins cannot be kept. The next apply brings back its own pins."));
            return;
        }
        saver.command = root.saveCommand(name, pins);
        saver.running = saver.command.length > 0;
    }

    // The argument list for keeping these pins for preset `name`, or [] when it must not run: a name preset-import
    // could misread (pinnablePreset) or a pin that is not an app id. Each value is its own argument (no shell ever
    // parses it), and none can start with "-", so argparse never takes one for an option. tools/tests/end4pc-load
    // checks this list for refused names and pins.
    function saveCommand(name: string, pins: var): var {
        if (!root.pinnablePreset(name))
            return [];
        const out = [root.script, "--set-pins", name];
        const n = pins?.length ?? 0;
        for (let i = 0; i < n; i++) {
            if (!root.validAppId(pins[i]))
                return [];
            out.push(pins[i]);
        }
        return out;
    }
    property bool saveAgain: false

    Process {
        id: saver
        property string preset: "" // the preset this run keeps pins for, for its note
        stderr: StdioCollector {
            id: saverErr
        }
        onExited: (code, status) => {
            if (code !== 0) {
                // preset-import says why in one line, in English: that goes to the log, the toast says it in the
                // user's language
                const why = (saverErr.text ?? "").trim().split("\n").pop() ?? "";
                console.warn(`DockPins: pins not kept for ${saver.preset}: ${why}`);
                root.noteOnce(saver.preset, Translation.tr("Dock pins changed for now only"), root.saveProblem(why));
            }
            if (root.saveAgain) {
                root.saveAgain = false;
                root.save();
            }
        }
    }

    // The toast's text for preset-import's error line. The two limits are named, since the user can do something about
    // them; anything else (a preset removed meanwhile, a store that can't be written) gets the general text.
    function saveProblem(why: string): string {
        const presets = /^pins are kept for (\d+) presets at most/.exec(why);
        if (presets)
            return Translation.tr("Pins are kept for at most %1 presets. Reset the dock pins of another preset first.").arg(presets[1]);
        const pins = /^at most (\d+) pins/.exec(why);
        if (pins)
            return Translation.tr("A dock holds at most %1 pinned apps.").arg(pins[1]);
        return Translation.tr("They could not be kept for this preset.");
    }

    // A timed warning toast ("keep" is the push-pin icon's name, not a lifetime: Toaster closes it after its usual
    // few seconds)
    function note(title: string, message: string): void {
        Toaster.toast(title, message, "keep", Toast.Warning);
    }

    // The "for now only" notes, once per preset and reason in a session: under a preset whose pins cannot be kept,
    // every drag or unpin would say the same thing again. (A note answering a refused pin, togglePin's, always shows.)
    property var notedFor: ({})
    function noteOnce(preset: string, title: string, message: string): void {
        const key = `${preset}\n${message}`;
        if (root.notedFor[key] === true)
            return;
        const next = Object.assign({}, root.notedFor);
        next[key] = true;
        root.notedFor = next;
        root.note(title, message);
    }

    FileView {
        id: libraryFile
        path: `${root.stateDir}/preset-current-library`
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
    }

    FileView {
        id: currentFile
        path: `${root.stateDir}/preset-current`
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
    }
}
