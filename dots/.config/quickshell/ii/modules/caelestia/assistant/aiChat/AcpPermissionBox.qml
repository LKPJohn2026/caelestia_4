pragma ComponentBehavior: Bound

import Caelestia.Config as CC // caelestia4: Tokens as CC.Tokens (unaliased, Caelestia's Config would shadow end-4's)
import qs.modules.caelestia.adapters // caelestia4: Colours (end-4 services below win shared names)
import qs.services
import qs.services.acp
import qs.modules.common
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.caelestia.components // caelestia4: last, so StyledText is Caelestia's (plain text)
import qs.modules.caelestia.components.controls as CCtl // caelestia4: Caelestia buttons (aliased: other control names clash with end-4 widgets)
import "../../../../services/ai/safety.js" as Safety

// caelestia4: a coding agent's permission request (ACP session/request_permission), waiting for the user's click.
// Everything here comes from the request itself (AcpClient.pendingPermission: its toolCall and its options), never from
// the reply's Markdown, so the agent can't hide part of it or show buttons of its own: plain text, control and
// invisible characters shown. One button per option the agent offers, in its order, each sending that option and
// nothing else. No button is focused, nothing is answered by a timer. "Always" options are marked: the agent keeps
// that rule itself, and they are disabled once the session has read content from outside. An option that would switch
// to a mode that does not ask is disabled always. A click answers the request on show (its key and at) and none that
// took its place, and a click within 500 ms of the request on show changing is ignored (a double click, a swap).
// A computer-use request (acp.js handsKind: a listed server's tool, an input command, or a tool whose name suggests
// one) says so first, with its server; for the first two only "once" and "no" can be clicked, and none of its allow
// options while the screen is locked or the chat holds content from outside (refusedWhy: AcpClient answers "no").
Rectangle {
    id: root

    property var messageData
    readonly property var view: AcpClient.pendingPermission(root.messageData)
    readonly property bool isCommand: (view?.command ?? "") !== ""
    readonly property var risk: isCommand ? Safety.commandTier(view.command) : ({ "tier": "write", "reasons": [] })
    readonly property bool hasAlways: (view?.options ?? []).some(o => o.kind === "allow_always")
    // caelestia4: "listed", "input-command", "possible" or "" (acp.js permissionView's hands)
    readonly property string handsKind: typeof view?.hands === "string" ? view.hands : ""
    readonly property string viewSig: root.view ? root.view.key + "#" + root.view.at : ""
    property real shownAt: Date.now()

    onViewSigChanged: root.shownAt = Date.now()

    function answer(optionId: string) {
        if (!root.view || Date.now() - root.shownAt < 500)
            return;
        AcpClient.answerPermission(root.messageData, optionId, root.view.key, root.view.at);
    }

    // Same badge as the built-in assistant's approval box (AiApprovalBox): anything not one of the three lower tiers
    // shows as the highest. The reasons are Safety.tierReasons, translated there
    function tierName(tier: string): string {
        if (tier === "read")
            return Translation.tr("Read-only");
        if (tier === "write")
            return Translation.tr("Can change files");
        if (tier === "system")
            return Translation.tr("Changes the system");
        return Translation.tr("Dangerous");
    }

    function tierColour(tier: string, on: bool): color {
        if (tier === "read")
            return on ? Colours.palette.m3onTertiaryContainer : Colours.palette.m3tertiaryContainer;
        if (tier === "write")
            return on ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3secondaryContainer;
        if (tier === "system")
            return on ? Colours.palette.m3onErrorContainer : Colours.palette.m3errorContainer;
        return on ? Colours.palette.m3onError : Colours.palette.m3error;
    }

    // A small tag by the option's kind; an unknown kind gets none (its name alone)
    function optionTag(kind: string): string {
        if (kind === "allow_once")
            return Translation.tr("once");
        if (kind === "allow_always")
            return Translation.tr("always");
        if (kind === "reject_once")
            return Translation.tr("no");
        if (kind === "reject_always")
            return Translation.tr("never");
        return "";
    }

    function optionLabel(option: var): string {
        const name = Safety.visibleText(option?.name ?? "");
        const tag = root.optionTag(option?.kind ?? "");
        return tag === "" ? name : name + "  ·  " + tag;
    }

    // caelestia4: a safety card: a 2 px ring, in the error colour for computer use, a risky command or a session that
    // has read content from outside
    readonly property bool alarming: root.handsKind !== "" || AcpClient.tainted
        || (root.isCommand && root.risk.tier !== "read" && root.risk.tier !== "write")
    implicitHeight: column.implicitHeight + CC.Tokens.padding.large * 2
    radius: CC.Tokens.rounding.large
    color: Colours.palette.m3surfaceContainerHighest
    border.width: 2
    border.color: root.alarming ? Colours.palette.m3error : Colours.palette.m3tertiary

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
            color: root.alarming ? Colours.palette.m3error : Colours.palette.m3tertiary
            text: Translation.tr("The agent asks for permission")
        }

        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font: CC.Tokens.font.body.small
            color: Colours.palette.m3outline
            text: Translation.tr("Kind: %1").arg(AcpClient.kindText(root.view?.kind ?? "other"))
        }

        StyledText { // caelestia4: a computer-use tool: it can move the mouse and type (by its server, or by its name)
            visible: root.handsKind !== ""
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font: CC.Tokens.font.body.medium
            color: Colours.palette.m3error
            text: root.handsKind === "possible" ? Translation.tr("May drive your mouse or keyboard (by its name)")
                : Translation.tr("Drives your mouse or keyboard")
        }

        StyledText { // caelestia4: its MCP server as the request names it (and where the agent says it came from)
            visible: (root.view?.server?.name ?? "") !== ""
            Layout.fillWidth: true
            wrapMode: Text.WrapAnywhere
            textFormat: Text.PlainText
            font: CC.Tokens.font.body.small
            color: Colours.palette.m3outline
            text: (root.view?.server?.source ?? "") === ""
                ? Translation.tr("Server: %1").arg(Safety.visibleText(root.view?.server?.name ?? ""))
                : Translation.tr("Server: %1 (%2)").arg(Safety.visibleText(root.view?.server?.name ?? ""))
                    .arg(Safety.visibleText(root.view?.server?.source ?? ""))
        }

        StyledText { // caelestia4: a computer-use call has finished in this session: what it saw can steer this one
            visible: root.view?.screenRead === true
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font: CC.Tokens.font.body.small
            color: Colours.palette.m3error
            text: Translation.tr("The agent may have read your screen; check what it will do")
        }

        StyledText { // caelestia4: not allowed now (the screen is locked, or outside text): AcpClient answers "no"
            visible: (root.view?.refusedWhy ?? "") !== ""
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font: CC.Tokens.font.body.small
            color: Colours.palette.m3error
            text: Translation.tr("Refused: %1").arg(AcpClient.handsRefusedWords[root.view?.refusedWhy ?? ""]
                ?? Translation.tr("not allowed now"))
        }

        StyledText { // The request's title, as the agent wrote it
            visible: text.length > 0
            Layout.fillWidth: true
            wrapMode: Text.WrapAnywhere
            textFormat: Text.PlainText
            font.family: Appearance.font.family.monospace
            font.pixelSize: Appearance.font.pixelSize.small
            color: Colours.palette.m3onSurface
            text: Safety.visibleText(root.view?.title ?? "")
        }

        StyledText {
            visible: (root.view?.toolName ?? "") !== ""
            Layout.fillWidth: true
            wrapMode: Text.WrapAnywhere
            textFormat: Text.PlainText
            font: CC.Tokens.font.body.small
            color: Colours.palette.m3outline
            text: Translation.tr("Tool: %1").arg(Safety.visibleText(root.view?.toolName ?? ""))
        }

        RowLayout { // How much the command can do
            visible: root.isCommand
            Layout.fillWidth: true
            spacing: CC.Tokens.spacing.small

            Rectangle {
                Layout.alignment: Qt.AlignTop
                implicitWidth: tierText.implicitWidth + CC.Tokens.padding.medium * 2
                implicitHeight: tierText.implicitHeight + CC.Tokens.padding.extraSmall * 2
                radius: CC.Tokens.rounding.full
                color: root.tierColour(root.risk.tier, false)

                StyledText {
                    id: tierText

                    anchors.centerIn: parent
                    font: CC.Tokens.font.body.small
                    color: root.tierColour(root.risk.tier, true)
                    text: root.tierName(root.risk.tier)
                }
            }

            StyledText {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                font: CC.Tokens.font.body.small
                color: Colours.palette.m3outline
                text: root.risk.reasons.map(reason => Translation.tr(reason)).join(", ")
            }
        }

        StyledText { // Our own settings tool (shell-mcp.py): what it would change, as the request says
            visible: root.view?.settings !== null && root.view?.settings !== undefined
            Layout.fillWidth: true
            wrapMode: Text.WrapAnywhere
            textFormat: Text.PlainText
            font.family: Appearance.font.family.monospace
            font.pixelSize: Appearance.font.pixelSize.small
            color: Colours.palette.m3onSurface
            text: Translation.tr("Changes a shell setting: %1 -> %2").arg(Safety.visibleText(root.view?.settings?.id ?? "")).arg(Safety.visibleText(root.view?.settings?.value ?? ""))
        }

        StyledText {
            visible: root.view?.settings !== null && root.view?.settings !== undefined
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font: CC.Tokens.font.body.small
            color: Colours.palette.m3outline
            text: Translation.tr("Each change is asked for, even after an \"always\" answer")
        }

        StyledText { // What the agent has read in this session can be steering it
            visible: AcpClient.tainted
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font: CC.Tokens.font.body.small
            color: Colours.palette.m3error
            text: Translation.tr("This session has read content from outside (%1): check this request carefully").arg(AcpClient.taintReasons.map(r => AcpClient.taintWords[r] ?? r).join(", "))
        }

        TextArea { // The tool's input, as it would run
            visible: (root.view?.inputText ?? "") !== ""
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
            text: Safety.visibleText(root.view?.inputText ?? "")
        }

        StyledText {
            visible: (root.view?.locations ?? []).length > 0
            Layout.fillWidth: true
            wrapMode: Text.WrapAnywhere
            textFormat: Text.PlainText
            font: CC.Tokens.font.body.small
            color: Colours.palette.m3outline
            text: Translation.tr("Files: %1").arg(Safety.visibleText((root.view?.locations ?? []).join(", ")))
        }

        StyledText {
            visible: root.hasAlways
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font: CC.Tokens.font.body.small
            color: Colours.palette.m3error
            text: AcpClient.tainted ? Translation.tr("\"Always\" is off: this session has read content from outside")
                : Translation.tr("\"Always\": the agent remembers this; Nexus cannot undo it")
        }

        ColumnLayout { // One button per option, in the agent's order (caelestia4: stacked, full width; labels wrap)
            Layout.fillWidth: true
            Layout.topMargin: CC.Tokens.spacing.extraSmall
            spacing: CC.Tokens.spacing.extraSmall / 2

            Repeater {
                id: optionRepeater
                model: root.view?.options ?? []

                delegate: CCtl.TextButton {
                    id: optionButton
                    required property var modelData
                    required property int index
                    readonly property bool always: modelData.kind === "allow_always"
                    readonly property bool refuse: modelData.kind === "reject_once" || modelData.kind === "reject_always"
                    readonly property real outer: CC.Tokens.rounding.large
                    readonly property real inner: CC.Tokens.rounding.extraSmall

                    Layout.fillWidth: true
                    // connected corners: round at the group's ends, small inside
                    topLeftRadius: optionButton.index === 0 ? optionButton.outer : optionButton.inner
                    topRightRadius: optionButton.index === 0 ? optionButton.outer : optionButton.inner
                    bottomLeftRadius: optionButton.index === optionRepeater.count - 1 ? optionButton.outer : optionButton.inner
                    bottomRightRadius: optionButton.index === optionRepeater.count - 1 ? optionButton.outer : optionButton.inner
                    type: optionButton.refuse ? CCtl.TextButton.Tonal : CCtl.TextButton.Filled
                    enabled: optionButton.modelData.allowed
                    disabled: !optionButton.modelData.allowed
                    inactiveColour: optionButton.always ? Colours.palette.m3errorContainer
                        : optionButton.refuse ? Colours.palette.m3secondaryContainer : Colours.palette.m3primary
                    inactiveOnColour: optionButton.always ? Colours.palette.m3onErrorContainer
                        : optionButton.refuse ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onPrimary
                    // the whole option is read before it is clicked: the label wraps to the button's width
                    label.width: Math.max(0, optionButton.width - optionButton.horizontalPadding * 2)
                    label.wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                    label.horizontalAlignment: Text.AlignHCenter
                    label.textFormat: Text.PlainText
                    text: root.optionLabel(optionButton.modelData)
                    onClicked: root.answer(optionButton.modelData.optionId)
                }
            }
        }
    }
}
