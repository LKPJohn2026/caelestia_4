pragma ComponentBehavior: Bound
// caelestia4: upstream services/NotifData.qml (vendored 21a75375), see Notifs.qml.

import QtQuick
import Quickshell
import Quickshell.Services.Notifications
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.adapters
import qs.modules.caelestia.utils

QtObject {
    id: notif

    property bool popup
    // Eligibility is not presentation. A popup can expire behind another
    // island view without ever reaching a screen.
    property bool popupShown: false
    readonly property bool isTransient: popupShown && notification?.transient === true

    // A replacement can turn a history entry into a transient notification.
    // Defer removal until the sidebar has finished iterating over the list.
    function closeTransient(): void {
        if (isTransient && !popup && !closed)
            close();
    }
    onPopupChanged: if (!popup && isTransient) Qt.callLater(closeTransient)
    onIsTransientChanged: if (isTransient && !popup) Qt.callLater(closeTransient)

    property bool closed
    property var locks: new Set()

    property date time: new Date()
    property int ageMins: 0
    readonly property string timeStr: {
        if (ageMins < 1)
            return Tr.tr("now");

        const h = Math.floor(ageMins / 60);
        const d = Math.floor(h / 24);

        if (d > 0)
            return Tr.trCtx("%1d", "abbreviated notification age, days").arg(d);
        if (h > 0)
            return Tr.trCtx("%1h", "abbreviated notification age, hours").arg(h);
        return Tr.trCtx("%1m", "abbreviated notification age, minutes").arg(ageMins);
    }

    // caelestia4: how many times the same notification has come (Notifs.repeatOf)
    property int repeats: 1
    // The ones before the newest that are still open, the oldest first (adopt), and how many of them at most
    property var earlier: []
    property int earlierLimit: 20
    // How many of the repeats are from before the shell started, and when the last of those came: nothing can take them back
    property int savedRepeats: 0
    property date savedTime
    readonly property string countStr: repeats > 1 ? Tr.trCtx("×%1", "how many times the same notification came").arg(repeats) : ""
    readonly property string whenStr: countStr ? `${timeStr} ${countStr}` : timeStr

    readonly property Timer timeStrTimer: Timer {
        running: !notif.closed
        repeat: true
        interval: 5000
        onTriggered: notif.updateTimeStr()
    }

    property Notification notification
    property string notificationId
    property string summary
    property string body
    property string appIcon
    property string appName
    property string image
    property var hints // Hints are not persisted across restarts, but for Notifs.lastingHints
    property real expireTimeout: GlobalConfig.notifs.defaultExpireTimeout
    property int urgency: NotificationUrgency.Normal
    property bool resident
    property bool hasActionIcons
    property list<var> actions

    // caelestia4: only a popup asks (its expiry); for the history it stays false, so focus and window changes don't
    // run this for every saved notification
    readonly property bool hasFullscreen: {
        if (!notif.popup)
            return false;
        const monitor = Hypr.focusedMonitor;
        const specialWs = Hypr.focusedSpecialWorkspace;
        if (specialWs)
            return specialWs.toplevels.values.some(t => t.lastIpcObject.fullscreen > 1);
        return monitor?.activeWorkspace?.toplevels.values.some(t => t.lastIpcObject.fullscreen > 1) ?? false;
    }

    readonly property Timer timer: Timer {
        running: notif.popup // caelestia4: the history (popup false) has nothing to expire
        interval: notif.expireTimeout > 0 ? notif.expireTimeout : notif.hasFullscreen ? GlobalConfig.notifs.fullscreenExpireTimeout : GlobalConfig.notifs.defaultExpireTimeout
        onTriggered: {
            // Always expire if the active workspace has a fullscreen window
            if (GlobalConfig.notifs.expire || notif.hasFullscreen)
                notif.popup = false;
        }
    }

    readonly property LazyLoader dummyImageLoader: LazyLoader {
        active: false

        // qmllint disable uncreatable-type
        PanelWindow {
            // qmllint enable uncreatable-type
            implicitWidth: TokenConfig.sizes.notifs.image
            implicitHeight: TokenConfig.sizes.notifs.image
            color: "transparent"
            mask: Region {}

            Image {
                function tryCache(): void {
                    if (status !== Image.Ready || width != TokenConfig.sizes.notifs.image || height != TokenConfig.sizes.notifs.image)
                        return;

                    const cacheKey = notif.appName + notif.summary + notif.notificationId + notif.image;
                    let h1 = 0xdeadbeef, h2 = 0x41c6ce57, ch;
                    for (let i = 0; i < cacheKey.length; i++) {
                        ch = cacheKey.charCodeAt(i);
                        h1 = Math.imul(h1 ^ ch, 2654435761);
                        h2 = Math.imul(h2 ^ ch, 1597334677);
                    }
                    h1 = Math.imul(h1 ^ (h1 >>> 16), 2246822507);
                    h1 ^= Math.imul(h2 ^ (h2 >>> 13), 3266489909);
                    h2 = Math.imul(h2 ^ (h2 >>> 16), 2246822507);
                    h2 ^= Math.imul(h1 ^ (h1 >>> 13), 3266489909);
                    const hash = (h2 >>> 0).toString(16).padStart(8, 0) + (h1 >>> 0).toString(16).padStart(8, 0);

                    const cache = `${Paths.notifimagecache}/${hash}.png`;
                    CUtils.saveItem(this, Qt.resolvedUrl(cache), () => {
                        notif.image = cache;
                        notif.dummyImageLoader.active = false;
                    }, () => {
                        // caelestia4: a failed save used to leave this hidden layer window open for the whole life
                        // of the notification; close it and keep showing the original image
                        notif.dummyImageLoader.active = false;
                    });
                }

                anchors.fill: parent
                source: Qt.resolvedUrl(notif.image)
                fillMode: Image.PreserveAspectCrop
                cache: false
                asynchronous: true
                opacity: 0

                // caelestia4: an image that fails to load never becomes Ready, so tryCache never closed this hidden
                // layer window; close it here instead
                onStatusChanged: {
                    if (status === Image.Error || (status === Image.Null && !notif.image))
                        notif.dummyImageLoader.active = false;
                    else
                        tryCache();
                }
                onWidthChanged: tryCache()
                onHeightChanged: tryCache()

                // caelestia4: last guard. The image may never reach the target size, or saveItem may return early
                // without calling back (no window, grab failed); close the hidden window after 30 s either way
                Timer {
                    running: true
                    interval: 30000
                    onTriggered: notif.dummyImageLoader.active = false
                }
            }
        }
    }

    readonly property Connections conn: Connections {
        function onClosed(reason: int): void {
            if (reason === NotificationCloseReason.CloseRequested)
                notif.withdrawn();
            else
                notif.close();
        }

        function onSummaryChanged(): void {
            notif.summary = notif.notification.summary;
        }

        function onBodyChanged(): void {
            notif.body = notif.notification.body;
        }

        function onAppIconChanged(): void {
            notif.appIcon = notif.notification.appIcon;
        }

        function onAppNameChanged(): void {
            notif.appName = notif.notification.appName;
        }

        function onImageChanged(): void {
            notif.image = notif.notification.image;
            notif.maybeTriggerDummyImageLoader();
        }

        function onExpireTimeoutChanged(): void {
            notif.expireTimeout = notif.notification.expireTimeout;
        }

        function onUrgencyChanged(): void {
            notif.urgency = notif.notification.urgency;
        }

        function onResidentChanged(): void {
            notif.resident = notif.notification.resident;
        }

        function onHasActionIconsChanged(): void {
            notif.hasActionIcons = notif.notification.hasActionIcons;
        }

        function onActionsChanged(): void {
            // qmllint disable unresolved-type
            notif.actions = notif.notification.actions.map(a => ({
                        // qmllint enable unresolved-type
                        identifier: a.identifier,
                        text: a.text,
                        invoke: () => a.invoke()
                    }));
        }

        function onHintsChanged(): void {
            notif.hints = notif.notification.hints;
        }

        target: notif.notification
    }

    function updateTimeStr(): void {
        const diff = Date.now() - time.getTime();
        const m = Math.floor(diff / 60000);
        ageMins = m;

        if (m < 1) {
            timeStrTimer.interval = 5000;
        } else {
            const h = Math.floor(m / 60);
            const d = Math.floor(h / 24);

            if (d > 0)
                timeStrTimer.interval = 3600000;
            else if (h > 0)
                timeStrTimer.interval = 300000;
            else
                timeStrTimer.interval = m < 10 ? 30000 : 60000;
        }
    }

    function maybeTriggerDummyImageLoader(): void {
        if (image && !image.startsWith("image://icon/") && !image.startsWith(Paths.notifimagecache))
            dummyImageLoader.active = true;
    }

    function lock(item: Item): void {
        locks.add(item);
    }

    function unlock(item: Item): void {
        locks.delete(item);
        if (closed)
            close();
    }

    function close(): void {
        closed = true;
        if (locks.size === 0 && Notifs.list.includes(this)) {
            Notifs.list = Notifs.list.filter(n => n !== this);
            const transientPopup = isTransient;
            notification?.dismiss();
            while (earlier.length > 0) // caelestia4: the card stood for these, too
                release(earlier[0])?.dismiss();
            // The island draws the last popup through its 100 ms fade (DiViewSwitch).
            // Leave its text alive for the animation only, outside both lists.
            destroy(transientPopup ? 150 : 0);
        }
    }

    // caelestia4: a function, as adopt() needs it too. Without a notification (one from the saved history) it does nothing
    function load(): void {
        if (!notification)
            return;

        notificationId = notification.id;
        summary = notification.summary;
        body = notification.body;
        appIcon = notification.appIcon;
        appName = notification.appName;
        image = notification.image;
        maybeTriggerDummyImageLoader();
        expireTimeout = notification.expireTimeout;
        hints = notification.hints;
        urgency = notification.urgency;
        resident = notification.resident;
        hasActionIcons = notification.hasActionIcons;
        // qmllint disable unresolved-type
        actions = notification.actions.map(a => ({
                    // qmllint enable unresolved-type
                    identifier: a.identifier,
                    text: a.text,
                    invoke: () => a.invoke()
                }));
    }

    // caelestia4: the same notification once more (Notifs.repeatOf): this card becomes the new one's, counts it and is
    // as new as it. The older one stays open behind it, as it would with a card of its own: its app can still take it back
    // or change it, and isn't told that the user has seen it. An app that never stops doesn't get to pile them up: past
    // the limit the oldest ends as expired
    function adopt(next: Notification, show: bool): void {
        if (notification) {
            earlier.push(earlierComp.createObject(notif, {
                target: notification,
                time
            }));
        } else {
            savedRepeats = repeats;
            savedTime = time;
        }
        notification = next; // conn follows it, so the end of the older one isn't the end of this card
        load();
        time = new Date();
        repeats++;
        updateTimeStr();
        if (show && !popup)
            popup = true; // starts the timer, too
        else if (popup && timer.running) // stopped: the pointer is on the popup and holds it
            timer.restart();
        if (earlier.length > earlierLimit)
            release(earlier[0]).expire();
    }

    // caelestia4: an older one that this card doesn't stand for any more, or null when it already doesn't
    function release(one: Connections): Notification {
        const i = earlier.indexOf(one);
        if (i < 0)
            return null;
        earlier.splice(i, 1);
        const its = one.target as Notification;
        one.target = null;
        one.destroy();
        return its;
    }

    readonly property Component earlierComp: Component {
        Connections {
            id: one

            property date time

            // Its app has other words for it now: no repeat any more
            function changed(): void {
                const its = notif.release(one);
                if (!its)
                    return;
                notif.repeats--;
                Notifs.add(its, notif.popup);
            }

            function onClosed(): void {
                if (!notif.release(one))
                    return;
                notif.repeats--;
                Notifs.save();
            }

            // What Notifs.repeatOf compares
            function onAppNameChanged(): void {
                changed();
            }

            function onSummaryChanged(): void {
                changed();
            }

            function onBodyChanged(): void {
                changed();
            }

            function onAppIconChanged(): void {
                changed();
            }

            function onUrgencyChanged(): void {
                changed();
            }

            function onTransientChanged(): void {
                changed();
            }

            function onActionsChanged(): void {
                changed();
            }
        }
    }

    // caelestia4: the app took back its notification. With repeats that is the newest one alone: the card is the one before
    // it then, as if that had kept a card of its own, and goes with the last one. Those from before the shell started stay,
    // as they do without merging; nothing can answer their buttons
    function withdrawn(): void {
        const last = earlier[earlier.length - 1] ?? null;
        if (closed || (!last && savedRepeats === 0)) {
            close();
            return;
        }
        time = last ? last.time : savedTime;
        repeats = last ? repeats - 1 : savedRepeats;
        notification = last ? release(last) : null;
        load();
        if (!last)
            actions = [];
        updateTimeStr();
        popup = false;
        Notifs.list = [...Notifs.list].sort((a, b) => b.time - a.time);
        Notifs.save();
    }

    Component.onCompleted: load()
}
