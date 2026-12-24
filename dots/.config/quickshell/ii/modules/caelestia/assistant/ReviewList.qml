pragma ComponentBehavior: Bound

import Caelestia.Config as CC // caelestia4: Tokens as CC.Tokens (unaliased, Caelestia's Config would shadow end-4's)
import qs.modules.caelestia.adapters // caelestia4: Colours (end-4 services below win shared names)
import qs.services
import qs.services.team
import qs.modules.common
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.caelestia.components // caelestia4: last, so StyledText is Caelestia's
import qs.modules.caelestia.components.controls as CCtl // caelestia4: Caelestia buttons (aliased: other control names clash with end-4 widgets)

// caelestia4: the review request list, the Assistant's second page (TeamController.page === "reviews"). It shows what
// services/team/TeamController.qml holds: the reviews that run, the requests that wait for an answer, what the
// reviewers posted, the reply of a review sent to a reviewer outside this PC, and the replies the user pasted in
// for a copied brief.
// It is a view and nothing more. Showing a request does not answer it: only a click on one of the request's own
// answer buttons does (TeamController.decide). Opening or closing this page starts no agent, touches no chat
// message and leaves the chat's draft, a staged hand-off and a dictated text where they are: the chat pages are a
// separate item that this page neither creates nor destroys (SidebarLeftContent.qml).
Item {
    id: root

    // Read again whenever the controller says something changed (its version counter): the snapshot is a copy
    readonly property var snap: TeamController.changes >= 0 ? TeamController.snapshot() : null
    readonly property var attempts: snap?.attempts ?? []
    readonly property var cards: snap?.cards ?? []
    readonly property var posts: snap?.room ?? []
    readonly property var imports: snap?.imports ?? []
    // The room's log (TeamController): the current chat's, and the newest one found in the file at startup
    readonly property string logId: snap?.log?.id ?? ""
    readonly property var history: snap?.history ?? null
    readonly property int deleteFailed: snap?.deleteFailed ?? 0
    onDeleteFailedChanged: if (root.deleteFailed > 0) root.notice = Translation.tr("The log may not have been deleted. It may still be on this PC. You can try again.")
    // Every log this page can delete, each with the name it had when its button was made: the current chat's,
    // then any whose delete did not confirm. A button deletes the log it was made for, whatever is current by then
    readonly property var deletable: {
        const ids = (snap?.undeleted ?? []).filter(id => id !== root.logId);
        return (root.logId !== "" ? [root.logId] : []).concat(ids);
    }
    // The days follow ai.review.keepDays (Nexus > Panels > Assistant), as TeamController clamps it for team-room.py
    readonly property string keptLine: TeamController.keepDays === 1
        ? Translation.tr("Reviewers' posts are kept on this PC in a private file. A log with no new post for 1 day is removed the next time the shell starts or a new log is made. Nothing is sent.")
        : Translation.tr("Reviewers' posts are kept on this PC in a private file. A log with no new post for %1 days is removed the next time the shell starts or a new log is made. Nothing is sent.").arg(TeamController.keepDays)

    function storedWord(w: string): string {
        if (w === "not-stored") return Translation.tr("not stored");
        if (w === "unconfirmed") return Translation.tr("storage unconfirmed");
        return "";
    }
    readonly property string cleanup: snap?.cleanup ?? "checking"
    readonly property string retry: Translation.tr("Stop unconfirmed. New reviews are blocked. Use the panic key to retry. This also stops other Assistant work.")
    // The brief a pasted reply would belong to: the one copied last, if it is still the selected one
    readonly property var planned: AssistantReview.planned
    readonly property bool canImport: planned !== null && (snap?.brief?.id ?? "") === planned.id
    property string notice: "" // the last refusal, in words
    // The brief the text in the import box was pasted for: set when the box gets its first text. Import names this
    // brief, not whichever one is selected by the time of the click (another view may have copied a new brief)
    property string boxBrief: ""

    function senderOf(attempt: string): string {
        for (const a of root.attempts)
            if (a.attempt === attempt) return a.sender;
        return "";
    }

    // A status word of attempts.js, in words
    function word(w: string): string {
        const words = ({
            "pending": Translation.tr("Working"), "unknown": Translation.tr("State unknown"),
            "finished": Translation.tr("Finished"), "failed": Translation.tr("Failed"),
            "stopped": Translation.tr("Stopped"), "interrupted": Translation.tr("Interrupted"),
            "stopping": Translation.tr("Stopping"), "unconfirmed": Translation.tr("Stop unconfirmed"),
            "waiting": Translation.tr("no reply yet"), "reply-missing": Translation.tr("reply missing"),
            "reply-partial": Translation.tr("reply cut short"), "reply-complete": Translation.tr("reply received"),
            "delivery-unknown": Translation.tr("not known whether the request arrived")
        });
        return words[w] ?? w;
    }

    // A stopped attempt has already lost its cards. Claim the worker has
    // stopped only after verification. Keep the reply and delivery facts.
    function statusLine(row: var): string {
        const words = row.words.slice();
        if (row.cleanup === "stopping" || row.cleanup === "unconfirmed") {
            if (words[0] === "stopped") words[0] = row.cleanup;
            else words.push(row.cleanup);
        }
        return row.sender + ": " + words.map(w => root.word(w)).join(", ");
    }

    function refusalText(why: string): string {
        if (why === "cleanup-unconfirmed") return root.retry;
        if (why === "cleanup-pending") return Translation.tr("Wait for review cleanup to finish.");
        if (why === "stale-brief" || why === "stale-card" || why === "policy-changed" || why === "expired"
                || why === "action-changed" || why === "attempt-ended" || why === "answered" || why === "unknown")
            return Translation.tr("This is no longer current, so nothing was done.");
        if (why === "too-long") return Translation.tr("That reply is too long to keep.");
        if (why === "too-many") return Translation.tr("No more replies can be kept for this chat.");
        if (why === "empty") return Translation.tr("There is no text to import.");
        return Translation.tr("That was refused, and nothing was done.");
    }

    // Managed reviews include the local and remote routes. Their
    // reply is shown here from memory, under the review's line; it is never a post of the room and is not stored
    readonly property var managedSenders: TeamController.pairRoutes().map(r => r.providerId).concat(["ollama"])
    readonly property var replies: root.attempts.filter(row => root.managedSenders.includes(row.sender))
    // Why such a review did not finish (the transport's fixed words), in a sentence. Never the provider's own text
    function errorText(why: string, delivery: string): string {
        // A change of the key, the chat or a setting ends the review here. Only before the request was written does
        // that mean nothing left this PC
        const revoked = delivery === "not-sent"
            ? Translation.tr("The saved key, the chat or a setting changed before the request was written. Nothing was sent.")
            : Translation.tr("The saved key, the chat or a setting changed while the review ran, so it was ended here.");
        const known = {
            "model-unavailable": Translation.tr("The approved local model is missing or has changed. No other model was used."),
            "unauthorized": Translation.tr("The provider refused the saved key."),
            "rate-limit": Translation.tr("The provider refused the request for now: too many requests, or the account has no quota left."),
            "client-error": Translation.tr("The provider refused the request."),
            "server-error": Translation.tr("The provider had an error."),
            "redirect": Translation.tr("The provider pointed to another address. It was not followed."),
            "dns": Translation.tr("The provider's address could not be found. Check the network."),
            "tls": Translation.tr("A secure connection to the provider could not be made."),
            "refused": Translation.tr("The provider did not accept the connection."),
            "timeout": Translation.tr("No complete reply came in time."),
            "disconnected": Translation.tr("The connection ended before the reply was complete."),
            "incomplete": Translation.tr("The reply ended before it was complete."),
            "too-long": Translation.tr("The reply was longer than is kept here, so it was cut."),
            "invalid-reply": Translation.tr("The reply was not plain text in the expected form, so it is not shown as a review."),
            "route-changed": revoked,
            "revoked": revoked,
            "launch-failed": Translation.tr("The review could not be started on this PC.")
        };
        return known[why] ?? Translation.tr("The review did not finish.");
    }
    // Split review: which check each reviewer was given, and whether it was done. A check counts as done only when
    // the review it was given to finished with a complete reply. Rows read back after a restart carry no check, so
    // nothing is claimed for them
    readonly property var coverage: root.replies.filter(row => (row.check ?? "") !== "")
    function checkName(check: string): string {
        return check === "errors" ? Translation.tr("errors: what is wrong, contradictory or unsupported")
            : check === "gaps" ? Translation.tr("gaps: what is missing, unstated or untested") : check;
    }
    function checked(row: var): bool {
        return row.ended === "finished" && row.reply === "complete" && row.passed === true;
    }
    function coverageLine(row: var): string {
        if (root.checked(row)) return Translation.tr("%1. Checked by %2: read its reply below.").arg(root.checkName(row.check)).arg(row.sender);
        const why = row.ended === "" ? Translation.tr("still running")
            : row.ended === "stopped" ? Translation.tr("stopped")
            : row.reply === "partial" ? Translation.tr("the reply was cut short")
            : row.delivery === "unknown" ? Translation.tr("not known whether the request arrived")
            : Translation.tr("no complete reply");
        return Translation.tr("%1. Unchecked (%2: %3).").arg(root.checkName(row.check)).arg(row.sender).arg(why);
    }

    readonly property var providerRefusals: ["unauthorized", "rate-limit", "client-error", "server-error", "redirect"]
    function askAgain(): void {
        root.notice = AssistantReview.again() ? "" : Translation.tr("That answer is no longer there to review again. Open Review on an answer in the chat.");
    }

    function stopReview(attempt: string): void {
        const result = TeamController.cancel(attempt);
        root.notice = result.ok ? "" : root.refusalText(result.why);
    }

    function answer(card: var, value: string): void {
        const result = TeamController.decide(card, value);
        root.notice = result.ok ? "" : root.refusalText(result.why);
    }

    function importReply(): void {
        const result = AssistantReview.importReply(root.boxBrief, importBox.text);
        root.notice = result.ok ? "" : root.refusalText(result.why);
        if (result.ok) importBox.text = "";
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: CC.Tokens.padding.large
        spacing: CC.Tokens.spacing.small

        RowLayout {
            Layout.fillWidth: true
            spacing: CC.Tokens.spacing.small

            StyledText {
                Layout.fillWidth: true
                font: CC.Tokens.font.title.small
                text: Translation.tr("Review requests")
            }
            CCtl.TextButton {
                objectName: "reviewListBack"
                type: CCtl.TextButton.Tonal
                text: Translation.tr("Back to chat")
                onClicked: TeamController.showChat()
            }
        }

        StyledText {
            objectName: "reviewCleanup"
            visible: root.cleanup === "unconfirmed" || root.cleanup === "checking"
                || (root.cleanup === "stopping" && !root.attempts.some(row => row.ended === ""))
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font: CC.Tokens.font.body.small
            color: root.cleanup === "unconfirmed" ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant
            text: root.cleanup === "unconfirmed" ? root.retry
                : root.cleanup === "stopping" ? root.word("stopping") : Translation.tr("Checking for unfinished reviews…")
        }

        StyledText {
            objectName: "reviewListNotice"
            visible: root.notice !== ""
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font: CC.Tokens.font.body.small
            color: Colours.palette.m3error
            text: root.notice
        }

        Flickable {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: width
            contentHeight: body.implicitHeight

            ColumnLayout {
                id: body
                width: parent.width
                spacing: CC.Tokens.spacing.small

                StyledText {
                    objectName: "reviewListEmpty"
                    visible: root.cleanup === "ready" && root.attempts.length === 0 && root.cards.length === 0 && root.imports.length === 0 && !root.canImport && root.history === null
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    color: Colours.palette.m3onSurfaceVariant
                    text: Translation.tr("No review is running and nothing waits for you. To ask for one, open Review on a finished answer in the chat.")
                }

                // Requests that wait for the user: who asks, exactly what for, and the answers that can be given
                Repeater {
                    model: root.cards

                    Rectangle {
                        id: cardBox
                        required property var modelData
                        objectName: "reviewCard"
                        Layout.fillWidth: true
                        implicitHeight: cardCol.implicitHeight + CC.Tokens.padding.medium * 2
                        radius: CC.Tokens.rounding.medium
                        color: Colours.palette.m3surfaceContainerHighest

                        ColumnLayout {
                            id: cardCol
                            anchors.fill: parent
                            anchors.margins: CC.Tokens.padding.medium
                            spacing: CC.Tokens.spacing.small

                            StyledText {
                                Layout.fillWidth: true
                                wrapMode: Text.Wrap
                                font: CC.Tokens.font.label.large
                                text: Translation.tr("%1 asks for your answer").arg(root.senderOf(cardBox.modelData.attempt))
                            }
                            StyledText {
                                objectName: "reviewCardAction"
                                Layout.fillWidth: true
                                wrapMode: Text.WrapAnywhere
                                textFormat: Text.PlainText
                                font.family: Appearance.font.family.monospace
                                font.pixelSize: Appearance.font.pixelSize.small
                                text: typeof cardBox.modelData.action === "string" ? cardBox.modelData.action : JSON.stringify(cardBox.modelData.action, null, 2)
                            }
                            RowLayout {
                                spacing: CC.Tokens.spacing.small

                                Repeater {
                                    model: cardBox.modelData.answers

                                    CCtl.TextButton {
                                        required property string modelData
                                        objectName: "reviewCardAnswer"
                                        type: CCtl.TextButton.Tonal
                                        // The reviewer's own words for its answers: the two we know are translated
                                        text: modelData === "allow" ? Translation.tr("Allow") : modelData === "deny" ? Translation.tr("Deny") : modelData
                                        onClicked: root.answer(cardBox.modelData, modelData)
                                    }
                                }
                            }
                        }
                    }
                }

                // The reviews themselves: one line of state each
                Repeater {
                    model: root.attempts

                    RowLayout {
                        id: reviewRow
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: CC.Tokens.spacing.small

                        StyledText {
                            objectName: "reviewAttempt"
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            text: root.statusLine(reviewRow.modelData)
                        }
                        CCtl.TextButton {
                            id: stopButton
                            objectName: "reviewStop"
                            visible: reviewRow.modelData.ended === ""
                            activeFocusOnTab: visible
                            border.width: activeFocus ? 2 : 0
                            border.color: Colours.palette.m3onSurface
                            Accessible.role: Accessible.Button
                            Accessible.name: Translation.tr("Stop %1").arg(reviewRow.modelData.sender)
                            Accessible.onPressAction: if (visible) stopButton.clicked()
                            type: CCtl.TextButton.Tonal
                            text: Translation.tr("Stop")
                            Keys.onReturnPressed: event => { if (!event.isAutoRepeat) stopButton.clicked(); }
                            Keys.onEnterPressed: event => { if (!event.isAutoRepeat) stopButton.clicked(); }
                            Keys.onSpacePressed: event => { if (!event.isAutoRepeat) stopButton.clicked(); }
                            onClicked: root.stopReview(reviewRow.modelData.attempt)
                        }
                    }
                }

                StyledText {
                    visible: root.replies.length === 2 && root.coverage.length === 0
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: Translation.tr("Compare the two replies below. Missing or partial replies leave questions open.")
                }
                // Split review: one line per check. It says who looked at what, never what the text is worth
                StyledText {
                    objectName: "reviewCoverageTitle"
                    visible: root.coverage.length > 0
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    font: CC.Tokens.font.label.medium
                    color: Colours.palette.m3onSurfaceVariant
                    text: Translation.tr("Split review: which checks were done")
                }
                Repeater {
                    model: root.coverage

                    StyledText {
                        required property var modelData
                        objectName: "reviewCoverage"
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        textFormat: Text.PlainText
                        color: root.checked(modelData) ? Colours.palette.m3onSurface : Colours.palette.m3error
                        text: root.coverageLine(modelData)
                    }
                }
                StyledText {
                    objectName: "reviewCoverageNote"
                    visible: root.coverage.length > 0
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    font: CC.Tokens.font.body.small
                    color: Colours.palette.m3onSurfaceVariant
                    text: Translation.tr("A done check means that reviewer replied in full, not that the text is right. An unchecked one was not done by anyone. The replies are shown whole below and may disagree: nothing here weighs or merges them.")
                }
                Repeater {
                    // Capture this pair's attempt ids. A delayed click cannot stop a later pair.
                    model: root.replies.length === 2 && root.replies.some(r => !r.ended)
                        ? [root.replies.map(r => r.attempt)] : []
                    CCtl.TextButton {
                        required property var modelData
                        objectName: "stopBoth"
                        text: Translation.tr("Stop both")
                        onClicked: {
                            const ids = modelData.slice();
                            for (const id of ids) TeamController.cancel(id);
                        }
                    }
                }
                // What a reviewer outside this PC replied: plain text under its sender, with what is not known
                Repeater {
                    model: root.replies

                    ColumnLayout {
                        id: managedReply
                        required property var modelData
                        readonly property bool ended: modelData.ended !== ""
                        Layout.fillWidth: true
                        spacing: CC.Tokens.spacing.extraSmall / 2

                        StyledText {
                            objectName: "reviewReplyLabel"
                            visible: managedReply.modelData.text !== ""
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            font: CC.Tokens.font.label.medium
                            color: Colours.palette.m3onSurfaceVariant
                            text: (!managedReply.ended ? Translation.tr("%1 is replying").arg(managedReply.modelData.sender)
                                : managedReply.modelData.reply === "complete" ? Translation.tr("%1 replied").arg(managedReply.modelData.sender)
                                : Translation.tr("%1 (cut short)").arg(managedReply.modelData.sender))
                                + " · " + Translation.tr("Not checked. It is one reviewer's text, not a fact.")
                        }
                        StyledText {
                            objectName: "reviewReply"
                            visible: managedReply.modelData.text !== ""
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            textFormat: Text.PlainText // never markup, a link or a button, whatever the text says
                            text: managedReply.modelData.text
                        }
                        StyledText {
                            objectName: "reviewReplyError"
                            visible: managedReply.ended && !!managedReply.modelData.error
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            font: CC.Tokens.font.body.small
                            color: Colours.palette.m3error
                            text: root.errorText(managedReply.modelData.error ?? "", managedReply.modelData.delivery)
                        }
                        StyledText {
                            objectName: "reviewReplyUnknown"
                            // Ended without a complete reply after the request may have left (Stop, a change of the
                            // key or a setting, the time limit, a lost connection, a reply cut here): what the
                            // provider did then cannot be seen from here. Not when the provider itself refused
                            visible: managedReply.ended && managedReply.modelData.reply !== "complete" && managedReply.modelData.delivery !== "not-sent"
                                && root.providerRefusals.indexOf(managedReply.modelData.error) < 0
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            font: CC.Tokens.font.body.small
                            color: Colours.palette.m3onSurfaceVariant
                            text: managedReply.modelData.sender === "ollama" ? Translation.tr("The connection closed. Ollama may still be processing the request on this PC.")
                                : Translation.tr("Stopping here does not tell the provider to stop. Whether it went on, and whether it charged for the request, is not known.")
                        }
                        CCtl.TextButton {
                            objectName: "reviewAskAgain"
                            visible: managedReply.ended && AssistantReview.sentAttempt === managedReply.modelData.attempt
                                && AssistantReview.sentFor !== null
                            type: CCtl.TextButton.Tonal
                            // Opens a new preview in the chat. It sends nothing
                            text: Translation.tr("Ask again…")
                            onClicked: root.askAgain()
                        }
                    }
                }

                // What the reviewers posted, in order, each under its sender
                Repeater {
                    model: root.posts

                    ColumnLayout {
                        id: post
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: CC.Tokens.spacing.extraSmall / 2

                        StyledText {
                            font: CC.Tokens.font.label.medium
                            color: Colours.palette.m3onSurfaceVariant
                            text: post.modelData.reply === "partial" ? Translation.tr("%1 (cut short)").arg(post.modelData.sender) : post.modelData.sender
                        }
                        StyledText {
                            objectName: "reviewPostStored"
                            visible: text !== ""
                            font: CC.Tokens.font.label.small
                            color: Colours.palette.m3onSurfaceVariant
                            text: root.storedWord(post.modelData.stored ?? "")
                        }
                        StyledText {
                            objectName: "reviewPost"
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            textFormat: Text.PlainText
                            text: post.modelData.text
                        }
                    }
                }

                // The log of this chat's posts: where it is kept, and the user's own delete
                StyledText {
                    objectName: "reviewLogLine"
                    visible: root.deletable.length > 0 || root.history !== null
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    font: CC.Tokens.font.label.small
                    color: Colours.palette.m3onSurfaceVariant
                    text: root.keptLine
                }
                Repeater {
                    model: root.deletable

                    CCtl.TextButton {
                        id: reviewLogDeleteButton
                        required property string modelData // the log this button is for
                        objectName: "reviewLogDelete"
                        activeFocusOnTab: true
                        border.width: activeFocus ? 2 : 0
                        border.color: Colours.palette.m3onSurface
                        Accessible.role: Accessible.Button
                        Accessible.name: text
                        Accessible.onPressAction: reviewLogDeleteButton.clicked()
                        type: CCtl.TextButton.Tonal
                        text: Translation.tr("Delete this log")
                        Keys.onReturnPressed: event => { if (!event.isAutoRepeat) reviewLogDeleteButton.clicked(); }
                        Keys.onEnterPressed: event => { if (!event.isAutoRepeat) reviewLogDeleteButton.clicked(); }
                        Keys.onSpacePressed: event => { if (!event.isAutoRepeat) reviewLogDeleteButton.clicked(); }
                        onClicked: {
                            root.notice = "";
                            if (!TeamController.deleteRoom(reviewLogDeleteButton.modelData).ok)
                                root.notice = Translation.tr("This is no longer current, so nothing was done.");
                        }
                    }
                }

                // Posts read back from the file after a restart. They are text from a file: shown as plain text,
                // labelled, and nothing here can be answered, sent or continued
                StyledText {
                    objectName: "reviewHistoryLabel"
                    visible: root.history !== null
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    font: CC.Tokens.font.label.medium
                    color: Colours.palette.m3onSurfaceVariant
                    text: Translation.tr("From the stored log of an earlier session. Not checked.")
                }
                Repeater {
                    model: root.history?.posts ?? []

                    ColumnLayout {
                        id: old
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: CC.Tokens.spacing.extraSmall / 2

                        StyledText {
                            font: CC.Tokens.font.label.medium
                            color: Colours.palette.m3onSurfaceVariant
                            textFormat: Text.PlainText
                            text: old.modelData.kind === "partial" ? Translation.tr("%1 (cut short)").arg(old.modelData.sender) : old.modelData.sender
                        }
                        StyledText {
                            objectName: "reviewHistoryPost"
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            textFormat: Text.PlainText
                            text: old.modelData.text
                        }
                    }
                }
                Repeater {
                    model: root.history !== null ? [root.history.room] : []

                    CCtl.TextButton {
                        id: reviewHistoryDeleteButton
                        required property string modelData // the log this button is for
                        objectName: "reviewHistoryDelete"
                        activeFocusOnTab: true
                        border.width: activeFocus ? 2 : 0
                        border.color: Colours.palette.m3onSurface
                        Accessible.role: Accessible.Button
                        Accessible.name: text
                        Accessible.onPressAction: reviewHistoryDeleteButton.clicked()
                        type: CCtl.TextButton.Tonal
                        text: Translation.tr("Delete the stored log")
                        Keys.onReturnPressed: event => { if (!event.isAutoRepeat) reviewHistoryDeleteButton.clicked(); }
                        Keys.onEnterPressed: event => { if (!event.isAutoRepeat) reviewHistoryDeleteButton.clicked(); }
                        Keys.onSpacePressed: event => { if (!event.isAutoRepeat) reviewHistoryDeleteButton.clicked(); }
                        onClicked: {
                            root.notice = "";
                            if (!TeamController.deleteRoom(reviewHistoryDeleteButton.modelData).ok)
                                root.notice = Translation.tr("This is no longer current, so nothing was done.");
                        }
                    }
                }

                // Replies the user pasted in: labelled as theirs, never as a review that took place
                Repeater {
                    model: root.imports

                    ColumnLayout {
                        id: pasted
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: CC.Tokens.spacing.extraSmall / 2

                        StyledText {
                            objectName: "reviewImportLabel"
                            font: CC.Tokens.font.label.medium
                            color: Colours.palette.m3onSurfaceVariant
                            text: Translation.tr("Pasted by you. Not checked.")
                        }
                        StyledText {
                            objectName: "reviewImport"
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            textFormat: Text.PlainText
                            text: pasted.modelData.text
                        }
                    }
                }

                // A shared room has its own native sessions. None of these
                // controls passes a chat, key, or provider to the command.
                ColumnLayout {
                    id: nativeView
                    readonly property var client: TeamController.nativeRoom
                    Layout.fillWidth: true
                    spacing: CC.Tokens.spacing.small

                    component Action: CCtl.TextButton {
                        activeFocusOnTab: true
                        border.width: activeFocus ? 2 : 0
                        border.color: Colours.palette.m3onSurface
                        Accessible.role: Accessible.Button
                        Accessible.name: text
                        Accessible.onPressAction: if (enabled) clicked()
                        type: CCtl.TextButton.Tonal
                        Keys.onReturnPressed: event => { if (!event.isAutoRepeat) clicked(); }
                        Keys.onEnterPressed: event => { if (!event.isAutoRepeat) clicked(); }
                        Keys.onSpacePressed: event => { if (!event.isAutoRepeat) clicked(); }
                    }

                    Action {
                        objectName: "nativeList"
                        visible: nativeView.client.phase === ""
                        text: Translation.tr("Browse shared rooms")
                        onClicked: nativeView.client.list()
                    }
                    StyledText {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        textFormat: Text.PlainText
                        visible: text !== ""
                        text: ({
                            busy: Translation.tr("Reading the local room…"),
                            sending: Translation.tr("Waiting for the local room reply. Use Stop above to interrupt it."),
                            saved: Translation.tr("The complete reply was saved in the room."),
                            empty: Translation.tr("No shared rooms yet."),
                            unavailable: Translation.tr("No preview available. Check the room and any waiting turns."),
                            uncertain: Translation.tr("Delivery unknown. Check the room before doing anything else."),
                            copied: Translation.tr("Copy requested. Check the pasted text before sending. Delivery stays unknown until you record a reply or skip it."),
                            rooms: Translation.tr("Choose a room. Opening it sends nothing."),
                            members: Translation.tr("Up to ten recent posts. Unverified text. Choose a member to preview unseen messages."),
                            preview: Translation.tr("For %1. Copy reserves this turn. Paste only into the intended session. Clipboard history may retain it.").arg(nativeView.client.ticket?.member ?? "")
                        })[nativeView.client.phase] ?? ""
                    }

                    Repeater {
                        model: nativeView.client.rooms
                        Action {
                            required property string modelData
                            objectName: "nativeOpen"
                            text: roomWrite.label(modelData)
                            onClicked: nativeView.client.open(modelData)
                        }
                    }
                    Repeater {
                        model: nativeView.client.phase === "members" ? nativeView.client.posts : []
                        StyledText {
                            required property var modelData
                            objectName: "nativePost"
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            textFormat: Text.PlainText
                            text: modelData.sender + "\n" + modelData.text
                        }
                    }
                    Repeater {
                        model: nativeView.client.phase === "members" ? nativeView.client.members : []
                        Action {
                            required property var modelData
                            objectName: "nativeMember"
                            enabled: modelData.state === "idle"
                            text: enabled ? Translation.tr("Preview for %1").arg(modelData.member)
                                : Translation.tr("%1 · Delivery unknown").arg(modelData.member)
                            onClicked: nativeView.client.preview(modelData.member, modelData.generation)
                        }
                    }
                    StyledText {
                        objectName: "nativePreview"
                        visible: nativeView.client.phase === "preview"
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        textFormat: Text.PlainText
                        text: nativeView.client.ticket?.text ?? ""
                    }
                    StyledText {
                        objectName: "nativeRoute"
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        textFormat: Text.PlainText
                        visible: nativeView.client.localMember
                        text: Translation.tr("Local Ollama on this PC: %1, model %2. No account or cloud charge.")
                            .arg(TeamController.httpProfile().endpoint).arg(TeamController.httpProfile().model)
                            + "\n" + (nativeView.client.fits
                                ? Translation.tr("Send stores the complete reply in this room. Nothing is copied.")
                                : Translation.tr("This room turn exceeds 6,000 UTF-8 bytes. Use manual copy or start a room with fewer messages."))
                    }
                    Repeater {
                        model: nativeView.client.fits ? [nativeView.client.ticket.id] : []
                        Action {
                            required property string modelData
                            objectName: "nativeSend"
                            enabled: !TeamController.round && TeamController.cleanup === "ready"
                            text: Translation.tr("Send this turn to local Ollama")
                            onClicked: TeamController.sendRoom(modelData)
                        }
                    }
                    Repeater {
                        model: nativeView.client.ticket ? [nativeView.client.ticket.id] : []
                        Action {
                            required property string modelData
                            objectName: "nativeCopy"
                            text: Translation.tr("Reserve and copy this turn")
                            onClicked: nativeView.client.release(modelData)
                        }
                    }
                    Action {
                        objectName: "nativeClose"
                        visible: !["", "busy", "sending"].includes(nativeView.client.phase)
                        text: Translation.tr("Close shared room")
                        onClicked: nativeView.client.reset()
                    }
                }

                // Writing to a shared room: make a room, name its members, save a post for one picked member, close
                // an open turn by hand, delete the room. All of it stays in the room's log on this PC
                // (NativeRoom.qml, lower half): no control here previews, reserves, copies or sends a turn.
                ColumnLayout {
                    id: roomWrite
                    readonly property var client: TeamController.nativeRoom
                    readonly property bool open: client.phase === "members"
                    readonly property bool idle: !TeamController.round
                    readonly property var waiting: open ? client.members.filter(m => m.state === "unknown") : []
                    Layout.fillWidth: true
                    spacing: CC.Tokens.spacing.small

                    function label(room) {
                        const facts = client.info[room];
                        if (!facts) return Translation.tr("Room %1 (damaged: it can only be deleted)").arg(room.slice(0, 8));
                        return Translation.tr("Room %1 · made %2 · %3 posts").arg(room.slice(0, 8))
                            .arg(Qt.formatDateTime(new Date(facts.created * 1000), "yyyy-MM-dd hh:mm")).arg(facts.posts);
                    }
                    function problemText(why) {
                        return ({
                            "too-long": Translation.tr("This text is longer than a room post can be (%1 characters). Shorten it.").arg(client.maxText),
                            "bad-text": Translation.tr("This text has a character a room post cannot hold. Remove it and try again.")
                        })[why] ?? "";
                    }

                    component Field: TextArea {
                        Layout.fillWidth: true
                        textFormat: TextEdit.PlainText
                        wrapMode: TextEdit.Wrap
                        font.family: CC.Tokens.font.body.small.family // caelestia4: a size of its own drops the panel's font
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Colours.palette.m3onSurface
                        background: Rectangle {
                            radius: CC.Tokens.rounding.extraSmall
                            color: Colours.tPalette.m3surfaceContainerHigh
                        }
                    }
                    component Note: StyledText {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        textFormat: Text.PlainText
                        font: CC.Tokens.font.body.small
                        color: Colours.palette.m3onSurfaceVariant
                    }

                    Note {
                        objectName: "roomNotice"
                        visible: text !== "" && roomWrite.client.phase !== "busy"
                        color: Colours.palette.m3onSurface
                        text: ({
                            "created": Translation.tr("The room was made. Add its members next."),
                            "create-unknown": Translation.tr("Not known whether the room was made. Browse the rooms again to see."),
                            "joined": Translation.tr("The member was added. It sees only posts saved for it from now on."),
                            "join-unknown": Translation.tr("Not known whether the member was added. The room was read again: look at its members."),
                            "posted": Translation.tr("The post was saved in the room. Nothing was sent: preview the member's turn when you want to hand it over."),
                            "post-unknown": Translation.tr("Not known whether the post was saved. Your text is still here. Look at the room's posts before you save it again."),
                            "deleted": Translation.tr("The room and its posts were deleted."),
                            "gone": Translation.tr("That room was already gone. Nothing was deleted."),
                            "delete-unknown": Translation.tr("Not known whether the room was deleted. Browse the rooms again to see."),
                            "reply-saved": Translation.tr("The reply was saved in the room and the turn is closed."),
                            "skipped": Translation.tr("The turn was skipped and is closed."),
                            "settle-unknown": Translation.tr("Not known whether the turn was closed. The room was read again: look at the member."),
                            "interrupted": Translation.tr("The last room action was still running when this view closed. It may have been done. Look at the room before you repeat it."),
                            "refused": Translation.tr("The room refused that. It was read again: something in it changed. Nothing was repeated.")
                        })[roomWrite.client.notice] ?? ""
                    }
                    Action {
                        objectName: "roomCreate"
                        visible: ["rooms", "empty"].includes(roomWrite.client.phase)
                        enabled: roomWrite.idle
                        text: Translation.tr("New room")
                        onClicked: roomWrite.client.create()
                    }

                    // A post for one member
                    Note {
                        objectName: "roomWriteFacts"
                        visible: roomWrite.open
                        text: roomWrite.client.members.length
                            ? Translation.tr("Write a post and choose the one member it is for. Saving keeps it in this room on this PC. It is not sent to anyone, and no other member sees it.")
                            : Translation.tr("This room has no members yet. Add one below before you write.")
                    }
                    Field {
                        id: roomDraft
                        objectName: "roomDraft"
                        visible: roomWrite.open && roomWrite.client.members.length > 0
                        placeholderText: Translation.tr("Write the post here")
                        Component.onCompleted: text = roomWrite.client.draft
                        onTextChanged: roomWrite.client.setDraft(text)
                        Connections {
                            target: roomWrite.client
                            function onDraftChanged() { if (roomDraft.text !== roomWrite.client.draft) roomDraft.text = roomWrite.client.draft; }
                        }
                    }
                    Note {
                        objectName: "roomDraftProblem"
                        visible: roomDraft.visible && text !== ""
                        color: Colours.palette.m3error
                        text: roomWrite.problemText(roomWrite.client.textProblem(roomWrite.client.draft))
                    }
                    Repeater {
                        model: roomDraft.visible ? roomWrite.client.members : []
                        Action {
                            required property var modelData
                            readonly property bool chosen: roomWrite.client.picked === modelData.member
                            objectName: "roomPick"
                            type: chosen ? CCtl.TextButton.Filled : CCtl.TextButton.Tonal
                            Accessible.checkable: true
                            Accessible.checked: chosen
                            text: (chosen ? Translation.tr("For %1 (chosen)") : Translation.tr("For %1")).arg(modelData.member)
                                + (modelData.state === "unknown" ? " · " + Translation.tr("has an open turn: the post will wait") : "")
                            onClicked: roomWrite.client.pick(chosen ? "" : modelData.member)
                        }
                    }
                    Repeater {
                        // One button per state of the draft and the pick: a kept one belongs to a state that is gone
                        model: roomDraft.visible ? [roomWrite.client.compose] : []
                        Action {
                            required property int modelData
                            objectName: "roomPost"
                            enabled: roomWrite.client.picked !== "" && roomWrite.client.textProblem(roomWrite.client.draft) === ""
                            text: roomWrite.client.picked !== "" ? Translation.tr("Save the post for %1").arg(roomWrite.client.picked)
                                : Translation.tr("Choose who the post is for")
                            onClicked: roomWrite.client.post(modelData)
                        }
                    }

                    // A turn that was handed over and never closed
                    Repeater {
                        model: roomWrite.client.settling ? [] : roomWrite.waiting
                        Action {
                            required property var modelData
                            objectName: "roomSettle"
                            enabled: roomWrite.idle
                            text: Translation.tr("Close %1's open turn…").arg(modelData.member)
                            onClicked: roomWrite.client.settle(modelData.member, modelData.attempt)
                        }
                    }
                    Note {
                        objectName: "roomSettleFacts"
                        visible: roomWrite.open && !!roomWrite.client.settling
                        text: Translation.tr("%1 was handed a turn and the room has no reply for it. If you have its reply, paste it and save it: it is stored as %1's post and shown to nobody else. If it never got the turn or gave no reply, skip the turn: the posts in it then count as seen by %1 and are not offered to it again. Neither sends anything.").arg(roomWrite.client.settling?.member ?? "")
                    }
                    Field {
                        id: roomReply
                        objectName: "roomReply"
                        visible: roomWrite.open && !!roomWrite.client.settling
                        placeholderText: Translation.tr("Paste the member's reply here")
                        Component.onCompleted: text = roomWrite.client.replyDraft
                        onTextChanged: if (roomWrite.client.replyDraft !== text) roomWrite.client.replyDraft = text
                        Connections {
                            target: roomWrite.client
                            function onReplyDraftChanged() { if (roomReply.text !== roomWrite.client.replyDraft) roomReply.text = roomWrite.client.replyDraft; }
                        }
                    }
                    Note {
                        visible: roomReply.visible && text !== ""
                        color: Colours.palette.m3error
                        text: roomWrite.problemText(roomWrite.client.textProblem(roomWrite.client.replyDraft))
                    }
                    Repeater {
                        model: roomWrite.open && roomWrite.client.settling ? [roomWrite.client.settling.attempt] : []
                        ColumnLayout {
                            id: settleRow
                            required property string modelData
                            Layout.fillWidth: true
                            spacing: CC.Tokens.spacing.small
                            Action {
                                objectName: "roomReplySave"
                                enabled: roomWrite.idle && roomWrite.client.textProblem(roomWrite.client.replyDraft) === ""
                                text: Translation.tr("Save as %1's reply").arg(roomWrite.client.settling?.member ?? "")
                                onClicked: roomWrite.client.resolve(settleRow.modelData, "reply")
                            }
                            Action {
                                objectName: "roomSkipAsk"
                                visible: !roomWrite.client.settling?.skip
                                enabled: roomWrite.idle
                                text: Translation.tr("Skip this turn…")
                                onClicked: roomWrite.client.armSkip(settleRow.modelData)
                            }
                            Action {
                                objectName: "roomSkip"
                                visible: !!roomWrite.client.settling?.skip
                                enabled: roomWrite.idle
                                text: Translation.tr("Skip: %1 is not offered these posts again").arg(roomWrite.client.settling?.member ?? "")
                                onClicked: roomWrite.client.resolve(settleRow.modelData, "skip")
                            }
                            Action {
                                objectName: "roomSettleClose"
                                text: Translation.tr("Leave the turn open")
                                onClicked: roomWrite.client.settling = null
                            }
                        }
                    }

                    // A new member
                    Note {
                        visible: roomWrite.open
                        text: Translation.tr("A member is a name for one session that takes turns in this room, such as claude or codex. Lower-case letters, digits, - and _; it starts with a letter.")
                            + (TeamController.localQualified ? " " + Translation.tr("The name ollama is the local model on this PC.") : "")
                    }
                    Field {
                        id: roomAlias
                        objectName: "roomAlias"
                        visible: roomWrite.open
                        placeholderText: Translation.tr("Name of the new member")
                        Keys.onReturnPressed: event => event.accepted = true
                        Keys.onEnterPressed: event => event.accepted = true
                    }
                    Action {
                        objectName: "roomJoin"
                        visible: roomWrite.open
                        enabled: roomWrite.idle && roomWrite.client.aliasOk(roomAlias.text) && !roomWrite.client.members.some(m => m.member === roomAlias.text)
                        text: Translation.tr("Add this member")
                        onClicked: if (roomWrite.client.join(roomAlias.text)) roomAlias.text = ""
                    }

                    // Deleting the room: two clicks
                    Action {
                        objectName: "roomDeleteAsk"
                        visible: roomWrite.open && roomWrite.client.armed === ""
                        enabled: roomWrite.idle
                        text: Translation.tr("Delete this room…")
                        onClicked: roomWrite.client.armDelete()
                    }
                    Repeater {
                        model: roomWrite.open && roomWrite.client.armed !== "" ? [roomWrite.client.armed] : []
                        ColumnLayout {
                            id: deleteRow
                            required property string modelData
                            Layout.fillWidth: true
                            spacing: CC.Tokens.spacing.small
                            Action {
                                objectName: "roomDelete"
                                enabled: roomWrite.idle
                                text: Translation.tr("Delete this room and all its posts")
                                onClicked: roomWrite.client.deleteRoom(deleteRow.modelData)
                            }
                            Action {
                                objectName: "roomDeleteCancel"
                                text: Translation.tr("Keep the room")
                                onClicked: roomWrite.client.armed = ""
                            }
                        }
                    }
                }

                // A reply for the brief copied last. Import is a click of its own; it sends nothing
                ColumnLayout {
                    visible: root.canImport
                    Layout.fillWidth: true
                    spacing: CC.Tokens.spacing.small

                    StyledText {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        font: CC.Tokens.font.body.small
                        color: Colours.palette.m3onSurfaceVariant
                        text: Translation.tr("You copied a review brief. If you took it to another tool, you can paste its reply here to keep it beside the chat. It is kept on this PC until the chat changes, and nothing is sent.")
                    }
                    TextArea {
                        id: importBox
                        objectName: "reviewImportBox"
                        Layout.fillWidth: true
                        textFormat: TextEdit.PlainText
                        wrapMode: TextEdit.Wrap
                        font.family: CC.Tokens.font.body.small.family // caelestia4: a size of its own drops the panel's font
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Colours.palette.m3onSurface
                        placeholderText: Translation.tr("Paste the reply here")
                        onTextChanged: if (text === "") root.boxBrief = ""; else if (root.boxBrief === "") root.boxBrief = root.planned?.id ?? ""
                        background: Rectangle {
                            radius: CC.Tokens.rounding.extraSmall
                            color: Colours.tPalette.m3surfaceContainerHigh
                        }
                    }
                    CCtl.TextButton {
                        objectName: "reviewImportButton"
                        type: CCtl.TextButton.Tonal
                        disabled: importBox.text.trim() === ""
                        text: Translation.tr("Import a reply")
                        onClicked: root.importReply()
                    }
                }
            }
        }
    }
}
