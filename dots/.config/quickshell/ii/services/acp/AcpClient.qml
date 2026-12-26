pragma Singleton
pragma ComponentBehavior: Bound

import qs
import qs.modules.common.functions as CF
import qs.modules.common
import qs.services
import qs.services.ai
import qs.services.team
import Quickshell
import Quickshell.Io
import QtQuick
import "acp.js" as Acp
import "present.js" as Present
import "../ai/safety.js" as Safety
import "../ai/link.js" as Link // which message is the final answer to which question

/**
 * caelestia4: a coding agent (the Claude adapter first) as the sidebar's second backend, over the Agent Client
 * Protocol v1. Ai.qml stays the built-in mode; the sidebar picks one with ai.backend.
 * The protocol, the state of the session and its turn, permission requests and modes are in acp.js (pure, tested in
 * node); what runs and what is shown is in present.js. This file holds the process, the files and the messages.
 * - The agent runs under acp-relay.py (a cap on its line length, its own process group, ended when our end of the
 *   pipe closes), started lazily and stopped after 20 minutes with nothing from the user (the agent's own
 *   notifications don't count), with a line in the chat. Its session is loaded again on the next use. A prompt too
 *   long for the cap to carry back on that load is refused before it is sent.
 * - Nothing is approved without a click. The one automatic answer is a refusal: an execute request that matches one of
 *   the user's deny rules (command-rules.json, as the built-in assistant reads it).
 * - A session found in a mode that does not ask is moved out of it before any prompt (acp.js guardMode), or stopped;
 *   a turn running when the agent moves into one is stopped. No option that switches to such a mode is clickable.
 * - The AI policy (policies.ai) is asked again on each use, and a change of it stops an agent it no longer allows.
 * - Agent text is shown only as Markdown through MessageTextBlock (Untrusted.markdownSafe); what goes in a fence or a
 *   <think> block goes through Safety.breakFences. It is never a path we open, a command or a log line: the log
 *   holds method names, ids and sizes only (the agent's notifications carry the account's email and organisation).
 * - Computer use (Phase 3): a tool that drives the mouse or keyboard and ran without a request (acp.js breach) stops
 *   the agent and blocks those tools; such a request is refused at once while the screen is locked or the chat holds
 *   outside text; panic() (the panic key, IPC, the chip menu) stops it all, and panic.json tells agent-panic.py what
 *   to kill when the shell itself is stuck.
 */
Singleton {
    id: root

    readonly property string interfaceRole: "interface"
    property Component aiMessageComponent: AiMessageData {}

    // What the sidebar reads, as it reads Ai
    property var messageIDs: []
    property var messageByID: ({})
    property bool busy: false
    property string status: "off" // off, starting, ready, error
    readonly property bool ready: status === "ready"
    // Nexus chooses the initial destination. Keep the recipient of this chat
    // through startup, idle shutdown and retries until an explicit /agent.
    readonly property string defaultAgent: Config.options?.ai?.acp?.agent ?? ""
    property string selectedAgent: ""
    readonly property string agentName: selectedAgent || defaultAgent
    property bool needsSelection: false
    property var heldDraft: null
    onDefaultAgentChanged: root.holdQueuedDraft()

    function holdQueuedDraft() {
        if (!root.queuedText) return;
        root.heldDraft = { text: root.queuedText, reasons: root.pendingTaints.slice(), agent: root.agentName };
        root.queuedText = "";
        root.pendingTaints = [];
        root.syncState();
    }
    readonly property string modelId: "acp:" + root.agentName
    // An entry for AiMessage's header (the name; a Material symbol, as there is no icon file for an agent)
    readonly property var models: {
        const m = {};
        m[root.modelId] = { "name": root.agentName, "icon": "", "symbol": "terminal", "description": "" };
        return m;
    }
    property string sessionTitle: ""
    property string usageText: ""
    // The usage meter (present.js usageView): { pillText, level, tooltipLines }, and its tooltip as one text with the
    // reset times filled in. Nothing about usage is logged
    property var usageView: ({ "pillText": "", "level": "ok", "tooltipLines": [] })
    property string usageTooltip: ""
    property bool tainted: false
    property var taintReasons: []
    property var modes: [] // the safe ones only (acp.js safeModes)
    property string currentMode: ""
    property string currentModeName: ""
    property string currentModelName: ""
    property var commands: [] // the agent's slash commands: [{ name, description }]
    property var savedSessions: [] // this agent's entries of sessions.json
    property int permissionsVersion: 0
    property string stateSig: "" // bumped on each change, so pendingPermission() bindings read again

    // ---- words (Translation.tr here, so tools/i18n-missing.py sees them; present.js gets them as data)
    readonly property var kindWords: ({
        "read": Translation.tr("Reads"),
        "edit": Translation.tr("Edits a file"),
        "delete": Translation.tr("Deletes"),
        "move": Translation.tr("Moves or renames"),
        "search": Translation.tr("Searches"),
        "execute": Translation.tr("Runs a command"),
        "think": Translation.tr("Thinks"),
        "fetch": Translation.tr("Fetches from the web"),
        "switch_mode": Translation.tr("Changes its mode"),
        "other": Translation.tr("Uses a tool")
    })
    readonly property var statusWords: ({
        "pending": Translation.tr("waiting"),
        "in_progress": Translation.tr("running"),
        "completed": Translation.tr("done"),
        "failed": Translation.tr("failed"),
        "cancelled": Translation.tr("stopped")
    })
    readonly property var taintWords: ({
        "web": Translation.tr("a web page"),
        "search": Translation.tr("a web search"),
        "mcp": Translation.tr("another MCP server's tool"),
        "loaded-chat": Translation.tr("a loaded session"),
        "notification": Translation.tr("a notification"),
        "crash-log": Translation.tr("a crash log"),
        "clipboard": Translation.tr("the clipboard"),
        "selection": Translation.tr("the text you selected"),
        "hands": Translation.tr("your screen, read by computer-use tools")
    })
    readonly property var usageWords: ({
        "context": Translation.tr("Context: %1 of %2 tokens"),
        "fiveHour": Translation.tr("5-hour limit: %1%"),
        "sevenDay": Translation.tr("7-day limit: %1%"),
        "resets": Translation.tr(", resets %1"),
        "fiveHourShort": Translation.tr("5h %1%"),
        "cost": Translation.tr("Cost so far: %1 (equivalent; since the agent started)"),
        "lastTurn": Translation.tr("Last turn: %1 in, %2 out, %3 cached"),
        "group": Translation.locale?.groupSeparator || ","
    })
    readonly property var words: ({
        "kinds": root.kindWords,
        "statuses": root.statusWords,
        "plan": Translation.tr("Plan"),
        "notes": { "stopped": Translation.tr("Stopped.") },
        "hidden": root.hiddenWords
    })
    // What stands in a message for something the chat does not show (acp.js setWords, present.js toolOutput)
    readonly property var hiddenWords: ({
        "cut": Translation.tr("[... cut ...]"),
        "image": Translation.tr("[image not shown]"),
        "audio": Translation.tr("[audio not shown]"),
        "file": Translation.tr("[file: %1]"),
        "content": Translation.tr("[content not shown]"),
        "terminal": Translation.tr("[terminal output not shown]")
    })
    onHiddenWordsChanged: if (root.sess) Acp.setWords(root.sess, root.hiddenWords)

    function kindText(kind: string): string {
        return root.kindWords[kind] ?? root.kindWords.other;
    }

    // ---- paths
    readonly property string home: CF.FileUtils.trimFileProtocol(Directories.home)
    readonly property string acpState: CF.FileUtils.trimFileProtocol(`${Directories.state}/user/ai/acp`)
    readonly property string sessionsPath: `${root.acpState}/sessions.json`
    readonly property string defaultWorkDir: `${root.acpState}/work`
    readonly property string approvalsDir: `${Directories.tempBase}/acp/approvals`
    readonly property string relayPath: CF.FileUtils.trimFileProtocol(`${Directories.scriptPath}/caelestia4/acp-relay.py`)
    readonly property string shellMcpPath: CF.FileUtils.trimFileProtocol(`${Directories.scriptPath}/caelestia4/shell-mcp.py`)
    readonly property string panicScriptPath:
        CF.FileUtils.trimFileProtocol(`${Directories.scriptPath}/caelestia4/agent-panic.py`)
    // agent-panic.py's input (written here: what to kill) and its stamp (written there: what it stopped)
    readonly property string panicPath: `${Directories.tempBase}/acp/panic.json`
    readonly property string stampPath: `${Directories.tempBase}/acp/panic.stamp`

    // ---- the connection: plain objects of acp.js (not bound: syncState() copies what the UI reads)
    property var conn: null
    property var sess: null
    property var agent: null // present.js agentConfig().agent of the running agent
    property string workDir: ""
    // caelestia4: the folder of the open session: its index entry's own for a load (it may be another than workDir)
    property string sessionCwd: ""
    // caelestia4: a /load whose entry's folder was found ({ id, at }), so the load goes on in that folder
    property var loadCwdOk: null
    property var reqInfo: ({}) // "c:<id>" -> { purpose, ... } of each request of ours
    property var keyToId: ({}) // acp.js message key -> message id ("" once the user deleted it)
    property var idToKey: ({}) // message id -> acp.js message key
    property var openIds: [] // messages of the running turn, marked done when it ends
    property var pendingIds: [] // messages made since the last flushIds(): added to messageIDs once per event-loop turn
    property var sessionsData: ({ "version": 1, "current": null, "sessions": [] })
    property bool setupPending: false // until the start mode is set: no prompt before
    property string wantSession: "" // the session to open once the agent is up ("" = the stored one, if any)
    property bool wantNew: false // a new session, not the stored one
    property string queuedText: "" // the message sent while the agent was starting
    property string afterTurn: "" // "new" when /clear or /new came during a turn
    property bool stopping: false // we stopped the agent: its exit says nothing
    property bool restartAfterExit: false
    property bool procAlive: false
    // ensureStarted()'s last refusal (why and agent) and when, so two asks in one moment say it once
    property string lastStartFail: ""
    property real lastStartFailAt: 0
    property int agentPid: 0
    property real startedAt: 0
    property bool loggedBad: false
    property bool discardTurn: false // the chat was cleared during a turn: the rest of it is not shown
    property var notesAfterStart: [] // lines shown once the restarted agent is up (a load clears the transcript)
    property var taintShown: [] // the taint reasons this chat has named in a line (once each, until it is cleared)
    // Taint reasons for the session the queued message goes to (addTaint before the agent is ready, or carried over a
    // restart): added once that session is set up, before the message is sent
    property var pendingTaints: []
    // Computer use: the hands servers are denied at each session start while this is set (after a breach or a panic,
    // until the user allows them again). Runtime only
    property bool handsBlocked: false
    // Computer use for the chip and the bar (present.js handsView): { present, active, kind, server, breaches }. active
    // stays on for 5 s after the last approved call ended (handsHold)
    property var hands: ({ "present": false, "active": false, "kind": "", "server": "", "breaches": 0 })
    property bool handsWasActive: false
    // handsView walks every tool call: worked out again only after a hands effect, a click or another session
    property bool handsDirty: true
    property var handsSess: null
    // The screen is locked: a computer-use request is refused at once, and one held is refused when it locks. Any lock:
    // the shell's own (GlobalStates.screenLocked) or Hyprlock (hyprlockUp), which never sets screenLocked
    readonly property bool screenLocked: GlobalStates.screenLocked || root.hyprlockUp
    // Hyprlock: the shell's lock() under lock.useHyprlock only starts it (GlobalStates.hyprlockAt), and hypridle
    // (loginctl lock-session), a bind or a terminal can start it without the shell. So a running hyprlock of this user
    // is looked for once a second while an agent with computer use on runs or a computer-use box is held; with no agent
    // nothing is polled and nothing is kept (a box sets handsBoxHeld, which probes at once). Unlocking refuses nothing
    // again, and allows nothing already refused: a refusal is an answer
    readonly property string lockProgram: "hyprlock"
    property bool hyprlockUp: false
    property bool handsBoxHeld: false // a listed or input-command request is held (syncState)
    readonly property bool lockWatch: ((Config.options?.ai?.acp?.computerUse ?? false) === true
        && (root.status === "starting" || root.status === "ready")) || root.handsBoxHeld
    onLockWatchChanged: if (!root.lockWatch) root.hyprlockUp = false
    onScreenLockedChanged: {
        if (!root.screenLocked) return;
        root.refuseHands();
        root.permissionsVersion += 1; // the boxes read their view again (permissionView gets locked)
    }
    // Why a computer-use request was refused (acp.js handsRefusal, permissionView refusedWhy): the line, the box
    readonly property var handsRefusedWords: ({
        "locked": Translation.tr("the screen is locked"),
        "tainted": Translation.tr(
            "this chat holds content from outside; start a new session (/new) to use computer-use tools")
    })
    // The panic: the last panic() (a second one within 3 s does nothing), and what the last stamp of agent-panic.py
    // said: ydotool was stopped (the chip offers "Start ydotool again", never started on its own)
    property real panicAt: 0
    property bool ydotoolStopped: false
    onYdotoolStoppedChanged: root.checkYdotool()
    property int agentStartTicks: 0 // the agent's timeout wrapper's start time (/proc/<pid>/stat field 22)
    property real stampAt: -1 // the last panic.stamp's time seen; -1: none read yet (the next one read is old news)
    // The computer-use options this session started with (handsConfig()), and their signature: a send with other ones
    // restarts the agent first, as they are sent only at a session's start
    property var startCfg: null
    property string sessionSig: ""
    property bool startMeta: false // whether that start sent the Claude _meta (its deny rule): setHandsConfig needs it
    // The session this client restarts the agent to load again itself (restartForOptions): that load is not "a loaded
    // chat" (its taint is carried over exactly), so computer use still works in it
    property string ownReload: ""
    // The terminal hand-off (handOffToTerminal). handoff: the one under way ({ id, cwd, argv, agent }) while the agent
    // ends and the CLI's registry is read. lastSession: what the agent that ended last had ({ id, cwd, agent,
    // freshContext, taintReasons }), so a hand-off can follow a stop. handoffConfirm and loadConfirm ({ id, at }): a
    // second /terminal (tainted session) or /load (registry unreadable) of the same session within 60 s goes ahead
    property var handoff: null
    property var lastSession: null
    property var handoffConfirm: null
    property var loadConfirm: null
    // The Claude CLI's live registry (<config>/sessions/<pid>.json), as the adapter finds it: CLAUDE_CONFIG_DIR, else
    // ~/.claude
    readonly property string claudeSessionsDir: {
        const d = Quickshell.env("CLAUDE_CONFIG_DIR") ?? "";
        return (typeof d === "string" && d.startsWith("/") ? d : root.home + "/.claude") + "/sessions";
    }

    // The AI policy, asked again on each use: Nexus can change it while the agent runs
    readonly property int aiPolicy: Config.options?.policies?.ai ?? 1
    onAiPolicyChanged: root.checkRecipient()
    readonly property var configuredAgent: Present.agentConfig(Config.options?.ai?.acp?.agents,
        root.agentName, 1, root.home).agent
    onConfiguredAgentChanged: root.checkRecipient()

    function checkRecipient() {
        if (!root.agent || (root.status !== "starting" && root.status !== "ready" && (!root.procAlive || root.stopping))) return;
        const changed = !Present.sameRecipient(root.agent, root.configuredAgent);
        if (!changed && root.policyRefusal() === "") return;
        root.needsSelection = changed;
        root.holdQueuedDraft();
        root.restartAfterExit = false;
        root.pendingTaints = [];
        root.stopAgent();
        root.addMessage(changed ? root.selectionNotice()
            : Translation.tr("The AI policy in Nexus no longer allows this agent, so it was stopped"), root.interfaceRole);
    }

    function selectionNotice(): string {
        return Translation.tr("This agent's settings changed. Choose an agent with /agent before sending.");
    }

    // The usage meter's options: shown again at once
    readonly property bool usageShowCost: Config.options?.ai?.acp?.usage?.showCost ?? true
    readonly property bool usageShowLimits: Config.options?.ai?.acp?.usage?.showLimits ?? true
    onUsageShowCostChanged: root.refreshUsage()
    onUsageShowLimitsChanged: root.refreshUsage()
    onUsageWordsChanged: root.refreshUsage() // another language

    // Computer use (ai.acp.computerUse, ai.acp.handsServers, handsBlocked): sent to the agent only at a session's start
    // (startParams()), so a change while a session runs restarts the agent at the next send (sendUserMessage). Until
    // then the running session is held to the stricter of the two
    readonly property string handsSig: JSON.stringify(root.handsConfig())
    onHandsSigChanged: root.handsOptionsChanged()

    // "" when the policy allows the agent now, else the line that says why not
    function policyRefusal(): string {
        const bound = root.status === "ready" || root.status === "starting";
        if (root.needsSelection || (root.agent && !Present.sameRecipient(root.agent, root.configuredAgent)))
            return root.selectionNotice();
        if (root.aiPolicy === 0) return Translation.tr("AI is turned off in Nexus (Panels > Assistant)");
        if (root.aiPolicy === 2 && !(bound ? root.agent : root.configuredAgent)?.local) return Translation.tr("Local models only: this agent is not marked local");
        return "";
    }

    // ---- public API

    function ensureStarted(): bool {
        if (root.needsSelection) {
            root.say(root.selectionNotice());
            return false;
        }
        if (root.status === "starting" || root.status === "ready") return true;
        if (root.handoff !== null) {
            // The session is on its way to a terminal: an agent started now could load it and write to it as well, and
            // no later start may load it from wantSession either
            root.wantSession = "";
            root.ownReload = "";
            root.say(Translation.tr("Wait: the session is moving to a terminal"));
            return false;
        }
        const found = Present.agentConfig(Config.options?.ai?.acp?.agents, root.agentName, Config.options?.policies?.ai ?? 1, root.home);
        if (!found.ok) {
            // Opening the sidebar and switching it to the agent can both ask for a start in the same moment
            // (Super+Ctrl+A on a closed sidebar): the same refusal is said once
            const failKey = `${found.why}\n${root.agentName}`;
            const repeated = failKey === root.lastStartFail && Date.now() - root.lastStartFailAt < 1500;
            if (!repeated) {
                // The window starts when the line is said (asks in a row do not keep it open)
                root.lastStartFail = failKey;
                root.lastStartFailAt = Date.now();
                if (found.why === "local-only")
                    root.addMessage(Translation.tr("Local models only: this agent is not marked local"), root.interfaceRole);
                else if (found.why === "policy-off")
                    root.addMessage(Translation.tr("AI is turned off in Nexus (Panels > Assistant)"), root.interfaceRole);
                else if (found.why === "missing")
                    root.addMessage(Translation.tr("No agent is named %1. Pick one with /agent").arg(Present.label(root.agentName)), root.interfaceRole);
                else
                    root.addMessage(Translation.tr("The agent %1 has no command. Set it in Nexus (Panels > Assistant > Advanced)").arg(Present.label(root.agentName)), root.interfaceRole);
            }
            root.status = "error";
            return false;
        }
        // Idle shutdown keeps the session. A new executable under the same name cannot inherit it silently.
        if (root.agent && !Present.sameRecipient(root.agent, found.agent)) {
            root.say(root.selectionNotice());
            return false;
        }
        const argv = Present.relayArgv(root.relayPath, Config.options?.ai?.acp?.maxLineKiB ?? 4096, found.agent.argv);
        if (argv === null) {
            root.status = "error";
            return false;
        }
        root.selectedAgent = root.agentName;
        root.agent = found.agent;
        if (root.procAlive) {
            // Bind the next recipient before accepting a draft while the old process exits.
            root.restartAfterExit = true;
            root.status = "starting";
            root.syncState();
            return true;
        }
        root.workDir = found.agent.cwd !== "" ? found.agent.cwd : root.defaultWorkDir;
        root.status = "starting";
        GlobalStates.agentStarted = true; // the bar reads busy from now on, also after /backend builtin
        root.syncState();
        // The folders first (private), then the stored sessions, then the agent
        const dirs = [root.acpState, root.approvalsDir];
        if (found.agent.cwd === "") dirs.push(root.defaultWorkDir);
        setupDirs.agentCommand = argv;
        setupDirs.again = setupDirs.running;
        setupDirs.command = ["/bin/sh", "-c", 'umask 077 && mkdir -p -- "$@" && chmod 700 -- "$@"', "sh"].concat(dirs);
        setupDirs.running = true;
        return true;
    }

    function sendUserMessage(text: string): bool {
        if (String(text ?? "").trim().length === 0) return false;
        const refusal = root.policyRefusal();
        if (refusal !== "") {
            root.addMessage(refusal, root.interfaceRole);
            return false;
        }
        // Its line at its largest (as sent, or written back with every non-ASCII character escaped; exact once a
        // session is open), against the relay's cap: a longer one would reach the agent, then be dropped when the
        // session is loaded again, and be lost from the chat
        const fits = Present.promptFits(Acp.promptLineBytes(root.conn, root.sess?.id ?? "", text),
            Config.options?.ai?.acp?.maxLineKiB ?? 4096);
        if (!fits.ok) {
            root.addMessage(Translation.tr("Not sent: this message can take up to %1 KiB when the session is loaded again, and at most %2 KiB comes back (Nexus: Longest message from the agent)")
                .arg(Present.kibOf(fits.bytes)).arg(Present.kibOf(fits.cap) - 1), root.interfaceRole);
            return false;
        }
        const needsQueue = root.status !== "ready" || root.setupPending || root.sess === null;
        if (root.heldDraft !== null && (needsQueue || root.sessionSig !== root.startSigNow())) {
            root.say(Translation.tr("Restore or discard the held draft before queuing another message"));
            return false;
        }
        if (needsQueue) {
            if (root.queuedText !== "") {
                root.addMessage(Translation.tr("Wait for the agent to finish, or press Stop"), root.interfaceRole);
                return false;
            }
            if (root.status !== "starting" && !root.ensureStarted()) return false;
            // Sent once the agent is up (one message only: a second one is refused above)
            root.queuedText = text;
            root.addMessage(Translation.tr("Starting the agent. Your message is sent when it is ready"), root.interfaceRole);
            return true;
        }
        const can = Acp.canPrompt(root.sess);
        if (!can.ok) {
            if (can.why === "blocked")
                root.addMessage(Translation.tr("The session is in a mode that does not ask before acting. It is being moved out of it: send again in a moment"), root.interfaceRole);
            else if (can.why === "full")
                root.addMessage(Translation.tr("This chat holds as much as the sidebar keeps. Start a new one with /new"), root.interfaceRole);
            else
                root.addMessage(Translation.tr("Wait for the agent to finish, or press Stop"), root.interfaceRole);
            return false;
        }
        if (root.sessionSig !== root.startSigNow()) {
            return root.restartForOptions(text);
        }
        // The question of a new turn: what the agent sends until the prompt's result belongs to it (Link)
        root.turnId = root.newId();
        const question = root.addLocalMessage(text, "user");
        question.part = "question";
        question.turnId = root.turnId;
        const key = root.sendRequest("session/prompt", Acp.textPrompt(root.sess.id, text), "prompt", {});
        Acp.phaseOnPromptSent(root.sess, key);
        idleStop.restart();
        root.syncState();
        return true;
    }

    // Stop: session/cancel and every held request answered "cancelled". The turn stays open until the agent answers the
    // prompt; with no answer in 10 s the agent is restarted (and the session loaded again). While starting: stop it
    function stopTurn() {
        if (root.queuedText !== "") {
            root.queuedText = "";
            root.pendingTaints = [];
            root.addMessage(Translation.tr("Not sent: the agent was stopped before it was ready"), root.interfaceRole);
        }
        if (root.status === "starting" || root.setupPending) {
            root.stopAgent();
            return;
        }
        root.cancelTurn();
    }

    // session/cancel and the held requests answered "cancelled" (acp.js phaseOnCancel); the 10 s wait starts
    function cancelTurn() {
        if (root.sess === null) return;
        const out = Acp.phaseOnCancel(root.sess);
        if (out.lines.length === 0) return;
        root.cancelledTurnId = root.turnId; // closeTurnOutcome: stopped, also when the agent says otherwise
        for (const l of out.lines) root.writeLine(l);
        root.applyEffects(out.effects);
        cancelWait.restart();
    }

    // Content from outside (a notification, a crash log, the clipboard, selected text) is about to be sent: the session
    // that gets it is tainted with reason, and the chat says so (showTaint). Before the agent is ready the reason waits for the
    // session the queued message goes to (setupDone). false for a reason the client cannot name
    function addTaint(reason: string): bool {
        if (typeof reason !== "string" || root.taintWords[reason] === undefined) return false;
        if (root.sess !== null) Acp.addTaint(root.sess, reason);
        const ready = root.sess !== null && root.status === "ready" && !root.setupPending;
        if (!ready && root.pendingTaints.indexOf(reason) < 0) root.pendingTaints = [...root.pendingTaints, reason];
        root.syncState();
        root.refuseHands();
        return true;
    }

    // ---- computer use and the panic

    // The panic key (its global, with false: the bind's exec twin runs agent-panic.py itself, and two runs would race),
    // the IPC panic() and the chip menu (true). Every held request is answered "cancelled" with session/cancel, the
    // agent is stopped without waiting, the built-in assistant's turn too (it can run approved commands), and the
    // computer-use servers are denied at the next start until the user allows them again. false when a panic came
    // less than 3 s ago (nothing done)
    function panic(runScript: bool): bool {
        const now = Date.now();
        TeamController.panic();
        if (now - root.panicAt < 3000) return false;
        root.panicAt = now;
        root.handoff = null; // a hand-off under way does not open its terminal
        root.restartAfterExit = false;
        root.queuedText = "";
        root.pendingTaints = [];
        root.cancelTurn();
        root.stopAgent();
        Ai.stopTurn();
        root.handsWasActive = false;
        handsHold.stop();
        root.handsBlocked = true;
        root.handsDirty = true;
        root.refreshHands();
        root.say(Translation.tr(
            "Stopped by the panic key. Computer-use tools stay blocked until you allow them again"));
        if (runScript) Quickshell.execDetached(["/usr/bin/env", "python3", "-I", root.panicScriptPath]);
        return true;
    }

    // "Allow computer-use tools again" (the chip menu): the next session start no longer denies them. A running
    // session is restarted at the next send (handsSig). The panic and a breach stopped the agent, so its next start
    // loads the stored chat as "a loaded session", and computer use is refused there: the line says so
    function allowHands() {
        if (!root.handsBlocked) return;
        root.handsBlocked = false;
        root.say(Translation.tr("Computer-use tools are allowed again in a new session (/new)"));
    }

    // "Start ydotool again" after the panic key stopped it. Never automatic
    function startYdotool() {
        root.ydotoolStopped = false;
        Quickshell.execDetached(["systemctl", "--user", "start", "ydotool.service"]);
    }

    // The button stays only while ydotool.service is not running: it may have been started some other way (a terminal,
    // a restart). Asked when the button would show and when the chat opens (AiChat); only ever hides it
    function checkYdotool() {
        if (root.ydotoolStopped && !ydotoolProbe.running) ydotoolProbe.running = true;
    }

    // A computer-use request that may not be allowed now (the screen locked, or outside text in the chat; acp.js
    // handsRefusal) is answered with its reject_once option at once, with a line saying why. The only answer code
    // chooses besides a deny rule's, and never an allow
    function refuseHands() {
        const s = root.sess;
        if (s === null) return;
        let refused = false;
        for (const key of Object.keys(s.permissions)) {
            const r = Acp.handsRefusal(s, key, root.screenLocked);
            if (r === null) continue;
            const toolCallId = s.permissions[key].toolCallId;
            const line = Acp.answerPermission(s, key, r.optionId, s.permissions[key].at, false, root.screenLocked);
            if (line === null) continue;
            root.writeLine(line);
            root.say(Translation.tr("Refused: %1").arg(root.handsRefusedWords[r.why] ?? r.why));
            root.refreshKey("tool:" + toolCallId);
            refused = true;
        }
        if (refused) root.syncState();
    }

    // A listed or input-command tool ran without a request (acp.js breach): the turn is stopped, then the agent, the
    // computer-use servers are blocked, and a line and a critical notification say so (the tool's name, plain text)
    function onBreach(toolCallId: string) {
        const name = Present.label(root.sess?.toolCalls?.[toolCallId]?.name || toolCallId, 80);
        const text = Translation.tr(
            "A tool that drives the mouse or keyboard ran without asking you (%1). The agent was stopped.");
        root.queuedText = "";
        root.pendingTaints = [];
        root.cancelTurn();
        root.stopAgent();
        root.handsBlocked = true;
        root.say(text.arg(name));
        const plain = name.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
        Quickshell.execDetached(["notify-send", "-a", "caelestia4", "-u", "critical", Translation.tr("Agent stopped"),
            text.arg(plain)]);
    }

    function refreshHands() {
        if (!root.handsDirty && root.handsSess === root.sess) return;
        root.handsDirty = false;
        root.handsSess = root.sess;
        const v = Present.handsView(root.sess);
        if (v.active) {
            handsHold.stop();
            root.handsWasActive = true;
        } else if (root.handsWasActive) {
            if (!handsHold.running) handsHold.restart();
            v.active = true;
        }
        if (JSON.stringify(v) !== JSON.stringify(root.hands)) root.hands = v;
    }

    // What agent-panic.py stops besides the agent: the hands entries ({ name, stop: argv split on spaces, match }), and
    // ydotool.service when computer use is on and the option says so
    function panicConfig(): var {
        const list = Config.options?.ai?.acp?.handsServers ?? [];
        const hands = [];
        for (let i = 0; i < (list.length ?? 0); i++) {
            const e = list[i];
            const name = typeof e === "string" ? e : e?.name;
            if (typeof name !== "string" || name === "") continue;
            const h = { "name": name };
            const stop = typeof e?.stop === "string" ? e.stop.trim().split(/\s+/).filter(w => w.length > 0) : [];
            if (stop.length > 0) h.stop = stop;
            if (typeof e?.match === "string" && e.match !== "") h.match = e.match;
            hands.push(h);
        }
        const computerUse = (Config.options?.ai?.acp?.computerUse ?? false) === true;
        const ydotool = (Config.options?.ai?.acp?.panicStopsYdotool ?? true) === true;
        return { "hands": hands, "stopYdotool": computerUse && ydotool };
    }
    readonly property string panicSig: JSON.stringify(root.panicConfig())
    onPanicSigChanged: if (root.procAlive) root.writePanicFile()

    // panic.json (0600 in the 0700 folder): the running agent's timeout wrapper by pid and start time (agent-panic.py
    // kills nothing else under a reused pid), or rootPid 0 when none runs
    function writePanicFile() {
        const live = root.procAlive && root.agentPid > 1 && root.agentStartTicks > 0;
        const doc = Object.assign({ "version": 1, "rootPid": live ? root.agentPid : 0,
            "startedAt": live ? root.agentStartTicks : 0 }, root.panicConfig());
        root.writePrivate(root.panicPath, JSON.stringify(doc), "");
    }

    // Field 22 of /proc/<pid>/stat (the start time in clock ticks), or 0. Read through a FileView made for the read
    function procStartTicks(pid: int): int {
        if (pid <= 1) return 0;
        const f = root.readFileComponent.createObject(root, { "path": `/proc/${pid}/stat` });
        const text = f.text() ?? "";
        f.destroy();
        const fields = text.slice(text.lastIndexOf(")") + 2).split(" ");
        const ticks = Number(fields[19]);
        return Number.isInteger(ticks) && ticks > 0 ? ticks : 0;
    }

    // panic.stamp changed: agent-panic.py ran (the panic key's exec, also when the shell was stuck). The first stamp
    // read is an old one and says nothing
    function onStamp(text: string) {
        let d = null;
        try {
            d = JSON.parse(text);
        } catch (e) {
            d = null;
        }
        if (d === null || typeof d !== "object" || d.version !== 1 || typeof d.at !== "number" || !Number.isFinite(d.at))
            return;
        TeamController.emergencyChanged(d);
        if (root.stampAt < 0) {
            root.stampAt = d.at;
            return;
        }
        if (d.at <= root.stampAt) return;
        // A stamp can arrive after a new turn started. Only old helpers need
        // the time-based fallback because they did not rotate the turn token.
        if (d.builtinRotated === true ? Ai.panicChanged() : d.at - root.panicAt >= 3000) Ai.stopTurn();
        root.stampAt = d.at;
        const stopped = Array.isArray(d.stopped) ? d.stopped.filter(x => typeof x === "string").slice(0, 40) : [];
        const what = stopped.map(x => x === "agent" ? Translation.tr("the agent") : x === "ydotool" ? "ydotool"
            : x === "builtin-request" ? Translation.tr("the built-in request")
            : x === "builtin-command" ? Translation.tr("the built-in command")
            : x.startsWith("hands:") ? Present.label(x.slice(6), 64) : "").filter(w => w !== "");
        root.handsBlocked = true;
        root.ydotoolStopped = stopped.indexOf("ydotool") >= 0;
        if (d.team === "stopped" && d.teamCount > 0) what.push(Translation.tr("Review workers"));
        if (d.team === "unconfirmed") {
            root.say(Translation.tr("Stop unconfirmed"));
            return;
        }
        root.say(Translation.tr("Stopped by the panic key: %1")
            .arg(what.length > 0 ? what.join(", ") : Translation.tr("nothing was running")));
    }

    function clearMessages() {
        root.newSession();
    }

    // A turn still running is stopped first; what it still sends is not shown in the cleared chat
    function newSession() {
        if (root.turnRunning()) root.discardTurn = true;
        root.clearTranscript();
        root.startNewSession();
    }

    function removeMessage(index) {
        root.flushIds();
        if (index < 0 || index >= root.messageIDs.length) return;
        const id = root.messageIDs[index];
        const key = root.idToKey[id];
        // A tool call the agent waits on keeps its message: its box is where the user answers
        if (root.sess !== null && typeof key === "string" && key.startsWith("tool:") && Acp.holdsTool(root.sess, key.slice(5))) {
            root.addMessage(Translation.tr("The agent waits for an answer on this tool call: answer it or press Stop first"), root.interfaceRole);
            return;
        }
        if (key !== undefined) root.keyToId[key] = ""; // a later update of it is not shown again
        const gone = root.messageByID[id];
        if (gone && gone.turnId !== "" && gone.turnId === root.turnId && root.turnRunning())
            root.spoiledTurnId = root.turnId; // what is left of this turn is no longer all of it
        root.messageIDs = root.messageIDs.filter((_, i) => i !== index);
        delete root.messageByID[id];
        delete root.idToKey[id];
    }

    // A line of the interface in the chat
    function say(text: string) {
        root.addMessage(text, root.interfaceRole);
    }

    function addMessage(text, role) {
        if (String(text ?? "").length === 0) return;
        root.addLocalMessage(text, role);
    }

    function setAgent(name: string): bool {
        if (root.handoff !== null) {
            root.say(Translation.tr("Wait: the session is moving to a terminal"));
            return false;
        }
        if (Present.agentNames(Config.options?.ai?.acp?.agents).indexOf(name) < 0) {
            root.addMessage(Translation.tr("No agent is named %1").arg(Present.label(name)), root.interfaceRole);
            return false;
        }
        if (name === root.selectedAgent && !root.needsSelection && Present.sameRecipient(root.agent, root.configuredAgent)) {
            Config.options.ai.acp.agent = name;
            return true;
        }
        root.holdQueuedDraft();
        root.stopAgent();
        root.restartAfterExit = false;
        root.needsSelection = false;
        root.wantSession = "";
        root.ownReload = "";
        root.wantNew = false;
        root.pendingTaints = [];
        root.agent = null;
        root.selectedAgent = name;
        Config.options.ai.acp.agent = name;
        root.refreshSaved();
        root.clearTranscript();
        root.ensureStarted(); // once the agent before has ended, when it still runs
        return true;
    }

    function setMode(id: string): bool {
        if (root.sess === null || root.status !== "ready") {
            root.addMessage(Translation.tr("The agent is not running yet"), root.interfaceRole);
            return false;
        }
        const req = Acp.modeRequest(root.sess, id);
        if (req === null) {
            if (Acp.isBypassMode(root.sess, id))
                root.addMessage(Translation.tr("That mode lets the agent act without asking. It is never offered here"), root.interfaceRole);
            else
                root.addMessage(Translation.tr("No such mode: %1").arg(Present.label(id)), root.interfaceRole);
            return false;
        }
        root.sendModeRequest(req, "mode");
        return true;
    }

    function setOption(configId: string, value: string): bool {
        if (root.sess === null || root.status !== "ready") {
            root.addMessage(Translation.tr("The agent is not running yet"), root.interfaceRole);
            return false;
        }
        const req = Acp.optionRequest(root.sess, configId, value);
        if (req === null) {
            root.addMessage(Translation.tr("The agent does not offer %1 for %2").arg(Present.label(value)).arg(Present.label(configId)), root.interfaceRole);
            return false;
        }
        root.sendModeRequest(req, "mode");
        return true;
    }

    function setModel(value: string): bool {
        const list = root.selectOptions("model");
        if (list.length === 0) {
            root.addMessage(Translation.tr("This agent offers no model choice"), root.interfaceRole);
            return false;
        }
        return root.setOption(list[0].configId, value);
    }

    // [{ configId, value, name, description, current }] of the agent's select options in a category (or with that id)
    function selectOptions(category: string): var {
        root.permissionsVersion; // read again on each state change
        return root.sess === null ? [] : Acp.selectOptions(root.sess, category);
    }

    // [{ id, name }] of the select options other than mode and model (/option)
    function otherOptions(): var {
        root.permissionsVersion;
        return root.sess === null ? [] : Acp.otherOptions(root.sess);
    }

    function loadSession(sessionId: string): bool {
        const entry = root.savedSessions.find(e => e.sessionId === sessionId);
        if (entry === undefined) {
            root.addMessage(Translation.tr("No saved session %1").arg(Present.label(sessionId)), root.interfaceRole);
            return false;
        }
        if (root.isBusyNow()) {
            root.addMessage(Translation.tr("Wait for the agent to finish, or press Stop"), root.interfaceRole);
            return false;
        }
        const refusal = root.policyRefusal();
        if (refusal !== "") {
            root.addMessage(refusal, root.interfaceRole);
            return false;
        }
        // A hand-off under way (or its registry read): its session gets its mark only at the end, so no load now
        if (root.handoff !== null || registryProc.running) {
            root.say(Translation.tr("Wait: the session is moving to a terminal"));
            return false;
        }
        // A session handed off to a terminal: not while a process of the CLI holds it there (two writers fork the
        // transcript). When the registry cannot be read the user is asked once (a second /load within 60 s)
        if (root.sessionMark(entry.sessionId, entry.agent, "handedOffAt") !== "") {
            const c = root.loadConfirm;
            if (c !== null && c.id === entry.sessionId && Date.now() - c.at <= 60000) {
                root.loadConfirm = null;
            } else {
                root.loadConfirm = null;
                root.checkRegistry("load", entry.sessionId);
                return true;
            }
        }
        // caelestia4: the session is loaded in its own folder (its entry's cwd), checked first: a folder that is gone is
        // said and the entry stays. The agent's own folder needs no check (it runs there)
        const ok = root.loadCwdOk;
        if (entry.cwd !== root.workDir && !(ok !== null && ok.id === entry.sessionId && Date.now() - ok.at <= 60000)) {
            root.checkLoadCwd(entry);
            return true;
        }
        root.loadCwdOk = null;
        root.wantSession = entry.sessionId;
        root.wantNew = false;
        root.ownReload = "";
        if (root.status === "ready" && root.conn?.initialized) root.openSession(entry.sessionId);
        else if (root.status !== "starting") root.ensureStarted();
        return true;
    }

    // caelestia4: whether a /load's folder is there (test -d, no shell); loadCwdProc then loads or says it is gone
    function checkLoadCwd(entry) {
        if (loadCwdProc.running) return;
        loadCwdProc.sessionId = entry.sessionId;
        loadCwdProc.cwd = entry.cwd;
        loadCwdProc.command = ["test", "-d", entry.cwd];
        loadCwdProc.running = true;
    }

    // The permission box's view of this message's held request (acp.js permissionView), or null
    function pendingPermission(message): var {
        root.permissionsVersion;
        const key = root.permissionKeyOf(message);
        return key === "" ? null : Acp.permissionView(root.sess, key, undefined, root.screenLocked);
    }

    // The user's click on one of the box's buttons. key and at are the box's view of the request (permissionView), so
    // a click answers only the request the box showed, never one that took its place. For an allow on our own
    // settings tool, the approval file shell-mcp.py needs is written first and the answer sent once it is on disk
    // (the agent calls the tool right away); until then the request stays held, so a Stop answers it "cancelled"
    // instead and the file is removed
    function answerPermission(message, optionId: string, key, at): bool {
        if (root.sess === null || typeof key !== "string" || key === "" || root.permissionKeyOf(message) !== key) return false;
        if (root.sess.permissions[key].at !== at) return false;
        const toolCallId = root.sess.permissions[key].toolCallId;
        const approval = Acp.approvalFor(root.sess, key, optionId);
        const line = Acp.answerPermission(root.sess, key, optionId, at, approval !== null, root.screenLocked);
        if (line === null) return false;
        // A plan answer that clears the context: marked in sessions.json at once, not only when the turn ends well (a
        // crash, the panic or a breach before that would leave a later load with no mark, and /terminal would resume
        // an id that is no longer the agent's inner session)
        const name = root.agent?.name ?? "";
        if (root.sess.freshContext === true && root.rawEntry(root.sess.id, name) !== null
                && root.sessionMark(root.sess.id, name, "contextCleared") === "") {
            root.setMark(root.sess.id, name, "contextCleared", true);
            root.saveSessions();
        }
        if (approval !== null) {
            const path = `${root.approvalsDir}/${approval.toolCallId}.json`;
            root.writePrivate(path, Present.approvalText(approval, Date.now()), "",
                { "sess": root.sess, "conn": root.conn, "key": key, "at": at, "path": path, "tool": toolCallId });
        } else {
            root.writeLine(line);
        }
        root.refreshKey("tool:" + toolCallId);
        root.handsDirty = true; // an allowed computer-use call is active from now on
        root.syncState();
        return true;
    }

    // ---- the terminal hand-off

    // Check at the request and again after the asynchronous process and registry waits.
    function canHandOff(): bool {
        const refusal = root.policyRefusal();
        if (refusal !== "") {
            root.say(refusal);
            return false;
        }
        if (!(Config.options?.ai?.acp?.terminalHandoff ?? true)) {
            root.say(Translation.tr("Continuing in a terminal is off: Nexus › Assistant"));
            return false;
        }
        return true;
    }

    // /terminal, the chip menu and the bind: the agent's session continues in a terminal (the agent entry's terminal
    // command, "claude --resume {session}"). The sidebar's agent ends first and the CLI's registry is read after its
    // end: two programs writing one transcript fork it. A session that holds outside text is handed off only when asked
    // twice, as the terminal applies none of the sidebar's taint rules; the second ask must come from the chat
    // (/terminal or the chip menu), never from the bind (fromBind true): its global can be dispatched by any process of
    // the user, the agent's own commands included, as `qs ipc` can. true when the hand-off goes ahead; any refusal is a line in
    // the chat
    function handOffToTerminal(fromBind): bool {
        if (root.handoff !== null) return true;
        if (!root.canHandOff()) return false;
        const subj = root.handoffSubject();
        if (subj === null) {
            root.say(Translation.tr("There is no session to continue in a terminal yet: send a message first"));
            return false;
        }
        const argv = Present.terminalArgv(root.agentEntry(subj.agent)?.terminal, subj.id, subj.cwd);
        if (argv === null) {
            root.say(Translation.tr(
                "The agent %1 has no terminal command with {session} in it. Set it in Nexus (Panels > Assistant > Advanced)")
                .arg(Present.label(subj.agent)));
            return false;
        }
        if (subj.freshContext || root.sessionMark(subj.id, subj.agent, "contextCleared") !== "") {
            root.say(Translation.tr("This session cannot continue in a terminal: its context was cleared by a plan"));
            return false;
        }
        if (root.isBusyNow() || registryProc.running) {
            root.say(Translation.tr("Stop the agent first (Stop), then hand off"));
            return false;
        }
        if (subj.taintReasons.length > 0) {
            const c = root.handoffConfirm;
            const pending = c !== null && c.id === subj.id && Date.now() - c.at <= 60000;
            if (!pending || fromBind === true) {
                if (!pending) root.handoffConfirm = { "id": subj.id, "at": Date.now() };
                const from = subj.taintReasons.map(r => root.taintWords[r] ?? r).join(", ");
                if (fromBind === true)
                    root.say(Translation.tr(
                        "This chat holds text from %1. In a terminal your own permission settings apply to it. Run %2terminal in the chat to continue.")
                        .arg(from).arg("/"));
                else
                    root.say(Translation.tr(
                        "This chat holds text from %1. In a terminal your own permission settings apply to it. Run %2terminal again to continue.")
                        .arg(from).arg("/"));
                return false;
            }
        }
        // The id, folder and command are kept first: stopAgent() clears the session
        root.handoff = { "id": subj.id, "cwd": subj.cwd, "argv": argv, "agent": subj.agent };
        const waitExit = root.procAlive;
        root.stopAgent();
        if (!waitExit) root.checkRegistry("handoff", subj.id); // else once it has ended (onAgentExit)
        return true;
    }

    // The session a hand-off takes: the running one once it is stored (the agent stores a session only after a prompt;
    // ours is in sessions.json from that answer on, or was loaded from there), else, with the agent off, the stored one
    // the agent that ended last had, unless a new session was asked for since. null when there is none
    function handoffSubject(): var {
        if (root.sess !== null && root.agent !== null) {
            if (root.rawEntry(root.sess.id, root.agent.name) === null) return null;
            return { "id": root.sess.id, "cwd": root.sessionCwd || root.workDir, "agent": root.agent.name,
                "freshContext": root.sess.freshContext === true, "taintReasons": root.sess.taintReasons.slice() };
        }
        const l = root.lastSession;
        if (l === null || root.procAlive || root.status === "starting" || root.wantNew) return null;
        if (l.agent !== root.agentName || root.rawEntry(l.id, l.agent) === null) return null;
        return l;
    }

    // The config entry of an agent (its terminal command is read only here), or null
    function agentEntry(name: string): var {
        const list = Config.options?.ai?.acp?.agents ?? [];
        for (let i = 0; i < (list.length ?? 0); i++)
            if (list[i]?.name === name) return list[i];
        return null;
    }

    // The registry says what holds the session: nothing (or it cannot be read) -> the terminal opens; a live process
    // -> refused, and the session stays stored for a later try
    function finishHandoff(state: string, pid: int) {
        const h = root.handoff;
        root.handoff = null;
        if (h === null || !root.canHandOff()) return;
        const current = Present.terminalArgv(root.agentEntry(h.agent)?.terminal, h.id, h.cwd);
        if (h.agent !== root.agentName || JSON.stringify(current) !== JSON.stringify(h.argv)) {
            root.say(root.selectionNotice());
            return;
        }
        if (state === "held") {
            root.say(Translation.tr("The agent's session is still held by a process (pid %1); try again in a few seconds")
                .arg(pid));
            return;
        }
        root.handoffConfirm = null;
        // Never loaded again on its own: the terminal has it now
        root.setMark(h.id, h.agent, "handedOffAt", new Date().toISOString());
        root.sessionsData.current = null;
        if (root.wantSession === h.id) root.wantSession = "";
        if (root.ownReload === h.id) root.ownReload = "";
        root.wantNew = true;
        root.lastSession = null;
        root.saveSessions();
        AppLauncher.execInTerminal(h.argv, h.cwd);
        root.say(Translation.tr("Continued in a terminal (session %1)").arg(h.id.slice(0, 8)));
    }

    // Reads the CLI's live registry for one session id (registryProgram) -> registryProc.onExited
    function checkRegistry(purpose: string, sessionId: string) {
        registryProc.purpose = purpose;
        registryProc.sessionId = sessionId;
        registryProc.command = ["timeout", "5", "/usr/bin/env", "python3", "-I", "-c", root.registryProgram,
            root.claudeSessionsDir, sessionId];
        registryProc.running = true;
    }

    // What holds a session, from <config>/sessions/<pid>.json (the CLI's live registry; undocumented, read as the
    // adapter's live-registry.js reads it): only names "<digits>.json", at most 200 of them, regular files of at most
    // 64 KiB opened without following a link, only the keys sessionId and pid, the name's pid equal to pid, and that
    // pid alive and ours (/proc/<pid> of our uid). procStart is not compared (its format is not documented): a reused
    // pid only refuses, which is the safe side. Prints {"state": "free"|"held"|"unreadable", "pid"}. No folder: free
    readonly property string registryProgram: [
        "import json, os, re, stat, sys",
        "d, sid, uid = sys.argv[1], sys.argv[2], os.getuid()",
        "def done(state, pid=0):",
        "    print(json.dumps({'state': state, 'pid': pid}))",
        "    sys.exit(0)",
        "try:",
        "    names = [n for n in os.listdir(d) if re.fullmatch(r'[0-9]{1,10}\\.json', n)]",
        "except FileNotFoundError:",
        "    done('free')",
        "except OSError:",
        "    done('unreadable')",
        "if len(names) > 200:",
        "    done('unreadable')",
        "bad = False",
        "for n in sorted(names):",
        "    try:",
        "        fd = os.open(os.path.join(d, n), os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)",
        "    except FileNotFoundError:",
        "        continue",
        "    except OSError:",
        "        bad = True",
        "        continue",
        "    try:",
        "        st = os.fstat(fd)",
        "        data = os.read(fd, 65537) if stat.S_ISREG(st.st_mode) and st.st_size <= 65536 else None",
        "    except OSError:",
        "        data = None",
        "    finally:",
        "        os.close(fd)",
        "    try:",
        "        rec = json.loads(data.decode('utf-8')) if data is not None and len(data) <= 65536 else None",
        "    except ValueError:",
        "        rec = None",
        "    if not isinstance(rec, dict):",
        "        bad = True",
        "        continue",
        "    pid = rec.get('pid')",
        "    if rec.get('sessionId') != sid or type(pid) is not int or str(pid) != n[:-5] or pid <= 1:",
        "        continue",
        "    try:",
        "        if os.stat('/proc/%d' % pid).st_uid == uid:",
        "            done('held', pid)",
        "    except OSError:",
        "        pass",
        "done('unreadable' if bad else 'free')"
    ].join("\n")

    // sessions.json entries pass through acp.js cleanEntry, which keeps its own fields only: the client's marks on an
    // entry are carried over by hand. handedOffAt (ISO time): the session went to a terminal; contextCleared (true): a
    // plan answer cleared its context, so the agent's inner session id is no longer this one
    readonly property var markNames: ["handedOffAt", "contextCleared"]

    function isEntryOf(e, sessionId: string, agent: string): bool {
        return e !== null && typeof e === "object" && e.sessionId === sessionId && e.agent === agent;
    }

    function rawEntry(sessionId: string, agent: string): var {
        const list = root.sessionsData.sessions;
        if (!Array.isArray(list)) return null;
        return list.find(e => root.isEntryOf(e, sessionId, agent)) ?? null;
    }

    // A mark's value as text ("" when unset or not a valid value)
    function sessionMark(sessionId: string, agent: string, field: string): string {
        const v = root.rawEntry(sessionId, agent)?.[field];
        if (field === "contextCleared") return v === true ? "true" : "";
        return typeof v === "string" && v.length > 0 && v.length <= 64 ? v : "";
    }

    // value undefined removes the mark. sessionsData is saved by the caller
    function setMark(sessionId: string, agent: string, field: string, value) {
        if (!Array.isArray(root.sessionsData.sessions)) return;
        root.sessionsData.sessions = root.sessionsData.sessions.map(e => {
            if (!root.isEntryOf(e, sessionId, agent)) return e;
            const out = Object.assign({}, e);
            if (value === undefined) delete out[field];
            else out[field] = value;
            return out;
        });
    }

    // after (an index acp.js made from before) with each entry's marks from before
    function keepMarks(before, after): var {
        const old = Array.isArray(before) ? before : [];
        return after.map(e => {
            const o = old.find(x => root.isEntryOf(x, e.sessionId, e.agent));
            if (o === undefined) return e;
            const out = Object.assign({}, e);
            for (const f of root.markNames) if (o[f] !== undefined) out[f] = o[f];
            return out;
        });
    }

    // ---- state

    function isBusyNow(): bool {
        return root.status === "starting" || root.setupPending || root.queuedText !== ""
            || (root.sess !== null && Acp.isBusy(root.sess));
    }

    function syncState() {
        root.busy = root.isBusyNow();
        const s = root.sess;
        root.modes = s === null ? [] : Acp.safeModes(s);
        root.currentMode = s === null ? "" : Acp.currentMode(s);
        const mode = root.modes.find(m => m.id === root.currentMode);
        root.currentModeName = Present.label(mode?.name || root.currentMode);
        const model = s === null ? undefined : Acp.selectOptions(s, "model").find(o => o.current);
        root.currentModelName = Present.label(model?.name || model?.value || "");
        root.sessionTitle = s === null ? "" : Present.label(s.title, 120);
        root.usageText = s === null ? "" : Present.usageText(s.usage);
        root.refreshUsage();
        root.refreshHands();
        root.handsBoxHeld = s !== null && Acp.handsHeld(s);
        root.tainted = s !== null && s.tainted;
        root.taintReasons = s === null ? [] : s.taintReasons.slice();
        root.showTaint();
        root.commands = s === null ? [] : s.commands.slice();
        // What pendingPermission() and selectOptions() read: bumped only when it changed (each bump makes every
        // message's binding read again)
        const sig = s === null ? "" : s.id + "|" + Object.keys(s.permissions).join(",") + "|" + s.tainted + s.taintReasons.join(",")
            + "|" + s.configOptions.map(o => o.id + "=" + o.currentValue + ":" + o.options.length).join(",");
        if (sig !== root.stateSig) {
            root.stateSig = sig;
            root.permissionsVersion += 1;
        }
    }

    // The usage meter from the session's usage (acp.js applyUsage): set only when it changed. The reset times are
    // formatted here (present.js leaves "%1" for them): the time alone today, with the weekday after
    function refreshUsage() {
        const s = root.sess;
        const view = s === null ? Present.usageView(null) : Present.usageView(s.usage, Date.now(), root.usageWords,
            { "showCost": root.usageShowCost, "showLimits": root.usageShowLimits });
        const tip = view.tooltipLines.map(l => l.resetsAt === null ? l.text : l.text.arg(Translation.formatDayTime(new Date(l.resetsAt * 1000))))
            .join("\n");
        if (JSON.stringify(view) !== JSON.stringify(root.usageView)) root.usageView = view;
        if (tip !== root.usageTooltip) root.usageTooltip = tip;
        // For the bar's AI limits (adapters/AiLimits.qml), which then needn't ask Claude itself. The windows are the
        // Claude adapter's own, whatever the agent is called
        const limits = s?.usage?.limits ?? null;
        if (limits !== null && JSON.stringify(limits) !== JSON.stringify(GlobalStates.claudeLimits?.limits))
            GlobalStates.claudeLimits = { "limits": limits, "at": Date.now() };
    }

    // The configured computer-use server names: ai.acp.handsServers holds { name, stop, match } entries (a plain name
    // is taken too); acp.js checks each name (handsServerList)
    function handsNames(): var {
        const list = Config.options?.ai?.acp?.handsServers ?? [];
        const out = [];
        for (let i = 0; i < (list.length ?? 0); i++) {
            const e = list[i];
            out.push(typeof e === "string" ? e : (typeof e?.name === "string" ? e.name : ""));
        }
        return out;
    }

    function handsConfig(): var {
        return { "computerUse": (Config.options?.ai?.acp?.computerUse ?? false) === true,
            "handsServers": root.handsNames(), "handsBlocked": root.handsBlocked };
    }

    // Whether the running agent's entry gets the Claude _meta (present.js claudeMetaFor: its claudeMeta, else by name
    // and command for configs written before the field)
    function claudeMeta(): bool {
        const list = Config.options?.ai?.acp?.agents ?? [];
        const name = root.agent?.name ?? root.agentName;
        for (let i = 0; i < (list.length ?? 0); i++)
            if (list[i]?.name === name) return Present.claudeMetaFor(list[i]);
        return false;
    }

    function startSigNow(): string {
        return JSON.stringify(root.handsConfig()) + "|" + root.claudeMeta();
    }

    // session/new (sessionId "") or load/resume params, with the _meta of the options as they are now (kept in
    // startCfg for setHandsConfig once the session object is made). cwd: the session's folder (default workDir)
    function startParams(sessionId: string, cwd): var {
        root.startCfg = root.handsConfig();
        root.startMeta = root.claudeMeta();
        root.sessionSig = JSON.stringify(root.startCfg) + "|" + root.startMeta;
        const meta = Acp.sessionMetaOptions(Object.assign({ "claudeMeta": root.startMeta }, root.startCfg));
        return Acp.sessionParams(typeof cwd === "string" && cwd !== "" ? cwd : root.workDir, root.mcpServers(),
            sessionId === "" ? undefined : sessionId, meta);
    }

    // The new session object learns what its start sent: the listed servers, the ones denied, computer use on or off
    function startHands() {
        if (root.sess === null) return;
        const cfg = Object.assign({}, root.startCfg ?? root.handsConfig(),
            { "scanCommand": Safety.scanCommand, "claudeMeta": root.startMeta });
        Acp.setHandsConfig(root.sess, cfg);
        Acp.setWords(root.sess, root.hiddenWords);
    }

    // The options changed while a session runs. The agent keeps what its start sent until the next send restarts it;
    // the client meanwhile holds the session to the stricter of the two: every server listed in either, computer use
    // on when either says so (no auto mode), the deny list as sent (a failed call is a breach unless its server was
    // denied). Computer use turned on: a session in auto mode is moved out of it now
    function handsOptionsChanged() {
        const s = root.sess;
        if (s === null || root.startCfg === null) return;
        const now = root.handsConfig(), was = root.startCfg;
        const denied = Array.isArray(s.handsDenied) ? s.handsDenied.slice() : [];
        const wasOn = s.computerUse === true;
        Acp.setHandsConfig(s, {
            "computerUse": was.computerUse || now.computerUse,
            "handsServers": was.handsServers.concat(now.handsServers.filter(n => was.handsServers.indexOf(n) < 0)),
            "handsBlocked": false,
            "scanCommand": Safety.scanCommand,
            "claudeMeta": root.startMeta
        });
        s.handsDenied = denied;
        if (!wasOn && s.computerUse && root.status === "ready" && !root.setupPending) root.onGuard(Acp.guardMode(s));
        root.syncState();
    }

    // A send with other computer-use options than the session started with: the agent is restarted and the session
    // loaded again (a new one when it was never stored), then the message is sent. The session's taint goes with it
    function restartForOptions(text: string): bool {
        const s = root.sess;
        const stored = root.sessionsData.current?.sessionId === s.id;
        root.pendingTaints = root.pendingTaints.concat(s.taintReasons.filter(r => root.pendingTaints.indexOf(r) < 0));
        root.notesAfterStart = [...root.notesAfterStart,
            Translation.tr("The computer-use settings changed, so the agent was restarted to apply them")];
        root.wantSession = stored ? s.id : "";
        root.ownReload = stored ? s.id : "";
        root.wantNew = !stored;
        root.stopAgent();
        if (!root.ensureStarted()) {
            root.pendingTaints = [];
            root.ownReload = "";
            return false;
        }
        root.queuedText = text;
        return true;
    }

    // One line in the chat when the session first holds content from outside, for each reason once per chat (a load
    // clears the chat: its "loaded-chat" is named again). Not in a chat cleared during a turn, nor for a session being
    // replaced (/new or /clear during a load): that session is left. Not while a session is opened either: a load
    // names all its reasons in one line once it is set up (setupDone), not one per replayed tool call
    function showTaint() {
        if (root.sess === null || root.discardTurn || root.wantNew || root.setupPending) return;
        const fresh = Present.newTaints(root.taintShown, root.sess.taintReasons);
        if (fresh.length === 0) return;
        root.taintShown = root.taintShown.concat(fresh);
        root.addMessage(Translation.tr("This chat now holds content from outside (%1), so \"always\" answers are off for this session")
            .arg(fresh.map(r => root.taintWords[r] ?? r).join(", ")), root.interfaceRole);
    }

    // A message's id is kept as its objectName (a lookup, not a walk of the list: every box asks on each change)
    function idOf(message): string {
        if (!message) return "";
        const id = message.objectName ?? "";
        return id !== "" && root.messageByID[id] === message ? id : "";
    }

    function permissionKeyOf(message): string {
        if (root.sess === null || !message) return "";
        const key = root.idToKey[root.idOf(message)];
        if (typeof key !== "string" || !key.startsWith("tool:")) return "";
        return Acp.permissionKeyFor(root.sess, key.slice(5));
    }

    function newId(): string {
        return Date.now().toString(36) + Math.random().toString(36).substr(2, 8);
    }

    // The turn under way: set when a prompt is sent. Messages that arrive while it runs carry it; a session loaded
    // again replays its messages with none, so nothing of a replay is ever linked (its endings were never seen)
    property string turnId: ""

    // The chat as link.js reads it: one plain entry per message, in order
    function linkEntries(): var {
        root.flushIds();
        return root.messageIDs.map(id => Link.entry(String(id), root.messageByID[id]));
    }

    // This transcript's token for links: clearTranscript makes a new one for /new, /clear, a loaded session, another
    // agent and a reconnect, so a link never outlives the transcript it was made in, even when the session id and the
    // text are the same. A random string: it says nothing about the chat
    property string chatToken: root.newId()

    // The link from a finished answer to its question: { ok, why, link }
    function answerLink(message): var {
        return Link.answerLink(root.linkEntries(), message ? root.idOf(message) : "", "acp", root.chatToken);
    }

    function linkValid(link): bool {
        return Link.linkValid(link, root.linkEntries(), "acp", root.chatToken);
    }

    // The turn the user stopped. An agent may still answer its prompt "end_turn" after a cancel: what the user cut
    // short stays stopped, whatever the agent calls it
    property string cancelledTurnId: ""
    // The turn one of whose messages the user deleted while it ran (closeTurnOutcome)
    property string spoiledTurnId: ""

    // The prompt's result is in: how each reply of the turn ended. Only the last reply of a turn that ended by itself
    // is a complete answer; the ones before it led to a tool or to more text. A stopped turn's text is kept and is
    // never an answer; a length limit, a refusal or an error leaves it partial
    function closeTurnOutcome(stopReason: string, failed: bool) {
        if (root.turnId === "") return;
        root.flushIds();
        // The turn as the session holds it, not as its cards look (finishTurnMessages has just marked every card
        // done): a tool call that never ended, or a reply the client had to cut at its size cap, and the turn has
        // no complete answer. Nor has a turn one of whose messages the user deleted while it ran: the reply that
        // is left may not be its last
        let whole = root.spoiledTurnId !== root.turnId;
        for (const id of root.messageIDs) {
            const m = root.messageByID[id];
            if (!m || m.turnId !== root.turnId) continue;
            const sm = root.sess?.messages?.[root.idToKey[id]];
            if (sm?.cut === true) whole = false;
            if (sm?.kind === "tool" && !Present.toolDone(root.sess.toolCalls[sm.toolCallId])) whole = false;
        }
        let final = true;
        for (let i = root.messageIDs.length - 1; i >= 0; i--) {
            const m = root.messageByID[root.messageIDs[i]];
            if (!m || m.turnId !== root.turnId || m.part !== "answer") continue;
            m.outcome = failed ? "error"
                : stopReason === "cancelled" || root.cancelledTurnId === root.turnId ? "stopped"
                : stopReason === "end_turn" && whole && final && m.rawContent.trim() !== "" ? "complete" : "partial";
            final = false;
        }
    }

    function addLocalMessage(text, role) {
        const m = root.aiMessageComponent.createObject(root, {
            "role": role,
            "content": text,
            "rawContent": text,
            "model": role === "assistant" ? root.modelId : "",
            "thinking": false,
            "done": true,
            "part": role === root.interfaceRole ? "note" : "" // the user's question is marked where it is sent
        });
        const id = root.newId();
        m.objectName = id;
        root.messageByID[id] = m;
        root.addId(id);
        root.flushIds(); // a line of ours shows at once (and after what the agent sent before it)
        return m;
    }

    // A new message in the list. Each copy of the list makes the sidebar's model filter it all again, so ids are
    // added once per event-loop turn (a load's replay, a burst of tool calls), not one copy per message
    function addId(id: string) {
        root.pendingIds.push(id);
        if (root.pendingIds.length === 1) Qt.callLater(root.flushIds);
    }

    function flushIds() {
        if (root.pendingIds.length === 0) return;
        const ids = root.pendingIds;
        root.pendingIds = [];
        root.messageIDs = root.messageIDs.concat(ids);
    }

    function clearTranscript() {
        root.lastStartFail = ""; // a refusal cleared away is said again at the next ask
        root.flushIds();
        for (const id of root.messageIDs) root.messageByID[id]?.destroy();
        root.messageIDs = [];
        root.messageByID = ({});
        root.chatToken = root.newId(); // another transcript from here on: no link carries over
        root.keyToId = ({});
        root.idToKey = ({});
        root.openIds = [];
        root.taintShown = [];
    }

    function contentOf(key: string): string {
        const m = root.sess.messages[key];
        const entry = m?.kind === "tool" ? root.sess.toolCalls[m.toolCallId] : null;
        return Present.messageContent(m, entry, root.words, {
            "breakFences": Safety.breakFences,
            "capOutput": (text, limit) => Safety.capOutput(text, limit, Translation.tr("[... %1 characters left out ...]")),
            "limit": Config.options?.ai?.toolOutputLimit ?? 12000
        });
    }

    function turnRunning(): bool {
        return root.sess !== null && ["running", "awaitingPermission", "cancelling"].indexOf(root.sess.phase) >= 0;
    }

    function addFromKey(key: string) {
        if (root.discardTurn) return;
        const m = root.sess.messages[key];
        if (m === undefined || root.keyToId[key] !== undefined) return;
        const text = root.contentOf(key);
        const entry = m.kind === "tool" ? root.sess.toolCalls[m.toolCallId] : null;
        const running = root.turnRunning();
        const msg = root.aiMessageComponent.createObject(root, {
            "role": Present.roleFor(m.kind),
            "content": text,
            "rawContent": text,
            "model": Present.roleFor(m.kind) === "assistant" ? root.modelId : "",
            "thinking": m.kind === "thought",
            "done": m.kind === "tool" ? (!running || Present.toolDone(entry)) : !running,
            // What it is, whatever its role (a thought, a plan and a tool card have the assistant role), and the
            // turn it came in. Outside a running turn (a replay) there is no turn, and it is never linked
            "part": Present.partFor(m.kind),
            "turnId": running && root.sess.phase !== "replaying" ? root.turnId : ""
        });
        const id = root.newId();
        msg.objectName = id;
        root.keyToId[key] = id;
        root.idToKey[id] = key;
        root.messageByID[id] = msg;
        root.addId(id);
        if (!msg.done) root.openIds.push(id);
    }

    function refreshKey(key: string) {
        if (root.sess === null || root.discardTurn) return;
        const id = root.keyToId[key];
        if (id === "") return; // deleted by the user
        if (id === undefined) {
            root.addFromKey(key);
            return;
        }
        const msg = root.messageByID[id];
        if (!msg) return;
        const text = root.contentOf(key);
        // Text that still arrives for a reply whose turn has ended (an agent may send a chunk late): it is shown,
        // and the reply is no longer the one that was linked or previewed
        if (msg.outcome !== "" && text !== msg.rawContent) {
            msg.outcome = "partial";
            msg.revision += 1;
        }
        msg.rawContent = text;
        msg.content = text;
        const m = root.sess.messages[key];
        if (m?.kind === "tool" && Present.toolDone(root.sess.toolCalls[m.toolCallId])) msg.done = true;
    }

    function finishTurnMessages() {
        for (const id of root.openIds) {
            const msg = root.messageByID[id];
            if (msg) {
                msg.done = true;
                msg.thinking = false;
            }
        }
        root.openIds = [];
    }

    function applyEffects(effects) {
        let cancelled = false, guarded = false;
        for (const e of effects ?? []) {
            if (e.op === "state" && e.what === "hands") root.handsDirty = true;
            if (e.op === "add") root.addFromKey(e.key);
            else if (e.op === "change") root.refreshKey(e.key);
            else if (e.op === "cancel") {
                // acp.js stopped the turn (a bypass-like mode, or the session's cap): send what it says
                for (const l of e.lines) root.writeLine(l);
                cancelWait.restart();
                cancelled = true;
                root.cancelledTurnId = root.turnId; // stopped here, whatever the agent answers (closeTurnOutcome)
            } else if (e.op === "guard") {
                root.sendModeRequest(e.request, "startMode");
                guarded = true;
            } else if (e.op === "stop") {
                root.stopForBypass();
                return;
            } else if (e.op === "breach") {
                root.onBreach(e.toolCallId);
                return;
            } else if (e.op === "full")
                root.addMessage(Translation.tr("This chat holds as much as the sidebar keeps, so the agent's turn was stopped. Start a new chat with /new"), root.interfaceRole);
        }
        if (cancelled && guarded)
            root.addMessage(Translation.tr("The agent moved its session to a mode that does not ask before acting, so its turn was stopped"), root.interfaceRole);
        root.syncState();
    }

    // A mode request (acp.js modeRequest, optionRequest or a guard's): its answer is checked against what it asked for
    function sendModeRequest(req, purpose: string): string {
        const p = req.params;
        const setMode = req.method === "session/set_mode";
        return root.sendRequest(req.method, p, purpose, { "configId": setMode ? "" : p.configId, "target": setMode ? p.modeId : p.value });
    }

    // What acp.js guardMode decided outside an update: the stop, or the turn stopped and the move out sent
    function onGuard(guard) {
        if (guard === null || guard.wait) return;
        if (guard.stop) {
            root.stopForBypass();
            return;
        }
        if (root.sess !== null && (root.sess.phase === "running" || root.sess.phase === "awaitingPermission")) root.cancelTurn();
        root.sendModeRequest(guard.request, "startMode");
    }

    function stopForBypass() {
        root.addMessage(Translation.tr("The agent kept its session in a mode that does not ask before acting, so it was stopped"), root.interfaceRole);
        root.stopAgent();
    }

    // ---- the wire

    function writeLine(line: string) {
        if (!root.procAlive || typeof line !== "string" || line.length === 0) return;
        agentProc.write(line);
    }

    function sendRequest(method: string, params: var, purpose: string, extra: var): string {
        const r = Acp.request(root.conn, method, params);
        const info = Object.assign({ "purpose": purpose }, extra ?? {});
        root.reqInfo[r.key] = info;
        root.writeLine(r.line);
        // Idle counts from the user's last doing: a request of ours, not one the agent's notice made (a guard)
        if (purpose !== "startMode") idleStop.restart();
        return r.key;
    }

    function onLine(text: string) {
        if (root.conn === null) return;
        // No idleStop.restart() here: an agent that sends notices on its own (its account, commands, options) would
        // never be stopped. Idle counts from our requests, a turn's end and a session made ready
        const p = Acp.parseLine(text, root.conn);
        if (p.kind === "bad") {
            if (p.why !== "blank" && !root.loggedBad) {
                root.loggedBad = true;
                console.warn("[AcpClient] a line from the agent could not be read; such lines are dropped");
            }
            return;
        }
        if (p.kind === "dropped") {
            const d = Acp.takeDropped(root.conn, p);
            // What was dropped may have been a part of the reply: nothing of the running turn is complete
            if (root.turnRunning()) root.spoiledTurnId = root.turnId;
            root.addMessage(Translation.tr("A message from the agent was too large (%1 bytes) and was dropped").arg(p.bytes), root.interfaceRole);
            if (d?.line) root.writeLine(d.line);
            if (d?.response) root.onResponse(d.response);
            return;
        }
        if (p.kind === "response") {
            const res = Acp.takeResponse(root.conn, p.msg);
            if (res !== null) root.onResponse(res);
            return;
        }
        if (p.kind === "request") {
            if (p.msg.method === "session/request_permission") root.onPermission(p.msg);
            else root.writeLine(Acp.agentRequestReply(p.msg));
            return;
        }
        // A notification
        if (root.sess === null) return;
        const n = Acp.onNotification(root.sess, p.msg, Date.now());
        if (n.line) root.writeLine(n.line);
        root.applyEffects(n.effects);
        root.refuseHands(); // a tool's output may have tainted the session under a held computer-use request
    }

    function onPermission(msg) {
        if (root.sess === null) {
            root.writeLine(Acp.cancelledAnswer(msg.id));
            return;
        }
        const out = Acp.addPermission(root.sess, msg);
        if (out.line) root.writeLine(out.line);
        // A tool message the user deleted comes back: its box is the only place to answer
        if (out.key !== "") {
            const toolKey = "tool:" + root.sess.permissions[out.key].toolCallId;
            if (root.keyToId[toolKey] === "") delete root.keyToId[toolKey];
        }
        root.applyEffects(out.effects);
        if (out.key === "" || root.sess === null) return;
        // The user's deny rules answer an execute request at once, with its reject_once option (never an allow one)
        const view = Acp.permissionView(root.sess, out.key);
        const match = Acp.denyMatch(view, root.commandRules, Safety.ruleDecision);
        if (match === null) {
            root.refuseHands();
            return;
        }
        const line = Acp.answerPermission(root.sess, out.key, match.optionId, view.at);
        if (line === null) return;
        root.writeLine(line);
        root.addMessage(Translation.tr("Refused by your rules: %1").arg(match.rule), root.interfaceRole);
        root.refreshKey("tool:" + view.toolCallId);
        root.syncState();
    }

    function onResponse(res) {
        const info = root.reqInfo[res.key];
        delete root.reqInfo[res.key];
        if (info === undefined) return;
        if (info.purpose === "init") root.onInitialized(res);
        else if (info.purpose === "new" || info.purpose === "load" || info.purpose === "resume") root.onSession(res, info);
        else if (info.purpose === "prompt") root.onPromptResult(res);
        else if (info.purpose === "startMode" || info.purpose === "mode") root.onModeResult(res, info);
    }

    function onInitialized(res) {
        if (res.error) {
            root.addMessage(Translation.tr("The agent did not start: %1").arg(root.plainError(res.error.message)), root.interfaceRole);
            root.fail();
            return;
        }
        const init = Acp.readInitialize(res.result);
        if (!init.ok) {
            if (init.why === "version")
                root.addMessage(Translation.tr("This agent speaks another ACP version"), root.interfaceRole);
            else
                root.addMessage(Translation.tr("The agent's first answer could not be read"), root.interfaceRole);
            root.fail();
            return;
        }
        root.conn.initialized = true;
        root.conn.caps = init;
        const stored = root.sessionsData.current;
        let id = root.wantSession;
        // caelestia4: a current session of another folder (one /load opened there) only when this client had it last,
        // as after a Stop the agent did not answer or the idle stop
        const l = root.lastSession;
        const ownFolder = stored !== null && (stored.cwd === root.workDir || (l !== null && l.id === stored.sessionId && l.cwd === stored.cwd));
        if (id === "" && !root.wantNew && stored !== null && stored.agent === root.agent.name && ownFolder)
            id = stored.sessionId;
        root.openSession(id);
    }

    function mcpServers(): var {
        if (!(Config.options?.ai?.acp?.shellTools ?? true)) return [];
        const entry = Acp.mcpServerEntry("caelestia4", "/usr/bin/env", ["python3", "-I", root.shellMcpPath, "--approvals", root.approvalsDir]);
        return entry === null ? [] : [entry];
    }

    // A stored session: loaded (its history comes again) or resumed; else a new one
    function openSession(sessionId: string) {
        const refusal = root.policyRefusal();
        if (refusal !== "") {
            root.addMessage(refusal, root.interfaceRole);
            root.fail();
            return;
        }
        const caps = root.conn.caps;
        const own = sessionId !== "" && sessionId === root.ownReload;
        root.ownReload = "";
        root.discardTurn = false;
        root.wantNew = false;
        root.wantSession = "";
        root.setupPending = true;
        const startMode = root.agent.startMode;
        // caelestia4: a stored session opens in the folder its entry was saved with, not the agent's folder of now
        const cwd = sessionId !== "" ? (root.savedSessions.find(e => e.sessionId === sessionId)?.cwd ?? root.workDir) : root.workDir;
        const params = sessionId !== "" ? root.startParams(sessionId, cwd) : null;
        root.sessionCwd = params !== null ? cwd : root.workDir;
        if (params !== null && (caps.loadSession || caps.resume)) {
            root.clearTranscript();
            root.sess = Acp.newSession(sessionId, startMode);
            root.startHands();
            if (caps.loadSession) {
                Acp.beginReplay(root.sess);
                root.sendRequest("session/load", params, "load", { "sessionId": sessionId, "own": own });
            } else {
                root.sess.phase = "starting";
                root.sendRequest("session/resume", params, "resume", { "sessionId": sessionId, "own": own });
            }
        } else {
            root.sess = null;
            root.sendRequest("session/new", root.startParams(""), "new", {});
        }
        root.syncState();
    }

    function onSession(res, info) {
        if (res.error) {
            const kind = Acp.errorKind(res.error);
            if (kind === "auth") {
                root.addMessage(Translation.tr("The agent is not signed in. %1").arg(Translation.tr(root.agent.login)), root.interfaceRole);
                root.fail();
                return;
            }
            if (info.purpose !== "new") {
                // The stored session is gone: forget it, start a new one. caelestia4: only when the agent says it is
                // not found; another error (it may pass) keeps the entry for a later /load, and says why
                root.clearTranscript();
                if (kind === "not-found") {
                    root.forgetSession(info.sessionId);
                } else {
                    root.addMessage(Translation.tr("The session could not be loaded: %1. It stays in /load")
                        .arg(root.plainError(res.error.message)), root.interfaceRole);
                }
                root.sess = null;
                root.sessionCwd = root.workDir;
                root.sendRequest("session/new", root.startParams(""), "new", {});
                root.syncState();
                return;
            }
            root.addMessage(Translation.tr("The agent could not open a session: %1").arg(root.plainError(res.error.message)), root.interfaceRole);
            root.fail();
            return;
        }
        const result = res.result ?? {};
        if (info.purpose === "new") {
            const sid = typeof result.sessionId === "string" ? result.sessionId : "";
            if (Acp.sessionParams(root.workDir, [], sid) === null) {
                root.addMessage(Translation.tr("The agent's answer could not be read"), root.interfaceRole);
                root.fail();
                return;
            }
            root.sess = Acp.newSession(sid, root.agent.startMode);
            root.startHands();
            root.sess.phase = "starting";
            // Its message keys start again from 1: the map of the session before must not hide them
            root.keyToId = ({});
            root.idToKey = ({});
        }
        const guard = Acp.applySessionResult(root.sess, result);
        if (info.purpose !== "new") {
            // What was said before is in the model's context again. Not when this client restarted the agent itself to
            // apply new options (restartForOptions): that session's own taint reasons come back exactly (pendingTaints)
            if (info.own !== true) Acp.addTaint(root.sess, "loaded-chat");
            // Loaded here again: no longer handed off (/load checked the CLI's registry first)
            if (root.agent !== null && root.sessionMark(root.sess.id, root.agent.name, "handedOffAt") !== "") {
                root.setMark(root.sess.id, root.agent.name, "handedOffAt", undefined);
                root.saveSessions();
            }
            if (info.purpose === "resume")
                root.addMessage(Translation.tr("Earlier messages of this session are not shown"), root.interfaceRole);
            root.finishTurnMessages();
            root.flushIds(); // the replay's messages, in one copy of the list
            for (const id of root.messageIDs) if (root.messageByID[id]) root.messageByID[id].done = true;
        }
        root.syncState();
        if (guard !== null) {
            root.onGuard(guard);
            return;
        }
        if (info.purpose !== "new") {
            root.setupDone(); // a loaded session keeps its mode (unless it is one that does not ask: guarded above)
            return;
        }
        const target = Acp.startModeFor(root.sess, root.agent.startMode);
        if (target === null) {
            root.addMessage(Translation.tr("This agent has no mode that asks before acting, so it was stopped"), root.interfaceRole);
            root.fail();
            return;
        }
        if (target === "" || target === Acp.currentMode(root.sess)) {
            root.setupDone();
            return;
        }
        root.sendModeRequest(Acp.modeRequest(root.sess, target), "startMode");
    }

    function onModeResult(res, info) {
        if (root.sess === null) return;
        if (info.purpose === "startMode") Acp.guardAnswered(root.sess);
        if (res.error) {
            root.addMessage(Translation.tr("The agent refused the change: %1").arg(root.plainError(res.error.message)), root.interfaceRole);
            // The mode a session starts in must be one that asks: without it, no prompt
            if (info.purpose === "startMode") root.fail();
            return;
        }
        let guard;
        if (Array.isArray(res.result?.configOptions)) {
            guard = Acp.applyConfigOptions(root.sess, res.result.configOptions);
        } else {
            // session/set_mode answers {}: its success is the mode asked for. A set_config_option answer without the
            // list confirms nothing (the updates before it may have)
            if (info.configId === "" && info.target) Acp.setCurrentMode(root.sess, info.target);
            guard = Acp.guardMode(root.sess);
        }
        root.syncState();
        if (guard !== null) {
            root.onGuard(guard);
            return;
        }
        if (info.purpose !== "startMode" || !root.setupPending) return;
        // Ready only once the agent reports the mode asked for: one that accepted the request and stayed in Auto (a
        // policy, a bug) would otherwise get prompts in a mode that asks less
        if (Acp.confirmed(root.sess, info.configId, info.target)) {
            root.setupDone();
            return;
        }
        root.addMessage(Translation.tr("The agent did not move its session to a mode that asks before acting, so it was stopped"), root.interfaceRole);
        root.fail();
    }

    function flushNotes() {
        for (const note of root.notesAfterStart) root.addMessage(note, root.interfaceRole);
        root.notesAfterStart = [];
    }

    function setupDone() {
        root.checkRecipient();
        if (root.status === "off" || root.status === "error") return;
        if (root.wantNew) {
            // /new or /clear came while this session was being opened
            root.openSession("");
            return;
        }
        root.setupPending = false;
        root.status = "ready";
        idleStop.restart();
        root.flushNotes();
        if (root.sess !== null) for (const r of root.pendingTaints) Acp.addTaint(root.sess, r);
        root.pendingTaints = [];
        root.syncState();
        if (root.queuedText !== "") {
            const text = root.queuedText;
            root.queuedText = "";
            root.sendUserMessage(text);
        }
    }

    function onPromptResult(res) {
        if (root.sess === null) return;
        const r = Acp.phaseOnPromptResult(root.sess, res);
        if (r === null) return;
        cancelWait.stop();
        idleStop.restart(); // the turn is over: idle from here
        for (const l of r.lines) root.writeLine(l);
        root.applyEffects(r.effects);
        root.finishTurnMessages();
        root.closeTurnOutcome(r.stopReason, r.error !== null);
        if (root.discardTurn) {
            // The chat was cleared: a new session follows, and nothing of this turn is shown
        } else if (r.notice === "auth")
            root.addMessage(Translation.tr("The agent is not signed in. %1").arg(Translation.tr(root.agent.login)), root.interfaceRole);
        else if (r.notice === "error")
            root.addMessage(Translation.tr("The agent could not answer: %1").arg(root.plainError(r.error.message)), root.interfaceRole);
        else if (r.notice === "max_tokens")
            root.addMessage(Translation.tr("The agent stopped: its reply reached the length limit"), root.interfaceRole);
        else if (r.notice === "max_turn_requests")
            root.addMessage(Translation.tr("The agent stopped: it reached its limit of steps for one message"), root.interfaceRole);
        else if (r.notice === "refusal")
            root.addMessage(Translation.tr("The agent refused to go on with this message"), root.interfaceRole);
        else if (r.notice !== "")
            root.addMessage(Translation.tr("The agent stopped for a reason the sidebar does not know"), root.interfaceRole);
        else if (r.stopReason === "cancelled")
            root.addMessage(Translation.tr("Stopped."), root.interfaceRole);
        // The agent stores a session once it has had a prompt: from now on it can be loaded again
        if (r.error === null) root.storeSession();
        root.syncState();
        if (r.notice === "auth") {
            // Signed out. The agent is stopped, so the next message starts it again and it reads the login
            // made meanwhile (a running agent keeps the account it started with). A /new asked during the turn still
            // holds (wantNew)
            root.afterTurn = "";
            // A stored session is loaded on that start, which clears the chat: the not-signed-in line and the
            // message the agent refused (not in its history) would be gone without a word
            if (root.sess !== null && root.sessionsData.current?.sessionId === root.sess.id)
                root.notesAfterStart = [...root.notesAfterStart, Translation.tr("Your last message was not answered: the agent was not signed in. Send it again")];
            root.stopAgent();
            return;
        }
        if (root.afterTurn === "new") {
            root.afterTurn = "";
            root.startNewSession();
        }
    }

    // An error text of the agent's, as plain text: in a fence, which it can't close
    function plainError(message): string {
        const text = String(message ?? "").trim();
        return text.length === 0 ? Translation.tr("(no reason given)") : "\n\n" + "```\n" + Safety.breakFences(text) + "\n```";
    }

    function startNewSession() {
        // Not loaded again on the next start (also when the agent is restarted before the turn ends), nor handed off
        root.lastSession = null;
        root.sessionsData.current = null;
        root.saveSessions();
        root.wantNew = true;
        root.ownReload = "";
        if (root.turnRunning()) {
            root.afterTurn = "new";
            root.stopTurn();
            return;
        }
        if (root.status === "ready" && !root.setupPending && root.conn?.initialized) {
            root.openSession("");
        } else if (root.status !== "starting" && !root.setupPending) {
            root.sess = null;
            root.syncState();
        }
        // While the agent starts or opens a session: setupDone() opens a new one after it
    }

    // ---- the agent process

    function fail() {
        root.flushNotes();
        root.stopAgent();
        root.status = "error";
        root.syncState();
    }

    function stopAgent() {
        cancelWait.stop();
        root.setupPending = false;
        if (root.procAlive) {
            root.stopping = true;
            if (root.sess !== null && Acp.isBusy(root.sess) && root.sess.phase !== "replaying")
                root.writeLine(Acp.notify("session/cancel", { "sessionId": root.sess.id }));
            agentProc.running = false; // TERM to timeout, then the relay ends the agent's group
            agentKill.restart();
        }
        root.resetConnection();
        root.status = "off";
        root.syncState();
    }

    function resetConnection() {
        if (root.sess !== null && root.agent !== null)
            root.lastSession = { "id": root.sess.id, "cwd": root.sessionCwd || root.workDir, "agent": root.agent.name,
                "freshContext": root.sess.freshContext === true, "taintReasons": root.sess.taintReasons.slice() };
        root.finishTurnMessages();
        root.discardTurn = false;
        root.conn = null;
        root.sess = null;
        root.startCfg = null;
        root.sessionSig = "";
        root.reqInfo = ({});
    }

    function onAgentExit(exitCode: int) {
        const wasStopping = root.stopping;
        const early = !(root.conn?.initialized ?? false) && Date.now() - root.startedAt < 2000;
        const init = root.conn?.initialized ?? false;
        root.procAlive = false;
        root.stopping = false;
        agentKill.stop();
        idleStop.stop();
        console.log(`[AcpClient] agent ended (exit code ${exitCode})`);
        // panic.json says no agent runs; right after a panic only later, so agent-panic.py still reads the pid
        root.agentStartTicks = 0;
        if (Date.now() - root.panicAt < 3000) panicReset.restart();
        else root.writePanicFile();
        if (root.restartAfterExit) {
            root.restartAfterExit = false;
            root.resetConnection();
            root.status = "off";
            root.ensureStarted();
            return;
        }
        if (wasStopping) {
            // A hand-off waits for this end: the registry is read now, then the terminal opens
            if (root.handoff !== null) root.checkRegistry("handoff", root.handoff.id);
            return;
        }
        if (root.queuedText !== "") {
            root.queuedText = "";
            root.pendingTaints = [];
            root.addMessage(Translation.tr("Your message was not sent"), root.interfaceRole);
        }
        if (exitCode === 126 || exitCode === 127 || (!init && early)) {
            const install = root.agent?.install ?? "";
            root.addMessage(install !== "" ? Translation.tr("The agent is not installed. Install it with: %1").arg(install)
                : Translation.tr("The agent could not be started. Check its command in Nexus (Panels > Assistant > Advanced)"), root.interfaceRole);
            root.resetConnection();
            root.status = "error";
        } else if (root.status !== "error") {
            root.addMessage(Translation.tr("The agent ended (exit code %1). Your next message starts it again").arg(exitCode), root.interfaceRole);
            root.resetConnection();
            root.status = "off";
        } else {
            root.resetConnection();
        }
        root.syncState();
    }

    // ---- files

    // sessions.json: read once per start, through a FileView made for the read (Ai.qml chatFileComponent: one
    // FileView whose path changes gives back stale text)
    property Component readFileComponent: FileView {
        blockLoading: true
        printErrors: false
    }

    property bool sessionsLoaded: false
    function readSessions() {
        // The file is still on its way to the disk (a restart right after a save): what is there now is older than what
        // is in memory, and the next save would make the loss of the difference final
        if (!root.sessionsLoaded || !root.saving()) root.sessionsData = root.sessionsOnDisk();
        root.sessionsLoaded = true;
        root.refreshSaved();
    }

    function sessionsOnDisk() {
        const f = root.readFileComponent.createObject(root, { "path": root.sessionsPath });
        const text = f.text();
        f.destroy();
        return Present.readSessions(text);
    }

    function refreshSaved() {
        // Each entry checked by acp.js (cleanEntry, through indexFind): the file is ours, but a bad entry is dropped
        root.savedSessions = (root.sessionsData.sessions ?? []).map(e => Acp.indexFind([e], root.agentName, e?.cwd)).filter(e => e !== null);
    }

    function saveSessions() {
        // A new chat asked for before the agent's first start: nothing was read yet, and the list on disk stays
        if (!root.sessionsLoaded) {
            root.sessionsData.sessions = root.sessionsOnDisk().sessions;
            root.sessionsLoaded = true;
        }
        root.writePrivate(root.sessionsPath, Present.sessionsText(root.sessionsData), "");
        root.refreshSaved();
    }

    function storeSession() {
        if (root.sess === null || root.agent === null) return;
        const entry = { "agent": root.agent.name, "sessionId": root.sess.id, "cwd": root.sessionCwd || root.workDir, "title": root.sess.title, "updatedAt": new Date().toISOString() };
        root.sessionsData.sessions = root.keepMarks(root.sessionsData.sessions,
            Acp.indexAdd(root.sessionsData.sessions, entry, 50));
        if (root.sess.freshContext === true) root.setMark(root.sess.id, root.agent.name, "contextCleared", true);
        root.sessionsData.current = { "agent": entry.agent, "sessionId": entry.sessionId, "cwd": entry.cwd };
        root.saveSessions();
    }

    function forgetSession(sessionId) {
        if (typeof sessionId !== "string" || root.agent === null) return;
        root.sessionsData.sessions = root.keepMarks(root.sessionsData.sessions,
            Acp.indexForget(root.sessionsData.sessions, root.agent.name, sessionId));
        if (root.sessionsData.current?.sessionId === sessionId) root.sessionsData.current = null;
        root.saveSessions();
    }

    // Private files (the folder 0700, the file 0600: the session index, and the approval tokens shell-mcp.py checks
    // for exactly that), written one after the other. thenLine: sent to the agent once the file is on disk. release:
    // an approval's held answer ({ sess, conn, key, at, path, tool }), sent once the file is on disk only while that
    // very request is still held, in the same connection and session; else it is never sent and the file is removed
    property var writeQueue: []
    // (not a property: as a binding it was worked out once more while the client went away, with half of it gone)
    function saving(): bool { return privateWriter.running || root.writeQueue.length > 0; }
    function writePrivate(path: string, text: string, thenLine: string, release) {
        const argv = Present.privateWriteArgv(path, text);
        if (argv === null) {
            if (release) root.releaseApproval(release, false);
            else root.writeLine(thenLine);
            return;
        }
        root.writeQueue = [...root.writeQueue, { "argv": argv, "line": thenLine, "release": release ?? null }];
        if (!privateWriter.running) root.nextWrite();
    }
    function nextWrite() {
        while (root.writeQueue.length > 0) {
            const job = root.writeQueue[0];
            root.writeQueue = root.writeQueue.slice(1);
            // An approval whose request was cancelled while it waited in the queue: not written at all
            if (job.release && !root.stillHeld(job.release)) {
                root.releaseApproval(job.release, false);
                continue;
            }
            privateWriter.job = job;
            privateWriter.command = job.argv;
            privateWriter.running = true;
            return;
        }
    }
    function stillHeld(r): bool {
        return root.sess !== null && root.sess === r.sess && root.conn === r.conn && Acp.holdsTool(root.sess, r.tool);
    }
    // The approval's file is on disk (written true): the held answer goes now, or, when its request is gone, nothing
    // goes and the file is removed (queued, so it can't race a later write of the same name)
    function releaseApproval(r, written: bool) {
        const line = root.stillHeld(r) ? Acp.releaseAnswer(root.sess, r.key, r.at) : null;
        if (line !== null) {
            root.writeLine(line);
            root.refreshKey("tool:" + r.tool);
            root.syncState();
            return;
        }
        if (written) root.writeQueue = [{ "argv": ["rm", "-f", "--", r.path], "line": "", "release": null }].concat(root.writeQueue);
        if (root.sess !== null) root.syncState();
    }
    Process {
        id: privateWriter
        property var job: null
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0) console.warn("[AcpClient] a private file could not be written");
            const job = privateWriter.job;
            privateWriter.job = null;
            // Sent also when the file is missing: shell-mcp.py then refuses the change, which is the safe side
            if (job?.release) root.releaseApproval(job.release, true);
            else if (job?.line) root.writeLine(job.line);
            root.nextWrite();
        }
    }

    // The user's deny rules for commands (Ai.qml reads the same file; only "deny" is used here)
    property var commandRules: null
    FileView {
        path: `${Directories.shellConfig}/ai/command-rules.json`
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.commandRules = Safety.parseRules(text()).rules
        onLoadFailed: root.commandRules = null
    }

    Process {
        id: setupDirs
        property var agentCommand: []
        // Stopped and started again before the folders were made: Quickshell runs this once more after the run that is
        // on its way. Only that one counts. Going on after both would replace the connection of the agent that is
        // already starting, which would then stay on "starting"
        property bool again: false
        onExited: (exitCode, exitStatus) => {
            if (setupDirs.again) {
                setupDirs.again = false;
                return;
            }
            root.checkRecipient();
            if (root.status !== "starting") return; // stopped meanwhile
            if (exitCode !== 0) {
                root.addMessage(Translation.tr("The agent's folders could not be made"), root.interfaceRole);
                root.status = "error";
                root.syncState();
                return;
            }
            root.readSessions();
            root.armStamp();
            root.conn = Acp.newConn();
            root.reqInfo = ({});
            root.loggedBad = false;
            agentProc.workingDirectory = root.workDir;
            agentProc.command = setupDirs.agentCommand;
            root.startedAt = Date.now();
            // A switch can arrive before onStarted. Reserve this process until its exit callback.
            root.procAlive = true;
            agentProc.running = true;
        }
    }

    // caelestia4: a /load's folder checked (checkLoadCwd): there, the load goes on; gone, it is said and the entry stays
    Process {
        id: loadCwdProc
        property string sessionId: ""
        property string cwd: ""
        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0) {
                root.loadCwdOk = { "id": loadCwdProc.sessionId, "at": Date.now() };
                root.loadSession(loadCwdProc.sessionId);
            } else {
                root.say(Translation.tr("The folder of this session is gone: %1. The session stays in /load")
                    .arg(Present.label(loadCwdProc.cwd)));
            }
        }
    }

    // The CLI's live registry, read for a hand-off (after the agent's end) or a /load of a handed-off session
    Process {
        id: registryProc
        property string purpose: ""
        property string sessionId: ""
        stdout: StdioCollector {
            id: registryOut
        }
        onExited: (exitCode, exitStatus) => {
            let r = null;
            try {
                r = exitCode === 0 ? JSON.parse(registryOut.text) : null;
            } catch (e) {
                r = null;
            }
            const state = ["free", "held", "unreadable"].indexOf(r?.state) >= 0 ? r.state : "unreadable";
            const pid = state === "held" && Number.isInteger(r.pid) ? r.pid : 0;
            const id = registryProc.sessionId;
            if (registryProc.purpose === "handoff") {
                root.finishHandoff(state, pid);
            } else if (registryProc.purpose === "load") {
                if (state === "held") {
                    root.say(Translation.tr("This session is open in a terminal. Close it there first."));
                } else if (state === "unreadable") {
                    root.loadConfirm = { "id": id, "at": Date.now() };
                    root.say(Translation.tr("If the terminal is closed, run %1load %2 again").arg("/").arg(id));
                } else {
                    root.loadConfirm = { "id": id, "at": Date.now() };
                    root.loadSession(id);
                }
            }
        }
    }

    Process {
        id: agentProc
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => root.onLine(line)
        }
        // The relay prints the agent's stderr only when it ends right after its start, with emails taken out. Not
        // logged either way: it can still name the account's organisation
        stderr: SplitParser {
            onRead: line => {}
        }
        // FailedToStart only emits runningChanged. Normal exits already cleared procAlive in onExited.
        onRunningChanged: if (!running && root.procAlive) root.onAgentExit(126)
        onStarted: {
            root.agentPid = agentProc.processId ?? 0;
            root.agentStartTicks = root.procStartTicks(root.agentPid);
            root.writePanicFile();
            if (root.stopping || root.conn === null) {
                agentProc.running = false;
                return;
            }
            console.log("[AcpClient] agent started");
            idleStop.restart();
            root.sendRequest("initialize", Acp.initializeParams("2"), "init", {});
        }
        onExited: (exitCode, exitStatus) => root.onAgentExit(exitCode)
    }

    // panic.stamp, written by agent-panic.py. A FileView sees the file appear only while its folder exists: watched
    // again once the agent's folders are made (armStamp)
    FileView {
        id: stampView
        path: root.stampPath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.onStamp(text())
        onLoadFailed: error => {
            if (root.stampAt < 0) root.stampAt = 0;
        }
    }

    // No stamp read yet (its folder may not have existed): watched again, and the stamp there now is old news
    function armStamp() {
        if (root.stampAt !== 0) return;
        root.stampAt = -1;
        stampView.path = "";
        stampView.path = root.stampPath;
    }

    // Hyprlock (screenLocked): started by the shell's lock() just now counts as up at once, as hyprlock takes a moment
    // to start; after that only a running one does
    Connections {
        target: GlobalStates
        function onHyprlockAtChanged() {
            if (root.lockWatch) root.hyprlockUp = true;
        }
    }
    Timer {
        id: lockPoll
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: root.lockWatch
        onTriggered: if (!lockProbe.running) lockProbe.running = true
    }
    // checkYdotool(): 0 is active
    Process {
        id: ydotoolProbe
        command: ["systemctl", "--user", "is-active", "--quiet", "ydotool.service"]
        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0) root.ydotoolStopped = false;
        }
    }

    // pgrep: 0 found, 1 none (still up within 10 s of the shell starting Hyprlock: it takes a moment to start);
    // anything else (pgrep missing or failing) changes nothing. Only a live process counts (-r): a hyprlock that ended
    // stays a zombie, still named hyprlock, until its parent reaps it, which a parent that never does would make last.
    // A pgrep without -r (exit 2) is asked again without it
    Process {
        id: lockProbe
        command: ["sh", "-c", 'pgrep -r R,S,D,T,t,W,P,I -u "$(id -u)" -x -- "$1"; s=$?; [ "$s" -ne 2 ] && exit "$s"; '
            + 'exec pgrep -u "$(id -u)" -x -- "$1"', "sh", root.lockProgram]
        stdout: SplitParser { // the pids: only the exit code is read
            onRead: line => {}
        }
        onExited: (exitCode, exitStatus) => {
            if (!root.lockWatch) return;
            if (exitCode === 0) root.hyprlockUp = true;
            else if (exitCode === 1) root.hyprlockUp = Date.now() - GlobalStates.hyprlockAt <= 10000;
        }
    }

    // The strong computer-use state stays 5 s after the last approved call ended
    Timer {
        id: handsHold
        interval: 5000
        onTriggered: {
            root.handsWasActive = false;
            root.handsDirty = true;
            root.refreshHands();
        }
    }

    // After a panic the agent's end is written to panic.json later, so agent-panic.py started at the same time still
    // reads the pid it must kill. Not when another agent started meanwhile
    Timer {
        id: panicReset
        interval: 3000
        onTriggered: if (!root.procAlive) root.writePanicFile()
    }

    // The last resort after a stop: what is left of the group gets KILL. Only while the process still runs, so the pid
    // can't be another's
    Timer {
        id: agentKill
        interval: 4000
        onTriggered: {
            if (root.procAlive && root.agentPid > 1) Quickshell.execDetached(["kill", "-KILL", "--", `-${root.agentPid}`]);
        }
    }

    // Stop sent and no answer to the prompt in 10 s: the agent is restarted, and its session loaded again. The only
    // timer of a turn; it never answers a request
    Timer {
        id: cancelWait
        interval: 10000
        onTriggered: {
            if (root.sess === null || root.sess.phase !== "cancelling") return;
            root.notesAfterStart = [...root.notesAfterStart, Translation.tr("The agent did not stop within 10 seconds, so it was restarted")];
            root.restartAfterExit = true;
            root.stopAgent();
            if (!root.procAlive) {
                root.restartAfterExit = false;
                root.ensureStarted();
            }
        }
    }

    // 20 minutes with nothing to do: the agent is stopped (the session stays stored and is loaded on the next use).
    // Restarted by our requests, a turn's end and a session made ready, never by a line from the agent; never fires
    // into a turn or an open question (isBusyNow)
    Timer {
        id: idleStop
        interval: 20 * 60 * 1000
        onTriggered: {
            if (root.isBusyNow()) {
                idleStop.restart();
                return;
            }
            if (!root.procAlive) return;
            root.addMessage(Translation.tr("The agent was stopped after %1 minutes with nothing to do. Your next message starts it again")
                .arg(Math.round(idleStop.interval / 60000)), root.interfaceRole);
            root.stopAgent();
        }
    }

    // A shell reload kills only our direct child: the whole group goes here (timeout leads it; the relay then ends the
    // agent's own group)
    Component.onDestruction: {
        if (!root.procAlive) return;
        if (root.sess !== null && Acp.isBusy(root.sess) && root.sess.phase !== "replaying")
            agentProc.write(Acp.notify("session/cancel", { "sessionId": root.sess.id }));
        if (root.agentPid > 1) Quickshell.execDetached(["kill", "-TERM", "--", `-${root.agentPid}`]);
    }
}
