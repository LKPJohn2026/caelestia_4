import QtQuick
import QtTest
import Quickshell
import qs
import qs.modules.caelestia.bluetooth
import qs.services
import Test.Native

ShellRoot {
    id: root
    readonly property var service: BluetoothSendService
    readonly property var paths: ["/tmp/-first %20", "/tmp/a\n'b"]
    readonly property string nextSelection: '{"paths":["/tmp/other"]}'
    readonly property var window: prompt.windowLoader.item
    property var beforeLock
    SendPrompt { id: prompt }
    TestEvent { id: events }

    function control(name, item = window?.contentItem) {
        if (!item || !item.visible) return null;
        if (item.objectName === name) return item;
        for (const child of item.children) {
            const found = control(name, child);
            if (found) return found;
        }
        return null;
    }

    function clickable(name) {
        const item = control(name);
        return !!item && item.width > 0 && item.height > 0;
    }

    function click(name) {
        const item = control(name);
        if (!item || !item.width || !item.height) {
            console.error("SEND FAIL missing control", name);
            Qt.quit();
            return;
        }
        events.mouseClick(item, item.width / 2, item.height / 2, Qt.LeftButton, Qt.NoModifier, 1);
    }

    function summary(count, destination) {
        const label = control("sendSummary");
        if (!label || !label.width || !label.height || !label.text.includes(String(count))) return false;
        const y = label.mapToItem(window.contentItem, 0, 0).y;
        return y >= 0 && y + label.height <= window.height && (!destination ||
            (label.text.includes(destination) && label.text.includes("remote") && label.text.includes("Not paired")));
    }

    Timer {
        interval: 150
        running: true
        repeat: true
        property int step: 0
        // A step that finds its state not there yet is asked again, up to 15 s: a busy machine lays a window out later
        // than the next tick
        property double since: Date.now()
        onStepChanged: since = Date.now()
        // A made-up key or click lets other events in, this timer's too: never a step inside a step
        property bool inStep: false
        onTriggered: {
            if (inStep)
                return;
            inStep = true;
            try {
                turn();
            } finally {
                inStep = false;
            }
        }
        function turn(): void {
            const s = root.service;
            const devices = BluetoothSendDevices;
            const sender = BluetoothSender;
            switch (step) {
            case 0:
                if (sender.calls || devices.lookups || s.choose('{"paths":["relative"]}') !== "invalid"
                    || s.choose('{"paths":[]}') !== "invalid" || s.choose('{"paths":"bad"}') !== "invalid"
                    || s.choose('["/tmp/old"]') !== "invalid" || s.choose("bad") !== "invalid") break;
                console.log("SEND READY");
                ++step;
                return;
            case 1:
                // The Atlas invocation in run.sh opens the real picker.
                if (!s.opened || !root.window?.visible) return;
                if (JSON.stringify(s.files) !== JSON.stringify(root.paths) || sender.calls || s.selected
                    || s.choose(root.nextSelection) !== "busy" || !root.summary(2)
                    || !root.control("sendDevice")?.text.includes("Not paired") || !root.clickable("sendDevice")) break;
                root.click("sendDevice");
                devices.powered = false;
                root.click("sendConfirm");
                ++step;
                return;
            case 2:
                if (s.error !== "off" || sender.calls) break;
                devices.powered = true;
                devices.opp = false;
                s.refresh();
                ++step;
                return;
            case 3:
                if (s.error !== "opp" || sender.calls) break;
                devices.opp = true;
                s.refresh();
                ++step;
                return;
            case 4:
                if (!root.clickable("sendDevice")) break;
                root.click("sendDevice");
                devices.address = "other";
                root.click("sendConfirm");
                ++step;
                return;
            case 5:
                if (sender.calls || s.selected || s.error !== "connection") break;
                devices.address = "remote";
                s.refresh();
                ++step;
                return;
            case 6:
                if (!root.clickable("sendDevice")) break;
                root.click("sendDevice");
                devices.paired = true;
                root.click("sendConfirm");
                ++step;
                return;
            case 7:
                if (sender.calls || s.selected || s.error !== "connection") break;
                devices.paired = false;
                s.refresh();
                ++step;
                return;
            case 8:
                if (!root.clickable("sendDevice")) break;
                root.click("sendDevice");
                devices.prefix = "New ";
                s.refresh();
                if (s.deviceName !== "New 0") break;
                devices.prefix = "Phone ";
                root.click("sendConfirm");
                ++step;
                return;
            case 9:
                if (!s.running || sender.calls !== 1 || JSON.stringify(sender.sent) !== JSON.stringify(root.paths)) break;
                const rows = root.control("sendRows");
                const waiting = rows?.itemAtIndex(1);
                if (!waiting || root.control("transferProgress", waiting)?.indeterminate !== false || !root.clickable("transferCancel")) break;
                root.click("transferCancel");
                ++step;
                return;
            case 10:
                if (s.rows[0].status !== "cancelled" || !s.running) break;
                if (root.control("transferIcon", root.control("sendRows").itemAtIndex(0))?.text !== "cancel") break;
                sender.finish("error");
                ++step;
                return;
            case 11:
                const failed = root.control("sendRows")?.itemAtIndex(1);
                if (!failed || root.control("transferStatus", failed)?.text !== "Failed"
                    || root.control("batchProgress")?.text !== "0 of 2 sent, 1 failed, 1 cancelled"
                    || root.control("sendError", failed)?.text !== s.explain("refused")) break;
                if (s.choose(root.nextSelection) !== "ok" || s.rows.length) break;
                ++step;
                return;
            case 12:
                if (!root.window || !root.summary(1)) break;
                root.window.visible = false;
                ++step;
                return;
            case 13:
                if (s.opened) break;
                s.pick("/phone9");
                ++step;
                return;
            case 14:
                // The selected device and final file are outside the first viewport.
                if (!root.summary(30, "Phone 9") || sender.calls !== 1
                    || root.control("invalidFiles")?.text !== "Invalid files: 1") break;
                root.beforeLock = root.window;
                GlobalStates.screenLocked = true;
                s.confirm();
                if (sender.calls !== 1 || s.confirming || s.choose(root.nextSelection) !== "busy") break;
                ++step;
                return;
            case 15:
                if (!root.window?.visible || root.window !== root.beforeLock) break;
                GlobalStates.screenLocked = false;
                ++step;
                return;
            case 16:
                if (!root.clickable("sendConfirm")) break;
                root.click("sendConfirm");
                ++step;
                return;
            case 17:
                if (sender.calls !== 2 || sender.sent.length !== 30 || sender.sent.includes("/photo-30")
                    || !root.clickable("transferCancel")) break;
                root.click("transferCancel");
                root.click("sendClose");
                ++step;
                return;
            case 18:
                if (s.opened || !s.running || s.rows[0].status !== "cancelled") break;
                GlobalStates.screenLocked = true;
                sender.finish("complete");
                ++step;
                return;
            case 19:
                if (s.choose(root.nextSelection) !== "busy") break;
                GlobalStates.screenLocked = false;
                s.close();
                s.pick("/phone9");
                ++step;
                return;
            case 20:
                if (!root.clickable("sendConfirm")) break;
                root.click("sendConfirm");
                ++step;
                return;
            case 21:
                if (!root.clickable("transferCancel")) break;
                root.click("transferCancel");
                GlobalStates.screenLocked = true;
                root.beforeLock = root.window;
                sender.finish("error");
                ++step;
                return;
            case 22:
                if (sender.calls !== 3 || !root.window?.visible || s.running) break;
                GlobalStates.screenLocked = false;
                if (root.window !== root.beforeLock) break;
                s.close();
                s.pick("/phone9");
                ++step;
                return;
            case 23:
                if (!root.clickable("sendConfirm")) break;
                root.click("sendConfirm");
                ++step;
                return;
            case 24:
                root.beforeLock = root.window;
                GlobalStates.screenLocked = true;
                sender.transfers = sender.sent.map((name, i) => ({
                    id: String(i), name, status: i === 0 ? "error" : i < 25 ? "complete" : "queued",
                    connecting: i === 25
                }));
                ++step;
                return;
            case 25:
                const list = root.control("sendRows");
                const current = list?.itemAtIndex(25);
                if (!current || current.y < list.contentY || current.y + current.height > list.contentY + list.height + 1
                    || root.control("batchProgress")?.text !== "24 of 30 sent, 1 failed, 0 cancelled"
                    || root.control("transferStatus", current)?.text !== "Connecting…") break;
                GlobalStates.screenLocked = false;
                sender.transfers = sender.transfers.map((r, i) => i === 25 ? Object.assign({}, r, {cancelling:true}) : r);
                ++step;
                return;
            case 26:
                const cancelling = root.control("sendRows")?.itemAtIndex(25);
                if (!cancelling || root.control("transferCancel", cancelling)
                    || root.control("transferStatus", cancelling)?.text !== "Cancelling…") break;
                sender.transfers = sender.transfers.map(r => Object.assign({}, r, {status:"complete"}));
                ++step;
                return;
            case 27:
                if (!root.window?.visible || root.window !== root.beforeLock || s.running
                    || root.control("batchProgress")?.text !== "30 of 30 sent, 0 failed, 0 cancelled") break;
                // Shared RECEIVE row during an asynchronous save.
                sender.transfers = [{id:"incoming", incoming:true, name:"sample", status:"saving", size:0}];
                ++step;
                return;
            case 28:
                const saving = root.control("sendRows")?.itemAtIndex(0);
                if (!saving || root.control("transferStatus", saving)?.text !== "Saving…"
                    || root.control("transferCancel", saving)
                    || root.control("transferProgress", saving)?.value !== 1) break;
                s.close();
                if (s.choose('{"paths":["/photo-30"]}') !== "ok") break;
                ++step;
                return;
            case 29:
                if (!root.clickable("sendDevice")) break;
                root.click("sendDevice");
                if (!root.control("sendConfirm")?.disabled || s.sendable.length || s.invalidCount !== 1) break;
                s.confirm();
                if (s.confirming || sender.calls !== 4) break;
                console.log("SEND PASS");
                Qt.quit();
                return;
            }
            if (Date.now() - since < 15000) return;
            console.error("SEND FAIL", step);
            Qt.quit();
        }
    }
}
