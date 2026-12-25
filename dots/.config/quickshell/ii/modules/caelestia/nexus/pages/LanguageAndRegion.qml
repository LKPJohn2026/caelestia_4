import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.components
import qs.modules.caelestia.components.controls
import qs.modules.caelestia.adapters
import qs.modules.caelestia.nexus.common
import qs.services as E4 // caelestia4: keep (Translation: dates in the chosen language, end-4's languages)

PageBase {
    id: root

    readonly property Component menuItemComp: Component {
        MenuItem {}
    }

    // caelestia4: a language written in itself, for one that isn't among the row's choices
    function languageName(code: string): string {
        const locale = Qt.locale(code);
        const name = locale.name === "C" ? code : locale.nativeLanguageName || code;
        return E4.Translation.allAvailableLanguages.includes(E4.Translation.languageCode) ? Tr.tr("%1 (partly translated)").arg(name) : name;
    }

    // caelestia4: long date format: the presets are the registry entry's `options` (labels for search and Changed);
    // the menu shows each one as today's date. "Custom…" (or a saved value that is no preset) shows the raw field
    readonly property var dateNow: new Date()
    // The presets that read differently today: the language's own order is the same as one of the others in most
    // languages. Of two that read the same the chosen one stays, else the first
    function distinct(options: var, chosen: var): var {
        const texts = options.map(o => E4.Translation.formatPattern(root.dateNow, o.value));
        return options.filter((o, i) => o.value === chosen || !options.some((p, j) => j !== i && texts[j] === texts[i] && (p.value === chosen || j < i)));
    }
    readonly property var datePresets: dateRow.link.entry?.options ?? []
    readonly property list<MenuItem> dateItems: distinct(datePresets, dateRow.link.value).map(o => menuItemComp.createObject(root, {
            text: E4.Translation.formatPattern(root.dateNow, o.value),
            value: o.value
        }))
    property bool dateCustomPicked
    // caelestia4: a change from outside the menu (reset, undo, the field) drops the Custom pick; a non-preset value
    // still shows Custom by itself. Picking Custom… does not change the value, so the pick stays until then
    // caelestia4: held in a property: a bare Connections here crashes qs's type loader (compile-check SIGSEGV)
    readonly property Connections _dateLinkWatch: Connections {
        target: dateRow.link

        function onValueChanged() {
            root.dateCustomPicked = false;
        }
    }

    readonly property bool dateCustom: dateCustomPicked || !datePresets.some(o => o.value === dateRow.link.value)

    // caelestia4: short date format (a preset's vertical end-4 bar clock), the same way as the long one above
    readonly property var shortDatePresets: shortDateRow.link.entry?.options ?? []
    readonly property list<MenuItem> shortDateItems: distinct(shortDatePresets, shortDateRow.link.value).map(o => menuItemComp.createObject(root, {
            text: E4.Translation.formatPattern(root.dateNow, o.value),
            value: o.value
        }))
    property bool shortDateCustomPicked
    readonly property Connections _shortDateLinkWatch: Connections {
        target: shortDateRow.link

        function onValueChanged() {
            root.shortDateCustomPicked = false;
        }
    }
    readonly property bool shortDateCustom: shortDateCustomPicked || !shortDatePresets.some(o => o.value === shortDateRow.link.value)

    title: Tr.tr("Language & region")

    // caelestia4: sections most-used first: language, time & date, calendar, units, weather. No Advanced section: its two rows
    // (GPS, date format) sit with their groups. The rows take their titles, descriptions, values and the unit menus
    // from registry/RegLanguage.qml
    RowGroup {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth

        // Language
        SectionHeader {
            text: Tr.tr("Language")
        }

        // caelestia4: one row for the whole shell; the choices are the registry entry's. A language that only end-4's
        // parts are translated into (or one set by hand) is listed while it is the choice, so it can be seen and kept
        SelectRow {
            id: langRow

            readonly property string chosen: String(link.value ?? "")
            // zh_HK or en_GB by hand: Tr resolves it to one of the choices, and the row shows that one
            readonly property string known: (link.entry?.options ?? []).some(o => o.value === chosen) ? chosen : Tr.language
            readonly property bool other: chosen !== "" && !(link.entry?.options ?? []).some(o => o.value === known)

            setting: "c:general.language"
            menuItems: other ? [..._optionItems, otherLang] : _optionItems
            active: other ? otherLang : (_optionItems.find(i => i.value === known) ?? null)

            MenuItem {
                id: otherLang

                text: langRow.other ? root.languageName(langRow.chosen) : ""
                value: langRow.chosen
            }
        }

        // Time & date
        SectionHeader {
            text: Tr.tr("Time & date")
        }

        SelectRow {
            setting: "c:services.clockFormat"
        }

        SelectRow {
            id: dateRow

            setting: "e4:time.dateFormat"
            // caelestia4: keep the entry's description and add today's date in the chosen format
            // TRANSLATORS: %1 = what the setting does, %2 = today's date written in the chosen format
            subtext: Tr.tr("%1. Today: %2").arg(link.desc).arg(E4.Translation.formatPattern(root.dateNow, String(link.value ?? "")))
            menuItems: [...root.dateItems, dateCustomItem]
            active: root.dateCustom ? dateCustomItem : (root.dateItems.find(i => i.value === link.value) ?? null)
            onSelected: item => root.dateCustomPicked = item === dateCustomItem

            MenuItem {
                id: dateCustomItem

                text: Tr.tr("Custom…")
                activeText: Tr.tr("Custom")
            }
        }

        // caelestia4: no `setting` (the row above holds it, so search and links land there): it saves through it
        TextFieldRow {
            visible: root.dateCustom
            label: Tr.tr("Custom format")
            subtext: Tr.tr("d day, M month, yyyy year, ddd day name, MMM month name")
            value: String(dateRow.link.value ?? "")
            validate: /\S/
            onEditingFinished: v => {
                if (v.trim() && v !== String(dateRow.link.value ?? ""))
                    dateRow.link.set(v);
            }
        }

        SelectRow {
            id: shortDateRow

            setting: "e4:time.shortDateFormat"
            // TRANSLATORS: %1 = what the setting does, %2 = today's date written in the chosen format
            subtext: Tr.tr("%1. Today: %2").arg(link.desc).arg(E4.Translation.formatPattern(root.dateNow, String(link.value ?? "")))
            menuItems: [...root.shortDateItems, shortDateCustomItem]
            active: root.shortDateCustom ? shortDateCustomItem : (root.shortDateItems.find(i => i.value === link.value) ?? null)
            onSelected: item => root.shortDateCustomPicked = item === shortDateCustomItem

            MenuItem {
                id: shortDateCustomItem

                text: Tr.tr("Custom…")
                activeText: Tr.tr("Custom")
            }
        }

        // caelestia4: saves through the row above, as the long date's field does
        TextFieldRow {
            visible: root.shortDateCustom
            label: Tr.tr("Custom format")
            subtext: Tr.tr("d day, M month, yyyy year, ddd day name, MMM month name")
            value: String(shortDateRow.link.value ?? "")
            validate: /\S/
            onEditingFinished: v => {
                if (v.trim() && v !== String(shortDateRow.link.value ?? ""))
                    shortDateRow.link.set(v);
            }
        }

        // caelestia4: what the calendars show and remind of (services/CalendarEvents.qml)
        SectionHeader {
            text: Tr.tr("Calendar")
        }

        SelectRow {
            setting: "e4:calendar.holidays"
        }

        ToggleRow {
            setting: "e4:calendar.lunarDates"
        }

        ToggleRow {
            setting: "e4:calendar.weekNumbers"
        }

        SelectRow {
            setting: "e4:calendar.remindMinutes"
        }

        // Units
        SectionHeader {
            text: Tr.tr("Units")
        }

        SelectRow {
            setting: "c:services.weatherUnits"
        }

        SelectRow {
            setting: "c:services.sensorUnits"
        }

        SelectRow {
            setting: "c:services.dataUnits"
        }

        // Weather
        SectionHeader {
            text: Tr.tr("Weather")
        }

        // caelestia4: Caelestia's, shared with end-4's weather widget. The row saves what was typed; spaces around it
        // are trimmed after
        TextFieldRow {
            setting: "c:services.weatherLocation"
            // caelestia4: empty means found automatically (the description says so)
            placeholderText: Tr.tr("Automatic")
            onEditingFinished: v => {
                if (v !== v.trim())
                    Qt.callLater(() => GlobalConfig.services.weatherLocation = v.trim());
            }
        }

        // caelestia4: with the location (was an Advanced section of two rows)
        ToggleRow {
            setting: "e4:bar.weather.enableGPS"
        }
    }
}
