import Caelestia.Config as CC // caelestia4: Tokens as CC.Tokens (unaliased, Caelestia's Config would shadow end-4's)
import qs.modules.caelestia.adapters // caelestia4: Colours (end-4 services below win shared names)
import qs
import qs.services
import qs.services.acp // caelestia4: the agent backend (AcpClient)
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.caelestia.assistant.aiChat
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import Quickshell
import Quickshell.Io
import qs.modules.caelestia.components // caelestia4: last, so StyledText is Caelestia's
import qs.modules.caelestia.components.controls

Item {
    id: root
    property real padding: 4
    property var inputField: messageInputField
    property string commandPrefix: "/"

    property var suggestionQuery: ""
    property var suggestionList: []

    // caelestia4: two backends. "builtin" is Ai.qml (models over HTTP, the shell's own tools); "acp" is a coding agent
    // over the Agent Client Protocol (services/acp/AcpClient.qml). The list, the delegate, the empty page and /clear
    // read root.chat; the built-in assistant's own controls stay on Ai
    readonly property bool acpMode: Config.options.ai.backend === "acp"
    readonly property var chat: acpMode ? AcpClient : Ai

    onAcpModeChanged: {
        if (root.acpMode)
            AcpClient.ensureStarted();
        else if (AcpClient.busy) // an agent's turn does not go on out of sight, its Stop button and box hidden
            AcpClient.stopTurn();
    }
    Component.onCompleted: {
        if (root.acpMode)
            AcpClient.ensureStarted();
    }

    function setBackend(name) {
        if (name !== "builtin" && name !== "acp") {
            root.chat.addMessage(Translation.tr("Usage: %1backend builtin|acp").arg(root.commandPrefix), root.chat.interfaceRole);
            return;
        }
        Config.options.ai.backend = name;
    }

    // A list the agent gave (modes, models, sessions) as an interface message: in a fence, which its text can't close
    function acpList(title, lines) {
        AcpClient.addMessage(title + "\n\n```\n" + lines.map(l => String(l).replace(/`/g, "'")).join("\n") + "\n```", AcpClient.interfaceRole);
    }

    // The commands with an agent. The built-in assistant's own ones say how to switch back
    property var acpCommands: [
        {
            name: "backend",
            description: Translation.tr("Switch between the built-in assistant and an agent: %1backend builtin|acp").arg(root.commandPrefix),
            execute: args => {
                root.setBackend(args[0] ?? "");
            }
        },
        {
            name: "agent",
            description: Translation.tr("Pick the agent: %1agent NAME").arg(root.commandPrefix),
            execute: args => {
                if (args.length === 0 || args[0].length === 0) {
                    const names = (Config.options.ai.acp.agents ?? []).map(a => a?.name ?? "").filter(n => n.length > 0);
                    root.acpList(Translation.tr("Agents (now: %1)").arg(AcpClient.agentName), names);
                    return;
                }
                AcpClient.setAgent(args.join(" "));
            }
        },
        {
            name: "mode",
            description: Translation.tr("Set how the agent asks before acting: %1mode MODE").arg(root.commandPrefix),
            execute: args => {
                if (args.length === 0 || args[0].length === 0) {
                    root.acpList(Translation.tr("Modes (now: %1)").arg(AcpClient.currentMode), AcpClient.modes.map(m => `${m.id}  ${m.name}`));
                    return;
                }
                AcpClient.setMode(args[0]);
            }
        },
        {
            name: "model",
            description: Translation.tr("Choose the agent's model: %1model MODEL").arg(root.commandPrefix),
            execute: args => {
                if (args.length === 0 || args[0].length === 0) {
                    root.acpList(Translation.tr("Models"), AcpClient.selectOptions("model").map(o => `${o.current ? "*" : " "} ${o.value}  ${o.name}`));
                    return;
                }
                AcpClient.setModel(args[0]);
            }
        },
        {
            name: "option",
            description: Translation.tr("Set another of the agent's options: %1option ID VALUE").arg(root.commandPrefix),
            execute: args => {
                if (args.length < 2) {
                    root.acpList(Translation.tr("Options"), AcpClient.otherOptions().map(o => `${o.id}: ` + AcpClient.selectOptions(o.id).map(c => (c.current ? "*" : "") + c.value).join(", ")));
                    return;
                }
                AcpClient.setOption(args[0], args[1]);
            }
        },
        {
            name: "new",
            description: Translation.tr("Start a new session with the agent"),
            execute: () => {
                AcpClient.newSession();
            }
        },
        {
            name: "load",
            description: Translation.tr("Load a saved session of the agent: %1load SESSION").arg(root.commandPrefix),
            execute: args => {
                if (args.length === 0 || args[0].length === 0) {
                    root.acpList(Translation.tr("Saved sessions"), AcpClient.savedSessions.map(e => `${e.sessionId}  ${e.title}`));
                    return;
                }
                AcpClient.loadSession(args[0]);
            }
        },
        {
            name: "stop",
            description: Translation.tr("Stop the agent's reply"),
            execute: () => {
                AcpClient.stopTurn();
            }
        },
        {
            name: "clear",
            description: Translation.tr("Clear the chat and start a new session"),
            execute: () => {
                AcpClient.clearMessages();
            }
        }
    ].concat(["attach", "key", "temp", "tool", "prompt", "save", "notes"].map(name => ({
        name: name,
        description: Translation.tr("Not with an agent; switch with %1backend builtin").arg(root.commandPrefix),
        execute: () => {
            AcpClient.addMessage(Translation.tr("Not with an agent; switch with %1backend builtin").arg(root.commandPrefix), AcpClient.interfaceRole);
        }
    })))
    readonly property var commands: root.acpMode ? root.acpCommands : root.allCommands

    onFocusChanged: focus => {
        if (focus) {
            root.inputField.forceActiveFocus();
        }
    }

    Keys.onPressed: event => {
        messageInputField.forceActiveFocus();
        if (event.modifiers === Qt.NoModifier) {
            if (event.key === Qt.Key_PageUp) {
                messageListView.contentY = Math.max(0, messageListView.contentY - messageListView.height / 2);
                event.accepted = true;
            } else if (event.key === Qt.Key_PageDown) {
                messageListView.contentY = Math.min(messageListView.contentHeight - messageListView.height / 2, messageListView.contentY + messageListView.height / 2);
                event.accepted = true;
            }
        }
        if ((event.modifiers & Qt.ControlModifier) && (event.modifiers & Qt.ShiftModifier) && event.key === Qt.Key_O) {
            root.chat.clearMessages(); // caelestia4: either backend
        }
    }

    property var allCommands: [
        {
            name: "attach",
            description: Translation.tr("Attach a file. Only works with Gemini."),
            execute: args => {
                Ai.attachFile(args.join(" ").trim());
            }
        },
        {
            name: "model",
            description: Translation.tr("Choose model"),
            execute: args => {
                Ai.setModel(args[0]);
            }
        },
        {
            name: "tool",
            description: Translation.tr("Set the tool to use for the model."),
            execute: args => {
                // console.log(args)
                if (args.length == 0 || args[0] == "get") {
                    Ai.addMessage(Translation.tr("Usage: %1tool TOOL_NAME").arg(root.commandPrefix), Ai.interfaceRole);
                } else {
                    const tool = args[0];
                    const switched = Ai.setTool(tool);
                    if (switched) {
                        Ai.addMessage(Translation.tr("Tool set to: %1").arg(tool), Ai.interfaceRole);
                    }
                }
            }
        },
        {
            name: "prompt",
            description: Translation.tr("Set the system prompt for the model."),
            execute: args => {
                if (args.length === 0 || args[0] === "get") {
                    Ai.printPrompt();
                    return;
                }
                Ai.loadPrompt(args.join(" ").trim());
            }
        },
        {
            name: "key",
            description: Translation.tr("Set API key"),
            execute: args => {
                if (args[0] == "get") {
                    Ai.printApiKey();
                } else {
                    Ai.setApiKey(args[0]);
                }
            }
        },
        {
            name: "save",
            description: Translation.tr("Save chat"),
            execute: args => {
                const joinedArgs = args.join(" ");
                if (joinedArgs.trim().length == 0) {
                    Ai.addMessage(Translation.tr("Usage: %1save CHAT_NAME").arg(root.commandPrefix), Ai.interfaceRole);
                    return;
                }
                Ai.saveChat(joinedArgs);
            }
        },
        {
            name: "load",
            description: Translation.tr("Load chat"),
            execute: args => {
                const joinedArgs = args.join(" ");
                if (joinedArgs.trim().length == 0) {
                    Ai.addMessage(Translation.tr("Usage: %1load CHAT_NAME").arg(root.commandPrefix), Ai.interfaceRole);
                    return;
                }
                Ai.loadChat(joinedArgs);
            }
        },
        {
            name: "clear",
            description: Translation.tr("Clear chat history"),
            execute: () => {
                Ai.clearMessages();
            }
        },
        { // caelestia4: the notes the model saved with the user's approval (save_note)
            name: "notes",
            description: Translation.tr("Show the notes the AI saved. Add one with %1notes add TEXT, delete them with %1notes clear").arg(root.commandPrefix),
            execute: args => {
                Ai.notesCommand(args);
            }
        },
        { // caelestia4
            name: "stop",
            description: Translation.tr("Stop the reply and the command that are running"),
            execute: () => {
                Ai.stopTurn();
            }
        },
        { // caelestia4: to the agent backend (AcpClient) and back
            name: "backend",
            description: Translation.tr("Switch between the built-in assistant and an agent: %1backend builtin|acp").arg(root.commandPrefix),
            execute: args => {
                root.setBackend(args[0] ?? "");
            }
        },
        {
            name: "temp",
            description: Translation.tr("Set temperature (randomness) of the model. Values range between 0 to 2 for Gemini, 0 to 1 for other models. Default is 0.5."),
            execute: args => {
                // console.log(args)
                if (args.length == 0 || args[0] == "get") {
                    Ai.printTemperature();
                } else {
                    const temp = parseFloat(args[0]);
                    Ai.setTemperature(temp);
                }
            }
        },
        {
            name: "test",
            description: Translation.tr("Markdown test"),
            execute: () => {
                Ai.addMessage(`
<think>
A longer think block to test revealing animation
OwO wem ipsum dowo sit amet, consekituwet awipiscing ewit, sed do eiuwsmod tempow inwididunt ut wabowe et dowo mawa. Ut enim ad minim weniam, quis nostwud exeucitation uwuwamcow bowowis nisi ut awiquip ex ea commowo consequat. Duuis aute iwuwe dowo in wepwependewit in wowuptate velit esse ciwwum dowo eu fugiat nuwa pawiatuw. Excepteuw sint occaecat cupidatat non pwowoident, sunt in cuwpa qui officia desewunt mowit anim id est wabowum. Meouw! >w<
Mowe uwu wem ipsum!
</think>
## ✏️ Markdown test
### Formatting

- *Italic*, \`Monospace\`, **Bold**, [Link](https://example.com)
- Arch lincox icon <img src="${Quickshell.shellPath("assets/icons/arch-symbolic.svg")}" height="${Appearance.font.pixelSize.small}"/>

### Table

Quickshell vs AGS/Astal

|                          | Quickshell       | AGS/Astal         |
|--------------------------|------------------|-------------------|
| UI Toolkit               | Qt               | Gtk3/Gtk4         |
| Language                 | QML              | Js/Ts/Lua         |
| Reactivity               | Implied          | Needs declaration |
| Widget placement         | Mildly difficult | More intuitive    |
| Bluetooth & Wifi support | ❌               | ✅                |
| No-delay keybinds        | ✅               | ❌                |
| Development              | New APIs         | New syntax        |

### Code block

Just a hello world...

\`\`\`cpp
#include <bits/stdc++.h>
// This is intentionally very long to test scrolling
const std::string GREETING = \"UwU\";
int main(int argc, char* argv[]) {
    std::cout << GREETING;
}
\`\`\`

### LaTeX


Inline w/ dollar signs: $\\frac{1}{2} = \\frac{2}{4}$

Inline w/ double dollar signs: $$\\int_0^\\infty e^{-x^2} dx = \\frac{\\sqrt{\\pi}}{2}$$

Inline w/ backslash and square brackets \\[\\int_0^\\infty \\frac{1}{x^2} dx = \\infty\\]

Inline w/ backslash and round brackets \\(e^{i\\pi} + 1 = 0\\)
`, Ai.interfaceRole);
            }
        },
    ]

    // caelestia4: the suggestions with an agent: its own commands after //, then modes, models, options, agents and
    // saved sessions for our commands, then the command names
    function acpSuggestions(text) {
        const parts = text.split(" ");
        const one = text.trim().split(" ").length === 1;
        const pick = (command, query, items, withCommand) => items
            .filter(i => i.value.toLowerCase().includes(query.toLowerCase()) || (i.displayName ?? "").toLowerCase().includes(query.toLowerCase()))
            .map(i => ({
                name: (withCommand ? `${root.commandPrefix}${command} ` : "") + i.value,
                displayName: i.displayName ?? i.value,
                description: i.description ?? ""
            }));
        root.suggestionQuery = parts[1] ?? "";
        const p = root.commandPrefix;
        if (text.startsWith(p + p)) {
            const query = text.substring(2 * p.length).split(" ")[0];
            root.suggestionList = AcpClient.commands.filter(c => c.name.startsWith(query))
                .map(c => ({ name: p + p + c.name, displayName: p + c.name, description: c.description }));
        } else if (parts[0] === `${p}mode`) {
            root.suggestionList = pick("mode", parts[1] ?? "", AcpClient.modes.map(m => ({ value: m.id, displayName: m.name, description: m.description })), one);
        } else if (parts[0] === `${p}model`) {
            root.suggestionList = pick("model", parts[1] ?? "", AcpClient.selectOptions("model").map(o => ({ value: o.value, displayName: o.name, description: o.description })), one);
        } else if (parts[0] === `${p}agent`) {
            const names = (Config.options.ai.acp.agents ?? []).map(a => a?.name ?? "").filter(n => n.length > 0);
            root.suggestionList = pick("agent", parts[1] ?? "", names.map(n => ({ value: n })), one);
        } else if (parts[0] === `${p}backend`) {
            root.suggestionList = pick("backend", parts[1] ?? "", [{ value: "builtin", displayName: Translation.tr("Built-in") }, { value: "acp", displayName: Translation.tr("Agent") }], one);
        } else if (parts[0] === `${p}load`) {
            root.suggestionList = pick("load", parts[1] ?? "", AcpClient.savedSessions.map(e => ({ value: e.sessionId, displayName: e.title || e.sessionId, description: String(e.updatedAt) })), one);
        } else if (parts[0] === `${p}option` && parts.length >= 3) {
            root.suggestionList = pick("option", parts[2], AcpClient.selectOptions(parts[1]).map(o => ({ value: o.value, displayName: o.name, description: o.description })), false);
        } else if (parts[0] === `${p}option`) {
            root.suggestionList = pick("option", parts[1] ?? "", AcpClient.otherOptions().map(o => ({ value: o.id, displayName: o.name })), one);
        } else if (text.startsWith(p)) {
            root.suggestionList = root.acpCommands.filter(cmd => cmd.name.startsWith(text.substring(p.length)))
                .map(cmd => ({ name: `${p}${cmd.name}`, description: `${cmd.description}` }));
        } else {
            root.suggestionList = [];
        }
    }

    // caelestia4: false when the message was not taken (the assistant is still working): the caller keeps the text
    function handleInput(inputText): bool {
        let taken = true;
        if (root.acpMode && inputText.startsWith(root.commandPrefix + root.commandPrefix)) {
            // caelestia4: //cmd is the agent's own slash command, sent as the prompt /cmd
            taken = AcpClient.sendUserMessage(inputText.substring(root.commandPrefix.length));
        } else if (inputText.startsWith(root.commandPrefix)) {
            // Handle special commands
            const command = inputText.split(" ")[0].substring(1);
            const args = inputText.split(" ").slice(1);
            // caelestia4: this backend's commands (spelled out, not root.commands: tools/tests/ai-safety runs this
            // function with the built-in assistant's alone)
            const commandObj = (root.acpMode ? root.acpCommands : root.allCommands).find(cmd => cmd.name === `${command}`);
            if (commandObj) {
                commandObj.execute(args);
            } else if (root.acpMode) {
                AcpClient.addMessage(Translation.tr("Unknown command: ") + command, AcpClient.interfaceRole);
            } else {
                Ai.addMessage(Translation.tr("Unknown command: ") + command, Ai.interfaceRole);
            }
        } else if (root.acpMode) { // caelestia4: one message at a time (refused while the agent works: the text is kept)
            taken = AcpClient.sendUserMessage(inputText);
        } else {
            taken = Ai.sendUserMessage(inputText);
        }

        // Always scroll to bottom when user sends a message
        messageListView.positionViewAtEnd();
        return taken;
    }

    Process {
        id: decodeImageAndAttachProc
        property string imageDecodePath: Directories.cliphistDecode
        property string imageDecodeFileName: "image"
        property string imageDecodeFilePath: `${imageDecodePath}/${imageDecodeFileName}`
        function handleEntry(entry: string) {
            imageDecodeFileName = parseInt(entry.match(/^(\d+)\t/)[1]);
            decodeImageAndAttachProc.exec(["bash", "-c", `[ -f ${imageDecodeFilePath} ] || echo '${StringUtils.shellSingleQuoteEscape(entry)}' | ${Cliphist.cliphistBinary} decode > '${imageDecodeFilePath}'`]);
        }
        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0) {
                Ai.attachFile(imageDecodeFilePath);
            } else {
                console.error("[AiChat] Failed to decode image in clipboard content");
            }
        }
    }

    component StatusItem: MouseArea {
        id: statusItem
        property string icon
        property string statusText
        property string description
        property real textMaxWidth: Infinity // caelestia4: past it the text is elided (the agent's session title)
        hoverEnabled: true
        implicitHeight: statusItemRowLayout.implicitHeight
        implicitWidth: statusItemRowLayout.implicitWidth

        RowLayout {
            id: statusItemRowLayout
            spacing: 0
            MaterialSymbol {
                text: statusItem.icon
                iconSize: Appearance.font.pixelSize.huge
                color: Colours.palette.m3outline
            }
            StyledText {
                Layout.maximumWidth: statusItem.textMaxWidth // caelestia4
                elide: Text.ElideRight // caelestia4
                // caelestia4: already plain in Caelestia's StyledText; kept explicit for the agent's title
                textFormat: Text.PlainText
                font.pixelSize: Appearance.font.pixelSize.small
                text: statusItem.statusText
                color: Colours.palette.m3outline
                animate: true
            }
        }

        StyledToolTip {
            text: statusItem.description
            extraVisibleCondition: false
            alternativeVisibleCondition: statusItem.containsMouse
        }
    }

    component StatusSeparator: Rectangle {
        implicitWidth: 4
        implicitHeight: 4
        radius: implicitWidth / 2
        color: Colours.palette.m3outlineVariant
    }

    ColumnLayout {
        id: columnLayout
        anchors {
            fill: parent
            margins: root.padding
        }
        spacing: root.padding

        Item {
            // Messages
            Layout.fillWidth: true
            Layout.fillHeight: true
            layer.enabled: true
            layer.effect: OpacityMask {
                maskSource: Rectangle {
                    width: swipeView.width
                    height: swipeView.height
                    radius: CC.Tokens.rounding.small
                }
            }

            StyledRectangularShadow {
                z: 1
                target: statusBg
                opacity: messageListView.atYBeginning ? 0 : 1
                visible: opacity > 0
                Behavior on opacity {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
            }
            Rectangle {
                id: statusBg
                z: 2
                anchors {
                    horizontalCenter: parent.horizontalCenter
                    top: parent.top
                    topMargin: 4
                }
                implicitWidth: statusRowLayout.implicitWidth + CC.Tokens.padding.large * 2
                implicitHeight: Math.max(statusRowLayout.implicitHeight + CC.Tokens.padding.small * 2, 34)
                radius: CC.Tokens.rounding.full // caelestia4
                color: messageListView.atYBeginning ? Colours.tPalette.m3surfaceContainerHigh : Colours.palette.m3surfaceContainerHigh
                Behavior on color {
                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                }
                RowLayout {
                    id: statusRowLayout
                    anchors.centerIn: parent
                    spacing: 10

                    StatusItem { // caelestia4: the agent, and how much of its context the session uses
                        visible: root.acpMode
                        icon: "terminal"
                        statusText: root.acpMode ? AcpClient.agentName : "" // root.acpMode first: AcpClient is made only when used
                        description: !root.acpMode ? "" : AcpClient.ready ? Translation.tr("The agent is ready") : AcpClient.status === "starting" ? Translation.tr("The agent is starting")
                            : AcpClient.status === "error" ? Translation.tr("The agent could not start: see the last message") : Translation.tr("The agent starts with your next message")
                    }
                    StatusSeparator { // caelestia4: the session's title, as the agent named it (plain text, elided)
                        visible: root.acpMode && AcpClient.sessionTitle !== ""
                    }
                    StatusItem {
                        visible: root.acpMode && AcpClient.sessionTitle !== ""
                        icon: "chat"
                        statusText: root.acpMode ? AcpClient.sessionTitle : ""
                        textMaxWidth: 160
                        // Not the title itself: the tooltip reads markup
                        description: Translation.tr("This session's title, as the agent named it")
                    }
                    StatusSeparator {
                        visible: root.acpMode && AcpClient.usageText !== ""
                    }
                    StatusItem {
                        visible: root.acpMode && AcpClient.usageText !== ""
                        icon: "data_usage"
                        statusText: root.acpMode ? AcpClient.usageText : ""
                        description: Translation.tr("Context used by this session")
                    }
                    StatusItem {
                        visible: !root.acpMode
                        icon: Ai.currentModelHasApiKey ? "key" : "key_off"
                        statusText: ""
                        description: Ai.currentModelHasApiKey ? Translation.tr("API key is set\nChange with /key YOUR_API_KEY") : Translation.tr("No API key\nSet it with /key YOUR_API_KEY")
                    }
                    StatusSeparator {
                        visible: !root.acpMode
                    }
                    StatusItem {
                        visible: !root.acpMode
                        icon: "device_thermostat"
                        statusText: Ai.temperature.toFixed(1)
                        description: Translation.tr("Temperature\nChange with /temp VALUE")
                    }
                    StatusSeparator {
                        visible: !root.acpMode && Ai.tokenCount.total > 0
                    }
                    StatusItem {
                        visible: !root.acpMode && Ai.tokenCount.total > 0
                        icon: "token"
                        statusText: Ai.tokenCount.total
                        description: Translation.tr("Total token count\nInput: %1\nOutput: %2").arg(Ai.tokenCount.input).arg(Ai.tokenCount.output)
                    }
                }
            }

            ScrollEdgeFade {
                z: 1
                target: messageListView
                vertical: true
            }

            StyledListView { // Message list
                id: messageListView
                z: 0
                anchors.fill: parent
                spacing: 10
                popin: false
                topMargin: statusBg.implicitHeight + statusBg.anchors.topMargin * 2

                touchpadScrollFactor: Config.options.interactions.scrolling.touchpadScrollFactor * 1.4
                mouseScrollFactor: Config.options.interactions.scrolling.mouseScrollFactor * 1.4

                property int lastResponseLength: 0
                // onContentHeightChanged: {
                //     if (atYEnd)
                //         Qt.callLater(positionViewAtEnd);
                // }
                // onCountChanged: {
                //     // Auto-scroll when new messages are added
                //     if (atYEnd)
                //         Qt.callLater(positionViewAtEnd);
                // }

                add: null // Prevent function calls from being janky

                model: ScriptModel {
                    values: root.chat.messageIDs.filter(id => {
                        const message = root.chat.messageByID[id];
                        return message?.visibleToUser ?? true;
                    })
                }
                delegate: AiMessage {
                    required property var modelData
                    required property int index
                    messageIndex: index
                    messageData: {
                        root.chat.messageByID[modelData];
                    }
                    service: root.chat // caelestia4: Ai or AcpClient
                    messageInputField: root.inputField
                }
            }

            EmptyState { // caelestia4
                z: 2
                shown: root.chat.messageIDs.length === 0
                icon: root.acpMode ? "terminal" : "neurology"
                title: root.acpMode ? Translation.tr("Coding agent") : Translation.tr("Large language models")
                description: root.acpMode ? Translation.tr("Messages go to %1 over ACP. It runs its tools with your rights and asks here before the ones that need it\n/mode, /model, /new, /load · /backend builtin to switch back").arg(AcpClient.agentName)
                    : Translation.tr("Type /key to get started with online models\nCtrl+O to expand · Ctrl+D to detach")
            }

            ScrollToBottomButton {
                z: 3
                target: messageListView
            }
        }

        DescriptionBox {
            text: root.suggestionList[suggestions.selectedIndex]?.description ?? ""
            showArrows: root.suggestionList.length > 1
        }

        Flow { // Suggestions (caelestia4: plain Flow of Caelestia chips)
            id: suggestions
            visible: root.suggestionList.length > 0 && messageInputField.text.length > 0
            property int selectedIndex: 0
            Layout.fillWidth: true
            spacing: 5

            Repeater {
                id: suggestionRepeater
                model: {
                    suggestions.selectedIndex = 0;
                    return root.suggestionList.slice(0, 10);
                }
                delegate: ApiCommandButton {
                    id: commandButton
                    colBackground: suggestions.selectedIndex === index ? Qt.tint(Colours.palette.m3secondaryContainer, Qt.alpha(Colours.palette.m3onSurface, 0.08)) : Colours.palette.m3secondaryContainer
                    bounce: false
                    contentItem: StyledText {
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Colours.palette.m3onSurface
                        horizontalAlignment: Text.AlignHCenter
                        text: modelData.displayName ?? modelData.name
                    }

                    onHoveredChanged: {
                        if (commandButton.hovered) {
                            suggestions.selectedIndex = index;
                        }
                    }
                    onClicked: {
                        suggestions.acceptSuggestion(modelData.name);
                    }
                }
            }

            function acceptSuggestion(word) {
                const words = messageInputField.text.trim().split(/\s+/);
                if (words.length > 0) {
                    words[words.length - 1] = word;
                } else {
                    words.push(word);
                }
                const updatedText = words.join(" ") + " ";
                messageInputField.text = updatedText;
                messageInputField.cursorPosition = messageInputField.text.length;
                messageInputField.forceActiveFocus();
            }

            function acceptSelectedWord() {
                if (suggestions.selectedIndex >= 0 && suggestions.selectedIndex < suggestionRepeater.count) {
                    const word = root.suggestionList[suggestions.selectedIndex].name;
                    suggestions.acceptSuggestion(word);
                }
            }
        }

        Rectangle { // Input area
            id: inputWrapper
            property real spacing: 5
            Layout.fillWidth: true
            radius: CC.Tokens.rounding.large // caelestia4
            color: Colours.tPalette.m3surfaceContainerHigh
            implicitHeight: Math.max(inputFieldRowLayout.implicitHeight + inputFieldRowLayout.anchors.topMargin + commandButtonsRow.implicitHeight + commandButtonsRow.anchors.bottomMargin + spacing, 45) + (attachedFileIndicator.implicitHeight + spacing + attachedFileIndicator.anchors.topMargin)
            clip: true

            Behavior on implicitHeight {
                animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
            }

            AttachedFileIndicator {
                id: attachedFileIndicator
                anchors {
                    top: parent.top
                    left: parent.left
                    right: parent.right
                    margins: visible ? 5 : 0
                }
                filePath: root.acpMode ? "" : Ai.pendingFilePath // caelestia4: no files with an agent (text prompts only)
                onRemove: Ai.attachFile("")
            }

            RowLayout { // Input field and send button
                id: inputFieldRowLayout
                anchors {
                    bottom: commandButtonsRow.top
                    left: parent.left
                    right: parent.right
                    bottomMargin: 5
                }
                spacing: 0

                ScrollView {
                    id: inputScrollView
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(root.height * 3/5, messageInputField.height)
                    clip: true
                    ScrollBar.vertical.policy: ScrollBar.AsNeeded

                    StyledTextArea { // The actual TextArea (inside ScrollView to enable scrolling)
                        id: messageInputField
                        anchors.fill: parent
                        wrapMode: TextArea.Wrap
                        padding: 10
                        color: activeFocus ? Colours.palette.m3onSurface : Colours.palette.m3onSurfaceVariant
                        placeholderText: root.acpMode ? Translation.tr("Message the agent... \"%1\" for commands, \"%1%1\" for the agent's").arg(root.commandPrefix)
                            : Translation.tr('Message the model... "%1" for commands').arg(root.commandPrefix)

                        background: null

                        onTextChanged: {
                            // Handle suggestions
                            if (messageInputField.text.length === 0) {
                                root.suggestionQuery = "";
                                root.suggestionList = [];
                                return;
                            } else if (root.acpMode) { // caelestia4: the agent's commands, modes, models and sessions
                                root.acpSuggestions(messageInputField.text);
                            } else if (messageInputField.text.startsWith(`${root.commandPrefix}model`)) {
                                root.suggestionQuery = messageInputField.text.split(" ")[1] ?? "";
                                const modelResults = Fuzzy.go(root.suggestionQuery, Ai.modelList.map(model => {
                                    return {
                                        name: Fuzzy.prepare(model),
                                        obj: model
                                    };
                                }), {
                                    all: true,
                                    key: "name"
                                });
                                root.suggestionList = modelResults.map(model => {
                                    return {
                                        name: `${messageInputField.text.trim().split(" ").length == 1 ? (root.commandPrefix + "model ") : ""}${model.target}`,
                                        displayName: `${Ai.models[model.target].name}`,
                                        description: `${Ai.models[model.target].description}`
                                    };
                                });
                            } else if (messageInputField.text.startsWith(`${root.commandPrefix}prompt`)) {
                                root.suggestionQuery = messageInputField.text.split(" ")[1] ?? "";
                                const promptFileResults = Fuzzy.go(root.suggestionQuery, Ai.promptFiles.map(file => {
                                    return {
                                        name: Fuzzy.prepare(file),
                                        obj: file
                                    };
                                }), {
                                    all: true,
                                    key: "name"
                                });
                                root.suggestionList = promptFileResults.map(file => {
                                    return {
                                        name: `${messageInputField.text.trim().split(" ").length == 1 ? (root.commandPrefix + "prompt ") : ""}${file.target}`,
                                        displayName: `${FileUtils.trimFileExt(FileUtils.fileNameForPath(file.target))}`,
                                        description: Translation.tr("Load prompt from %1").arg(file.target)
                                    };
                                });
                            } else if (messageInputField.text.startsWith(`${root.commandPrefix}save`)) {
                                root.suggestionQuery = messageInputField.text.split(" ")[1] ?? "";
                                const promptFileResults = Fuzzy.go(root.suggestionQuery, Ai.savedChats.map(file => {
                                    return {
                                        name: Fuzzy.prepare(file),
                                        obj: file
                                    };
                                }), {
                                    all: true,
                                    key: "name"
                                });
                                root.suggestionList = promptFileResults.map(file => {
                                    const chatName = FileUtils.trimFileExt(FileUtils.fileNameForPath(file.target)).trim();
                                    return {
                                        name: `${messageInputField.text.trim().split(" ").length == 1 ? (root.commandPrefix + "save ") : ""}${chatName}`,
                                        displayName: `${chatName}`,
                                        description: Translation.tr("Save chat to %1").arg(chatName)
                                    };
                                });
                            } else if (messageInputField.text.startsWith(`${root.commandPrefix}load`)) {
                                root.suggestionQuery = messageInputField.text.split(" ")[1] ?? "";
                                const promptFileResults = Fuzzy.go(root.suggestionQuery, Ai.savedChats.map(file => {
                                    return {
                                        name: Fuzzy.prepare(file),
                                        obj: file
                                    };
                                }), {
                                    all: true,
                                    key: "name"
                                });
                                root.suggestionList = promptFileResults.map(file => {
                                    const chatName = FileUtils.trimFileExt(FileUtils.fileNameForPath(file.target)).trim();
                                    return {
                                        name: `${messageInputField.text.trim().split(" ").length == 1 ? (root.commandPrefix + "load ") : ""}${chatName}`,
                                        displayName: `${chatName}`,
                                        description: Translation.tr(`Load chat from %1`).arg(file.target)
                                    };
                                });
                            } else if (messageInputField.text.startsWith(`${root.commandPrefix}tool`)) {
                                root.suggestionQuery = messageInputField.text.split(" ")[1] ?? "";
                                const toolResults = Fuzzy.go(root.suggestionQuery, Ai.availableTools.map(tool => {
                                    return {
                                        name: Fuzzy.prepare(tool),
                                        obj: tool
                                    };
                                }), {
                                    all: true,
                                    key: "name"
                                });
                                root.suggestionList = toolResults.map(tool => {
                                    const toolName = tool.target;
                                    return {
                                        name: `${messageInputField.text.trim().split(" ").length == 1 ? (root.commandPrefix + "tool ") : ""}${tool.target}`,
                                        displayName: toolName,
                                        description: Ai.toolDescriptions[toolName]
                                    };
                                });
                            } else if (messageInputField.text.startsWith(root.commandPrefix)) {
                                root.suggestionQuery = messageInputField.text;
                                root.suggestionList = root.commands.filter(cmd => cmd.name.startsWith(messageInputField.text.substring(1))).map(cmd => {
                                    return {
                                        name: `${root.commandPrefix}${cmd.name}`,
                                        description: `${cmd.description}`
                                    };
                                });
                            }
                        }

                        function accept() {
                            if (root.handleInput(text))
                                text = "";
                        }

                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_Tab) {
                                suggestions.acceptSelectedWord();
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Up && suggestions.visible) {
                                suggestions.selectedIndex = Math.max(0, suggestions.selectedIndex - 1);
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Down && suggestions.visible) {
                                suggestions.selectedIndex = Math.min(root.suggestionList.length - 1, suggestions.selectedIndex + 1);
                                event.accepted = true;
                            } else if ((event.key === Qt.Key_Enter || event.key === Qt.Key_Return)) {
                                if (event.modifiers & Qt.ShiftModifier) {
                                    // Insert newline
                                    messageInputField.insert(messageInputField.cursorPosition, "\n");
                                    event.accepted = true;
                                } else {
                                    // Accept text
                                    const inputText = messageInputField.text;
                                    messageInputField.clear();
                                    if (!root.handleInput(inputText))
                                        messageInputField.text = inputText; // caelestia4: not sent: kept
                                    event.accepted = true;
                                }
                            } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_V) {
                                // Intercept Ctrl+V to handle image/file pasting
                                if (event.modifiers & Qt.ShiftModifier) {
                                    // Let Shift+Ctrl+V = plain paste
                                    messageInputField.text += Quickshell.clipboardText;
                                    event.accepted = true;
                                    return;
                                }
                                if (root.acpMode) { // caelestia4: an agent gets text only
                                    event.accepted = false;
                                    return;
                                }
                                // Try image paste first
                                const currentClipboardEntry = Cliphist.entries[0];
                                const cleanCliphistEntry = StringUtils.cleanCliphistEntry(currentClipboardEntry);
                                if (/^\d+\t\[\[.*binary data.*\d+x\d+.*\]\]$/.test(currentClipboardEntry)) {
                                    // First entry = currently copied entry = image?
                                    decodeImageAndAttachProc.handleEntry(currentClipboardEntry);
                                    event.accepted = true;
                                    return;
                                } else if (cleanCliphistEntry.startsWith("file://")) {
                                    // First entry = currently copied entry = image?
                                    const fileName = decodeURIComponent(cleanCliphistEntry);
                                    Ai.attachFile(fileName);
                                    event.accepted = true;
                                    return;
                                }
                                event.accepted = false; // No image, let text pasting proceed
                            } else if (event.key === Qt.Key_Escape) {
                                // Esc to detach file
                                if (Ai.pendingFilePath.length > 0) {
                                    Ai.attachFile("");
                                    event.accepted = true;
                                } else {
                                    event.accepted = false;
                                }
                            }
                        }
                    }
                }
                IconButton { // Send button (caelestia4: Caelestia filled round button)
                    id: sendButton
                    visible: !root.acpMode // caelestia4: the agent's button is the next one
                    Layout.alignment: Qt.AlignBottom
                    Layout.rightMargin: CC.Tokens.padding.small
                    Layout.bottomMargin: CC.Tokens.padding.extraSmall
                    isRound: true
                    // caelestia4: while a reply or a command runs, this is the Stop button
                    icon: Ai.busy ? "stop" : "arrow_upward"
                    disabled: !Ai.busy && messageInputField.text.length === 0
                    onClicked: {
                        if (Ai.busy) {
                            Ai.stopTurn();
                            return;
                        }
                        const inputText = messageInputField.text;
                        if (root.handleInput(inputText))
                            messageInputField.clear();
                    }
                }
                IconButton { // caelestia4: Send, and Stop while the agent works (AcpClient)
                    id: acpSendButton
                    visible: root.acpMode
                    Layout.alignment: Qt.AlignBottom
                    Layout.rightMargin: CC.Tokens.padding.small
                    Layout.bottomMargin: CC.Tokens.padding.extraSmall
                    isRound: true
                    icon: root.acpMode && AcpClient.busy ? "stop" : "arrow_upward"
                    disabled: !(root.acpMode && AcpClient.busy) && messageInputField.text.length === 0
                    onClicked: {
                        if (AcpClient.busy) {
                            AcpClient.stopTurn();
                            return;
                        }
                        const inputText = messageInputField.text;
                        if (root.handleInput(inputText))
                            messageInputField.clear();
                    }
                }
            }

            RowLayout { // Controls
                id: commandButtonsRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 5
                anchors.leftMargin: 10
                anchors.rightMargin: 5
                spacing: 4

                property var commandsShown: [
                    {
                        name: "",
                        sendDirectly: false,
                        dontAddSpace: true
                    },
                    {
                        name: "clear",
                        sendDirectly: true
                    },
                ]

                ApiInputBoxIndicator { // caelestia4: the backend; a click switches it
                    icon: root.acpMode ? "terminal" : "neurology"
                    text: root.acpMode ? Translation.tr("Agent") : Translation.tr("Built-in")
                    tooltipText: Translation.tr("Built-in assistant or a coding agent (ACP)\nClick to switch, or %1backend builtin|acp").arg(root.commandPrefix)
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.setBackend(root.acpMode ? "builtin" : "acp")
                    }
                }

                ApiInputBoxIndicator { // caelestia4: the agent, its mode and its model
                    visible: root.acpMode
                    Layout.fillWidth: true
                    Layout.maximumWidth: implicitWidth
                    icon: "smart_toy"
                    text: root.acpMode ? AcpClient.agentName : ""
                    tooltipText: Translation.tr("Agent\nPick it with %1agent NAME").arg(root.commandPrefix)
                }

                ApiInputBoxIndicator {
                    visible: root.acpMode && AcpClient.currentModeName !== ""
                    Layout.fillWidth: true
                    Layout.maximumWidth: implicitWidth
                    icon: "shield"
                    text: root.acpMode ? AcpClient.currentModeName : ""
                    tooltipText: Translation.tr("How the agent asks before acting\nChange it with %1mode MODE").arg(root.commandPrefix)
                }

                ApiInputBoxIndicator {
                    visible: root.acpMode && AcpClient.currentModelName !== ""
                    Layout.fillWidth: true
                    Layout.maximumWidth: implicitWidth
                    icon: "api"
                    text: root.acpMode ? AcpClient.currentModelName : ""
                    tooltipText: Translation.tr("The agent's model\nChange it with %1model MODEL").arg(root.commandPrefix)
                }

                ApiInputBoxIndicator {
                    // Model indicator
                    visible: !root.acpMode // caelestia4
                    Layout.fillWidth: true // caelestia4: shrink + elide when the row is full
                    Layout.maximumWidth: implicitWidth
                    icon: "api"
                    text: Ai.getModel().name
                    tooltipText: Translation.tr("Current model: %1\nSet it with %2model MODEL").arg(Ai.getModel().name).arg(root.commandPrefix)
                }

                ApiInputBoxIndicator {
                    // Tool indicator
                    visible: !root.acpMode // caelestia4
                    icon: "service_toolbox"
                    text: Ai.currentTool.charAt(0).toUpperCase() + Ai.currentTool.slice(1)
                    tooltipText: Translation.tr("Current tool: %1\nSet it with %2tool TOOL").arg(Ai.currentTool).arg(root.commandPrefix)
                }

                Item {
                    Layout.fillWidth: true
                }

                RowLayout {
                    // Command buttons (caelestia4: Caelestia chips)
                    spacing: CC.Tokens.spacing.extraSmall

                    Repeater {
                        // Command buttons
                        model: commandButtonsRow.commandsShown
                        delegate: ApiCommandButton {
                            property string commandRepresentation: `${root.commandPrefix}${modelData.name}`
                            buttonText: commandRepresentation
                            downAction: () => {
                                if (modelData.sendDirectly) {
                                    root.handleInput(commandRepresentation);
                                } else {
                                    messageInputField.text = commandRepresentation + (modelData.dontAddSpace ? "" : " ");
                                    messageInputField.cursorPosition = messageInputField.text.length;
                                    messageInputField.forceActiveFocus();
                                }
                                if (modelData.name === "clear") {
                                    messageInputField.text = "";
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
