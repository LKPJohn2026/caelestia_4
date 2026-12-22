pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.adapters
import qs.modules.caelestia.components
import qs.modules.caelestia.components.controls
import "../../../services/ai/safety.js" as Safety

StyledRect {
    id: root

    required property var service
    readonly property var request: service.request
    readonly property string token: service.active ? (request?.token ?? "") : ""
    readonly property string method: request?.method ?? ""
    readonly property bool displayOnly: method === "DisplayPinCode" || method === "DisplayPasskey"
    readonly property bool guarded: !visible || !token || delay.running
    readonly property bool passkey: method === "RequestPasskey"
    readonly property bool inputValid: !service.needsInput || (passkey ? /^[0-9]{1,6}$/.test(input.text) : validPin(input.text))
    readonly property int inset: Tokens.padding.large

    implicitHeight: content.implicitHeight + 2 * inset
    radius: Tokens.rounding.large
    color: Colours.palette.m3surfaceContainerHigh

    // BlueZ limits a PIN to 16 octets, not 16 displayed characters.
    function validPin(text: string): bool {
        if (!text || text.length > 16 || text.includes("\0"))
            return false;
        let bytes = 0;
        for (const ch of text) {
            const cp = ch.codePointAt(0);
            bytes += cp < 128 ? 1 : cp < 2048 ? 2 : cp < 65536 ? 3 : 4;
        }
        return bytes <= 16;
    }

    function decide(captured: string, accept: bool): void {
        if (!captured || captured !== token || displayOnly || !visible || (accept && (guarded || !inputValid)))
            return;
        const value = accept && service.needsInput ? input.text : "";
        if (!service.answer(captured, accept, value) && captured === token && value)
            input.isError = true;
    }

    function reset(): void {
        input.keyToken = "";
        input.clear();
        input.isError = false;
        delay.restart();
        // Input visibility can update after the request token changes.
        Qt.callLater(focusInput);
    }

    function focusInput(): void {
        if (input.visible && input.enabled)
            input.forceActiveFocus();
        else
            input.focus = false;
    }

    onTokenChanged: reset()
    onVisibleChanged: reset()
    Component.onCompleted: reset()

    Timer {
        id: delay
        interval: 500
    }

    // A press can outlive a request and its successor's guard. Never answer
    // the request at release time unless it also owned the original press.
    component Decision: TextButton {
        required property bool accept
        property string pressedToken: ""

        disabled: root.guarded || (accept && !root.inputValid)
        activeFocusOnTab: false
        onPressedChanged: {
            if (pressed)
                pressedToken = disabled ? "" : root.token;
        }
        onClicked: {
            const captured = pressedToken;
            pressedToken = "";
            if (!disabled)
                root.decide(captured, accept);
        }
    }

    ColumnLayout {
        id: content

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: root.inset
        spacing: Tokens.spacing.medium

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            MaterialIcon {
                text: "bluetooth_searching"
                color: Colours.palette.m3primary
                fontStyle: Tokens.font.icon.medium
            }

            StyledText {
                Layout.fillWidth: true
                text: Tr.tr("Bluetooth")
                font: Tokens.font.title.medium
            }
        }

        StyledText {
            Layout.fillWidth: true
            text: root.service.deviceName
            textFormat: Text.PlainText
            elide: Text.ElideMiddle
            maximumLineCount: 1
            font: Tokens.font.body.large
        }

        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.body.medium
            text: {
                switch (root.method) {
                case "RequestPinCode":
                    return Tr.tr("Enter the device PIN.");
                case "RequestPasskey":
                    return Tr.tr("Enter the passkey shown on the device.");
                case "DisplayPinCode":
                case "DisplayPasskey":
                    return Tr.tr("Type this code on the other device.");
                case "RequestConfirmation":
                    return Tr.tr("Do both devices show this code?");
                case "RequestAuthorization":
                    return Tr.tr("Allow this device to pair?");
                case "AuthorizeService":
                    return Tr.tr("Allow this device to use the following service?");
                default:
                    return "";
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: root.method === "AuthorizeService"
            text: Safety.visibleText(root.request?.uuid ?? "")
            textFormat: Text.PlainText
            wrapMode: Text.WrapAnywhere
            maximumLineCount: 3
            elide: Text.ElideRight
        }

        StyledText {
            Layout.fillWidth: true
            visible: root.displayOnly || root.method === "RequestConfirmation"
            text: Safety.visibleText(root.request?.code ?? "")
            textFormat: Text.PlainText
            font: Tokens.font.headline.small
            color: Colours.palette.m3primary
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WrapAnywhere
        }

        StyledText {
            Layout.fillWidth: true
            visible: root.method === "DisplayPasskey"
            horizontalAlignment: Text.AlignHCenter
            text: Tr.tr("%1 of 6 digits entered").arg(root.request?.entered ?? 0)
        }

        StyledTextField {
            id: input

            objectName: "pairingInput"
            Layout.fillWidth: true
            visible: root.service.needsInput
            enabled: visible && !!root.token
            onVisibleChanged: Qt.callLater(root.focusInput)
            echoMode: TextInput.Password
            inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | (root.passkey ? Qt.ImhDigitsOnly : Qt.ImhNone)
            placeholderText: root.passkey ? Tr.tr("Passkey") : Tr.tr("PIN")
            errorText: Tr.tr("Check the PIN or passkey and try again.")
            // Capture only an eligible physical press. Repeats and a release
            // delivered to a replacement prompt must never authorize it.
            property string keyToken: ""
            property int heldKey: 0
            onActiveFocusChanged: if (!activeFocus) keyToken = ""

            function handleKey(event: var, down: bool): void {
                const reject = event.key === Qt.Key_Escape;
                if (!root.service.needsInput || (!reject && event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter))
                    return;
                event.accepted = true;
                if (event.isAutoRepeat)
                    return;
                if (down) {
                    heldKey = event.key;
                    // Escape is always a way out of the exclusive grab.
                    keyToken = reject || (!root.guarded && root.inputValid) ? root.token : "";
                } else if (heldKey === event.key) {
                    const captured = keyToken;
                    keyToken = "";
                    root.decide(captured, !reject);
                }
            }

            Keys.onPressed: event => handleKey(event, true)
            Keys.onReleased: event => handleKey(event, false)
        }

        RowLayout {
            visible: !root.displayOnly
            Layout.alignment: Qt.AlignRight
            spacing: Tokens.spacing.small

            Decision {
                objectName: "pairingReject"
                accept: false
                type: TextButton.Tonal
                text: Tr.tr("Reject")
            }

            Decision {
                objectName: "pairingAccept"
                accept: true
                text: Tr.tr("Accept")
            }
        }
    }
}
