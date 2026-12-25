pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.adapters
import qs.modules.caelestia.nexus.common
import qs.modules.common as E4C // caelestia4: keep (end-4 settings)
import qs.services as E4 // caelestia4: keep (Dictation: Voxtype's state, for the dictation status line)
import "../../registry/E4Defaults.js" as E4Defaults

// caelestia4: Panels > Assistant (the drawer that hosts end-4's AI chat, translator and anime tabs): AI policy, tools
// and safeguards, the agent's extras, the plans' limits in the bar, computer use, hand-offs and dictation, the
// translator, the anime tab, then the AI's limits, the prompt, models and image sources in Advanced (work safety is on
// the Launcher page: only its clipboard search reads it). The same keys as end-4's Settings app (Apps & services). The
// menus come from the registry entries' options (registry/RegPanels.qml)
PageBase {
    id: root

    // caelestia4: the AI limits' adapter is made when it is first named, so not before this
    readonly property bool limitsOn: E4C.Config.options.ai.limits.bar && E4C.Config.options.policies.ai === 1

    title: Tr.tr("Assistant")
    isSubPage: true

    RowGroup {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth

        SectionHeader {
            text: Tr.tr("AI assistant")
        }

        SelectRow {
            setting: "e4:policies.ai"
        }

        // caelestia4: the built-in assistant or a coding agent over ACP (services/acp/AcpClient.qml)
        SelectRow {
            setting: "e4:ai.backend"
        }

        TextFieldRow {
            setting: "e4:ai.acp.agent"
        }

        SelectRow {
            setting: "e4:ai.tool"
        }

        // caelestia4: Review on a finished answer (a preview, then Copy review brief or Send to the local Ollama model),
        // the Team page and shared rooms. Nothing is sent without its own Send click
        ToggleRow {
            setting: "e4:ai.review.enabled"
        }

        // caelestia4: what Review needs and does, fixed in code (profiles.js local(): qwen3.5:2b at 127.0.0.1:11434;
        // room logs are kept ai.review.keepDays days; the pair routes are release gates, never settings,
        // TeamController.qml),
        // and that the panic key stops reviews too (scripts/caelestia4/agent-panic.py)
        InfoRow {
            visible: E4C.Config.options.ai.review.enabled
            icon: "group"
            label: Tr.tr("Send uses Ollama on this PC with qwen3.5:2b and no other model. Replies and shared rooms are under Team at the top of the Assistant, not in the chat. Room logs stay on this PC and go after the number of days set below without a post.")
            subtext: Tr.tr("Ask both and Split review are not available yet. The panic key Super+Shift+Esc also stops running reviews.")
        }

        // caelestia4: how long review room logs are kept, and the bar's review counts (both need Review)
        StepperRow {
            setting: "e4:ai.review.keepDays"
        }

        ToggleRow {
            setting: "e4:ai.review.barCounts"
        }

        // caelestia4: the built-in assistant's safeguards (services/Ai.qml)
        ToggleRow {
            setting: "e4:ai.sandbox.enable"
        }

        ToggleRow {
            setting: "e4:ai.context.desktop"
        }

        // caelestia4: Phase 3: the agent's extras (services/acp/AcpClient.qml)
        SectionHeader {
            text: Tr.tr("Agent")
        }

        ToggleRow {
            setting: "e4:ai.acp.terminalHandoff"
        }

        ToggleRow {
            setting: "e4:ai.acp.barIndicator"
        }

        ToggleRow {
            setting: "e4:ai.acp.usage.showLimits"
        }

        ToggleRow {
            setting: "e4:ai.acp.usage.showCost"
        }

        // caelestia4: how much of the Claude and Codex plans' limits is used, in the bar (adapters/AiLimits.qml)
        SectionHeader {
            text: Tr.tr("AI limits")
        }

        ToggleRow {
            setting: "e4:ai.limits.bar"
        }

        // Without a number there is no icon in the bar and so no popout: why there is none is said here, and asking again
        // is possible here
        InfoRow {
            readonly property string problems: root.limitsOn ? AiLimits.problems.join("\n") : ""

            visible: problems
            icon: "info"
            label: problems
        }

        RowButton {
            readonly property bool asking: root.limitsOn && AiLimits.asking

            visible: root.limitsOn && AiLimits.services.length > 0
            icon: "refresh"
            text: asking ? Tr.tr("Checking…") : Tr.tr("Check now")
            disabled: asking
            onClicked: AiLimits.check()
        }

        ToggleRow {
            setting: "e4:ai.limits.claude"
        }

        ToggleRow {
            setting: "e4:ai.limits.codex"
        }

        StepperRow {
            setting: "e4:ai.limits.refreshMin"
        }

        // caelestia4: computer-use MCP servers the user added to the agent: asked for each call, denied when off, and
        // stopped by the panic key (scripts/caelestia4/agent-panic.py)
        SectionHeader {
            text: Tr.tr("Computer use")
        }

        InfoRow {
            icon: "pan_tool"
            label: Tr.tr("Only servers you add to your agent. Each action asks you; the panic key Super+Shift+Esc stops them")
        }

        ToggleRow {
            setting: "e4:ai.acp.computerUse"
        }

        KeyValueListRow {
            setting: "e4:ai.acp.handsServers"
        }

        ToggleRow {
            setting: "e4:ai.acp.panicStopsYdotool"
        }

        // caelestia4: notifications, crash logs, the clipboard and selected text into the input, fenced and never sent
        // (services/ai/handoff.js, services/CrashWatch.qml, services/SelectionAsk.qml)
        SectionHeader {
            text: Tr.tr("Hand-offs")
        }

        ToggleRow {
            setting: "e4:ai.handoff.notifications"
        }

        ToggleRow {
            setting: "e4:ai.handoff.selection"
        }

        KeyValueListRow {
            setting: "e4:ai.handoff.blockApps"
        }

        ToggleRow {
            setting: "e4:ai.handoff.crashes"
        }

        SelectRow {
            setting: "e4:ai.handoff.crashScope"
        }

        StepperRow {
            setting: "e4:ai.handoff.crashPollMin"
        }

        StepperRow {
            setting: "e4:ai.handoff.maxChars"
        }

        // caelestia4: Voxtype (services/Dictation.qml). The shell never installs, sets up or configures it
        SectionHeader {
            text: Tr.tr("Dictation")
        }

        ToggleRow {
            setting: "e4:ai.dictation.enabled"
        }

        InfoRow {
            visible: dictationStatus.shown
            icon: dictationStatus.icon
            label: dictationStatus.text
        }

        InfoRow {
            icon: "info"
            label: Tr.tr("Install voxtype-bin (AUR), run voxtype setup --download once, then systemctl --user enable --now voxtype. Optional: voxtype config set osd.enabled false and tray.enabled false")
        }

        TextFieldRow {
            setting: "e4:ai.dictation.command"
        }

        StepperRow {
            setting: "e4:ai.dictation.timeoutSec"
        }

        StepperRow {
            setting: "e4:ai.dictation.maxChars"
        }

        ToggleRow {
            setting: "e4:ai.dictation.cancelOnClose"
        }

        ToggleRow {
            setting: "e4:ai.dictation.holdToTalk"
        }

        // caelestia4: the Translator tab (assistant/Translator.qml)
        SectionHeader {
            text: Tr.tr("Translator")
        }

        ToggleRow {
            setting: "e4:sidebar.translator.enable"
        }

        // caelestia4: "auto" shows as the empty field with "Automatic" (x: ids, AutoLanguage below)
        TextFieldRow {
            id: fromRow

            setting: "x:assistant.translateFrom"
            placeholderText: Tr.tr("Automatic")
        }

        TextFieldRow {
            id: toRow

            setting: "x:assistant.translateTo"
            placeholderText: Tr.tr("Automatic")
        }

        DurationRow {
            setting: "e4:sidebar.translator.delay"
        }

        SectionHeader {
            text: Tr.tr("Image boards")
        }

        SelectRow {
            setting: "e4:policies.weeb"
        }

        // caelestia4: one Advanced section, last: the AI's prompt, models and reply animation, and the Anime tab's
        // sources (registry `advanced`)
        AdvancedSection {
            SectionHeader {
                text: Tr.tr("Limits")
            }

            StepperRow {
                setting: "e4:ai.maxSteps"
            }

            StepperRow {
                setting: "e4:ai.maxTurnTokens"
            }

            StepperRow {
                setting: "e4:ai.commandTimeout"
            }

            StepperRow {
                setting: "e4:ai.toolOutputLimit"
            }

            SectionHeader {
                text: Tr.tr("Prompt and models")
            }

            TextAreaRow {
                setting: "e4:ai.systemPrompt"
            }

            KeyValueListRow {
                setting: "e4:ai.extraModels"
            }

            ToggleRow {
                setting: "e4:sidebar.ai.textFadeIn"
            }

            // caelestia4: the agent backend: its agents and limits
            SectionHeader {
                text: Tr.tr("Agent (ACP)")
            }

            KeyValueListRow {
                setting: "e4:ai.acp.agents"
            }

            ToggleRow {
                setting: "e4:ai.acp.shellTools"
            }

            StepperRow {
                setting: "e4:ai.acp.maxLineKiB"
            }

            SectionHeader {
                text: Tr.tr("Image sources")
            }

            StepperRow {
                setting: "e4:sidebar.booru.limit"
            }

            MultiSelectRow {
                id: wallhavenRow

                setting: "x:assistant.wallhavenCategories"
                allowEmpty: false
            }

            SelectRow {
                setting: "e4:sidebar.booru.wallhaven.sorting"
            }

            // caelestia4: end-4's default is the text "[unset]": an x: id (zerochanOption below) shows it as the empty
            // field with a placeholder, and an empty field saves "[unset]"
            TextFieldRow {
                id: zerochanRow

                setting: "x:assistant.zerochanUsername"
                placeholderText: Tr.tr("Not set")
            }
        }

        // Not an item: the Zerochan row's value, with "[unset]" (end-4's default) as ""
        QtObject {
            id: zerochanOption

            function shown(v: var): string {
                const t = String(v ?? "");
                return t === "[unset]" ? "" : t;
            }

            readonly property Binding _value: Binding {
                target: zerochanRow.link.s
                property: "customValue"
                value: zerochanOption.shown(E4C.Config.options.sidebar.booru.zerochan.username)
            }

            readonly property Binding _default: Binding {
                target: zerochanRow.link.s
                property: "customDefault"
                value: zerochanOption.shown(E4Defaults.defaults["sidebar.booru.zerochan.username"])
            }

            readonly property Connections _writes: Connections {
                function onCustomSet(v: var): void {
                    const t = String(v ?? "").trim();
                    E4C.Config.options.sidebar.booru.zerochan.username = t.length > 0 ? t : E4Defaults.defaults["sidebar.booru.zerochan.username"];
                }

                function onCustomReset(): void {
                    E4C.Config.options.sidebar.booru.zerochan.username = E4Defaults.defaults["sidebar.booru.zerochan.username"];
                }

                target: zerochanRow.link.s
            }
        }

        // Not an item: the dictation status line, from Dictation.why (shown while dictation is on)
        QtObject {
            id: dictationStatus

            readonly property string why: E4.Dictation.why
            readonly property bool shown: E4C.Config.options?.ai?.dictation?.enabled ?? false
            readonly property string icon: why === "" ? "check_circle" : why === "probing" ? "sync" : "error"
            // One line per why key (as AiChat's dictationWords)
            readonly property var words: ({
                "": Tr.tr("Voxtype is ready"),
                "probing": Tr.tr("Checking Voxtype…"),
                "not-installed": Tr.tr("Voxtype is not installed"),
                "daemon-down": Tr.tr("Voxtype is not running: systemctl --user enable --now voxtype"),
                "too-old": Tr.tr("This Voxtype is too old: it has no record stop --wait"),
                "bad-command": Tr.tr("The command is not a program name or an absolute path")
            })
            readonly property string text: words[why] ?? ""
        }

        AutoLanguage {
            row: fromRow
            key: "sourceLanguage"
        }

        AutoLanguage {
            row: toRow
            key: "targetLanguage"
        }

        // Not an item: Wallhaven's categories are a bit string ("010" = general off, anime on, people off), shown as
        // the list of the categories that are on
        QtObject {
            id: wallhavenOption

            readonly property list<string> keys: ["general", "anime", "people"]

            function toList(bits: string): var {
                return wallhavenOption.keys.filter((k, i) => String(bits ?? "")[i] === "1");
            }

            function toBits(list: var): string {
                return wallhavenOption.keys.map(k => Array.from(list ?? []).indexOf(k) >= 0 ? "1" : "0").join("");
            }

            readonly property Binding _value: Binding {
                target: wallhavenRow.link.s
                property: "customValue"
                value: wallhavenOption.toList(E4C.Config.options.sidebar.booru.wallhaven.categories)
            }

            readonly property Binding _default: Binding {
                target: wallhavenRow.link.s
                property: "customDefault"
                value: wallhavenOption.toList(E4Defaults.defaults["sidebar.booru.wallhaven.categories"])
            }

            readonly property Connections _writes: Connections {
                function onCustomSet(v: var): void {
                    E4C.Config.options.sidebar.booru.wallhaven.categories = wallhavenOption.toBits(v);
                }

                function onCustomReset(): void {
                    E4C.Config.options.sidebar.booru.wallhaven.categories = E4Defaults.defaults["sidebar.booru.wallhaven.categories"];
                }

                target: wallhavenRow.link.s
            }
        }
    }

    // caelestia4: not an item: a translator language row's value, with "auto" as "" (the field then shows
    // "Automatic"), and an empty field saved as "auto"
    component AutoLanguage: QtObject {
        id: lang

        required property TextFieldRow row
        required property string key

        function shown(v: var): string {
            const t = String(v ?? "");
            return t === "auto" ? "" : t;
        }

        readonly property Binding _value: Binding {
            target: lang.row.link.s
            property: "customValue"
            value: lang.shown(E4C.Config.options.language.translator[lang.key])
        }

        readonly property Binding _default: Binding {
            target: lang.row.link.s
            property: "customDefault"
            value: lang.shown(E4Defaults.defaults["language.translator." + lang.key])
        }

        readonly property Connections _writes: Connections {
            function onCustomSet(v: var): void {
                const t = String(v ?? "").trim();
                E4C.Config.options.language.translator[lang.key] = t.length > 0 ? t : "auto";
            }

            function onCustomReset(): void {
                E4C.Config.options.language.translator[lang.key] = E4Defaults.defaults["language.translator." + lang.key];
            }

            target: lang.row.link.s
        }
    }
}
