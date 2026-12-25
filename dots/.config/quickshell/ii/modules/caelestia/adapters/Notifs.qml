pragma Singleton
pragma ComponentBehavior: Bound
// caelestia4: Caelestia's own notification service (upstream services/Notifs.qml, vendored 21a75375), replacing the
// adapter over end-4's Notifications (2026-10-22). It owns org.freedesktop.Notifications; end-4's service must not be
// instantiated anywhere (GlobalStates no longer touches it). History: $XDG_STATE_HOME/caelestia/notifs.json.

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.components.misc
import qs.modules.caelestia.adapters
import qs.modules.caelestia.utils
import qs.modules.common as E4C // caelestia4: keep (notifications.urgentInDnd, mergeRepeated)

Singleton {
    id: root

    property list<NotifData> list: []
    readonly property list<NotifData> notClosed: list.filter(n => !n.closed)
    readonly property list<NotifData> popups: list.filter(n => n.popup)
    // caelestia4: the list by app, in one pass (each sidebar group looked through the whole list)
    readonly property var byApp: {
        const map = {};
        for (const n of list) {
            if (!map[n.appName])
                map[n.appName] = [];
            map[n.appName].push(n);
        }
        return map;
    }
    // caelestia4: the history keeps the newest ones; every saved notification is a live object
    readonly property int historyLimit: 200
    property alias dnd: props.dnd

    property bool loaded

    function hasFullscreen(): bool {
        for (const monitor of Hypr.monitors.values) {
            if (monitor?.activeWorkspace?.toplevels.values.some(t => t.lastIpcObject.fullscreen > 1))
                return true;
        }
        return false;
    }

    // caelestia4: an urgent notification pops up in Do not disturb too, unless Nexus says not (notifications.urgentInDnd).
    // An open sidebar shows it already, and "Show over fullscreen apps" off holds back every pop-up, urgent or not
    readonly property bool urgentInDnd: E4C.Config.options.notifications.urgentInDnd

    function shouldShowPopup(urgent: bool): bool {
        if ((props.dnd && !(urgent && urgentInDnd)) || ShellState.anySidebarOpen())
            return false;
        if (GlobalConfig.notifs.fullscreen === NotifsFullscreen.Off && hasFullscreen())
            return false;
        return true;
    }

    // caelestia4: how long after a notification the same one counts as its repeat, in ms. "Backup finished" of today and of
    // yesterday are two
    readonly property int mergeWindow: 600000

    // caelestia4: the card that a new notification is only a repeat of, or null. The picture isn't compared (one sent as
    // data gets a new address each time), nor a progress value in the hints
    function repeatOf(notif: Notification): NotifData {
        if (!E4C.Config.options.notifications.mergeRepeated || !(notif.summary || notif.body))
            return null;
        // The shell's own with buttons are known by their id to the part that sent them (CrashWatch, Bluetooth)
        if (notif.appName === "caelestia4" && notif.actions.length > 0)
            return null;
        const now = Date.now();
        return list.find(n => {
            const age = now - n.time.getTime();
            return !n.closed && age >= 0 && age <= mergeWindow && n.appName === notif.appName && n.summary === notif.summary && n.body === notif.body && n.appIcon === notif.appIcon && n.urgency === notif.urgency && (n.notification?.transient === true) === notif.transient && sameActions(n.actions, notif.actions);
        }) ?? null;
    }

    function sameActions(a: var, b: var): bool {
        if (a.length !== b.length)
            return false;
        for (let i = 0; i < a.length; i++) {
            if (a[i].identifier !== b[i].identifier || a[i].text !== b[i].text)
                return false;
        }
        return true;
    }

    onDndChanged: {
        if (!GlobalConfig.utilities.toasts.dndChanged)
            return;

        if (dnd)
            Toaster.toast(Tr.tr("Do not disturb enabled"), urgentInDnd ? Tr.tr("Only urgent notifications pop up now") : Tr.tr("Popup notifications are now disabled"), "do_not_disturb_on");
        else
            Toaster.toast(Tr.tr("Do not disturb disabled"), Tr.tr("Popup notifications are now enabled"), "do_not_disturb_off");
    }

    // Keep unseen warnings even if a queued popup never wins the island.
    // Marking it shown removes it from the next history write.
    readonly property list<NotifData> history: notClosed.filter(n => !n.isTransient)
    onHistoryChanged: {
        if (history.length > historyLimit)
            Qt.callLater(root.trimHistory);
        save();
    }

    // caelestia4: also called for what a card says when the history holds the same cards in the same order, and is silent
    function save(): void {
        if (loaded)
            saveTimer.restart();
    }

    Timer {
        id: saveTimer

        interval: 1000
        onTriggered: storage.setText(JSON.stringify(root.history.map(n => ({
                    time: n.time,
                    id: n.notificationId,
                    summary: n.summary,
                    body: n.body,
                    appIcon: n.appIcon,
                    appName: n.appName,
                    image: n.image,
                    expireTimeout: n.expireTimeout,
                    urgency: n.urgency,
                    resident: n.resident,
                    hasActionIcons: n.hasActionIcons,
                    actions: n.actions,
                    repeats: n.repeats,
                    hints: root.savedHints(n.hints)
                }))))
    }

    // caelestia4: of the hints only the shell's own that say how a card in the history is drawn (Notification.qml), so a
    // path isn't read as Markdown after a restart. Undefined, which leaves the key out, when there are none
    readonly property list<string> lastingHints: ["x-caelestia4-plain", "x-caelestia4-no-copy"]

    function savedHints(hints: var): var {
        let kept;
        for (const name of lastingHints) {
            if (hints?.[name] === true) {
                kept = kept ?? {};
                kept[name] = true;
            }
        }
        return kept;
    }

    // caelestia4: a function, as a repeat that its app changes gets a card of its own too (NotifData.earlierComp)
    function add(notification: Notification, popup: bool): void {
        const comp = notifComp.createObject(root, {
            popup,
            notification
        });
        root.list = [comp, ...root.list];
    }

    function trimHistory(): void {
        for (const n of history.slice(historyLimit))
            if (!n.popup)
                n.close();
    }

    PersistentProperties {
        id: props

        property bool dnd

        reloadableId: "notifs"
    }

    NotificationServer {
        id: server

        keepOnReload: false
        actionsSupported: true
        bodyHyperlinksSupported: true
        bodyImagesSupported: true
        bodyMarkupSupported: true
        imageSupported: true
        persistenceSupported: true

        onNotification: notif => {
            const popup = root.shouldShowPopup(notif.urgency === NotificationUrgency.Critical);
            notif.tracked = true;

            const same = root.repeatOf(notif);
            if (same) {
                same.adopt(notif, popup);
                root.list = [same, ...root.list.filter(n => n !== same)];
                root.save();
                return;
            }

            root.add(notif, popup);
        }
    }

    FileView {
        id: storage

        printErrors: false
        path: `${Paths.state}/notifs.json`
        onLoaded: {
            // the newest first, and only as many as the history keeps
            const data = JSON.parse(text()).sort((a, b) => new Date(b.time) - new Date(a.time)).slice(0, root.historyLimit);
            const notifs = [];
            for (const notif of data) {
                const properties = Object.assign({}, notif);

                // Backwards compatibility for old notifications
                if (properties.notificationId === undefined && properties.id !== undefined)
                    properties.notificationId = properties.id;

                delete properties.id;
                notifs.push(notifComp.createObject(root, properties));
            }
            // caelestia4 (upstream #2131): assign once; pushing onto the list property re-evaluates every binding on
            // it per item
            root.list = [...root.list, ...notifs].sort((a, b) => b.time - a.time);
            root.loaded = true;
            root.trimHistory();
        }
        onLoadFailed: err => {
            if (err === FileViewError.FileNotFound) {
                root.loaded = true;
                Qt.callLater(() => setText("[]"));
            }
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "clearNotifs"
        description: "Clear all notifications"
        onPressed: {
            for (const notif of root.list.slice())
                notif.close();
        }
    }

    // caelestia4: upstream be553a69 (caelestia:toggleDnd); upstream keeps DND in PersistentState, here it's props.dnd
    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "toggleDnd"
        description: "Toggle do not disturb"
        onPressed: props.dnd = !props.dnd
    }

    IpcHandler {
        function clear(): void {
            for (const notif of root.list.slice())
                notif.close();
        }

        function isDndEnabled(): bool {
            return props.dnd;
        }

        function toggleDnd(): void {
            props.dnd = !props.dnd;
        }

        function enableDnd(): void {
            props.dnd = true;
        }

        function disableDnd(): void {
            props.dnd = false;
        }

        target: "notifs"
    }

    Component {
        id: notifComp

        NotifData {}
    }
}
