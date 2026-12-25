import QtQuick
import QtTest
import Quickshell
import qs.modules.caelestia.bluetooth
import qs.services

ShellRoot {
    id: root

    readonly property string hostile: "<b>photo</b> *x* [y](z)"

    readonly property string longName: "holiday.jpg " + "W".repeat(200) + ".exe"
    readonly property var stub: BluetoothReceiveService
    readonly property var win: stub.windows[0]

    TestEvent { id: events }

    ReceivePrompt {}

    function check(ok, what) {
        if (!ok)
            console.log("RECEIVE FAIL " + what);
    }

    function all(item, name) {
        const found = item.objectName === name ? [item] : [];
        for (const child of item.children)
            found.push(...all(child, name));
        return found;
    }

    function one(name) {
        return all(win.contentItem, name)[0];
    }

    function press(item) {
        events.mousePress(item, item.width / 2, item.height / 2, Qt.LeftButton, Qt.NoModifier, 1);
    }

    function release(item) {
        events.mouseRelease(item, item.width / 2, item.height / 2, Qt.LeftButton, Qt.NoModifier, 1);
    }

    function click(item) {
        press(item);
        release(item);
    }

    function rows(sent) {
        stub.transfers = [
            {id: "one", incoming: true, name: root.hostile, device: "<i>phone</i>", size: 4096, transferred: sent, status: "active", error: ""},
            {id: "two", incoming: true, name: "b\n\u202ec", device: "laptop", size: 0, transferred: sent, status: "active", error: ""}
        ];
    }

    property bool guardedAfterMove: false

    Timer {
        id: guard
        interval: 150
        onTriggered: {
            root.click(root.one("receiveAccept"));
            root.guardedAfterMove = root.stub.answers.join() === "b+,c-";
        }
    }

    Timer {
        property int step: 0
        property real height: 0
        readonly property var stub: root.stub

        running: true
        repeat: true
        interval: 650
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
            if (step === 0) {
                root.check(!root.win, "a window with nothing to show");
                stub.name = root.hostile;
                stub.showing = true;
            }
            const yes = root.one("receiveAccept");
            const no = root.one("receiveReject");
            const cancels = root.all(root.win.contentItem, "transferCancel");
            switch (step++) {
            case 0:
                root.check(!yes.visible && !cancels.length, "nothing to show");
                stub.request = {token: "a", size: 2048};
                root.check(yes.visible && yes.disabled && no.disabled, "the guard");
                root.click(yes);
                root.check(!stub.answers.length, "a click inside the guard");
                root.check(root.one("receiveUnpaired").visible && !root.one("receiveCovers").visible && root.one("receiveSize").text === "2.0 KiB", "unpaired, size " + root.one("receiveSize").text);
                root.check(root.one("receiveName").text === root.hostile && root.one("receiveName").textFormat === Text.PlainText
                    && root.one("receiveDevice").text === "<i>phone</i>" && root.one("receiveDevice").textFormat === Text.PlainText, "plain names");
                break;
            case 1:
                root.press(yes);
                stub.request = {token: "b"};
                stub.paired = true;
                break;
            case 2:
                // The second guard has passed too: the press still belongs to the first request.
                root.release(yes);
                root.check(!stub.answers.length, "a press from an earlier request");
                root.check(!root.one("receiveUnpaired").visible && root.one("receiveCovers").visible && root.one("receiveSize").text === "Unknown size", "paired, no size");
                for (const key of [Qt.Key_Return, Qt.Key_Space, Qt.Key_Escape])
                    events.keyClick(key, Qt.NoModifier, 1);
                root.check(!stub.answers.length, "a key");
                root.click(yes);
                root.check(stub.answers.join() === "b+" && !yes.visible, "accept");
                stub.request = {token: "c", size: 0, sized: true};
                root.check(root.one("receiveSize").text === "0 B", "an empty file's size " + root.one("receiveSize").text);
                break;
            case 3:
                root.click(no);
                root.check(stub.answers.join() === "b+,c-", "reject");
                root.rows(1024);
                break;
            case 4: {
                const bars = root.all(root.win.contentItem, "transferProgress");
                const texts = root.all(root.win.contentItem, "transferStatus").map(t => t.text);
                const names = root.all(root.win.contentItem, "transferName");
                root.check(cancels[0].visible && cancels.length === 2, "two rows");
                root.check(names[0].text === root.hostile && names[1].text === "b⏎⟨U+202E⟩c" && names.every(n => n.textFormat === Text.PlainText), "row names");
                root.check(!bars[0].indeterminate && bars[0].value === 0.25 && bars[1].indeterminate, "progress");
                root.check(texts.join() === "1.0 KiB of 4.0 KiB,1.0 KiB", "amounts " + texts);
                root.press(cancels[1]);
                root.rows(2048);
                root.release(root.all(root.win.contentItem, "transferCancel")[1]);
                root.check(stub.cancelled.join() === "two", "cancel across a progress update");
                root.press(cancels[0]);
                stub.transfers = stub.transfers.slice(1);
                break;
            }
            case 5:
                root.check(cancels.length === 1, "a row left");
                root.release(cancels[0]);
                root.check(stub.cancelled.join() === "two", "a press on a row that went");
                stub.transfers = [Object.assign({}, stub.transfers[0], {status: "error", error: "Lost"})];
                root.check(!cancels[0].visible && root.all(root.win.contentItem, "transferStatus")[0].text === "Lost", "an error row");
                stub.transfers = [Object.assign({}, stub.transfers[0], {status: "saving", error: ""})];
                root.check(!cancels[0].visible && root.all(root.win.contentItem, "transferStatus")[0].text === "Saving…", "Cancel on a file that has arrived");
                stub.transfers = [];
                root.check(!root.all(root.win.contentItem, "transferName").length, "empty");
                stub.name = root.longName;
                stub.request = {token: "d"};
                root.rows(1024);
                break;
            case 6: {
                const name = root.one("receiveName");
                root.check(!yes.disabled && !name.truncated && name.text.startsWith("holiday.jpg W") && name.text.endsWith("W.exe"), "a long name " + name.text);
                height = root.win.height;
                // Accept moves down to where a row's Cancel was.
                stub.transfers = stub.transfers.slice(1);
                break;
            }
            case 7:
                root.check(root.win.height < height, "the window's height " + root.win.height);
                root.check(!yes.disabled, "the guard ends");
                stub.transfers = [];
                guard.start();
                break;
            case 8:
                root.check(root.guardedAfterMove, "a click just after the card moved");
                root.click(yes);
                root.check(stub.answers.join() === "b+,c-,d+", "accept after the move " + stub.answers);
                root.check(stub.windows.length === 1, "windows " + stub.windows.length);
                console.log("RECEIVE PASS");
                Qt.quit();
            }
        }
    }
}
