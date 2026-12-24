import QtQuick
import Quickshell.Io

// caelestia4: a JSON file the shell reads into an adapter and writes back after every change, which never replaces what
// it couldn't read. A file cut short (a crash, a full disk) or with a mistake in it loads as nothing: the adapter keeps
// its defaults, and the next change used to write those defaults over the user's whole file. Now:
//   - nothing is written before the file was read once, or before what replaces it is known
//   - a file that can't be read is read again a few times first: another program may be in the middle of writing it
//   - unreadable when the shell starts: the last copy that could be read goes back in its place
//   - unreadable later (edited by hand, say): the settings in use stay, and the file is left alone until one changes
//   - before anything replaces such a file it is copied beside itself, as NAME.broken-DATE
// The copy is made after every good read (which follows every write). A missing file is not a damaged one: it starts
// from the defaults, so deleting it is still the way to reset it. Caelestia4.Native's SettingsGuard judges the file and
// makes the copies; the Caelestia plugin does the same for shell.json (Settings/settingsfile.cpp).
FileView {
    id: root

    property int delay: 50 // ms, before a reload and before a write
    property bool ready: false
    property bool damaged: false // what is on disk now can't be read
    property int attempts: 0
    readonly property string plainPath: root.path.replace(/^file:\/\//, "")

    // Made here, not imported: without our native module (not built yet, or for another Qt) the shell still starts,
    // and the file is read and written unguarded, as before
    readonly property var guard: {
        try {
            return Qt.createQmlObject("import Caelestia4.Native; SettingsGuard {}", root, "SettingsGuard");
        } catch (e) {
            console.warn(`[SettingsFile] settings files are not guarded, Caelestia4.Native has no SettingsGuard: ${e}`);
            return null;
        }
    }

    // start: found while the shell started (else the settings in use stayed). restored: the last good copy is back.
    // keptAs: where the damaged file was copied ("" when it was empty, or not copied yet)
    signal foundDamaged(start: bool, restored: bool, keptAs: string)

    // Once a write is done, FileView loads what it wrote into the adapter, which would undo every setting changed since
    // that write started. So from such a change on the adapter is taken off the file, and put back when the write is done;
    // then the change is written too
    property bool writing: false
    property var heldAdapter: null

    function write(): void {
        root.writing = true;
        root.writeAdapter();
        root.reload(); // does nothing during a write. When there was nothing new to write, its end is what calls settle()
    }
    function settle(): void {
        root.writing = false;
        if (!root.heldAdapter)
            return;
        root.adapter = root.heldAdapter;
        root.heldAdapter = null;
        writeTimer.restart();
    }

    // Called later, both of them: FileView forgets a write that starts while it still reports a read (no saved())
    function writeDefaults(): void {
        root.write();
    }

    function restore(): void {
        const keptAs = root.guard.keepDamaged(root.plainPath, root.data());
        const good = root.guard.goodCopy(root.plainPath);
        const restored = good.byteLength > 0;
        if (restored)
            root.setData(good); // ready once it is written (onSaved), which loads it into the adapter too
        else
            root.ready = true; // nothing to go back to: the defaults
        root.damaged = false;
        root.foundDamaged(true, restored, keptAs);
    }

    watchChanges: true
    onFileChanged: reloadTimer.restart()
    onAdapterUpdated: {
        if (root.writing) {
            root.heldAdapter = root.adapter;
            root.adapter = null;
        }
        writeTimer.restart();
    }

    onLoaded: {
        root.settle();
        if (!root.guard || root.guard.readable(root.data())) {
            root.attempts = 0;
            root.damaged = false;
            root.guard?.keepGoodCopy(root.plainPath, root.data());
            root.ready = true;
            return;
        }
        root.damaged = true;
        if (++root.attempts <= 4) {
            retryTimer.restart();
            return;
        }
        root.attempts = 0;
        if (root.ready)
            root.foundDamaged(false, false, "");
        else
            Qt.callLater(root.restore);
    }
    onLoadFailed: error => {
        root.settle();
        if (error == FileViewError.FileNotFound)
            Qt.callLater(root.writeDefaults);
    }
    // Read again after every write, for the copy above. The file's change alone doesn't always do it: it can come before
    // the write is reported done, and FileView drops a reload in between. The copy would then miss this change
    onSaved: {
        root.settle();
        root.ready = true;
        reloadTimer.restart();
    }
    // A write that failed must not keep the shell from starting: it has the settings, only not on disk
    onSaveFailed: {
        root.settle();
        root.ready = true;
    }

    readonly property Timer reloadTimer: Timer {
        interval: root.delay
        onTriggered: root.reload()
    }

    readonly property Timer retryTimer: Timer {
        interval: 100
        onTriggered: root.reload()
    }

    readonly property Timer writeTimer: Timer {
        interval: root.delay
        onTriggered: {
            if (!root.ready || root.writing) // settle() starts this again when the write is done
                return;
            if (root.retryTimer.running) { // whether the file is damaged isn't known yet
                restart();
                return;
            }
            if (root.damaged) {
                root.guard.keepDamaged(root.plainPath, root.data());
                root.damaged = false;
            }
            root.write();
        }
    }
}
