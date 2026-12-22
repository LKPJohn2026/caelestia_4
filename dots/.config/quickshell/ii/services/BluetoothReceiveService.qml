pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import Caelestia4.Native
import Caelestia.I18n
import qs
import qs.modules.common
import "ai/safety.js" as Safety

Singleton {
    id: root

    readonly property bool enabled: Config.ready && Config.options?.bluetooth?.receiveFiles === true
    readonly property bool screenLocked: GlobalStates.screenLocked || BluetoothAgentService.hyprlockUp
    readonly property bool locked: !enabled || screenLocked
    readonly property bool conflict: enabled && BluetoothReceiver.conflict

    readonly property string token: BluetoothReceiver.request.token ?? ""
    readonly property bool ready: !locked && BluetoothReceiver.registered && token !== "" && BluetoothAgentService.checkedFileToken === token

    // The session and device of the last file accepted by a click, if the device was paired then. It ends with the
    // session, a lock, the pairing, obexd's owner (registered turns false) or the setting.
    property var consent: null
    readonly property bool consentPaired: consent !== null && device(consent.address)?.bonded === true
    // Later, because consentPaired reads consent. A pairing that comes back at once doesn't bring it back.
    onConsentPairedChanged: if (consent !== null && !consentPaired) Qt.callLater(() => consent = null)

    // Hyprlock can start without the shell. Look for it as long as a file could be accepted, shown or announced
    // without another click: also with the setting off, for the files accepted before.
    readonly property bool busy: consent !== null || transfers.length > 0 || held.length > 0
    readonly property bool covered: ready && consent !== null && paired && consent.session === BluetoothReceiver.request.session && consent.address === BluetoothReceiver.request.address

    readonly property bool active: ready && !covered
    readonly property var request: active ? BluetoothReceiver.request : ({})
    // Bonded: BlueZ also calls a stranger's device paired while it is connected, because it had to secure the link.
    readonly property bool paired: device(BluetoothReceiver.request.address)?.bonded === true
    readonly property string deviceName: active ? nameOf(request.address) : ""
    readonly property string fileName: active ? oneLine(request.name) : ""

    readonly property var transfers: {
        const list = BluetoothReceiver.transfers;
        const rows = [];
        for (let i = 0; i < list.length; ++i)
            rows.push(Object.assign({}, list[i], {
                device: nameOf(list[i].device),
                error: list[i].status === "error" ? reasonText(list[i].error, oneLine(shortPath(list[i].root))) : ""
            }));
        return rows;
    }

    // The pairing card may sit anywhere on a small screen: wait until it has gone.
    readonly property bool pairing: BluetoothAgentService.active && !BluetoothAgentService.inlinePrompt
    readonly property bool showing: !locked && !pairing && (active || transfers.length > 0)

    function device(address: string): var {
        const wanted = String(address ?? "").toUpperCase();
        return wanted ? Bluetooth.devices.values.find(d => String(d.address).toUpperCase() === wanted) : undefined;
    }

    function oneLine(text: string): string {
        return Safety.visibleText(text ?? "").replace(/\n/g, "⏎");
    }

    function nameOf(address: string): string {
        return oneLine(device(address)?.deviceName || Tr.tr("Unknown device"));
    }

    function shortPath(path: string): string {
        const home = Quickshell.env("HOME");
        return path.startsWith(home + "/") ? "~" + path.slice(home.length) : path;
    }

    // folder: where obexd left the file, for the reasons that say so
    function reasonText(reason: string, folder: string): string {
        switch (reason) {
        case "interrupted":
            return Tr.tr("The connection was lost.");
        case "space":
            return Tr.tr("Not enough free space.");
        case "full":
            // TRANSLATORS: %1 = a folder
            return Tr.tr("Not enough free space. The file stays in %1.").replace("%1", () => folder);
        case "folder":
            // TRANSLATORS: %1 = a folder
            return Tr.tr("The destination folder can't be used. The file stays in %1.").replace("%1", () => folder);
        case "save":
            // TRANSLATORS: %1 = a folder
            return Tr.tr("The file couldn't be saved. It stays in %1.").replace("%1", () => folder);
        default:
            return Tr.tr("The transfer failed.");
        }
    }

    function answer(key: string, accept: bool): bool {
        if (!active || key !== token)
            return false;
        // answer() clears the request synchronously.
        const given = accept && paired ? {
            session: request.session,
            address: request.address
        } : null;
        if (!(accept ? take(key) : BluetoothReceiver.answer(key, false)))
            return false;
        consent = given;
        return true;
    }

    // The files of one session share a notification. A file belongs to its session's batch also when the session
    // closes before the file is saved, and obexd can use that session's path again.
    property var batch: null
    property var batches: ({}) // by transfer id

    function newBatch(session: string): var {
        return {
            session: session,
            count: 0,
            unsized: false,
            notice: "", // the notification's id
            proc: null, // the notify-send that waits for its click
            sending: false, // until that has printed the id
            next: null
        };
    }

    function take(key: string): bool {
        const session = BluetoothReceiver.request.session; // answer() clears it
        if (!BluetoothReceiver.answer(key, true))
            return false;
        if (batch?.session !== session)
            batch = newBatch(session);
        batches[key] = batch;
        return true;
    }

    function cancel(id: string): void {
        // Ask again for the next file of a session the user just stopped.
        consent = null;
        BluetoothReceiver.cancel(id);
    }

    // The last finished row stays for a moment, so the window stays open between the files of one go.
    property string lingering

    function linger(id: string): void {
        if (lingering)
            BluetoothReceiver.dismiss(lingering);
        lingering = id;
        lingerTimer.restart();
    }

    Timer {
        id: lingerTimer

        interval: 1500
        onTriggered: {
            BluetoothReceiver.dismiss(root.lingering);
            root.lingering = "";
        }
    }

    onTokenChanged: BluetoothAgentService.fileToken = token
    onLockedChanged: if (locked) consent = null
    onCoveredChanged: if (covered) Qt.callLater(acceptCovered)

    function acceptCovered(): void {
        if (covered && !take(token))
            consent = null;
    }

    Binding {
        target: BluetoothAgentService
        property: "fileWatch"
        value: root.enabled || root.busy
    }

    Binding {
        target: BluetoothAgentService
        property: "fileBusy"
        value: root.busy
    }

    // Delayed: locking clears the request, which the bindings that read locked also read.
    Binding {
        target: BluetoothReceiver
        property: "locked"
        value: root.locked
        delayed: true
    }

    Binding {
        target: BluetoothReceiver
        property: "enabled"
        value: root.enabled
    }

    Connections {
        target: BluetoothReceiver

        function onRegisteredChanged(): void {
            if (!BluetoothReceiver.registered) {
                root.consent = null;
                root.batch = null;
            }
        }

        function onSessionEnded(session: string): void {
            if (root.consent?.session === session)
                root.consent = null;
            if (root.batch?.session === session)
                root.batch = null;
        }

        function onReceived(id: string, name: string, path: string, address: string): void {
            const batch = root.batches[id] ?? root.newBatch("");
            delete root.batches[id];
            // Without a size, obexd calls a file complete even when the link dropped halfway.
            const sized = root.transfers.find(t => t.id === id)?.sized === true;
            batch.unsized = batch.unsized || !sized;
            let summary = Tr.tr("File received");
            let body = "";
            if (++batch.count === 1) {
                body = root.sentence(name, address, sized ? "" : Tr.tr("The device didn't give its size, so it may be incomplete."));
            } else {
                summary = Tr.trN("%n file received", "%n files received", batch.count);
                // TRANSLATORS: %1 = device name
                body = Tr.tr("From %1.").replace("%1", () => root.markupFree(root.nameOf(address)));
                if (batch.unsized)
                    body += " " + Tr.tr("Some came without a size and may be incomplete.");
            }
            root.whenUnlocked(() => root.announce(batch, summary, body, path), batch);
            root.linger(id);
        }

        function onFailed(id: string, name: string, address: string, reason: string): void {
            delete root.batches[id];
            if (reason !== "cancelled") {
                // Where the data waits must still be there to read later.
                const kept = ["full", "folder", "save"].includes(reason);
                const folder = root.folderText(root.transfers.find(t => t.id === id)?.root ?? "~/.cache/obexd");
                root.notice(Tr.tr("File not received"), root.sentence(name, address, root.reasonText(reason, folder)), kept);
            }
            root.linger(id);
        }

        // Every file is refused until this is put right. Once for each start of obexd.
        function onRootUnsafe(path: string): void {
            // TRANSLATORS: %1 = a folder
            root.notice(Tr.tr("Bluetooth files are refused"), Tr.tr("Other users can write to %1. Make it writable only by you to receive files.").replace("%1", () => root.folderText(path)), true);
        }

        // locked and busy stay silent: a stranger can cause them as often as they like.
        function onRefused(name: string, address: string, reason: string): void {
            if (reason === "timeout")
                root.notice(Tr.tr("File refused"), root.sentence(name, address, Tr.tr("Nobody answered in time.")));
            else if (reason === "space")
                root.notice(Tr.tr("File refused"), root.sentence(name, address, root.reasonText(reason, "")));
        }
    }

    // Notification bodies are markup, and both this shell and others read more into them: Markdown, bare links. Only
    // the characters that can start any of it become entities, so an ordinary name stays readable where a body is
    // shown as it is.
    function markupFree(text: string): string {
        return oneLine(text).replace(/[&<>*`#\[\]\\~@]|:(?=\/)|_{2,}|\b_|_\b/g, m => Array.from(m, c => `&#${c.codePointAt(0)};`).join("")).replace(/www\./gi, m => m.slice(0, 3) + "&#46;");
    }

    // A path for a notification body. The "~" it starts with is no markup.
    function folderText(path: string): string {
        const text = shortPath(path);
        return text.startsWith("~/") ? "~" + markupFree(text.slice(1)) : markupFree(text);
    }

    // Not two .arg() calls: the second one would also fill in a "%2" that is part of the file's name.
    // The name is empty when obexd never described the file.
    function sentence(name: string, address: string, more: string): string {
        // TRANSLATORS: %1 = file name, %2 = device name
        const file = name ? Tr.tr("“%1” from %2.").replace(/%[12]/g, m => markupFree(m === "%1" ? name : nameOf(address))) : "";
        return [file, more].filter(s => s).join(" ");
    }

    // Notices wait for a lock check that began after them: the last one can be from before Hyprlock started.
    property var held: []

    function whenUnlocked(show: var, batch = null): void {
        held = [...held, {
            show: show,
            batch: batch,
            after: BluetoothAgentService.probes
        }];
        BluetoothAgentService.probe();
    }

    Connections {
        target: BluetoothAgentService

        function onChecked(n: int): void {
            if (root.screenLocked || !root.held.length)
                return;
            const due = root.held.filter(h => h.after < n);
            root.held = root.held.filter(h => h.after >= n);
            due.forEach((h, i) => {
                // A later count says it all.
                if (!h.batch || !due.some((other, j) => j > i && other.batch === h.batch))
                    h.show();
            });
            if (root.held.length)
                Qt.callLater(BluetoothAgentService.probe);
        }
    }

    function notice(summary: string, body: string, kept = false): void {
        whenUnlocked(() => Quickshell.execDetached(["notify-send", ...(kept ? [] : ["-e"]), "-a", "caelestia4", "--", summary, body]));
    }

    property var announced: []

    // The notification stays when its notify-send is stopped.
    function stopWaiting(proc: var): void {
        announced = announced.filter(p => p !== proc);
        proc.running = false;
    }

    function announce(batch: var, summary: string, body: string, path: string): void {
        if (batch.sending) {
            batch.next = () => announce(batch, summary, body, path);
            return;
        }
        // The new one waits for the click. With both, one click would open the folder twice.
        if (batch.proc)
            stopWaiting(batch.proc);
        // Each notification keeps a notify-send waiting for a click: only the newest ones do.
        if (announced.length >= 10)
            stopWaiting(announced[0]);
        const proc = announcement.createObject(root, {
            folder: path.slice(0, path.lastIndexOf("/")) || "/",
            command: ["notify-send", "-a", "caelestia4", "-p", ...(batch.notice ? ["-r", batch.notice] : []), "-A", "show=" + Tr.tr("Show in folder"), "--", summary, body]
        });
        proc.batch = batch; // not above: createObject would copy it
        batch.proc = proc;
        batch.sending = true;
        announced = [...announced, proc];
        proc.running = true;
    }

    function announcementSent(batch: var): void {
        batch.sending = false;
        const next = batch.next;
        batch.next = null;
        // One that already waits for its lock check has a later count.
        if (next && !held.some(h => h.batch === batch))
            whenUnlocked(next, batch);
    }

    Component {
        id: announcement

        Process {
            id: proc

            property var batch
            required property string folder

            stdout: SplitParser {
                onRead: line => {
                    const text = line.trim();
                    // The folder only: a file from another device is never opened from here.
                    if (text === "show") {
                        AppLauncher.exec(["xdg-open", proc.folder]);
                    } else if (/^\d+$/.test(text) && proc.batch.proc === proc) {
                        proc.batch.notice = text;
                        root.announcementSent(proc.batch);
                    }
                }
            }
            onExited: {
                root.announced = root.announced.filter(p => p !== proc);
                if (proc.batch.proc === proc) {
                    proc.batch.proc = null;
                    if (proc.batch.sending)
                        root.announcementSent(proc.batch);
                }
                Qt.callLater(() => proc.destroy());
            }
        }
    }
}
