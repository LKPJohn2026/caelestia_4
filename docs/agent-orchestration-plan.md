# Multi-agent orchestration for the caelestia_4 agent bar

**Proposed architecture · 13 December 2026 · [Reviewed revision fde146ef](https://github.com/LKPJohn2026/caelestia_4/commit/fde146efb47867412de9432f1d3722815255b2fc)**

**Decision in brief.** Extend the existing Assistant with one shell-level controller and a separate runner for each managed participant. First offer a preview and **Copy review brief**. Build the shared request list with stubs, then add an on-demand second opinion and parallel review through the same controller. Defer a background service until measured UI stalls, another client or a need to survive shell restarts justifies it.

[Commit plan and assignments](agent-orchestration-commits.md) · [Product and social research](agent-orchestration-research.md) · [Inventory](#what-is-actually-available) · [Source review](#what-must-change-in-the-existing-bar) · [Architecture](#architecture) · [Trade-offs](#why-this-design) · [Build sequence](#build-sequence-and-release-gates) · [Decisions](#decisions-for-the-maintainer)

## Recommendation

**Confirmed on 13 December 2026.** Keep the current chat and its **Built-in / Agent** choice. Use a **Review** menu. Offer **Ask both** and **Split review** before the first send. Defer monitoring existing terminals until managed reviews work. These choices follow the [second research pass](agent-orchestration-research.md).

**Confirmed on 14 December 2026.** Ship **Copy review brief** first. The user previews the exact content and explicitly copies it for use in another app. Copying starts no agent and sends nothing. Managed replies come later.

After an answer, **Second opinion** sends only the user’s question and selected evidence by default. **Check this answer** is a separate action for sharing the first agent’s response or a selected excerpt for critique.

**Single** and **Team** below describe internal execution paths. A normal chat stays on Single. A copy-only preview uses the input rules locally. A managed review uses the Team controller even if it adds just one fresh reviewer. The controller alone dispatches approved assignments. A lead may propose a next step or summarize selected text. **Synthesis is optional.** It adds a model assignment, may incur charges and shares selected content with the named lead.

| Decision | Proposed starting point | What it costs |
|---|---|---|
| Who coordinates | A fixed review workflow with an optional lead for synthesis | Fewer moving parts. New recipients and extra rounds require a decision. |
| Where it runs | A QML controller outside the views, with one isolated process per managed worker | Reuses the ACP state machine. Limits on concurrency and streaming protect the UI. A shell restart interrupts Team work. |
| Which agents connect | ACP v1 for compatible agents, native Codex app-server where useful, a limited HTTP worker for models, reviewed handoffs for other apps | Different capabilities remain visible. Each live adapter needs contract tests. |
| Who can change things | Start with verified read-only workers. Add one separately approved writer per project later. | Fewer parallel edits. No automatic merging or publishing. |
| What persists | Per-run metadata in a private runtime directory. Team content stays in memory by default. | Interrupted jobs can be identified while the login lasts. Durable history is a later choice. |

### What the user sees

**First release.** Review is off by default. After an answer, choose **Second opinion** or **Check this answer**, inspect the brief and select **Copy review brief**. Report **Copied** only on success. Cancelling leaves the clipboard unchanged. The shell does not know whether another app received the brief or answered.

**Once managed review is available**

1. Choose a review action. Show each role, provider, model status, account route, project and destination. Distinguish concurrent workers from the estimated total number of assignments. A folder establishes a root. Select the files or diff separately.
2. Preview the original question, the exact outgoing assignment and any selected local edits for each recipient. With two eligible routes, **Send to Claude and Codex** is an example of an explicit dispatch. A saved recipient list never sends by itself.
3. **Review requests** lists unresolved questions and permissions first. One waiting participant leaves the other free to finish. A request cannot steal focus, redirect a draft or clear on inspection.
4. Read attributed replies side by side or stacked. Local comparison uses no extra model. To request synthesis, preview the actual excerpts, then choose **Send to Claude for synthesis** or a different named recipient. Mark external content, preserve originals and leave unresolved differences to the user.
5. **Stop this turn** preserves partial output for the next message in the original chat. **Second opinion** always starts fresh, even with the same provider. It never inherits the stopped turn.

| Action | Input and recipients | Result |
|---|---|---|
| **Second opinion** | A fresh reviewer gets only the user’s question and selected evidence. Exclude the first answer, summaries of it and chat history. | An independent response. Mark differing inputs or earlier live history as **Different context**. |
| **Check this answer** | Preview the recipient and the full answer or excerpt the user chooses to share alongside the question and selected evidence. | A critique linked to the text shared. |
| **Ask both** | Two fresh reviewers get identical approved inputs up front. | Two attributed answers with evidence. Show unresolved differences without ranking models or inferring agreement from silence. |
| **Split review** | Two fresh reviewers get separate checks against the same frozen base, each with an approved evidence subset. | Show coverage by check. A missing reply leaves that check **Unchecked**. |

Switching views preserves drafts, recipients and history. Never broadcast slash commands. **Super+Ctrl+A** keeps its existing Single ACP destination. During review, **Super+Ctrl+Shift+A** asks you to select a Single session first. Never transfer a hidden session. Dictation stages text for the focused draft.

**Managed review boundary.** Prove the queue with stubs, then qualify one fresh, read-only route for a second opinion and a second route for parallel review. With one eligible worker, allow a reviewed manual reply alongside it. With none, show setup and handoff options. Existing terminal, editor and desktop conversations stay with their owners.

## What is actually available

This snapshot covers executable paths, desktop entries, package metadata and the selected shell profile on 13 December. Credentials were not inspected. The checks did not start local models or submit work to every product. Recheck availability on each machine.

| Surface found | Evidence and boundary | Proposed route |
|---|---|---|
| Built-in Assistant | [Ai.qml](../dots/.config/quickshell/ii/services/Ai.qml#L89) owns its chat, notes, prompt, model state and command loop. The model list includes Gemini, custom entries and Ollama discovery. | Keep existing Single behavior. Add a fresh, tool-free HTTP context for Team. Never borrow the live chat or silently append its notes. |
| Claude Code 2.1.346 | The CLI worked for this review. The active shell profile selects Claude over ACP. Its separately pinned [0.114.0 adapter](../dots/.config/quickshell/ii/agents/acp/claude/package.json) was absent at the configured path. Zed manages its own copies. | Show **Adapter needed**. Review [adapter setup](agents.md#install-and-sign-in) and the authentication gate below. Do not borrow an editor cache or install on discovery. The [adapter uses the Claude Agent SDK](https://github.com/agentclientprotocol/claude-agent-acp). |
| Codex CLI 0.177.4 | Generated the installed schema and completed an isolated stdio handshake. Authentication and inference were not tested. | Prefer [Codex app-server](https://developers.openai.com/codex/app-server) for typed approvals and thread controls. Evaluate [codex-acp](https://github.com/agentclientprotocol/codex-acp) if a shared protocol outweighs the additional package and translation. Deduplicate both routes under one Codex identity. |
| Grok Build desktop, packaged as Cursor 3.34.14 | The editor is present. The installed `grok-build` link has no target. No usable `grok`, `agent` or `cursor-agent` command surfaced on PATH. | Begin with a manual editor handoff. If installed separately, test [Grok Build’s `grok agent stdio`](https://docs.grok.com/build/cli/headless-scripting) against the same ACP contract. A menu entry does not establish CLI support. |
| Grok Bot, Claude Desktop and ChatGPT Desktop | Installed desktop surfaces. No supported way to control their existing chats was verified. Grok Bot is separate from Grok Build. [Grok Bot’s app guide](https://docs.grok.com/grok-bot/computer-and-apps) describes connecting tools to the bot. | **Open app** or **Copy reviewed brief**, then explicitly import a reply. No scraping, keystroke automation, transcript mining or claim of remote cancellation. |
| [Zed](https://zed.dev/docs/ai/external-agents) and VSCodium | Editor hosts. A hosted agent may already have another controller. | Open the project or a reviewed patch. Only register an underlying agent separately if it exposes a supported worker interface. |
| Ollama 0.40.22 and LM Studio 0.4.31 | Runtimes installed. A running endpoint, loaded model and inference availability were not established. | Opt-in discovery using the [Ollama helper](../dots/.config/quickshell/ii/scripts/ai/show-installed-ollama-models.sh) and [LM Studio’s model listing](https://lmstudio.ai/docs/developer/openai-compat/models). Label the model and endpoint separately. A model is a worker only when the shell supplies its task loop. |

**Discovery states** are *Detected*, *Adapter needed*, *Setup needed*, *Ready*, *Blocked by policy*, *Handoff only* and *Unavailable*. Track transport, authentication, tested capabilities and locality independently. An executable or successful handshake alone never earns **Ready**. A disabled profile stays disabled. Use an explicit **Test connection** action when a probe might launch an agent, load a model, contact a provider or cost money.

**Connection type is separate from readiness.** **Open app** launches an app without copying or sending anything. **Copy reviewed brief** is a separate action. **Managed** means the controller owns an identifiable run and can enforce its advertised controls. A later opt-in **Watch** connection might report a waiting terminal and provide a return target. It grants no authority over a session. [Desktop comparisons](agent-orchestration-research.md#the-closest-desktop-examples) illustrate the distinction.

Other agents can register through a versioned profile. User-installed skills, MCP servers and account connectors are resources an agent may use. They do not become independent recipients. No automatic access to Notion, Obsidian, mail or browser sessions follows from joining a team.

**Provider sign-in is a release gate.** Successful use of the Claude CLI here does not establish entitlement for a distributed SDK integration. Follow [Anthropic’s integration guidance](https://code.claude.com/docs/en/legal-and-compliance) for an API or supported provider route. Do not collect account tokens, promise subscription coverage or silently fall back to paid API calls. Show who handles authentication and billing before the first request.

## What must change in the existing bar

| Current behavior and evidence | Consequence for a team |
|---|---|
| [AiChat.qml](../dots/.config/quickshell/ii/modules/caelestia/assistant/AiChat.qml#L35) chooses one global backend. [Changing ACP agent](../dots/.config/quickshell/ii/services/acp/AcpClient.qml#L624) stops the old process and clears the transcript. The [drawer loader](../dots/.config/quickshell/ii/modules/caelestia/assistant/Wrapper.qml#L44) unloads its content. | Selecting a teammate must only change the view. Own the team, drafts, permissions and work outside the drawer, detached window and monitor. Do not implement routing by flipping `ai.backend` or calling `/agent`. |
| [Nexus writes the selected name](../dots/.config/quickshell/ii/modules/caelestia/nexus/pages/panels/AssistantPanel.qml#L36). The [label](../dots/.config/quickshell/ii/services/acp/AcpClient.qml#L50) and [policy check](../dots/.config/quickshell/ii/services/acp/AcpClient.qml#L264) use the live setting. The [process](../dots/.config/quickshell/ii/services/acp/AcpClient.qml#L317) keeps the launched profile. The [session signature](../dots/.config/quickshell/ii/services/acp/AcpClient.qml#L1081) covers only some options. | **Fix before adding a second profile.** A changed default can relabel a connection that is still serving the old agent. Display and authorize the bound identity. Apply changes to new runs, or explicitly stop and reconnect. Revocation takes effect immediately. |
| [Creating AiChat](../dots/.config/quickshell/ii/modules/caelestia/assistant/AiChat.qml#L48) can start the selected ACP profile and consumes staged handoff text and dictation. [SidebarLeftContent](../dots/.config/quickshell/ii/modules/caelestia/assistant/SidebarLeftContent.qml#L114) instantiates it. | Add a request-list entry path before loading the Single composer. Opening a decision from a closed drawer must neither start a different profile nor consume a pending draft, clipboard item or transcript. |
| The [message-area approval pill](../dots/.config/quickshell/ii/modules/caelestia/assistant/AiChat.qml#L944) scrolls to the latest request. The [permission card](../dots/.config/quickshell/ii/modules/caelestia/assistant/aiChat/AcpPermissionBox.qml#L15) calls a singleton. [Shell settings approvals](../dots/.config/quickshell/ii/scripts/caelestia4/shell-mcp.py#L129) use a tool ID inside a directory. | A permission belongs to a particular execution and connection. Give every card a unique binding, a visible origin and an expiry. No shared “most recent request” target. |
| [Handoff](../dots/.config/quickshell/ii/services/AssistantHandoff.qml#L9) stages one replaceable item for the next composer. [Status icons](../dots/.config/quickshell/ii/modules/caelestia/bar/components/agentStatus.js#L6) reflect one busy flag, computer use and dictation. | Bind imported replies to a task and recipient, separate from the Single staging slot. Keep the privacy group aggregate and passive. A hidden bar cannot be the only route to review or cancel. |
| [Emergency state](../dots/.config/quickshell/ii/services/acp/AcpClient.qml#L543) records one process root. [The independent helper](../dots/.config/quickshell/ii/scripts/caelestia4/agent-panic.py#L258) validates that particular process shape. | Copying the singleton would cause collisions in emergency state, sessions and approvals. Add an independent Team shutdown path before running two workers. |

## Architecture

The controller owns the collaboration. A worker owns one connection and one provider session. An adapter translates between them. Keep the same interface if the controller moves to its own service later.

```text
Drawer and detached window       Privacy indicator       Nexus
    send / review / stop           counts / focus          defaults
              |                          |                     |
              +--------------------------+---------------------+
                                         |
                        TeamController.qml (one per shell)
                       plan, recipients, approvals, limits
                           /             |              \
                  ACP worker        Codex worker       HTTP worker
                 one connection    one app-server     selected text
                       |                 |                   |
                   provider          provider             endpoint

Reviewed brief -> external app -> explicit reply import -> controller
Emergency key -> independent helper -> managed processes if QML stalls
```

### Ownership and interfaces

| Proposed component | Owns | Boundary |
|---|---|---|
| `services/team/TeamController.qml` | One draft per chat, one composer owner across monitors, recipients, task state, decisions and stop | The drawer, detached window and indicator subscribe. Selecting a worker only changes the view. |
| `services/team/plan.js` and `policy.js` | Pure functions for the review sequence, capabilities, grants, budgets and invalidation | One policy evaluator shared with Single. Recheck its current revision before every send or decision. Worker-side restrictions enforce the grant. |
| `services/acp/AcpRunner.qml` | Per-instance transport, timers, cancellation, native IDs and transcript | Extract from the singleton behind a compatibility facade. Reuse [connection state](../dots/.config/quickshell/ii/services/acp/acp.js#L203), [session state](../dots/.config/quickshell/ii/services/acp/acp.js#L434) and [the relay](../dots/.config/quickshell/ii/scripts/caelestia4/acp-relay.py#L1). Do not port that permission state machine to Python. |
| `services/team/CodexRunner.qml` and `HttpRunner.qml` | Native event mapping and a tool-free model request respectively | Only implement supported operations. Never reuse a global chat or approval queue. |
| Python process helpers | Bounded I/O, process ownership, launch restrictions, emergency cleanup and redaction | Use private pipes and explicit argument arrays. Worker text cannot choose an executable, change a grant or write to the controller channel. No new public send or approve IPC. |

Keep **Single** working behind its current interface. Split the runner before enabling more than one ACP instance. The shared catalog is for discovery. Freeze the launched profile, provider, locality, requested model, scope and working directory. Store the provider-reported model and mode separately. A missing report means **Model unconfirmed**. Block unexpected substitutions when a specific model or policy was required. Never share mutable connections, work folders, pending permissions or session indices between workers.

### A bounded collaboration loop

Start with at most two active Team workers across all chats, one outstanding prompt per provider session and one optional synthesis step. These are proposed limits. Measure real workloads before increasing them.

1. **Plan.** Freeze the review type, acceptance checks, recipients, project root, selected subfolder, checkout, base revision, artifact hashes, model, allowed tools and limits. For non-Git inputs use the selected content hashes. Show the number of new assignments and any earlier answer being forwarded.
2. **Dispatch.** Validate the profile revision, policy and approved inputs. Launch fresh sessions from the frozen base. Build each request from its approved inputs and verify the outgoing bytes against the preview. A short write or detected truncation invalidates that review.
3. **Exchange.** An answer carries findings, evidence, uncertainty and proposed follow-ups. A worker can request help from a peer. The controller turns that into a proposed new task with a recipient and preview. Text from a worker can never launch a peer directly.
4. **Collect.** Keep each source reply and its check IDs. Compare matching assignments or list covered and missing checks. Offer **Retry failed task** only after resolving uncertain execution. A summary needs approval of the actual forwarded text once it exists. Require evidence links and retain disputed findings. Never silently substitute a provider.
5. **Continue.** Address one participant or start another round. New files, expanded access or recipients need a new preview. A fresh chat has no inherited partial reply.

A future **Lead and reviewers** template can add one bounded critique round. Its proposed assignments go through exactly the same controller. Avoid a free-running conversation among models. It makes termination, spend and consent difficult to predict.

### Contract and state

| Object | Required data and invariant |
|---|---|
| Profile | Stable provider ID, revision, transport, executable and argument list or endpoint, locality and evidence, declared permissions, tested capabilities, sign-in instructions. No secrets. |
| Task | Chat, turn, task ID, review type, role, check IDs, dependencies, input manifest and digest per recipient, approved excerpts, read/write scope, deadline and budget. No recursive delegation. |
| Run | Unique attempt ID, bound profile revision, requested and reported model, provider session and turn IDs, workspace lease, connection generation, effective permissions. A retry gets a new attempt. |
| Event | The adapter assigns each run an increasing sequence number and event ID. Carry a protocol version, kind and bounded payload. Reject stale generations and duplicates. |
| Decision | Local decision ID, run and generation, native request ID and type, exact action digest, permitted answers, expiry and consumed flag. One response at most. |
| Result | Attempt ID, assignment digest, known input delivery status, execution outcome, reply status, check IDs, evidence and user disposition. Preserve partial replies. Missing evidence never becomes a pass. |

Expose `plan`, `start`, `decide`, `cancel` and `snapshot` as internal operations. Each adapter keeps a bounded state snapshot. Recover a sequence gap only if that snapshot is authoritative. Otherwise interrupt the attempt and expire its decisions. Do not assume provider replay. Coalesce text, prioritize control traffic and fail visibly on frames too large to handle safely.

```text
queued -> starting -> running ----------------> completed
                         |  ^
                         v  |
                   waiting for user
any active state -> stopping -> stopped
any active state -> failed or interrupted
```

A run ends on a provider terminal event, explicit error or confirmed local termination. Closing a view, acknowledging a cancel, receiving the last text chunk or losing a socket is insufficient. Late data can settle accounting but cannot revive a stopped run, grant a permission or launch synthesis.

**Separate four facts.** Has the user seen the request? Was the action authorized? Did execution finish? Did a usable reply arrive? Store these independently and render one short status with details on demand. **Finished · reply missing** calls for recovery by attempt ID if supported. Never rerun the action merely to collect its answer. A closed request cannot become actionable through redelivery. [Examples from support threads](agent-orchestration-research.md#what-people-describe-in-public) motivate these cases.

## Provider contract and failure handling

Intersect provider features, tested profile capabilities, current policy and the user-approved task. An unknown capability stays off. **Read-only, limited input and cancellation are three separate tests.** Process separation alone proves none of them.

| Route | Start and stream | Permission and termination rules |
|---|---|---|
| [ACP v1](https://agentclientprotocol.com/protocol/v1/initialization) | Negotiate the version and client/agent capabilities. Use `session/new`, `session/prompt` and `session/update`. Load or resume only when supported and ownership is clear. | For [cancellation](https://agentclientprotocol.com/protocol/v1/prompt-turn), send `session/cancel`, resolve pending `session/request_permission` requests as cancelled, wait for the prompt result, then escalate within the deadline. Treat unsupported modes and unexpected protocol versions as incompatible. |
| [Codex app-server](https://developers.openai.com/codex/app-server) | Use private stdio. Send `initialize` then `initialized`, `thread/start` or explicit resume, then `turn/start`. Map thread, turn and item IDs separately. Stream `item/agentMessage/delta`. | Handle command, file-change, permissions and user-input requests by their actual schemas. Invalidate cards on `serverRequest/resolved`. Interrupt with `turn/interrupt`, then inspect `turn/completed`. Reject unhandled privileged requests. Pin the tested CLI range and regenerate schema fixtures on upgrades. |
| HTTP model | Use a new request with explicitly selected text, endpoint, time and size limits. Start with tools disabled. | Cancel the local request and close its stream. A disconnect cannot prove remote computation or billing stopped. Report that uncertainty. |
| Manual handoff | Launch an app without content. Separately offer explicit copying or export of a previewed brief. The user imports selected output as outside content. | Show **Waiting for reply** or **Handed off**. Never claim to see progress, usage, success or cancellation inside another product. |
| Watch · later | Accept only opt-in, local, session-specific state events with an opaque ID, user alias, age and verified focus target. Discard raw payloads at the source. | Stale events become **Status unknown**. If focus cannot be verified, offer **Open app** separately. Never expose prompts, transcripts, file paths, window titles or session controls. No automatic hook installation. No persisted feed. |

ACP describes client-to-agent conversations. [MCP](https://modelcontextprotocol.io/docs/learn/architecture) exposes tools and context. Keep the shell’s MCP bridge narrowly scoped. Do not expose a general “start a teammate” tool. [A2A](https://a2a-protocol.org/latest/specification/) becomes relevant if independently operated remote agents need discovery and task exchange. That expansion would add network identities, trust policy and remote retention rules.

### Permissions, context and workspace ownership

- **Separate the review actions.** Build each **Second opinion** request or exported brief from the user’s question and selected evidence alone, including on retry. Keep internal checks, summaries, prior answers and chat history out. **Check this answer** adds only the response text the user approves. Switching back clears that selection and rebuilds the preview.
- **One queue, separate authority.** Each card names the provider, role, folder, exact action and allowed responses. Only an explicit user decision can approve it. An agent cannot approve for another. A changed action needs a new card. Revalidate the decision ID, bound identity and digest on activation. A read-only reviewer asking to write or escalate gets a denial. Expire it on cancellation, worker exit, profile change or timeout. Never broadcast an approval or interpret agent text as consent. A structured question is separate from a permission.
- **Enforce locality at dispatch.** Today [Ai.qml](../dots/.config/quickshell/ii/services/Ai.qml#L716) tests endpoint text on model selection and [ACP](../dots/.config/quickshell/ii/services/acp/AcpClient.qml#L264) trusts a profile flag. Add checks for saved models, each send, retries and policy changes. AI Off revokes pending sends. Local-only blocks unknown, remote or redirected inference, including cloud-backed local services. Verify runtime, selected model, tools and outbound constraints. [Ollama supports both local and cloud models](https://docs.ollama.com/faq).
- **Limit reads as well as writes.** Prefer a text packet over stdin. If files are needed, materialize an allowlisted snapshot with no repository metadata, unselected files, external symlink targets or implicit project instructions. Recheck hashes before dispatch. Widening the selection requires consent. Clipboard, crash, dictation and pasted content stay marked across summaries and retries. No shared private chat history.
- **Verify the launch profile.** [Claude can load plugins and run tools without asking the bar](agents.md#what-this-does-and-doesnt-protect). Test each adapter version against a selected file and an unselected harmless marker. Require a proven restriction on reads, writes, arbitrary execution and connectors. A prompt or mode name is insufficient. Otherwise offer a verified tool-free HTTP route or reviewed handoff. Never silently downgrade isolation.
- **Settings and computer use stay off for Team initially.** If enabled later, require a run-private, one-use grant for each settings mutation. The existing [Claude tool identifier](../dots/.config/quickshell/ii/scripts/caelestia4/shell-mcp.py#L225) cannot be assumed for other providers. Keep protected settings protected. At most one computer-control lease across all chats. Revoke it on lock, panic or trust changes.
- **One writer per canonical project.** Reviewers consume an immutable selected diff or snapshot, including explicitly selected uncommitted edits. One approved writer proposes a patch against that base. Verify the preview and apply paths against the canonical root, including subfolder selections. Check for drift and retest the combined change when a shared contract moves. Show the diff and tests, and preserve local edits. Never auto-commit, merge, push or publish. [Git worktrees](https://git-scm.com/docs/git-worktree) can separate edits but share repository state and grant no security boundary. A lease coordinates managed workers only.

### Stop, panic and recovery

| Action | Effect |
|---|---|
| Close, detach, switch tab or inspect another member | Move the view only. Keep the running session, draft, recipient list and outstanding decisions. Changing a running Single backend is a separate explicit operation. |
| Stop one participant | Stop that attempt, expire its requests, label partial output and pause dependent tasks. Let independent work finish. Distinguish **Stopping**, **Stopped** and **Stop unconfirmed**. |
| Stop this turn | Seal the round before cancellation. Revoke queued tasks and pending approvals even when a worker looks idle. Retain scoped partial output for the next message in this chat. No automatic follow-up. |
| Emergency stop | Freeze dispatch across the shell, invalidate all managed approvals, terminate managed work and report what could not be stopped. No automatic restart. Never kill watched sessions, unrelated terminals or other desktop apps. |
| Shell exit, reload or controller failure | Stop managed Team workers. Mark unfinished attempts **Interrupted**. Reconcile before resuming. Never replay a command, submit a prompt twice or restore an approval. |

Keep both existing [Hyprland emergency bindings](../dots/.config/hypr/hyprland/keybinds.lua#L57) and [limited shell IPC](../dots/.config/quickshell/ii/modules/caelestia/KeybindBridge.qml#L392). The independent helper must work with the UI stuck. Do not rely on the bar repainting.

**Ordinary Stop in Single.** The [built-in button](../dots/.config/quickshell/ii/modules/caelestia/assistant/AiChat.qml#L2018) and [stopTurn](../dots/.config/quickshell/ii/services/Ai.qml#L159) depend on [busy state](../dots/.config/quickshell/ii/services/Ai.qml#L111). A pending approval alone is outside this check. [approveCommand](../dots/.config/quickshell/ii/services/Ai.qml#L1112) explicitly allows an older pending request once idle. Add a separate check for a stoppable turn, including pending decisions. Bind each card to its originating turn and expire that turn’s cards on Stop. Preserve partial output on continuation. Test an idle pending card, Stop, a new message, then a stale click.

**Emergency stop in Single.** [Panic calls the built-in Stop](../dots/.config/quickshell/ii/services/acp/AcpClient.qml#L433). [The independent helper](../dots/.config/quickshell/ii/scripts/caelestia4/agent-panic.py#L521) currently handles ACP and configured computer-use processes. Invalidate built-in cards explicitly and register built-in requests and commands for independent cleanup. Test panic without an ACP process and with a stalled UI before claiming coverage across modes.

**Process ownership.** Start each managed run in a transient user unit, with private pipes and [systemd-run](https://www.freedesktop.org/software/systemd/man/latest/systemd-run.html). Give Team a [dedicated slice](https://www.freedesktop.org/software/systemd/man/latest/systemd.resource-control.html) and unique internal unit names. Test [`BindsTo` with `After`](https://www.freedesktop.org/software/systemd/man/latest/systemd.unit.html) against [the UWSM shell unit](../dots/.config/systemd/user/caelestia4-shell.service#L6). Disable automatic worker restart. Keep Team units separate from the shell and unrelated applications. Verify that stdout contains protocol frames only, provider sign-in works under the narrowed environment, and normal cancellation reaches just one unit.

**Emergency path.** Retain the existing Single helper checks. Give Team a separate versioned registry of exact owned units and validated process identities. Register a start intent before spawn. The helper increments an emergency generation, stops the dedicated Team slice and reconciles any in-flight launches. A worker must check that generation before it can send, and the controller must discard stale starts and pending approvals after a stall. Validate PID and start time before fallback cleanup. If the user manager is unavailable, report any unverified survivors and disable new starts.

Test [control-group cleanup](https://www.freedesktop.org/software/systemd/man/latest/systemd.kill.html) with a hung provider and descendants. Start with the [current ten-second grace period](../dots/.config/quickshell/ii/services/acp/AcpClient.qml#L378) for normal Stop, then terminate the affected unit without automatic reload. Emergency stop bypasses the grace period. A transferred terminal, external service or remote job may outlive the group. Report it separately.

**Recovery and budgets.** Start with an atomic, private runtime file for run IDs, state, ownership and interruption markers. Exclude credentials, raw prompts, transcripts, full tool output and approval capabilities. Keep partial text in the active chat. After restart offer a supported, user-selected provider resume or a fresh request. Provider retention is separate. A terminal transfer must release ownership explicitly.

Limit active sessions, wall time, reply bytes, queue size and model rounds. Show per-provider usage when reported. Mark estimates and unknown cost separately. Do not sum unlike context limits or promise a hard currency ceiling without enforceable pricing. Stop scheduling at the cap. Retry only on explicit action when a provider may already have accepted the request.

## Why this design

| Option | Delivery and maintenance | UI responsiveness and recovery | Main trade-off |
|---|---|---|---|
| Copy the existing singleton per agent | Lowest apparent cost, duplicate global state | Shared settings, panic and approval files collide. | Reject. A cloned profile is not a separate execution context. |
| **Shell controller with isolated workers** | Moderate. Reuse the JS protocol code and narrow the current singletons. | No permanent daemon. Worker I/O stays separate. Shell restart interrupts Team. | Best first slice if two busy streams stay responsive. Requires an independent emergency path. |
| On-demand Python supervisor | Additional control protocol and lifecycle tests. Reuse worker helpers. | Can absorb bursty traffic and schedule larger teams off the UI thread. | Promote to this if measured UI stalls persist, more complex scheduling is needed, or another front end must participate. Move scheduling and policy ownership together. |
| Persistent user service | Highest. Requires authenticated reconnect, event replay, migrations and an independent permission UI policy. | Can survive shell reloads and share work with a future terminal client. | Useful if background jobs must survive restarts. Otherwise it adds unattended work and recovery risks. |
| Delegate everything to a provider’s team feature or an agent framework | Quick demonstration inside one ecosystem. Adds a runtime or provider-specific ownership. | Internal subagents and costs may be opaque to the bar. | Useful inside a worker with explicit limits. [Provider-native teams](https://code.claude.com/docs/en/agent-teams) alone cannot cover the mixed desktop. |

**Why defer the supervisor?** The first design put scheduling, recovery and provider policy in a Python service. The code review found that [ACP already separates connection state](../dots/.config/quickshell/ii/services/acp/acp.js#L203) and [session state](../dots/.config/quickshell/ii/services/acp/acp.js#L434). Extracting the QML runner preserves the tested behavior. A second policy implementation would create two places to fix every approval bug. Keep lifecycle enforcement in worker helpers and scheduling in one controller.

**ACP everywhere vs provider-specific adapters.** One ACP implementation lowers development cost. The Codex ACP package adds its own compatibility layer and may select another Codex binary. Native app-server exposes the installed CLI’s actual thread, approval and interrupt semantics, with greater version maintenance. Compare both on the same fixtures. Prefer the simpler route if it meets every required control. Never route one failed task to both.

**Who controls the next step.** A [manager can retain the conversation while specialists contribute](https://openai.github.io/openai-agents-python/multi_agent/). A handoff transfers ownership and fits a terminal continuation. A peer-to-peer team offers more freedom but makes duplicated work, loops, scope changes and spend harder to explain. Keep one owner and make each transfer visible.

**When to use an existing product.** For a Claude user who only needs a Codex review, the [official plugin](https://github.com/openai/codex-plugin-cc) is a smaller experiment. For issue-based comparisons, [GitHub Agent HQ](https://github.blog/news-insights/product-news/pick-your-agent-use-claude-and-codex-on-agent-hq/) already demonstrates multiple recipients. The native controller earns its maintenance cost if it improves desktop request handling, enforces a per-recipient preview or supports a mix of local and hosted workers that those paths cannot satisfy. Measure against these alternatives before expanding.

## Build sequence and release gates

The [commit plan](agent-orchestration-commits.md#commit-sequence) translates these gates into proposed PRs with an editor and an acceptance check for each change. It moves independent Built-in emergency cleanup into stage 0 and delivers a previewed manual brief before live dispatch. [Two offscreen reproductions](agent-orchestration-commits.md#what-failed-on-the-current-code) establish the first regressions to fix.

| Stage | Work | Exit condition |
|---|---|---|
| 0 · Repair Single | Separate configured defaults from active identity. Centralize switching. Make Stop cover idle approvals and extend independent emergency cleanup to Built-in. Clarify Stop in [the guide](https://github.com/LKPJohn2026/caelestia_4/blob/fde146efb47867412de9432f1d3722815255b2fc/docs/agents.md#L227-L229). | Change profile and policy mid-turn. The old process cannot receive input intended for the new profile. Continuing a stopped chat includes partial output. A new chat excludes it. An approval pending during Stop must be unusable afterwards. |
| 0a · Offer Copy review brief first | Link each final answer to its original question and revision. Add the Review preview and an off-by-default switch. | Copied text matches the preview. The first answer is absent from **Second opinion**. **Check this answer** includes only the approved response or excerpt. No automatic dispatch or agent process. |
| 1 · Build the queue and connector interface | Add the opt-in profile registry, read-only discovery, schema fixtures, simulated workers, request list and explicit import of a manual reply tied to a selected brief. | Discovery never installs, signs in, loads a model or sends. Two requests remain individually reachable across focus changes. Opening either from a closed drawer leaves Single idle and all drafts and staged input intact. |
| 2 · Prove containment | Add scoped decision handling, per-worker ownership, emergency cleanup and runtime ownership records. Use stubs first. | Two identical request IDs route independently. A stale click, late result, blocked UI or concurrent startup cannot grant access or restart a stopped job. |
| 3 · Offer one fresh managed review | Under the same opt-in setting, qualify one read-only route for **Second opinion** and the separate **Check this answer** action. Keep manual handoff available. | Check the exact outgoing content on initial send, retry and switching back from critique. Only **Check this answer** includes the first reply or approved excerpt. Missing input or a missing reply cannot produce a clean review. |
| 4 · Add parallel review | Qualify Claude and Codex or two explicitly chosen tool-free routes. Add **Ask both** and **Split review**. | One timeout preserves the other answer. Split results show missing coverage. Synthesis waits for approval of its actual inputs. |
| 5 · Expand coverage | Add local model workers, desktop launch shortcuts and verified ACP profiles such as Grok Build. Evaluate Watch and one-writer mode separately. | Every new route passes the relevant tests or stays a handoff. Watch can focus a verified target only and gains no session control. |

**UI integration.** The proposed privacy indicator counts active workers and unresolved requests separately. Show total calls only in run details. Preserve dictation and computer-use state. No titles, prompt text or approvals appear there. Activation opens the one outstanding card or the list when several need attention. Focus marks an item seen without resolving it. Preserve the existing busy-icon visibility preference and independent recording and computer-use warnings. Keep live shortcut descriptions and terminal confirmation. Update protected `ai.*` controls in [AssistantPanel](../dots/.config/quickshell/ii/modules/caelestia/nexus/pages/panels/AssistantPanel.qml), [Nexus defaults and catalog](../tools/nexus-coverage.py#L8), and English and Vietnamese strings.

**Rollback.** Disable Review, cancel or reconcile owned jobs, and leave existing Single profiles, chats and provider-owned sessions untouched. The Team runtime state can be removed independently. Removing a worker must leave its independently installed application intact.

### Evidence and acceptance tests

- **Product review.** The [second research pass](agent-orchestration-research.md) compared product claims, [sponsored ads](agent-orchestration-research.md#three-sponsored-ads-worth-checking), social reports, integration docs and empirical work. Fable 5.2 challenged the mode switch and recommended an on-demand second opinion. The revised design keeps explicit parallel reviews and defers monitoring outside sessions.
- **Value test.** Compare Single, a fresh same-provider pass and a fresh cross-provider pass with the [same evidence and criteria](agent-orchestration-research.md#a-small-decision-test). Score decisions changed and later verified, false alarms, user minutes and measured cost. Repeat baselines. Compare critique and split assignments separately.
- **Design review.** Claude Code coordinated a `deep-research` pass using Fable 5.2. A separate Fable 5.2 critique tested the first proposal against the code. Both favored reusing the ACP state machine. The revised plan treats input isolation and independent cancellation as prerequisites for managed workers.
- **Offline baseline on the reviewed revision.** The first seven selected suites for bar shortcuts, ACP, chat turns, handoff, emergency stop, shell MCP and the ACP relay passed. The [commit planning pass](agent-orchestration-commits.md#what-failed-on-the-current-code) expanded that baseline to 11 offline and two offscreen suites. They cover the existing paths. The proposed queue, Watch, multi-agent controller and desktop flows still need their own tests.
- **Observed with the existing fixtures.** The test ran two [stub agents](../tools/tests/acp-stub/stub-agent.py) through separate copies of the [relay harness](../tools/tests/acp-relay/run.py). Both used prompt ID `3` and permission ID `0`. Answering in reverse order rejected one simulated action and allowed the other. On the next prompt one returned `cancelled` and the other `end_turn`. These were separate test connections. A unified dispatcher still has to pass this test.
- **Observed with Codex.** Generated 333 JSON schema files from the installed CLI and completed `initialize` / `initialized` in an empty temporary home. No account lookup or work request. The installed CLI labels app-server experimental. Check the generated schema for each supported release.
- **Regression tests to add.** Extend [ACP](../tools/tests/acp), [Assistant](../tools/tests/ai-turn), [handoff](../tools/tests/handoff), [MCP](../tools/tests/shell-mcp), [panic](../tools/tests/agent-panic) and [keybinding](../tools/tests/agent-binds) cases. Force duplicate tool IDs, a changed action after review, a late permission after reconnection, policy revocation, slow and oversized streams, tool-free fallback, disabled Review, terminal ownership and a changed checkout. Prove no cross-run answer, capability or context leak.
- **Desktop gate.** Test drawer close, detachment, multiple monitors, lock, hidden bar, UI stall, worker death, lost user bus and shell restart in an isolated session. Measure idle memory, CPU, frame delays, time to first answer, cancellation time, queue depth and remaining processes before and after repeated rounds. Require zero unexpected sends, orphaned managed jobs or reusable approvals. Establish performance limits from the Single baseline before enabling Team by default.

## Decisions for the maintainer

| Confirmed choice | Implication |
|---|---|
| **Copy review brief** first | Preview and copy the selected inputs before any managed reviewer is available. Copying is the only action in this first release. |
| **Review** menu | **Second opinion** follows an answer. **Ask both** and **Split review** are available up front. Normal chats stay available. |
| Sharing the first answer | **Second opinion** sends only the question and selected evidence by default. Choose **Check this answer** separately to share the first agent’s response. |
| Defer status for existing terminals | Prove managed reviews first. Later, evaluate opt-in Watch separately from session takeover. |
| Stop ends the current turn | The next message in the same chat can include partial output. A new recipient requires a separate preview. |

**Remaining proposals**

| Choice | Recommended default | If you choose differently |
|---|---|---|
| What should the shell control? | Fresh managed runs and reviewed handoffs | Taking over an existing session requires a separate ownership and recovery contract for each product. |
| How much can the lead do? | Suggest assignments or summarize approved excerpts. The user resolves disputed findings. | A lead that delegates freely needs approved membership, byte and round limits, and an audit trail for every handoff. |
| Can teammates modify the project? | Read-only first, then one approved writer | Multiple writers need isolated workspaces, patch conflict review and a merge owner. |

Background operation after shell restart, automatic publication, access to other apps’ private histories and unrestricted computer control are separate decisions.
