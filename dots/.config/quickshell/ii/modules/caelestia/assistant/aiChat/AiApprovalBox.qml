pragma ComponentBehavior: Bound

import Caelestia.Config as CC // caelestia4: Tokens as CC.Tokens (unaliased, Caelestia's Config would shadow end-4's)
import qs.modules.caelestia.adapters // caelestia4: Colours (end-4 services below win shared names)
import qs.services
import qs.modules.common
import qs.modules.common.functions
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.caelestia.components // caelestia4: last, so StyledText is Caelestia's
import qs.modules.caelestia.components.controls as CCtl // caelestia4: Caelestia buttons (aliased: other control names clash with end-4 widgets)
import "../../../../services/ai/safety.js" as Safety

// caelestia4: what the model asks to run (run_shell_command) or change (set_shell_config), waiting for the user.
// It is read from functionCall.args, not from the reply's Markdown, so the model can't hide part of it or show
// buttons of its own: plain text, wrapped, with control and invisible characters shown, and its size. It can't be
// edited, and Approve runs (or sets) exactly this text.
// For a command it also says how much the command can do (a badge and the reasons, judged from the same
// functionCall.args.command by Safety.commandTier, never from the reply's text), whether this chat has read content
// from outside, and whether the command runs in the sandbox.
Rectangle {
    id: root

    property var messageData
    readonly property string functionName: messageData ? Ai.pendingFunctionName(messageData) : ""
    readonly property var args: messageData?.functionCall?.args ?? ({})
    readonly property bool isConfig: functionName === "set_shell_config"
    readonly property bool isNote: functionName === "save_note"
    readonly property bool isCommand: !isConfig && !isNote
    // The note is shown as the one line that is saved (Safety.noteLine)
    readonly property string requestText: String((isConfig ? args.value : isNote ? Safety.noteLine(args.text) : args.command) ?? "")
    readonly property var risk: isCommand ? Safety.commandTier(requestText) : ({ "tier": "write", "reasons": [] })

    // Anything that is not one of the three lower tiers shows as the highest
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

    // Every reason Safety.commandTier can give (Safety.tierReasons; tools/tests/ai-safety checks the two lists match)
    readonly property var reasonTexts: ({
        "cannot be read fully": Translation.tr("cannot be read fully"),
        "empty command": Translation.tr("empty command"),
        "runs as root": Translation.tr("runs as root"),
        "runs another command": Translation.tr("runs another command"),
        "unknown command": Translation.tr("unknown command"),
        "runs a program by its path": Translation.tr("runs a program by its path"),
        "uses a variable whose value is not shown": Translation.tr("uses a variable whose value is not shown"),
        "sets a variable for the command": Translation.tr("sets a variable for the command"),
        "changes PATH, HOME or how programs are loaded": Translation.tr("changes PATH, HOME or how programs are loaded"),
        "writes to a file": Translation.tr("writes to a file"),
        "writes into a system directory": Translation.tr("writes into a system directory"),
        "touches keys, keyrings, saved passwords or this shell's private files": Translation.tr("touches keys, keyrings, saved passwords or this shell's private files"),
        "works with keys or saved passwords": Translation.tr("works with keys or saved passwords"),
        "deletes recursively or by force at the top level": Translation.tr("deletes recursively or by force at the top level"),
        "overwrites a disk or a file system": Translation.tr("overwrites a disk or a file system"),
        "changes permissions or owners recursively at the top level": Translation.tr("changes permissions or owners recursively at the top level"),
        "runs what a pipe gives it": Translation.tr("runs what a pipe gives it"),
        "runs a download in a shell": Translation.tr("runs a download in a shell"),
        "powers off, restarts, suspends or ends the session": Translation.tr("powers off, restarts, suspends or ends the session"),
        "locks or ends a session": Translation.tr("locks or ends a session"),
        "kills every process it can": Translation.tr("kills every process it can"),
        "overwrites or deletes work on a git remote": Translation.tr("overwrites or deletes work on a git remote"),
        "makes Hyprland run a command, exit or turn the screens off": Translation.tr("makes Hyprland run a command, exit or turn the screens off"),
        "installs or removes software": Translation.tr("installs or removes software"),
        "changes services": Translation.tr("changes services"),
        "changes system settings": Translation.tr("changes system settings"),
        "changes the running desktop": Translation.tr("changes the running desktop"),
        "stops processes": Translation.tr("stops processes"),
        "changes files": Translation.tr("changes files"),
        "runs code": Translation.tr("runs code"),
        "downloads or sends data": Translation.tr("downloads or sends data"),
        "changes a git repository": Translation.tr("changes a git repository"),
        "changes this shell's settings": Translation.tr("changes this shell's settings"),
        "changes folder, so paths cannot be judged": Translation.tr("changes folder, so paths cannot be judged"),
        "reads through a folder that holds keys, saved passwords or private files": Translation.tr("reads through a folder that holds keys, saved passwords or private files"),
        "uses an option that is not known to be read-only": Translation.tr("uses an option that is not known to be read-only"),
        "not on the list of read-only commands": Translation.tr("not on the list of read-only commands"),
        "git can run programs named in a repository's settings": Translation.tr("git can run programs named in a repository's settings"),
        "drives the keyboard or mouse": Translation.tr("drives the keyboard or mouse")
    })

    function currentValue(key) {
        let obj = Config.options;
        for (const part of String(key ?? "").split(".")) {
            if (obj === undefined || obj === null || obj[part] === undefined)
                return Translation.tr("(not set)");
            obj = obj[part];
        }
        try {
            return JSON.stringify(typeof obj === "object" ? ObjectUtils.toPlainObject(obj) : obj) ?? String(obj);
        } catch (e) {
            return String(obj);
        }
    }

    // caelestia4: padding.medium (there is no padding.normal: the box had no height of its own, and no margins)
    // caelestia4: a safety card: a 2 px ring, in the error colour for a risky command or a chat that has read
    // content from outside
    readonly property bool alarming: Ai.turnTainted || (root.isCommand && root.risk.tier !== "read" && root.risk.tier !== "write")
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
            text: root.isConfig ? Translation.tr("The AI wants to change this setting")
                : root.isNote ? Translation.tr("The AI wants to keep this note for later chats") : Translation.tr("The AI wants to run this command")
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
                text: root.risk.reasons.map(reason => root.reasonTexts[reason] ?? reason).join(", ")
            }
        }

        StyledText { // What the model has read in this chat can be steering it
            visible: Ai.turnTainted
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font: CC.Tokens.font.body.small
            color: Colours.palette.m3error
            text: Translation.tr("This chat has read content from outside (a search, a command's output, a file): check this request carefully")
        }

        StyledText {
            visible: root.isCommand && Ai.sandboxActive
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font: CC.Tokens.font.body.small
            color: Colours.palette.m3outline
            text: Translation.tr("Sandboxed: no network, read-only")
        }

        StyledText {
            visible: root.isConfig
            Layout.fillWidth: true
            wrapMode: Text.WrapAnywhere
            font.family: Appearance.font.family.monospace
            font.pixelSize: Appearance.font.pixelSize.small
            color: Colours.palette.m3onSurface
            text: Translation.tr("Key: %1").arg(Safety.visibleText(root.args.key ?? ""))
        }

        StyledText {
            visible: root.isConfig
            Layout.fillWidth: true
            wrapMode: Text.WrapAnywhere
            font.family: Appearance.font.family.monospace
            font.pixelSize: Appearance.font.pixelSize.small
            color: Colours.palette.m3outline
            text: Translation.tr("Current value: %1").arg(Safety.visibleText(root.currentValue(root.args.key)))
        }

        StyledText {
            visible: root.isConfig
            Layout.fillWidth: true
            font: CC.Tokens.font.body.small
            color: Colours.palette.m3onSurface
            text: Translation.tr("New value:")
        }

        StyledText {
            visible: root.isNote
            Layout.fillWidth: true
            font: CC.Tokens.font.body.small
            color: Colours.palette.m3onSurface
            text: Translation.tr("Sent to the model with every later chat:")
        }

        TextArea { // The command or value, as it runs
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
            text: Safety.visibleText(root.requestText)
        }

        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font: CC.Tokens.font.body.small
            color: Colours.palette.m3outline
            text: Translation.tr("%1 lines, %2 characters").arg(Safety.lineCount(root.requestText)).arg(Safety.charCount(root.requestText))
        }

        // caelestia4: Approve above Reject, full width, so neither label is cut in a narrow page
        ColumnLayout {
            Layout.fillWidth: true
            spacing: CC.Tokens.spacing.extraSmall / 2

            CCtl.TextButton {
                Layout.fillWidth: true
                bottomLeftRadius: CC.Tokens.rounding.extraSmall
                bottomRightRadius: CC.Tokens.rounding.extraSmall
                enabled: root.messageData?.done ?? false // only once the whole reply is in
                disabled: !(root.messageData?.done ?? false)
                text: Translation.tr("Approve")
                onClicked: Ai.approveCommand(root.messageData)
            }
            CCtl.TextButton {
                Layout.fillWidth: true
                topLeftRadius: CC.Tokens.rounding.extraSmall
                topRightRadius: CC.Tokens.rounding.extraSmall
                type: CCtl.TextButton.Tonal
                text: Translation.tr("Reject")
                onClicked: Ai.rejectCommand(root.messageData)
            }
        }
    }
}
