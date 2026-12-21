// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), services/Notifications.qml (popupList, silent, unread only); caelestia4 changes: a view over Caelestia's notification service (read-only, but for what Caelestia's own popup does on hover, click, its action buttons and its close button), the newest popup picked here (Caelestia's list is newest first, the fork's oldest first), a critical one first
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.Notifications
import Caelestia.Config as CC
import qs.modules.caelestia.adapters as CA

// caelestia4: what the fork's bar reads from its Notifications service, taken from Caelestia's (CA.Notifs, which owns
// the desktop notification D-Bus name here). The end-4 bar must never use end-4's own notification service (the
// Notifications singleton in qs.services): creating it starts a second NotificationServer.
// - popupList: the notifications showing as popups now, NEWEST FIRST (CA.Notifs puts a new one in front of its list
//   and sorts the saved history newest first; CA.NotifData items: summary, body, appName, appIcon, urgency, time,
//   timeStr, actions, timer, ...). The fork's list was the other way round (it appended), so its island read the last
//   entry; here newestPopup() is the one place that picks.
// - silent: do not disturb.
// - unread: the fork counts notifications since its sidebar was last opened. Caelestia keeps no such count; the
//   notifications not yet dismissed (what Caelestia's notification list shows) stand in for it.
// While the dynamic island is on screen Caelestia's own popups are held back (End4PcState.islandHoldsOn), so the island
// is the popup then: the functions below do what Caelestia's popup (modules/caelestia/notifications/Notification.qml)
// does with the same notification, so holding its popups back takes as little away as a one-line pill allows. The
// island's expanded panel (bar/IslandPanel.qml) lists the notifications not yet dismissed with their action buttons and
// a close button (invokeAction, close: what Caelestia's popup buttons do). Inline reply and "Ask agent" stay in the
// sidebar's notification list.
Singleton {
    id: root

    readonly property var popupList: CA.Notifs.popups
    readonly property bool silent: CA.Notifs.dnd
    readonly property int unread: CA.Notifs.notClosed.length
    // The notifications not yet dismissed, newest first (what Caelestia's notification list shows)
    readonly property var notClosed: CA.Notifs.notClosed

    // The popup the island shows: the newest critical one still open, else the newest one still open. Critical first,
    // because with Caelestia's popups held back a newer ordinary popup would otherwise hide it from view (Caelestia
    // shows them all stacked). `list` is newest first (above). A plain loop: the list is a Qt sequence.
    function newestPopup(list: var): var {
        let newest = null;
        const n = list?.length ?? 0;
        for (let i = 0; i < n; i++) {
            const p = list[i];
            if (!p || p.closed)
                continue;
            if (p.urgency === NotificationUrgency.Critical)
                return p;
            if (newest === null)
                newest = p;
        }
        return newest;
    }

    // The island's click: what Caelestia's popup does on a left click (with notifs.actionOnClick, a notification with a
    // single action runs it), then take the notification down as a popup, the way swiping Caelestia's popup away does
    // (popup false; it stays in the notification list). The island shows the next one, if any. Without the dismiss a
    // popup would stay until it expires (notifs.expire, on by default: 5 s, or the app's own timeout) or forever with
    // notifs.expire off.
    function activate(notif: var): void {
        if (!notif)
            return;
        const actions = notif.actions ?? [];
        // Saved history has its actions as plain data, without invoke: only a live notification's action runs
        if ((CC.GlobalConfig.notifs?.actionOnClick ?? false) && actions.length === 1 && typeof actions[0]?.invoke === "function")
            actions[0].invoke();
        root.dismissPopup(notif);
    }

    // An action button of the expanded panel: what Caelestia's popup action button does (the action's own invoke; a
    // saved notification from history has plain data there and nothing runs)
    function invokeAction(action: var): void {
        if (action && typeof action.invoke === "function")
            action.invoke();
    }

    // The close button: what Caelestia's popup close button does (the notification is dismissed for good, out of the
    // list as well)
    function close(notif: var): void {
        if (notif && typeof notif.close === "function")
            notif.close();
    }

    function dismissPopup(notif: var): void {
        if (notif && notif.popup === true)
            notif.popup = false;
    }

    // Hovering the island keeps the popup up, as hovering Caelestia's popup does: its expiry timer stops, and starts
    // again from the full timeout when the pointer leaves. Only for one still popped up and not closed.
    function holdExpiry(notif: var, held: bool): void {
        const t = notif?.timer ?? null;
        if (!t)
            return;
        if (held)
            t.stop();
        else if (notif.popup === true && !notif.closed)
            t.restart();
    }
}
