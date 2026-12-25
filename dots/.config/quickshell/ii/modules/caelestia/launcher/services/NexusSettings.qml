pragma Singleton

import QtQuick
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.nexus
import qs.modules.caelestia.nexus.navpane
import qs.modules.common as E4C // caelestia4: keep
import qs.modules.common.models as E4M // caelestia4: keep

// caelestia4: the launcher's settings search (">settings tray"): the same index and ranking as Nexus's own search
// (SearchIndex, which needs no Nexus window), made the first time the prefix is typed. Each result is a launcher action
// ({name, desc, icon, onClicked(list)}, shown by ActionItem); opening one opens Nexus on that page, at that row.
// The same index finds the settings of the mixed list (plainText, plainRows), there only by the words of their titles
QtObject {
    id: root

    // The launcher's text, set by AppList while it is in the "settings" state
    property string text
    readonly property string prefix: `${GlobalConfig.launcher.actionPrefix}settings `
    readonly property string query: {
        if (plainText === "")
            return text.startsWith(prefix) ? text.slice(prefix.length) : "";
        // "is:changed" and "is:advanced" are filters of the settings search only
        return plainText.trim().length < 2 || /(^|\s)is:/i.test(plainText) ? "" : plainText;
    }

    // The launcher's text while its list is the mixed one, set by AppList; "" else, and with search.unified.settings off
    property string plainText
    readonly property int perKind: E4C.Config.options.search.unified.perKind

    property SearchIndex index: null

    onTextChanged: {
        if (text.startsWith(prefix))
            prepare();
    }
    onPlainTextChanged: {
        if (plainText !== "")
            prepare();
    }

    // The index takes a moment to make: the launcher asks for it once it has opened (Wrapper.qml), not at the first key
    function prepare(): void {
        if (!index)
            index = _indexComp.createObject(root);
    }

    readonly property Component _indexComp: Component {
        SearchIndex {
            id: idx

            query: root.query
            limit: root.plainText === "" ? 30 : root.perKind
            // Every typed word in the title, or the title's own start (see SearchIndex's score)
            minScore: root.plainText === "" ? 0 : 560
            // "is:changed" needs the live values (the global layer's, as no screen is asked for)
            active: idx.parsed.changed
        }
    }

    readonly property var results: {
        if (!index)
            return [];
        if (!query.trim())
            return [_openNexus];
        return index.results.list.map(it => ({
                    name: it.title,
                    desc: it.kind === "setting" ? it.breadcrumb : (it.breadcrumb || it.desc || ""),
                    icon: it.icon || "settings",
                    onClicked: list => root.open(it, list)
                }));
    }

    // For the mixed list (unified.js): rows with E4ResultItem's fields
    readonly property var plainRows: {
        if (!index || plainText === "" || query === "")
            return [];
        return index.results.list.map(it => ({
                    key: `set:${it.id}`,
                    result: {
                        name: it.title,
                        type: Tr.trCtx("Setting", "launcher result"),
                        comment: it.kind === "setting" ? it.breadcrumb : (it.breadcrumb || it.desc || ""),
                        iconName: it.icon || "settings",
                        iconType: E4M.LauncherSearchResult.IconType.Material,
                        verb: Tr.trCtx("Open", "launcher result"),
                        execute: () => root.open(it, null)
                    }
                }));
    }

    // With nothing typed yet: Enter opens Nexus where it was
    readonly property var _openNexus: ({
            name: Tr.tr("Open settings"),
            desc: Tr.tr("Or type to find a setting"),
            icon: "settings",
            onClicked: list => {
                list.screenState.launcher = false;
                WindowFactory.create();
            }
        })

    // As Nexus's search opens a result: a setting at its row (unless no row shows it), a page at its top
    function open(it: var, list: var): void {
        if (list?.screenState)
            list.screenState.launcher = false;
        WindowFactory.openAt(it.kind === "setting" && !it.noRow ? `${it.route}#${it.id}` : it.route);
    }
}
