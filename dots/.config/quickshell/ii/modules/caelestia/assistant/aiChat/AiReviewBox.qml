pragma ComponentBehavior: Bound

import Caelestia.Config as CC // caelestia4: Tokens as CC.Tokens (unaliased, Caelestia's Config would shadow end-4's)
import qs.modules.caelestia.adapters // caelestia4: Colours (end-4 services below win shared names)
import qs.services
import qs.services.team
import qs.modules.common
import qs.modules.common.functions
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.caelestia.components // caelestia4: last, so StyledText is Caelestia's
import qs.modules.caelestia.components.controls as CCtl // caelestia4: Caelestia buttons (aliased: other control names clash with end-4 widgets)
import "../../../../services/ai/safety.js" as Safety

// caelestia4: the Review preview under a finished answer (services/AssistantReview.qml holds its state). It shows
// where the brief goes (the clipboard), which of the two reviews it is, what of the chat it shares, and the brief
// itself, word for word, as plain text that cannot be edited. Copy review brief is a click of its own, after the
// preview, and it sends nothing. Under it, "Send to a reviewer" opens a second section that says where the brief
// would go (provider, model, account, that it leaves this PC, that the cost is not known here) before a Send button
// of its own: two deliberate clicks, neither of them the default action of the box, and no key press sends. The
// box never says a review took place or that the brief arrived, only that a review was started; the rest is in
// the request list
Rectangle {
    id: root

    readonly property var preview: AssistantReview.preview
    readonly property string action: preview?.action ?? ""
    readonly property bool checking: action === "check-answer"
    readonly property string briefText: preview?.text ?? ""

    // Why there is no brief (Plan.brief's reasons), in words
    function refusalText(why: string): string {
        if (why === "too-long")
            return Translation.tr("This brief is too long to copy whole, so it is not offered. Select a shorter part of the answer.");
        if (why === "no-question" || why === "no-answer")
            return Translation.tr("There is no text to put in a brief.");
        return Translation.tr("This text cannot be copied as it is, so no brief is offered.");
    }

    // The managed preview (AssistantReview.openSend), or null while the Send section is closed
    readonly property var managed: AssistantReview.managed
    readonly property bool sendable: managed !== null && managed.ok && managed.text === briefText && briefText !== ""
    readonly property string routeHost: (managed?.route?.endpoint ?? "").replace(/^https:\/\/([^\/]+)\/.*$/, "$1")

    // Why the brief cannot be sent (TeamController's refusals), in words
    function sendRefusalText(why: string): string {
        if (why === "not-enabled")
            return Translation.tr("Sending to a reviewer is not enabled in this version yet. Nothing is sent. You can copy the brief instead.");
        if (why === "local-only")
            return Translation.tr("The assistant is set to local only, so a reviewer outside this PC cannot be used.");
        if (why === "too-long")
            return Translation.tr("This local reviewer accepts up to 6,000 UTF-8 bytes. Shorten the brief and preview it again.");
        if (why === "setup-needed")
            return Translation.tr("No usable key for this reviewer is saved in this shell, so the brief cannot be sent.");
        if (why === "busy")
            return Translation.tr("A review is running. Wait for it, or stop it in the review requests.");
        if (why === "cleanup-pending")
            return Translation.tr("Wait for review cleanup to finish.");
        if (why === "cleanup-unconfirmed")
            return Translation.tr("An earlier review was not confirmed stopped, so new reviews are blocked.");
        if (why === "route-changed")
            return Translation.tr("The saved key changed after this preview, so nothing was sent. Open Send again.");
        if (why === "stale-brief")
            return Translation.tr("This preview is no longer current, so nothing was sent. Open Send again.");
        return Translation.tr("This cannot be sent, and nothing was sent.");
    }

    implicitHeight: column.implicitHeight + CC.Tokens.padding.large * 2
    radius: CC.Tokens.rounding.large
    color: Colours.palette.m3surfaceContainerHighest
    border.width: 2
    border.color: Colours.palette.m3tertiary

    // Esc closes the preview, from the box itself or from the text areas in it: the box takes the keyboard when it
    // opens (the user has just clicked Review), so Esc works before anything in it is clicked
    Keys.onEscapePressed: AssistantReview.close("")
    Component.onCompleted: forceActiveFocus()

    ColumnLayout {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: CC.Tokens.padding.large
        spacing: CC.Tokens.spacing.small

        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font: CC.Tokens.font.title.small
            color: Colours.palette.m3tertiary
            text: Translation.tr("Review: preview")
        }

        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font: CC.Tokens.font.body.small
            color: Colours.palette.m3onSurfaceVariant
            text: Translation.tr("Goes to: the clipboard. Nothing is sent, and no agent is started. You paste it where you choose.")
        }

        // The two reviews, kept apart: the one chosen is filled
        ColumnLayout {
            Layout.fillWidth: true
            spacing: CC.Tokens.spacing.extraSmall / 2

            CCtl.TextButton {
                objectName: "reviewSecondOpinion"
                Layout.fillWidth: true
                bottomLeftRadius: CC.Tokens.rounding.extraSmall
                bottomRightRadius: CC.Tokens.rounding.extraSmall
                type: root.checking ? CCtl.TextButton.Tonal : CCtl.TextButton.Filled
                text: Translation.tr("Second opinion")
                onClicked: {
                    answerArea.deselect(); // the part chosen belongs to the other review
                    AssistantReview.setAction("second-opinion");
                }
            }
            CCtl.TextButton {
                objectName: "reviewCheckAnswer"
                Layout.fillWidth: true
                topLeftRadius: CC.Tokens.rounding.extraSmall
                topRightRadius: CC.Tokens.rounding.extraSmall
                type: root.checking ? CCtl.TextButton.Filled : CCtl.TextButton.Tonal
                text: Translation.tr("Check this answer")
                onClicked: {
                    answerArea.deselect(); // a new preview starts with the whole answer
                    AssistantReview.setAction("check-answer");
                }
            }
        }

        StyledText {
            objectName: "reviewShares"
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font: CC.Tokens.font.body.small
            color: Colours.palette.m3onSurface
            text: !root.checking ? Translation.tr("Second opinion shares your question only. The answer is left out, so the reviewer answers on its own.")
                : root.preview?.range ? Translation.tr("Check this answer shares your question and the selected part of the answer (%1 characters).").arg(root.preview.range.end - root.preview.range.start)
                : Translation.tr("Check this answer shares your question and the whole answer.")
        }

        StyledText {
            visible: root.checking
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font: CC.Tokens.font.body.small
            color: Colours.palette.m3onSurfaceVariant
            text: Translation.tr("To share only a part, select it here:")
        }

        TextArea { // The answer as plain text: a selection here is the part that is shared
            id: answerArea
            objectName: "reviewAnswer"
            visible: root.checking
            Layout.fillWidth: true
            readOnly: true
            selectByMouse: true
            persistentSelection: true
            textFormat: TextEdit.PlainText
            wrapMode: TextEdit.Wrap
            renderType: Text.NativeRendering
            font.family: Appearance.font.family.monospace
            font.pixelSize: Appearance.font.pixelSize.small
            color: Colours.palette.m3onSurface
            selectedTextColor: Colours.palette.m3onSecondaryContainer
            selectionColor: Colours.palette.m3secondaryContainer
            background: Rectangle {
                radius: CC.Tokens.rounding.extraSmall
                color: Colours.tPalette.m3surfaceContainerHigh
            }
            text: root.preview?.answer?.content ?? ""
            // The offsets are in this plain text, which is the answer's own text
            onSelectedTextChanged: if (root.checking) AssistantReview.setRange(selectionStart, selectionEnd)
        }

        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font: CC.Tokens.font.body.small
            color: Colours.palette.m3onSurfaceVariant
            text: Translation.tr("The brief, exactly as it will be copied:")
        }

        TextArea { // The brief, as it leaves
            objectName: "reviewBrief"
            visible: root.briefText !== ""
            Layout.fillWidth: true
            readOnly: true
            selectByMouse: true
            textFormat: TextEdit.PlainText
            wrapMode: TextEdit.WrapAnywhere
            renderType: Text.NativeRendering
            font.family: Appearance.font.family.monospace
            font.pixelSize: Appearance.font.pixelSize.small
            color: Colours.palette.m3onSurface
            selectedTextColor: Colours.palette.m3onSecondaryContainer
            selectionColor: Colours.palette.m3secondaryContainer
            background: Rectangle {
                radius: CC.Tokens.rounding.extraSmall
                color: Colours.tPalette.m3surfaceContainerHigh
            }
            // The brief itself, character for character: what is read here is what Copy hands over. Characters that
            // do not show are counted in the line below, never replaced here
            text: root.briefText
        }

        StyledText {
            objectName: "reviewHidden"
            readonly property int hidden: Safety.hiddenCount(root.briefText)
            visible: root.briefText !== "" && hidden > 0
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font: CC.Tokens.font.body.small
            color: Colours.palette.m3onSurfaceVariant
            text: Translation.tr("This brief holds %1 characters that do not show (control or zero-width characters). They are copied as they are.").arg(hidden)
        }

        StyledText {
            objectName: "reviewRefusal"
            visible: root.briefText === "" && (root.preview?.why ?? "") !== ""
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font: CC.Tokens.font.body.small
            color: Colours.palette.m3error
            text: root.refusalText(root.preview?.why ?? "")
        }

        StyledText {
            visible: root.briefText !== ""
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font: CC.Tokens.font.body.small
            color: Colours.palette.m3outline
            text: Translation.tr("%1 lines, %2 characters").arg(Safety.lineCount(root.briefText)).arg(Safety.charCount(root.briefText))
        }

        StyledText {
            objectName: "reviewSent"
            visible: AssistantReview.sent
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font: CC.Tokens.font.body.small
            color: Colours.palette.m3tertiary
            text: Translation.tr("A review was started with this brief. Whether it arrived, and the reply, are shown in the review requests, not in this chat.")
        }
        CCtl.TextButton {
            objectName: "reviewSentOpen"
            visible: AssistantReview.sent
            Layout.fillWidth: true
            type: CCtl.TextButton.Tonal
            text: Translation.tr("Open review requests")
            onClicked: TeamController.showReviews()
        }

        // Sending: what the user reads before the Send button, and the button
        ColumnLayout {
            objectName: "reviewSendSection"
            visible: root.managed !== null
            Layout.fillWidth: true
            spacing: CC.Tokens.spacing.extraSmall

            StyledText {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                font: CC.Tokens.font.title.small
                color: Colours.palette.m3tertiary
                text: Translation.tr("Send to a reviewer")
            }
            StyledText {
                objectName: "reviewSendFacts"
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                font: CC.Tokens.font.body.small
                color: Colours.palette.m3onSurface
                text: (root.managed?.route?.locality === "local"
                    ? Translation.tr("Local Ollama on this PC: %1, model %2. No account or cloud charge.").arg(root.managed.route.endpoint).arg(root.managed.route.model)
                    : Translation.tr("Goes to: %1, model %2. It leaves this PC.").arg(root.routeHost).arg(root.managed?.route?.model ?? "")
                    + "\n" + Translation.tr("Account: the key saved in this shell for %1. The key is not shown.").arg(root.managed?.route?.account ?? "")
                    + "\n" + Translation.tr("Cost: not known here. That account is billed at the provider's own rate."))
                    + "\n" + Translation.tr("Shares: the brief above, exactly as shown, and nothing else of this chat.")
                    + "\n" + Translation.tr("The reply is shown in the review requests, not in this chat. It is not kept after the chat is cleared.")
            }
            StyledText {
                objectName: "reviewSendRefusal"
                visible: root.managed !== null && !root.sendable
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                font: CC.Tokens.font.body.small
                color: Colours.palette.m3error
                text: root.managed === null ? "" : root.sendRefusalText(root.managed.ok ? "stale-brief" : root.managed.why)
            }
            // One Send button per managed preview, made for its id and gone with it: a click can only ever send
            // the preview this very button was shown with (AssistantReview.send checks the id again)
            Repeater {
                model: root.sendable ? [root.managed.id] : []

                CCtl.TextButton {
                    required property string modelData
                    objectName: "reviewSend"
                    Layout.fillWidth: true
                    bottomLeftRadius: CC.Tokens.rounding.extraSmall
                    bottomRightRadius: CC.Tokens.rounding.extraSmall
                    text: Translation.tr("Send this brief")
                    onClicked: AssistantReview.send(modelData)
                }
            }
            CCtl.TextButton {
                objectName: "reviewSendCancel"
                Layout.fillWidth: true
                type: CCtl.TextButton.Tonal
                text: Translation.tr("Do not send")
                onClicked: AssistantReview.closeSend()
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: CC.Tokens.spacing.extraSmall / 2

            CCtl.TextButton {
                objectName: "reviewCopy"
                Layout.fillWidth: true
                bottomLeftRadius: CC.Tokens.rounding.extraSmall
                bottomRightRadius: CC.Tokens.rounding.extraSmall
                disabled: root.briefText === ""
                enabled: root.briefText !== ""
                // "Copied" only after the text was handed to the clipboard, and only until the preview changes
                text: AssistantReview.copied ? Translation.tr("Copied") : Translation.tr("Copy review brief")
                onClicked: AssistantReview.copy()
            }
            CCtl.TextButton {
                objectName: "reviewSendOpen"
                visible: root.briefText !== "" && root.managed === null
                Layout.fillWidth: true
                type: CCtl.TextButton.Tonal
                // Opens the section below. Nothing is sent by this click
                text: Translation.tr("Send to a reviewer…")
                onClicked: AssistantReview.openSend()
            }
            CCtl.TextButton {
                objectName: "reviewClose"
                Layout.fillWidth: true
                topLeftRadius: CC.Tokens.rounding.extraSmall
                topRightRadius: CC.Tokens.rounding.extraSmall
                type: CCtl.TextButton.Tonal
                text: Translation.tr("Close")
                onClicked: AssistantReview.close("")
            }
        }
    }
}
