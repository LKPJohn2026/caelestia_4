import Caelestia.Config as CC // caelestia4: Tokens as CC.Tokens (unaliased, Caelestia's Config would shadow end-4's)
import qs.modules.caelestia.adapters // caelestia4: Colours (end-4 services below win shared names)
import qs.services
import qs.services.team // caelestia4: TeamController (which page is shown)
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import Qt.labs.synchronizer
import qs.modules.caelestia.components // caelestia4: last, so StyledText is Caelestia's
import qs.modules.caelestia.components.controls

Item {
    id: root
    required property var scopeRoot
    property int sidebarPadding: CC.Tokens.padding.small
    anchors.fill: parent
    property bool aiChatEnabled: Config.options.policies.ai !== 0
    property bool translatorEnabled: Config.options.sidebar.translator.enable
    property bool animeEnabled: Config.options.policies.weeb !== 0
    property bool animeCloset: Config.options.policies.weeb === 2
    property var tabButtonList: [
        ...(root.aiChatEnabled ? [{"icon": "neurology", "name": Translation.tr("Intelligence")}] : []),
        ...(root.translatorEnabled ? [{"icon": "translate", "name": Translation.tr("Translator")}] : []),
        ...((root.animeEnabled && !root.animeCloset) ? [{"icon": "bookmark_heart", "name": Translation.tr("Anime")}] : [])
    ]
    // caelestia4: two pages. "chat" is end-4's tabs (the AI chat, the translator, ...); "reviews" is the request list
    // (ReviewList.qml). The word lives in TeamController, so the drawer and the detached window agree and it can be
    // set before this item exists.
    // The chat pages are made the first time the page is "chat", and not before: making AiChat starts the selected
    // agent and takes a staged hand-off and a dictated text into its input, and looking at a review request must do
    // none of that. Once made they stay, hidden while the list is shown, so the draft, a running turn and a
    // dictation in progress are as they were when the user comes back.
    // A hand-off goes into the chat's input, so the chat (the first tab) comes to the front of the other tabs
    Connections {
        target: AssistantHandoff
        enabled: root.aiChatEnabled
        function onOpenRequested() {
            root.swipeView?.setCurrentIndex(0);
        }
    }
    readonly property bool listShown: TeamController.page === "reviews"
    property bool chatMade: false
    onListShownChanged: {
        if (!root.listShown) root.chatMade = true;
        // The keyboard follows the page (in the window the user is in): the hidden page must not keep it
        if (root.Window.active) Qt.callLater(root.focusActiveItem);
    }
    Component.onCompleted: if (!root.listShown) root.chatMade = true
    readonly property var swipeView: chatLoader.item?.swipe ?? null
    property int tabCount: swipeView?.count ?? 0

    function focusActiveItem() {
        if (root.listShown) listLoader.item?.forceActiveFocus();
        else swipeView?.currentItem?.forceActiveFocus();
    }

    Keys.onPressed: (event) => {
        if (event.modifiers === Qt.ControlModifier) {
            if (root.listShown || !swipeView) return; // caelestia4: the tabs are not on screen
            if (event.key === Qt.Key_PageDown) {
                swipeView.incrementCurrentIndex()
                event.accepted = true;
            }
            else if (event.key === Qt.Key_PageUp) {
                swipeView.decrementCurrentIndex()
                event.accepted = true;
            }
        }
    }

    ColumnLayout {
        anchors {
            fill: parent
            margins: sidebarPadding
        }
        spacing: sidebarPadding

        // caelestia4: the way to the review requests and the shared rooms while nothing runs (the bar's counts show
        // only with activity). It only turns the page: nothing is started or sent, and the chat pages stay as they
        // are. On a row of its own, so it is there with a single tab (no tab row) and takes no width from several.
        // Shown when showReviews() would be allowed: Review on and the AI not off
        IconTextButton {
            id: teamEntry
            objectName: "teamEntry"
            visible: !root.listShown && TeamController.review && (TeamController.ai === 1 || TeamController.ai === 2)
            Layout.alignment: Qt.AlignRight
            type: IconTextButton.Tonal
            icon: "group"
            text: Translation.tr("Team")
            activeFocusOnTab: visible
            border.width: activeFocus ? 2 : 0
            border.color: Colours.palette.m3onSurface
            Accessible.role: Accessible.Button
            Accessible.name: text
            Accessible.description: Translation.tr("Open review requests")
            Accessible.onPressAction: if (visible) teamEntry.clicked()
            Keys.onReturnPressed: event => { if (!event.isAutoRepeat) teamEntry.clicked(); }
            Keys.onEnterPressed: event => { if (!event.isAutoRepeat) teamEntry.clicked(); }
            Keys.onSpacePressed: event => { if (!event.isAutoRepeat) teamEntry.clicked(); }
            onClicked: TeamController.showReviews()
        }

        // caelestia4: Caelestia tonal tabs (was end-4's floating ToolbarTabBar)
        RowLayout {
            id: tabBar
            objectName: "assistantTabs"

            visible: root.tabButtonList.length > 1 && !root.listShown && root.swipeView !== null // caelestia4
            Layout.fillWidth: true
            spacing: CC.Tokens.spacing.small

            Repeater {
                model: root.tabButtonList

                IconTextButton {
                    required property var modelData
                    required property int index

                    Layout.fillWidth: true
                    type: IconTextButton.Tonal
                    isToggle: true
                    checked: root.swipeView?.currentIndex === index
                    icon: modelData.icon
                    text: modelData.name
                    onClicked: root.swipeView?.setCurrentIndex(index)
                }
            }
        }

        Loader { // caelestia4: the request list, only while it is the page
            id: listLoader
            objectName: "reviewListLoader"
            active: root.listShown
            visible: active
            Layout.fillWidth: true
            Layout.fillHeight: true
            sourceComponent: StyledRect {
                radius: CC.Tokens.rounding.large
                color: Colours.tPalette.m3surfaceContainer

                ReviewList {
                    anchors.fill: parent
                }
            }
        }

        Loader { // caelestia4: the chat pages, made on the first visit and kept (chatMade above)
            id: chatLoader
            objectName: "chatPagesLoader"
            active: root.chatMade
            visible: active && !root.listShown
            enabled: visible // hidden, it takes no key: a disabled item cannot hold the keyboard
            Layout.fillWidth: true
            Layout.fillHeight: true
            sourceComponent: chatPages
        }

        Component {
            id: chatPages

        StyledRect {
            readonly property alias swipe: swipeView
            implicitWidth: swipeView.implicitWidth
            implicitHeight: swipeView.implicitHeight
            radius: CC.Tokens.rounding.large
            color: Colours.tPalette.m3surfaceContainer

            SwipeView { // Content pages
                id: swipeView
                anchors.fill: parent
                spacing: 10

                clip: true
                layer.enabled: true
                layer.effect: OpacityMask {
                    maskSource: Rectangle {
                        width: swipeView.width
                        height: swipeView.height
                        radius: CC.Tokens.rounding.large
                    }
                }

                contentChildren: [
                    ...(root.aiChatEnabled ? [aiChat.createObject()] : []),
                    ...(root.translatorEnabled ? [translator.createObject()] : []),
                    ...((root.tabButtonList.length === 0 || (!root.aiChatEnabled && !root.translatorEnabled && root.animeCloset)) ? [placeholder.createObject()] : []),
                    ...(root.animeEnabled ? [anime.createObject()] : []),
                ]
            }
        }

        }

        Component {
            id: aiChat
            AiChat {}
        }
        Component {
            id: translator
            Translator {}
        }
        Component {
            id: anime
            Anime {}
        }
        Component {
            id: placeholder
            Item {
                StyledText {
                    anchors.centerIn: parent
                    text: root.animeCloset ? Translation.tr("Nothing") : Translation.tr("Enjoy your empty sidebar...")
                    color: Colours.palette.m3outline
                }
            }
        }
    }
}