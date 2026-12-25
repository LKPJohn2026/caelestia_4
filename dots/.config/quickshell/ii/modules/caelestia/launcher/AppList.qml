pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.components
import qs.modules.caelestia.components.containers
import qs.modules.caelestia.components.controls
import qs.modules.caelestia.adapters
import qs.modules.caelestia.launcher.items
import qs.modules.caelestia.launcher.services
import qs.services as E4 // caelestia4: keep
import qs.modules.common as E4C // caelestia4: keep
import qs.modules.common.models as E4M // caelestia4: keep
import "services/unified.js" as Unified

StyledListView {
    id: root

    required property SearchBar search
    required property ScreenState screenState

    property string displayText

    readonly property string requestedState: stateForText(search.text)
    readonly property string displayState: stateForText(displayText)

    function syncDisplayText(): void {
        if (screenState.launcher && requestedState === displayState)
            showText(search.text);
    }

    // caelestia4: end-4 search prefixes (clipboard ; emoji : math = command $ web ? actions /) route to end-4's
    // LauncherSearch ("e4" state). end-4's app prefix is skipped: it clashes with Caelestia's actionPrefix (">").
    function isE4Text(text: string): bool {
        const p = E4C.Config.options.search.prefix;
        const caelestiaPrefix = GlobalConfig.launcher.actionPrefix;
        for (const e4p of [p.clipboard, p.emojis, p.math, p.shellCommand, p.webSearch, p.action])
            if (e4p && e4p !== caelestiaPrefix && text.startsWith(e4p))
                return true;
        return false;
    }

    // caelestia4: the mixed list (services/unified.js, search.unified): a text without any prefix finds apps, open
    // windows, settings, files and sums at once. Off: apps, and end-4's rows when none matches
    readonly property var unified: E4C.Config.options.search.unified

    function isPlain(text: string): bool {
        const special = GlobalConfig.launcher.specialPrefix;
        return unified.enable && text.trim() !== "" && !isE4Text(text) && !text.startsWith(GlobalConfig.launcher.actionPrefix) && !(special && text.startsWith(special));
    }

    function stateForText(text: string): string {
        const prefix = GlobalConfig.launcher.actionPrefix;
        if (isE4Text(text))
            return "e4";
        if (text.startsWith(prefix)) {
            // caelestia4: ">settings tray" searches Nexus's settings (NexusSettings)
            for (const action of ["calc", "scheme", "variant", "settings"])
                if (text.startsWith(`${prefix}${action} `))
                    return action;

            return "actions";
        }

        // caelestia4: no app matches -> end-4 fallbacks (math result, run command, web search, actions). The mixed
        // list has its own, in the same state: typing on never fades the list out and in again
        if (!isPlain(text) && text.trim() !== "" && Apps.search(text).length === 0)
            return "e4";

        return "apps";
    }

    // caelestia4: the run prefix ($) gets its own results instead of end-4's (which runs the command invisibly
    // and adds a calculator/web-search row for "$…"): a hint while only "$" is typed, else one row that runs
    // the command in the default terminal (uwsm -T, ~/.config/xdg-terminals.list) with an interactive fish left
    // open afterwards, so the output stays visible.
    function shellResults(text: string): var {
        const command = text.slice(E4C.Config.options.search.prefix.shellCommand.length).trim();
        const base = {
            iconType: E4M.LauncherSearchResult.IconType.Material,
            iconName: "terminal",
            fontType: E4M.LauncherSearchResult.FontType.Monospace
        };
        if (command.length === 0)
            return [Object.assign({}, base, {
                    name: Tr.tr("Type a command to run"),
                    type: Tr.tr("Opens in a terminal, window stays open"),
                    verb: "",
                    execute: () => {}
                })];
        return [Object.assign({}, base, {
                name: command,
                type: Tr.tr("Run in a terminal"),
                verb: Tr.tr("Run"),
                execute: () => E4.AppLauncher.execInTerminal(["fish", "-C", command])
            })];
    }

    function resultsForText(text: string): var {
        const runPrefix = E4C.Config.options.search.prefix.shellCommand;
        if (runPrefix.length > 0 && text.startsWith(runPrefix))
            return shellResults(text);
        switch (stateForText(text)) {
        case "actions":
            return Actions.query(text);
        case "calc":
            return [0];
        case "scheme":
            return Schemes.query(text);
        case "variant":
            return M3Variants.query(text);
        case "settings":
            return NexusSettings.results;
        case "e4":
            return E4.LauncherSearch.results;
        default:
            // Rows as unified.js makes them, which MixedItem shows
            if (!isPlain(text))
                return Apps.search(text).map(Unified.appRow);
            return Unified.merge({
                maths: Maths.row,
                apps: plainApps,
                windows: plainWindows,
                settings: NexusSettings.plainRows,
                files: Files.rows,
                fallback: () => fallbackRows(text)
            }, text, unified.perKind);
        }
    }

    // caelestia4: each source of the mixed list on its own, so a change in one doesn't search the others again
    readonly property string plainText: isPlain(displayText) ? displayText : ""
    readonly property var plainApps: plainText === "" ? [] : Apps.search(plainText)
    readonly property var plainWindows: plainText === "" || !unified.windows ? [] : Windows.search(plainText, unified.perKind)

    // What end-4's search offers when no app matches, in its order: the answer first when the text begins with a digit
    function fallbackRows(text: string): var {
        const rows = E4.LauncherSearch.appResults(text);
        if (E4C.Config.options.search.prefix.showDefaultActionsWithoutPrefix)
            rows.push(E4.LauncherSearch.commandResult(text), E4.LauncherSearch.webResult(text));
        return (Maths.maybeRow ? [Maths.maybeRow] : []).concat(rows.map((result, i) => ({
                        key: `fb:${i}`,
                        result: result
                    })));
    }

    property Binding mathsBinding: Binding {
        target: Maths
        property: "text"
        value: root.plainText
    }

    property Binding filesBinding: Binding {
        target: Files
        property: "text"
        value: root.unified.files ? root.plainText : ""
    }

    property Binding plainSettingsBinding: Binding {
        target: NexusSettings
        property: "plainText"
        value: root.unified.settings ? root.plainText : ""
    }

    // caelestia4: feed the typed text to end-4's search while in the "e4" state
    property Binding e4QueryBinding: Binding {
        target: E4.LauncherSearch
        property: "query"
        value: root.displayText
        when: root.displayState === "e4"
    }

    // caelestia4: feed the typed text to the settings search while in the "settings" state
    property Binding settingsQueryBinding: Binding {
        target: NexusSettings
        property: "text"
        value: root.displayText
        when: root.displayState === "settings"
    }

    // caelestia4: what the list shows. New text shows its results at once (Enter right after a key acts on them, and a
    // state's delegate never gets the last state's rows); any other change (the installed apps, end-4's or the
    // settings search's results) on the next pass of the event loop, once per batch. A rescan of the installed apps
    // changes the results once per app, some of them from inside an object's destructor, and rebuilding the list's
    // rows there crashed Qt's delegate model
    readonly property var liveResults: root.resultsForText(root.displayText)
    property var shownResults: []

    // The row that is selected stays so when other rows come or go around it (the files' answer, a window that opens);
    // the first one is when that row is gone, or has no key (the rows of the prefixes)
    function showResults(): void {
        const key = shownResults[currentIndex]?.key;
        shownResults = liveResults;
        currentIndex = key === undefined ? 0 : Math.max(0, shownResults.findIndex(r => r.key === key));
    }

    function showText(text: string): void {
        if (text !== "")
            TypedList.list = root;
        displayText = text; // liveResults follows this before the next line
        shownResults = liveResults;
        currentIndex = 0;
    }

    onLiveResultsChanged: Qt.callLater(root.showResults)

    model: ScriptModel {
        values: root.shownResults
        objectProp: "key" // a row that is the same thing keeps its item; rows without a key are compared as they are
    }

    spacing: Tokens.spacing.small
    orientation: Qt.Vertical
    // caelestia4: the rows grow with the text size (Nexus > Look & feel), which their two lines outgrow else
    implicitHeight: (Math.round(Tokens.sizes.launcher.itemHeight * Math.max(1, Config.appearance.font.scale)) + spacing) * Math.min(Config.launcher.maxShown, count) - spacing

    preferredHighlightBegin: 0
    preferredHighlightEnd: height
    highlightRangeMode: ListView.ApplyRange

    highlightFollowsCurrentItem: false
    highlight: StyledRect {
        radius: Tokens.rounding.large
        color: Colours.palette.m3onSurface
        opacity: 0.08

        y: root.currentItem?.y ?? 0
        implicitWidth: root.width
        implicitHeight: root.currentItem?.implicitHeight ?? 0

        Behavior on y {
            Anim {}
        }
    }

    state: screenState.launcher ? requestedState : displayState

    onStateChanged: {
        if (state === "scheme" || state === "variant")
            Schemes.reload();
    }

    Component.onCompleted: showText(search.text)
    // caelestia4: the launcher closed on an end-4 prefix (the clipboard view: ";") leaves that query in LauncherSearch,
    // since a Binding destroyed while active restores nothing. Its results would then be built again, for the whole
    // clipboard history, at every copy, with nothing showing them
    // caelestia4: as much for the mixed list's sources: a sum, the settings' index at every change of a setting, and the
    // process that lists the files
    // caelestia4: not when another screen's launcher is typed in by now: this one is destroyed only after its closing
    // animation, and the sources are one for all screens
    Component.onDestruction: {
        if (TypedList.list && TypedList.list !== root)
            return;
        TypedList.list = null;
        E4.LauncherSearch.query = "";
        Maths.text = "";
        NexusSettings.plainText = "";
        Files.close();
    }

    states: [
        State {
            name: "apps"

            PropertyChanges {
                root.delegate: appItem
            }
        },
        State {
            name: "actions"

            PropertyChanges {
                root.delegate: actionItem
            }
        },
        State {
            name: "calc"

            PropertyChanges {
                root.delegate: calcItem
            }
        },
        State {
            name: "scheme"

            PropertyChanges {
                root.delegate: schemeItem
            }
        },
        State {
            name: "variant"

            PropertyChanges {
                root.delegate: variantItem
            }
        },
        State {
            name: "settings"

            PropertyChanges {
                root.delegate: actionItem
            }
        },
        State {
            name: "e4"

            PropertyChanges {
                root.delegate: e4Item
            }
        }
    ]

    transitions: Transition {
        SequentialAnimation {
            ParallelAnimation {
                Anim {
                    target: root
                    property: "opacity"
                    from: 1
                    to: 0
                    duration: Tokens.anim.durations.small
                    easing: Tokens.anim.standardAccel
                }
                Anim {
                    target: root
                    property: "scale"
                    from: 1
                    to: 0.9
                    duration: Tokens.anim.durations.small
                    easing: Tokens.anim.standardAccel
                }
            }
            PropertyAction {
                target: root
                property: "delegate"
                value: null
            }
            ScriptAction {
                script: root.showText(root.search.text) // caelestia4: with its results, before the delegate below
            }
            PropertyAction {
                target: root
                property: "delegate"
            }
            ParallelAnimation {
                Anim {
                    target: root
                    property: "opacity"
                    from: 0
                    to: 1
                    duration: Tokens.anim.durations.small
                    easing: Tokens.anim.standardDecel
                }
                Anim {
                    target: root
                    property: "scale"
                    from: 0.9
                    to: 1
                    duration: Tokens.anim.durations.small
                    easing: Tokens.anim.standardDecel
                }
            }
            PropertyAction {
                targets: [root.add, root.remove]
                property: "enabled"
                value: true
            }
        }
    }

    StyledScrollBar.vertical: StyledScrollBar {
        flickable: root
    }

    add: Transition {
        enabled: !root.state

        Anim {
            type: Anim.DefaultEffects
            property: "opacity"
            from: 0
            to: 1
        }
    }

    remove: Transition {
        enabled: !root.state

        Anim {
            type: Anim.DefaultEffects
            property: "opacity"
            from: 1
            to: 0
        }
    }

    move: Transition {
        Anim {
            property: "y"
        }
        Anim {
            type: Anim.DefaultEffects
            property: "opacity"
            to: 1
        }
    }

    addDisplaced: Transition {
        Anim {
            property: "y"
            type: Anim.StandardSmall
        }
        Anim {
            type: Anim.DefaultEffects
            property: "opacity"
            to: 1
        }
    }

    displaced: Transition {
        Anim {
            property: "y"
        }
        Anim {
            type: Anim.DefaultEffects
            property: "opacity"
            to: 1
        }
    }

    Component {
        id: e4Item

        E4ResultItem {
            screenState: root.screenState
        }
    }

    Component {
        id: appItem

        MixedItem {
            screenState: root.screenState
        }
    }

    Component {
        id: actionItem

        ActionItem {
            list: root
        }
    }

    Component {
        id: calcItem

        CalcItem {
            list: root
        }
    }

    Component {
        id: schemeItem

        SchemeItem {
            list: root
        }
    }

    Component {
        id: variantItem

        VariantItem {
            list: root
        }
    }

    Connections {
        function onTextChanged() {
            root.syncDisplayText();
        }

        target: root.search
    }

    Connections {
        function onLauncherChanged() {
            root.syncDisplayText();
        }

        target: root.screenState
    }
}
