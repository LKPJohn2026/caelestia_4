pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common.functions as CF
import qs.modules.common
import qs.services
import qs.services.ai
import Quickshell
import Quickshell.Io
import QtQuick
import "acp.js" as Acp
import "present.js" as Present
import "../ai/safety.js" as Safety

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
    readonly property string agentName: Config.options?.ai?.acp?.agent ?? ""
    readonly property string modelId: "acp:" + root.agentName
    // An entry for AiMessage's header (the name; a Material symbol, as there is no icon file for an agent)
    readonly property var models: {
        const m = {};
        m[root.modelId] = { "name": root.agentName, "icon": "", "symbol": "terminal", "description": "" };
        return m;
    }
    property string sessionTitle: ""
    property string usageText: ""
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
        "loaded-chat": Translation.tr("a loaded session")
    })
    readonly property var words: ({
        "kinds": root.kindWords,
        "statuses": root.statusWords,
        "plan": Translation.tr("Plan"),
        "notes": { "stopped": Translation.tr("Stopped.") }
    })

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

    // ---- the connection: plain objects of acp.js (not bound: syncState() copies what the UI reads)
    property var conn: null
    property var sess: null
    property var agent: null // present.js agentConfig().agent of the running agent
    property string workDir: ""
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
    property int agentPid: 0
    property real startedAt: 0
    property bool loggedBad: false
    property bool discardTurn: false // the chat was cleared during a turn: the rest of it is not shown
    property var notesAfterStart: [] // lines shown once the restarted agent is up (a load clears the transcript)
    property var taintShown: [] // the taint reasons this chat has named in a line (once each, until it is cleared)

    // The AI policy, asked again on each use: Nexus can change it while the agent runs
    readonly property int aiPolicy: Config.options?.policies?.ai ?? 1
    onAiPolicyChanged: {
        if (!root.procAlive && root.status !== "starting") return;
        if (root.policyRefusal() === "") return;
        root.queuedText = "";
        root.addMessage(Translation.tr("The AI policy in Nexus no longer allows this agent, so it was stopped"), root.interfaceRole);
        root.stopAgent();
    }

    // "" when the policy allows the agent now, else the line that says why not
    function policyRefusal(): string {
        const found = Present.agentConfig(Config.options?.ai?.acp?.agents, root.agentName, root.aiPolicy, root.home);
        if (found.why === "policy-off") return Translation.tr("AI is turned off in Nexus (Panels > Assistant)");
        if (found.why === "local-only") return Translation.tr("Local models only: this agent is not marked local");
        return "";
    }

    // ---- public API

    function ensureStarted(): bool {
        if (root.status === "starting" || root.status === "ready") return true;
        if (root.procAlive) {
            // The agent before is still ending: start again once it has
            root.restartAfterExit = true;
            root.status = "starting";
            root.syncState();
            return true;
        }
        const found = Present.agentConfig(Config.options?.ai?.acp?.agents, root.agentName, Config.options?.policies?.ai ?? 1, root.home);
        if (!found.ok) {
            if (found.why === "local-only")
                root.addMessage(Translation.tr("Local models only: this agent is not marked local"), root.interfaceRole);
            else if (found.why === "policy-off")
                root.addMessage(Translation.tr("AI is turned off in Nexus (Panels > Assistant)"), root.interfaceRole);
            else if (found.why === "missing")
                root.addMessage(Translation.tr("No agent is named %1. Pick one with /agent").arg(Present.label(root.agentName)), root.interfaceRole);
            else
                root.addMessage(Translation.tr("The agent %1 has no command. Set it in Nexus (Panels > Assistant > Advanced)").arg(Present.label(root.agentName)), root.interfaceRole);
            root.status = "error";
            return false;
        }
        const argv = Present.relayArgv(root.relayPath, Config.options?.ai?.acp?.maxLineKiB ?? 4096, found.agent.argv);
        if (argv === null) {
            root.status = "error";
            return false;
        }
        root.agent = found.agent;
        root.workDir = found.agent.cwd !== "" ? found.agent.cwd : root.defaultWorkDir;
        root.status = "starting";
        root.syncState();
        // The folders first (private), then the stored sessions, then the agent
        const dirs = [root.acpState, root.approvalsDir];
        if (found.agent.cwd === "") dirs.push(root.defaultWorkDir);
        setupDirs.agentCommand = argv;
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
        if (root.status !== "ready" || root.setupPending || root.sess === null) {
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
        root.addLocalMessage(text, "user");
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
        for (const l of out.lines) root.writeLine(l);
        root.applyEffects(out.effects);
        cancelWait.restart();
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
        root.messageIDs = root.messageIDs.filter((_, i) => i !== index);
        delete root.messageByID[id];
        delete root.idToKey[id];
    }

    function addMessage(text, role) {
        if (String(text ?? "").length === 0) return;
        root.addLocalMessage(text, role);
    }

    function setAgent(name: string): bool {
        if (Present.agentNames(Config.options?.ai?.acp?.agents).indexOf(name) < 0) {
            root.addMessage(Translation.tr("No agent is named %1").arg(Present.label(name)), root.interfaceRole);
            return false;
        }
        if (name === root.agentName) return true;
        root.stopAgent();
        Config.options.ai.acp.agent = name;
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
        root.wantSession = entry.sessionId;
        root.wantNew = false;
        if (root.status === "ready" && root.conn?.initialized) root.openSession(entry.sessionId);
        else if (root.status !== "starting") root.ensureStarted();
        return true;
    }

    // The permission box's view of this message's held request (acp.js permissionView), or null
    function pendingPermission(message): var {
        root.permissionsVersion;
        const key = root.permissionKeyOf(message);
        return key === "" ? null : Acp.permissionView(root.sess, key);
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
        const line = Acp.answerPermission(root.sess, key, optionId, at, approval !== null);
        if (line === null) return false;
        if (approval !== null) {
            const path = `${root.approvalsDir}/${approval.toolCallId}.json`;
            root.writePrivate(path, Present.approvalText(approval, Date.now()), "",
                { "sess": root.sess, "conn": root.conn, "key": key, "at": at, "path": path, "tool": toolCallId });
        } else {
            root.writeLine(line);
        }
        root.refreshKey("tool:" + toolCallId);
        root.syncState();
        return true;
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

    function addLocalMessage(text, role) {
        const m = root.aiMessageComponent.createObject(root, {
            "role": role,
            "content": text,
            "rawContent": text,
            "model": role === "assistant" ? root.modelId : "",
            "thinking": false,
            "done": true
        });
        const id = root.newId();
        m.objectName = id;
        root.messageByID[id] = m;
        root.addId(id);
        root.flushIds(); // a line of ours shows at once (and after what the agent sent before it)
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
        root.flushIds();
        for (const id of root.messageIDs) root.messageByID[id]?.destroy();
        root.messageIDs = [];
        root.messageByID = ({});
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
            "capOutput": Safety.capOutput,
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
            "done": m.kind === "tool" ? (!running || Present.toolDone(entry)) : !running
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
            if (e.op === "add") root.addFromKey(e.key);
            else if (e.op === "change") root.refreshKey(e.key);
            else if (e.op === "cancel") {
                // acp.js stopped the turn (a bypass-like mode, or the session's cap): send what it says
                for (const l of e.lines) root.writeLine(l);
                cancelWait.restart();
                cancelled = true;
            } else if (e.op === "guard") {
                root.sendModeRequest(e.request, "startMode");
                guarded = true;
            } else if (e.op === "stop") {
                root.stopForBypass();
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
        const n = Acp.onNotification(root.sess, p.msg);
        if (n.line) root.writeLine(n.line);
        root.applyEffects(n.effects);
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
        if (match === null) return;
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
        if (id === "" && !root.wantNew && stored !== null && stored.agent === root.agent.name && stored.cwd === root.workDir)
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
        root.discardTurn = false;
        root.wantNew = false;
        root.wantSession = "";
        root.setupPending = true;
        const startMode = root.agent.startMode;
        const params = sessionId !== "" ? Acp.sessionParams(root.workDir, root.mcpServers(), sessionId) : null;
        if (params !== null && (caps.loadSession || caps.resume)) {
            root.clearTranscript();
            root.sess = Acp.newSession(sessionId, startMode);
            if (caps.loadSession) {
                Acp.beginReplay(root.sess);
                root.sendRequest("session/load", params, "load", { "sessionId": sessionId });
            } else {
                root.sess.phase = "starting";
                root.sendRequest("session/resume", params, "resume", { "sessionId": sessionId });
            }
        } else {
            root.sess = null;
            root.sendRequest("session/new", Acp.sessionParams(root.workDir, root.mcpServers()), "new", {});
        }
        root.syncState();
    }

    function onSession(res, info) {
        if (res.error) {
            const kind = Acp.errorKind(res.error);
            if (kind === "auth") {
                root.addMessage(Translation.tr("The agent is not signed in. %1").arg(root.agent.login), root.interfaceRole);
                root.fail();
                return;
            }
            if (info.purpose !== "new") {
                // The stored session is gone (or can't be opened): forget it, start a new one
                root.forgetSession(info.sessionId);
                root.clearTranscript();
                root.sess = null;
                root.sendRequest("session/new", Acp.sessionParams(root.workDir, root.mcpServers()), "new", {});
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
            root.sess.phase = "starting";
            // Its message keys start again from 1: the map of the session before must not hide them
            root.keyToId = ({});
            root.idToKey = ({});
        }
        const guard = Acp.applySessionResult(root.sess, result);
        if (info.purpose !== "new") {
            // What was said before is in the model's context again
            Acp.addTaint(root.sess, "loaded-chat");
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
        if (root.wantNew) {
            // /new or /clear came while this session was being opened
            root.openSession("");
            return;
        }
        root.setupPending = false;
        root.status = "ready";
        idleStop.restart();
        root.flushNotes();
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
        if (root.discardTurn) {
            // The chat was cleared: a new session follows, and nothing of this turn is shown
        } else if (r.notice === "auth")
            root.addMessage(Translation.tr("The agent is not signed in. %1").arg(root.agent.login), root.interfaceRole);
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
        // Not loaded again on the next start (also when the agent is restarted before the turn ends)
        root.sessionsData.current = null;
        root.saveSessions();
        root.wantNew = true;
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
        root.finishTurnMessages();
        root.discardTurn = false;
        root.conn = null;
        root.sess = null;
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
        if (root.restartAfterExit) {
            root.restartAfterExit = false;
            root.resetConnection();
            root.status = "off";
            root.ensureStarted();
            return;
        }
        if (wasStopping) return;
        if (root.queuedText !== "") {
            root.queuedText = "";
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

    function readSessions() {
        const f = root.readFileComponent.createObject(root, { "path": root.sessionsPath });
        const text = f.text();
        f.destroy();
        root.sessionsData = Present.readSessions(text);
        root.refreshSaved();
    }

    function refreshSaved() {
        // Each entry checked by acp.js (cleanEntry, through indexFind): the file is ours, but a bad entry is dropped
        root.savedSessions = (root.sessionsData.sessions ?? []).map(e => Acp.indexFind([e], root.agentName, e?.cwd)).filter(e => e !== null);
    }

    function saveSessions() {
        root.writePrivate(root.sessionsPath, Present.sessionsText(root.sessionsData), "");
        root.refreshSaved();
    }

    function storeSession() {
        if (root.sess === null || root.agent === null) return;
        const entry = { "agent": root.agent.name, "sessionId": root.sess.id, "cwd": root.workDir, "title": root.sess.title, "updatedAt": new Date().toISOString() };
        root.sessionsData.sessions = Acp.indexAdd(root.sessionsData.sessions, entry, 50);
        root.sessionsData.current = { "agent": entry.agent, "sessionId": entry.sessionId, "cwd": entry.cwd };
        root.saveSessions();
    }

    function forgetSession(sessionId) {
        if (typeof sessionId !== "string" || root.agent === null) return;
        root.sessionsData.sessions = Acp.indexForget(root.sessionsData.sessions, root.agent.name, sessionId);
        if (root.sessionsData.current?.sessionId === sessionId) root.sessionsData.current = null;
        root.saveSessions();
    }

    // Private files (the folder 0700, the file 0600: the session index, and the approval tokens shell-mcp.py checks
    // for exactly that), written one after the other. thenLine: sent to the agent once the file is on disk. release:
    // an approval's held answer ({ sess, conn, key, at, path, tool }), sent once the file is on disk only while that
    // very request is still held, in the same connection and session; else it is never sent and the file is removed
    property var writeQueue: []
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
        onExited: (exitCode, exitStatus) => {
            if (root.status !== "starting") return; // stopped meanwhile
            if (exitCode !== 0) {
                root.addMessage(Translation.tr("The agent's folders could not be made"), root.interfaceRole);
                root.status = "error";
                root.syncState();
                return;
            }
            root.readSessions();
            root.conn = Acp.newConn();
            root.reqInfo = ({});
            root.loggedBad = false;
            agentProc.workingDirectory = root.workDir;
            agentProc.command = setupDirs.agentCommand;
            root.startedAt = Date.now();
            agentProc.running = true;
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
        onStarted: {
            root.procAlive = true;
            root.agentPid = agentProc.processId ?? 0;
            console.log("[AcpClient] agent started");
            idleStop.restart();
            root.sendRequest("initialize", Acp.initializeParams("2"), "init", {});
        }
        onExited: (exitCode, exitStatus) => root.onAgentExit(exitCode)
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
