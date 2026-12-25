//@ pragma UseQApplication
// caelestia4: KeybindBridge.qml's Phase 3 shortcuts and its `assistant` IPC target, run for real against stub
// services (stubs/; run.sh). Each shortcut is fired as Hyprland would: its onPressed function, its released signal.
// Then run.sh calls the IPC target through qs ipc on this test instance and ends with `test finish`
import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.modules.caelestia
import qs.modules.caelestia.adapters
import qs.services
import qs.services.acp
import qs.services.team
import qs.modules.end4pc as E4PC
import Caelestia // the stub Toaster (stubs-imports)

ShellRoot {
    id: root

    property int fails: 0
    property int step: 0
    property var steps: []
    property var dictBefore: []

    function check(cond, name) {
        if (cond) {
            console.log("PASS " + name);
        } else {
            root.fails += 1;
            console.log("FAIL " + name);
        }
    }

    function shortcut(name) {
        return kb.agentShortcuts[name] ?? null;
    }
    // A GlobalShortcut's pressed signal can't be emitted from QML (its `pressed` property hides it), so a press calls
    // the function its onPressed calls (tools/tests/agent-binds pins that each onPressed calls exactly this one); a
    // release is the real released signal
    readonly property var onPressedCalls: ({
            "assistantAgent": "openAgent",
            "assistantTerminal": "terminalHandoff",
            "assistantDictate": "dictatePressed",
            "assistantSelection": "askSelection",
            "agentPanic": "panicKey"
        })
    function press(name) {
        kb[root.onPressedCalls[name]]();
    }
    function release(name) {
        shortcut(name).released();
    }
    function resetState() {
        ShellState.state.assistant = false;
        GlobalStates.assistantDetached = false;
        GlobalStates.sidebarLeftOpen = false;
        ShellState.inputExists = false;
        ShellState.focusCalls = 0;
        AcpClient.calls = [];
        AcpClient.lines = [];
        Ai.lines = [];
        Dictation.calls = [];
        SelectionAsk.calls = [];
        Toaster.toasts = [];
        AssistantHandoff.staged = null;
        TeamController.page = "chat";
    }

    KeybindBridge {
        id: kb
    }

    Timer {
        id: runner
        interval: 50
        onTriggered: {
            if (root.step >= root.steps.length) {
                console.log("READY-IPC");
                return;
            }
            const s = root.steps[root.step];
            root.step += 1;
            const wait = s();
            runner.interval = typeof wait === "number" ? wait : 50;
            runner.restart();
        }
    }

    Component.onCompleted: {
        root.steps = [
            () => {
                root.check(TeamController.initialized, "Review cleanup initializes before the drawer opens");
                for (const name of ["assistantAgent", "assistantTerminal", "assistantDictate", "assistantSelection",
                                    "agentPanic"])
                    root.check(root.shortcut(name) !== null, "the shortcut " + name + " is registered");
                root.check(root.shortcut("assistantDictate").description !== "", "the shortcuts have a description");
            },
            // Super+J and its aliases go to the bar that is up: Caelestia's (ScreenState.barHidden) or, while
            // End4PcState.barActive, the preset's end-4 bar on the focused screen (End4PcState), never both
            () => {
                E4PC.End4PcState.barActive = false;
                E4PC.End4PcState.calls = [];
                ShellState.state.barHidden = false;
                kb.barHidden("toggle");
                root.check(ShellState.state.barHidden === true && E4PC.End4PcState.calls.length === 0,
                    "Super+J with the Caelestia bar: barHidden toggles, the end-4 bar is not touched");
                kb.barHidden(false);
                root.check(ShellState.state.barHidden === false, "barOpen with the Caelestia bar: shown");
                E4PC.End4PcState.barActive = true;
                kb.barHidden("toggle");
                kb.barHidden(true);
                kb.barHidden(false);
                root.check(ShellState.state.barHidden === false
                    && JSON.stringify(E4PC.End4PcState.calls) === JSON.stringify(["toggle", true, false]),
                    "Super+J / barClose / barOpen with the end-4 bar: its focused screen, barHidden untouched");
                E4PC.End4PcState.barActive = false;
                E4PC.End4PcState.calls = [];
            },
            // Super+Ctrl+A: the agent backend, kept; the drawer opens; the input gets the focus once it exists
            () => {
                root.resetState();
                Config.options.ai.backend = "builtin";
                root.press("assistantAgent");
                root.check(Config.options.ai.backend === "acp", "Super+Ctrl+A: ai.backend becomes acp");
                root.check(ShellState.state.assistant === true, "Super+Ctrl+A: the assistant drawer opens");
                root.check(GlobalStates.sidebarLeftOpen === true, "Super+Ctrl+A: sidebarLeftOpen follows the drawer");
                ShellState.inputExists = true;
                return 300;
            },
            () => {
                root.check(ShellState.focusCalls === 1, "Super+Ctrl+A: the chat input is focused, once");
                root.check(AcpClient.calls.length === 0 && Dictation.calls.length === 0,
                           "Super+Ctrl+A: starts nothing itself (the sidebar starts the agent)");
                // Pressed again with the drawer open: it stays open, acp stays, the input is focused again
                root.press("assistantAgent");
                return 300;
            },
            () => {
                root.check(ShellState.state.assistant === true && Config.options.ai.backend === "acp",
                           "Super+Ctrl+A again: still open, still acp (not a toggle)");
                root.check(ShellState.focusCalls === 2, "Super+Ctrl+A again: the input is focused again");
                // No input to find: the retries end, nothing breaks
                root.resetState();
                root.press("assistantAgent");
                return 1500;
            },
            () => {
                root.check(ShellState.focusCalls === 0 && ShellState.state.assistant === true,
                           "Super+Ctrl+A with no input to find: the drawer opens, the retries end");
                // Detached: the window is shown instead of the drawer
                root.resetState();
                GlobalStates.assistantDetached = true;
                GlobalStates.sidebarLeftOpen = false;
                root.press("assistantAgent");
                root.check(GlobalStates.sidebarLeftOpen === true, "Super+Ctrl+A detached: the window opens");
                return 1200;
            },
            // Super+Ctrl+Shift+A: the hand-off; a refusal opens the sidebar so its line is seen
            () => {
                root.resetState();
                AcpClient.handoffAnswer = true;
                root.press("assistantTerminal");
                root.check(JSON.stringify(AcpClient.calls) === '["handOffToTerminal"]',
                           "Super+Ctrl+Shift+A: AcpClient.handOffToTerminal()");
                root.check(ShellState.state.assistant === false,
                           "Super+Ctrl+Shift+A, handed off: the sidebar stays shut");
                AcpClient.handoffAnswer = false;
                root.press("assistantTerminal");
                root.check(AcpClient.calls.length === 2 && ShellState.state.assistant === true,
                           "Super+Ctrl+Shift+A, refused or asking to confirm: the sidebar opens");
                root.check(Dictation.calls.length === 0 && Config.options.ai.backend === "acp",
                           "Super+Ctrl+Shift+A: nothing else");
            },
            // Super+Ctrl+D with dictation off: nothing runs, the line in the chat of the backend shown
            () => {
                root.resetState();
                Dictation.enabled = false;
                Config.options.ai.backend = "acp";
                root.press("assistantDictate");
                root.release("assistantDictate");
                root.check(Dictation.calls.length === 0, "Super+Ctrl+D, dictation off: nothing runs");
                root.check(ShellState.state.assistant === true, "Super+Ctrl+D, dictation off: the sidebar opens");
                root.check(JSON.stringify(AcpClient.lines) === '["interface: Dictation is off: Nexus › Assistant"]'
                           && Ai.lines.length === 0, "Super+Ctrl+D, dictation off: the line in the agent's chat");
                root.resetState();
                Config.options.ai.backend = "builtin";
                root.press("assistantDictate");
                root.check(JSON.stringify(Ai.lines) === '["interface: Dictation is off: Nexus › Assistant"]'
                           && AcpClient.lines.length === 0 && Dictation.calls.length === 0,
                           "Super+Ctrl+D, dictation off: the line in the built-in assistant's chat");
            },
            // On: toggle at each press, the release does nothing
            () => {
                root.resetState();
                Dictation.enabled = true;
                Config.options.ai.dictation.holdToTalk = false;
                root.press("assistantDictate");
                root.check(ShellState.state.assistant === true, "Super+Ctrl+D: the sidebar opens");
                root.release("assistantDictate");
                root.press("assistantDictate");
                root.release("assistantDictate");
                root.check(JSON.stringify(Dictation.calls) === '["toggle","toggle"]',
                           "Super+Ctrl+D: toggle on each press, nothing on release");
                root.check(AcpClient.lines.length === 0 && Ai.lines.length === 0, "Super+Ctrl+D on: no line");
            },
            // Hold to talk: start on the press, stop on the release
            () => {
                root.resetState();
                Config.options.ai.dictation.holdToTalk = true;
                root.press("assistantDictate");
                root.check(JSON.stringify(Dictation.calls) === '["start"]', "hold to talk: the press starts");
                root.release("assistantDictate");
                root.check(JSON.stringify(Dictation.calls) === '["start","stop"]', "hold to talk: the release stops");
                // Turned off while held: the release stops nothing
                root.resetState();
                root.press("assistantDictate");
                Dictation.enabled = false;
                root.release("assistantDictate");
                root.check(JSON.stringify(Dictation.calls) === '["start"]', "hold to talk, turned off: no stop call");
                Config.options.ai.dictation.holdToTalk = false;
            },
            // The panic key: panic(false), with the sidebar left as it is
            () => {
                root.resetState();
                root.press("agentPanic");
                root.check(JSON.stringify(AcpClient.calls) === '["panic(false)"]',
                           "Super+Shift+Esc: AcpClient.panic(false) (the exec twin runs the script)");
                root.check(ShellState.state.assistant === false, "Super+Shift+Esc: the sidebar stays shut");
                root.check(Dictation.calls.length === 0, "Super+Shift+Esc: dictation untouched");
            },
            // A staged hand-off opens the sidebar
            () => {
                root.resetState();
                AssistantHandoff.openRequested();
                root.check(ShellState.state.assistant === true, "a staged hand-off opens the sidebar");
                root.check(AcpClient.calls.length === 0 && Dictation.calls.length === 0,
                           "a staged hand-off: nothing else");
            },
            // Super+Ctrl+E: the selection is asked for with the focused window's class; the sidebar opens only once
            // the text is staged, on the chat; a failure is a toast
            () => {
                root.resetState();
                HyprlandData.windowList = [{ "class": "kitty", "focusHistoryID": 1 },
                    { "class": "firefox", "focusHistoryID": 0 }];
                HyprlandData.activeClass = "org.keepassxc.KeePassXC";
                root.press("assistantSelection");
                HyprlandData.activeClass = "";
                root.press("assistantSelection");
                HyprlandData.windowList = [];
                root.press("assistantSelection");
                root.check(JSON.stringify(SelectionAsk.calls) === '["org.keepassxc.KeePassXC","firefox",""]',
                           "Super+Ctrl+E: SelectionAsk.ask() with the focused window's class, else the last one's: "
                           + JSON.stringify(SelectionAsk.calls));
                root.check(ShellState.state.assistant === false && Toaster.toasts.length === 0,
                           "Super+Ctrl+E: the sidebar stays shut until there is a text");
                TeamController.page = "reviews";
                AssistantHandoff.staged = { "reason": "selection" };
                AssistantHandoff.openRequested();
                root.check(ShellState.state.assistant === true && TeamController.page === "chat",
                           "a staged selection opens the sidebar, on the chat instead of the review requests");
                root.resetState();
                TeamController.page = "reviews";
                AssistantHandoff.staged = { "reason": "notification" };
                AssistantHandoff.openRequested();
                root.check(ShellState.state.assistant === true && TeamController.page === "reviews",
                           "a staged notification leaves the review requests in front");
                root.resetState();
                for (const why of ["empty", "blocked", "password", "long", "error"])
                    SelectionAsk.failed(why);
                const titles = Toaster.toasts.map(t => t.title);
                root.check(titles.length === 5 && new Set(titles).size === 5 && titles[0] === "No text is selected"
                           && ShellState.state.assistant === false,
                           "nothing came: a toast says why, the sidebar stays shut: " + JSON.stringify(titles));
            },
            // policies.ai 0 (no AI): every agent key and a staged hand-off do nothing, ai.backend is never written;
            // the panic key still works
            () => {
                root.resetState();
                Config.options.ai.backend = "builtin";
                Dictation.enabled = true;
                Config.options.ai.dictation.enabled = true;
                Config.options.policies.ai = 0;
                root.check(JSON.stringify(Dictation.calls) === '["cancel"]',
                           "AI turned off with dictation on: a dictation into the assistant is cancelled");
                root.resetState();
                ShellState.inputExists = true;
                root.press("assistantAgent");
                root.check(Config.options.ai.backend === "builtin", "AI off: Super+Ctrl+A does not write ai.backend");
                AcpClient.handoffAnswer = false;
                root.press("assistantTerminal");
                for (const hold of [false, true]) {
                    Config.options.ai.dictation.holdToTalk = hold;
                    root.press("assistantDictate");
                    root.release("assistantDictate");
                }
                Config.options.ai.dictation.holdToTalk = false;
                root.press("assistantSelection");
                root.check(SelectionAsk.calls.length === 0, "AI off: Super+Ctrl+E asks for nothing");
                AssistantHandoff.openRequested();
                root.check(ShellState.state.assistant === false && GlobalStates.sidebarLeftOpen === false,
                           "AI off: the agent keys and a staged hand-off leave the sidebar shut");
                root.check(AcpClient.calls.length === 0 && Dictation.calls.length === 0
                           && AcpClient.lines.length === 0 && Ai.lines.length === 0,
                           "AI off: no agent, terminal or dictation call, no chat line");
                root.press("agentPanic");
                root.check(JSON.stringify(AcpClient.calls) === '["panic(false)"]', "AI off: the panic key still works");
                return 1200;
            },
            () => {
                root.check(ShellState.focusCalls === 0, "AI off: no focus retries");
                // Back on: the keys work again at once
                Config.options.policies.ai = 2;
                root.resetState();
                root.check(Dictation.calls.length === 0, "AI turned on: dictation untouched");
                root.press("assistantAgent");
                root.check(Config.options.ai.backend === "acp" && ShellState.state.assistant === true,
                           "AI on again (local only): Super+Ctrl+A opens the agent");
                Config.options.ai.dictation.enabled = false;
                Dictation.enabled = false;
                // For the IPC part (run.sh): a closed drawer, the built-in backend
                root.resetState();
                Config.options.ai.backend = "builtin";
            }
        ];
        runner.start();
    }

    // run.sh, after its qs ipc calls: assistant panic, then agent, then dictate and terminal (both refused); then
    // aiOff, assistant agent and panic again with policies.ai 0, then finish
    IpcHandler {
        target: "test"

        property string callsBefore: ""

        function reviewsStart(): void {
            root.check(JSON.stringify(AcpClient.calls) === '["panic(true)"]',
                       "IPC assistant panic: AcpClient.panic(true), once (no exec twin comes with IPC)");
            root.check(ShellState.state.assistant === true && Config.options.ai.backend === "acp",
                       "IPC assistant agent: the agent opens");
            root.check(Dictation.calls.length === 0, "IPC: no dictation call reached the service");
            root.resetState();
            Config.options.ai.backend = "builtin";
            callsBefore = JSON.stringify(AcpClient.calls);
            TeamController.allowed = false;
            TeamController.page = "chat";
        }
        function reviewsOff(): void {
            root.check(TeamController.calls.length === 1 && TeamController.page === "chat" && ShellState.state.assistant === false,
                       "IPC assistant reviews with Review off: nothing opens");
            TeamController.allowed = true;
        }
        function reviewsOn(): void {
            root.check(TeamController.page === "reviews" && ShellState.state.assistant === true,
                       "IPC assistant reviews: the page is the request list and the drawer is open");
            root.check(Config.options.ai.backend === "builtin" && JSON.stringify(AcpClient.calls) === callsBefore && Dictation.calls.length === 0,
                       "IPC assistant reviews: no backend change, no agent call, no dictation call");
        }
        function aiOff(): void {
            root.resetState();
            TeamController.page = "chat";
            TeamController.calls = [];
            Config.options.ai.backend = "builtin";
            Config.options.policies.ai = 0;
        }
        function finish(): void {
            root.check(ShellState.state.assistant === false && Config.options.ai.backend === "builtin",
                       "IPC assistant agent with AI off: nothing opens, ai.backend not written");
            root.check(TeamController.calls.length === 0 && TeamController.page === "chat",
                       "IPC assistant reviews with AI off: not even asked");
            root.check(JSON.stringify(AcpClient.calls) === '["panic(true)"]',
                       "IPC assistant panic with AI off: still runs");
            console.log("LOOP DONE fails=" + root.fails);
            Qt.quit();
        }
    }
}
