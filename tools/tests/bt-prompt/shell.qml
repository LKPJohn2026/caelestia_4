import QtQuick
import QtTest
import Quickshell
import Quickshell.Wayland
import qs.modules.caelestia.bluetooth

ShellRoot {
    id: root

    QtObject {
        id: stub

        property var request: ({})
        property QtObject localDevice: null
        function cancelAttempt(device) {
            root.check(device === stub, 49);
            localDevice = null;
        }
        property bool startedHere: true
        readonly property string deviceName: "<b>headset</b>"
        readonly property bool active: !!request.token
        readonly property bool needsInput: ["RequestPinCode", "RequestPasskey"].includes(request.method)
        property int answers: 0
        property bool accepted: false

        function answer(token, accept, input) {
            root.check(token === request.token && !!token, 1);
            root.check(!!input === (accept && needsInput), 2);
            ++answers;
            accepted = accept;
            return true;
        }
    }

    TestEvent { id: events }

    FloatingWindow {
        implicitWidth: 420
        implicitHeight: 520
        visible: true

        PairingCancelButton {
            id: cancelButton
            anchors.bottom: parent.bottom
            service: stub
            device: stub
        }

        PairingRequestCard {
            id: card

            service: stub
            width: parent.width
            height: implicitHeight
        }
    }

    function check(ok, step) {
        if (!ok)
            console.log("CARD FAIL " + step);
    }

    function find(item, predicate) {
        if (predicate(item))
            return item;
        for (const child of item.children) {
            const match = find(child, predicate);
            if (match)
                return match;
        }
        return null;
    }

    function control(name) {
        return find(card, item => item.objectName === name);
    }

    function show(method, token, entered = 0) {
        stub.request = {method, token, entered, hasProgress: entered > 0, code: "sample", uuid: "<i>service</i>"};
    }

    function click(item) {
        events.mouseClick(item, item.width / 2, item.height / 2, Qt.LeftButton, Qt.NoModifier, 1);
    }

    function keyboardIgnored(count) {
        for (const key of [Qt.Key_Return, Qt.Key_Enter, Qt.Key_Escape])
            events.keyClick(key, Qt.NoModifier, 1);
        root.check(stub.answers === count, 25);
    }

    Timer {
        id: guardProbe

        property real started
        interval: 400
        onTriggered: {
            // On a loaded builder both timers may be delivered in the same frame.
            if (Date.now() - started < 500)
                root.check(card.guarded, 23);
        }
    }

    Timer {
        property int step: 0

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
            const yes = root.control("pairingAccept");
            const no = root.control("pairingReject");
            const input = root.control("pairingInput");
            switch (step++) {
            case 0:
                guardProbe.started = Date.now();
                root.show("RequestConfirmation", "a");
                guardProbe.start();
                root.check(card.guarded && yes.disabled && no.disabled, 3);
                root.click(yes);
                root.check(!stub.answers && !input.visible, 4);
                root.check(root.find(card, i => i.text === stub.deviceName)?.textFormat === Text.PlainText, 5);
                break;
            case 1:
                root.check(!card.guarded && !yes.activeFocus && !no.activeFocus, 6);
                events.mousePress(yes, yes.width / 2, yes.height / 2, Qt.LeftButton, Qt.NoModifier, 1);
                root.check(yes.pressed, 7);
                root.show("RequestConfirmation", "b");
                root.check(card.guarded, 8);
                break;
            case 2:
                // Release after the second guard also expired. It must not accept the replacement.
                events.mouseRelease(yes, yes.width / 2, yes.height / 2, Qt.LeftButton, Qt.NoModifier, 1);
                root.check(!stub.answers, 9);
                root.keyboardIgnored(0);
                root.click(yes);
                root.check(stub.answers === 1 && stub.accepted, 10);
                root.show("DisplayPasskey", "c");
                root.check(!yes.visible && !no.visible && !input.visible, 11);
                break;
            case 3:
                root.check(!root.find(card, i => i.visible && i.text === "0 of 6 digits entered"), 32);
                root.show("DisplayPasskey", "c", 2);
                root.check(root.control("pairingProgress")?.visible, 33);
                stub.request = Object.assign({}, stub.request, {entered: 0});
                root.check(root.control("pairingProgress")?.visible, 34);
                root.check(!card.guarded && card.token === "c" && !yes.visible, 12);
                root.show("DisplayPinCode", "d");
                root.check(!yes.visible && !input.visible, 13);
                root.show("RequestPasskey", "e");
                break;
            case 4:
                root.check(input.visible && input.activeFocus && input.echoMode === TextInput.Password, 14);
                input.text = "invalid";
                events.keyClick(Qt.Key_Return, Qt.NoModifier, 1);
                root.check(yes.disabled && stub.answers === 1, 15);
                input.text = String(1);
                root.check(!yes.disabled, 16);
                events.keyClick(Qt.Key_Return, Qt.NoModifier, 1);
                root.check(stub.answers === 2 && stub.accepted, 17);
                root.show("RequestPinCode", "f");
                root.check(!input.text && yes.disabled, 18);
                input.text = "sample";
                events.keyClick(Qt.Key_Return, Qt.NoModifier, 1);
                root.check(card.guarded && stub.answers === 2, 24);
                events.keyPress(Qt.Key_Enter, Qt.NoModifier, 1);
                break;
            case 5:
                events.keyRelease(Qt.Key_Enter, Qt.NoModifier, 1);
                root.check(stub.answers === 2, 30);
                events.keyPress(Qt.Key_Enter, Qt.NoModifier, 1);
                root.show("RequestPinCode", "replacement");
                input.text = "sample";
                break;
            case 6:
                // The replacement now has valid input and its guard has elapsed.
                input.handleKey({key: Qt.Key_Enter, isAutoRepeat: true}, true);
                events.keyRelease(Qt.Key_Enter, Qt.NoModifier, 1);
                root.check(stub.answers === 2, 26);
                input.text = "ệ".repeat(6);
                events.keyClick(Qt.Key_Return, Qt.NoModifier, 1);
                root.check(yes.disabled && stub.answers === 2, 27);
                input.text = "sample";
                events.keyClick(Qt.Key_Enter, Qt.NoModifier, 1);
                root.check(stub.answers === 3 && stub.accepted, 28);
                root.show("RequestPasskey", "cancel");
                events.keyPress(Qt.Key_Escape, Qt.NoModifier, 1);
                input.handleKey({key: Qt.Key_Escape, isAutoRepeat: true}, false);
                input.handleKey({key: Qt.Key_Escape, isAutoRepeat: true}, true);
                root.check(stub.answers === 3, 31);
                events.keyRelease(Qt.Key_Escape, Qt.NoModifier, 1);
                root.check(stub.answers === 4 && !stub.accepted, 29);
                root.show("RequestPinCode", "mouse");
                break;
            case 7:
                input.text = "sample";
                root.click(no);
                root.check(stub.answers === 5 && !stub.accepted, 19);
                root.show("AuthorizeService", "g");
                root.check(!input.visible && !input.text, 20);
                root.check(root.find(card, i => i.text === stub.request.uuid)?.textFormat === Text.PlainText, 21);
                break;
            case 8:
                root.keyboardIgnored(5);
                for (const [id, label] of [["110D", "Audio"], ["1124", "Keyboard or mouse"], ["1106", "File transfer"]]) {
                    stub.request = Object.assign({}, stub.request, {uuid: "0000" + id + "-0000-1000-8000-00805F9B34FB"});
                    root.check(!!root.find(card, i => i.visible && i.text === label), 35);
                }
                root.show("RequestAuthorization", "h");
                break;
            case 9:
                root.keyboardIgnored(5);
                stub.request = {};
                root.check(card.guarded && !card.token && stub.answers === 5, 22);
                stub.startedHere = false;
                root.show("RequestPinCode", "peer");
                break;
            case 10:
                root.check(!!root.find(card, i => i.visible && i.text === "The other device started this pairing."), 36);
                root.check(!input.activeFocus && card.keyboardMode === WlrKeyboardFocus.None, 37);
                events.keyClick(Qt.Key_A, Qt.NoModifier, 1);
                events.keyClick(Qt.Key_Return, Qt.NoModifier, 1);
                root.check(!input.text && stub.answers === 5, 38);
                root.click(input);
                root.check(input.activeFocus && card.keyboardMode === WlrKeyboardFocus.Exclusive, 39);
                input.text = "example";
                events.keyClick(Qt.Key_Return, Qt.NoModifier, 1);
                root.check(stub.answers === 6 && stub.accepted, 40);
                root.show("RequestPasskey", "peer2");
                break;
            case 11:
                root.check(!input.activeFocus && !input.text && card.keyboardMode === WlrKeyboardFocus.None, 41);
                root.click(input);
                root.check(input.activeFocus && card.keyboardMode === WlrKeyboardFocus.Exclusive, 42);
                events.keyClick(Qt.Key_Escape, Qt.NoModifier, 1);
                root.check(stub.answers === 7 && !stub.accepted, 45);
                stub.request = {};
                root.check(card.keyboardMode === WlrKeyboardFocus.None && !card.visible, 46);
                root.check(!root.find(card, i => i.visible && i.text === "The other device started this pairing."), 47);
                stub.startedHere = true;
                root.show("RequestPinCode", "local");
                break;
            case 12:
                root.check(input.activeFocus && card.keyboardMode === WlrKeyboardFocus.Exclusive, 43);
                root.show("RequestConfirmation", "confirm");
                root.check(card.keyboardMode === WlrKeyboardFocus.None, 44);
                root.check(!cancelButton.visible, 48);
                stub.localDevice = stub;
                root.check(cancelButton.visible, 50);
                root.click(cancelButton);
                root.check(!cancelButton.visible && !stub.localDevice, 51);
                console.log("CARD PASS");
                Qt.quit();
            }
        }
    }
}
