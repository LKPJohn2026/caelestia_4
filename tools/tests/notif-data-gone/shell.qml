// caelestia4: a notification popup (notifications/Notification.qml) built for real, offscreen, whose NotifData is
// destroyed while the popup still binds to it. The host logged a burst of "Cannot read property ... of null" from the
// popup; the exact host order is unconfirmed. Steps: the popup locks its data; a closed one stays while the popup
// holds it; the popup's end (unlock, close, destroy) is only a no-warning check and does not reproduce the burst;
// data destroyed under a live popup (the guarded case) leaves a null modelData that the popup's functions and
// handlers take. run.sh fails on any warning of Notification.qml. Prints PASS/FAIL lines and "GONE DONE fails=N".
// Run by run.sh
import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.caelestia.adapters
import qs.modules.caelestia.notifications

ShellRoot {
    id: root
    property int fails: 0
    property int at: 0
    property real since: Date.now()

    function check(ok, what) { console.log((ok ? "PASS " : "FAIL ") + what); if (!ok) root.fails += 1; }
    function find(item, test) {
        if (test(item)) return item;
        for (const child of item.children) {
            const f = find(child, test);
            if (f) return f;
        }
        return null;
    }

    Component {
        id: notifComp
        NotifData {}
    }
    Component {
        id: popupComp
        Notification { width: 400 }
    }
    Item { id: holder; width: 400; height: 2000 }

    // Guarded references: each turns null when its object is destroyed
    property NotifData closedData: null
    property NotifData goneData: null
    property Item closedPopup: null
    property Item gonePopup: null
    function make(props) {
        return notifComp.createObject(root, Object.assign({ "appName": "Mail", "summary": "Hello", "body": "Hi **there**",
            "notificationId": "7", "popup": true, "hints": { "value": 40 },
            "actions": [{ "identifier": "a", "text": "Open", "invoke": () => {} }] }, props));
    }

    property var plan: [
        { name: "config", wait: () => Config.ready, run: () => {
            root.closedData = root.make({});
            root.closedPopup = popupComp.createObject(holder, { "modelData": root.closedData });
            root.goneData = root.make({ "notificationId": "8", "image": "image://icon/x" });
            root.gonePopup = popupComp.createObject(holder, { "modelData": root.goneData });
        } },
        { name: "locked", run: () => {
            root.check(root.closedData.locks.has(root.closedPopup), "the popup locks its notification");
            root.closedData.close();
        } },
        { name: "closed, still held", run: () => {
            root.check(root.closedData !== null && root.closedData.closed,
                "a closed notification stays while its popup holds it");
            root.closedPopup.destroy();
        } },
        { name: "popup gone", wait: () => root.closedPopup === null, run: () => {} },
        { name: "data gone", wait: () => root.closedData === null, run: () => {
            root.check(true, "the popup's end destroys the closed notification (a no-warning check only, not the host burst)");
            root.goneData.destroy();
        } },
        { name: "data gone under a live popup", wait: () => root.goneData === null, run: () => {
            const p = root.gonePopup;
            root.check(p !== null && p.modelData === null, "the popup outlives its notification: modelData is null");
            root.check(p.canAskAgent === false, "no Ask the agent without a notification");
            p.askAgent();
            const area = root.find(p, x => x.hasOwnProperty("preventStealing"));
            area.entered();
            area.exited();
            p.destroy();
        } },
        { name: "live popup gone", wait: () => root.gonePopup === null, run: () => {
            root.check(true, "a popup whose notification is gone is destroyed without a warning (run.sh)");
        } }
    ]

    Timer {
        interval: 50
        running: true
        repeat: true
        onTriggered: {
            if (root.at >= root.plan.length) {
                stop();
                console.log("GONE DONE fails=" + root.fails);
                Qt.quit();
                return;
            }
            const step = root.plan[root.at];
            if (step.wait && !step.wait()) {
                if (Date.now() - root.since > 20000) {
                    root.check(false, "timed out waiting at " + step.name);
                    root.at = root.plan.length;
                }
                return;
            }
            try {
                step.run();
            } catch (e) {
                root.check(false, step.name + " threw " + e);
            }
            root.at += 1;
            root.since = Date.now();
        }
    }
}
