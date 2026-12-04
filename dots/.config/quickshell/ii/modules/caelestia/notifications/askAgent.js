.pragma library
.import "../../../services/ai/handoff.js" as Handoff
// caelestia4: the "Ask the agent about this" button on a notification (Notification.qml, the popup, and
// sidebar/NotifActionList.qml, the sidebar's list). The rule for when it shows and what it pre-fills is here once, so
// the two places cannot drift apart. The click only pre-fills the assistant's input (services/AssistantHandoff.qml);
// nothing is sent until the user presses Send, and sending taints the session as "notification".

// handoff: Config.options.ai.handoff. own: the notification is one of CrashWatch's (services/CrashWatch.qml), which
// carry their own "Ask the agent" action with the crash bundle. Fails closed: no readable options, no button
function shown(handoff, appName, own) {
    if (handoff === null || typeof handoff !== "object" || handoff.notifications !== true || own === true)
        return false;
    return !Handoff.blockedApp(typeof appName === "string" ? appName : "", handoff.blockApps);
}

// The pre-fill from NotifData's own fields: the body is the text as the app sent it (what Copy copies), never the
// rendered Markdown. lead: the translated line above the fence; visible: Safety.visibleText.
// -> { text, reason, cursor, warn, warnKey } (handoff.js fromNotification), or null
function prefill(notif, handoff, lead, visible) {
    if (notif === null || typeof notif !== "object")
        return null;
    const h = handoff !== null && typeof handoff === "object" ? handoff : {};
    return Handoff.fromNotification({
        "appName": notif.appName,
        "summary": notif.summary,
        "body": notif.body,
        "time": notif.time
    }, {
        "lead": lead,
        "maxChars": h.maxChars,
        "blockApps": h.blockApps,
        "visible": visible
    });
}
