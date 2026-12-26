# Assistant Review commit plan

**Proposal · 14 December 2026 · [Base fde146ef](https://github.com/LKPJohn2026/caelestia_4/commit/fde146efb47867412de9432f1d3722815255b2fc)**

[Architecture](agent-orchestration-plan.md) · [Product research](agent-orchestration-research.md) · [Commit sequence](#commit-sequence) · [Verification](#verification-and-rollback)

Start with **`Assistant: Stop expires approvals for the current turn`**. It fixes a reproduced problem in ordinary chat, needs no new provider and gives the two reviewers a concrete first handoff. The first three changes improve ordinary chat independently. **Copy review brief** comes first in Review, before managed replies or parallel work.

## How to split the work

Claude Code and Codex agreed to divide ownership by what each change needs to prove. These are proposed assignments for developing the bar. They confer no permissions on agents running inside it.

| Task | Who leads | Independent check |
|---|---|---|
| Reproduce a failure, route a request, stop processes, handle a restart or repair CI | **Codex** owns the failing example, implementation and integration run. | Claude predicts another way the same failure could occur before reading the patch. |
| Decide what a user action means, build the preview, model decision states, write UI text and examples | **Claude** owns the input rules, examples and QML behavior. | Codex compares the actual request with the preview and exercises stale, duplicate and reordered events. |
| Add an adapter | **Claude** leads Claude-specific behavior and fixtures. **Codex** leads Codex-specific behavior, shared ACP transport and process ownership. | The other runs the same fresh-session, refusal, timeout and recovery cases. Each adapter has a separate change owner. |
| Routine label, translation or isolated documentation correction | **One editor** handles the change and its focused check. | Bring in the other assistant if the wording changes what is shared, authorized or stopped. |
| Change a default, add a paid destination, broaden access or choose between competing product behaviors | **Maintainer** decides. | Present the smallest example where the choices produce different results, the cost and a recommendation. |

**One editor per commit.** The named PR owner integrates the commits and owns the final check. In a mixed PR the first editor hands over a green commit before the next edits shared files. The reviewer can prepare independent inputs and expected outcomes in parallel. Pass a reproduction before showing the proposed fix, then ask for a patch review. If the failure belongs to the other runtime, or the same check fails twice, transfer the smallest failing case and stop editing until ownership returns.

**First handoff example.** Codex gives Claude the base revision, a pending note request, Stop, a new message and a click on the old card. Expected result is zero saved notes and zero automatic follow-ups from that card. Claude adds a case such as a restored card or a double click. Codex runs both, reports the failing and passing observations, then asks Claude to review the fix. For the preview work, reverse roles. Track which second reviews added a regression case or changed a decision, along with time spent. Use that evidence to adjust the split.

## Why these boundaries fit this fork

Of the [37 PRs merged through this revision](https://github.com/LKPJohn2026/caelestia_4/pulls?q=is%3Apr+is%3Amerged+sort%3Acreated-asc), 28 contained one or two commits. [The Assistant redesign](https://github.com/LKPJohn2026/caelestia_4/pull/8/commits) contained 16, including separate changes for the chat, messages and safety cards. [The draft retention fix](https://github.com/LKPJohn2026/caelestia_4/commit/12fece2e397ebd0a9b51dd6b7fd7cf0fa5e6c6d7) kept QML, Vietnamese text, docs and two tests together. The useful pattern is one observable outcome per PR. Keep its tests and explanation with the behavior they protect.

For each authorized phase, write the expected result, reproduce the old behavior, make the change, verify it in isolation, repair failures and inspect the effect on the rest of the shell. Start the next phase from verified `main`. Keep unrelated changes, local overrides and build output out of the diff. Discuss new modules or dependencies under [the project scope](../SCOPE.md#before-a-big-change) before implementation.

## Commit sequence

The proposal has **10 PRs and 14 working commits** if two routes pass the same checks without another adapter. Each PR is one phase. Numbers below indicate the planned order. Use the phase outcome as the title for the signed squash commit. The subjects below name the smaller changes reviewed on the branch. The proposed split gives each editor seven commits. Reassign work as the evidence changes.

### Milestone 1 · Fix ordinary chat

| PR and owner | Working commit and editor | Change and acceptance check |
|---|---|---|
| 1 · Codex | **01** `Assistant: Stop expires approvals for the current turn` · Codex | In [Ai.qml](../dots/.config/quickshell/ii/services/Ai.qml#L159), [turn.js](../dots/.config/quickshell/ii/services/ai/turn.js), [AiChat](../dots/.config/quickshell/ii/modules/caelestia/assistant/AiChat.qml#L2018) and [the guide](agents.md#L227), separate stoppable from busy. Bind each approval to the active chat and turn. Check that binding at the handler, consume it once and invalidate it on Stop, replacement or a panic event received by the shell. Test a stale click after a new message, load, backend change and double click. Stop sends nothing further. Continuing the original chat can include partial output. A new chat cannot. |
| 2 · Codex | **02** `Assistant: emergency stop also finds built-in work without an ACP agent` · Codex | Register built-in requests and commands before launch. Check them before [the helper’s early return](../dots/.config/quickshell/ii/scripts/caelestia4/agent-panic.py#L531). Test a stalled UI, a launch racing panic and a reused PID in isolation. Only owned work stops. No stale decision or delayed launch survives recovery. |
| 3 · Codex | **03** `Assistant: changing the default leaves the running agent correctly labelled` · Codex | Separate the [Nexus default](../dots/.config/quickshell/ii/modules/caelestia/nexus/pages/panels/AssistantPanel.qml#L36) from the [launched profile](../dots/.config/quickshell/ii/services/acp/AcpClient.qml#L317). Show the bound identity, recheck current policy against it and require an explicit switch before changing destinations. Hold a queued draft if its target changes. Revocation applies immediately. Test both ready and starting states. |

**Exit check.** Run `ai-turn`, `ai-safety`, `ai-loop`, `agent-panic`, `acp-client` and `acp-loop`. Repeat the two reproductions below. No Review setting or new dependency is needed.

### Milestone 2 · Prove what leaves the chat

| PR and owner | Working commit and editor | Change and acceptance check |
|---|---|---|
| 4 · Claude | **04** `Assistant: link a completed answer to the question it answered` · Claude | Record source kind, chat, turn, message IDs, outcome and content revisions where Built-in and ACP create messages. [Tool output can have the user role](../dots/.config/quickshell/ii/services/Ai.qml#L1058). [Thoughts, plans and tools can have the assistant role](../dots/.config/quickshell/ii/services/acp/present.js#L278). Reject partial replies and ambiguous replays. [Editing or deleting](../dots/.config/quickshell/ii/modules/caelestia/assistant/aiChat/AiMessage.qml#L216) either end or regenerating the answer invalidates the preview. |
| 4 · Claude | **05** `Assistant: preview exactly what each reviewer will receive` · Claude | Build each brief from allowed inputs in a proposed `services/team/plan.js`. Bind the preview to the action, destination, scope, selected content and revision. For manual copying the destination is the clipboard. The user chooses where to paste. A change requires a new preview. Test exact text and reject truncation without launching an app. |
| 5 · Claude | **06** `Assistant: copy a reviewed brief without starting an agent` · Claude | **Confirmed first Review feature, 14 December.** Add the off-by-default Review control in Config and Nexus, catalogue coverage, English and Vietnamese strings and a short example. Keep **Second opinion** and **Check this answer** distinct in the preview. **Copy review brief** requires a click after preview. Report **Copied** only on success. No send, launch, clipboard monitoring or claim that a review occurred. Keep the [Single handoff slot](../dots/.config/quickshell/ii/services/AssistantHandoff.qml#L9) untouched. |

**Exit check.** Extend `assistant-options` and `assistant-docs`, run [Nexus coverage](../tools/nexus-coverage.py) and check Vietnamese text with [`tools/i18n-missing.py --strict`](../tools/i18n-missing.py). With Review disabled, opening the chat triggers no review work. With it enabled, test both a successful copy and a failed clipboard write.

**Independent checks by layer.** Codex supplies distinct markers in the question, selected evidence, first answer, earlier turn, stopped output, tool result, plan, notes and desktop prompt. **Second opinion** permits only the question and selected evidence, including an empty selection. **Check this answer** additionally includes exactly the authorized answer or excerpt once. At 05, switch back and rebuild from source. At 06, cancel, reopen and compare the copied text with the preview in a fake clipboard, including Unicode and line breaks. Cancellation must leave the clipboard alone. At 11–12, inspect the decoded request at a fake endpoint, including an explicit retry with the same provider. Any extra marker, unapproved summary or stale approval fails.

### Milestone 3 · Prove the queue and emergency controls with stubs

| PR and owner | Working commit and editor | Change and acceptance check |
|---|---|---|
| 6 · Codex | **07** `Assistant: a decision belongs to one review attempt` · Claude | Extend the turn checks from 01 into pure rules for attempts and decisions. Bind run, connection generation, native ID, action, policy revision and expiry. Reject duplicates, stale clicks and changed actions. Track execution outcome separately from reply delivery. |
| 6 · Codex | **08** `Assistant: keep two simulated reviews independent across drawer closes` · Codex | Add the shell-level `TeamController.qml`, profile registry, [shared policy checks](agent-orchestration-plan.md#permissions-context-and-workspace-ownership), manual brief IDs and two fake workers. Discovery sends nothing. Give both workers permission ID `0`, decide in reverse order, then cancel one. The other finishes. Bound queues, time and reply sizes. Late replies cannot revive stopped work. Unknown delivery never retries automatically. |
| 7 · Claude | **09** `Assistant: opening a review request leaves the chat draft alone` · Claude | Route the list before [AiChat starts Single](../dots/.config/quickshell/ii/modules/caelestia/assistant/AiChat.qml#L48). Show separate active and waiting counts in [the bar](../dots/.config/quickshell/ii/modules/caelestia/bar/components/agentStatus.js). Test hidden bar, detached view, two monitors, dictation and pending handoff. Viewing a card never answers it. For manual replies, require an explicit import into the selected brief, label the source as user-supplied and reject stale imports. |
| 8 · Codex | **10** `Assistant: stop owned review workers even when the shell stalls` · Codex | Extend 02 to private per-run pipes, transient user units and a dedicated slice. Record launch intent before spawning. Invalidate starts during panic. Reconcile on reload without replaying messages or approvals. Test two hung workers, lost user bus, a delayed spawn, shell exit and an unrelated terminal. Unverified cleanup blocks further launches. |

**Exit check.** Add a pure offline suite and a proposed `tools/tests/team-loop/QMLRUN` fixture to the respective commits. Run `agent-binds`, `agent-binds-loop`, `dictation-loop`, `handoff`, `agent-panic`, `acp-relay` and `shell-mcp`. Prove the independent stop path in an isolated desktop. Look for zero stray sends, orphaned owned jobs or reusable approvals. Keep real dispatch inaccessible until this passes.

### Milestone 4 · Answer in the bar, then compare

| PR and owner | Working commit and editor | Change and acceptance check |
|---|---|---|
| 9 · Claude | **11** `Assistant: run one fresh text review with its own Stop` · Codex | Qualify one limited HTTP route against a fake endpoint first. Use an isolated request and no tools. Recheck saved destinations, AI Off, local-only policy and redirects at dispatch and retry. A policy change revokes pending sends. Avoid [the shared transcript, prompt and attachments](../dots/.config/quickshell/ii/services/Ai.qml#L859) and the Single request script. Claude checks a stalled stream, Stop, late data and an explicit retry. The original transcript, turn and busy state stay unchanged. The retry uses fresh state and the approved content. |
| 9 · Claude | **12** `Assistant: ask one reviewer for an independent reply or a critique in the bar` · Claude | Add managed sends to **Second opinion** and **Check this answer**. Show destination, model, account, known or unknown cost and exact input before sending. Tie results to attempts. A missing reply stays missing. A local disconnect cannot confirm remote cancellation. Keep ordinary Built-in and Agent chats unchanged with Review off. |
| 10 · Codex | **13** `Assistant: Ask both sends the same evidence to two fresh reviewers` · Codex | Require two qualified destinations and a preview for both before the first send. Route the review action before [Single’s input handler](../dots/.config/quickshell/ii/modules/caelestia/assistant/AiChat.qml#L657). Show attributed replies independently. Timeout, refusal or Stop on one side preserves the other. Compare locally without an extra model call. |
| 10 · Codex | **14** `Assistant: Split review shows which checks are still unchecked` · Claude | Assign complementary checks against the same frozen base with separate approved evidence subsets. Missing, failed or partial work leaves its checks **Unchecked**. Preserve disagreements. No voting, automatic synthesis or implied all-clear. |

**Parallel send check.** Test both actions from the composer. Cancelling preserves the draft and sends nothing. Confirming sends exactly two managed prompts and zero Single prompts. Never broadcast or execute slash commands. In **Ask both**, compare the approved question and evidence across transports. In **Split review**, verify both the common base and which evidence each reviewer was allowed to see.

**Route gate.** Run 11 with synthetic inputs on a specifically authorized live route before enabling 12. Before 13, repeat the contract for the second route. Never substitute another provider on failure. A CLI login or handshake alone is insufficient. If either route fails, keep the last working milestone available.

**Conditional provider work.** If another adapter is needed, give it its own PR. For ACP, first extract a per-instance runner behind the existing Single facade in a behavior-preserving PR. Update [the one-click safety assertions](../tools/tests/ai-safety/checks.js#L2249), [test copies](../tools/tests/acp-loop/run.sh#L52), `acp-client` and `assistant-docs` in that change. Preserve the original constraints. For a fresh review require [a new session](https://agentclientprotocol.com/protocol/v1/session-setup), no load or resume, an unchanged Single session index, no shell MCP and verified restrictions on provider-native tools and extra context. Exercise [pending permissions during cancellation](https://agentclientprotocol.com/protocol/v1/prompt-turn). If the constraints cannot be enforced, keep the route manual. Watching terminals, automatic publication, multiple writers and durable background work remain outside this sequence.

### Shared room · where it enters (agreed 2026-12-14)

The room is owned by a standalone command, not by the shell: the command keeps an append-only log, each agent keeps its own native session, and `TeamController.qml` is one client of it. The owner approved storing message text on this PC in a private file outside the repo, with per-room delete and expiry.

| Where | What the room adds |
|---|---|
| PR 6 (commits 07 and 08) | A simulated room only: the fake workers post to an in-memory log. Nothing is stored and nothing is sent. |
| PR 7 (commit 09) | The room's view in the request list. Viewing never answers a card. |
| PR 8 (commit 10) | Stop covers the room's owned workers. |
| New PR after 8 | The storage command (the log file, delete and expiry), with its own tests. |
| New PR after 10 | Live agents in the room. The user picks who speaks. An unknown delivery never retries by itself. |

## Verification and rollback

### What failed on the current code

Two temporary scenarios ran in a disposable clone at the base revision, using the existing offscreen Quickshell harnesses, fake homes and stub providers. Add them as permanent regression tests with 01 and 03. These observations describe existing behavior.

| Case | Reproduction | Observed on the base | Required after the fix |
|---|---|---|---|
| [Built-in approval](../tools/tests/ai-loop/shell.qml#L194) | Ask the stub for `S8 note`. Keep the pending card, call `stopTurn()` while idle, send a follow-up, wait for its reply and invoke the old approval handler. | The card remained pending and the old approval saved the fixture note. | The handler refuses it. The notes and follow-up request count stay unchanged after the stale click. A fresh approval still works once. |
| [ACP destination](../tools/tests/acp-loop/shell.qml#L82) | Start `Stub`. Change the configured default directly to `Missing`, as a settings edit would. Send `pong` and compare the label, active profile and stub log. | The label changed to `Missing`. The bound process stayed `Stub`, received one prompt and replied. | Changing only the default keeps the transcript and `Stub` label. A send to that visible `Stub` still works. In a separate test explicitly switch to `Missing`. The switch fails without forwarding the draft to `Stub`. |

**Baseline.** All 11 selected offline suites passed in a clean local clone. They were `ai-turn`, `ai-safety`, `acp-client`, `assistant-options`, `assistant-docs`, `agent-binds`, `acp`, `handoff`, `agent-panic`, `acp-relay` and `shell-mcp`. Both existing offscreen suites, `ai-loop` and `acp-loop`, passed there too. They do not yet cover the two cases above. No live Review route or new functionality was tested.

Use a clean Git checkout for comparisons. [The documentation check](../tools/tests/assistant-docs/run.py#L306) also scans ignored package output. A synthetic `.BUILDINFO` mentioning Voxtype reproduced its local false positive. [The safety check](../tools/tests/ai-safety/checks.js#L1178) needs a Git index, so an archive is insufficient. Keep any harness cleanup separate from these PRs.

### How a phase lands

1. The editor includes regression coverage and updates affected help and translations. Run focused checks at each commit. For visible changes, verify English and Vietnamese, keyboard access, the disabled state and Nexus coverage. Include the [PR template](../.github/pull_request_template.md) evidence and record any skipped checks.
2. Run [`tools/ci-lint.sh`](../tools/ci-lint.sh) and [`tools/ci-qml.sh`](../tools/ci-qml.sh). Exit 2 means incomplete. Run [`tools/tests/ai-loop/run.sh`](../tools/tests/ai-loop/run.sh) explicitly for Built-in changes. For desktop behavior, verify restart and logs in isolation, then compare responsiveness and remaining processes with Single.
3. Follow [the contribution guide](../.github/CONTRIBUTING.md#pull-requests). When publication is authorized, wait for green `lint` and `qml` on the latest PR revision. Sign working commits with John La as author and committer. Before merging, verify that the landing method preserves the required author and committer identity. Check the [signature](https://docs.github.com/en/authentication/managing-commit-signature-verification/about-commit-signature-verification) and the two identity fields separately. Keep assistant attribution, session trailers and generated footers out of commits and PRs. [Squashing](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/about-merge-methods-on-github) combines the working commits into one change. Inspect the landed result and downstream checks before advancing.
4. **Rollback** by disabling new Review sends, cancelling and reconciling owned work, then removing dependent features before their providers and cleanup support. Keep the Single fixes, existing chats, provider sessions and installed apps intact. Never replay uncertain work. If only one route fails, withdraw that route and hide actions that no longer have enough recipients.
