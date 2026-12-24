import Caelestia.Config as CC // caelestia4: Tokens as CC.Tokens (unaliased, Caelestia's Config would shadow end-4's)
import qs.modules.caelestia.adapters // caelestia4: Colours (end-4 services below win shared names)
import qs.services
import qs.services.acp // caelestia4: the agent backend (AcpClient)
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.modules.caelestia.components // caelestia4: last, so StyledText is Caelestia's

Rectangle {
    id: root
    property int messageIndex
    property var messageData
    property var messageInputField
    // caelestia4: the backend this message belongs to (Ai, or AcpClient for an agent): its models name the header,
    // and deleting goes to it. A model id it doesn't know shows as the id (no TypeError)
    property var service: Ai
    readonly property var modelEntry: root.service?.models?.[root.messageData?.model]

    property real messagePadding: CC.Tokens.padding.medium
    property real contentSpacing: CC.Tokens.spacing.small
    readonly property string role: root.messageData?.role ?? ""
    // caelestia4: the actions show on hover and while editing; they keep their room at rest, so the text never moves
    readonly property bool actionsShown: cardHover.hovered || root.editing

    property bool enableMouseSelection: false
    property bool renderMarkdown: true
    property bool editing: false

    property list<var> messageBlocks: StringUtils.splitMarkdownBlocks(root.messageData?.content)

    // caelestia4: a card; in a wide page (Ctrl+O, a wide detached window) it keeps to a readable width, centred
    anchors.horizontalCenter: parent?.horizontalCenter
    width: Math.min(parent?.width ?? 0, Appearance.scaled(760))
    implicitHeight: columnLayout.implicitHeight + root.messagePadding * 2

    radius: CC.Tokens.rounding.large
    color: root.role === 'user' ? Qt.alpha(Colours.palette.m3primaryContainer, 0.35)
        : root.role === 'interface' ? "transparent" : Colours.tPalette.m3surfaceContainer
    border.width: root.role === 'interface' ? 1 : 0
    border.color: Colours.palette.m3outlineVariant

    HoverHandler {
        id: cardHover
    }

    function saveMessage() {
        if (!root.editing) return;
        // Get all Loader children (each represents a segment)
        const segments = messageContentColumnLayout.children
            .map(child => child.segment)
            .filter(segment => (segment));

        // Reconstruct markdown
        const newContent = segments.map(segment => {
            if (segment.type === "code") {
                const lang = segment.lang ? segment.lang : "";
                // Remove trailing newlines
                const code = segment.content.replace(/\n+$/, "");
                return "```" + lang + "\n" + code + "\n```";
            } else {
                return segment.content;
            }
        }).join("");

        root.editing = false
        // caelestia4: an edit counts even when it is undone later: a preview made from the text before is void
        if (newContent !== root.messageData.content) root.messageData.revision += 1;
        root.messageData.content = newContent;
    }

    Keys.onPressed: (event) => {
        if ( // Prevent de-select
            event.key === Qt.Key_Control || 
            event.key == Qt.Key_Shift || 
            event.key == Qt.Key_Alt || 
            event.key == Qt.Key_Meta
        ) {
            event.accepted = true
        }
        // Ctrl + S to save
        if ((event.key === Qt.Key_S) && event.modifiers == Qt.ControlModifier) {
            root.saveMessage();
            event.accepted = true;
        }
    }

    ColumnLayout { // Main layout of the whole thing
        id: columnLayout

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: messagePadding
        spacing: root.contentSpacing

        RowLayout { // Header (caelestia4: a small avatar and the name, no band; the actions fade in on hover)
            id: headerRowLayout
            Layout.fillWidth: true
            spacing: CC.Tokens.spacing.small

            Rectangle { // the avatar
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: Appearance.scaled(24) // caelestia4: the icon in it follows the text size
                implicitHeight: implicitWidth
                radius: CC.Tokens.rounding.full
                color: root.role === 'user' ? Colours.palette.m3primaryContainer
                    : root.role === 'interface' ? Colours.tPalette.m3surfaceContainerHighest : Colours.palette.m3secondaryContainer

                CustomIcon {
                    id: modelIcon
                    anchors.centerIn: parent
                    visible: messageData?.role == 'assistant' && (root.modelEntry?.icon ?? "") !== ""
                    width: Appearance.font.pixelSize.normal
                    height: Appearance.font.pixelSize.normal
                    source: messageData?.role == 'assistant' ? (root.modelEntry?.icon ?? "") :
                        messageData?.role == 'user' ? 'linux-symbolic' : 'desktop-symbolic'

                    colorize: true
                    color: Colours.palette.m3onSecondaryContainer
                }

                MaterialSymbol {
                    id: roleIcon
                    anchors.centerIn: parent
                    visible: !modelIcon.visible
                    iconSize: Appearance.font.pixelSize.normal
                    color: root.role === 'user' ? Colours.palette.m3onPrimaryContainer
                        : root.role === 'interface' ? Colours.palette.m3outline : Colours.palette.m3onSecondaryContainer
                    text: messageData?.role == 'user' ? 'person' :
                        messageData?.role == 'interface' ? 'settings' :
                        messageData?.role == 'assistant' ? (root.modelEntry?.symbol ?? 'neurology') :
                        'computer'
                }
            }

            StyledText {
                id: providerName
                Layout.alignment: Qt.AlignVCenter
                Layout.fillWidth: true
                elide: Text.ElideRight
                font: CC.Tokens.font.label.medium
                color: Colours.palette.m3onSurfaceVariant
                text: messageData?.role == 'assistant' ? (root.modelEntry?.name ?? messageData?.model ?? "") :
                    (messageData?.role == 'user' && SystemInfo.username) ? SystemInfo.username :
                    Translation.tr("Interface")
            }

            MaterialSymbol { // Not visible to model
                id: notVisibleToModelText
                visible: messageData?.role == 'interface'
                Layout.alignment: Qt.AlignVCenter
                iconSize: Appearance.font.pixelSize.small
                color: Colours.palette.m3outline
                text: "visibility_off"

                HoverHandler {
                    id: notVisibleHover
                }
                StyledToolTip {
                    text: Translation.tr("Not visible to model")
                    extraVisibleCondition: false
                    alternativeVisibleCondition: notVisibleHover.hovered
                }
            }

            RowLayout { // caelestia4: was end-4 ButtonGroup; it keeps its room at rest (only its opacity changes)
                spacing: CC.Tokens.spacing.extraSmall
                opacity: root.actionsShown ? 1 : 0
                enabled: root.actionsShown // hidden ones take no click

                Behavior on opacity {
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }
                AiMessageControlButton {
                    id: regenButton
                    buttonIcon: "refresh"
                    visible: messageData?.role === 'assistant' && root.service === Ai // caelestia4: an agent keeps its own history

                    onClicked: {
                        Ai.regenerate(root.messageIndex)
                    }
                    
                    StyledToolTip {
                        text: Translation.tr("Regenerate")
                    }
                }

                AiMessageControlButton { // caelestia4: only with ai.review.enabled, on an answer linked to its question
                    id: reviewButton
                    objectName: "reviewButton"
                    buttonIcon: "rate_review"
                    visible: AssistantReview.canReview(root.service, root.messageData)
                    activated: AssistantReview.preview?.answer === root.messageData
                    onClicked: {
                        if (AssistantReview.preview?.answer === root.messageData) AssistantReview.close("");
                        else AssistantReview.open(root.service, root.messageData);
                    }

                    StyledToolTip {
                        text: Translation.tr("Review")
                    }
                }

                AiMessageControlButton {
                    id: copyButton
                    buttonIcon: activated ? "inventory" : "content_copy"

                    onClicked: {
                        Quickshell.clipboardText = root.messageData?.content
                        copyButton.activated = true
                        copyIconTimer.restart()
                    }

                    Timer {
                        id: copyIconTimer
                        interval: 1500
                        repeat: false
                        onTriggered: {
                            copyButton.activated = false
                        }
                    }
                    
                    StyledToolTip {
                        text: Translation.tr("Copy")
                    }
                }
                AiMessageControlButton {
                    id: editButton
                    activated: root.editing
                    // caelestia4: not while a request waits for approval (an edit here wouldn't change what runs)
                    enabled: (root.messageData?.done ?? false) && !(root.messageData?.functionPending ?? false)
                    buttonIcon: "edit"
                    onClicked: {
                        root.editing = !root.editing
                        if (!root.editing) { // Save changes
                            root.saveMessage()
                        }
                    }
                    StyledToolTip {
                        text: root.editing ? Translation.tr("Save") : Translation.tr("Edit")
                    }
                }
                AiMessageControlButton {
                    id: toggleMarkdownButton
                    activated: !root.renderMarkdown
                    buttonIcon: "code"
                    onClicked: {
                        root.renderMarkdown = !root.renderMarkdown
                    }
                    StyledToolTip {
                        text: Translation.tr("View Markdown source")
                    }
                }
                AiMessageControlButton {
                    id: deleteButton
                    buttonIcon: "close"
                    onClicked: {
                        root.service.removeMessage(root.messageIndex) // caelestia4: Ai or AcpClient
                    }
                    StyledToolTip {
                        text: Translation.tr("Delete")
                    }
                }
            }
        }

        Loader {
            Layout.fillWidth: true
            active: (root.messageData?.localFilePath?.length ?? 0) > 0 // a bool even while the message is removed
            sourceComponent: AttachedFileIndicator {
                filePath: root.messageData?.localFilePath
                canRemove: false
            }
        }

        ColumnLayout { // Message content
            id: messageContentColumnLayout
            spacing: 0

            Item {
                Layout.fillWidth: true
                implicitHeight: loadingIndicatorLoader.shown ? loadingIndicatorLoader.implicitHeight : 0
                implicitWidth: loadingIndicatorLoader.implicitWidth
                visible: implicitHeight > 0

                Behavior on implicitHeight {
                    animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
                }
                FadeLoader {
                    id: loadingIndicatorLoader
                    anchors.centerIn: parent
                    shown: (root.messageBlocks.length < 1) && (!root.messageData.done)
                    sourceComponent: MaterialLoadingIndicator {
                        loading: true
                    }
                }
            }
            Repeater {
                model: ScriptModel {
                    values: root.messageBlocks
                }
                delegate: DelegateChooser {
                    id: messageDelegate
                    role: "type"

                    DelegateChoice { roleValue: "code"; MessageCodeBlock {
                        editing: root.editing
                        renderMarkdown: root.renderMarkdown
                        enableMouseSelection: root.enableMouseSelection
                        segmentContent: modelData.content
                        segmentLang: modelData.lang
                        messageData: root.messageData
                    } }
                    DelegateChoice { roleValue: "think"; MessageThinkBlock {
                        editing: root.editing
                        renderMarkdown: root.renderMarkdown
                        enableMouseSelection: root.enableMouseSelection
                        segmentContent: modelData.content
                        messageData: root.messageData
                        done: root.messageData?.done ?? false
                        completed: modelData.completed ?? false
                    } }
                    DelegateChoice { roleValue: "text"; MessageTextBlock {
                        editing: root.editing
                        renderMarkdown: root.renderMarkdown
                        enableMouseSelection: root.enableMouseSelection
                        segmentContent: modelData.content
                        messageData: root.messageData
                        done: root.messageData?.done ?? false
                        forceDisableChunkSplitting: root.messageData?.content.includes("```") ?? true
                    } }
                }
            }
        }

        StyledText {
            visible: root.messageData?.approvalExpired ?? false
            text: Translation.tr("Approval expired")
            color: Colours.palette.m3onSurfaceVariant
            font: CC.Tokens.font.label.medium
        }

        Loader { // caelestia4: the Review preview of this answer (services/AssistantReview.qml)
            Layout.fillWidth: true
            active: AssistantReview.preview !== null && AssistantReview.preview.answer === root.messageData
            visible: active
            sourceComponent: AiReviewBox {}
        }

        StyledText { // caelestia4: a preview that closed by itself: nothing was copied
            visible: AssistantReview.enabled && AssistantReview.closedWhy === "changed" && AssistantReview.closedAnswer === root.messageData
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: Translation.tr("The chat changed, so the preview was closed and nothing was copied. Open Review again.")
            color: Colours.palette.m3onSurfaceVariant
            font: CC.Tokens.font.label.medium
        }

        Loader { // caelestia4: a command or config change the model asks for, waiting for Approve/Reject
            Layout.fillWidth: true
            active: root.messageData?.functionPending ?? false
            visible: active
            sourceComponent: AiApprovalBox {
                messageData: root.messageData
            }
        }

        Loader { // caelestia4: an agent's permission request for this tool call (AcpClient), waiting for one of its options
            Layout.fillWidth: true
            active: root.service !== Ai && AcpClient.pendingPermission(root.messageData) !== null
            visible: active
            sourceComponent: AcpPermissionBox {
                messageData: root.messageData
            }
        }

        Flow { // Annotations
            visible: root.messageData?.annotationSources?.length > 0
            spacing: 5
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignLeft

            Repeater {
                model: ScriptModel {
                    values: root.messageData?.annotationSources || []
                }
                delegate: AnnotationSourceButton {
                    required property var modelData
                    displayText: modelData.text
                    url: modelData.url
                }
            }
        }

        Flow { // Search queries
            visible: root.messageData?.searchQueries?.length > 0
            spacing: 5
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignLeft

            Repeater {
                model: ScriptModel {
                    values: root.messageData?.searchQueries || []
                }
                delegate: SearchQueryButton {
                    required property var modelData
                    query: modelData
                }
            }
        }

    }
}

