// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), services/Notifications.qml (popupList, silent, unread only); caelestia4 changes: a read-only view over Caelestia's notification service
pragma Singleton

import QtQuick
import Quickshell
import qs.modules.caelestia.adapters as CA

// caelestia4: what the fork's bar reads from its Notifications service, taken from Caelestia's (CA.Notifs, which owns
// the desktop notification D-Bus name here). The end-4 bar must never use end-4's own notification service (the
// Notifications singleton in qs.services): creating it starts a second NotificationServer.
// - popupList: the notifications showing as popups now, oldest first (CA.NotifData items: summary, body, appName,
//   appIcon, image, time, ...).
// - silent: do not disturb.
// - unread: the fork counts notifications since its sidebar was last opened. Caelestia keeps no such count; the
//   notifications not yet dismissed (what Caelestia's notification list shows) stand in for it.
Singleton {
    id: root

    readonly property var popupList: CA.Notifs.popups
    readonly property bool silent: CA.Notifs.dnd
    readonly property int unread: CA.Notifs.notClosed.length
}
