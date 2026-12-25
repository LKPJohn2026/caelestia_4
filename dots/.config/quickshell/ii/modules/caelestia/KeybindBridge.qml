// caelestia4: makes end-4's existing Hyprland keybinds open the Caelestia drawers.
// end-4's keys call Quickshell global shortcuts (appid "quickshell") that are normally registered by
// ii panels. In the caelestia family those ii panels are not loaded, so the same names are
// registered here and routed to Caelestia's per-screen drawer state.
//   Ctrl+Alt+Delete  sessionToggle      -> session menu (while a preset's dynamic island is on the focused screen: the
//                    island's session strip, as end-4-pC's session shortcut opened it; End4PcState.setFocusedIslandSession)
//   Super+N          sidebarRightToggle -> notification sidebar
//   Super+M          mediaControlsToggle -> dashboard (media lives there); while a preset's end-4 bar is up the
//                    dashboard never opens and this expands the dynamic island instead (End4PcState.barActive,
//                    setFocusedIslandExpanded)
//   Super (tap)      searchToggleRelease (+Interrupt) -> Caelestia launcher (merged with end-4 search)
//   Super+V / Super+.  overviewClipboardToggle / overviewEmojiToggle -> launcher pre-filled with ";" / ":"
//   Super+A/B/O      sidebarLeftToggle(+Open/Close/ToggleDetach) -> Assistant drawer (end-4 AI / translator)
//   Super+J          barToggle -> hide/show the bar on the focused screen (ScreenState.barHidden, or the preset's
//                    end-4 bar through End4PcState while End4PcState.barActive)
//   Super+Ctrl+A / Super+Ctrl+Shift+A / Super+Ctrl+D / Super+Shift+Esc  assistantAgent / assistantTerminal /
//                    assistantDictate / agentPanic -> the agent, its terminal hand-off, dictation, the panic key
//   Super+Ctrl+E     assistantSelection -> the text selected in any window, in the assistant's input
// Alt+Tab (workspaces) is overview/Overview.qml, Super+Tab (windows) windowSwitcher/WindowSwitcher.qml. Cheatsheet, region tools, left sidebar, lock… are the
// end-4 modules the family loads as-is.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Caelestia
import qs // caelestia4: keep
import qs.modules.common as E4C // caelestia4: keep
import qs.services as E4S // caelestia4: keep (Ai, Dictation, AssistantHandoff, SelectionAsk, HyprlandData, Translation)
import qs.services.acp as E4Acp // caelestia4: keep (AcpClient)
import qs.services.team as E4Team // caelestia4: keep (TeamController: the Assistant's page)
import qs.modules.caelestia.adapters
import qs.modules.end4pc as E4PC // caelestia4: keep (which bar is up, Super+J on the preset's end-4 bar, Super+M and Ctrl+Alt+Delete on its island)

Scope {
    id: root

    Component.onCompleted: E4Team.TeamController.initialize()

    // Open/close the Caelestia launcher on the focused screen. With a prefix, (re)open it pre-filled
    // (e.g. ";" clipboard); pressing the same key again while showing that prefix closes it.
    function launcher(prefix: var): void {
        const s = ShellState.forActive();
        if (!s)
            return;
        if (prefix === undefined) {
            s.launcher = !s.launcher;
            return;
        }
        const field = ShellState.componentsForActive()?.find("launcherSearch");
        if (s.launcher && field && field.text === prefix) {
            s.launcher = false;
            return;
        }
        s.launcher = true;
        prefillTimer.prefix = prefix;
        prefillTimer.tries = 0;
        prefillTimer.restart();
    }

    // The launcher's search field only exists once the drawer has opened, so retry briefly
    Timer {
        id: prefillTimer

        property string prefix
        property int tries

        interval: 25
        repeat: true
        onTriggered: {
            const field = ShellState.componentsForActive()?.find("launcherSearch");
            if (field) {
                field.text = prefix;
                field.forceActiveFocus();
                stop();
            } else if (++tries > 40) {
                stop();
            }
        }
    }

    GlobalShortcut {
        name: "searchToggle"
        description: "Toggles search on press"
        onPressed: root.launcher(undefined)
    }

    GlobalShortcut {
        name: "searchToggleRelease"
        description: "Toggles search on release"
        // keybinds.lua binds this on release only; GlobalStates' workspaceNumber re-arms it when Super goes down
        onReleased: {
            if (!GlobalStates.superReleaseMightTrigger) {
                GlobalStates.superReleaseMightTrigger = true;
                return;
            }
            root.launcher(undefined);
        }
    }

    GlobalShortcut {
        name: "searchToggleReleaseInterrupt"
        description: "Interrupts possibility of search being toggled on release"
        onPressed: GlobalStates.superReleaseMightTrigger = false
    }

    GlobalShortcut {
        name: "overviewClipboardToggle"
        description: "Toggle clipboard query in the launcher"
        onPressed: root.launcher(E4C.Config.options.search.prefix.clipboard)
    }

    GlobalShortcut {
        name: "overviewEmojiToggle"
        description: "Toggle emoji query in the launcher"
        onPressed: root.launcher(E4C.Config.options.search.prefix.emojis)
    }

    function setDrawer(name: string, value: var): void {
        const s = ShellState.forActive();
        if (!s)
            return;
        s[name] = value === "toggle" ? !s[name] : value;
    }

    // Super+J, barOpen/barClose and the "bar" IPC: hide/show the bar on the focused screen. hidden: true, false or
    // "toggle". These names are registered here only: the end-4 bar has no IpcHandler or shortcuts of its own, so
    // whichever bar is up (End4PcState.barActive, the one switch) gets them.
    //  - Caelestia's bar: ScreenState.barHidden, like its non-persistent bar (only the frame edge; hovering the edge
    //    still reveals it).
    //  - the preset's end-4 bar: unloaded on that screen only (End4PcState's per-screen set, critique E4).
    function barHidden(hidden: var): void {
        if (E4PC.End4PcState.barActive)
            E4PC.End4PcState.setFocusedBarHidden(hidden);
        else
            root.setDrawer("barHidden", hidden);
    }

    GlobalShortcut {
        name: "barToggle"
        description: "Toggles the bar"
        onPressed: root.barHidden("toggle")
    }

    // Ctrl+Alt+Delete, sessionOpen/sessionClose and the "session" IPC. value: true, false or "toggle".
    //  - Caelestia's session drawer, as always; and whenever it is already open on the focused screen (so the same key
    //    closes what the power button opened).
    //  - While a preset's dynamic island is on the focused screen: the island's session strip (Lock, Sleep, Reboot,
    //    Shutdown), the way end-4-pC's session shortcut opened its island's strip (its SessionScreen.qml). End4PcState
    //    answers false when there is no island there (no end-4 bar, a vertical one, Super+J, a fullscreen window), and
    //    the drawer takes it.
    function session(value: var): void {
        if (ShellState.forActive()?.session !== true && E4PC.End4PcState.setFocusedIslandSession(value))
            return;
        root.setDrawer("session", value);
    }

    GlobalShortcut {
        name: "sessionToggle"
        description: "Toggles session screen on press"
        onPressed: root.session("toggle")
    }

    GlobalShortcut {
        name: "sessionOpen"
        description: "Opens session screen on press"
        onPressed: root.session(true)
    }

    GlobalShortcut {
        name: "sessionClose"
        description: "Closes session screen on press"
        onPressed: root.session(false)
    }

    GlobalShortcut {
        name: "sidebarRightToggle"
        description: "Toggles right sidebar on press"
        onPressed: root.setDrawer("sidebar", "toggle")
    }

    GlobalShortcut {
        name: "sidebarRightOpen"
        description: "Opens right sidebar on press"
        onPressed: root.setDrawer("sidebar", true)
    }

    GlobalShortcut {
        name: "sidebarRightClose"
        description: "Closes right sidebar on press"
        onPressed: root.setDrawer("sidebar", false)
    }

    // Super+M, mediaControlsOpen/mediaControlsClose and the "mediaControls" IPC. value: true, false or "toggle".
    // The owner's rule (2026-12-21): while a preset's end-4 bar is up the Caelestia dashboard never opens, and these
    // open the dynamic island's expanded panel on the focused screen instead (on a vertical end-4 bar the same panel at
    // the top centre). Never the dashboard then, even when the island cannot open (a fullscreen window, Super+J).
    // With the Caelestia bar, the dashboard as always.
    function mediaControls(value: var): void {
        if (E4PC.End4PcState.barActive)
            E4PC.End4PcState.setFocusedIslandExpanded(value);
        else
            root.setDrawer("dashboard", value);
    }

    GlobalShortcut {
        name: "mediaControlsToggle"
        description: "Toggles media controls on press"
        onPressed: root.mediaControls("toggle")
    }

    GlobalShortcut {
        name: "mediaControlsOpen"
        description: "Opens media controls on press"
        onPressed: root.mediaControls(true)
    }

    GlobalShortcut {
        name: "mediaControlsClose"
        description: "Closes media controls on press"
        onPressed: root.mediaControls(false)
    }

    // ---- Assistant drawer (end-4 left sidebar content) ----
    // caelestia4: while detached (assistant/DetachedWindow.qml) these show / hide the window instead of the drawer
    function assistant(value: var): void {
        if (GlobalStates.assistantDetached)
            GlobalStates.sidebarLeftOpen = value === "toggle" ? !GlobalStates.sidebarLeftOpen : value;
        else
            root.setDrawer("assistant", value);
    }

    GlobalShortcut {
        name: "sidebarLeftToggle"
        description: "Toggles left sidebar on press"
        onPressed: root.assistant("toggle")
    }

    GlobalShortcut {
        name: "sidebarLeftOpen"
        description: "Opens left sidebar on press"
        onPressed: root.assistant(true)
    }

    GlobalShortcut {
        name: "sidebarLeftClose"
        description: "Closes left sidebar on press"
        onPressed: root.assistant(false)
    }

    GlobalShortcut {
        name: "sidebarLeftToggleDetach"
        description: "Detach the Assistant into a window / attach it back to its drawer"
        onPressed: GlobalStates.assistantDetached = !GlobalStates.assistantDetached
    }

    // end-4's AI chat closes "the sidebar" by setting GlobalStates.sidebarLeftOpen = false (e.g. after opening
    // a link). Keep that flag in sync with the Assistant drawer on the focused screen. While detached the flag
    // belongs to the window, so the drawer is left alone.
    Connections {
        function onSidebarLeftOpenChanged(): void {
            if (GlobalStates.assistantDetached)
                return;
            const s = ShellState.forActive();
            if (s && s.assistant !== GlobalStates.sidebarLeftOpen)
                s.assistant = GlobalStates.sidebarLeftOpen;
        }

        // Detach: close the drawer and show the window. Attach: close the window, open the drawer here.
        function onAssistantDetachedChanged(): void {
            const s = ShellState.forActive();
            if (GlobalStates.assistantDetached) {
                if (s)
                    s.assistant = false;
                GlobalStates.sidebarLeftOpen = true;
            } else {
                GlobalStates.sidebarLeftOpen = true;
                if (s)
                    s.assistant = true;
            }
        }

        target: GlobalStates
    }

    Connections {
        function onAssistantChanged(): void {
            if (GlobalStates.assistantDetached)
                return;
            const s = ShellState.forActive();
            if (s && GlobalStates.sidebarLeftOpen !== s.assistant)
                GlobalStates.sidebarLeftOpen = s.assistant;
        }

        target: ShellState.forActive()
        ignoreUnknownSignals: true
    }

    // ---- The agent (Phase 3) ----
    // caelestia4: while policies.ai is 0 (no AI: the sidebar has no chat) the agent keys, `qs ipc call assistant agent`
    // and a staged hand-off do nothing, and never write ai.backend. Only the panic key works: stopping is always allowed
    readonly property bool aiAllowed: (E4C.Config.options?.policies?.ai ?? 1) !== 0

    // AI turned off while dictating into the assistant: there is no input left to take the text, so it is cancelled
    // (cancel() leaves a recording it did not start alone, and does nothing when idle)
    onAiAllowedChanged: {
        if (!root.aiAllowed && (E4C.Config.options.ai.dictation?.enabled ?? false))
            E4S.Dictation.cancel();
    }

    // caelestia4: Super+Ctrl+A opens the assistant on the agent backend, and keeps it there (ai.backend, as /backend
    // acp does; AiChat starts the agent when its backend becomes acp). The input gets the focus
    // caelestia4: open the Assistant on the review request list (assistant/ReviewList.qml), also with the bar hidden
    // (`qs ipc call assistant reviews`). The page is set before the drawer opens, so the chat pages are not made by
    // this: no agent starts, and a staged hand-off or a dictated text stays where it is. Does nothing with the AI or
    // Review off (TeamController.showReviews refuses)
    function openReviews(): void {
        if (!root.aiAllowed)
            return;
        if (!E4Team.TeamController.showReviews())
            return;
        root.assistant(true);
    }

    function openAgent(): void {
        if (!root.aiAllowed)
            return;
        if (E4C.Config.options.ai.backend !== "acp")
            E4C.Config.options.ai.backend = "acp";
        root.assistant(true);
        focusTimer.tries = 0;
        focusTimer.restart();
    }

    // The input exists once the drawer has opened (AiChat's messageInputField, objectName "assistantChatInput"). A
    // drawer that was closed focuses it on its own (Wrapper.qml), so a miss only matters when it was open already
    Timer {
        id: focusTimer

        property int tries

        interval: 25
        repeat: true
        onTriggered: {
            const field = ShellState.componentsForActive()?.find("assistantChatInput");
            if (field) {
                field.forceActiveFocus();
                stop();
            } else if (++tries > 40) {
                stop();
            }
        }
    }

    // A line in the assistant's chat, on the backend it shows
    function chatLine(text: string): void {
        const chat = E4C.Config.options.ai.backend === "acp" ? E4Acp.AcpClient : E4S.Ai;
        chat.addMessage(text, chat.interfaceRole);
    }

    // Super+Ctrl+Shift+A: the agent's session goes on in a terminal (AcpClient.handOffToTerminal). Every refusal, and
    // the confirm step for a chat holding outside text, is a line in the chat: the sidebar opens so it is seen. The
    // bind never confirms that step (true): /terminal in the chat does
    function terminalHandoff(): void {
        if (!root.aiAllowed)
            return;
        if (!E4Acp.AcpClient.handOffToTerminal(true))
            root.assistant(true);
    }

    // Super+Ctrl+D: dictation into the assistant's input (services/Dictation.qml; the sidebar puts the text in the
    // input, never sends it). Off in Nexus: nothing runs, and the sidebar says so. Toggle on each press, or with
    // ai.dictation.holdToTalk: start on the press, stop on the release
    function dictatePressed(): void {
        if (!root.aiAllowed)
            return;
        root.assistant(true);
        if (!E4S.Dictation.enabled) {
            root.chatLine(E4S.Translation.tr("Dictation is off: Nexus › Assistant"));
            return;
        }
        if (E4C.Config.options.ai.dictation?.holdToTalk ?? false)
            E4S.Dictation.start();
        else
            E4S.Dictation.toggle();
    }

    // With AI off there is nothing to stop: turning it off cancelled the dictation (onAiAllowedChanged)
    function dictateReleased(): void {
        if (root.aiAllowed && E4S.Dictation.enabled && (E4C.Config.options.ai.dictation?.holdToTalk ?? false))
            E4S.Dictation.stop();
    }

    // Super+Ctrl+E: the text selected in any window into the assistant's input (services/SelectionAsk.qml; the sidebar
    // opens once it is staged, below). The focused window's class is for the apps whose text is left alone: the last
    // event's, which is there before the list of windows is read again; with the keyboard in a panel of the shell, the
    // window that had it last
    function askSelection(): void {
        if (!root.aiAllowed)
            return;
        const data = E4S.HyprlandData;
        E4S.SelectionAsk.ask(data.activeClass || (data.windowList.find(w => w.focusHistoryID === 0)?.class ?? ""));
    }

    // Nothing came: the sidebar stays as it is, and a toast says why
    Connections {
        function onFailed(why: string): void {
            if (why === "empty")
                Toaster.toast(E4S.Translation.tr("No text is selected"), E4S.Translation.tr("Select some text and press the key again. If it stays empty, turn on Middle-click paste in Nexus or copy the text and type /clipboard"), "text_select_start");
            else if (why === "blocked")
                Toaster.toast(E4S.Translation.tr("This window's text is not read"), E4S.Translation.tr("It is on the list of apps the assistant leaves alone"), "block");
            else if (why === "password")
                Toaster.toast(E4S.Translation.tr("The selected text is not read"), E4S.Translation.tr("Its app marks it as a password"), "password");
            else if (why === "long")
                Toaster.toast(E4S.Translation.tr("The selected text is too long to send"), "", "text_select_start", Toast.Warning);
            else
                Toaster.toast(E4S.Translation.tr("The selected text could not be read"), "", "text_select_start", Toast.Warning);
        }

        target: E4S.SelectionAsk
    }

    // The five shortcuts above, by name (tools/tests/agent-binds-loop fires them as Hyprland does)
    readonly property var agentShortcuts: ({
            "assistantAgent": agentShortcut,
            "assistantTerminal": terminalShortcut,
            "assistantDictate": dictateShortcut,
            "assistantSelection": selectionShortcut,
            "agentPanic": panicShortcut
        })

    // Super+Shift+Esc: works with the sidebar closed. false: the bind's exec twin runs agent-panic.py itself (two runs
    // would race and send two notifications)
    function panicKey(): void {
        E4Acp.AcpClient.panic(false);
    }

    GlobalShortcut {
        id: agentShortcut

        name: "assistantAgent"
        description: "Opens the assistant on the agent"
        onPressed: root.openAgent()
    }

    GlobalShortcut {
        id: terminalShortcut

        name: "assistantTerminal"
        description: "Continues the agent's session in a terminal"
        onPressed: root.terminalHandoff()
    }

    GlobalShortcut {
        id: dictateShortcut

        name: "assistantDictate"
        description: "Dictates into the assistant"
        onPressed: root.dictatePressed()
        onReleased: root.dictateReleased()
    }

    GlobalShortcut {
        id: selectionShortcut

        name: "assistantSelection"
        description: "Puts the selected text in the assistant's input"
        onPressed: root.askSelection()
    }

    GlobalShortcut {
        id: panicShortcut

        name: "agentPanic"
        description: "Stops the agent and its computer-use tools"
        onPressed: root.panicKey()
    }

    // A hand-off staged by a notification, a crash, /clipboard or the selection key opens the sidebar, where it is
    // pre-filled. The key asks for the chat, so it leaves the review requests; the others wait behind that page
    Connections {
        function onOpenRequested(): void {
            if (!root.aiAllowed)
                return;
            if (E4S.AssistantHandoff.staged?.reason === "selection")
                E4Team.TeamController.showChat();
            root.assistant(true);
        }

        target: E4S.AssistantHandoff
    }

    // `qs ipc call assistant agent|panic`. Only these two: any process of the user can call IPC, the agent's own Bash
    // included, so nothing here turns on the microphone, reads the selection or moves a session out of the sidebar's
    // rules (no dictate, selection or terminal). panic() also runs agent-panic.py: no exec twin comes with an IPC call
    IpcHandler {
        target: "assistant"

        function agent(): void {
            root.openAgent();
        }
        function panic(): void {
            E4Acp.AcpClient.panic(true);
        }
        function reviews(): void {
            root.openReviews();
        }
    }

    // ---------------------------------------------------------------- end-4 aliases (manual use / scripts)
    // caelestia4: names end-4's ii panels register that nothing in our configs calls, mapped to Caelestia so
    // existing habits and scripts (`qs -c ii ipc call sidebarRight toggle`, …) keep working.
    GlobalShortcut {
        name: "barOpen"
        description: "Shows the bar"
        onPressed: root.barHidden(false)
    }

    GlobalShortcut {
        name: "barClose"
        description: "Hides the bar"
        onPressed: root.barHidden(true)
    }

    GlobalShortcut {
        name: "osdVolumeTrigger"
        description: "Shows the volume OSD"
        onPressed: root.setDrawer("osd", true)
    }

    GlobalShortcut {
        name: "osdVolumeHide"
        description: "Hides the volume OSD"
        onPressed: root.setDrawer("osd", false)
    }

    // bar: the state is barHidden, so open = not hidden
    IpcHandler {
        target: "bar"

        function toggle(): void {
            root.barHidden("toggle");
        }
        function open(): void {
            root.barHidden(false);
        }
        function close(): void {
            root.barHidden(true);
        }
    }

    IpcHandler {
        target: "sidebarLeft"

        function toggle(): void {
            root.setDrawer("assistant", "toggle");
        }
        function open(): void {
            root.setDrawer("assistant", true);
        }
        function close(): void {
            root.setDrawer("assistant", false);
        }
    }

    IpcHandler {
        target: "sidebarRight"

        function toggle(): void {
            root.setDrawer("sidebar", "toggle");
        }
        function open(): void {
            root.setDrawer("sidebar", true);
        }
        function close(): void {
            root.setDrawer("sidebar", false);
        }
    }

    IpcHandler {
        target: "session"

        function toggle(): void {
            root.session("toggle");
        }
        function open(): void {
            root.session(true);
        }
        function close(): void {
            root.session(false);
        }
    }

    IpcHandler {
        target: "mediaControls"

        function toggle(): void {
            root.mediaControls("toggle");
        }
        function open(): void {
            root.mediaControls(true);
        }
        function close(): void {
            root.mediaControls(false);
        }
    }

    IpcHandler {
        target: "osdVolume"

        function trigger(): void {
            root.setDrawer("osd", true);
        }
        function hide(): void {
            root.setDrawer("osd", false);
        }
        function toggle(): void {
            root.setDrawer("osd", "toggle");
        }
    }
}
