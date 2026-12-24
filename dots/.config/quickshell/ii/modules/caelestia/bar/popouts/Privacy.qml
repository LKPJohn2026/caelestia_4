pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Services.Pipewire
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.components
import qs.modules.caelestia.components.controls
import qs.modules.caelestia.adapters
import qs as E4Root // caelestia4: keep (GlobalStates.agentStarted)
import qs.modules.common as E4C // caelestia4: keep (ai options)
import qs.services as E4S // caelestia4: keep (Dictation, HyprlandKeybinds)
import qs.services.acp as E4Acp // caelestia4: keep (AcpClient)
import "../components/agentStatus.js" as AgentStatus

// caelestia4: privacy popout (end-4 Privacy indicators): which apps are recording audio / capturing the screen.
// Computed from PipeWire link groups here (end-4's Privacy service assigns a list to a bool, which is always true).
// Phase 3: the agent's busy and computer-use icons and dictation, as StatusIcons.qml shows them (agentStatus.js), with
// the panic key's live keys (remapped in Nexus or not)
ColumnLayout {
    id: root

    function appName(node: var): string {
        if (!node)
            return Tr.tr("Unknown app");
        const p = node.properties ?? {};
        return p["application.name"] || p["node.name"] || node.description || node.name || Tr.tr("Unknown app");
    }

    readonly property var micApps: [...new Set(Pipewire.linkGroups.values.filter(g => g.source?.type === PwNodeType.AudioSource && g.target?.type === PwNodeType.AudioInStream).map(g => appName(g.target)))]
    readonly property var screenApps: [...new Set(Pipewire.linkGroups.values.filter(g => g.source?.type === PwNodeType.VideoSource).map(g => appName(g.target)))]

    readonly property var aiOptions: E4C.Config.options.ai
    // caelestia4: also once the agent was started (GlobalStates.agentStarted): /backend builtin does not stop its turn
    readonly property bool acpInUse: aiOptions.backend === "acp" || (aiOptions.acp?.computerUse ?? false)
        || E4Root.GlobalStates.agentStarted
    readonly property bool dictationOn: aiOptions.dictation?.enabled ?? false
    readonly property var agentInd: AgentStatus.indicator({
        "dictationEnabled": root.dictationOn,
        "daemonState": root.dictationOn ? E4S.Dictation.daemonState : "",
        "barIndicator": root.aiOptions.acp?.barIndicator ?? true,
        "busy": root.acpInUse && E4Acp.AcpClient.busy,
        "hands": root.acpInUse ? E4Acp.AcpClient.hands : null
    })
    // Read only while the popout shows the agent (HyprlandKeybinds runs `hyprctl binds -j` once made)
    readonly property string panicKeys: (root.agentInd.busy || root.agentInd.hands)
        ? AgentStatus.bindName(E4S.HyprlandKeybinds.keybinds, "agentPanic", "Super+Shift+Esc") : ""

    spacing: Tokens.spacing.small

    Row {
        visible: root.micApps.length > 0
        spacing: Tokens.spacing.small

        MaterialIcon {
            text: "mic"
            color: Colours.palette.m3error
        }

        StyledText {
            text: Tr.tr("Microphone in use: %1").arg(root.micApps.join(", "))
        }
    }

    // caelestia4: our own recording (record.sh), which PipeWire doesn't list, with its pause and stop
    RowLayout {
        objectName: "privacyRecording"
        visible: Recorder.running
        spacing: Tokens.spacing.small

        MaterialIcon {
            text: Recorder.paused ? "pause_circle" : "screen_record"
            color: Colours.palette.m3error
        }

        StyledText {
            Layout.fillWidth: true
            text: Tr.tr("Recording for %1").arg(Recorder.clock(Recorder.elapsed)) // the same when paused: the buttons stay put
        }

        IconButton {
            objectName: "privacyRecordingPause"
            isRound: true
            type: IconButton.Tonal
            icon: Recorder.paused ? "play_arrow" : "pause"
            onClicked: Recorder.togglePause()
        }

        IconButton {
            objectName: "privacyRecordingStop"
            isRound: true
            icon: "stop"
            inactiveColour: Colours.palette.m3error
            inactiveOnColour: Colours.palette.m3onError
            onClicked: Recorder.stop()
        }
    }

    Row {
        visible: root.screenApps.length > 0
        spacing: Tokens.spacing.small

        MaterialIcon {
            text: "screen_record"
            color: Colours.palette.m3error
        }

        StyledText {
            text: Tr.tr("Screen being captured: %1").arg(root.screenApps.join(", "))
        }
    }

    Row {
        visible: root.agentInd.dictation !== ""
        spacing: Tokens.spacing.small

        MaterialIcon {
            text: root.agentInd.dictation || "mic"
            color: root.agentInd.dictation === "mic" ? Colours.palette.m3error : Colours.palette.m3onSurface
        }

        StyledText {
            text: root.agentInd.dictation === "mic" ? Tr.tr("Dictation: recording") : Tr.tr("Dictation: transcribing")
        }
    }

    Row {
        visible: root.agentInd.busy
        spacing: Tokens.spacing.small

        MaterialIcon {
            text: "smart_toy"
        }

        StyledText {
            text: Tr.tr("The agent is working. %1 stops it").arg(root.panicKeys)
        }
    }

    Row {
        visible: root.agentInd.hands
        spacing: Tokens.spacing.small

        MaterialIcon {
            text: "pan_tool"
            color: Colours.palette.m3error
        }

        StyledText {
            text: (root.agentInd.handsActive ? Tr.tr("The agent is using a tool that drives your mouse or keyboard")
                    : Tr.tr("The agent has tools that drive your mouse or keyboard"))
                + "\n" + Tr.tr("%1 stops it").arg(root.panicKeys)
        }
    }

    StyledText {
        visible: root.micApps.length === 0 && root.screenApps.length === 0 && !Recorder.running && !root.agentInd.shown
        text: Tr.tr("No app is using the microphone or capturing the screen")
        color: Colours.palette.m3onSurfaceVariant
    }
}
