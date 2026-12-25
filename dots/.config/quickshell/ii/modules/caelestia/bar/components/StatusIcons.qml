pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.components
import qs.modules.caelestia.adapters
import qs.modules.caelestia.utils
import qs.modules.caelestia.bar.components.status
import Quickshell.Services.Pipewire
import qs as E4Root // caelestia4: keep (GlobalStates.agentStarted)
import qs.modules.common as E4C // caelestia4: keep (ai options)
import qs.services as E4S // caelestia4: keep (Dictation)
import qs.services.acp as E4Acp // caelestia4: keep (AcpClient)
import qs.services.team as E4Team // caelestia4: keep (TeamController: review counts)
import "agentStatus.js" as AgentStatus

StyledRect {
    id: root

    property color colour: Colours.palette.m3secondary
    readonly property alias items: iconColumn

    readonly property int spacing: Tokens.spacing.medium / 2

    // Index of the first/last entry that isn't collapsed, for edge margin gating
    readonly property int firstPresent: {
        const values = model.values;
        for (let i = 0; i < values.length; i++)
            if (!collapsed(values[i]))
                return i;
        return -1;
    }
    readonly property int lastPresent: {
        const values = model.values;
        for (let i = values.length - 1; i >= 0; i--)
            if (!collapsed(values[i]))
                return i;
        return -1;
    }

    // caelestia4: end-4 privacy indicators (computed here: end-4's Privacy service assigns lists to bools)
    readonly property bool micInUse: Pipewire.linkGroups.values.some(g => g.source?.type === PwNodeType.AudioSource && g.target?.type === PwNodeType.AudioInStream)
    readonly property bool appCapturesScreen: Pipewire.linkGroups.values.some(g => g.source?.type === PwNodeType.VideoSource)
    // Our own recordings (record.sh) don't go through PipeWire, so they are asked for apart (adapters/Recorder.qml)
    readonly property bool screenCaptured: appCapturesScreen || Recorder.running
    readonly property bool updatesPending: SystemUpdates.pending // repo + AUR packages, or new caelestia_4 commits
    // caelestia4: the agent (busy, computer-use tools) and dictation, in the same group (agentStatus.js). AcpClient and
    // Dictation are read only once in use (the agent backend chosen or computer use on; dictation on), so the bar
    // creates neither on its own. Reading them starts nothing: only the sidebar starts the agent or a recording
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
    // caelestia4: reviews (services/team/TeamController.qml), read only with Review on: how many run and how many
    // wait for an answer, as two numbers. A click opens the Assistant on the request list. ai.review.barCounts off
    // (Nexus: Show reviews in the bar) hides them; the Team entry and `qs ipc call assistant reviews` still reach it
    readonly property bool reviewOn: (aiOptions.review?.enabled ?? false) && aiOptions.review?.barCounts !== false
    readonly property var reviewInd: AgentStatus.reviews(root.reviewOn,
        root.reviewOn && E4Team.TeamController.changes >= 0 ? E4Team.TeamController.snapshot() : null)
    readonly property bool privacyShown: AgentStatus.privacyShown(root.micInUse, root.screenCaptured, root.agentInd) || root.reviewInd.shown

    // caelestia4: how much of the Claude and Codex plans' limits is used (adapters/AiLimits.qml). Read only while its
    // setting is on, so that with it off nothing is made or asked
    readonly property bool aiLimitsOn: (aiOptions.limits?.bar ?? false) && E4C.Config.options.policies.ai === 1
    readonly property int aiLimit: aiLimitsOn ? AiLimits.percent : -1

    // Entries that can shrink to nothing, spacing included
    function collapsed(entry: var): bool {
        if (entry.id === "lockStatus")
            return !Hypr.capsLock && !Hypr.numLock;
        if (entry.id === "privacy") // caelestia4
            return !root.privacyShown;
        if (entry.id === "updates") // caelestia4
            return !root.updatesPending;
        if (entry.id === "passwordlessSudo") // caelestia4
            return !PasswordlessSudo.active;
        if (entry.id === "aiLimits") // caelestia4
            return root.aiLimit < 0;
        return false;
    }

    color: Colours.tPalette.m3surfaceContainer
    radius: Tokens.rounding.full

    clip: true
    implicitWidth: Math.round(Tokens.sizes.bar.innerWidth * Math.max(1, Config.appearance.font.scale)) // caelestia4: the bar grows with the text size (Nexus)
    implicitHeight: iconColumn.implicitHeight + Tokens.padding.medium * 2

    ColumnLayout {
        id: iconColumn

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Tokens.padding.medium

        spacing: 0

        Repeater {
            model: ScriptModel {
                id: model

                // caelestia4: passwordless sudo, privacy, AI limits + updates are always offered (they collapse when idle) unless
                // shell.json lists them
                values: {
                    const list = root.Config.bar.statusIcons.values;
                    const extras = ["passwordlessSudo", "privacy", "aiLimits", "updates"].filter(id => !list.some(e => e.id === id)).map(id => ({
                                id: id,
                                enabled: true
                            }));
                    return [...extras, ...list].filter(e => e.enabled);
                }
            }

            DelegateChooser {
                role: "id"

                // caelestia4: sudo asks for no password for now (adapters/PasswordlessSudo), and for how long still. A
                // click ends it, which asks nothing
                DelegateChoice {
                    roleValue: "passwordlessSudo"
                    delegate: EntryWrapper {
                        margin: Tokens.spacing.extraSmall / 2

                        Item {
                            objectName: "barPasswordlessSudo"
                            clip: true
                            implicitWidth: sudoCol.implicitWidth
                            implicitHeight: PasswordlessSudo.active ? sudoCol.implicitHeight : 0

                            Column {
                                id: sudoCol

                                MaterialIcon {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: "lock_open"
                                    color: Colours.palette.m3error
                                    fontStyle: Tokens.font.icon.medium
                                    fill: 1
                                }

                                // (Smaller where a language's unit is too long for the bar)
                                StyledText {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    visible: text.length > 0
                                    width: Math.min(implicitWidth, (root?.implicitWidth ?? 0) - Tokens.padding.extraSmall) // (root is null while the bar goes away)
                                    horizontalAlignment: Text.AlignHCenter
                                    fontSizeMode: Text.HorizontalFit
                                    minimumPointSize: 5
                                    text: PasswordlessSudo.remaining
                                    color: Colours.palette.m3error
                                    font: Tokens.font.label.small
                                }
                            }

                            HoverHandler {
                                cursorShape: Qt.PointingHandCursor
                            }

                            TapHandler {
                                onTapped: PasswordlessSudo.turnOff()
                            }
                        }
                    }
                }
                // caelestia4: privacy (mic / screen capture in use) and pending updates
                DelegateChoice {
                    roleValue: "privacy"
                    delegate: EntryWrapper {
                        margin: Tokens.spacing.extraSmall / 2

                        Item {
                            clip: true
                            implicitWidth: privacyCol.implicitWidth
                            implicitHeight: root.privacyShown ? privacyCol.implicitHeight : 0

                            Column {
                                id: privacyCol
                                spacing: Tokens.spacing.extraSmall

                                MaterialIcon {
                                    visible: root.micInUse
                                    text: "mic"
                                    color: Colours.palette.m3error
                                    fontStyle: Tokens.font.icon.medium
                                    fill: 1
                                }

                                MaterialIcon {
                                    objectName: "barScreenCaptured"
                                    visible: root.screenCaptured
                                    text: Recorder.paused && !root.appCapturesScreen ? "pause_circle" : "screen_record"
                                    color: Colours.palette.m3error
                                    fontStyle: Tokens.font.icon.medium
                                    fill: 1
                                }

                                // caelestia4: dictation (Voxtype recording, ours or not, then transcribing)
                                MaterialIcon {
                                    visible: root.agentInd.dictation !== ""
                                    text: root.agentInd.dictation || "mic"
                                    color: root.agentInd.dictation === "mic" ? Colours.palette.m3error : root.colour
                                    fontStyle: Tokens.font.icon.medium
                                    fill: 1
                                }

                                // caelestia4: the agent is working (ai.acp.barIndicator)
                                MaterialIcon {
                                    visible: root.agentInd.busy
                                    text: "smart_toy"
                                    color: root.colour
                                    fontStyle: Tokens.font.icon.medium
                                    fill: 1
                                }

                                // caelestia4: the agent has computer-use tools, pulsing while one runs (for at most 30 s,
                                // then dimmed until it ends: CappedPulse). Not optional
                                MaterialIcon {
                                    id: handsIcon

                                    visible: root.agentInd.hands
                                    text: "pan_tool"
                                    color: Colours.palette.m3error
                                    fontStyle: Tokens.font.icon.medium
                                    fill: 1

                                    CappedPulse {
                                        target: handsIcon
                                        name: "the bar's agent hands pulse"
                                        active: root.agentInd.handsActive
                                        fadeOut.to: 0.35
                                    }
                                }

                                // caelestia4: reviews. Requests that wait for the user's answer (in the error
                                // colour, they need the user) and reviews that run, each with its own number
                                Column {
                                    id: reviewCounts

                                    objectName: "barReviewCounts"
                                    visible: root.reviewInd.shown
                                    spacing: 0

                                    MaterialIcon {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: "rate_review"
                                        color: root.reviewInd.waiting > 0 ? Colours.palette.m3error : root.colour
                                        fontStyle: Tokens.font.icon.medium
                                        fill: 1
                                    }
                                    StyledText {
                                        objectName: "barReviewWaiting"
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        visible: root.reviewInd.waiting > 0
                                        text: String(root.reviewInd.waiting)
                                        color: Colours.palette.m3error
                                        font: Tokens.font.label.small
                                    }
                                    StyledText {
                                        objectName: "barReviewActive"
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        visible: root.reviewInd.active > 0
                                        text: String(root.reviewInd.active)
                                        color: root.colour
                                        font: Tokens.font.label.small
                                    }
                                    TapHandler {
                                        // Sets the page first, then opens: the chat pages are not made by this
                                        onTapped: if (E4Team.TeamController.showReviews()) E4Root.GlobalStates.sidebarLeftOpen = true
                                    }
                                }
                            }
                        }
                    }
                }
                // caelestia4: the highest used of the AI plans' limits, in percent
                DelegateChoice {
                    roleValue: "aiLimits"
                    delegate: EntryWrapper {
                        margin: Tokens.spacing.extraSmall / 2

                        Item {
                            id: limitItem

                            readonly property color colour: {
                                const level = root?.aiLimit >= 0 ? AiLimits.level : "ok"; // (root is null while the bar goes away)
                                return level === "high" ? Colours.palette.m3error : level === "warn" ? Colours.palette.m3tertiary : root?.colour ?? "transparent";
                            }

                            objectName: "barAiLimits"
                            clip: true
                            implicitWidth: limitCol.implicitWidth
                            implicitHeight: root?.aiLimit >= 0 ? limitCol.implicitHeight : 0

                            Column {
                                id: limitCol

                                MaterialIcon {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: "data_usage"
                                    color: limitItem.colour
                                    fontStyle: Tokens.font.icon.medium
                                }

                                StyledText {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: Tr.tr("%1%").arg(Math.max(0, root?.aiLimit ?? 0))
                                    color: limitItem.colour
                                    font: Tokens.font.label.small
                                }
                            }
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "updates"
                    delegate: EntryWrapper {
                        margin: Tokens.spacing.extraSmall / 2

                        Item {
                            clip: true
                            implicitWidth: updCol.implicitWidth
                            implicitHeight: root.updatesPending ? updCol.implicitHeight : 0

                            Column {
                                id: updCol

                                MaterialIcon {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    animate: true
                                    text: "system_update_alt"
                                    color: SystemUpdates.updateStronglyAdvised ? Colours.palette.m3error : root.colour
                                    fontStyle: Tokens.font.icon.medium
                                }

                                StyledText {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: SystemUpdates.count > 0 ? SystemUpdates.count : "↑" // only caelestia_4 commits: no package count
                                    color: root.colour
                                    font: Tokens.font.label.small
                                }
                            }
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "lockStatus"
                    delegate: EntryWrapper {
                        LockStatus {
                            colour: root.colour
                            parentSpacing: root.spacing
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "audio"
                    delegate: EntryWrapper {
                        margin: Tokens.spacing.extraSmall / 2

                        MaterialIcon {
                            animate: true
                            text: Icons.getVolumeIcon(Audio.volume, Audio.muted)
                            color: root.colour
                            fontStyle: Tokens.font.icon.medium
                            fill: 1
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "microphone"
                    delegate: EntryWrapper {
                        margin: Tokens.spacing.extraSmall / 2
                        name: "audio" // Mic opens audio popout

                        MaterialIcon {
                            animate: true
                            text: Icons.getMicVolumeIcon(Audio.sourceVolume, Audio.sourceMuted)
                            color: root.colour
                            fontStyle: Tokens.font.icon.medium
                            fill: 1
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "kbLayout"
                    delegate: EntryWrapper {
                        StyledText {
                            animate: true
                            text: Hypr.kbLayout
                            color: root.colour
                            font: Tokens.font.mono.medium
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "network"
                    delegate: EntryWrapper {
                        MaterialIcon {
                            animate: true
                            text: Nmcli.activeEthernet ? "cable" : Nmcli.active ? Icons.getNetworkIcon(Nmcli.active.strength ?? 0) : "wifi_off"
                            color: root.colour
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "bluetooth"
                    delegate: EntryWrapper {
                        BluetoothStatus {
                            colour: root.colour
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "battery"
                    delegate: EntryWrapper {
                        BatteryStatus {
                            colour: root.colour
                        }
                    }
                }
            }
        }
    }

    component EntryWrapper: Item {
        required property var modelData
        required property int index
        property int margin: root.spacing / 2
        readonly property bool present: !root.collapsed(modelData)
        property real topGap: present && index !== root.firstPresent ? margin : 0
        property real bottomGap: present && index !== root.lastPresent ? margin : 0
        default property Item item
        property string name: modelData.id.toLowerCase()

        Layout.topMargin: Math.round(topGap)
        Layout.bottomMargin: Math.round(bottomGap)
        Layout.alignment: Qt.AlignHCenter

        implicitWidth: item?.implicitWidth ?? 0
        implicitHeight: item?.implicitHeight ?? 0

        children: item

        Behavior on topGap {
            Anim {
                type: Anim.SlowEffects
            }
        }

        Behavior on bottomGap {
            Anim {
                type: Anim.SlowEffects
            }
        }
    }
}
